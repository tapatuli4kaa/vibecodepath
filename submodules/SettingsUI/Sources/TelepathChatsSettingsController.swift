import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

// Telepath: Settings ▸ telepath ▸ Appearance ▸ Chats & Channels, without
// icons.

private enum TelepathChatsSection: Int32 {
    case chatList
    case channels
    case pullToNext
    case chats
}

private enum TelepathChatsEntry: ItemListNodeEntry {
    case chatListHeader(String)
    case swipeOptions(String, Bool)
    case swipeToDelete(String, Bool, enabled: Bool)
    case compactChatList(String, Bool)
    case unlimitedPinnedChats(String, Bool)
    case unlimitedPinnedChatsInfo(String)
    case channelsHeader(String)
    case disableWelcomeMessage(String, Bool)
    case disableJoinMessage(String, Bool)
    case disableSimilarChannels(String, Bool)
    case pullToNextHeader(String)
    case pullToNextChannel(String, Bool)
    case pullToNextTopic(String, Bool)
    case disableCustomBackground(String, Bool)
    case avatarOnlineIndicator(String, Bool)

    var section: ItemListSectionId {
        switch self {
        case .chatListHeader, .swipeOptions, .swipeToDelete, .compactChatList, .unlimitedPinnedChats, .unlimitedPinnedChatsInfo:
            return TelepathChatsSection.chatList.rawValue
        case .channelsHeader, .disableWelcomeMessage, .disableJoinMessage, .disableSimilarChannels:
            return TelepathChatsSection.channels.rawValue
        case .pullToNextHeader, .pullToNextChannel, .pullToNextTopic:
            return TelepathChatsSection.pullToNext.rawValue
        case .disableCustomBackground, .avatarOnlineIndicator:
            return TelepathChatsSection.chats.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .chatListHeader:
            return 0
        case .swipeOptions:
            return 1
        case .swipeToDelete:
            return 2
        case .compactChatList:
            return 3
        case .unlimitedPinnedChats:
            return 4
        case .unlimitedPinnedChatsInfo:
            return 5
        case .channelsHeader:
            return 6
        case .disableWelcomeMessage:
            return 7
        case .disableJoinMessage:
            return 8
        case .disableSimilarChannels:
            return 9
        case .pullToNextHeader:
            return 10
        case .pullToNextChannel:
            return 11
        case .pullToNextTopic:
            return 12
        case .disableCustomBackground:
            return 13
        case .avatarOnlineIndicator:
            return 14
        }
    }

