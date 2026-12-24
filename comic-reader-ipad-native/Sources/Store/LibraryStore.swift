import Foundation
import PDFKit
import UIKit

final class LibraryStore: ObservableObject {
    @Published var books: [ComicBook] = []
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
        guard let idx = books.firstIndex(where: { $0.id == current.id }), idx + 1 < books.count else {
            return nil
        }
        return books[idx + 1]
    }

    func previousBook(before current: ComicBook) -> ComicBook? {
        guard let idx = books.firstIndex(where: { $0.id == current.id }), idx > 0 else {
            return nil
        }
        return books[idx - 1]
    }

    func rescan() {
        isScanning = true
        let docsURL = documentsDirectory
        let savedBookmarks = loadFolderBookmarks()

        scanQueue.async { [weak self] in
            guard let self = self else { return }
            var found: [ComicBook] = []
            var seenIDs = Set<String>()

            // 1. Scan app Documents directory (exposed in Files & 3uTools)
            let localBooks = self.scanFolder(docsURL, isExternal: false, bookmarkData: nil)
            for b in localBooks where !seenIDs.contains(b.id) {
                seenIDs.insert(b.id)
                found.append(b)
            }

            // 2. Scan linked external folders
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
                let extBooks = self.scanFolder(resolved, isExternal: true, bookmarkData: bm)
                for b in extBooks where !seenIDs.contains(b.id) {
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

            DispatchQueue.main.async {
                self.books = found
                self.isScanning = false
            }
        }
    }

    private func scanFolder(_ rootURL: URL, isExternal: Bool, bookmarkData: Data?) -> [ComicBook] {
        var results: [ComicBook] = []
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return results
        }

        for item in items {
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            let isDir = values?.isDirectory ?? false
            let ext = item.pathExtension.lowercased()

            if isDir {
                // Check if folder directly contains images (one comic volume)
                if let subItems = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    let imgCount = subItems.filter { ZipReader.imageExtensions.contains($0.pathExtension.lowercased()) }.count
                    if imgCount > 0 {
                        let bookID = ComicBook.stableID(for: item.path)
                        results.append(ComicBook(
                            id: bookID,
                            title: item.lastPathComponent,
                            url: item,
                            kind: .folder,
                            pageCount: imgCount,
                            fileSize: 0,
                            isExternalBookmark: isExternal,
                            bookmarkData: bookmarkData
                        ))
                    } else {
                        // Recurse one level for grouped comic folders
                        results.append(contentsOf: scanFolder(item, isExternal: isExternal, bookmarkData: bookmarkData))
                    }
                }
            } else if ext == "pdf" {
                let size = Int64(values?.fileSize ?? 0)
                let count = fastPDFPageCount(url: item)
                let bookID = ComicBook.stableID(for: "\(item.lastPathComponent)|\(size)")
                results.append(ComicBook(
                    id: bookID,
                    title: item.deletingPathExtension().lastPathComponent,
                    url: item,
                    kind: .pdf,
                    pageCount: count,
                    fileSize: size,
                    isExternalBookmark: isExternal,
                    bookmarkData: bookmarkData
                ))
            } else if ext == "cbz" || ext == "zip" {
                let size = Int64(values?.fileSize ?? 0)
                let count = ZipReader(url: item, filterImagesOnly: true)?.entries.count ?? 0
                if count > 0 {
                    let bookID = ComicBook.stableID(for: "\(item.lastPathComponent)|\(size)")
                    results.append(ComicBook(
                        id: bookID,
                        title: item.deletingPathExtension().lastPathComponent,
                        url: item,
                        kind: .cbz,
                        pageCount: count,
                        fileSize: size,
                        isExternalBookmark: isExternal,
                        bookmarkData: bookmarkData
                    ))
                }
            }
        }
        return results
    }

    /// Reads PDF page count quickly without decoding any page image data.
    private func fastPDFPageCount(url: URL) -> Int {
        guard let doc = PDFDocument(url: url) else { return 0 }
        return doc.pageCount
    }

    func importFiles(urls: [URL]) {
        guard !urls.isEmpty else { return }
        scanQueue.async { [weak self] in
            guard let self = self else { return }
            let fm = FileManager.default
            var importedCount = 0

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
                let dest = self.documentsDirectory.appendingPathComponent(url.lastPathComponent)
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
                self.statusMessage = importedCount > 0 ? "Đã thêm \(importedCount) mục vào thư viện" : "Không có file hợp lệ để thêm"
                self.rescan()
            }
        }
    }

    func handleOpenURL(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        guard ext == "pdf" || ext == "cbz" || ext == "zip" else { return }
        importFiles(urls: [url])
    }

    func deleteBook(_ book: ComicBook) {
        guard !book.isExternalBookmark else {
            statusMessage = "Truyện liên kết từ thư mục ngoài — hãy xóa trong app Tệp."
            return
        }
        try? FileManager.default.removeItem(at: book.url)
        let thumbPath = thumbsDirectory.appendingPathComponent("\(book.id).jpg")
        try? FileManager.default.removeItem(at: thumbPath)
        thumbMemory.removeObject(forKey: book.id as NSString)
        progressMap.removeValue(forKey: book.id)
        saveProgress()
        books.removeAll { $0.id == book.id }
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
