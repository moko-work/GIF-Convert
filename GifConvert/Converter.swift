import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

typealias ProgressHandler = @Sendable (Double) -> Void

enum Converter {
    static func scaledSize(width: Int, height: Int, maxWidth: Int, even: Bool) -> (width: Int, height: Int) {
        var scale = 1.0
        if maxWidth > 0 && width > maxWidth {
            scale = Double(maxWidth) / Double(width)
        }
        var w = max(2, Int((Double(width) * scale).rounded()))
        var h = max(2, Int((Double(height) * scale).rounded()))
        if even {
            w -= w % 2
            h -= h % 2
        }
        return (max(2, w), max(2, h))
    }

    static func gifToVideo(item: PickedItem, options: ConvertOptions, progress: ProgressHandler) async throws -> ConvertResult {
        guard let source = CGImageSourceCreateWithURL(item.url as CFURL, nil) else {
            throw ConvertError.message("GIFを読み込めませんでした。")
        }
        let frameCount = CGImageSourceGetCount(source)
        guard frameCount > 0, let first = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ConvertError.message("GIFのフレームが見つかりません。")
        }
        var delays: [Double] = []
        for index in 0..<frameCount {
            delays.append(gifDelay(source: source, index: index))
        }
        let size = scaledSize(width: first.width, height: first.height, maxWidth: options.maxWidth, even: true)
        let output = try FileStore.resultURL(baseName: baseName(of: item.name), extension: "mp4")
        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        } catch {
            throw ConvertError.message("動画を作成できませんでした。")
        }
        let bitrate = min(25_000_000, max(1_000_000, size.width * size.height * 6))
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: size.width,
                kCVPixelBufferHeightKey as String: size.height,
            ]
        )
        guard writer.canAdd(input) else {
            throw ConvertError.message("動画を作成できませんでした。")
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw ConvertError.message("動画の書き込みを開始できませんでした。")
        }
        writer.startSession(atSourceTime: .zero)

        let totalFrames = frameCount * options.repeatCount
        var doneFrames = 0
        var timeMs = 0.0
        do {
            for _ in 0..<options.repeatCount {
                for index in 0..<frameCount {
                    try Task.checkCancellation()
                    guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
                    while !input.isReadyForMoreMediaData {
                        try Task.checkCancellation()
                        try await Task.sleep(nanoseconds: 10_000_000)
                    }
                    guard let buffer = makePixelBuffer(
                        image: image, width: size.width, height: size.height,
                        blackBackground: options.backgroundIsBlack, pool: adaptor.pixelBufferPool
                    ) else {
                        throw ConvertError.message("フレームを変換できませんでした。")
                    }
                    let time = CMTime(value: CMTimeValue(timeMs.rounded()), timescale: 1000)
                    if !adaptor.append(buffer, withPresentationTime: time) {
                        throw ConvertError.message("動画への書き込みに失敗しました。")
                    }
                    timeMs += delays[index] * 1000
                    doneFrames += 1
                    progress(Double(doneFrames) / Double(totalFrames))
                }
            }
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        input.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: output)
            throw ConvertError.message("動画の書き込みに失敗しました。")
        }
        return ConvertResult(url: output, isVideo: true)
    }

    private static func gifDelay(source: CGImageSource, index: Int) -> Double {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
            return 0.1
        }
        let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double
        let delay = unclamped ?? clamped ?? 0.1
        return max(delay, 0.02)
    }

    private static func makePixelBuffer(
        image: CGImage, width: Int, height: Int, blackBackground: Bool, pool: CVPixelBufferPool?
    ) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        if buffer == nil {
            CVPixelBufferCreate(
                nil, width, height, kCVPixelFormatType_32BGRA,
                [kCVPixelBufferCGImageCompatibilityKey: true,
                 kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary,
                &buffer
            )
        }
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        let shade: CGFloat = blackBackground ? 0 : 1
        context.setFillColor(red: shade, green: shade, blue: shade, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(image, in: aspectFitRect(
            imageWidth: image.width, imageHeight: image.height, width: width, height: height
        ))
        return buffer
    }

    static func aspectFitRect(imageWidth: Int, imageHeight: Int, width: Int, height: Int) -> CGRect {
        let scale = min(Double(width) / Double(imageWidth), Double(height) / Double(imageHeight))
        let w = Double(imageWidth) * scale
        let h = Double(imageHeight) * scale
        return CGRect(x: (Double(width) - w) / 2, y: (Double(height) - h) / 2, width: w, height: h)
    }

    static func videoDuration(url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return nil }
        let seconds = CMTimeGetSeconds(duration)
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    static func videoToGif(item: PickedItem, options: ConvertOptions, progress: ProgressHandler) async throws -> ConvertResult {
        let asset = AVURLAsset(url: item.url)
        let duration: CMTime
        let tracks: [AVAssetTrack]
        do {
            duration = try await asset.load(.duration)
            tracks = try await asset.loadTracks(withMediaType: .video)
        } catch {
            throw ConvertError.message("動画を読み込めませんでした。")
        }
        guard let track = tracks.first else {
            throw ConvertError.message("動画の映像が見つかりません。")
        }
        let durationSeconds = CMTimeGetSeconds(duration)
        guard durationSeconds.isFinite, durationSeconds > 0 else {
            throw ConvertError.message("動画の長さを取得できませんでした。")
        }
        let start = max(0, options.startSeconds)
        guard start < durationSeconds else {
            throw ConvertError.message("開始位置が動画の長さを超えています。")
        }
        let available = durationSeconds - start
        let length = options.lengthSeconds > 0 ? min(options.lengthSeconds, available) : available
        let frameCount = max(1, Int(length * Double(options.fps)))

        let naturalSize: CGSize
        let transform: CGAffineTransform
        do {
            naturalSize = try await track.load(.naturalSize)
            transform = try await track.load(.preferredTransform)
        } catch {
            throw ConvertError.message("動画の映像を取得できませんでした。")
        }
        let displaySize = naturalSize.applying(transform)
        let size = scaledSize(
            width: Int(abs(displaySize.width).rounded()),
            height: Int(abs(displaySize.height).rounded()),
            maxWidth: options.maxWidth, even: false
        )

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        // 許容誤差ゼロだと正確な時刻のフレームがない動画で取得に失敗しやすいため、半フレーム分許容する
        let tolerance = CMTime(seconds: 0.5 / Double(options.fps), preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        generator.maximumSize = CGSize(width: size.width, height: size.height)

        let output = try FileStore.resultURL(baseName: baseName(of: item.name), extension: "gif")
        guard let destination = CGImageDestinationCreateWithURL(
            output as CFURL, UTType.gif.identifier as CFString, frameCount, nil
        ) else {
            throw ConvertError.message("GIFを作成できませんでした。")
        }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        let frameProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: 1.0 / Double(options.fps),
                kCGImagePropertyGIFUnclampedDelayTime: 1.0 / Double(options.fps),
            ]
        ]

        do {
            var previousImage: CGImage?
            for index in 0..<frameCount {
                try Task.checkCancellation()
                let seconds = min(start + Double(index) / Double(options.fps), durationSeconds - 0.001)
                let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
                var image = await generateImage(generator: generator, at: time)
                if image == nil {
                    // 許容誤差を広げて一度だけ取り直す
                    generator.requestedTimeToleranceBefore = .positiveInfinity
                    generator.requestedTimeToleranceAfter = .positiveInfinity
                    image = await generateImage(generator: generator, at: time)
                    generator.requestedTimeToleranceBefore = tolerance
                    generator.requestedTimeToleranceAfter = tolerance
                }
                guard let image = image ?? previousImage else {
                    throw ConvertError.message("動画のフレームを取得できませんでした。")
                }
                previousImage = image
                let normalized = normalize(image: image, width: size.width, height: size.height) ?? image
                CGImageDestinationAddImage(destination, normalized, frameProperties as CFDictionary)
                progress(Double(index + 1) / Double(frameCount))
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: output)
            throw ConvertError.message("GIFの書き出しに失敗しました。")
        }
        return ConvertResult(url: output, isVideo: false)
    }

    private static func generateImage(generator: AVAssetImageGenerator, at time: CMTime) async -> CGImage? {
        await withCheckedContinuation { continuation in
            var resumed = false
            generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, image, _, _, _ in
                if !resumed {
                    resumed = true
                    continuation.resume(returning: image)
                }
            }
        }
    }

    private static func normalize(image: CGImage, width: Int, height: Int) -> CGImage? {
        if image.width == width && image.height == height { return image }
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(image, in: aspectFitRect(
            imageWidth: image.width, imageHeight: image.height, width: width, height: height
        ))
        return context.makeImage()
    }

    static func photosToGif(items: [PickedItem], options: ConvertOptions, progress: ProgressHandler) async throws -> ConvertResult {
        var images: [UIImage] = []
        for item in items {
            guard let image = UIImage(contentsOfFile: item.url.path) else {
                throw ConvertError.message("写真を読み込めませんでした: \(item.name)")
            }
            images.append(image)
        }
        guard let first = images.first else {
            throw ConvertError.message("写真が選ばれていません。")
        }
        let firstWidth = Int((first.size.width * first.scale).rounded())
        let firstHeight = Int((first.size.height * first.scale).rounded())
        let size = scaledSize(width: firstWidth, height: firstHeight, maxWidth: options.maxWidth, even: false)

        let output = try FileStore.resultURL(baseName: baseName(of: items[0].name), extension: "gif")
        guard let destination = CGImageDestinationCreateWithURL(
            output as CFURL, UTType.gif.identifier as CFString, images.count, nil
        ) else {
            throw ConvertError.message("GIFを作成できませんでした。")
        }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        let frameProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: options.photoInterval,
                kCGImagePropertyGIFUnclampedDelayTime: options.photoInterval,
            ]
        ]

        do {
            for (index, image) in images.enumerated() {
                try Task.checkCancellation()
                guard let frame = renderPhoto(image: image, width: size.width, height: size.height, options: options) else {
                    throw ConvertError.message("写真を変換できませんでした。")
                }
                CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
                progress(Double(index + 1) / Double(images.count))
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: output)
            throw ConvertError.message("GIFの書き出しに失敗しました。")
        }
        return ConvertResult(url: output, isVideo: false)
    }

    private static func renderPhoto(image: UIImage, width: Int, height: Int, options: ConvertOptions) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let rendered = renderer.image { context in
            let shade: CGFloat = options.backgroundIsBlack ? 0 : 1
            UIColor(red: shade, green: shade, blue: shade, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let imageWidth = image.size.width * image.scale
            let imageHeight = image.size.height * image.scale
            let scale = options.photoFitCover
                ? max(CGFloat(width) / imageWidth, CGFloat(height) / imageHeight)
                : min(CGFloat(width) / imageWidth, CGFloat(height) / imageHeight)
            let drawWidth = imageWidth * scale
            let drawHeight = imageHeight * scale
            image.draw(in: CGRect(
                x: (CGFloat(width) - drawWidth) / 2,
                y: (CGFloat(height) - drawHeight) / 2,
                width: drawWidth,
                height: drawHeight
            ))
        }
        return rendered.cgImage
    }

    static func thumbnail(url: URL, kind: ItemKind) async -> UIImage? {
        switch kind {
        case .gif, .photo:
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 400,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            return UIImage(cgImage: image)
        case .video:
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 400, height: 400)
            guard let image = await generateImage(generator: generator, at: .zero) else { return nil }
            return UIImage(cgImage: image)
        }
    }

    static func saveToPhotoLibrary(result: ConvertResult) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw ConvertError.message("写真アプリへの保存が許可されていません。設定アプリで許可してください。")
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                if result.isVideo {
                    _ = PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: result.url)
                } else {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, fileURL: result.url, options: nil)
                }
            } completionHandler: { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: error ?? ConvertError.message("写真アプリへ保存できませんでした。"))
                }
            }
        }
    }
}
