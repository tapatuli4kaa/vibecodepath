import Foundation
import UIKit
import AsyncDisplayKit
import Display
import AppBundle

// Telepath: "snow in chats": snow falling over the chat wallpaper, below the messages.
///
/// Every flake is its own layer with endless Core Animation animations: a fall from above the top edge to below the
/// bottom one, a sideways sway, and a slow turn for the larger flakes. The render server runs them, so nothing happens on
/// the main thread per frame, scrolling the chat is not slowed down, and the motion follows the display's refresh rate.
/// Each flake starts somewhere along its fall, so a chat opens with the screen already full of snow.
///
/// (An emitter layer was tried first: its emission angle sent the flakes up, out of the screen, and only a few came back
/// down near the top. Explicit animations leave no such ambiguity.)
///
/// Most flakes are soft dots; about one in five uses the snowflake icon. Off with Reduce Motion; half as dense
/// while the phone saves power or is hot. The number of flakes follows the area, so a large screen is as snowy as a phone.
final class TelepathChatSnowfallNode: ASDisplayNode {
    private static let referenceArea: CGFloat = 390.0 * 844.0

    private let containerLayer: CALayer
    private var currentSize: CGSize?
    private var currentIsDark: Bool?
    private var currentReduced: Bool?

    override init() {
        self.containerLayer = CALayer()

        super.init()

        self.isLayerBacked = true
        self.isUserInteractionEnabled = false
        self.layer.addSublayer(self.containerLayer)
    }

    func update(size: CGSize, isDark: Bool) {
        self.containerLayer.frame = CGRect(origin: CGPoint(), size: size)

        let isReduced = UIAccessibility.isReduceMotionEnabled
        let sizeChanged = self.currentSize.map { abs($0.width - size.width) > 1.0 || abs($0.height - size.height) > 1.0 } ?? true
        if !sizeChanged && self.currentIsDark == isDark && self.currentReduced == isReduced {
            return
        }
        self.currentSize = size
        self.currentIsDark = isDark
        self.currentReduced = isReduced

        self.containerLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        if isReduced || size.width <= 0.0 || size.height <= 0.0 {
            return
        }

        var density = max(0.5, min(2.5, size.width * size.height / TelepathChatSnowfallNode.referenceArea))
        if TelepathPowerState.isSaving {
            density *= 0.5
        }
        let color: UIColor = isDark ? UIColor(white: 1.0, alpha: 1.0) : UIColor(rgb: 0xa9c8ea)

        let dotCount = Int(70.0 * density)
        let flakeCount = Int(16.0 * density)
        let now = CACurrentMediaTime()

        // Tinted once per theme: a mask per flake would render every one of them offscreen.
        let dotImage = TelepathChatSnowfallNode.dotImage.flatMap { generateTintedImage(image: $0, color: color)?.cgImage }
        let flakeImage = TelepathChatSnowfallNode.flakeImage.flatMap { generateTintedImage(image: $0, color: color)?.cgImage }

        if let dotImage {
            for _ in 0 ..< dotCount {
                let diameter = CGFloat.random(in: 3.0 ... 9.0)
                // Larger flakes are nearer: they fall faster and are brighter.
                let nearness = (diameter - 3.0) / 6.0
                self.addFlake(
                    contents: dotImage,
                    side: diameter,
                    opacity: Float(0.45 + 0.5 * nearness),
                    fallDuration: Double(size.height / (28.0 + 40.0 * nearness)),
                    spins: false,
                    size: size,
                    now: now
                )
            }
        }
        if let flakeImage {
            for _ in 0 ..< flakeCount {
                let side = CGFloat.random(in: 11.0 ... 22.0)
                let nearness = (side - 11.0) / 11.0
                self.addFlake(
                    contents: flakeImage,
                    side: side,
                    opacity: Float(0.6 + 0.35 * nearness),
                    fallDuration: Double(size.height / (30.0 + 30.0 * nearness)),
                    spins: true,
                    size: size,
                    now: now
                )
            }
        }
    }

    private func addFlake(contents: CGImage, side: CGFloat, opacity: Float, fallDuration: Double, spins: Bool, size: CGSize, now: CFTimeInterval) {
        let flake = CALayer()
        flake.contents = contents
        flake.bounds = CGRect(origin: CGPoint(), size: CGSize(width: side, height: side))
        flake.position = CGPoint(x: CGFloat.random(in: 0.0 ... size.width), y: -side)
        flake.opacity = opacity
        flake.contentsScale = UIScreenScale

        let fall = CABasicAnimation(keyPath: "position.y")
        fall.fromValue = -side
        fall.toValue = size.height + side
        fall.duration = fallDuration
        fall.repeatCount = .infinity
        fall.timingFunction = CAMediaTimingFunction(name: .linear)
        // Already partway down at the start, so the screen opens full.
        fall.beginTime = now - Double.random(in: 0.0 ... fallDuration)
        fall.isRemovedOnCompletion = false
        flake.add(fall, forKey: "fall")

        let amplitude = CGFloat.random(in: 6.0 ... 18.0)
        let sway = CAKeyframeAnimation(keyPath: "position.x")
        sway.values = [0.0, amplitude, 0.0, -amplitude, 0.0]
        sway.isAdditive = true
        sway.duration = Double.random(in: 3.5 ... 7.0)
        sway.repeatCount = .infinity
        sway.calculationMode = .cubic
        sway.beginTime = now - Double.random(in: 0.0 ... sway.duration)
        sway.isRemovedOnCompletion = false
        flake.add(sway, forKey: "sway")

        if spins {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            let direction: Double = Bool.random() ? 1.0 : -1.0
            spin.fromValue = 0.0
            spin.toValue = direction * Double.pi * 2.0
            spin.duration = Double.random(in: 6.0 ... 14.0)
            spin.repeatCount = .infinity
            spin.timingFunction = CAMediaTimingFunction(name: .linear)
            spin.isRemovedOnCompletion = false
            flake.add(spin, forKey: "spin")
        }

        // Slow snow looks the same at 60 Hz: without a cap a ProMotion screen would stay at 120 Hz while it falls.
        if #available(iOS 15.0, *) {
            let frameRate = CAFrameRateRange(minimum: 30.0, maximum: 60.0, preferred: 60.0)
            for key in flake.animationKeys() ?? [] {
                if let animation = flake.animation(forKey: key)?.copy() as? CAAnimation {
                    animation.preferredFrameRateRange = frameRate
                    flake.add(animation, forKey: key)
                }
            }
        }

        self.containerLayer.addSublayer(flake)
    }

    /// A soft round flake: opaque in the middle, fading out at the edge.
    private static let dotImage: UIImage? = {
        return generateImage(CGSize(width: 12.0, height: 12.0), rotatedContext: { size, context in
            context.clear(CGRect(origin: CGPoint(), size: size))
            let colors = [UIColor(white: 1.0, alpha: 1.0).cgColor, UIColor(white: 1.0, alpha: 0.7).cgColor, UIColor(white: 1.0, alpha: 0.0).cgColor] as CFArray
            var locations: [CGFloat] = [0.0, 0.5, 1.0]
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: &locations) else {
                return
            }
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            context.drawRadialGradient(gradient, startCenter: center, startRadius: 0.0, endCenter: center, endRadius: size.width * 0.5, options: [])
        })
    }()

    private static let flakeImage: UIImage? = {
        return UIImage(bundleImageName: "TelepathSnowflake")
    }()
}
