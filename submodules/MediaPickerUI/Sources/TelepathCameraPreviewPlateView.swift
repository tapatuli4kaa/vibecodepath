import Foundation
import UIKit
import Display
import AppBundle
import TelegramPresentationData

// Telepath: what the camera tile shows while "camera preview in gallery" is off: a flat plate with a
// crossed-out eye. Tapping it reveals the preview for this picker only; the plate sits above the tile, so it takes
// the touch first.
final class TelepathCameraPreviewPlateView: UIView {
    private let iconView: UIImageView

    var pressed: (() -> Void)?

    init(theme: PresentationTheme) {
        self.iconView = UIImageView()

        super.init(frame: CGRect())

        self.backgroundColor = theme.list.mediaPlaceholderColor
        self.clipsToBounds = true

        self.iconView.image = generateTintedImage(image: UIImage(bundleImageName: "TelepathCameraPreviewHidden"), color: theme.list.itemSecondaryTextColor)
        self.iconView.contentMode = .scaleAspectFit
        self.addSubview(self.iconView)

        self.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped)))
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    @objc private func tapped() {
        self.pressed?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let side = floor(min(self.bounds.width, self.bounds.height) * 0.4)
        self.iconView.frame = CGRect(
            x: floor((self.bounds.width - side) * 0.5),
            y: floor((self.bounds.height - side) * 0.5),
            width: side,
            height: side
        )
    }
}
