import Foundation

/// Export density is independent of the screen and of the preview's fitting transform.
enum MessageShotImageQuality {
    static let renderScale: CGFloat = 4.0

    static func exportScale(requested: CGFloat, size: CGSize) -> CGFloat {
        let maximumPixels: CGFloat = 24_000_000.0
        let maximumSide: CGFloat = 16_000.0
        // Do not clamp to 1x: exceptionally long shots need a smaller scale to respect both limits.
        return min(requested, sqrt(maximumPixels / size.width / size.height), maximumSide / max(size.width, size.height))
    }
}

/// The widest a shot lays its messages out: a large phone's chat. A shot is a picture of messages
/// to send around, so it keeps a phone's proportions on every screen.
let messageShotMaximumRenderWidth: CGFloat = 440.0

/// The width a shot lays its messages out at: the sheet's, at least 320pt, never wider than
/// the window (a tablet window may hold several columns) or `messageShotMaximumRenderWidth`.
func messageShotRenderWidth(windowWidth: CGFloat?, availableWidth: CGFloat) -> CGFloat {
    return max(320.0, min(windowWidth ?? availableWidth, availableWidth, messageShotMaximumRenderWidth))
}
