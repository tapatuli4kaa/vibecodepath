import Foundation
import AVFoundation
import CoreImage
import QuartzCore

/// CALayer.render does not include AVSampleBufferDisplayLayer's video surface. For the duration
/// of an export, replace each displayed video with an ordinary bitmap layer in the same position.
/// Keeping it in the original parent preserves album clipping, masks, rotation and foreground UI.
final class MessageShotVideoSnapshot {
    private static let imageContext = CIContext(options: [.cacheIntermediates: false])
    private var replacements: [(video: CALayer, image: CALayer)] = []
    private(set) var hasUncapturedVideo = false

    init(rootLayer: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.prepare(layer: rootLayer)
        CATransaction.commit()
    }

    func restore() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for replacement in self.replacements {
            replacement.image.removeFromSuperlayer()
            replacement.video.isHidden = false
        }
        self.replacements.removeAll()
        CATransaction.commit()
    }

    private func prepare(layer: CALayer) {
        guard !layer.isHidden, layer.opacity > 0.0 else { return }
        if #available(iOS 17.4, macOS 14.4, *), let video = layer as? AVSampleBufferDisplayLayer, let parent = video.superlayer, let image = Self.displayedImage(video: video) {
            let replacement = CALayer()
            replacement.bounds = video.bounds
            replacement.anchorPoint = video.anchorPoint
            replacement.position = video.position
            replacement.transform = video.transform
            replacement.zPosition = video.zPosition
            replacement.opacity = video.opacity
            replacement.cornerRadius = video.cornerRadius
            replacement.masksToBounds = video.masksToBounds
            replacement.contents = image
            switch video.videoGravity {
            case .resizeAspectFill: replacement.contentsGravity = .resizeAspectFill
            case .resizeAspect: replacement.contentsGravity = .resizeAspect
            default: replacement.contentsGravity = .resize
            }
            parent.insertSublayer(replacement, above: video)
            video.isHidden = true
            self.replacements.append((video, replacement))
        } else {
            if layer is AVSampleBufferDisplayLayer {
                self.hasUncapturedVideo = true
            }
            for child in layer.sublayers ?? [] {
                self.prepare(layer: child)
            }
        }
    }

    @available(iOS 17.4, macOS 14.4, *)
    private static func displayedImage(video: AVSampleBufferDisplayLayer) -> CGImage? {
        // AVFoundation returns nil while the timebase is running. Freeze only while copying the
        // displayed buffer and restore the exact prior rate, including an already paused player.
        let timebase = video.controlTimebase ?? video.sampleBufferRenderer.timebase
        let rate = CMTimebaseGetRate(timebase)
        CMTimebaseSetRate(timebase, rate: 0.0)
        defer { CMTimebaseSetRate(timebase, rate: rate) }
        guard let buffer = video.sampleBufferRenderer.displayedPixelBuffer() else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        return Self.imageContext.createCGImage(image, from: image.extent)
    }
}
