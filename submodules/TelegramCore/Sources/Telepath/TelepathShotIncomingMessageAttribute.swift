import Foundation
import Postbox

// Telepath: the shot (a picture of messages). presentation-only markers on the shot's copies of messages; none is
// registered for persistence, so they never reach storage.

/// Marks an own message that the shot draws as incoming ("own messages as incoming").
public final class TelepathShotIncomingMessageAttribute: MessageAttribute {
    public let isPreview: Bool

    public init() {
        self.isPreview = true
    }

    public init(decoder: PostboxDecoder) {
        self.isPreview = false
    }

    public func encode(_ encoder: PostboxEncoder) {
    }
}

/// Hides the author's avatar in a shot, and with it the avatar's layout column.
public final class TelepathShotHideAvatarMessageAttribute: MessageAttribute {
    public init() {
    }

    public init(decoder: PostboxDecoder) {
    }

    public func encode(_ encoder: PostboxEncoder) {
    }
}

/// Whether a shot shows the day along with the message's time.
public final class TelepathShotTimeMessageAttribute: MessageAttribute {
    public let showsDate: Bool

    public init(showsDate: Bool) {
        self.showsDate = showsDate
    }

    public init(decoder: PostboxDecoder) {
        self.showsDate = false
    }

    public func encode(_ encoder: PostboxEncoder) {
    }
}

/// The shot's copy of a message: the author, the message's identity and the stored history stay as they are.
public func telepathShotMessage(_ message: Message, accountPeerId: PeerId, showOwnMessagesAsIncoming: Bool, showUserpics: Bool = true, showDate: Bool = true) -> Message {
    var result = message.withUpdatedAttributes(message.attributes + [TelepathShotTimeMessageAttribute(showsDate: showDate)])
    if !showUserpics {
        result = result.withUpdatedAttributes(result.attributes + [TelepathShotHideAvatarMessageAttribute()])
    }
    if showOwnMessagesAsIncoming, message.author?.id == accountPeerId, !message.effectivelyIncoming(accountPeerId) {
        result = result.withUpdatedFlags(result.flags.union(.Incoming)).withUpdatedAttributes(result.attributes + [TelepathShotIncomingMessageAttribute()])
    }
    return result
}
