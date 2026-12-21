import Foundation
import CommonCrypto
import CryptoKit
import Compression

// Signing / decryption for the Fanqie (Hongguo novel) backend.
// Algorithm parameters are factual protocol constants observed from
// open-source references (chaogei/fqnovel-booksource, Apache-2.0);
// implementation here is original Swift.

enum FQCrypto {
    static let signKey: [UInt8] = [172,26,218,174,149,167,175,148,165,17,74,179,179,169,125,216,0,80,170,10,57,49,76,64,82,140,174,201,82,86,194,140]
    static let argusAESKey: [UInt8] = [211,30,55,24,40,138,16,39,186,171,89,241,70,160,154,156]
    static let argusAESIV: [UInt8] = [234,24,10,3,54,237,53,47,205,36,228,213,0,24,174,84]
    static let hardKeyHex = "ac25c67ddd8f38c1b37a2348828e222e"

    // MARK: SM3
    static func sm3(_ bytes: [UInt8]) -> [UInt8] {
        func rol(_ x: UInt32, _ n: Int) -> UInt32 { let s = n & 31; return (x << s) | (x >> (32 - s)) }
        func p0(_ x: UInt32) -> UInt32 { x ^ rol(x, 9) ^ rol(x, 17) }
        func p1(_ x: UInt32) -> UInt32 { x ^ rol(x, 15) ^ rol(x, 23) }
        var v: [UInt32] = [0x7380166f,0x4914b2b9,0x172442d7,0xda8a0600,0xa96f30bc,0x163138aa,0xe38dee4d,0xb0fb0e4e]
        var pad = bytes
        let bitLen = bytes.count * 8
        pad.append(0x80)
        while pad.count % 64 != 56 { pad.append(0) }
        pad += [0,0,0,0, UInt8((bitLen >> 24) & 255), UInt8((bitLen >> 16) & 255), UInt8((bitLen >> 8) & 255), UInt8(bitLen & 255)]
        var off = 0
        while off < pad.count {
            var w = [UInt32](repeating: 0, count: 68)
            for i in 0..<16 {
                w[i] = (UInt32(pad[off+4*i]) << 24) | (UInt32(pad[off+4*i+1]) << 16) | (UInt32(pad[off+4*i+2]) << 8) | UInt32(pad[off+4*i+3])
            }
            for j in 16..<68 { w[j] = p1(w[j-16] ^ w[j-9] ^ rol(w[j-3], 15)) ^ rol(w[j-13], 7) ^ w[j-6] }
            var w1 = [UInt32](repeating: 0, count: 64)
            for j in 0..<64 { w1[j] = w[j] ^ w[j+4] }
            var a=v[0], b=v[1], c=v[2], d=v[3], e=v[4], f=v[5], g=v[6], h=v[7]
            for j in 0..<64 {
                let tj: UInt32 = j < 16 ? 0x79cc4519 : 0x7a879d8a
                let ss1 = rol(rol(a,12) &+ e &+ rol(tj, j), 7)
                let ss2 = ss1 ^ rol(a,12)
                let ff: UInt32 = j < 16 ? (a ^ b ^ c) : ((a & b) | (a & c) | (b & c))
                let gg: UInt32 = j < 16 ? (e ^ f ^ g) : ((e & f) | (~e & g))
                let tt1 = ff &+ d &+ ss2 &+ w1[j]
                let tt2 = gg &+ h &+ ss1 &+ w[j]
                d = c; c = rol(b,9); b = a; a = tt1
                h = g; g = rol(f,19); f = e; e = p0(tt2)
            }
            v = [v[0]^a, v[1]^b, v[2]^c, v[3]^d, v[4]^e, v[5]^f, v[6]^g, v[7]^h]
            off += 64
        }
        var out: [UInt8] = []
        for x in v { out += [UInt8((x >> 24) & 255), UInt8((x >> 16) & 255), UInt8((x >> 8) & 255), UInt8(x & 255)] }
        return out
    }

    // MARK: Simon (128/256)
    static func simonEncrypt(_ data: [UInt8], key32: [UInt8]) -> [UInt8] {
        let z = "11010001111001101011011000100000010111000011001010010011101111110100"
        func load(_ b: [UInt8], _ o: Int) -> UInt64 {
            var v: UInt64 = 0
            for i in 0..<8 { v |= UInt64(b[o+i]) << (8*i) }
            return v
        }
        func store(_ v: UInt64) -> [UInt8] { (0..<8).map { UInt8((v >> (8*$0)) & 255) } }
        func rol(_ x: UInt64, _ n: Int) -> UInt64 { (x << n) | (x >> (64 - n)) }
        var k: [UInt64] = (0..<4).map { load(key32, $0*8) }
        let zchars = Array(z)
        for i in 4..<72 {
            let zb: UInt64 = zchars[i-4] == "1" ? 1 : 0
            let cz: UInt64 = 0xfffffffffffffffc ^ zb
            var t = rol(k[i-1], 61) // ror 3
            t ^= k[i-3]
            t ^= rol(t, 63) // ror 1
            k.append(cz ^ k[i-4] ^ t)
        }
        var out: [UInt8] = []
        var off = 0
        while off + 16 <= data.count {
            var y = load(data, off)
            var x = load(data, off + 8)
            for i in 0..<72 {
                let nx = (rol(x,1) & rol(x,8)) ^ y ^ rol(x,2) ^ k[i]
                y = x; x = nx
            }
            out += store(y) + store(x)
            off += 16
        }
        return out
    }

