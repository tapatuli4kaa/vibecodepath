import Foundation
import AVFoundation
import CoreMedia
import SwiftSignalKit
import TelegramCore
import AccountContext

// telepath: messages ▸ video files in gallery. a video sent as a file (mp4, mov, m4v) opens in the gallery's video
// player, where a swipe closes it, instead of the system's quicklook viewer.
//
// such a file carries no video attribute (the server sends neither its frame size nor its duration), and the gallery
// lays a video out by them. it only opens this way once it is on disk, so both are read from the file itself and the
// gallery gets a copy of the file with a video attribute. anything without a video track (an audio-only mp4, a damaged
// file, an unreadable one) keeps opening as before.

private let videoDocumentExtensions: Set<String> = ["mp4", "mov", "m4v"]
private let videoDocumentMimeTypes: Set<String> = ["video/mp4", "video/mpeg4", "video/quicktime", "video/mov", "video/x-m4v"]

/// whether a file is a video sent as a file that the gallery's player can show: no video attribute, and typed or named
/// as an mp4-family video.
public func galleryIsVideoDocument(mimeType: String, fileName: String?, isVideo: Bool) -> Bool {
    if isVideo {
        return false
    }
    if videoDocumentMimeTypes.contains(mimeType.lowercased()) {
        return true
    }
    if let fileName {
        return videoDocumentExtensions.contains((fileName as NSString).pathExtension.lowercased())
    }
    return false
}

private struct GalleryVideoDocumentMetadata {
    let size: PixelDimensions
    let duration: Double
}

// read once per file, and never on the main queue: a probe opens the file's container, which can take a while on a
// large or slow-to-parse file. a file not read yet opens as before, or (on a tap) once its probe has finished.
private let videoDocumentMetadataCache = Atomic<[EngineMedia.Id: GalleryVideoDocumentMetadata?]>(value: [:])
private let videoDocumentProbesInFlight = Atomic<Set<EngineMedia.Id>>(value: Set())

private func probeVideoDocument(path: String, fileName: String?) -> GalleryVideoDocumentMetadata? {
    // a media box file has no extension and avfoundation picks the container by it, so the probe goes through a hard
    // link named like the file.
    var ext = ((fileName ?? "") as NSString).pathExtension.lowercased()
    if !videoDocumentExtensions.contains(ext) {
        ext = "mp4"
    }
    let link = EngineTempBox.shared.file(path: path, fileName: "video.\(ext)")
    defer {
        EngineTempBox.shared.dispose(link)
    }

    let asset = AVURLAsset(url: URL(fileURLWithPath: link.path))
    guard let track = asset.tracks(withMediaType: .video).first else {
        return nil
    }
    let transformed = track.naturalSize.applying(track.preferredTransform)
    let width = Int32(abs(transformed.width).rounded())
    let height = Int32(abs(transformed.height).rounded())
    if width <= 0 || height <= 0 {
        return nil
    }
    var duration = CMTimeGetSeconds(asset.duration)
    if !duration.isFinite || duration < 0.0 {
        duration = 0.0
    }
    return GalleryVideoDocumentMetadata(size: PixelDimensions(width: width, height: height), duration: duration)
}

/// the downloaded file's path when `file` is a video sent as a file and the option is on.
private func videoDocumentPath(_ file: TelegramMediaFile, context: AccountContext) -> String? {
    guard TelepathFlags.openVideoFilesInGallery else {
        return nil
    }
    guard galleryIsVideoDocument(mimeType: file.mimeType, fileName: file.fileName, isVideo: file.isVideo) else {
        return nil
    }
    return context.engine.resources.completedResourceStoragePath(id: EngineMediaResource.Id(file.resource.id))
}

private func isVideoDocumentProbed(_ fileId: EngineMedia.Id) -> Bool {
    return videoDocumentMetadataCache.with { $0.index(forKey: fileId) != nil }
}

/// reads the file on a background queue (unless it was read already) and fills the cache; emits once, then completes.
private func videoDocumentProbe(fileId: EngineMedia.Id, path: String, fileName: String?) -> Signal<Void, NoError> {
    return Signal<Void, NoError> { subscriber in
        if !isVideoDocumentProbed(fileId) {
            let metadata = probeVideoDocument(path: path, fileName: fileName)
            let _ = videoDocumentMetadataCache.modify { cache in
                var cache = cache
                cache[fileId] = .some(metadata)
                return cache
            }
        }
        subscriber.putNext(Void())
        subscriber.putCompletion()
        return EmptyDisposable
    }
    |> runOn(Queue.concurrentDefaultQueue())
}

/// whether `file` is a downloaded video sent as a file whose container has not been read yet, with the option on: the
/// gallery can only tell whether it plays it after `galleryProbeVideoDocument`.
public func galleryVideoDocumentNeedsProbe(_ file: TelegramMediaFile, context: AccountContext) -> Bool {
    guard videoDocumentPath(file, context: context) != nil else {
        return false
    }
    return !isVideoDocumentProbed(file.fileId)
}

/// reads `file`'s container off the main queue; once it emits, `galleryPlayableVideoDocument` answers from the cache.
public func galleryProbeVideoDocument(_ file: TelegramMediaFile, context: AccountContext) -> Signal<Void, NoError> {
    guard let path = videoDocumentPath(file, context: context) else {
        return .single(Void())
    }
    return videoDocumentProbe(fileId: file.fileId, path: path, fileName: file.fileName)
}

/// `file` as the gallery's video player shows it (with a video attribute read from the downloaded file) when it is a
/// video sent as a file, the option is on, the file is on disk and its container was read; otherwise nil, and the file
/// opens as before. it never reads the file itself: a file not read yet starts a background read for the next time.
public func galleryPlayableVideoDocument(_ file: TelegramMediaFile, context: AccountContext) -> TelegramMediaFile? {
    guard let path = videoDocumentPath(file, context: context) else {
        return nil
    }

    guard let cached = videoDocumentMetadataCache.with({ $0[file.fileId] }) else {
        let fileId = file.fileId
        var isNew = false
        let _ = videoDocumentProbesInFlight.modify { current in
            if current.contains(fileId) {
                return current
            }
            isNew = true
            var current = current
            current.insert(fileId)
            return current
        }
        if isNew {
            let _ = (videoDocumentProbe(fileId: fileId, path: path, fileName: file.fileName)
            |> afterCompleted {
                let _ = videoDocumentProbesInFlight.modify { current in
                    var current = current
                    current.remove(fileId)
                    return current
                }
            }).startStandalone()
        }
        return nil
    }
    guard let metadata = cached else {
        return nil
    }

    var attributes = file.attributes
    attributes.append(.Video(duration: metadata.duration, size: metadata.size, flags: [], preloadSize: nil, coverTime: nil, videoCodec: nil))
    return file.withUpdatedAttributes(attributes)
}
