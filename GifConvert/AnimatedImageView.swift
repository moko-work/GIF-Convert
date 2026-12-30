import ImageIO
import SwiftUI
import UIKit

struct AnimatedImageView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        context.coordinator.load(url: url, into: view)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        if context.coordinator.currentURL != url {
            context.coordinator.load(url: url, into: view)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    static func dismantleUIView(_ view: UIImageView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        private(set) var currentURL: URL?
        private var frames: [UIImage] = []
        private var delays: [Double] = []
        private var index = 0
        private var timer: Timer?
        private weak var imageView: UIImageView?

        func load(url: URL, into view: UIImageView) {
            stop()
            currentURL = url
            imageView = view
            frames = []
            delays = []
            index = 0
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return }
            let count = CGImageSourceGetCount(source)
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 800,
            ]
            for i in 0..<count {
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, i, options as CFDictionary) else {
                    continue
                }
                frames.append(UIImage(cgImage: image))
                delays.append(delay(source: source, index: i))
            }
            guard !frames.isEmpty else { return }
            view.image = frames[0]
            if frames.count > 1 {
                scheduleNext()
            }
        }

        func stop() {
            timer?.invalidate()
            timer = nil
        }

        private func scheduleNext() {
            timer?.invalidate()
            let wait = delays.indices.contains(index) ? delays[index] : 0.1
            timer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
                guard let self, !self.frames.isEmpty else { return }
                self.index = (self.index + 1) % self.frames.count
                self.imageView?.image = self.frames[self.index]
                self.scheduleNext()
            }
        }

        private func delay(source: CGImageSource, index: Int) -> Double {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                  let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
                return 0.1
            }
            let value = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif[kCGImagePropertyGIFDelayTime] as? Double)
                ?? 0.1
            return max(value, 0.02)
        }
    }
}
