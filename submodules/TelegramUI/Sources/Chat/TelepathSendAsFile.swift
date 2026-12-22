import Foundation
import Display
import TelegramCore
import SwiftSignalKit
import AccountContext
import TextFormat
import ChatInterfaceState
import ChatPresentationInterfaceState

// telepath: "send as a file", the input panel's button for a text longer than one message holds.
extension ChatControllerImpl {
    /// whether this chat takes files from the account, as the attachment menu decides it.
    var telepathCanSendFiles: Bool {
        guard let peer = self.presentationInterfaceState.renderedPeer?.peer else {
            return false
        }
        if let channel = peer as? TelegramChannel {
            let canByPassRestrictions = canBypassRestrictions(chatPresentationInterfaceState: self.presentationInterfaceState)
            return channel.hasBannedPermission(.banSendFiles, ignoreDefault: canByPassRestrictions) == nil
        } else if let group = peer as? TelegramGroup {
            return !group.hasBannedPermission(.banSendFiles)
        }
        return true
    }

    func telepathSendInputTextAsFile() {
        guard let textInputPanelNode = self.chatDisplayNode.textInputPanelNode else {
            return
        }
        var isScheduledMessages = false
        if case .scheduledMessages = self.presentationInterfaceState.subject {
            isScheduledMessages = true
        }
        if self.presentationInterfaceState.slowmodeState != nil, !isScheduledMessages {
            if let rect = self.chatDisplayNode.frameForInputActionButton() {
                self.interfaceInteraction?.displaySlowmodeTooltip(self.chatDisplayNode.view, rect)
            }
            return
        }

        let text = expandedInputStateAttributedString(attributedString(from: textInputPanelNode.inputTextState.content)).string
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let data = text.data(using: .utf8) else {
            return
        }
        let randomId = Int64.random(in: Int64.min ... Int64.max)
        let filePath = NSTemporaryDirectory() + "\(randomId).txt"
        do {
            try data.write(to: URL(fileURLWithPath: filePath))
        } catch {
            return
        }
        let resource = LocalFileReferenceMediaResource(localFilePath: filePath, randomId: randomId)
        // stored at once: the message's bubble reads the file as soon as it appears.
        self.context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)
        let file = TelegramMediaFile(
            fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: randomId),
            partialReference: nil,
            resource: resource,
            previewRepresentations: [],
            videoThumbnails: [],
            immediateThumbnailData: nil,
            mimeType: "text/plain",
            size: Int64(data.count),
            attributes: [.FileName(fileName: "message.txt")],
            alternativeRepresentations: []
        )
        let message: EnqueueMessage = .message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: self.chatLocation.threadId, replyToMessageId: self.presentationInterfaceState.interfaceState.replyMessageSubject?.subjectModel, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])

        self.presentPaidMessageAlertIfNeeded(completion: { [weak self] postpone in
            guard let self else {
                return
            }
            self.chatDisplayNode.setupSendActionOnViewUpdate({ [weak self] in
                guard let self else {
                    return
                }
                self.chatDisplayNode.collapseInput()
                self.updateChatPresentationInterfaceState(animated: true, interactive: false, {
                    $0.updatedInterfaceState { $0.withUpdatedReplyMessageSubject(nil).withUpdatedComposeInputState(ChatTextInputState()).withUpdatedSendMessageEffect(nil).withUpdatedPostSuggestionState(nil) }
                })
            }, nil)
            self.sendMessages([message], postpone: postpone)
        })
    }
}
