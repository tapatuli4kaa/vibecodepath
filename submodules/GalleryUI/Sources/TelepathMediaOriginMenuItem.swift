import Foundation
import TelegramCore
import SwiftSignalKit
import AccountContext
import ContextUI
import TelegramPresentationData
import TelepathMediaOrigin

// telepath: messages ▸ show media origin. the trailing "which client produced this" row of the gallery's more menu;
// the photo and video gallery items both call this.
//
// a photo is read directly. a video has no signature of its own (every entry of the table is a jpeg header), but it
// carries a cover written by the sender's jpeg encoder, so the row reads that.

// the datacenter a cloud resource lives on. `TelegramCloudMediaResource` is internal to TelegramCore, so the concrete
// types are matched instead.
private func telepathResourceDatacenterId(_ resource: EngineRawMediaResource) -> Int? {
    if let resource = resource as? CloudPhotoSizeMediaResource {
        return resource.datacenterId
    } else if let resource = resource as? CloudDocumentSizeMediaResource {
        return resource.datacenterId
    } else if let resource = resource as? CloudDocumentMediaResource {
        return resource.datacenterId
    } else if let resource = resource as? CloudFileMediaResource {
        return resource.datacenterId
    } else if let resource = resource as? CloudPeerPhotoSizeMediaResource {
        return resource.datacenterId
    }
    return nil
}

private func telepathMediaOriginUnknownText(context: AccountContext) -> String {
    return TelepathStrings(context.sharedContext.currentPresentationData.with { $0 }.strings).messagesMediaOriginUnknown
}

func telepathMediaOriginMenuItems(context: AccountContext, message: EngineRawMessage?, mediaSubject: GalleryMediaSubject? = nil) -> Signal<[ContextMenuItem], NoError> {
    // no items rather than an empty row, which takes the separator with them.
    guard TelepathFlags.showMediaOrigin else {
        return .single([])
    }
    guard let message else {
        return .single([])
    }
    guard let (media, _) = selectedMediaAndMediaImageForMessage(message: message, mediaSubject: mediaSubject) else {
        return .single([])
    }
    let resource: EngineRawMediaResource?
    if let image = media as? TelegramMediaImage {
        // the largest photo keeps the sender's encoder best. the gallery may show a smaller or progressive
        // representation, so this resource is fetched explicitly.
        resource = largestImageRepresentation(image.representations)?.resource
    } else if let file = media as? TelegramMediaFile {
        // a jpeg document keeps its original header; a video's origin is read from its jpeg cover.
        resource = file.mimeType == "image/jpeg" ? file.resource : largestImageRepresentation(file.previewRepresentations)?.resource
    } else {
        resource = nil
    }
    guard let resource else {
        return .single([])
    }

    let reference = AnyMediaReference.message(message: MessageReference(message), media: media).resourceReference(resource)
    return telepathMediaOriginMenuItems(context: context, resource: resource, reference: reference, userLocation: .peer(message.id.peerId))
}

private func telepathMediaOriginDetails(resource: EngineRawMediaResource, client: String?, unknownText: String) -> [ContextMenuItem] {
    let datacenterId = telepathResourceDatacenterId(resource)
    let text: String
    if let client {
        if let datacenterId {
            text = "DC \(datacenterId) • \(client)"
        } else {
            text = client
        }
    } else if let datacenterId {
        // the dc is known before the image has downloaded; the client is not.
        text = "DC \(datacenterId)"
    } else {
        text = unknownText
    }
    let noAction: ((ContextMenuActionItem.Action) -> Void)? = nil
    return [
        .separator,
        .action(ContextMenuActionItem(text: text, textLayout: .multiline, textFont: .small, icon: { _ in nil }, action: noAction))
    ]
}

private func telepathMediaOriginClient(data: EngineMediaResource.ResourceData, unknownText: String) -> String? {
    // read through the media box (which decrypts an encrypted file), not from the storage path. photos and video
    // covers are small, and this runs off the main queue.
    guard let content = data.read() else {
        return nil
    }
    let prefix = content.prefix(TelepathMediaOrigin.requiredCommentPrefixLength)
    if let comment = TelepathMediaOrigin.comment(prefix: prefix), !comment.isEmpty {
        return comment
    }
    switch TelepathMediaOrigin.match(prefix: prefix) {
    case let .client(value):
        return value
    case .unrecognized:
        return unknownText
    case .undetermined:
        return nil
    }
}

private func telepathMediaOriginMenuItems(context: AccountContext, resource rawResource: EngineRawMediaResource, reference: MediaResourceReference?, userLocation: MediaResourceUserLocation) -> Signal<[ContextMenuItem], NoError> {
    guard TelepathFlags.showMediaOrigin else {
        return .single([])
    }
    let unknownText = telepathMediaOriginUnknownText(context: context)
    let resource = EngineMediaResource(rawResource)
    let items = Signal<[ContextMenuItem], NoError> { subscriber in
        let fetchDisposable = reference.flatMap { reference in
            context.engine.resources.fetch(reference: reference, userLocation: userLocation, userContentType: .image).start(error: { _ in
                subscriber.putNext(telepathMediaOriginDetails(resource: rawResource, client: unknownText, unknownText: unknownText))
            })
        }
        let dataDisposable = (context.engine.resources.data(resource: resource, attemptSynchronously: true)
        |> filter { $0.isComplete }
        |> take(1)
        |> deliverOn(Queue.concurrentDefaultQueue())).start(next: { data in
            let client = telepathMediaOriginClient(data: data, unknownText: unknownText) ?? unknownText
            subscriber.putNext(telepathMediaOriginDetails(resource: rawResource, client: client, unknownText: unknownText))
            subscriber.putCompletion()
        })
        return ActionDisposable {
            dataDisposable.dispose()
            fetchDisposable?.dispose()
        }
    }
    // the dc-only row stays while a referenced resource is fetching; without a reference there is nothing to wait for.
    let initialClient: String? = reference == nil ? unknownText : nil
    return .single(telepathMediaOriginDetails(resource: rawResource, client: initialClient, unknownText: unknownText))
    |> then(items |> deliverOnMainQueue)
}
