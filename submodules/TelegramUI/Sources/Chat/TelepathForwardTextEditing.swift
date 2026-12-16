import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import ChatInterfaceState
import ChatPresentationInterfaceState
import TextFormat

// telepath: "edit text when forwarding" (telepath ▸ messages, on by default).
//
// "edit text" in the forward options menu puts one forwarded message's text, with its entities and custom emoji (or
// its rich content), into the composer and marks the forward options with that message's id
// (`ChatInterfaceForwardOptionsState.telepathEditedMessageId`). sending then posts a new message with the composer's
// text, carrying the original photo, video or file by reference, in place of forwarding that message. the api has no
// way to forward with different text, so the sender is necessarily gone: the options force "hide names" on and the
// forward panel says so.
//
// any forward can be edited, not only one message: the other messages are forwarded without their sender as before,
// in their original order around the edited one, and the rest of the edited message's album (when it is part of one)
// is re-sent as copies grouped with it, so the album stays whole. with several messages that have text, the menu asks
// which one to edit.

/// what sending an edited forward needs from the original message.
struct TelepathForwardTextEditContent {
    let messageId: EngineMessage.Id
    /// the photo, video or file re-sent with the edited caption; nil for a text message.
    let mediaReference: AnyMediaReference?
    /// carried over to the new message with the media: caption above media, media spoiler.
    let attributes: [EngineMessage.Attribute]
    /// the message's text as the composer shows it: entities and custom emoji, or a rich message's
    /// structure.
    let inputState: ChatTextInputState
    /// the message showed a link preview; the composer then keeps its own preview of the link.
    let hasWebpage: Bool
    let groupingKey: Int64?
}

/// a message of the edited message's album, re-sent as is next to it.
struct TelepathForwardTextEditCopy {
    let messageId: EngineMessage.Id
    let text: String
    let attributes: [EngineMessage.Attribute]
    let mediaReference: AnyMediaReference
}

/// everything `sendCurrentMessage` needs for an edited forward.
struct TelepathForwardTextEditPlan {
    let content: TelepathForwardTextEditContent
    /// the forward the plan was made for: a plan is used only while the forward is exactly this.
    let forwardMessageIds: [EngineMessage.Id]
    /// the rest of the edited message's album within the forward, in id order.
    let albumCopies: [TelepathForwardTextEditCopy]
}

private func telepathForwardTextEditForbidsMessage(_ message: EngineMessage, destinationPeerId: EnginePeer.Id?) -> Bool {
    // cloud media cannot be re-sent to or from a secret chat by reference.
    return message.id.peerId.namespace == Namespaces.Peer.SecretChat || destinationPeerId?.namespace == Namespaces.Peer.SecretChat
}

/// the one photo, video or file a message's text can be the caption of (`media` nil for a text message,
/// possibly with a link preview), or nil for media that takes no caption or cannot be re-sent:
/// stickers, round videos, polls, dice, locations, contacts, paid media, games.
private func telepathForwardTextEditCaptionMedia(_ message: EngineMessage) -> (media: AnyMediaReference?, hasWebpage: Bool)? {
    var mediaReference: AnyMediaReference?
    var captionableMediaCount = 0
    var hasWebpage = false
    for media in message.media {
        if let image = media as? TelegramMediaImage {
            captionableMediaCount += 1
            mediaReference = .message(message: MessageReference(message._asMessage()), media: image)
        } else if let file = media as? TelegramMediaFile {
            if file.isSticker || file.isAnimatedSticker || file.isVideoSticker || file.isCustomEmoji || file.isInstantVideo {
                return nil
            }
            captionableMediaCount += 1
            mediaReference = .message(message: MessageReference(message._asMessage()), media: file)
        } else if media is TelegramMediaWebpage {
            hasWebpage = true
        } else {
            return nil
        }
    }
    if captionableMediaCount > 1 {
        return nil
    }
    return (mediaReference, hasWebpage)
}

private func telepathForwardTextEditMediaAttributes(_ message: EngineMessage) -> [EngineMessage.Attribute] {
    var attributes: [EngineMessage.Attribute] = []
    for attribute in message.attributes {
        if attribute is InvertMediaMessageAttribute {
            attributes.append(InvertMediaMessageAttribute())
        } else if attribute is MediaSpoilerMessageAttribute {
            attributes.append(MediaSpoilerMessageAttribute())
        }
    }
    return attributes
}

