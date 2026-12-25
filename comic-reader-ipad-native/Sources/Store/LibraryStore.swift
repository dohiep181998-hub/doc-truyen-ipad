import Foundation
import PDFKit
import UIKit

final class LibraryStore: ObservableObject {
    @Published var books: [ComicBook] = []
    @Published var emptyShelves: [String] = []
    @Published var progressMap: [String: ReadingProgress] = [:]
    @Published var isScanning: Bool = false
    @Published var statusMessage: String?

    private let defaults = UserDefaults.standard
    private let progressKey = "library.progressMap.v1"
    private let bookmarksKey = "library.folderBookmarks.v1"
    private let scanQueue = DispatchQueue(label: "com.doctruyen.ipad.scan", qos: .userInitiated)
    private let thumbQueue = DispatchQueue(label: "com.doctruyen.ipad.thumbs", qos: .utility, attributes: .concurrent)
    private let thumbSemaphore = DispatchSemaphore(value: 2)
    private let thumbMemory = NSCache<NSString, UIImage>()

    private var activeScopedFolders: [URL] = []

    var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var thumbsDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = caches.appendingPathComponent("ComicThumbs", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    init() {
        loadProgress()
        rescan()
    }

    deinit {
        for url in activeScopedFolders {
            url.stopAccessingSecurityScopedResource()
        }
    }

    /// Named shelves first (naturally sorted), followed by "Chưa phân loại" if it has books.
    var shelves: [ComicShelf] {
        var grouped: [String: [ComicBook]] = [:]
        for name in emptyShelves where !name.isEmpty {
            grouped[name] = []
        }
        for book in books {
            grouped[book.shelfName, default: []].append(book)
        }

        let namedKeys = grouped.keys
            .filter { !$0.isEmpty }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

        var list: [ComicShelf] = namedKeys.map { key in
            ComicShelf(id: key, name: key, books: grouped[key] ?? [])
        }
        if let uncategorized = grouped[""], !uncategorized.isEmpty {
            list.append(ComicShelf(id: "", name: "", books: uncategorized))
        }
        return list
    }

    var shelfNames: [String] {
        shelves.filter { !$0.isUncategorized }.map { $0.name }
    }

    func books(inShelf shelfName: String) -> [ComicBook] {
        books.filter { $0.shelfName == shelfName }
    }

    func completedCount(in shelf: ComicShelf) -> Int {
        shelf.books.filter { progressMap[$0.id]?.isCompleted ?? false }.count
    }

    var recentBook: ComicBook? {
        guard let best = progressMap
            .filter({ !$0.value.isCompleted })
            .sorted(by: { $0.value.lastReadAt > $1.value.lastReadAt })
            .first else {
            return nil
        }
        return books.first(where: { $0.id == best.key })
    }

    func progress(for book: ComicBook) -> ReadingProgress? {
        progressMap[book.id]
    }

    func updateProgress(bookId: String, page: Int, totalPages: Int) {
        let clamped = max(0, min(max(0, totalPages - 1), page))
        let completed = totalPages > 0 && clamped >= totalPages - 1
        let updated = ReadingProgress(
            currentPage: clamped,
            totalPages: totalPages,
            lastReadAt: Date(),
            isCompleted: completed
        )
        progressMap[bookId] = updated
        saveProgress()
    }

    func markCompleted(bookId: String, totalPages: Int, completed: Bool) {
        let targetPage = completed ? max(0, totalPages - 1) : 0
        progressMap[bookId] = ReadingProgress(
            currentPage: targetPage,
            totalPages: totalPages,
            lastReadAt: Date(),
            isCompleted: completed
        )
        saveProgress()
    }

    func resetProgress(bookId: String) {
        progressMap.removeValue(forKey: bookId)
        saveProgress()
    }

    func nextBook(after current: ComicBook) -> ComicBook? {
        let sameShelf = books.filter { $0.shelfName == current.shelfName }
        guard let idx = sameShelf.firstIndex(where: { $0.id == current.id }), idx + 1 < sameShelf.count else {
            return nil
        }
        return sameShelf[idx + 1]
    }

    func previousBook(before current: ComicBook) -> ComicBook? {
        let sameShelf = books.filter { $0.shelfName == current.shelfName }
        guard let idx = sameShelf.firstIndex(where: { $0.id == current.id }), idx > 0 else {
            return nil
        }
        return sameShelf[idx - 1]
    }

    func rescan() {
        isScanning = true
        let docsURL = documentsDirectory
        let savedBookmarks = loadFolderBookmarks()

        scanQueue.async { [weak self] in
            guard let self = self else { return }
            var found: [ComicBook] = []
            var seenIDs = Set<String>()
            var emptyList: [String] = []
            var migrations: [(from: String, to: String)] = []

            // 1. Scan app Documents directory (exposed in Files & 3uTools)
            let localResult = self.scanFolder(
                docsURL,
                isExternal: false,
                bookmarkData: nil,
                currentShelf: "",
                isDocumentsRoot: true
            )
            emptyList.append(contentsOf: localResult.emptyShelves)
            migrations.append(contentsOf: localResult.migrations)
            for b in localResult.books where !seenIDs.contains(b.id) {
                seenIDs.insert(b.id)
                found.append(b)
            }

            // 2. Scan linked external folders (each folder automatically becomes its own shelf)
            for bm in savedBookmarks {
                var isStale = false
                guard let resolved = try? URL(
                    resolvingBookmarkData: bm,
                    options: [],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                ) else {
                    continue
                }
                let accessed = resolved.startAccessingSecurityScopedResource()
                let extResult = self.scanFolder(
                    resolved,
                    isExternal: true,
                    bookmarkData: bm,
                    currentShelf: resolved.lastPathComponent,
                    isDocumentsRoot: false
                )
                migrations.append(contentsOf: extResult.migrations)
                for b in extResult.books where !seenIDs.contains(b.id) {
                    seenIDs.insert(b.id)
                    found.append(b)
                }
                if accessed {
                    resolved.stopAccessingSecurityScopedResource()
                }
            }

            found.sort {
                $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }

            let uniqueEmpty = Array(Set(emptyList)).sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }

            DispatchQueue.main.async {
                var didMigrate = false
                for m in migrations where self.progressMap[m.to] == nil {
                    if let oldProg = self.progressMap[m.from] {
                        self.progressMap[m.to] = oldProg
                        didMigrate = true
                    }
                }
                if didMigrate {
                    self.saveProgress()
                }
                self.books = found
                self.emptyShelves = uniqueEmpty
                self.isScanning = false
            }
        }
    }

