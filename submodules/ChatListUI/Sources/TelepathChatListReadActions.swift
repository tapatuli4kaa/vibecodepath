import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ContextUI

// telepath: the chat list's read actions (telepath ▸ messages ▸ read actions).
//
// - "Read Mentions" / "Read Reactions" in a chat's long-press menu clear only the @ or the heart badge, without
//   reading the chat.
// - "Read All Chats" in the long-press menus of the all chats tab and of the chats tab bar item reads every unread
//   chat outside the archive, as the edit-mode toolbar's "Read All" does on all chats.

/// the chat's unseen mentions and reactions, once, for the read actions; zeros when neither action is on or the
/// chat is a secret one (its badges are local).
func telepathChatListUnseenCounts(context: AccountContext, peerId: EnginePeer.Id) -> Signal<(mentions: Int32, reactions: Int32), NoError> {
    if !TelepathFlags.readActionsMentions && !TelepathFlags.readActionsReactions {
        return .single((0, 0))
    }
    if peerId.namespace == Namespaces.Peer.SecretChat {
        return .single((0, 0))
    }
    return context.account.viewTracker.unseenPersonalMessagesAndReactionCount(peerId: peerId, threadId: nil)
    |> take(1)
    |> map { counts -> (mentions: Int32, reactions: Int32) in
        return (counts.mentionCount, counts.reactionCount)
    }
}

/// the read actions for a chat's long-press menu in the chat list.
func telepathChatListReadActionItems(context: AccountContext, peerId: EnginePeer.Id, unseenMentionCount: Int32, unseenReactionCount: Int32) -> [ContextMenuItem] {
    let strings = TelepathStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    var items: [ContextMenuItem] = []

    if TelepathFlags.readActionsMentions, unseenMentionCount > 0, peerId.namespace != Namespaces.Peer.SecretChat {
        items.append(.action(ContextMenuActionItem(text: strings.readActionsReadMentions, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Mention"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.default)
            let _ = clearPeerUnseenPersonalMessagesInteractively(account: context.account, peerId: peerId, threadId: nil).startStandalone()
        })))
    }

    if TelepathFlags.readActionsReactions, unseenReactionCount > 0, peerId.namespace != Namespaces.Peer.SecretChat {
        items.append(.action(ContextMenuActionItem(text: strings.readActionsReadReactions, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Reactions"), color: theme.contextMenu.primaryColor)
        }, action: { _, f in
            f(.default)
            let _ = clearPeerUnseenReactionsAndPollVotesInteractively(account: context.account, peerId: peerId, threadId: nil).startStandalone()
        })))
    }

    return items
}

/// "Read All" for the whole chat list: every unread chat outside the archive.
public func telepathReadAllChatsContextItem(context: AccountContext, title: String) -> ContextMenuItem {
    return .action(ContextMenuActionItem(text: title, icon: { theme in
        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/ReadAll"), color: theme.contextMenu.primaryColor)
    }, action: { _, f in
        f(.default)
        let _ = context.engine.messages.markAllChatsAsReadInteractively(items: [(groupId: .root, filterPredicate: nil)]).startStandalone()
    }))
}

/// whether "Read All" belongs in a menu: the option is on, the menu is about the whole list, and something outside
/// the archive is unread.
public func telepathAllChatsHaveUnread(context: AccountContext, isAllChatsTab: Bool) -> Signal<Bool, NoError> {
    guard isAllChatsTab, TelepathFlags.readActionsAllChats else {
        return .single(false)
    }
    return context.engine.messages.unreadChatListPeerIds(groupId: .root, filterPredicate: nil)
    |> take(1)
    |> map { peerIds -> Bool in
        return !peerIds.isEmpty
    }
}
