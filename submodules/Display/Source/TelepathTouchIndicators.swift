import Foundation
import UIKit

// Telepath: "Show touches".
/// Settings ▸ telepath ▸ "Show touches" (`TelepathFlags.showTouches`): a circle under every finger, with a short
/// fading trail while it moves, so a screen recording shows what was pressed. Display cannot see TelepathFlags
/// (TelegramCore), so TelegramUI sets `isEnabled` at launch and whenever the flags change.
///
/// The app's `UIApplication.sendEvent` override hands every event here *after* delivering it, so touches are
/// never taken, delayed or hit-tested by anything of ours: the indicators are plain `CALayer`s, which UIKit's
/// hit testing never sees. Each indicator is drawn in the window the touch belongs to, in a container layer on
/// top of that window's layers (`zPosition`), which also covers the keyboard window's in-process overlays. The
/// system keyboard's keys are drawn and touched in another process, so the app never sees those touches, and
/// an app window can never draw above the keyboard.
///
/// Main thread only. With the switch off the hook is one static `Bool` read per event.
public enum TelepathTouchIndicators {
    public static var isEnabled: Bool = false {
        didSet {
            if oldValue && !isEnabled {
                TelepathTouchIndicatorsRenderer.shared?.removeAll()
                TelepathTouchIndicatorsRenderer.shared = nil
            }
        }
    }

    @inline(__always)
    public static func handle(_ event: UIEvent) {
        if !self.isEnabled || event.type != .touches {
            return
        }
        let renderer: TelepathTouchIndicatorsRenderer
        if let current = TelepathTouchIndicatorsRenderer.shared {
            renderer = current
        } else {
            renderer = TelepathTouchIndicatorsRenderer()
            TelepathTouchIndicatorsRenderer.shared = renderer
        }
        renderer.handle(event)
    }
}

private final class TelepathTouchIndicatorsRenderer {
    static var shared: TelepathTouchIndicatorsRenderer?

    private static let circleSize: CGFloat = 38.0
    private static let circleColor = UIColor(white: 0.5, alpha: 0.45).cgColor
    private static let circleBorderColor = UIColor(white: 1.0, alpha: 0.9).cgColor
    private static let trailColor = UIColor(white: 0.5, alpha: 0.4).cgColor
    private static let trailWidth: CGFloat = 10.0
    private static let trailDuration: Double = 0.35
    private static let fadeOutDuration: Double = 0.3
    /// The trail grows by one segment once the finger has moved this far, so a resting finger adds nothing.
    private static let trailStep: CGFloat = 2.0

    private final class Indicator {
        weak var touch: UITouch?
        let circle: CALayer
        weak var container: CALayer?
        var lastTrailPoint: CGPoint

        init(touch: UITouch, circle: CALayer, container: CALayer, point: CGPoint) {
            self.touch = touch
            self.circle = circle
            self.container = container
            self.lastTrailPoint = point
        }
    }

    private final class WindowContainer {
        weak var window: UIWindow?
        let layer: CALayer

        init(window: UIWindow, layer: CALayer) {
            self.window = window
            self.layer = layer
        }
    }

    private var indicators: [ObjectIdentifier: Indicator] = [:]
    private var containers: [ObjectIdentifier: WindowContainer] = [:]

