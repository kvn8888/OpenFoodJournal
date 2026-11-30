import Foundation
import ImageIO
import UniformTypeIdentifiers

/// On-disk budgets count encoded payload bytes. Files are disposable and ordered by capture date.
actor AssistantPhotoCache {
    let root: URL
    let thumbnailBudget: Int
    let photoBudget: Int

    init(root: URL, thumbnailBudget: Int = 5_000_000, photoBudget: Int = 3_000_000) {
        self.root = root
        self.thumbnailBudget = thumbnailBudget
        self.photoBudget = photoBudget
    }

    nonisolated static func jpeg(_ data: Data, pixels: Int, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
              ] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }

    func cached(_ id: UUID, thumbnail: Bool) -> Data? {
        let folder = directory(thumbnail)
        for tier in thumbnail ? ["large", "medium", "small"] : ["photo"] {
            let file = folder.appendingPathComponent(id.uuidString).appendingPathExtension(tier)
            if let data = try? Data(contentsOf: file) { return data }
        }
        return nil
    }

    /// Return the requested pixels even when this file is too old to keep.
    func putThumbnail(_ data: Data, id: UUID, date: Date) -> Data? {
        if let hit = cached(id, thumbnail: true) { return hit }
        guard let bytes = Self.jpeg(data, pixels: 720, quality: 0.79) else { return nil }
        do {
            try write(bytes, id: id, tier: "large", date: date, thumbnail: true)
            var total = 0
            for (rank, file) in files(true).enumerated() {
                let tier = rank < 8 ? "large" : rank < 32 ? "medium" : "small"
                var current = file
                if file.pathExtension != tier,
                   (file.pathExtension == "large" || tier == "small"),
                   let old = try? Data(contentsOf: file),
                   let smaller = Self.jpeg(old, pixels: tier == "medium" ? 320 : 128, quality: tier == "medium" ? 0.64 : 0.46),
                   smaller.count < old.count {
                    let next = file.deletingPathExtension().appendingPathExtension(tier)
                    let stamp = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? date
                    try smaller.write(to: next, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    try FileManager.default.setAttributes([.modificationDate: stamp], ofItemAtPath: next.path)
                    try FileManager.default.removeItem(at: file)
                    current = next
                }
                try trim(current, total: &total, limit: thumbnailBudget)
            }
        } catch { /* Cache failure never invalidates the source. */ }
        return cached(id, thumbnail: true) ?? bytes
    }

    func putPhoto(_ data: Data, id: UUID, date: Date) {
        guard data.count <= photoBudget else { return }
        do {
            try write(data, id: id, tier: "photo", date: date, thumbnail: false)
            var total = 0
            for file in files(false) { try trim(file, total: &total, limit: photoBudget) }
        } catch { /* The verified cloud record is still available. */ }
    }

    func remove(_ id: UUID) {
        for folder in [true, false] {
            for file in files(folder) where file.deletingPathExtension().lastPathComponent == id.uuidString {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func directory(_ thumbnail: Bool) -> URL {
        root.appendingPathComponent(thumbnail ? "Thumbnails" : "Photos", isDirectory: true)
    }

    private func files(_ thumbnail: Bool) -> [URL] {
        let key = URLResourceKey.contentModificationDateKey
        let files = (try? FileManager.default.contentsOfDirectory(at: directory(thumbnail), includingPropertiesForKeys: [key, .fileSizeKey], options: .skipsHiddenFiles)) ?? []
        let dated: [(url: URL, date: Date)] = files.map { url in
            let values = try? url.resourceValues(forKeys: [key])
            return (url, values?.contentModificationDate ?? Date.distantPast)
        }
        return dated.sorted { lhs, rhs in
            if lhs.date == rhs.date { return lhs.url.lastPathComponent < rhs.url.lastPathComponent }
            return lhs.date > rhs.date
        }.map(\.url)
    }

    private func write(_ data: Data, id: UUID, tier: String, date: Date, thumbnail: Bool) throws {
        let folder = directory(thumbnail)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(id.uuidString).appendingPathExtension(tier)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }

    private func trim(_ file: URL, total: inout Int, limit: Int) throws {
        total += try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        if total > limit { try FileManager.default.removeItem(at: file) }
    }
}
