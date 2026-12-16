import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ContextUI

// Telepath: "show voice origin": the menu of a voice message or round video names the client that recorded it, as
// "DC n • client". a voice message is read from its ogg opus vendor string (`TelepathVoiceOrigin`), a round video
// from its mp4 container and file name (`TelepathRoundVideoOrigin`). both are fields of an ordinary file: a hint
// about the encoder, not proof of the sender's platform.

/// the row to add under the message's actions, after the file is loaded: nothing at first, so loading never holds
/// up the menu, and nothing when the option is off or the file says nothing. dismissing the menu cancels the fetch.
func telepathVoiceOriginMenuItems(context: AccountContext, message: EngineMessage, strings: TelepathStrings) -> Signal<[ContextMenuItem], NoError> {
    guard TelepathFlags.showVoiceOrigin, let file = message.media.compactMap({ $0 as? TelegramMediaFile }).first(where: { $0.isVoice || $0.isInstantVideo }) else {
        return .single([])
    }
    let isRoundVideo = !file.isVoice
    let details = Signal<[ContextMenuItem], NoError> { subscriber in
        let fetch = context.engine.resources.fetch(reference: .media(media: .message(message: MessageReference(message._asMessage()), media: file), resource: file.resource), userLocation: .peer(message.id.peerId), userContentType: MediaResourceUserContentType(file: file)).start()
        let data = (context.engine.resources.data(id: EngineMediaResource.Id(file.resource.id))
        |> filter { $0.isComplete }
        |> take(1)
        |> deliverOn(Queue.concurrentDefaultQueue())).start(next: { data in
            var origin: String?
            if let bytes = data.read() {
                if isRoundVideo {
                    origin = telepathRoundVideoOriginTitle(data: bytes, fileName: file.fileName, strings: strings)
                } else if let vendor = TelepathVoiceOrigin.readVendor(data: bytes) {
                    origin = telepathVoiceOriginVendorTitle(vendor, strings: strings)
                }
            }
            guard var title = origin else {
                // no second emission: the menu replaces its whole stack on new items, which would close an open submenu.
                subscriber.putCompletion()
                return
            }
            if let resource = file.resource as? CloudDocumentMediaResource {
                title = "DC \(resource.datacenterId) • \(title)"
            }
            let noAction: ((ContextMenuActionItem.Action) -> Void)? = nil
            subscriber.putNext([
                .separator,
                .action(ContextMenuActionItem(text: title, textLayout: .multiline, textFont: .small, icon: { _ in nil }, action: noAction))
            ])
            subscriber.putCompletion()
        })
        return ActionDisposable {
            fetch.dispose()
            data.dispose()
        }
    }
    return .single([]) |> then(details)
}

/// the client a voice message's vendor string names.
private func telepathVoiceOriginVendorTitle(_ vendor: String, strings: TelepathStrings) -> String {
    if vendor.hasPrefix("libopus 1.5") {
        return "iPhone"
    }
    guard let origin = TelepathVoiceOrigin.allCases.first(where: { $0 != .off && $0 != .unknown && $0.vendor == vendor }) else {
        return strings.recordingOriginUnknown
    }
    return telepathVoiceOriginTitle(origin, strings: strings)
}

/// a client's name, as the spoof picker shows it.
func telepathVoiceOriginTitle(_ origin: TelepathVoiceOrigin, strings: TelepathStrings) -> String {
    switch origin {
    case .off:
        return strings.recordingOriginOff
    case .unknown:
        return strings.recordingOriginUnknown
    default:
        return origin.title
    }
}

/// the container decides (`TelepathRoundVideoOrigin.classify(_:)`); the file name (`video.mp4` ios, `round_*.mp4`
/// desktop, none android) answers when the container names no known recorder, and is shown beside it when the two
/// disagree: a client that sets one and not the other has been made to look like something it is not.
private func telepathRoundVideoOriginTitle(data: Data, fileName: String?, strings: TelepathStrings) -> String? {
    func title(_ origin: TelepathRoundVideoOrigin) -> String {
        if case .unrecognized = origin {
            return strings.recordingOriginUnknown
        }
        return origin.title
    }
    let byName = TelepathRoundVideoOrigin.classify(fileName: fileName)
    guard let fingerprint = TelepathRoundVideoOrigin.readFingerprint(data: data) else {
        return byName.map(title)
    }
    let byContainer = TelepathRoundVideoOrigin.classify(fingerprint)
    if byContainer == .unrecognized, let byName {
        return title(byName)
    }
    if let byName, byName.title != byContainer.title {
        return title(byContainer) + " • " + strings.recordingOriginFileName(title(byName))
    }
    return title(byContainer)
}
