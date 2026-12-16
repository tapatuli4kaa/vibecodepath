import AsyncDisplayKit
import UIKit

/// Adapts the original frame without stretching its corners or central ornaments.
final class MessageShotFrameNode: ASDisplayNode {
    private struct Piece {
        let column: Int
        let row: Int
        let layer: CALayer
    }

    /// The most the frame adds around the content, in points: the gold at its full size.
    static let maximumInsets = CGSize(width: 145.0 * 0.4, height: 160.0 * 0.4)

    private var pieces: [Piece] = []

    init?(image: UIImage) {
        guard let source = image.cgImage, source.width == 722, source.height == 534 else {
            return nil
        }
        super.init()
        self.isUserInteractionEnabled = false

        // Five bands preserve both corners and the ornament in the middle of each edge.
        // Only the plain gold between them stretches. The transparent interior is omitted.
        let x: [CGFloat] = [0.0, 140.0, 286.0, 430.0, 582.0, 722.0]
        let y: [CGFloat] = [0.0, 130.0, 200.0, 334.0, 404.0, 534.0]
        for row in 0 ..< 5 {
            for column in 0 ..< 5 where row == 0 || row == 4 || column == 0 || column == 4 {
                let rect = CGRect(x: x[column], y: y[row], width: x[column + 1] - x[column], height: y[row + 1] - y[row])
                let layer = CALayer()
                layer.contents = source.cropping(to: rect)
                layer.contentsGravity = .resize
                self.layer.addSublayer(layer)
                self.pieces.append(Piece(column: column, row: row, layer: layer))
            }
        }
    }

    /// Returns the inner canvas origin and the full framed size in points.
    ///
    /// `pixelScale` must be the density the shot is exported at. Adjacent pieces share an edge,
    /// and an edge that falls inside a pixel leaves that pixel partly covered by each piece, with
    /// the background showing through the rest: a seam across the gold. Snapping the edges to the
    /// export's own pixel grid keeps every shared pixel whole, at any density, fractional ones
    /// included. The screen's grid is not that grid — the shot is exported at 1x–4x whatever the
    /// screen is, and snapping to the screen left seams everywhere but at 3x.
    func update(contentSize: CGSize, pixelScale: CGFloat) -> (origin: CGPoint, size: CGSize) {
        // About 30 points of gold. For a very small shot, scale every ornament down equally
        // so the fixed pieces still fit without overlapping.
        let scale = max(0.001, min(0.4, contentSize.width / 280.0, contentSize.height / 234.0))
        let origin = CGPoint(x: 70.0 * scale, y: 80.0 * scale)
        let size = CGSize(width: ceil((contentSize.width + 145.0 * scale) * pixelScale) / pixelScale, height: ceil((contentSize.height + 160.0 * scale) * pixelScale) / pixelScale)
        let x: [CGFloat] = [0.0, 140.0 * scale, (size.width - 144.0 * scale) / 2.0, (size.width + 144.0 * scale) / 2.0, size.width - 140.0 * scale, size.width].map { round($0 * pixelScale) / pixelScale }
        let y: [CGFloat] = [0.0, 130.0 * scale, (size.height - 134.0 * scale) / 2.0, (size.height + 134.0 * scale) / 2.0, size.height - 130.0 * scale, size.height].map { round($0 * pixelScale) / pixelScale }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for piece in self.pieces {
            piece.layer.frame = CGRect(x: x[piece.column], y: y[piece.row], width: x[piece.column + 1] - x[piece.column], height: y[piece.row + 1] - y[piece.row])
        }
        CATransaction.commit()
        self.frame = CGRect(origin: .zero, size: size)
        return (origin, size)
    }
}
