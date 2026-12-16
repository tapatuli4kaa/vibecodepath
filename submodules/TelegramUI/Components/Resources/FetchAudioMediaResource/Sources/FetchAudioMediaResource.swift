import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import FFMpegBinding
import LocalMediaResources

public func fetchLocalFileAudioMediaResource(resource: LocalFileAudioMediaResource) -> Signal<EngineMediaResourceDataFetchResult, EngineMediaResourceDataFetchError> {
    let tempFile = EngineTempBox.shared.tempFile(fileName: "audio.ogg")
    FFMpegOpusTrimmer.trim(resource.path, to: tempFile.path, start: resource.trimRange?.lowerBound ?? 0.0, end: resource.trimRange?.upperBound ?? 1.0)
    // Telepath: trimming remuxes the recording through ffmpeg, which writes its own encoder name; with "spoof voice
    // origin" on, the encoder name the recording was given is put back.
    if !TelepathFlags.voiceOriginTargetId.isEmpty, let vendor = TelepathVoiceOrigin.readVendor(path: resource.path), let data = try? Data(contentsOf: URL(fileURLWithPath: tempFile.path)) {
        let updated = TelepathVoiceOrigin.replacingVendor(in: data, with: vendor)
        if updated != data {
            let _ = try? updated.write(to: URL(fileURLWithPath: tempFile.path), options: .atomic)
        }
    }

    return .single(.moveTempFile(file: tempFile))
}
