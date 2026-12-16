import Foundation
import Postbox

public struct OutgoingContentInfoFlags: OptionSet {
    public var rawValue: Int32
    
    public init() {
        self.rawValue = 0
    }
    
    public init(rawValue: Int32) {
        self.rawValue = rawValue
    }
    
    public static let disableLinkPreviews = OutgoingContentInfoFlags(rawValue: 1 << 0)
}

public class OutgoingContentInfoMessageAttribute: MessageAttribute {
    public let flags: OutgoingContentInfoFlags
    
    public init(flags: OutgoingContentInfoFlags) {
        self.flags = flags
    }
    
    required public init(decoder: PostboxDecoder) {
        self.flags = OutgoingContentInfoFlags(rawValue: decoder.decodeInt32ForKey("f", orElse: 0))
    }
    
    public func encode(_ encoder: PostboxEncoder) {
        encoder.encodeInt32(self.flags.rawValue, forKey: "f")
    }
    
    public func withUpdatedFlags(_ flags: OutgoingContentInfoFlags) -> OutgoingContentInfoMessageAttribute {
        return OutgoingContentInfoMessageAttribute(flags: flags)
    }
}

extension EnqueueMessage {
    // Telepath: "hide link previews": every message is sent without a link preview. stored with the message, so
    // scheduled and offline sends keep it.
    func withTelepathLinkPreviewPolicy() -> EnqueueMessage {
        switch self {
        case let .message(text, attributes, inlineStickers, mediaReference, threadId, replyToMessageId, replyToStoryId, localGroupingKey, correlationId, bubbleUpEmojiOrStickersets):
            guard TelepathFlags.hidePreviewLinks else {
                return self
            }
            var updatedAttributes: [MessageAttribute] = []
            var contentFlags: OutgoingContentInfoFlags = [.disableLinkPreviews]
            for attribute in attributes {
                if let attribute = attribute as? OutgoingContentInfoMessageAttribute {
                    contentFlags.formUnion(attribute.flags)
                } else if !(attribute is WebpagePreviewMessageAttribute) {
                    updatedAttributes.append(attribute)
                }
            }
            updatedAttributes.append(OutgoingContentInfoMessageAttribute(flags: contentFlags))
            let updatedMediaReference = mediaReference?.media is TelegramMediaWebpage ? nil : mediaReference
            return .message(text: text, attributes: updatedAttributes, inlineStickers: inlineStickers, mediaReference: updatedMediaReference, threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets)
        case .forward:
            return self
        }
    }
}