    private struct ScanResult {
        var books: [ComicBook] = []
        var emptyShelves: [String] = []
        var migrations: [(from: String, to: String)] = []
    }

    private func scanFolder(
        _ rootURL: URL,
        isExternal: Bool,
        bookmarkData: Data?,
        currentShelf: String,
        isDocumentsRoot: Bool
    ) -> ScanResult {
        var result = ScanResult()
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return result
        }

        for item in items {
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            let isDir = values?.isDirectory ?? false
            let ext = item.pathExtension.lowercased()

            if isDir {
                guard let subItems = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                    continue
                }
                let imgCount = subItems.filter { ZipReader.imageExtensions.contains($0.pathExtension.lowercased()) }.count
                if imgCount > 0 {
                    let bookID = ComicBook.stableID(for: item.path)
                    result.books.append(ComicBook(
                        id: bookID,
                        title: item.lastPathComponent,
                        url: item,
                        kind: .folder,
                        pageCount: imgCount,
                        fileSize: 0,
                        isExternalBookmark: isExternal,
                        bookmarkData: bookmarkData,
                        shelfName: currentShelf
                    ))
                } else {
                    let nextShelf = isDocumentsRoot ? item.lastPathComponent : currentShelf
                    let nested = scanFolder(
                        item,
                        isExternal: isExternal,
                        bookmarkData: bookmarkData,
                        currentShelf: nextShelf,
                        isDocumentsRoot: false
                    )
                    if isDocumentsRoot && nested.books.isEmpty {
                        result.emptyShelves.append(item.lastPathComponent)
                    }
                    result.books.append(contentsOf: nested.books)
                    result.migrations.append(contentsOf: nested.migrations)
                }
            } else if ext == "pdf" {
                let size = Int64(values?.fileSize ?? 0)
                let count = fastPDFPageCount(url: item)
                let legacyID = ComicBook.stableID(for: "\(item.lastPathComponent)|\(size)")
                let bookID = currentShelf.isEmpty
                    ? legacyID
                    : ComicBook.stableID(for: "\(currentShelf)|\(item.lastPathComponent)|\(size)")
                if bookID != legacyID {
                    result.migrations.append((from: legacyID, to: bookID))
                }
                result.books.append(ComicBook(
                    id: bookID,
                    title: item.deletingPathExtension().lastPathComponent,
                    url: item,
                    kind: .pdf,
                    pageCount: count,
                    fileSize: size,
                    isExternalBookmark: isExternal,
                    bookmarkData: bookmarkData,
                    shelfName: currentShelf
                ))
            } else if ext == "cbz" || ext == "zip" {
                let size = Int64(values?.fileSize ?? 0)
                let count = ZipReader(url: item, filterImagesOnly: true)?.entries.count ?? 0
                if count > 0 {
                    let legacyID = ComicBook.stableID(for: "\(item.lastPathComponent)|\(size)")
                    let bookID = currentShelf.isEmpty
                        ? legacyID
                        : ComicBook.stableID(for: "\(currentShelf)|\(item.lastPathComponent)|\(size)")
                    if bookID != legacyID {
                        result.migrations.append((from: legacyID, to: bookID))
                    }
                    result.books.append(ComicBook(
                        id: bookID,
                        title: item.deletingPathExtension().lastPathComponent,
                        url: item,
                        kind: .cbz,
                        pageCount: count,
                        fileSize: size,
                        isExternalBookmark: isExternal,
                        bookmarkData: bookmarkData,
                        shelfName: currentShelf
                    ))
                }
            }
        }
        return result
    }

    // MARK: - Shelf Management

    private func sanitizeShelfName(_ rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
    }

    @discardableResult
    func createShelf(named rawName: String) -> String? {
        let clean = sanitizeShelfName(rawName)
        guard !clean.isEmpty else { return nil }
        let folderURL = documentsDirectory.appendingPathComponent(clean, isDirectory: true)
        do {
            if !FileManager.default.fileExists(atPath: folderURL.path) {
                try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            }
            if !emptyShelves.contains(clean) && !books.contains(where: { $0.shelfName == clean }) {
                emptyShelves.append(clean)
            }
            statusMessage = "Đã tạo tủ truyện \"\(clean)\""
            rescan()
            return clean
        } catch {
            statusMessage = "Không thể tạo tủ truyện \"\(clean)\""
            return nil
        }
    }

    func renameShelf(oldName: String, newName rawNewName: String) {
        let cleanNew = sanitizeShelfName(rawNewName)
        guard !oldName.isEmpty, !cleanNew.isEmpty, oldName != cleanNew else { return }
        let fm = FileManager.default
        let oldURL = documentsDirectory.appendingPathComponent(oldName, isDirectory: true)
        let newURL = documentsDirectory.appendingPathComponent(cleanNew, isDirectory: true)

        guard fm.fileExists(atPath: oldURL.path) else {
            statusMessage = "Không tìm thấy thư mục tủ truyện cũ."
            return
        }
        guard !fm.fileExists(atPath: newURL.path) else {
            statusMessage = "Đã tồn tại tủ tên \"\(cleanNew)\"."
            return
        }

        do {
            try fm.moveItem(at: oldURL, to: newURL)
            // Migrate reading progress & thumbnails for local books in that shelf
            let affected = books.filter { $0.shelfName == oldName && !$0.isExternalBookmark }
            for b in affected {
                let newID = newBookID(for: b, inShelf: cleanNew, newURL: newURL.appendingPathComponent(b.url.lastPathComponent))
                migrateBookMetadata(from: b.id, to: newID)
            }
            saveProgress()
            statusMessage = "Đã đổi tên thành \"\(cleanNew)\""
            rescan()
        } catch {
            statusMessage = "Không thể đổi tên tủ truyện."
        }
    }

    func deleteShelf(name: String, deleteBooks: Bool) {
        guard !name.isEmpty else { return }
        let fm = FileManager.default
        let folderURL = documentsDirectory.appendingPathComponent(name, isDirectory: true)
        let localBooks = books.filter { $0.shelfName == name && !$0.isExternalBookmark }

        if deleteBooks {
            for b in localBooks {
                removeThumbnail(for: b.id)
                progressMap.removeValue(forKey: b.id)
            }
            saveProgress()
            try? fm.removeItem(at: folderURL)
            statusMessage = "Đã xóa tủ \"\(name)\""
            rescan()
        } else {
            for b in localBooks {
                let destURL = documentsDirectory.appendingPathComponent(b.url.lastPathComponent)
                guard destURL.standardizedFileURL != b.url.standardizedFileURL else { continue }
                if !fm.fileExists(atPath: destURL.path) {
                    if (try? fm.moveItem(at: b.url, to: destURL)) != nil {
                        let newID = newBookID(for: b, inShelf: "", newURL: destURL)
                        migrateBookMetadata(from: b.id, to: newID)
                    }
                }
            }
            saveProgress()
            try? fm.removeItem(at: folderURL)
            statusMessage = "Đã xóa tủ \"\(name)\" (giữ lại truyện)"
            rescan()
        }
    }

    func moveBooks(_ targetBooks: [ComicBook], toShelf destShelf: String) {
        let cleanDest = destShelf.isEmpty ? "" : sanitizeShelfName(destShelf)
        let fm = FileManager.default
        let destDir: URL
        if cleanDest.isEmpty {
            destDir = documentsDirectory
        } else {
            destDir = documentsDirectory.appendingPathComponent(cleanDest, isDirectory: true)
            if !fm.fileExists(atPath: destDir.path) {
                try? fm.createDirectory(at: destDir, withIntermediateDirectories: true)
            }
        }

        var movedCount = 0
        var skippedExternal = 0

        for book in targetBooks {
            if book.isExternalBookmark {
                skippedExternal += 1
                continue
            }
            if book.shelfName == cleanDest {
                continue
            }
            let destURL = destDir.appendingPathComponent(book.url.lastPathComponent)
            if destURL.standardizedFileURL == book.url.standardizedFileURL {
                continue
            }
            if fm.fileExists(atPath: destURL.path) {
                continue
            }
            do {
                try fm.moveItem(at: book.url, to: destURL)
                let newID = newBookID(for: book, inShelf: cleanDest, newURL: destURL)
                migrateBookMetadata(from: book.id, to: newID)
                movedCount += 1
            } catch {
                continue
            }
        }

        saveProgress()
        let shelfLabel = cleanDest.isEmpty ? "Chưa phân loại" : cleanDest
        if movedCount > 0 {
            statusMessage = "Đã chuyển \(movedCount) tập vào \"\(shelfLabel)\""
        } else if skippedExternal > 0 {
            statusMessage = "Truyện liên kết từ thư mục ngoài không thể di chuyển."
        } else {
            statusMessage = "Không có tập nào được chuyển."
        }
        rescan()
    }

    private func newBookID(for book: ComicBook, inShelf shelf: String, newURL: URL) -> String {
        switch book.kind {
        case .folder:
            return ComicBook.stableID(for: newURL.path)
        case .pdf, .cbz:
            let base = "\(book.url.lastPathComponent)|\(book.fileSize)"
            return shelf.isEmpty ? ComicBook.stableID(for: base) : ComicBook.stableID(for: "\(shelf)|\(base)")
        }
    }

    private func migrateBookMetadata(from oldID: String, to newID: String) {
        guard oldID != newID else { return }
        if let prog = progressMap.removeValue(forKey: oldID) {
            progressMap[newID] = prog
        }
        let oldThumb = thumbsDirectory.appendingPathComponent("\(oldID).jpg")
        let newThumb = thumbsDirectory.appendingPathComponent("\(newID).jpg")
        if FileManager.default.fileExists(atPath: oldThumb.path) && !FileManager.default.fileExists(atPath: newThumb.path) {
            try? FileManager.default.moveItem(at: oldThumb, to: newThumb)
        }
        if let mem = thumbMemory.object(forKey: oldID as NSString) {
            thumbMemory.setObject(mem, forKey: newID as NSString)
            thumbMemory.removeObject(forKey: oldID as NSString)
        }
    }

    private func removeThumbnail(for bookID: String) {
        let thumbPath = thumbsDirectory.appendingPathComponent("\(bookID).jpg")
        try? FileManager.default.removeItem(at: thumbPath)
        thumbMemory.removeObject(forKey: bookID as NSString)
    }

    /// Reads PDF page count quickly without decoding any page image data.
    private func fastPDFPageCount(url: URL) -> Int {
        guard let doc = PDFDocument(url: url) else { return 0 }
        return doc.pageCount
    }

    func importFiles(urls: [URL], intoShelf targetShelf: String? = nil) {
        guard !urls.isEmpty else { return }
        let cleanShelf = targetShelf.map { sanitizeShelfName($0) } ?? ""
        scanQueue.async { [weak self] in
            guard let self = self else { return }
            let fm = FileManager.default
            var importedCount = 0

            let destDir: URL
            if cleanShelf.isEmpty {
                destDir = self.documentsDirectory
            } else {
                destDir = self.documentsDirectory.appendingPathComponent(cleanShelf, isDirectory: true)
                if !fm.fileExists(atPath: destDir.path) {
                    try? fm.createDirectory(at: destDir, withIntermediateDirectories: true)
                }
            }

            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }

                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    if let bm = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                        var list = self.loadFolderBookmarks()
                        if !list.contains(bm) {
                            list.append(bm)
                            self.saveFolderBookmarks(list)
                            importedCount += 1
                        }
                    }
                    continue
                }

                let ext = url.pathExtension.lowercased()
                guard ext == "pdf" || ext == "cbz" || ext == "zip" else { continue }
                let dest = destDir.appendingPathComponent(url.lastPathComponent)
                if dest.standardizedFileURL == url.standardizedFileURL {
                    continue
                }
                do {
                    if fm.fileExists(atPath: dest.path) {
                        try fm.removeItem(at: dest)
                    }
                    try fm.copyItem(at: url, to: dest)
                    importedCount += 1
                } catch {
                    continue
                }
            }

            DispatchQueue.main.async {
                if importedCount > 0 {
                    if cleanShelf.isEmpty {
                        self.statusMessage = "Đã thêm \(importedCount) mục vào thư viện"
                    } else {
                        self.statusMessage = "Đã thêm \(importedCount) mục vào tủ \"\(cleanShelf)\""
                    }
                } else {
                    self.statusMessage = "Không có file hợp lệ để thêm"
                }
                self.rescan()
            }
        }
    }

    func handleOpenURL(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        guard ext == "pdf" || ext == "cbz" || ext == "zip" else { return }
        importFiles(urls: [url], intoShelf: nil)
    }

    func deleteBook(_ book: ComicBook) {
        guard !book.isExternalBookmark else {
            statusMessage = "Truyện liên kết từ thư mục ngoài — hãy xóa trong app Tệp."
            return
        }
        try? FileManager.default.removeItem(at: book.url)
        removeThumbnail(for: book.id)
        progressMap.removeValue(forKey: book.id)
        saveProgress()
        books.removeAll { $0.id == book.id }
    }

    func deleteBooks(_ targetBooks: [ComicBook]) {
        var count = 0
        for b in targetBooks where !b.isExternalBookmark {
            try? FileManager.default.removeItem(at: b.url)
            removeThumbnail(for: b.id)
            progressMap.removeValue(forKey: b.id)
            count += 1
        }
        let ids = Set(targetBooks.filter { !$0.isExternalBookmark }.map { $0.id })
        books.removeAll { ids.contains($0.id) }
        saveProgress()
        if count > 0 {
            statusMessage = "Đã xóa \(count) tập truyện"
        }
    }

    func loadThumbnail(for book: ComicBook, completion: @escaping (UIImage?) -> Void) {
        if let mem = thumbMemory.object(forKey: book.id as NSString) {
            completion(mem)
            return
        }

        let thumbURL = thumbsDirectory.appendingPathComponent("\(book.id).jpg")
        thumbQueue.async { [weak self] in
            guard let self = self else { return }
            if let diskData = try? Data(contentsOf: thumbURL),
               let img = UIImage(data: diskData) {
                self.thumbMemory.setObject(img, forKey: book.id as NSString)
                DispatchQueue.main.async { completion(img) }
                return
            }

            self.thumbSemaphore.wait()
            defer { self.thumbSemaphore.signal() }

            guard let doc = ComicDocumentFactory.open(book: book),
                  let thumb = doc.renderThumbnail(maxDimension: 420) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }

            if let jpeg = thumb.jpegData(compressionQuality: 0.78) {
                try? jpeg.write(to: thumbURL, options: .atomic)
            }
            self.thumbMemory.setObject(thumb, forKey: book.id as NSString)
            DispatchQueue.main.async { completion(thumb) }
        }
    }

    private func loadProgress() {
        guard let data = defaults.data(forKey: progressKey),
              let decoded = try? JSONDecoder().decode([String: ReadingProgress].self, from: data) else {
            return
        }
        progressMap = decoded
    }

    private func saveProgress() {
        guard let data = try? JSONEncoder().encode(progressMap) else { return }
        defaults.set(data, forKey: progressKey)
    }

    private func loadFolderBookmarks() -> [Data] {
        defaults.array(forKey: bookmarksKey) as? [Data] ?? []
    }

    private func saveFolderBookmarks(_ list: [Data]) {
        defaults.set(list, forKey: bookmarksKey)
    }
}
