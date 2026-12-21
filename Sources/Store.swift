import Foundation
import SwiftUI

struct ShelfEntry: Codable, Identifiable {
    var book: Book
    var chapterIndex: Int
    var chapterTitle: String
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

    func updateProgress(book: Book, chapterIndex: Int, chapterTitle: String) {
        if let i = entries.firstIndex(where: { $0.book.id == book.id }) {
            entries[i].book = book
            entries[i].chapterIndex = chapterIndex
            entries[i].chapterTitle = chapterTitle
            entries[i].updatedAt = Date().timeIntervalSince1970
            let e = entries.remove(at: i)
            entries.insert(e, at: 0)
        } else {
            entries.insert(ShelfEntry(book: book, chapterIndex: chapterIndex,
                                      chapterTitle: chapterTitle,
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
