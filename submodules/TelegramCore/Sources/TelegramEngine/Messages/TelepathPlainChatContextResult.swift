import Foundation
import Postbox

/// Telepath: "send without via @bot" (settings ▸ telepath ▸ messages, `TelepathFlags.sendInlineResultsWithoutVia`).
///
/// the server marks a message "via @bot" because it builds it itself from `messages.sendInlineBotResult(queryId, id)`;
/// its `hide_via` flag is honoured only for the bots the config names (the GIF panel's). so the result's content is
/// sent as an ordinary message instead: without `OutgoingChatContextResultMessageAttribute`, which is what routes a
/// pending message to `sendInlineBotResult`, and without `InlineBotMessageAttribute`.
///
/// a user cannot send reply markup, so the result's buttons are dropped, and the message has no `inline_message_id`
/// the bot could edit later. returns nil for what only a bot can send (games, invoices, widgets) and for content that
/// cannot be rebuilt here; the caller then sends the result through the bot as before.
func telepathPlainMessageWithChatContextResult(threadId: Int64?, result: ChatContextResult, replyToMessageId: EngineMessageReplySubject?, replyToStoryId: StoryId?, silentPosting: Bool, scheduleTime: Int32?, sendPaidMessageStars: StarsAmount?, postpone: Bool, correlationId: Int64?) -> EnqueueMessage? {
    var attributes: [MessageAttribute] = []
    if let scheduleTime = scheduleTime {
        attributes.append(OutgoingScheduleInfoMessageAttribute(scheduleTime: scheduleTime, repeatPeriod: nil))
    }
    if silentPosting {
        attributes.append(NotificationInfoMessageAttribute(flags: .muted))
    }
    if let sendPaidMessageStars = sendPaidMessageStars {
        attributes.append(PaidStarsMessageAttribute(stars: sendPaidMessageStars, postponeSending: postpone))
    }

    let text: String
    var media: Media?
    switch result.message {
    case let .auto(caption, entities, _):
        switch result {
        case let .internalReference(internalReference):
            if internalReference.type == "game" {
                return nil
            }
            if let file = internalReference.file, internalReference.type == "gif" {
                media = telepathPlainCloudFile(file)
            } else if let image = internalReference.image {
                media = telepathPlainCloudImage(image)
            } else if let file = internalReference.file {
                media = telepathPlainCloudFile(file)
            }
        case let .externalReference(externalReference):
            media = telepathPlainExternalMedia(externalReference)
        }
        if media == nil {
            return nil
        }
        if let entities = entities {
            attributes.append(entities)
        }
        text = caption
    case let .text(value, entities, richText, disableUrlPreview, previewParameters, _):
        if let richText = richText {
            attributes.append(richText)
        } else if let entities = entities {
            attributes.append(entities)
        }
        if let previewParameters = previewParameters {
            attributes.append(previewParameters)
        }
        if disableUrlPreview {
            attributes.append(OutgoingContentInfoMessageAttribute(flags: [.disableLinkPreviews]))
        }
        text = value
    case let .webpage(value, entities, url, previewParameters, _):
        // the preview of an ordinary message is the first link of its text, so the page must be in it.
        if !value.contains(url) {
            return nil
        }
        if let entities = entities {
            attributes.append(entities)
        }
        if let previewParameters = previewParameters {
            attributes.append(previewParameters)
        }
        text = value
    case let .mapLocation(location, _):
        media = location
        text = ""
    case let .contact(contact, _):
        media = contact
        text = ""
    case .invoice, .widget:
        return nil
    }
    if text.isEmpty && media == nil {
        return nil
    }
    return .message(text: text, attributes: attributes, inlineStickers: [:], mediaReference: media.flatMap { .standalone(media: $0) }, threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: replyToStoryId, localGroupingKey: nil, correlationId: correlationId, bubbleUpEmojiOrStickersets: [])
}

/// a photo the result carries from Telegram's cloud: sent as `inputMediaPhoto`, which needs its file reference.
private func telepathPlainCloudImage(_ image: TelegramMediaImage) -> Media? {
    guard let reference = image.reference, case let .cloud(_, _, fileReference) = reference, fileReference != nil else {
        return nil
    }
    return image
}

/// a document the result carries from Telegram's cloud (a sticker, GIF, file): sent as `inputMediaDocument`.
private func telepathPlainCloudFile(_ file: TelegramMediaFile) -> Media? {
    guard file.resource is CloudDocumentMediaResource else {
        return nil
    }
    return file
}

