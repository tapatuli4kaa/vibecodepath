import Foundation
import UIKit
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import PromptUI

/// Telepath: "rename file" in the message menu. The name recipients see is the document's `FileName` attribute, so a
/// rename is always a change of that attribute:
///
/// - while the file is still being sent (or failed), the message is sent again from the same local data under the new
///   name and the old one is cancelled (`renamePendingFile`);
/// - after sending, the server cannot change a sent document's attributes, so the message is edited with a copy of the
///   same data uploaded as a new document under the new name (`renamedFileForUpload`). That needs the file's data on this
///   device, which own uploads and downloaded files have.
enum TelepathFileRename {
    static let maximumNameLength = 255

    /// The typed name, cleaned up; nil when nothing usable is left. Path separators and line breaks would not survive as
    /// part of a file name on the receiving side.
    static func normalizedName(_ value: String) -> String? {
        var name = value.components(separatedBy: .newlines).joined(separator: " ")
        name = name.replacingOccurrences(of: "/", with: "_")
        name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name == "." || name == ".." {
            return nil
        }
        return name
    }

    /// A prompt holding `fileName`; `apply` gets the cleaned-up new name.
    static func namePrompt(context: AccountContext, fileName: String, apply: @escaping (String) -> Void) -> ViewController {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let strings = TelepathStrings(presentationData.strings)
        return promptController(context: context, text: strings.renameFileTitle, titleFont: .bold, value: fileName, placeholder: strings.renameFilePlaceholder, characterLimit: TelepathFileRename.maximumNameLength, apply: { value in
            guard let value, let name = TelepathFileRename.normalizedName(value) else {
                return
            }
            apply(name)
        })
    }

    static func withFileName(_ attributes: [TelegramMediaFileAttribute], name: String) -> [TelegramMediaFileAttribute] {
        var result: [TelegramMediaFileAttribute] = []
        var replaced = false
        for attribute in attributes {
            if case .FileName = attribute {
                if !replaced {
                    result.append(.FileName(fileName: name))
                    replaced = true
                }
            } else {
                result.append(attribute)
            }
        }
        if !replaced {
            result.insert(.FileName(fileName: name), at: 0)
        }
        return result
    }

    /// An own message whose file is still on its way out: not yet on the server, or failed.
    static func isSending(_ message: EngineRawMessage) -> Bool {
        return message.id.namespace == Namespaces.Message.Local && !message.flags.contains(.Incoming) && message.groupingKey == nil
    }

    /// The document a "rename file" item applies to: the only media of the message, shown as a file (not a sticker,
    /// voice or round message, GIF or video). A sent message must also be editable, which the menu checks.
    static func renamableFile(message: EngineRawMessage) -> TelegramMediaFile? {
        guard message.id.namespace == Namespaces.Message.Cloud || message.id.namespace == Namespaces.Message.ScheduledCloud || TelepathFileRename.isSending(message) else {
            return nil
        }
        guard message.id.peerId.namespace != Namespaces.Peer.SecretChat else {
            return nil
        }
        if message.attributes.contains(where: { $0 is RichTextMessageAttribute }) {
            return nil
        }
        var file: TelegramMediaFile?
        for media in message.media {
            if let value = media as? TelegramMediaFile {
                if file != nil {
                    return nil
                }
                file = value
            } else if media is TelegramMediaWebpage {
                continue
            } else {
                return nil
            }
        }
        guard let file, file.fileName != nil else {
            return nil
        }
        if file.isSticker || file.isCustomEmoji || file.isVoice || file.isInstantVideo || file.isAnimated || file.isVideo {
            return nil
        }
        return file
    }