/// the content to edit, or nil when this message has no text to edit and cannot take a caption.
func telepathForwardTextEditContent(message: EngineMessage, destinationPeerId: EnginePeer.Id?) -> TelepathForwardTextEditContent? {
    if telepathForwardTextEditForbidsMessage(message, destinationPeerId: destinationPeerId) {
        return nil
    }
    guard let captionMedia = telepathForwardTextEditCaptionMedia(message) else {
        return nil
    }
    let mediaReference = captionMedia.media
    let hasWebpage = captionMedia.hasWebpage

    let inputState: ChatTextInputState
    if let richText = message.attributes.first(where: { $0 is RichTextMessageAttribute }) as? RichTextMessageAttribute {
        // a rich message is edited as rich content, as editing one's own rich message is.
        let content = chatInputContent(fromInstantPage: richText.fullInstantPage ?? richText.instantPage)
        inputState = ChatTextInputState(content: content, selectionRange: content.length ..< content.length)
    } else {
        if mediaReference == nil && message.text.isEmpty {
            return nil
        }
        var entities: [MessageTextEntity] = []
        for attribute in message.attributes {
            if let attribute = attribute as? TextEntitiesMessageAttribute {
                entities = attribute.entities
            }
        }
        inputState = ChatTextInputState(inputText: chatInputStateStringWithAppliedEntities(message.text, entities: entities))
    }

    return TelepathForwardTextEditContent(
        messageId: message.id,
        mediaReference: mediaReference,
        attributes: mediaReference != nil ? telepathForwardTextEditMediaAttributes(message) : [],
        inputState: inputState,
        hasWebpage: hasWebpage,
        groupingKey: message.groupingKey
    )
}