/// a result whose content is a link to a file on the web: the uploader fetches the file through its resource
/// (`HttpReferenceMediaResource` / `WebFileReferenceMediaResource`) and uploads it as the account's own media.
private func telepathPlainExternalMedia(_ externalReference: ChatContextResult.ExternalReference) -> Media? {
    guard let content = externalReference.content else {
        return nil
    }
    let mimeType = content.mimeType
    if mimeType.hasPrefix("text/") {
        // a web page (an article or a video on a site), not a file.
        return nil
    }
    let thumbnailDimensions = externalReference.thumbnail?.dimensions

    var randomId: Int64 = 0
    arc4random_buf(&randomId, 8)

    switch externalReference.type {
    case "photo":
        if !mimeType.isEmpty && !mimeType.hasPrefix("image/") {
            return nil
        }
        let dimensions = content.dimensions ?? thumbnailDimensions ?? PixelDimensions(width: 512, height: 512)
        return TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: randomId), representations: [TelegramMediaImageRepresentation(dimensions: dimensions, resource: content.resource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false)], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
    case "document", "gif", "audio", "voice", "video":
        if externalReference.type == "video" && !mimeType.hasPrefix("video/") {
            return nil
        }
        var videoThumbnails: [TelegramMediaFile.VideoThumbnail] = []
        var previewRepresentations: [TelegramMediaImageRepresentation] = []
        if let thumbnail = externalReference.thumbnail {
            let dimensions = thumbnail.dimensions ?? PixelDimensions(width: 128, height: 128)
            if thumbnail.mimeType.hasPrefix("video/") {
                videoThumbnails.append(TelegramMediaFile.VideoThumbnail(dimensions: dimensions, resource: thumbnail.resource))
            } else {
                previewRepresentations.append(TelegramMediaImageRepresentation(dimensions: dimensions, resource: thumbnail.resource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false))
            }
        }

        var fileName = "file"
        var contentUrl: String?
        if let resource = content.resource as? HttpReferenceMediaResource {
            contentUrl = resource.url
        } else if let resource = content.resource as? WebFileReferenceMediaResource {
            contentUrl = resource.url
        }
        if let contentUrl = contentUrl, let url = URL(string: contentUrl), !url.lastPathComponent.isEmpty, url.lastPathComponent != "/" {
            fileName = url.lastPathComponent
        }

        var fileAttributes: [TelegramMediaFileAttribute] = [.FileName(fileName: fileName)]
        let duration = content.duration ?? 0.0
        switch externalReference.type {
        case "gif":
            fileAttributes.append(.Animated)
            if let dimensions = content.dimensions ?? thumbnailDimensions {
                fileAttributes.append(.ImageSize(size: dimensions))
                fileAttributes.append(.Video(duration: duration, size: dimensions, flags: [], preloadSize: nil, coverTime: nil, videoCodec: nil))
            }
        case "video":
            let dimensions = content.dimensions ?? thumbnailDimensions ?? PixelDimensions(width: 640, height: 360)
            fileAttributes.append(.Video(duration: duration, size: dimensions, flags: [.supportsStreaming], preloadSize: nil, coverTime: nil, videoCodec: nil))
        case "audio", "voice":
            fileAttributes.append(.Audio(isVoice: externalReference.type == "voice", duration: Int(Int32(duration)), title: externalReference.title, performer: externalReference.description, waveform: nil))
        default:
            if let dimensions = content.dimensions {
                fileAttributes.append(.ImageSize(size: dimensions))
            }
        }

        return TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: randomId), partialReference: nil, resource: content.resource, previewRepresentations: previewRepresentations, videoThumbnails: videoThumbnails, immediateThumbnailData: nil, mimeType: mimeType.isEmpty ? "application/octet-stream" : mimeType, size: content.size > 0 ? Int64(content.size) : nil, attributes: fileAttributes, alternativeRepresentations: [])
    default:
        return nil
    }
}

/// stores the result's cloud photo or document over the copy Postbox already holds under the same id, before the
/// message is enqueued.
///
/// Postbox keeps one record per media id: a message stored with a media id that is already stored (the same sticker,
/// GIF or round video in an earlier message of any chat) only references the stored copy, and the copy it carries is
/// dropped. that copy keeps the file reference of whatever context stored it, which may have expired: the send then
/// failed with FILE_REFERENCE_EXPIRED, and its retry cannot revalidate the reference either, since an inline result is
/// not a context the revalidation knows (it falls back to the saved GIFs). writing the result's copy refreshes the
/// reference for the new message (and for the older ones sharing the record). the media keeps its cloud id: under a
/// local id the chat would show a local file, which a round video does not stream, and its node is not rebuilt when
/// the sent message arrives with the same resource.
func telepathRefreshStoredCloudMedia(transaction: Transaction, message: EnqueueMessage) {
    guard case let .message(_, attributes, _, mediaReference, _, _, _, _, _, _) = message else {
        return
    }
    if attributes.contains(where: { $0 is OutgoingChatContextResultMessageAttribute }) {
        // sent through the bot: the server builds the message from the result.
        return
    }
    guard let media = mediaReference?.media, let id = media.id, id.namespace == Namespaces.Media.CloudFile || id.namespace == Namespaces.Media.CloudImage else {
        return
    }
    let _ = transaction.updateMedia(id, update: media)
}