    /// The same data as a new local document named `name`, ready to be uploaded by an edit; nil when the data is not on
    /// this device. The thumbnail is carried over only when it is here too: the uploader cannot fetch a cloud thumbnail
    /// through a standalone reference.
    static func renamedFileForUpload(context: AccountContext, file: TelegramMediaFile, name: String) -> TelegramMediaFile? {
        let resources = context.engine.resources
        let sourceId = EngineMediaResource.Id(file.resource.id)
        guard resources.completedResourcePath(id: sourceId) != nil else {
            return nil
        }
        let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: file.size)
        resources.copyResourceData(from: sourceId, to: EngineMediaResource.Id(resource.id), synchronous: true)
        guard resources.completedResourcePath(id: EngineMediaResource.Id(resource.id)) != nil else {
            return nil
        }

        var previewRepresentations: [TelegramMediaImageRepresentation] = []
        if let thumbnail = smallestImageRepresentation(file.previewRepresentations), resources.completedResourcePath(id: EngineMediaResource.Id(thumbnail.resource.id)) != nil {
            let thumbnailResource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
            resources.copyResourceData(from: EngineMediaResource.Id(thumbnail.resource.id), to: EngineMediaResource.Id(thumbnailResource.id), synchronous: true)
            if resources.completedResourcePath(id: EngineMediaResource.Id(thumbnailResource.id)) != nil {
                previewRepresentations.append(TelegramMediaImageRepresentation(dimensions: thumbnail.dimensions, resource: thumbnailResource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false))
            }
        }