/// the messages of a forward whose text "edit text" can edit: those with text, or, when none has
/// any, the first one that can take a caption (a photo album without one gets it).
func telepathForwardTextEditCandidates(messages: [EngineMessage], destinationPeerId: EnginePeer.Id?) -> [TelepathForwardTextEditContent] {
    let contents = messages.sorted(by: { $0.id < $1.id }).compactMap { telepathForwardTextEditContent(message: $0, destinationPeerId: destinationPeerId) }
    let withText = contents.filter { !$0.inputState.inputText.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    if !withText.isEmpty {
        return withText
    }
    if let first = contents.first {
        return [first]
    }
    return []
}

/// the plan for sending `content` in place of its forward among `messages` (the whole forward), or
/// nil when a message of its album cannot be re-sent, which never happens for a real album.
func telepathForwardTextEditPlan(content: TelepathForwardTextEditContent, messages: [EngineMessage], destinationPeerId: EnginePeer.Id?) -> TelepathForwardTextEditPlan? {
    let sortedMessages = messages.sorted(by: { $0.id < $1.id })
    var albumCopies: [TelepathForwardTextEditCopy] = []
    if let groupingKey = content.groupingKey {
        for message in sortedMessages where message.id != content.messageId && message.groupingKey == groupingKey && message.id.peerId == content.messageId.peerId {
            if telepathForwardTextEditForbidsMessage(message, destinationPeerId: destinationPeerId) {
                return nil
            }
            guard let mediaReference = telepathForwardTextEditCaptionMedia(message)?.media else {
                return nil
            }
            var attributes = telepathForwardTextEditMediaAttributes(message)
            for attribute in message.attributes {
                if let attribute = attribute as? TextEntitiesMessageAttribute, !attribute.entities.isEmpty {
                    attributes.append(TextEntitiesMessageAttribute(entities: attribute.entities))
                }
            }
            albumCopies.append(TelepathForwardTextEditCopy(messageId: message.id, text: message.text, attributes: attributes, mediaReference: mediaReference))
        }
    }
    return TelepathForwardTextEditPlan(content: content, forwardMessageIds: sortedMessages.map(\.id), albumCopies: albumCopies)
}

/// keeps the edited forward's plan at hand for `sendCurrentMessage`, which is synchronous. the menu
/// seeds it; a forward restored with the chat's saved state, or narrowed in the options preview, is
/// loaded here on the next state update.
final class TelepathForwardTextEditSource {
    private struct Key: Equatable {
        let messageId: EngineMessage.Id
        let forwardMessageIds: [EngineMessage.Id]
    }

    private(set) var plan: TelepathForwardTextEditPlan?
    private var currentKey: Key?
    private let disposable = MetaDisposable()

    deinit {
        self.disposable.dispose()
    }

    func seed(_ plan: TelepathForwardTextEditPlan) {
        self.disposable.set(nil)
        self.currentKey = Key(messageId: plan.content.messageId, forwardMessageIds: plan.forwardMessageIds)
        self.plan = plan
    }

    func update(context: AccountContext, messageId: EngineMessage.Id?, forwardMessageIds: [EngineMessage.Id]?, destinationPeerId: EnginePeer.Id?) {
        let key = messageId.flatMap { messageId in
            return Key(messageId: messageId, forwardMessageIds: (forwardMessageIds ?? []).sorted())
        }
        if self.currentKey == key {
            return
        }
        self.currentKey = key
        self.plan = nil
        guard let key else {
            self.disposable.set(nil)
            return
        }
        self.disposable.set((context.engine.data.get(EngineDataMap(
            key.forwardMessageIds.map(TelegramEngine.EngineData.Item.Messages.Message.init)
        ))
        |> deliverOnMainQueue).startStrict(next: { [weak self] messages in
            guard let self, self.currentKey == key else {
                return
            }
            let messages = messages.values.compactMap { $0 }
            guard let message = messages.first(where: { $0.id == key.messageId }), let content = telepathForwardTextEditContent(message: message, destinationPeerId: destinationPeerId) else {
                return
            }
            self.plan = telepathForwardTextEditPlan(content: content, messages: messages, destinationPeerId: destinationPeerId)
        }))
    }
}

extension ChatControllerImpl {
    func telepathBeginForwardTextEditing(_ plan: TelepathForwardTextEditPlan) {
        let content = plan.content
        self.chatDisplayNode.telepathForwardTextEditSource.seed(plan)

        let inputState = content.inputState
        // a message sent without a preview keeps going out without one; a caption cannot carry one.
        let disableUrlPreviews = content.hasWebpage ? [] : detectUrls(inputState.inputText)

        self.updateChatPresentationInterfaceState(animated: true, interactive: true, { state in
            return state.updatedInterfaceState { interfaceState in
                var options = interfaceState.forwardOptionsState ?? ChatInterfaceForwardOptionsState(hideNames: true, hideCaptions: false, unhideNamesOnCaptionChange: false)
                options.hideNames = true
                options.hideCaptions = false
                options.unhideNamesOnCaptionChange = false
                options.telepathEditedMessageId = content.messageId
                return interfaceState.withUpdatedForwardOptionsState(options).withUpdatedComposeDisableUrlPreviews(disableUrlPreviews)
            }
        })
        self.interfaceInteraction?.updateTextInputStateAndMode { _, _ in
            return (inputState, .text)
        }

        // the options menu is still dismissing; focus once it has let go of the keyboard.
        DispatchQueue.main.async { [weak self] in
            self?.chatDisplayNode.ensureInputViewFocused()
        }
    }

    /// back to forwarding the original message: the composer's edited copy is cleared.
    func telepathEndForwardTextEditing(showSenderNames: Bool) {
        self.updateChatPresentationInterfaceState(animated: true, interactive: true, { state in
            return state.updatedInterfaceState { interfaceState in
                guard var options = interfaceState.forwardOptionsState else {
                    return interfaceState
                }
                options.telepathEditedMessageId = nil
                if showSenderNames {
                    options.hideNames = false
                    options.hideCaptions = false
                }
                options.unhideNamesOnCaptionChange = false
                return interfaceState.withUpdatedForwardOptionsState(options).withUpdatedComposeDisableUrlPreviews([])
            }
        })
        self.interfaceInteraction?.updateTextInputStateAndMode { _, inputMode in
            return (ChatTextInputState(inputText: NSAttributedString()), inputMode)
        }
    }
}