    static func vmChecksum(_ data: [UInt8]) -> UInt32 {
        var state: UInt32 = 0
        for i in 0..<data.count {
            if i & 1 == 1 {
                var w = UInt32(data[i]) | (state << 11)
                w ^= (state >> 5) ^ state
                state = ~w
            } else {
                let w = UInt32(data[i]) ^ (state << 7) ^ (state >> 3)
                state ^= w
            }
        }
        return state
    }

    static func varint(_ nIn: UInt64) -> [UInt8] {
        var n = nIn
        var o: [UInt8] = []
        while true {
            let b = UInt8(n & 0x7f)
            n >>= 7
            if n != 0 { o.append(b | 0x80) } else { o.append(b); return o }
        }
    }

    // MARK: Speck (for X-Helios / X-Ladon)
    static func speckHeader(ts: Int) -> String {
        let r: [UInt8] = (0..<4).map { _ in UInt8.random(in: 0...255) }
        let seedInput = r + Array("1967".utf8)
        let seed = Insecure.MD5.hash(data: Data(seedInput)).map { String(format: "%02x", $0) }.joined()
        func q2(_ s: Substring) -> UInt64 {
            let chars = Array(s.utf8)
            var lo: UInt64 = 0, hi: UInt64 = 0
            for i in stride(from: 7, through: 4, by: -1) { hi = hi * 256 + UInt64(chars[i]) }
            for i in stride(from: 3, through: 0, by: -1) { lo = lo * 256 + UInt64(chars[i]) }
            return (hi << 32) | lo
        }
        func rol(_ x: UInt64, _ n: Int) -> UInt64 { (x << n) | (x >> (64 - n)) }
        let s = seed
        var k: [UInt64] = [q2(s.prefix(8))]
        var l: [UInt64] = [q2(s.dropFirst(8).prefix(8)), q2(s.dropFirst(16).prefix(8)), q2(s.dropFirst(24).prefix(8))]
        for i in 0..<33 {
            let ln = (k[i] &+ rol(l[i], 56)) ^ UInt64(i) // ror 8
            k.append(rol(k[i], 3) ^ ln)
            l.append(ln)
        }
        var pt = Array("\(ts)-1611921764-3019".utf8)
        let pad = 16 - pt.count % 16
        pt += [UInt8](repeating: UInt8(pad), count: pad)
        var ct: [UInt8] = []
        var off = 0
        while off + 16 <= pt.count {
            func load(_ o: Int) -> UInt64 { var v: UInt64 = 0; for i in 0..<8 { v |= UInt64(pt[o+i]) << (8*i) }; return v }
            var a = load(off), b = load(off + 8)
            for i in 0..<34 {
                b = k[i] ^ (rol(b, 56) &+ a)
                a = b ^ rol(a, 3)
            }
            ct += (0..<8).map { UInt8((a >> (8*$0)) & 255) }
            ct += (0..<8).map { UInt8((b >> (8*$0)) & 255) }
            off += 16
        }
        return Data(r + ct).base64EncodedString()
    }

