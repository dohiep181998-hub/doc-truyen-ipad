import Compression
import Foundation

/// Pure-Swift random-access ZIP/CBZ reader backed by Apple's built-in Compression framework.
final class ZipReader {
    struct Entry {
        let name: String
        let compressionMethod: UInt16
        let compressedSize: UInt64
        let uncompressedSize: UInt64
        let localHeaderOffset: UInt64
    }

    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "webp", "gif", "bmp"]

    let url: URL
    private let fileHandle: FileHandle
    private(set) var entries: [Entry] = []

    init?(url: URL, filterImagesOnly: Bool = true) {
        self.url = url
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        self.fileHandle = handle
        guard parseCentralDirectory(filterImagesOnly: filterImagesOnly) else {
            try? handle.close()
            return nil
        }
    }

    deinit {
        try? fileHandle.close()
    }

    private func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    private func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }

    private func parseCentralDirectory(filterImagesOnly: Bool) -> Bool {
        guard let fileSize = try? fileHandle.seekToEnd(), fileSize >= 22 else {
            return false
        }

        let tailLength = min(fileSize, 65557)
        let tailOffset = fileSize - tailLength
        do {
            try fileHandle.seek(toOffset: tailOffset)
        } catch {
            return false
        }
        guard let tailData = try? fileHandle.read(upToCount: Int(tailLength)), tailData.count >= 22 else {
            return false
        }

        // Locate End of Central Directory signature: 0x06054b50
        var eocdIndex: Int?
        var idx = tailData.count - 22
        while idx >= 0 {
            if readUInt32LE(tailData, at: idx) == 0x06054b50 {
                eocdIndex = idx
                break
            }
            idx -= 1
        }
        guard let eocd = eocdIndex else {
            return false
        }

        let cdSize = UInt64(readUInt32LE(tailData, at: eocd + 12))
        let cdOffset = UInt64(readUInt32LE(tailData, at: eocd + 16))
        guard cdOffset < fileSize, cdSize > 0, cdOffset + cdSize <= fileSize else {
            return false
        }

        do {
            try fileHandle.seek(toOffset: cdOffset)
        } catch {
            return false
        }
        guard let cdData = try? fileHandle.read(upToCount: Int(cdSize)), cdData.count == Int(cdSize) else {
            return false
        }

        var parsed: [Entry] = []
        var cursor = 0
        while cursor + 46 <= cdData.count {
            guard readUInt32LE(cdData, at: cursor) == 0x02014b50 else {
                break
            }
            let method = readUInt16LE(cdData, at: cursor + 10)
            let compSize = UInt64(readUInt32LE(cdData, at: cursor + 20))
            let uncompSize = UInt64(readUInt32LE(cdData, at: cursor + 24))
            let nameLen = Int(readUInt16LE(cdData, at: cursor + 28))
            let extraLen = Int(readUInt16LE(cdData, at: cursor + 30))
            let commentLen = Int(readUInt16LE(cdData, at: cursor + 32))
            let localOffset = UInt64(readUInt32LE(cdData, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= cdData.count else { break }

            let nameSlice = cdData[(cdData.startIndex + nameStart)..<(cdData.startIndex + nameEnd)]
            let name = String(data: nameSlice, encoding: .utf8)
                ?? String(data: nameSlice, encoding: .isoLatin1)
                ?? ""

            cursor = nameEnd + extraLen + commentLen

            if name.isEmpty || name.hasSuffix("/") || name.contains("__MACOSX") {
                continue
            }
            if method != 0 && method != 8 {
                continue
            }
            if filterImagesOnly {
                let ext = (name as NSString).pathExtension.lowercased()
                if !ZipReader.imageExtensions.contains(ext) {
                    continue
                }
            }

            parsed.append(Entry(
                name: name,
                compressionMethod: method,
                compressedSize: compSize,
                uncompressedSize: uncompSize,
                localHeaderOffset: localOffset
            ))
        }

        parsed.sort {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        self.entries = parsed
        return !parsed.isEmpty
    }

    func extractData(at index: Int) -> Data? {
        guard index >= 0, index < entries.count else { return nil }
        let entry = entries[index]

        do {
            try fileHandle.seek(toOffset: entry.localHeaderOffset)
        } catch {
            return nil
        }
        guard let localHeader = try? fileHandle.read(upToCount: 30), localHeader.count == 30 else {
            return nil
        }
        guard readUInt32LE(localHeader, at: 0) == 0x04034b50 else {
            return nil
        }

        let nameLen = UInt64(readUInt16LE(localHeader, at: 26))
        let extraLen = UInt64(readUInt16LE(localHeader, at: 28))
        let dataOffset = entry.localHeaderOffset + 30 + nameLen + extraLen

        do {
            try fileHandle.seek(toOffset: dataOffset)
        } catch {
            return nil
        }
        guard entry.compressedSize <= UInt64(Int.max),
              let compressed = try? fileHandle.read(upToCount: Int(entry.compressedSize)),
              compressed.count == Int(entry.compressedSize) else {
            return nil
        }

        if entry.compressionMethod == 0 {
            return compressed
        }

        guard entry.compressionMethod == 8, entry.uncompressedSize > 0 else {
            return nil
        }

        let dstCapacity = Int(entry.uncompressedSize)
        var dstBuffer = [UInt8](repeating: 0, count: dstCapacity)
        let decodedSize: Int = compressed.withUnsafeBytes { srcRaw in
            guard let srcPtr = srcRaw.bindMemory(to: UInt8.self).baseAddress else {
                return 0
            }
            return compression_decode_buffer(
                &dstBuffer,
                dstCapacity,
                srcPtr,
                compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
        }

        guard decodedSize > 0 else { return nil }
        return Data(dstBuffer.prefix(decodedSize))
    }
}
