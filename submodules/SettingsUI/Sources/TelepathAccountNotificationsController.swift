import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import ItemListPeerItem
import PresentationDataUtils
import AccountContext
import AccountUtils

// telepath ▸ accounts ▸ notifications: one switch per signed-in account. an account switched off is left out of the
// push registration (`SharedAccountContextImpl.updateNotificationTokensRegistration`), so the server has nowhere to
// deliver to and sends nothing for it, and its in-app notifications are not shown (`ApplicationContext`). it stays
// signed in, keeps its chats and its unread counts. the last account still receiving notifications cannot be switched
// off from here, so the app cannot be silenced entirely from a screen that does not say so.

private final class TelepathAccountNotificationsArguments {
    let updateAccount: (EnginePeer.Id, Bool) -> Void

    init(updateAccount: @escaping (EnginePeer.Id, Bool) -> Void) {
        self.updateAccount = updateAccount
    }
}

private enum TelepathAccountNotificationsEntry: ItemListNodeEntry {
    case header(String)
    case account(index: Int, context: AccountContext, peer: EnginePeer, value: Bool, enabled: Bool)
    case footer(String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case let .account(index, _, _, _, _):
            return 1 + Int32(index)
        case .footer:
            return 100000
        }
    }

    static func ==(lhs: TelepathAccountNotificationsEntry, rhs: TelepathAccountNotificationsEntry) -> Bool {
        switch lhs {
        case let .header(lhsText):
            if case let .header(rhsText) = rhs {
                return lhsText == rhsText
            }
            return false
        case let .account(lhsIndex, lhsContext, lhsPeer, lhsValue, lhsEnabled):
            if case let .account(rhsIndex, rhsContext, rhsPeer, rhsValue, rhsEnabled) = rhs {
                return lhsIndex == rhsIndex && lhsContext.account.id == rhsContext.account.id && lhsPeer == rhsPeer && lhsValue == rhsValue && lhsEnabled == rhsEnabled
            }
            return false
        case let .footer(lhsText):
            if case let .footer(rhsText) = rhs {
                return lhsText == rhsText
            }
            return false
        }
    }

    static func <(lhs: TelepathAccountNotificationsEntry, rhs: TelepathAccountNotificationsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathAccountNotificationsArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .account(_, context, peer, value, enabled):
            return ItemListPeerItem(
                presentationData: presentationData,
                systemStyle: .glass,
                dateTimeFormat: PresentationDateTimeFormat(),
                nameDisplayOrder: .firstLast,
                context: context,
                peer: peer,
                height: .generic,
                aliasHandling: .standard,
                nameStyle: .plain,
                presence: nil,
                text: .none,
                label: .none,
                editing: ItemListPeerItemEditing(editable: false, editing: false, revealed: false),
                revealOptions: nil,
                switchValue: ItemListPeerItemSwitch(value: value, style: .standard, isEnabled: enabled),
                enabled: true,
                selectable: true,
                sectionId: self.section,
                action: {
                    guard enabled || !value else {
                        return
                    }
                    arguments.updateAccount(peer.id, !value)
                },
                setPeerIdWithRevealedOptions: { _, _ in },
                removePeer: { _ in },
                // the switch reports its own flips here; without it only a tap on the row would save anything.
                toggleUpdated: { updatedValue in
                    guard enabled || !value else {
                        return
                    }
                    arguments.updateAccount(peer.id, updatedValue)
                }
            )
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

func telepathAccountNotificationsController(context: AccountContext) -> ViewController {
    let arguments = TelepathAccountNotificationsArguments(updateAccount: { peerId, enabled in
        var disabled = TelepathFlags.notificationsDisabledAccounts
        if enabled {
            disabled.remove(peerId.id._internalGetInt64Value())
        } else {
            disabled.insert(peerId.id._internalGetInt64Value())
        }
        TelepathFlags.notificationsDisabledAccounts = disabled
    })

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        flagsUpdated,
        activeAccountsAndPeers(context: context, includePrimary: true)
    )
    |> map { presentationData, _, accounts -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = TelepathStrings(presentationData.strings)
        let disabled = TelepathFlags.notificationsDisabledAccounts
        let enabledCount = accounts.1.filter({ !disabled.contains($0.1.id.id._internalGetInt64Value()) }).count

        var entries: [TelepathAccountNotificationsEntry] = []
        entries.append(.header(strings.accountsNotificationsHeader))
        for (index, entry) in accounts.1.enumerated() {
            let (accountContext, peer, _) = entry
            let value = !disabled.contains(peer.id.id._internalGetInt64Value())
            entries.append(.account(index: index, context: accountContext, peer: peer, value: value, enabled: !(value && enabledCount <= 1)))
        }
        entries.append(.footer(strings.accountsNotificationsInfo))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.accountsNotifications), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}
