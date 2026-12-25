import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UIKit

final class PageImageCache {
    private let document: ComicDocument
    private let cache = NSCache<NSString, UIImage>()
    private let renderQueue = DispatchQueue(
        label: "com.doctruyen.ipad.render",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let stateLock = NSLock()
    private var inFlight: [String: [(UIImage?) -> Void]] = [:]
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let ciLock = NSLock()

    private let maxDimension: CGFloat
    private var contrast: Double
    private var sharpness: Double
    private var invert: Bool

    init(
        document: ComicDocument,
        maxDimension: CGFloat = 1900,
        memoryLimitMB: Int = 180,
        contrast: Double = 1.05,
        sharpness: Double = 0.15,
        invert: Bool = false
    ) {
        self.document = document
        self.maxDimension = maxDimension
        self.contrast = contrast
        self.sharpness = sharpness
        self.invert = invert
        self.cache.totalCostLimit = max(32, memoryLimitMB) * 1024 * 1024
        self.cache.countLimit = memoryLimitMB >= 140 ? 28 : 16
    }

    var pageCount: Int {
        document.pageCount
    }

    func updateEnhancements(contrast: Double, sharpness: Double, invert: Bool) {
        stateLock.lock()
        let changed = abs(self.contrast - contrast) > 0.01
            || abs(self.sharpness - sharpness) > 0.01
            || self.invert != invert
        self.contrast = contrast
        self.sharpness = sharpness
        self.invert = invert
        stateLock.unlock()
        if changed {
            cache.removeAllObjects()
        }
    }

    private func cacheKey(for index: Int) -> String {
        stateLock.lock()
        let c = contrast
        let s = sharpness
        let inv = invert ? 1 : 0
        stateLock.unlock()
        return String(format: "%d_%.2f_%.2f_%d", index, c, s, inv)
    }

    func cachedImage(at index: Int) -> UIImage? {
        guard index >= 0, index < pageCount else { return nil }
        return cache.object(forKey: cacheKey(for: index) as NSString)
    }

    func loadPage(at index: Int, completion: @escaping (UIImage?) -> Void) {
        guard index >= 0, index < pageCount else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        let key = cacheKey(for: index)
        if let hit = cache.object(forKey: key as NSString) {
            DispatchQueue.main.async { completion(hit) }
            return
        }

        stateLock.lock()
        if var callbacks = inFlight[key] {
            callbacks.append(completion)
            inFlight[key] = callbacks
            stateLock.unlock()
            return
        }
        inFlight[key] = [completion]
        let curContrast = self.contrast
        let curSharpness = self.sharpness
        let curInvert = self.invert
        stateLock.unlock()

        renderQueue.async { [weak self] in
            guard let self = self else { return }
            let raw = self.document.renderPage(at: index, maxDimension: self.maxDimension)
            let finalImage = raw.flatMap {
                self.applyEnhancements(to: $0, contrast: curContrast, sharpness: curSharpness, invert: curInvert)
            }

            if let img = finalImage {
                let bytes = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
                self.cache.setObject(img, forKey: key as NSString, cost: max(1, bytes))
            }

            self.stateLock.lock()
            let callbacks = self.inFlight.removeValue(forKey: key) ?? []
            self.stateLock.unlock()

            DispatchQueue.main.async {
                for cb in callbacks {
                    cb(finalImage)
                }
            }
        }
    }

    func prefetch(around center: Int) {
        let low = max(0, center - 2)
        let high = min(pageCount - 1, center + 4)
        guard low <= high else { return }
        for idx in low...high where idx != center {
            if cachedImage(at: idx) == nil {
                loadPage(at: idx) { _ in }
            }
        }
    }

    func clearCache() {
        cache.removeAllObjects()
    }

    private func applyEnhancements(to image: UIImage, contrast: Double, sharpness: Double, invert: Bool) -> UIImage {
        let needsContrast = abs(contrast - 1.0) > 0.015
        let needsSharpness = sharpness > 0.02
        guard needsContrast || needsSharpness || invert, let cgImage = image.cgImage else {
            return image
        }

        ciLock.lock()
        defer { ciLock.unlock() }

        let base = CIImage(cgImage: cgImage)
        var output = base
        if needsContrast {
            let colorFilter = CIFilter.colorControls()
            colorFilter.inputImage = output
            colorFilter.contrast = Float(contrast)
            if let next = colorFilter.outputImage {
                output = next
            }
        }

        if needsSharpness {
            let sharpenFilter = CIFilter.sharpenLuminance()
            sharpenFilter.inputImage = output
            sharpenFilter.sharpness = Float(sharpness * 0.9)
            if let next = sharpenFilter.outputImage {
                output = next
            }
        }

        if invert {
            let invertFilter = CIFilter.colorInvert()
            invertFilter.inputImage = output
            if let next = invertFilter.outputImage {
                output = next
            }
        }

        guard let rendered = ciContext.createCGImage(output, from: base.extent) else {
            return image
        }
        return UIImage(cgImage: rendered, scale: image.scale, orientation: image.imageOrientation)
    }
}
