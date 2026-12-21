import Foundation
import SwiftUI

struct ShelfEntry: Codable, Identifiable {
    var book: Book
    var chapterIndex: Int
    var chapterTitle: String
    var pageIndex: Int? = nil
    var updatedAt: Double
    var id: String { book.id }
}

@MainActor
final class ShelfStore: ObservableObject {
    @Published var entries: [ShelfEntry] = []
    private let key = "shelfEntries"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([ShelfEntry].self, from: data) {
            entries = list
        }
    }

    func contains(_ bookId: String) -> Bool { entries.contains { $0.book.id == bookId } }

    func entry(_ bookId: String) -> ShelfEntry? { entries.first { $0.book.id == bookId } }

    func add(_ book: Book) {
        if contains(book.id) { return }
        entries.insert(ShelfEntry(book: book, chapterIndex: 0, chapterTitle: "",
                                  updatedAt: Date().timeIntervalSince1970), at: 0)
        save()
    }

    func remove(_ bookId: String) {
        entries.removeAll { $0.book.id == bookId }
        save()
    }

    func updateProgress(book: Book, chapterIndex: Int, chapterTitle: String, pageIndex: Int = 0) {
        if let i = entries.firstIndex(where: { $0.book.id == book.id }) {
            entries[i].book = book
            entries[i].chapterIndex = chapterIndex
            entries[i].chapterTitle = chapterTitle
            entries[i].pageIndex = pageIndex
            entries[i].updatedAt = Date().timeIntervalSince1970
            let e = entries.remove(at: i)
            entries.insert(e, at: 0)
        } else {
            entries.insert(ShelfEntry(book: book, chapterIndex: chapterIndex,
                                      chapterTitle: chapterTitle, pageIndex: pageIndex,
                                      updatedAt: Date().timeIntervalSince1970), at: 0)
        }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - 章节缓存

enum ChapterCache {
    static let limitKey = "cacheLimitMB"
    static var limitMB: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: limitKey)
            return v == 0 ? 200 : v
        }
        set { UserDefaults.standard.set(newValue, forKey: limitKey) }
    }

    private static var dir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("chapters", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private static func file(_ itemId: String) -> URL {
        dir.appendingPathComponent(itemId.replacingOccurrences(of: "/", with: "_") + ".json")
    }

    static func read(_ itemId: String) -> [String]? {
        guard let data = try? Data(contentsOf: file(itemId)),
              let paras = try? JSONDecoder().decode([String].self, from: data),
              !paras.isEmpty else { return nil }
        // 更新访问时间，供 LRU 清理
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()], ofItemAtPath: file(itemId).path)
        return paras
    }

    static func write(_ itemId: String, _ paras: [String]) {
        guard let data = try? JSONEncoder().encode(paras) else { return }
        try? data.write(to: file(itemId), options: .atomic)
        trim()
    }

    static func totalBytes() -> Int64 {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.reduce(0) {
            $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: dir)
    }

    /// 超过上限时按最久未访问优先删
    static func trim() {
        let limit = Int64(limitMB) * 1024 * 1024
        var total = totalBytes()
        guard total > limit else { return }
        let urls = ((try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? [])
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate) ?? .distantPast
                return a < b
            }
        for url in urls {
            if total <= limit { break }
            let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            try? FileManager.default.removeItem(at: url)
            total -= size
        }
    }
}

// MARK: - 书签

struct Bookmark: Codable, Identifiable {
    var chapterIndex: Int
    var chapterTitle: String
    var pageIndex: Int
    var id: String { "\(chapterIndex)-\(pageIndex)" }
}

enum BookmarkStore {
    private static func key(_ bookId: String) -> String { "bookmarks-\(bookId)" }

    static func list(_ bookId: String) -> [Bookmark] {
        guard let data = UserDefaults.standard.data(forKey: key(bookId)),
              let marks = try? JSONDecoder().decode([Bookmark].self, from: data)
        else { return [] }
        return marks.sorted { ($0.chapterIndex, $0.pageIndex) < ($1.chapterIndex, $1.pageIndex) }
    }

    static func toggle(bookId: String, chapterIndex: Int,
                       chapterTitle: String, pageIndex: Int) {
        var marks = list(bookId)
        if let i = marks.firstIndex(where: {
            $0.chapterIndex == chapterIndex && $0.pageIndex == pageIndex
        }) {
            marks.remove(at: i)
        } else {
            marks.append(Bookmark(chapterIndex: chapterIndex,
                                  chapterTitle: chapterTitle, pageIndex: pageIndex))
        }
        if let data = try? JSONEncoder().encode(marks) {
            UserDefaults.standard.set(data, forKey: key(bookId))
        }
    }
}