    static func ==(lhs: TelepathChatsEntry, rhs: TelepathChatsEntry) -> Bool {
        switch lhs {
        case let .chatListHeader(text):
            if case .chatListHeader(text) = rhs {
                return true
            } else {
                return false
            }
        case let .swipeOptions(title, value):
            if case .swipeOptions(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .swipeToDelete(title, value, enabled):
            if case .swipeToDelete(title, value, enabled) = rhs {
                return true
            } else {
                return false
            }
        case let .compactChatList(title, value):
            if case .compactChatList(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .unlimitedPinnedChats(title, value):
            if case .unlimitedPinnedChats(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .unlimitedPinnedChatsInfo(text):
            if case .unlimitedPinnedChatsInfo(text) = rhs {
                return true
            } else {
                return false
            }
        case let .channelsHeader(text):
            if case .channelsHeader(text) = rhs {
                return true
            } else {
                return false
            }
        case let .disableWelcomeMessage(title, value):
            if case .disableWelcomeMessage(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .disableJoinMessage(title, value):
            if case .disableJoinMessage(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .disableSimilarChannels(title, value):
            if case .disableSimilarChannels(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .pullToNextHeader(text):
            if case .pullToNextHeader(text) = rhs {
                return true
            } else {
                return false
            }
        case let .pullToNextChannel(title, value):
            if case .pullToNextChannel(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .pullToNextTopic(title, value):
            if case .pullToNextTopic(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .disableCustomBackground(title, value):
            if case .disableCustomBackground(title, value) = rhs {
                return true
            } else {
                return false
            }
        case let .avatarOnlineIndicator(title, value):
            if case .avatarOnlineIndicator(title, value) = rhs {
                return true
            } else {
                return false
            }
        }
    }

    /// Telepath: the row's name in a tp://settings link.
    var deepLink: String? {
        switch self {
        case .chatListHeader, .unlimitedPinnedChatsInfo, .channelsHeader, .pullToNextHeader:
            return nil
        case .swipeOptions:
            return telepathRow(deepLink: "chats/swipe-options")
        case .swipeToDelete:
            return telepathRow(deepLink: "chats/swipe-to-delete")
        case .compactChatList:
            return telepathRow(deepLink: "chats/compact-chat-list")
        case .unlimitedPinnedChats:
            return telepathRow(deepLink: "chats/unlimited-pinned-chats")
        case .disableWelcomeMessage:
            return telepathRow(deepLink: "chats/disable-welcome-message")
        case .disableJoinMessage:
            return telepathRow(deepLink: "chats/disable-join-message")
        case .disableSimilarChannels:
            return telepathRow(deepLink: "chats/disable-similar-channels")
        case .pullToNextChannel:
            return telepathRow(deepLink: "chats/pull-to-next-channel")
        case .pullToNextTopic:
            return telepathRow(deepLink: "chats/pull-to-next-topic")
        case .disableCustomBackground:
            return telepathRow(deepLink: "chats/disable-custom-background")
        case .avatarOnlineIndicator:
            return telepathRow(deepLink: "chats/avatar-online-indicator")
        }
    }

    static func <(lhs: TelepathChatsEntry, rhs: TelepathChatsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathChatsArguments
        switch self {
        case let .chatListHeader(text), let .channelsHeader(text), let .pullToNextHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .unlimitedPinnedChatsInfo(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .swipeToDelete(title, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                TelepathFlags.swipeToDeleteChat = value
                arguments.updated()
            })
        case let .swipeOptions(title, value), let .compactChatList(title, value), let .unlimitedPinnedChats(title, value), let .disableWelcomeMessage(title, value), let .disableJoinMessage(title, value), let .disableSimilarChannels(title, value), let .pullToNextChannel(title, value), let .pullToNextTopic(title, value), let .disableCustomBackground(title, value), let .avatarOnlineIndicator(title, value):
            let entry = self
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                entry.apply(value)
                arguments.updated()
            })
        }
    }

    /// Stores a switch's new value.
    private func apply(_ value: Bool) {
        switch self {
        case .swipeOptions:
            TelepathFlags.chatListSwipeOptions = value
        case .swipeToDelete:
            TelepathFlags.swipeToDeleteChat = value
        case .compactChatList:
            TelepathFlags.compactChatList = value
        case .unlimitedPinnedChats:
            TelepathFlags.unlimitedPinnedChats = value
        case .disableWelcomeMessage:
            TelepathFlags.disableWelcomeMessage = value
        case .disableJoinMessage:
            TelepathFlags.disableChannelJoinedMessage = value
        case .disableSimilarChannels:
            TelepathFlags.disableSimilarChannels = value
        case .pullToNextChannel:
            TelepathFlags.pullToNextChannel = value
        case .pullToNextTopic:
            TelepathFlags.pullToNextTopic = value
        case .disableCustomBackground:
            TelepathFlags.disableCustomBackground = value
        case .avatarOnlineIndicator:
            TelepathFlags.chatAvatarOnlineIndicator = value
        case .chatListHeader, .unlimitedPinnedChatsInfo, .channelsHeader, .pullToNextHeader:
            break
        }
    }
}

private final class TelepathChatsArguments {
    let updated: () -> Void

    init(updated: @escaping () -> Void) {
        self.updated = updated
    }
}

private func telepathChatsEntries(strings: TelepathStrings) -> [TelepathChatsEntry] {
    var entries: [TelepathChatsEntry] = []
    entries.append(.chatListHeader(strings.chatsChatListHeader))
    entries.append(.swipeOptions(strings.chatsSwipeOptions, TelepathFlags.chatListSwipeOptions))
    entries.append(.swipeToDelete(strings.chatsSwipeToDelete, TelepathFlags.swipeToDeleteChat, enabled: TelepathFlags.chatListSwipeOptions))
    entries.append(.compactChatList(strings.chatsCompactChatList, TelepathFlags.compactChatList))
    entries.append(.unlimitedPinnedChats(strings.chatsUnlimitedPinnedChats, TelepathFlags.unlimitedPinnedChats))
    entries.append(.unlimitedPinnedChatsInfo(strings.chatsUnlimitedPinnedChatsInfo))
    entries.append(.channelsHeader(strings.chatsChannelsHeader))
    entries.append(.disableWelcomeMessage(strings.chatsDisableWelcomeMessage, TelepathFlags.disableWelcomeMessage))
    entries.append(.disableJoinMessage(strings.chatsDisableJoinMessage, TelepathFlags.disableChannelJoinedMessage))
    entries.append(.disableSimilarChannels(strings.chatsDisableSimilarChannels, TelepathFlags.disableSimilarChannels))
    entries.append(.pullToNextHeader(strings.chatsPullToNextHeader))
    entries.append(.pullToNextChannel(strings.chatsPullToNextChannel, TelepathFlags.pullToNextChannel))
    entries.append(.pullToNextTopic(strings.chatsPullToNextTopic, TelepathFlags.pullToNextTopic))
    entries.append(.disableCustomBackground(strings.chatsDisableCustomBackground, TelepathFlags.disableCustomBackground))
    entries.append(.avatarOnlineIndicator(strings.chatsAvatarOnlineIndicator, TelepathFlags.chatAvatarOnlineIndicator))
    return entries
}

// Telepath: `focus`, a tp://settings link's row.
func telepathChatsSettingsController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    let version = ValuePromise<Int>(0, ignoreRepeated: false)
    let arguments = TelepathChatsArguments(updated: {
        version.set(0)
    })

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, version.get(), flagsUpdated)
    |> map { presentationData, _, _ -> (ItemListControllerState, (ItemListNodeState, TelepathChatsArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.chatsTitle), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = telepathChatsEntries(strings: strings)
        let scrollToItem = focus?.update(rows: entries.map { $0.deepLink })
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scrollToItem, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    focus?.install(in: controller, context: context)
    return controller
}