        return TelegramMediaFile(
            fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)),
            partialReference: nil,
            resource: resource,
            previewRepresentations: previewRepresentations,
            videoThumbnails: [],
            immediateThumbnailData: file.immediateThumbnailData,
            mimeType: file.mimeType,
            size: file.size,
            attributes: TelepathFileRename.withFileName(file.attributes, name: name),
            alternativeRepresentations: []
        )
    }

    static func renameFile(context: AccountContext, message: EngineRawMessage, present: @escaping (ViewController) -> Void) {
        if TelepathFileRename.isSending(message) {
            TelepathFileRename.renamePendingFile(context: context, message: message, present: present)
        } else {
            TelepathFileRename.renameSentFile(context: context, message: message, present: present)
        }
    }

    /// Renames the document of a message that is still being sent: the same message goes out again with the renamed
    /// document, which keeps the local data, and the old one is cancelled. Text, entities, reply, topic and the send
    /// options the message carries (silent, send as, paid stars, effect, suggested post, spoiler, media position) are
    /// kept.
    static func renamePendingFile(context: AccountContext, message: EngineRawMessage, present: @escaping (ViewController) -> Void) {
        guard let file = TelepathFileRename.renamableFile(message: message), let currentName = file.fileName else {
            return
        }
        let messageId = message.id
        let peerId = message.id.peerId
        let text = message.text
        let threadId = message.threadId
        var attributes: [EngineMessage.Attribute] = []
        var replySubject: EngineMessageReplySubject?
        for attribute in message.attributes {
            if let reply = attribute as? ReplyMessageAttribute {
                replySubject = EngineMessageReplySubject(messageId: reply.messageId, quote: reply.quote, innerSubject: reply.innerSubject)
            } else if let paidStars = attribute as? PaidStarsMessageAttribute {
                // the price the sender agreed to goes with the new copy, or a chat that charges for messages rejects
                // it. not postponed: the undo window that would release a postponed send belongs to the old message.
                attributes.append(PaidStarsMessageAttribute(stars: paidStars.stars, postponeSending: false))
            } else if attribute is TextEntitiesMessageAttribute || attribute is NotificationInfoMessageAttribute || attribute is SendAsMessageAttribute || attribute is InvertMediaMessageAttribute || attribute is MediaSpoilerMessageAttribute || attribute is EffectMessageAttribute || attribute is SuggestedPostMessageAttribute {
                attributes.append(attribute)
            }
        }
        var inlineStickers: [EngineMedia.Id: EngineRawMedia] = [:]
        for attribute in attributes {
            if let entities = attribute as? TextEntitiesMessageAttribute {
                for entity in entities.entities {
                    if case let .CustomEmoji(_, fileId) = entity.type {
                        let mediaId = EngineMedia.Id(namespace: Namespaces.Media.CloudFile, id: fileId)
                        if let emojiFile = message.associatedMedia[mediaId] {
                            inlineStickers[mediaId] = emojiFile
                        }
                    }
                }
            }
        }

        present(TelepathFileRename.namePrompt(context: context, fileName: currentName, apply: { name in
            guard name != currentName else {
                return
            }
            // the message may have reached the server while the prompt was open; sending it again then would post a
            // second copy.
            let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Message(id: messageId))
            |> deliverOnMainQueue).startStandalone(next: { current in
                guard current != nil else {
                    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                    present(textAlertController(context: context, title: nil, text: TelepathStrings(presentationData.strings).renameFileAlreadySent, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
                    return
                }
                let renamedFile = TelegramMediaFile(
                    fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)),
                    partialReference: nil,
                    resource: file.resource,
                    previewRepresentations: file.previewRepresentations,
                    videoThumbnails: file.videoThumbnails,
                    immediateThumbnailData: file.immediateThumbnailData,
                    mimeType: file.mimeType,
                    size: file.size,
                    attributes: TelepathFileRename.withFileName(file.attributes, name: name),
                    alternativeRepresentations: []
                )
                let enqueueMessage: EnqueueMessage = .message(text: text, attributes: attributes, inlineStickers: inlineStickers, mediaReference: .standalone(media: renamedFile), threadId: threadId, replyToMessageId: replySubject, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
                let _ = (enqueueMessages(account: context.account, peerId: peerId, messages: [enqueueMessage])
                |> deliverOnMainQueue).startStandalone(next: { _ in
                    let _ = context.engine.messages.deleteMessagesInteractively(messageIds: [messageId], type: .forEveryone).startStandalone()
                })
            })
        }))
    }

    /// Renames the document of a sent message by editing it: the caption, its entities and the media position are kept,
    /// only the document is replaced. The upload runs through the pending-edit manager, so the bubble shows its progress
    /// and the menu can cancel it.
    static func renameSentFile(context: AccountContext, message: EngineRawMessage, present: @escaping (ViewController) -> Void) {
        guard let file = TelepathFileRename.renamableFile(message: message), let currentName = file.fileName else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let downloadFirst = TelepathStrings(presentationData.strings).renameFileDownloadFirst
        guard context.engine.resources.completedResourcePath(id: EngineMediaResource.Id(file.resource.id)) != nil else {
            present(textAlertController(context: context, title: nil, text: downloadFirst, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
            return
        }
        let messageId = message.id
        let text = message.text
        let entities = message.textEntitiesAttribute
        let webpagePreviewAttribute = message.webpagePreviewAttribute
        let invertMediaAttribute = message.attributes.first(where: { $0 is InvertMediaMessageAttribute }) as? InvertMediaMessageAttribute
        var inlineStickers: [EngineMedia.Id: EngineRawMedia] = [:]
        for entity in entities?.entities ?? [] {
            if case let .CustomEmoji(_, fileId) = entity.type {
                let mediaId = EngineMedia.Id(namespace: Namespaces.Media.CloudFile, id: fileId)
                if let emojiFile = message.associatedMedia[mediaId] {
                    inlineStickers[mediaId] = emojiFile
                }
            }
        }

        present(TelepathFileRename.namePrompt(context: context, fileName: currentName, apply: { name in
            guard name != currentName else {
                return
            }
            Queue.concurrentDefaultQueue().async {
                let renamedFile = TelepathFileRename.renamedFileForUpload(context: context, file: file, name: name)
                Queue.mainQueue().async {
                    guard let renamedFile else {
                        present(textAlertController(context: context, title: nil, text: downloadFirst, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
                        return
                    }
                    context.account.pendingUpdateMessageManager.add(messageId: messageId, text: text, media: .update(.standalone(media: renamedFile)), entities: entities, richText: nil, inlineStickers: inlineStickers, webpagePreviewAttribute: webpagePreviewAttribute, invertMediaAttribute: invertMediaAttribute, disableUrlPreview: false)
                }
            }
        }))
    }
}
