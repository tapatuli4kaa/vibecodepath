import Foundation
import UIKit
import Display
import TelegramCore
import SwiftSignalKit
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import OverlayStatusController

// telepath: what an exported chat can be used for: its zip is built on demand and either handed to the system's share
// sheet ("share") or to telegram's share sheet to send into a chat ("send").

private func telepathPrepareExportedChatZip(
    context: AccountContext,
    entry: TelepathExportedChat,
    from: ViewController,
    completion: @escaping (URL) -> Void
) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let statusController = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: nil))
    from.present(statusController, in: .window(.root))

    DispatchQueue.global(qos: .userInitiated).async {
        let url = TelepathExportedChatsStore.shared.makeZip(for: entry)
        DispatchQueue.main.async {
            statusController.dismiss()
            guard let url else {
                let strings = TelepathStrings(presentationData.strings)
                from.present(textAlertController(
                    context: context,
                    title: nil,
                    text: strings.exportZipFailed,
                    actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]
                ), in: .window(.root))
                return
            }
            completion(url)
        }
    }
}

/// zips several exported chats behind one loading overlay; each zip's temporary url with its file name.
func telepathPrepareExportedChatZips(context: AccountContext, entries: [TelepathExportedChat], from: ViewController, completion: @escaping ([(url: URL, fileName: String)]) -> Void) {
    guard !entries.isEmpty else {
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let statusController = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: nil))
    from.present(statusController, in: .window(.root))

    DispatchQueue.global(qos: .userInitiated).async {
        var result: [(url: URL, fileName: String)] = []
        for entry in entries {
            if let url = TelepathExportedChatsStore.shared.makeZip(for: entry) {
                result.append((url: url, fileName: TelepathExportedChatsStore.shared.zipFileName(for: entry)))
            }
        }
        DispatchQueue.main.async {
            statusController.dismiss()
            completion(result)
        }
    }
}

/// the system's share sheet, for the zip.
func telepathPresentActivityController(context: AccountContext, urls: [URL], from: ViewController) {
    let activityController = UIActivityViewController(activityItems: urls, applicationActivities: nil)
    if let window = from.view.window {
        activityController.popoverPresentationController?.sourceView = window
        activityController.popoverPresentationController?.sourceRect = CGRect(
            origin: CGPoint(x: window.bounds.width / 2.0, y: window.bounds.size.height - 1.0),
            size: CGSize(width: 1.0, height: 1.0)
        )
    }
    context.sharedContext.applicationBindings.presentNativeController(activityController)
}

func telepathShareExportedChatFile(context: AccountContext, entry: TelepathExportedChat, from: ViewController) {
    telepathPrepareExportedChatZip(context: context, entry: entry, from: from, completion: { url in
        telepathPresentActivityController(context: context, urls: [url], from: from)
    })
}

/// a local file as a document the media cache owns; the file at `path` is copied, not moved.
private func telepathExportedChatDocument(context: AccountContext, path: String, fileName: String, mimeType: String) -> TelegramMediaFile {
    let attributes = try? FileManager.default.attributesOfItem(atPath: path)
    let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    let randomId = Int64.random(in: Int64.min ... Int64.max)
    let resource = LocalFileMediaResource(fileId: randomId, size: size)
    context.engine.resources.copyResourceData(id: EngineMediaResource.Id(resource.id), fromTempPath: path)
    return TelegramMediaFile(
        fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: randomId),
        partialReference: nil,
        resource: resource,
        previewRepresentations: [],
        videoThumbnails: [],
        immediateThumbnailData: nil,
        mimeType: mimeType,
        size: size,
        attributes: [.FileName(fileName: fileName)],
        alternativeRepresentations: []
    )
}

func telepathSendExportedChatFile(context: AccountContext, entry: TelepathExportedChat, from: ViewController) {
    telepathPrepareExportedChatZip(context: context, entry: entry, from: from, completion: { url in
        let fileName = TelepathExportedChatsStore.shared.zipFileName(for: entry)
        // the zip stays in the temporary directory: the media box copies it on its own queue, after this returns.
        let file = telepathExportedChatDocument(context: context, path: url.path, fileName: fileName, mimeType: "application/zip")
        let shareController = context.sharedContext.makeShareScreen(
            context: context,
            params: ShareControllerParams(
                subject: .media(.standalone(media: file), nil),
                updatedPresentationData: nil
            )
        )
        from.present(shareController, in: .window(.root))
    })
}

/// sends several local files to one chat the user picks, each as a document.
func telepathSendLocalFilesToChat(context: AccountContext, files: [(path: String, fileName: String, mimeType: String)], from: ViewController) {
    let files = files.filter { FileManager.default.fileExists(atPath: $0.path) }
    guard !files.isEmpty else {
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let controller = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .excludeDisabled], hasContactSelector: true, title: TelepathStrings(presentationData.strings).exportSendTo))
    controller.peerSelected = { [weak controller] peer, threadId in
        var messages: [EnqueueMessage] = []
        for file in files {
            let media = telepathExportedChatDocument(context: context, path: file.path, fileName: file.fileName, mimeType: file.mimeType)
            messages.append(.message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: media), threadId: threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: []))
        }
        let _ = enqueueMessages(account: context.account, peerId: peer.id, messages: messages).startStandalone()
        controller?.dismiss()
    }
    (from.navigationController as? NavigationController)?.pushViewController(controller)
}
