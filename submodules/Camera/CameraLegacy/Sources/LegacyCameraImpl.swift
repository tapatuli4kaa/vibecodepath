import Foundation
import UIKit
import AVFoundation
import DeviceModel
import Camera
import TelegramCore

func legacyIsDualCameraSupported(forRoundVideo: Bool) -> Bool {
    if #available(iOS 13.0, *), AVCaptureMultiCamSession.isMultiCamSupported && !DeviceModel.current.isIpad {
        if forRoundVideo && (ProcessInfo.processInfo.isLowPowerModeEnabled || DeviceModel.current == .iPhoneXR) {
            return false
        }
        return true
    } else {
        return false
    }
}

public final class LegacyCameraImpl: CameraImpl {
    public static let shared = LegacyCameraImpl()

    private init() {
    }

    public var isIpad: Bool {
        return DeviceModel.current.isIpad
    }

    public func isDualCameraSupported(forRoundVideo: Bool) -> Bool {
        // Telepath: "force x0.5": only the single-camera session reaches the ultra-wide lens.
        if forRoundVideo && TelepathFlags.roundVideoForce05Zoom && LegacyCameraImpl.hasUltraWideCamera {
            return false
        }
        return legacyIsDualCameraSupported(forRoundVideo: forRoundVideo)
    }

    /// Telepath: whether the device has an ultra-wide rear lens, which "force x0.5" films round videos with.
    public static let hasUltraWideCamera: Bool = {
        return !AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInUltraWideCamera], mediaType: .video, position: .back).devices.isEmpty
    }()

    public func makeCamera(
        configuration: Camera.Configuration,
        previewView: CameraSimplePreviewView?,
        secondaryPreviewView: CameraSimplePreviewView?
    ) -> CameraProtocol {
        let legacyPreviewView: LegacyCameraSimplePreviewView?
        if let previewView {
            guard let previewView = previewView as? LegacyCameraSimplePreviewView else {
                preconditionFailure()
            }
            legacyPreviewView = previewView
        } else {
            legacyPreviewView = nil
        }

        let legacySecondaryPreviewView: LegacyCameraSimplePreviewView?
        if let secondaryPreviewView {
            guard let secondaryPreviewView = secondaryPreviewView as? LegacyCameraSimplePreviewView else {
                preconditionFailure()
            }
            legacySecondaryPreviewView = secondaryPreviewView
        } else {
            legacySecondaryPreviewView = nil
        }

        return LegacyCamera(
            configuration: configuration,
            previewView: legacyPreviewView,
            secondaryPreviewView: legacySecondaryPreviewView
        )
    }

    public func makeCameraSimplePreviewView(frame: CGRect, main: Bool, roundVideo: Bool) -> CameraSimplePreviewView {
        return LegacyCameraSimplePreviewView(frame: frame, main: main, roundVideo: roundVideo)
    }
}
