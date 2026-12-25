import Foundation

enum ComicKind: String, Codable, Hashable {
    case pdf
    case cbz
    case folder
}

struct ComicBook: Identifiable, Hashable {
    let id: String
    let title: String
    let url: URL
    let kind: ComicKind
    let pageCount: Int
    let fileSize: Int64
    let isExternalBookmark: Bool
    let bookmarkData: Data?
    let shelfName: String

    var formattedSize: String {
        guard fileSize > 0 else { return "Thư mục" }
        let mb = Double(fileSize) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.1f GB", mb / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }

    static func stableID(for key: String) -> String {
        let normalized = key.lowercased()
        var hash: UInt64 = 0xcbf29ce484222325
        let prime: UInt64 = 0x100000001b3
        for byte in normalized.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* prime
        }
        return String(format: "%016llx", hash)
    }
}

struct ComicShelf: Identifiable, Hashable {
    let id: String
    let name: String
    let books: [ComicBook]

    var isUncategorized: Bool {
        name.isEmpty
    }

    var displayName: String {
        name.isEmpty ? "Chưa phân loại" : name
    }

    var coverBook: ComicBook? {
        books.first
    }

    var totalPagesLabel: String {
        "\(books.count) tập"
    }
}

struct ReadingProgress: Codable, Hashable {
    var currentPage: Int
    var totalPages: Int
    var lastReadAt: Date
    var isCompleted: Bool

    var ratio: Double {
        guard totalPages > 0 else { return 0 }
        return min(1.0, max(0.0, Double(currentPage + 1) / Double(totalPages)))
    }
}
