import Foundation
import UIKit
import UniformTypeIdentifiers

enum ItemKind {
    case gif
    case video
    case photo
}

struct PickedItem: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let kind: ItemKind
    var thumbnail: UIImage?
}

enum ConversionMode {
    case gifToVideo
    case videoToGif
    case photosToGif

    var label: String {
        switch self {
        case .gifToVideo: return "GIF → 動画"
        case .videoToGif: return "動画 → GIF"
        case .photosToGif: return "写真 → GIF"
        }
    }
}

struct ConvertOptions {
    var maxWidth: Int = 0
    var repeatCount: Int = 1
    var backgroundIsBlack: Bool = false
    var fps: Int = 30
    var startSeconds: Double = 0
    var lengthSeconds: Double = 0
    var photoInterval: Double = 0.1
    var photoFitCover: Bool = false
}

struct ConvertResult {
    let url: URL
    let isVideo: Bool
    var byteCount: Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }
}

enum ConvertError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

enum FileStore {
    static var importDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("GifConvertImports", isDirectory: true)
    }

    static var resultDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("GifConvertResults", isDirectory: true)
    }

    static func prepare(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static func importData(_ data: Data, name: String) throws -> URL {
        try prepare(importDirectory)
        let destination = importDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(name)
        try prepare(destination.deletingLastPathComponent())
        try data.write(to: destination)
        return destination
    }

    static func importFile(at url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try prepare(importDirectory)
        let destination = importDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(url.lastPathComponent)
        try prepare(destination.deletingLastPathComponent())
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    static func resultURL(baseName: String, extension ext: String) throws -> URL {
        try prepare(resultDirectory)
        let safe = baseName.isEmpty ? "output" : baseName
        return resultDirectory.appendingPathComponent("\(safe)-\(UUID().uuidString.prefix(8)).\(ext)")
    }

    static func cacheByteCount() -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: resultDirectory, includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    static func clearCache() {
        try? FileManager.default.removeItem(at: resultDirectory)
    }
}

func kind(of type: UTType?, fileName: String) -> ItemKind? {
    if let type {
        if type.conforms(to: .gif) { return .gif }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .image) { return .photo }
    }
    let ext = (fileName as NSString).pathExtension.lowercased()
    if ext == "gif" { return .gif }
    if ["mp4", "mov", "m4v", "avi", "mkv", "webm"].contains(ext) { return .video }
    if ["jpg", "jpeg", "png", "heic", "heif", "webp", "bmp", "tiff"].contains(ext) { return .photo }
    return nil
}

func baseName(of fileName: String) -> String {
    (fileName as NSString).deletingPathExtension
}