    // MARK: X-Argus
    static func argusSign(query: String, ts: Int) -> String {
        var p: [UInt8] = [0x08]
        p += varint(1077940818)
        p += [0x10, 0x02, 0x18]
        p += varint(UInt64.random(in: 0..<0x80000000))
        p += [0x22, 0x04] + Array("3019".utf8)
        p += [0x32, 0x0a] + Array("1611921764".utf8)
        p += [0x3a, 0x08] + Array("6.8.1.32".utf8)
        p += [0x42, 0x14] + Array("v04.07.01-ml-android".utf8)
        p += [0x48] + varint(135135744)
        p += [0x52, 0x08, 0,0,0,0,0,0,0,0, 0x60] + varint(UInt64(ts) * 2)
        p += [0x6a, 0x06] + Array(sm3([UInt8](repeating: 0, count: 16)).prefix(6))
        p += [0x72, 0x06] + Array(sm3(Array(query.utf8)).prefix(6))
        p += [0x7a, 0x0e, 0x08, 0x02, 0x10, 0xbe, 0xe1, 0x54, 0x18, 0xbe, 0xe1, 0x54, 0x20, 0xbe, 0xe1, 0x54]
        p += [0xa2, 0x01, 0x04] + Array("none".utf8)
        p += [0xa8, 0x01] + varint(738)
        let rnd4: [UInt8] = (0..<4).map { _ in UInt8.random(in: 0...255) }
        let hdr9: [UInt8] = [0xa6] + (0..<4).map { _ in UInt8.random(in: 0...255) } + [0x01, 0x10, 0x01, 0x18]
        let pad = 16 - p.count % 16
        p += [UInt8](repeating: UInt8(pad), count: pad)
        let sk = sm3(signKey + rnd4 + signKey)
        let simon = simonEncrypt(p, key32: sk)
        let k4 = vmChecksum(Array(rnd4.suffix(2)))
        let k4b: [UInt8] = [UInt8((k4 >> 24) & 255), UInt8((k4 >> 16) & 255), UInt8((k4 >> 8) & 255), UInt8(k4 & 255)]
        let unx = Array(simon.reversed()) + [UInt8](repeating: 0, count: 8)
        var buf: [UInt8] = []
        for i in 0..<unx.count { buf.append(unx[i] ^ k4b[i % 4]) }
        var pre = hdr9 + buf + [rnd4[2], rnd4[3]]
        let n = 176 - pre.count
        if n > 0 { pre += [UInt8](repeating: UInt8(n), count: n) }
        let ct = aesCBC(key: argusAESKey, iv: argusAESIV, data: pre, encrypt: true, padding: false) ?? []
        return Data([rnd4[0], rnd4[1]] + ct).base64EncodedString()
    }

    static func signHeaders(url: String) -> [String: String] {
        let ts = Int(Date().timeIntervalSince1970)
        let q = url.split(separator: "?", maxSplits: 1).count > 1 ? String(url.split(separator: "?", maxSplits: 1)[1]) : ""
        return [
            "X-Argus": argusSign(query: q, ts: ts),
            "X-Helios": speckHeader(ts: ts),
            "X-Ladon": speckHeader(ts: ts),
            "X-Khronos": String(ts)
        ]
    }

    // MARK: AES-CBC (CommonCrypto)
    static func aesCBC(key: [UInt8], iv: [UInt8], data: [UInt8], encrypt: Bool, padding: Bool = true) -> [UInt8]? {
        var out = [UInt8](repeating: 0, count: data.count + kCCBlockSizeAES128)
        var outLen = 0
        let status = CCCrypt(
            CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
            CCAlgorithm(kCCAlgorithmAES),
            CCOptions(padding ? kCCOptionPKCS7Padding : 0),
            key, key.count, iv,
            data, data.count,
            &out, out.count, &outLen)
        guard status == kCCSuccess else { return nil }
        return Array(out.prefix(outLen))
    }

    static func hexBytes(_ hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            out.append(UInt8(hex[idx..<next], radix: 16) ?? 0)
            idx = next
        }
        return out
    }

    /// data = iv16 + ciphertext, key given as 32-char hex
    static func aesDecryptHexKey(_ keyHex: String, data: [UInt8]) -> [UInt8]? {
        guard data.count > 16 else { return nil }
        return aesCBC(key: hexBytes(keyHex), iv: Array(data.prefix(16)), data: Array(data.dropFirst(16)), encrypt: false)
    }

    static func aesEncryptHard(pt: [UInt8], iv: [UInt8]) -> [UInt8]? {
        aesCBC(key: hexBytes(hardKeyHex), iv: iv, data: pt, encrypt: true)
    }

    // MARK: gzip
    static func gunzip(_ data: [UInt8]) -> [UInt8]? {
        guard data.count > 18, data[0] == 0x1f, data[1] == 0x8b else { return nil }
        let flg = data[3]
        var off = 10
        if flg & 0x04 != 0 { // FEXTRA
            guard off + 2 <= data.count else { return nil }
            let xlen = Int(data[off]) | (Int(data[off+1]) << 8)
            off += 2 + xlen
        }
        if flg & 0x08 != 0 { while off < data.count && data[off] != 0 { off += 1 }; off += 1 } // FNAME
        if flg & 0x10 != 0 { while off < data.count && data[off] != 0 { off += 1 }; off += 1 } // FCOMMENT
        if flg & 0x02 != 0 { off += 2 } // FHCRC
        guard off < data.count - 8 else { return nil }
        let deflate = Array(data[off..<(data.count - 8)])
        return inflateRaw(deflate)
    }

    static func inflateRaw(_ data: [UInt8]) -> [UInt8]? {
        let cap = max(data.count * 20, 1 << 20)
        var dst = [UInt8](repeating: 0, count: cap)
        let written = data.withUnsafeBufferPointer { src -> Int in
            dst.withUnsafeMutableBufferPointer { d in
                compression_decode_buffer(d.baseAddress!, cap, src.baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        return Array(dst.prefix(written))
    }
}
