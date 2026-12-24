import Foundation
import PDFKit
import UIKit

protocol ComicDocument: AnyObject {
    var pageCount: Int { get }
    func renderPage(at index: Int, maxDimension: CGFloat) -> UIImage?
    func renderThumbnail(maxDimension: CGFloat) -> UIImage?
}

extension ComicDocument {
    func renderThumbnail(maxDimension: CGFloat) -> UIImage? {
        renderPage(at: 0, maxDimension: maxDimension)
    }
}

final class PDFComicDocument: ComicDocument {
    private let document: PDFDocument
    private let queue = DispatchQueue(label: "com.doctruyen.ipad.pdf", qos: .userInitiated)
    private let scopedURL: URL?
    let pageCount: Int

    init?(url: URL, needsSecurityScope: Bool = false) {
        let accessed = needsSecurityScope ? url.startAccessingSecurityScopedResource() : false
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else {
            if accessed { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        self.document = doc
        self.pageCount = doc.pageCount
        self.scopedURL = accessed ? url : nil
    }

    deinit {
        scopedURL?.stopAccessingSecurityScopedResource()
    }

    func renderPage(at index: Int, maxDimension: CGFloat) -> UIImage? {
        guard index >= 0, index < pageCount else { return nil }
        return queue.sync {
            autoreleasepool {
                guard let page = document.page(at: index) else { return nil }
                let rawBounds = page.bounds(for: .mediaBox)
                let rotation = ((page.rotation % 360) + 360) % 360
                let pageWidth = (rotation == 90 || rotation == 270) ? rawBounds.height : rawBounds.width
                let pageHeight = (rotation == 90 || rotation == 270) ? rawBounds.width : rawBounds.height
                guard pageWidth > 0, pageHeight > 0 else { return nil }

                let scale = maxDimension / max(pageWidth, pageHeight)
                let targetSize = CGSize(
                    width: max(1, (pageWidth * scale).rounded()),
                    height: max(1, (pageHeight * scale).rounded())
                )

                let format = UIGraphicsImageRendererFormat()
                format.scale = 1.0
                format.opaque = true
                let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
                return renderer.image { ctx in
                    UIColor.white.setFill()
                    ctx.fill(CGRect(origin: .zero, size: targetSize))
                    let thumb = page.thumbnail(of: targetSize, for: .mediaBox)
                    thumb.draw(in: CGRect(origin: .zero, size: targetSize))
                }
            }
        }
    }
}

final class CBZComicDocument: ComicDocument {
    private let reader: ZipReader
    private let queue = DispatchQueue(label: "com.doctruyen.ipad.cbz", qos: .userInitiated)
    private let scopedURL: URL?
    let pageCount: Int

    init?(url: URL, needsSecurityScope: Bool = false) {
        let accessed = needsSecurityScope ? url.startAccessingSecurityScopedResource() : false
        guard let zip = ZipReader(url: url, filterImagesOnly: true), !zip.entries.isEmpty else {
            if accessed { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        self.reader = zip
        self.pageCount = zip.entries.count
        self.scopedURL = accessed ? url : nil
    }

    deinit {
        scopedURL?.stopAccessingSecurityScopedResource()
    }

    func renderPage(at index: Int, maxDimension: CGFloat) -> UIImage? {
        guard index >= 0, index < pageCount else { return nil }
        return queue.sync {
            autoreleasepool {
                guard let data = reader.extractData(at: index),
                      let image = UIImage(data: data) else {
                    return nil
                }
                return ComicImageScaler.downscaleIfNeeded(image, maxDimension: maxDimension)
            }
        }
    }
}

final class FolderComicDocument: ComicDocument {
    private let imageURLs: [URL]
    private let scopedURL: URL?
    let pageCount: Int

    init?(url: URL, needsSecurityScope: Bool = false) {
        let accessed = needsSecurityScope ? url.startAccessingSecurityScopedResource() : false
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            if accessed { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        let filtered = items
            .filter { ZipReader.imageExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !filtered.isEmpty else {
            if accessed { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        self.imageURLs = filtered
        self.pageCount = filtered.count
        self.scopedURL = accessed ? url : nil
    }

    deinit {
        scopedURL?.stopAccessingSecurityScopedResource()
    }

    func renderPage(at index: Int, maxDimension: CGFloat) -> UIImage? {
        guard index >= 0, index < pageCount else { return nil }
        return autoreleasepool {
            guard let data = try? Data(contentsOf: imageURLs[index]),
                  let image = UIImage(data: data) else {
                return nil
            }
            return ComicImageScaler.downscaleIfNeeded(image, maxDimension: maxDimension)
        }
    }
}

enum ComicImageScaler {
    static func downscaleIfNeeded(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let maxSide = max(image.size.width, image.size.height)
        guard maxSide > maxDimension, maxSide > 0 else {
            return image
        }
        let scale = maxDimension / maxSide
        let targetSize = CGSize(
            width: max(1, (image.size.width * scale).rounded()),
            height: max(1, (image.size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

enum ComicDocumentFactory {
    static func resolveURL(for book: ComicBook) -> (url: URL, scoped: Bool) {
        if let data = book.bookmarkData {
            var isStale = false
            if let resolved = try? URL(
                resolvingBookmarkData: data,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                return (resolved, true)
            }
        }
        return (book.url, book.isExternalBookmark)
    }

    static func open(book: ComicBook) -> ComicDocument? {
        let target = resolveURL(for: book)
        switch book.kind {
        case .pdf:
            return PDFComicDocument(url: target.url, needsSecurityScope: target.scoped)
        case .cbz:
            return CBZComicDocument(url: target.url, needsSecurityScope: target.scoped)
        case .folder:
            return FolderComicDocument(url: target.url, needsSecurityScope: target.scoped)
        }
    }
}
