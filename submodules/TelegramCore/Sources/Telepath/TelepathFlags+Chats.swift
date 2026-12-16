import Foundation
import SwiftSignalKit

// Telepath: the options of Settings ▸ telepath ▸ Appearance ▸ Chats & Channels, with their defaults.
extension TelepathFlags {
    // MARK: - Chat list

    /// Swiping a chat list row shows its actions (pin, mute, archive, delete…).
    public static var chatListSwipeOptions: Bool {
        get { return bool("chatListSwipeOptions", true) }
        set { setBool("chatListSwipeOptions", newValue) }
    }

    /// The swipe actions include deleting the chat; only with `chatListSwipeOptions`.
    public static var swipeToDeleteChat: Bool {
        get { return bool("swipeToDeleteChat", true) }
        set { setBool("swipeToDeleteChat", newValue) }
    }

    /// Smaller avatars and one-line previews in the chat list.
    public static var compactChatList: Bool {
        get { return bool("compactChatList", false) }
        set { setBool("compactChatList", newValue) }
    }

    /// Chats pinned past the server's limit stay pinned on this device instead of showing the limit screen. Read on
    /// the Postbox queue.
    public static var unlimitedPinnedChats: Bool {
        get { return bool("unlimitedPinnedChats", true) }
        set { setBool("unlimitedPinnedChats", newValue) }
    }

    // MARK: - Channels

    /// No business welcome message in chats with bots and businesses.
    public static var disableWelcomeMessage: Bool {
        get { return bool("disableWelcomeMessage", false) }
        set { setBool("disableWelcomeMessage", newValue) }
    }

    /// No "You joined this channel" service row.
    public static var disableChannelJoinedMessage: Bool {
        get { return bool("disableChannelJoinedMessage", false) }
        set { setBool("disableChannelJoinedMessage", newValue) }
    }

    /// No similar channels, in channels and in their profiles.
    public static var disableSimilarChannels: Bool {
        get { return bool("disableSimilarChannels", false) }
        set { setBool("disableSimilarChannels", newValue) }
    }

    // MARK: - Pull to next

    /// Pulling past the end of a channel opens the next unread one.
    public static var pullToNextChannel: Bool {
        get { return bool("pullToNextChannel", true) }
        set { setBool("pullToNextChannel", newValue) }
    }

    /// Pulling past the end of a topic opens the next unread one.
    public static var pullToNextTopic: Bool {
        get { return bool("pullToNextTopic", true) }
        set { setBool("pullToNextTopic", newValue) }
    }

    // MARK: - Chats

    /// Peer backgrounds set by others are ignored locally; their stored preferences stay as they are.
    public static var disableCustomBackground: Bool {
        get { return bool("disableCustomBackground", false) }
        set { setBool("disableCustomBackground", newValue) }
    }

    /// The chat list's online dot on the avatars of message authors who are online.
    public static var chatAvatarOnlineIndicator: Bool {
        get { return bool("chatAvatarOnlineIndicator", false) }
        set { setBool("chatAvatarOnlineIndicator", newValue) }
    }

    // MARK: - Signals

    /// The value of an option now and whenever it changes.
    public static func signal(_ value: @escaping () -> Bool) -> Signal<Bool, NoError> {
        let updated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)
        return updated
        |> map { _ -> Bool in
            return value()
        }
        |> distinctUntilChanged
    }

    public static var disableWelcomeMessageSignal: Signal<Bool, NoError> {
        return signal({ TelepathFlags.disableWelcomeMessage })
    }

    public static var disableChannelJoinedMessageSignal: Signal<Bool, NoError> {
        return signal({ TelepathFlags.disableChannelJoinedMessage })
    }

    public static var disableSimilarChannelsSignal: Signal<Bool, NoError> {
        return signal({ TelepathFlags.disableSimilarChannels })
    }

    public static var disableCustomBackgroundSignal: Signal<Bool, NoError> {
        return signal({ TelepathFlags.disableCustomBackground })
    }

    public static var chatAvatarOnlineIndicatorSignal: Signal<Bool, NoError> {
        return signal({ TelepathFlags.chatAvatarOnlineIndicator })
    }

    public static var compactChatListSignal: Signal<Bool, NoError> {
        return signal({ TelepathFlags.compactChatList })
    }

    /// `chatListSwipeOptions` in bit 0 and `swipeToDeleteChat` in bit 1, as they are published to chat rows.
    public static var chatListSwipeSettings: Signal<Int32, NoError> {
        let updated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)
        return updated
        |> map { _ -> Int32 in
            return (TelepathFlags.chatListSwipeOptions ? 1 : 0) | (TelepathFlags.swipeToDeleteChat ? 2 : 0)
        }
        |> distinctUntilChanged
    }
}