    func handle(_ event: UIEvent) {
        guard let touches = event.allTouches, !touches.isEmpty || !self.indicators.isEmpty else {
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for touch in touches {
            guard let window = touch.window else {
                continue
            }
            let id = ObjectIdentifier(touch)
            let point = touch.location(in: window)
            let existing: Indicator?
            if let indicator = self.indicators[id], indicator.touch === touch {
                existing = indicator
            } else {
                existing = nil
            }

            switch touch.phase {
            case .began, .moved, .stationary:
                let indicator: Indicator
                if let existing {
                    indicator = existing
                } else {
                    // A touch already down when the switch was turned on gets its circle at its next move.
                    indicator = self.beginIndicator(touch: touch, window: window, point: point)
                    self.indicators[id] = indicator
                }
                if touch.phase == .moved {
                    self.move(indicator, to: point)
                }
            case .ended, .cancelled:
                if let existing {
                    existing.circle.position = point
                    self.finish(existing)
                    self.indicators[id] = nil
                }
            default:
                break
            }
        }

        // Touches that went away without an ended or cancelled event reaching us.
        for (id, indicator) in self.indicators {
            let isGone: Bool
            if let touch = indicator.touch {
                isGone = touch.phase == .ended || touch.phase == .cancelled
            } else {
                isGone = true
            }
            if isGone {
                self.finish(indicator)
                self.indicators[id] = nil
            }
        }
        for (id, container) in self.containers where container.window == nil {
            container.layer.removeFromSuperlayer()
            self.containers[id] = nil
        }

        CATransaction.commit()
    }

    func removeAll() {
        for (_, container) in self.containers {
            container.layer.removeFromSuperlayer()
        }
        self.containers.removeAll()
        self.indicators.removeAll()
    }

    private func container(for window: UIWindow) -> CALayer {
        let id = ObjectIdentifier(window)
        if let container = self.containers[id], container.window === window {
            if container.layer.superlayer !== window.layer {
                window.layer.addSublayer(container.layer)
            }
            container.layer.frame = window.layer.bounds
            return container.layer
        }
        let layer = CALayer()
        layer.name = "TelepathTouchIndicators"
        // Above every view of the window, whatever is added to it later: siblings are drawn in zPosition order.
        layer.zPosition = 1.0e9
        layer.frame = window.layer.bounds
        window.layer.addSublayer(layer)
        self.containers[id] = WindowContainer(window: window, layer: layer)
        return layer
    }

    private func beginIndicator(touch: UITouch, window: UIWindow, point: CGPoint) -> Indicator {
        let container = self.container(for: window)
        let size = TelepathTouchIndicatorsRenderer.circleSize

        let circle = CALayer()
        circle.bounds = CGRect(origin: CGPoint(), size: CGSize(width: size, height: size))
        circle.position = point
        circle.cornerRadius = size / 2.0
        circle.backgroundColor = TelepathTouchIndicatorsRenderer.circleColor
        circle.borderColor = TelepathTouchIndicatorsRenderer.circleBorderColor
        circle.borderWidth = 2.0
        circle.shadowColor = UIColor.black.cgColor
        circle.shadowOpacity = 0.25
        circle.shadowRadius = 3.0
        circle.shadowOffset = CGSize()
        circle.shadowPath = UIBezierPath(ovalIn: circle.bounds).cgPath
        container.addSublayer(circle)

        let appear = CABasicAnimation(keyPath: "transform.scale")
        appear.fromValue = 0.6 as NSNumber
        appear.toValue = 1.0 as NSNumber
        appear.duration = 0.12
        appear.timingFunction = CAMediaTimingFunction(name: .easeOut)
        circle.add(appear, forKey: "appear")

        return Indicator(touch: touch, circle: circle, container: container, point: point)
    }

    private func move(_ indicator: Indicator, to point: CGPoint) {
        indicator.circle.position = point

        let from = indicator.lastTrailPoint
        let dx = point.x - from.x
        let dy = point.y - from.y
        if dx * dx + dy * dy < TelepathTouchIndicatorsRenderer.trailStep * TelepathTouchIndicatorsRenderer.trailStep {
            return
        }
        indicator.lastTrailPoint = point
        guard let container = indicator.container else {
            return
        }

        let path = CGMutablePath()
        path.move(to: from)
        path.addLine(to: point)

        let segment = CAShapeLayer()
        segment.frame = container.bounds
        segment.path = path
        segment.fillColor = nil
        segment.strokeColor = TelepathTouchIndicatorsRenderer.trailColor
        segment.lineWidth = TelepathTouchIndicatorsRenderer.trailWidth
        segment.lineCap = .round
        container.insertSublayer(segment, below: indicator.circle)

        TelepathTouchIndicatorsRenderer.fadeOut(segment, duration: TelepathTouchIndicatorsRenderer.trailDuration, scale: nil)
    }

    private func finish(_ indicator: Indicator) {
        TelepathTouchIndicatorsRenderer.fadeOut(indicator.circle, duration: TelepathTouchIndicatorsRenderer.fadeOutDuration, scale: 0.7)
    }

    private static func fadeOut(_ layer: CALayer, duration: Double, scale: CGFloat?) {
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            layer.removeFromSuperlayer()
        }
        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
        layer.opacity = 0.0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = fromOpacity as NSNumber
        fade.toValue = 0.0 as NSNumber
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        layer.add(fade, forKey: "fadeOut")
        if let scale {
            layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
            let shrink = CABasicAnimation(keyPath: "transform.scale")
            shrink.fromValue = 1.0 as NSNumber
            shrink.toValue = scale as NSNumber
            shrink.duration = duration
            shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
            layer.add(shrink, forKey: "shrink")
        }
        CATransaction.commit()
    }
}
