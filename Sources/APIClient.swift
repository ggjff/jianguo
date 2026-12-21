import Foundation

struct Book: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var author: String
    var cover: String
    var abstract: String
    var category: String
    var score: String
    var wordNumber: String
    var creationStatus: String
    var lastChapterTitle: String
    var tags: String

    var statusText: String {
        switch creationStatus {
        case "1": return "连载"
        case "4": return "已断更"
        default: return "完结"
        }
    }
    var wordText: String {
        if let n = Int(wordNumber), n > 0 {
            return n >= 10000 ? String(format: "%.1f万字", Double(n) / 10000.0) : "\(n)字"
        }
        return ""
    }
}

struct Chapter: Identifiable, Hashable {
    var id: String // item_id
    var title: String
    var wordNumber: Int
}

struct DeviceInfo: Codable {
    var deviceId: String
    var installId: String
    var cdid: String
    var openudid: String
    var v1Key: String
    var keyver: Int
    var regTs: Double
}

enum APIError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}

actor APIClient {
    static let shared = APIClient()
    private var device: DeviceInfo?
    private let hostA = "https://api5-normal-lq.fqnovel.com"
    private let hostB = "https://api5-normal-sinfonlineb.fqnovel.com"
    private let hostC = "https://api5-normal-sinfonlinec.fqnovel.com"
    private let uaApp = "com.dragon.read/68132"
    private let uaProd = "com.dragon.read.oversea.gp/68132 (Linux; U; Android 13; zh_CN; 24031PN0DC; Build/V291IR;tt-ok/3.12.13.4-tiktok)"

    private init() {
        if let data = UserDefaults.standard.data(forKey: "fqDevice"),
           let dev = try? JSONDecoder().decode(DeviceInfo.self, from: data) {
            device = dev
        }
    }

    // MARK: device
    private func ensureDevice(force: Bool = false) async throws -> DeviceInfo {
        if !force, let d = device, !d.v1Key.isEmpty,
           Date().timeIntervalSince1970 - d.regTs < 43200 {
            return d
        }
        var lastError = ""
        for _ in 0..<3 {
            do {
                var dev = try await registerDevice()
                dev = try await registerKey(dev)
                dev.regTs = Date().timeIntervalSince1970
                device = dev
                if let data = try? JSONEncoder().encode(dev) {
                    UserDefaults.standard.set(data, forKey: "fqDevice")
                }
                return dev
            } catch {
                lastError = error.localizedDescription
            }
        }
        throw APIError.message("设备注册失败：\(lastError)")
    }

    private func randHex(_ n: Int) -> String {
        let chars = Array("0123456789abcdef")
        return String((0..<n).map { _ in chars.randomElement()! })
    }

    private func registerDevice() async throws -> DeviceInfo {
        let cdid = randHex(16)
        let openudid = randHex(8)
        let body: [String: Any] = [
            "magic_tag": "ss_app_log",
            "header": [
                "display_name": "novelapp", "update_version_code": 71332,
                "manifest_version_code": 71332, "aid": 1967, "channel": "googleplay",
                "package": "com.dragon.read", "app_name": "novelapp",
                "version_code": 71332, "version_name": "7.1.3.32",
                "device_model": "sdk_gphone64_arm64", "device_brand": "google",
                "device_manufacturer": "Google", "os_version": "15", "os_api": 35,
                "device_platform": "android", "language": "zh", "region": "CN",
                "resolution": "1080x2160", "dpi": 420, "rom_version": "PQ3B.190801.002",
                "cdid": cdid, "openudid": openudid
            ],
            "_gen_time": Int(Date().timeIntervalSince1970)
        ]
        for host in ["https://log.snssdk.com", "https://is.snssdk.com"] {
            var req = URLRequest(url: URL(string: host + "/service/2/device_register/")!)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("com.dragon.read/71332", forHTTPHeaderField: "User-Agent")
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.setValue(String(Int(Date().timeIntervalSince1970 * 1000)), forHTTPHeaderField: "X-SS-REQ-TICKET")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            if let (data, _) = try? await URLSession.shared.data(for: req),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let did = obj["device_id"] {
                let iid = obj["install_id"] ?? did
                return DeviceInfo(deviceId: "\(did)", installId: "\(iid)", cdid: cdid,
                                  openudid: openudid, v1Key: "", keyver: 0, regTs: 0)
            }
        }
        throw APIError.message("device_register 无响应")
    }

    private func registerKey(_ devIn: DeviceInfo) async throws -> DeviceInfo {
        var dev = devIn
        // device_id as 8-byte little-endian + 8 zero bytes
        var pt: [UInt8] = []
        var v = UInt64(dev.deviceId) ?? 0
        for _ in 0..<8 { pt.append(UInt8(v & 255)); v >>= 8 }
        pt += [UInt8](repeating: 0, count: 8)
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        let iv = Array(String((0..<16).map { _ in chars.randomElement()! }).utf8)
        guard let ct = FQCrypto.aesEncryptHard(pt: pt, iv: iv) else {
            throw APIError.message("registerkey 加密失败")
        }
        let content = Data(iv + ct).base64EncodedString()
        let url = hostC + "/reading/crypt/registerkey?" + commonQs(dev)
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        for (k, val) in headers(dev, url: url) { req.setValue(val, forHTTPHeaderField: k) }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["content": content, "keyver": 1])
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["code"] as? NSNumber)?.intValue == 0,
              let d = obj["data"] as? [String: Any],
              let keyB64 = d["key"] as? String,
              let raw = Data(base64Encoded: keyB64),
              let plain = FQCrypto.aesDecryptHexKey(FQCrypto.hardKeyHex, data: [UInt8](raw)) else {
            throw APIError.message("registerkey 失败")
        }
        dev.v1Key = plain.map { String(format: "%02X", $0) }.joined()
        dev.keyver = (d["keyver"] as? NSNumber)?.intValue ?? 0
        return dev
    }

    // MARK: common params / headers
    private func commonQs(_ dev: DeviceInfo) -> String {
        let ts = String(Int(Date().timeIntervalSince1970 * 1000))
        let p: [(String, String)] = [
            ("ac","wifi"),("aid","1967"),("app_name","novelapp"),
            ("version_code","68132"),("version_name","6.8.1.32"),
            ("device_platform","android"),("os","android"),("ssmix","a"),
            ("device_type","VOG-AL10"),("device_brand","HUAWEI"),("language","cn"),
            ("os_api","30"),("os_version","10"),("manifest_version_code","681"),
            ("resolution","1080*2340"),("dpi","480"),("update_version_code","68132"),
            ("host_abi","arm64-v8a"),("device_id",dev.deviceId),("iid",dev.installId),
            ("cdid",dev.cdid),("openudid",dev.openudid),
            ("key_register_ts",ts),("_rticket",ts)
        ]
        return p.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
    }

    private func commonQsPro(_ dev: DeviceInfo) -> String {
        let ts = String(Int(Date().timeIntervalSince1970 * 1000))
        let p: [(String, String)] = [
            ("iid",dev.installId),("device_id",dev.deviceId),("ac","wifi"),
            ("channel","googleplay"),("aid","1967"),("app_name","novelapp"),
            ("version_code","68132"),("version_name","6.8.1.32"),
            ("device_platform","android"),("os","android"),("ssmix","a"),
            ("device_type","24031PN0DC"),("device_brand","Xiaomi"),("language","zh"),
            ("os_api","32"),("os_version","13"),("manifest_version_code","68132"),
            ("resolution","3200*1440"),("dpi","320"),("update_version_code","68132"),
            ("_rticket",ts),("host_abi","arm64-v8a"),("dragon_device_type","phone"),
            ("pv_player","68132"),("compliance_status","0"),("need_personal_recommend","1"),
            ("player_so_load","1"),("is_android_pad_screen","0"),
            ("rom_version","V291IR+release-keys"),("cdid",dev.cdid),
            ("key_register_ts","0")
        ]
        return p.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
    }

    private func headers(_ dev: DeviceInfo, url: String) -> [String: String] {
        var h: [String: String] = [
            "User-Agent": uaApp,
            "sdk-version": "2",
            "Cookie": "store-region=cn-zj; install_id=\(dev.installId)",
            "X-SS-REQ-TICKET": String(Int(Date().timeIntervalSince1970 * 1000))
        ]
        for (k, v) in FQCrypto.signHeaders(url: url) { h[k] = v }
        return h
    }

    private func headersPro(_ dev: DeviceInfo, url: String) -> [String: String] {
        let ts = String(Int(Date().timeIntervalSince1970 * 1000))
        var h: [String: String] = [
            "User-Agent": uaProd,
            "Cookie": "store-region=cn-zj; store-region-src=did; install_id=\(dev.installId)",
            "Authorization": "Bearer",
            "x-xs-from-web": "0",
            "x-ss-req-ticket": ts,
            "x-reading-request": "\(ts)-\(Int.random(in: 0..<2000000000))",
            "x-vc-bdturing-sdk-version": "3.7.2.cn",
            "lc": "101", "sdk-version": "2",
            "passport-sdk-version": "50564",
            "x-tt-store-region": "cn-zj",
            "x-tt-store-region-src": "did"
        ]
        for (k, v) in FQCrypto.signHeaders(url: url) { h[k] = v }
        return h
    }

    private func getJSON(_ url: String, headers: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.timeoutInterval = 20
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError.message("接口返回异常")
        }
        return obj
    }

    // MARK: parsing helpers
    private func str(_ d: [String: Any], _ k: String) -> String {
        if let s = d[k] as? String { return s }
        if let n = d[k] as? NSNumber { return n.stringValue }
        return ""
    }

    private func parseBook(_ d: [String: Any]) -> Book? {
        let id = str(d, "book_id")
        guard !id.isEmpty else { return nil }
        var cover = str(d, "thumb_url")
        if cover.isEmpty { cover = str(d, "cover_url") }
        return Book(
            id: id,
            name: decodePUA(str(d, "book_name")),
            author: decodePUA(str(d, "author")),
            cover: cover,
            abstract: decodePUA(str(d, "abstract")),
            category: decodePUA(str(d, "category")),
            score: str(d, "score"),
            wordNumber: str(d, "word_number").isEmpty ? str(d, "word_count") : str(d, "word_number"),
            creationStatus: str(d, "creation_status"),
            lastChapterTitle: decodePUA(str(d, "last_chapter_title")),
            tags: decodePUA(str(d, "tags"))
        )
    }

    private func parseBooks(_ arr: [[String: Any]]) -> [Book] {
        var seen = Set<String>()
        return arr.compactMap { parseBook($0) }.filter { seen.insert($0.id).inserted }
    }

    // MARK: 榜单
    func rankList(algoType: Int, offset: Int) async throws -> [Book] {
        let dev = try await ensureDevice()
        let rqs = "&category_id=0&category_ids=0%2C37%2C19%2C1%2C3%2C7%2C5%2C36%2C452%2C511%2C522%2C259%2C262%2C8%2C257%2C1079&category_names=%E5%85%A8%E9%83%A8%2C%E7%A9%BF%E8%B6%8A%2C%E7%B3%BB%E7%BB%9F%2C%E9%83%BD%E5%B8%82%2C%E7%8E%B0%E4%BB%A3%E8%A8%80%E6%83%85%2C%E7%8E%84%E5%85%BB%2C%E5%8F%A4%E4%BB%A3%E8%A8%80%E6%83%85%2C%E9%87%8D%E7%94%9F%2C%E6%9E%B6%E7%A9%BA%2C%E4%B8%9C%E6%96%B9%E7%8E%84%E5%B9%BB%2C%E6%89%93%E8%84%B8%2C%E5%A5%87%E5%B9%BB%E4%BB%99%E4%BE%A0%2C%E9%83%BD%E5%B8%82%E8%84%91%E6%B4%9E%2C%E7%A7%91%E5%B9%BB%E6%9C%AB%E4%B8%96%2C%E7%8E%84%E5%B9%BB%E8%84%91%E6%B4%9E%2C%E8%A1%8D%E7%94%9F&cell_gender=2&cell_id=7098235271900037133&genre_type=0"
        let url = hostA + "/reading/bookapi/bookmall/cell/change/v1/?algo_type=\(algoType)" + rqs
            + "&offset=\(offset)&limit=15&book_type=0&" + commonQs(dev)
        let obj = try await getJSON(url, headers: headers(dev, url: url))
        let data = obj["data"] as? [String: Any] ?? [:]
        let cell = data["cell_view"] as? [String: Any] ?? [:]
        let books = cell["book_data"] as? [[String: Any]] ?? (data["book_info"] as? [[String: Any]] ?? [])
        return parseBooks(books)
    }

    // MARK: 分类
    func categoryList(categoryId: Int, offset: Int) async throws -> [Book] {
        let dev = try await ensureDevice()
        let url = hostA + "/reading/bookapi/new_category/landing/v?category_id=\(categoryId)&offset=\(offset)&limit=20&" + commonQsPro(dev)
        let obj = try await getJSON(url, headers: headersPro(dev, url: url))
        let data = obj["data"] as? [String: Any] ?? [:]
        return parseBooks(data["book_info"] as? [[String: Any]] ?? [])
    }

    // MARK: 搜索
    func search(_ query: String, offset: Int) async throws -> [Book] {
        let dev = try await ensureDevice()
        func params(offset: Int, first: Bool, sid: String?) -> String {
            var p: [(String, String)] = [
                ("bookshelf_search_plan","0"),("offset",String(offset)),("passback",String(offset)),
                ("from_rs","0"),("user_is_login","0"),("bookstore_tab","2"),
                ("query", query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query),
                ("count","10"),("search_source","1"),
                ("clicked_content","page_search_button"),("search_source_id",""),
                ("use_lynx","0"),("use_correct","false"),("last_search_page_interval","0"),
                ("line_words_num","13"),("tab_name","store"),("last_consume_interval","0"),
                ("pad_column_cover","0"),("is_first_enter_search", first ? "true" : "false"),
                ("tab_type","3"),("normal_session_id",""),("cold_start_session_id",""),
                ("charging","0"),("screen_brightness","50"),("battery_pct","80"),
                ("down_speed","0"),("sys_dark_mode","0"),("app_dark_mode","0"),
                ("font_scale","1.0"),("is_android_pad_screen","0"),
                ("network_type","wifi"),("current_volume","50")
            ]
            if let sid = sid { p.append(("search_id", sid.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? sid)) }
            if first { p.append(("client_ab_info", "%7B%22search_style%22%3A%220%22%7D")) }
            return p.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
        }
        // first request to obtain search_id, then fetch the page
        let u1 = hostA + "/reading/bookapi/search/tab/v/?" + params(offset: 0, first: true, sid: nil) + "&" + commonQsPro(dev)
        let d1 = try await getJSON(u1, headers: headersPro(dev, url: u1))
        let tabs = d1["search_tabs"] as? [[String: Any]] ?? []
        var sid: String? = nil
        for t in tabs where (t["tab_type"] as? NSNumber)?.intValue == 3 {
            sid = t["search_id"] as? String
        }
        func extract(_ obj: [String: Any]) -> [Book] {
            let tabs = obj["search_tabs"] as? [[String: Any]] ?? []
            for t in tabs where (t["tab_type"] as? NSNumber)?.intValue == 3 {
                let data = t["data"] as? [[String: Any]] ?? []
                var books: [[String: Any]] = []
                for item in data { books += (item["book_data"] as? [[String: Any]] ?? []) }
                return parseBooks(books)
            }
            return []
        }
        if offset == 0 {
            let books = extract(d1)
            if !books.isEmpty { return books }
        }
        guard let searchId = sid else { return extract(d1) }
        try? await Task.sleep(nanoseconds: 800_000_000)
        let u2 = hostA + "/reading/bookapi/search/tab/v/?" + params(offset: offset, first: false, sid: searchId) + "&" + commonQsPro(dev)
        let d2 = try await getJSON(u2, headers: headersPro(dev, url: u2))
        return extract(d2)
    }

    // MARK: 详情 + 目录
    func directory(bookId: String) async throws -> (book: Book?, chapters: [Chapter]) {
        let dev = try await ensureDevice()
        let url = hostA + "/reading/bookapi/directory/all_items/v/?need_version=true&book_id=\(bookId)&" + commonQs(dev)
        let obj = try await getJSON(url, headers: headers(dev, url: url))
        guard (obj["code"] as? NSNumber)?.intValue == 0,
              let data = obj["data"] as? [String: Any] else {
            throw APIError.message("目录获取失败")
        }
        var book: Book? = nil
        if let info = data["book_info"] as? [String: Any] {
            book = parseBook(info)
        }
        let items = data["item_data_list"] as? [[String: Any]] ?? []
        let chapters = items.compactMap { item -> Chapter? in
            let id = str(item, "item_id")
            guard !id.isEmpty else { return nil }
            return Chapter(id: id,
                           title: decodePUA(str(item, "title")),
                           wordNumber: (item["chapter_word_number"] as? NSNumber)?.intValue ?? 0)
        }
        return (book, chapters)
    }

    // MARK: 正文
    func chapterContent(itemId: String) async throws -> [String] {
        if let cached = ChapterCache.read(itemId) { return cached }
        for attempt in 0..<2 {
            let dev = try await ensureDevice(force: attempt > 0)
            let url = hostB + "/reading/reader/batch_full/v?item_ids=\(itemId)&req_type=1&" + commonQs(dev)
            var h = headers(dev, url: url)
            h["Content-Type"] = "application/json"
            guard let obj = try? await getJSON(url, headers: h),
                  (obj["code"] as? NSNumber)?.intValue == 0,
                  let data = obj["data"] as? [String: Any],
                  let item = data[itemId] as? [String: Any],
                  (item["code"] as? NSNumber)?.intValue == 0,
                  let content = item["content"] as? String,
                  let raw = Data(base64Encoded: content),
                  var plain = FQCrypto.aesDecryptHexKey(dev.v1Key, data: [UInt8](raw)) else {
                continue
            }
            let compress = (item["compress_status"] as? NSNumber)?.intValue ?? 0
            if compress == 1 || (plain.count > 2 && plain[0] == 0x1f && plain[1] == 0x8b) {
                if let unzipped = FQCrypto.gunzip(plain) { plain = unzipped }
            }
            let html = String(decoding: plain, as: UTF8.self)
            let paras = Self.paragraphs(fromHTML: html)
            if !paras.isEmpty { ChapterCache.write(itemId, paras); return paras }
        }
        throw APIError.message("正文获取失败")
    }

    static func paragraphs(fromHTML html: String) -> [String] {
        var out: [String] = []
        let pattern = "<p[^>]*>([\\s\\S]*?)</p>"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return out }
        let ns = html as NSString
        for m in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            var t = ns.substring(with: m.range(at: 1))
            t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&nbsp;", with: " ")
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(t) }
        }
        return out
    }
}

// PUA obfuscated-font mapping used by some text fields (factual mapping table)
func decodePUA(_ s: String) -> String {
    if !s.unicodeScalars.contains(where: { $0.value >= 0xE000 && $0.value <= 0xF8FF }) { return s }
    var out = ""
    for scalar in s.unicodeScalars {
        if scalar.value >= 0xE000 && scalar.value <= 0xF8FF {
            if let mapped = puaMap[Int(scalar.value)] { out += mapped }
        } else {
            out.unicodeScalars.append(scalar)
        }
    }
    return out
}
