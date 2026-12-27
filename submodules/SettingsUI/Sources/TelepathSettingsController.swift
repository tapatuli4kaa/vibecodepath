import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import AccountContext
import UndoUI
import QuickReactionSetupController
// Telepath: messages ▸ spoof media origin's choices, and messages ▸ exported chats.
import TelepathMediaOrigin
import TelepathChatExport

// Telepath's settings: a main page with the feature groups. Every page is a list of plain rows
// (`TelepathSettingsRow`) built from the current values; a row's id says what it does. rows have no icons.

private enum TelepathSettingsRow: Equatable {
    case header(String)
    case toggle(String, Bool, enabled: Bool)
    /// A value picked from a menu of the options (`TelepathSettingsPage.menu`), anchored to the row.
    case choice(String, String)
    case link(String)
    // Telepath: a link with a value on its right.
    case labelLink(String, label: String)
    /// Telepath: a button that does something at once, in the accent colour.
    case action(String)
    case info(String)
    /// Telepath: the logo and the name with the app's version, over the main page's rows.
    case logo(version: String)
    // Telepath: the live previews of the appearance page: the tab bar, the folder strip and the quick
    // reactions over a sample message.
    case tabsPreview(TelepathTabsPreviewState)
    case foldersPreview(TelepathFoldersPreviewState)
    case quickReactionsPreview(author: TelegramUser, reactions: [MessageReaction.Reaction], availableReactions: AvailableReactions?)
}

private struct TelepathSettingsEntry: ItemListNodeEntry {
    let id: Int32
    let sectionId: Int32
    let row: TelepathSettingsRow
    /// the row's place on its page (`TelepathSettingsBuilder.add`). the list keeps rows in this order, not the id's, so
    /// a row can come first in its section (a preview) without renumbering the rows after it. a row keeps its place
    /// whatever rows show around it, which the list's animated diff needs.
    let order: Int32
    /// Telepath: the row's name in a tp://settings link (`page/row`), nil for a row without one.
    let deepLink: String?

    var section: ItemListSectionId {
        return self.sectionId
    }

    var stableId: Int32 {
        return self.id
    }

    static func <(lhs: TelepathSettingsEntry, rhs: TelepathSettingsEntry) -> Bool {
        return lhs.order < rhs.order
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathSettingsArguments
        let id = self.id
        switch self.row {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .toggle(title, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(id, value)
            })
        case let .choice(title, value):
            // Telepath: tagged, so the options' menu finds the row to hang from.
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: value, sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            }, tag: TelepathSettingsRowTag(id: id))
        case let .link(title):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            })
        case let .labelLink(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            })
        case let .action(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.select(id)
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .logo(version):
            return TelepathLogoItem(presentationData: presentationData, version: version, sectionId: self.section)
        case let .tabsPreview(state):
            let strings = TelepathStrings(presentationData.strings)
            return TelepathTabsPreviewItem(context: arguments.context, presentationData: presentationData, previewTitle: strings.appearancePreview, state: state, sectionId: self.section)
        case let .foldersPreview(state):
            return TelepathFoldersPreviewItem(context: arguments.context, presentationData: presentationData, strings: TelepathStrings(presentationData.strings), state: state, sectionId: self.section)
        case let .quickReactionsPreview(author, reactions, availableReactions):
            let fullPresentationData = arguments.context.sharedContext.currentPresentationData.with { $0 }
            let strings = TelepathStrings(presentationData.strings)
            return TelepathQuickReactionsPreviewItem(context: arguments.context, presentationData: fullPresentationData, systemStyle: .glass, author: author, chatTitle: "telepath", messageText: strings.appearanceQuickReactionsPreviewMessage, reactions: reactions, availableReactions: availableReactions, selectReaction: { index, sourceView in
                arguments.selectQuickReaction(index, sourceView)
            }, moveReaction: { fromIndex, toIndex in
                arguments.moveQuickReaction(fromIndex, toIndex)
            }, sectionId: self.section)
        }
    }
}

/// Telepath: finds a choice row's node, for the menu of its options.
private struct TelepathSettingsRowTag: ItemListItemTag {
    let id: Int32

    func isEqual(to other: ItemListItemTag) -> Bool {
        if let other = other as? TelepathSettingsRowTag {
            return self.id == other.id
        }
        return false
    }
}

private final class TelepathSettingsArguments {
    let context: AccountContext
    let toggle: (Int32, Bool) -> Void
    let select: (Int32) -> Void
    let selectQuickReaction: (Int, UIView) -> Void
    let moveQuickReaction: (Int, Int) -> Void

    init(context: AccountContext, toggle: @escaping (Int32, Bool) -> Void, select: @escaping (Int32) -> Void, selectQuickReaction: @escaping (Int, UIView) -> Void, moveQuickReaction: @escaping (Int, Int) -> Void) {
        self.context = context
        self.toggle = toggle
        self.select = select
        self.selectQuickReaction = selectQuickReaction
        self.moveQuickReaction = moveQuickReaction
    }
}

/// Collects a page's rows, numbering them in order and starting a new section at each header.
private struct TelepathSettingsBuilder {
    private(set) var entries: [TelepathSettingsEntry] = []
    private var sectionId: Int32 = -1

    mutating func header(_ text: String) {
        self.sectionId += 1
        self.add(id: self.sectionId * 100, .header(text), place: 0, deepLink: nil)
    }

    /// Telepath: starts a section without a header, for rows that need a footer of their own under the previous ones.
    mutating func section() {
        self.sectionId += 1
    }

    /// a row goes in its section by `place`, by default its id's place in the section (its id past the section's
    /// hundreds) after the header. a place is the same in every state of the page, so the list can animate rows
    /// that show and hide: the order the rows were added in would move every row after one that appears.
    /// `deepLink` names the row in tp://settings links (`TelepathDeepLinks.swift`).
    mutating func add(id: Int32, _ row: TelepathSettingsRow, place: Int32? = nil, deepLink: String? = nil) {
        if self.sectionId < 0 {
            self.sectionId = 0
        }
        let resolvedPlace = place ?? (100 + id % 100)
        self.entries.append(TelepathSettingsEntry(id: id, sectionId: self.sectionId, row: row, order: self.sectionId * 1000 + resolvedPlace, deepLink: deepLink))
    }

    /// A row's id: its section's hundreds plus its place.
    func id(_ index: Int32) -> Int32 {
        return max(self.sectionId, 0) * 100 + index
    }
}

/// what a page's rows are built from besides the flags.
private struct TelepathSettingsPageData {
    let callListSettings: CallListSettings
    let availableReactions: AvailableReactions?
    let accountPeer: EnginePeer?
}

/// A settings page: what it shows, and what each row id does when toggled or tapped.
private struct TelepathSettingsPage {
    let title: (TelepathStrings) -> String
    let entries: (TelepathStrings, TelepathSettingsPageData) -> [TelepathSettingsEntry]
    let toggle: (Int32, Bool) -> Void
    let select: (Int32) -> Void
    // Telepath: the options of a choice row, shown in a menu anchored to it instead of `select`.
    var menu: (Int32, TelepathStrings) -> [TelepathPickerOption]? = { _, _ in nil }
    // Telepath: the quick reactions preview: a reaction tapped (its index and view) and one dragged to another place.
    var selectQuickReaction: (Int, UIView) -> Void = { _, _ in }
    var moveQuickReaction: (Int, Int) -> Void = { _, _ in }
}

/// Telepath: a page a tp://settings link opens, with the link's row to scroll to and blink.
func telepathSettingsLinkedPageController(context: AccountContext, page: TelepathSettingsDeepLinkPage, focus: TelepathSettingsFocus?) -> ViewController {
    switch page {
    case .accounts:
        return telepathAccountsController(context: context, focus: focus)
    case .messages:
        return telepathMessagesController(context: context, focus: focus)
    case .appearance:
        return telepathAppearanceController(context: context, focus: focus)
    case .settings:
        return telepathAppSettingsController(context: context, focus: focus)
    default:
        return telepathSettingsController(context: context)
    }
}

private func telepathSettingsPageController(context: AccountContext, focus: TelepathSettingsFocus? = nil, page: @escaping (@escaping (ViewController) -> Void) -> TelepathSettingsPage) -> ViewController {
    let version = ValuePromise<Int>(0, ignoreRepeated: false)
    var pushImpl: ((ViewController) -> Void)?
    // Telepath: a choice row's options, in a menu anchored to the row.
    var presentMenuImpl: ((Int32, [TelepathPickerOption]) -> Void)?

    let currentPage = page({ controller in
        pushImpl?(controller)
    })
    let arguments = TelepathSettingsArguments(context: context, toggle: { id, value in
        currentPage.toggle(id, value)
        version.set(0)
    }, select: { id in
        let strings = TelepathStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
        if let options = currentPage.menu(id, strings) {
            // the options say themselves when they change something; the flags' update redraws the page.
            presentMenuImpl?(id, options.map { option in
                return TelepathPickerOption(title: option.title, isSelected: option.isSelected, action: {
                    option.action()
                    version.set(0)
                })
            })
            return
        }
        currentPage.select(id)
        version.set(0)
    }, selectQuickReaction: { index, sourceView in
        currentPage.selectQuickReaction(index, sourceView)
    }, moveQuickReaction: { fromIndex, toIndex in
        currentPage.moveQuickReaction(fromIndex, toIndex)
    })

    let callListSettings = context.sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.callListSettings])
    |> map { sharedData -> CallListSettings in
        return sharedData.entries[ApplicationSpecificSharedDataKeys.callListSettings]?.get(CallListSettings.self) ?? CallListSettings.defaultSettings
    }

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    // Telepath: for the quick reactions preview of the appearance page.
    let reactionData = combineLatest(
        context.engine.stickers.availableReactions(),
        context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
    )

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, version.get(), flagsUpdated, callListSettings, reactionData)
    |> map { presentationData, _, _, callListSettings, reactionData -> (ItemListControllerState, (ItemListNodeState, TelepathSettingsArguments)) in
        let strings = TelepathStrings(presentationData.strings)
        let pageData = TelepathSettingsPageData(callListSettings: callListSettings, availableReactions: reactionData.0, accountPeer: reactionData.1)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(currentPage.title(strings)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let entries = currentPage.entries(strings, pageData)
        // Telepath: a tp://settings link's row: the page opens scrolled to it.
        let scrollToItem = focus?.update(rows: entries.map { $0.deepLink })
        // Telepath: rows that a switch shows or hides come and go animated.
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scrollToItem, animateChanges: true)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        controller?.push(c)
    }
    presentMenuImpl = { [weak controller] id, options in
        guard let controller, let sourceNode = controller.itemNode(forTag: TelepathSettingsRowTag(id: id)) as? ItemListDisclosureItemNode else {
            return
        }
        telepathPresentPicker(context: context, controller: controller, sourceNode: sourceNode, options: options)
    }
    // Telepath: the link's row blinks once the page shows.
    focus?.install(in: controller, context: context)
    return controller
}

// MARK: - Main

public func telepathSettingsController(context: AccountContext) -> ViewController {
    return telepathSettingsPageController(context: context, page: { push in
        return TelepathSettingsPage(title: { $0.settingsTitle }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()
            // Telepath: the logo and the version, a section of their own above the first header: a page's rows are first
            // laid out in the order they are added in.
            let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
            let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
            b.section()
            b.add(id: b.id(1), .logo(version: strings.settingsVersion(version, build)))
            // Telepath: the feature groups.
            b.header(strings.settingsFunctionsHeader)
            b.add(id: b.id(1), .link(strings.settingsAccounts))
            b.add(id: b.id(2), .link(strings.settingsMessages))
            b.add(id: b.id(3), .link(strings.settingsAppearance))
            b.add(id: b.id(4), .link(strings.settingsSettings))
            b.header(strings.settingsAboutHeader)
            // Telepath: the channel with telepath's news.
            b.add(id: b.id(1), .labelLink(strings.settingsChannel, label: "@\(telepathChannelUsername)"))
            return b.entries
        }, toggle: { _, _ in
        }, select: { id in
            switch id {
            case 101:
                push(telepathAccountsController(context: context))
            case 102:
                push(telepathMessagesController(context: context))
            case 103:
                push(telepathAppearanceController(context: context))
            case 104:
                push(telepathAppSettingsController(context: context))
            case 201:
                telepathOpenChannel(context: context)
            default:
                break
            }
        })
    })
}

/// telepath's news channel, on the main page's about section.
private let telepathChannelUsername = "telepathupdates"

/// resolves the channel by its username and opens its chat, as settings open telegram's tips channel.
private func telepathOpenChannel(context: AccountContext) {
    let _ = (context.engine.peers.resolvePeerByName(name: telepathChannelUsername, referrer: nil)
    |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
        guard case let .result(result) = result else {
            return .complete()
        }
        return .single(result)
    }
    |> deliverOnMainQueue).startStandalone(next: { peer in
        guard let peer, let navigationController = context.sharedContext.mainWindow?.viewController as? NavigationController else {
            return
        }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer)))
    })
}

// MARK: - Accounts

/// the coverings a profile value cycles through when its row is tapped: off, then (where the row can be left out)
/// full, then spoiler, screen capture, and both.
private func telepathProfileCoverings(allowsFull: Bool) -> [TelepathProfileCovering] {
    var result: [TelepathProfileCovering] = [TelepathProfileCovering(full: false, spoiler: false, onCapture: false)]
    if allowsFull {
        result.append(TelepathProfileCovering(full: true, spoiler: false, onCapture: false))
    }
    result.append(TelepathProfileCovering(full: false, spoiler: true, onCapture: false))
    result.append(TelepathProfileCovering(full: false, spoiler: false, onCapture: true))
    result.append(TelepathProfileCovering(full: false, spoiler: true, onCapture: true))
    return result
}

private func telepathProfileCoveringTitle(_ covering: TelepathProfileCovering, strings: TelepathStrings) -> String {
    if covering.full {
        return strings.accountsCoveringFull
    }
    var parts: [String] = []
    if covering.spoiler {
        parts.append(strings.accountsCoveringSpoiler)
    }
    if covering.onCapture {
        parts.append(strings.accountsCoveringCapture)
    }
    if parts.isEmpty {
        return strings.accountsCoveringOff
    }
    return parts.joined(separator: ", ")
}

/// the row id of a covering choice: my profile's in section 3, other profiles' in section 4.
private func telepathProfileCoveringRowId(_ field: TelepathProfileField, own: Bool) -> Int32 {
    let index: Int32
    switch field {
    case .phone:
        index = 1
    case .id:
        index = 2
    case .usernames:
        index = 3
    }
    return (own ? 300 : 400) + index
}

/// Telepath: the coverings of a profile value, as the options of its row's menu.
private func telepathProfileCoveringOptions(_ field: TelepathProfileField, own: Bool, strings: TelepathStrings) -> [TelepathPickerOption] {
    let current = TelepathFlags.profileCovering(field, own: own)
    return telepathProfileCoverings(allowsFull: !own || field == .phone).map { covering in
        return TelepathPickerOption(title: telepathProfileCoveringTitle(covering, strings: strings), isSelected: covering == current, action: {
            TelepathFlags.setProfileCovering(field, own: own, covering)
        })
    }
}

// telepath: the accounts page: adding accounts past the limit, notifications per account, what profiles show
// (ids, data centers, mutual contacts, join dates) and which of their values are kept out of sight.
private func telepathAccountsController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    return telepathSettingsPageController(context: context, focus: focus, page: { push in
        var page = TelepathSettingsPage(title: { $0.settingsAccounts }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()
            b.header(strings.accountsHeader)
            b.add(id: b.id(1), .toggle(strings.accountsUnlimited, TelepathFlags.unlimitedAccounts, enabled: true), deepLink: "accounts/unlimited-accounts")
            b.add(id: b.id(2), .link(strings.accountsNotifications), deepLink: "accounts/notifications")
            b.add(id: b.id(3), .info(strings.accountsUnlimitedInfo))

            b.header(strings.settingsProfilesHeader)
            let showIds = TelepathSettings.showPeerIds
            b.add(id: b.id(1), .toggle(strings.settingsShowIds, showIds, enabled: true), deepLink: "accounts/show-ids")
            if showIds {
                b.add(id: b.id(2), .toggle(strings.accountsShowDataCenter, TelepathFlags.showDataCenter, enabled: true), deepLink: "accounts/show-data-center")
                if TelepathFlags.showDataCenter {
                    b.add(id: b.id(3), .toggle(strings.accountsDataCenterWithId, TelepathFlags.showDataCenterWithId, enabled: true), deepLink: "accounts/data-center-with-id")
                }
            }
            b.add(id: b.id(4), .toggle(strings.accountsMutualContact, TelepathFlags.showMutualContact, enabled: true), deepLink: "accounts/mutual-contact")
            b.add(id: b.id(5), .info(strings.accountsProfileInfoInfo))

            b.header(strings.settingsGroupsHeader)
            b.add(id: b.id(1), .toggle(strings.settingsJoinDates, TelepathSettings.showJoinDates, enabled: true), deepLink: "accounts/join-dates")
            b.add(id: b.id(2), .info(strings.settingsJoinDatesInfo))

            // with ids not shown there is no id row to cover.
            b.header(strings.accountsMyProfileHeader)
            b.add(id: telepathProfileCoveringRowId(.phone, own: true), .choice(strings.accountsHidePhone, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.phone, own: true), strings: strings)), deepLink: "accounts/my-profile-hide-phone")
            if showIds {
                b.add(id: telepathProfileCoveringRowId(.id, own: true), .choice(strings.accountsHideId, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.id, own: true), strings: strings)), deepLink: "accounts/my-profile-hide-id")
            }
            b.add(id: telepathProfileCoveringRowId(.usernames, own: true), .choice(strings.accountsHideUsernames, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.usernames, own: true), strings: strings)), deepLink: "accounts/my-profile-hide-usernames")
            b.add(id: b.id(4), .toggle(strings.accountsHideBalance, TelepathFlags.hideMyProfileVisualBalance, enabled: true), deepLink: "accounts/my-profile-hide-balance")
            b.add(id: b.id(5), .info(strings.accountsMyProfileInfo))

            b.header(strings.accountsOtherProfilesHeader)
            b.add(id: telepathProfileCoveringRowId(.phone, own: false), .choice(strings.accountsHidePhone, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.phone, own: false), strings: strings)), deepLink: "accounts/other-profiles-hide-phone")
            if showIds {
                b.add(id: telepathProfileCoveringRowId(.id, own: false), .choice(strings.accountsHideId, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.id, own: false), strings: strings)), deepLink: "accounts/other-profiles-hide-id")
            }
            b.add(id: telepathProfileCoveringRowId(.usernames, own: false), .choice(strings.accountsHideUsernames, telepathProfileCoveringTitle(TelepathFlags.profileCovering(.usernames, own: false), strings: strings)), deepLink: "accounts/other-profiles-hide-usernames")
            b.add(id: b.id(4), .toggle(strings.accountsHideBalance, TelepathFlags.hideOtherProfilesVisualBalance, enabled: true), deepLink: "accounts/other-profiles-hide-balance")
            b.add(id: b.id(5), .info(strings.accountsOtherProfilesInfo))
            return b.entries
        }, toggle: { id, value in
            switch id {
            case 1:
                TelepathFlags.unlimitedAccounts = value
            case 101:
                TelepathSettings.showPeerIds = value
            case 102:
                TelepathFlags.showDataCenter = value
            case 103:
                TelepathFlags.showDataCenterWithId = value
            case 104:
                TelepathFlags.showMutualContact = value
            case 201:
                TelepathSettings.showJoinDates = value
            case 304:
                TelepathFlags.hideMyProfileVisualBalance = value
            case 404:
                TelepathFlags.hideOtherProfilesVisualBalance = value
            default:
                break
            }
        }, select: { id in
            if id == 2 {
                push(telepathAccountNotificationsController(context: context))
            }
        })
        page.menu = { id, strings in
            for own in [true, false] {
                for field in TelepathProfileField.allCases {
                    if telepathProfileCoveringRowId(field, own: own) == id {
                        return telepathProfileCoveringOptions(field, own: own, strings: strings)
                    }
                }
            }
            return nil
        }
        return page
    })
}

// MARK: - Messages

// telepath: the messages page: round videos and voice messages, the message menu, media (with the shot), how messages
// look, spoilers, sending and notifications, and chat export. the rows that existed before keep their ids: seconds (1)
// and original date of forwards (2). every other id is its section's hundreds plus its place.
private func telepathMessagesController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    return telepathSettingsPageController(context: context, focus: focus, page: { push in
        var page = TelepathSettingsPage(title: { $0.settingsMessages }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()

            // section 0: round videos & voice messages.
            b.header(strings.messagesPageRecordingHeader)
            b.add(id: 3, .link(strings.recordingTitle), place: 101, deepLink: "messages/recording")

            // section 1: the message menu.
            b.header(strings.messagesPageContextMenuHeader)
            b.add(id: 101, .link(strings.readActions), deepLink: "messages/read-actions")
            b.add(id: 102, .link(strings.contextMenuSettings), deepLink: "messages/context-menu")
            b.add(id: 103, .toggle(strings.messagesOpenMenuOnTap, TelepathFlags.openMessageMenuOnTap, enabled: true), deepLink: "messages/open-menu-on-tap")
            b.add(id: 104, .info(strings.messagesOpenMenuOnTapInfo))

            // section 2: media.
            b.header(strings.messagesMediaSectionHeader)
            b.add(id: 201, .toggle(strings.messagesShowMediaOrigin, TelepathFlags.showMediaOrigin, enabled: true), deepLink: "messages/show-media-origin")
            b.add(id: 202, .choice(strings.messagesSpoofMediaOrigin, TelepathMediaOrigin.pickerLabel(targetId: TelepathFlags.mediaOriginTargetId, offTitle: strings.messagesMediaOriginOff, unknownTitle: strings.messagesMediaOriginUnknown)), deepLink: "messages/spoof-media-origin")
            b.add(id: 203, .toggle(strings.messagesSendMediaInHighQuality, TelepathFlags.sendMediaInHighQuality, enabled: true), deepLink: "messages/send-media-in-hd")
            b.add(id: 204, .labelLink(strings.shotTitle, label: TelepathFlags.messageShot ? strings.shotOn : strings.shotOff), deepLink: "messages/shot")
            b.add(id: 205, .toggle(strings.messagesOpenVideoFilesInGallery, TelepathFlags.openVideoFilesInGallery, enabled: true), deepLink: "messages/video-files-in-gallery")
            b.add(id: 206, .info(strings.messagesOpenVideoFilesInGalleryInfo))

            // section 3: deletion effects.
            b.section()
            b.add(id: 301, .toggle(strings.messagingDeletionEffects, TelepathFlags.messageDeletionEffects, enabled: true), deepLink: "messages/deletion-effects")
            b.add(id: 302, .info(strings.messagingDeletionEffectsInfo))

            // section 4: forwards and counts. original date of forwards keeps its id (2).
            b.section()
            b.add(id: 2, .toggle(strings.settingsForwardDates, TelepathSettings.showForwardDates, enabled: true), place: 101, deepLink: "messages/forward-dates")
            b.add(id: 402, .toggle(strings.messagesForwardCounts, TelepathFlags.showForwardCounts, enabled: true), deepLink: "messages/forward-counts")
            b.add(id: 403, .toggle(strings.messagesExactViewCounts, TelepathFlags.exactViewCounts, enabled: true), deepLink: "messages/exact-view-counts")
            b.add(id: 404, .info(strings.messagesPageForwardsInfo))

            // section 5: seconds in times. the master keeps its id (1); its places show while it is on.
            b.section()
            let showSeconds = TelepathSettings.showMessageSeconds
            b.add(id: 1, .toggle(strings.messagingSecondsInTimes, showSeconds, enabled: true), place: 101, deepLink: "messages/seconds")
            if showSeconds {
                b.add(id: 502, .toggle(strings.messagingSecondsInBubbles, TelepathFlags.secondsInBubbles, enabled: true), deepLink: "messages/seconds-bubbles")
                b.add(id: 503, .toggle(strings.messagingSecondsInChatList, TelepathFlags.secondsInChatList, enabled: true), deepLink: "messages/seconds-chat-list")
                b.add(id: 504, .toggle(strings.messagingSecondsInLastSeen, TelepathFlags.secondsInLastSeen, enabled: true), deepLink: "messages/seconds-last-seen")
                b.add(id: 505, .toggle(strings.messagingSecondsInOtherPlaces, TelepathFlags.secondsInOtherPlaces, enabled: true), deepLink: "messages/seconds-other")
                b.add(id: 506, .info(strings.messagingSecondsInfo))
            }

            // section 6: spoilers.
            b.section()
            b.add(id: 601, .toggle(strings.disableTextSpoilers, TelepathFlags.disableTextSpoilers, enabled: true), deepLink: "messages/disable-text-spoilers")
            b.add(id: 602, .toggle(strings.disableMediaSpoilers, TelepathFlags.disableMediaSpoilers, enabled: true), deepLink: "messages/disable-media-spoilers")
            b.add(id: 603, .info(strings.disableSpoilersInfo))

            // section 7: other: editing and forwarding.
            b.header(strings.messagesPageOtherHeader)
            b.add(id: 701, .toggle(strings.messagesDoubleTapToEdit, TelepathFlags.doubleTapToEditMessages, enabled: true), deepLink: "messages/double-tap-to-edit")
            b.add(id: 702, .toggle(strings.settingsEditTextWhenForwarding, TelepathFlags.editTextWhenForwarding, enabled: true), deepLink: "messages/edit-text-when-forwarding")
            b.add(id: 703, .toggle(strings.messagingSendWithoutVia, TelepathFlags.sendInlineResultsWithoutVia, enabled: true), deepLink: "messages/without-via")
            b.add(id: 704, .info(strings.messagingSendWithoutViaInfo))

            // section 8: sending and showing.
            b.section()
            b.add(id: 801, .toggle(strings.messagesRememberSendAs, TelepathFlags.rememberSendAsPeer, enabled: true), deepLink: "messages/post-as-channel")
            b.add(id: 802, .toggle(strings.messagesHidePreviewLinks, TelepathFlags.hidePreviewLinks, enabled: true), deepLink: "messages/hide-link-previews")
            b.add(id: 803, .toggle(strings.messagesDisableWidgets, TelepathFlags.disableWidgets, enabled: true), deepLink: "messages/disable-widgets")
            b.add(id: 804, .info(strings.messagesPageSendingInfo))

            // section 9: hide notifications. the switch hides only the categories picked under it, so it can be turned
            // on only while one is picked.
            b.section()
            let hasCategories = TelepathFlags.hasHiddenNotificationCategories
            b.add(id: 901, .toggle(strings.hideNotifications, TelepathFlags.hideNotifications && hasCategories, enabled: hasCategories), deepLink: "messages/hide-notifications")
            b.add(id: 902, .toggle(strings.hideNotificationsReactions, TelepathFlags.hideReactionNotifications, enabled: true), deepLink: "messages/hide-notifications-reactions")
            b.add(id: 903, .toggle(strings.hideNotificationsMentions, TelepathFlags.hideMentionNotifications, enabled: true), deepLink: "messages/hide-notifications-mentions")
            b.add(id: 904, .toggle(strings.hideNotificationsMoney, TelepathFlags.hideMoneyNotifications, enabled: true), deepLink: "messages/hide-notifications-money")
            b.add(id: 905, .info(strings.hideNotificationsInfo))

            // section 10: disguised links.
            b.section()
            b.add(id: 1001, .toggle(strings.warnMisleadingLinks, TelepathFlags.warnMisleadingLinks, enabled: true), deepLink: "messages/warn-disguised-links")
            b.add(id: 1002, .info(strings.warnMisleadingLinksInfo))

            // section 11: chat export.
            b.header(strings.settingsChatExportHeader)
            b.add(id: 1101, .toggle(strings.settingsChatExport, TelepathFlags.chatExport, enabled: true), deepLink: "messages/chat-export")
            b.add(id: 1102, .link(strings.settingsExportedChats), deepLink: "messages/exported-chats")
            b.add(id: 1103, .info(strings.settingsChatExportInfo))
            return b.entries
        }, toggle: { id, value in
            switch id {
            case 1:
                TelepathSettings.showMessageSeconds = value
            case 2:
                TelepathSettings.showForwardDates = value
            case 103:
                TelepathFlags.openMessageMenuOnTap = value
            case 201:
                TelepathFlags.showMediaOrigin = value
            case 203:
                TelepathFlags.sendMediaInHighQuality = value
            case 205:
                TelepathFlags.openVideoFilesInGallery = value
            case 301:
                TelepathFlags.messageDeletionEffects = value
            case 402:
                TelepathFlags.showForwardCounts = value
            case 403:
                TelepathFlags.exactViewCounts = value
            case 502:
                TelepathFlags.setShowsSeconds(value, in: .bubbles)
            case 503:
                TelepathFlags.setShowsSeconds(value, in: .chatList)
            case 504:
                TelepathFlags.setShowsSeconds(value, in: .lastSeen)
            case 505:
                TelepathFlags.setShowsSeconds(value, in: .other)
            case 601:
                TelepathFlags.disableTextSpoilers = value
            case 602:
                TelepathFlags.disableMediaSpoilers = value
            case 701:
                TelepathFlags.doubleTapToEditMessages = value
            case 702:
                TelepathFlags.editTextWhenForwarding = value
            case 703:
                TelepathFlags.sendInlineResultsWithoutVia = value
            case 801:
                TelepathFlags.rememberSendAsPeer = value
            case 802:
                TelepathFlags.hidePreviewLinks = value
            case 803:
                TelepathFlags.disableWidgets = value
            case 901:
                TelepathFlags.hideNotifications = value
            case 902:
                TelepathFlags.hideReactionNotifications = value
            case 903:
                TelepathFlags.hideMentionNotifications = value
            case 904:
                TelepathFlags.hideMoneyNotifications = value
            case 1001:
                TelepathFlags.warnMisleadingLinks = value
            case 1101:
                TelepathFlags.chatExport = value
            default:
                break
            }
        }, select: { id in
            switch id {
            case 3:
                push(telepathRecordingSettingsController(context: context))
            case 101:
                push(telepathReadActionsSettingsController(context: context))
            case 102:
                push(telepathContextMenuSettingsController(context: context))
            case 204:
                push(telepathShotSettingsController(context: context))
            case 1102:
                push(telepathExportedChatsController(context: context))
            default:
                break
            }
        })
        page.menu = { id, strings in
            guard id == 202 else {
                return nil
            }
            let current = TelepathFlags.mediaOriginTargetId
            // an id that names no target now (an unavailable one) reads as off, as the encoder treats it.
            let options = TelepathMediaOrigin.pickerOptions(offTitle: strings.messagesMediaOriginOff, unknownTitle: strings.messagesMediaOriginUnknown)
            let currentIsKnown = options.contains(where: { $0.id == current })
            return options.map { option -> TelepathPickerOption in
                let isSelected = currentIsKnown ? option.id == current : option.id.isEmpty
                return TelepathPickerOption(title: option.title, isSelected: isSelected, action: {
                    TelepathFlags.mediaOriginTargetId = option.id
                })
            }
        }
        return page
    })
}

// MARK: - Appearance

private let telepathTripleTapReactions: [String] = ["❤", "👍", "🔥", "😁", "👎", "🤡"]

/// the quick reactions the appearance page's preview shows, kept for the preview's taps and drags, which act on the
/// list as shown (the defaults while none are stored).
private final class TelepathQuickReactionsPreviewState {
    var reactions: [MessageReaction.Reaction] = []
    var availableReactions: AvailableReactions?
}

private func telepathAppearanceController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    let accountManager = context.sharedContext.accountManager
    let quickReactionsState = TelepathQuickReactionsPreviewState()
    return telepathSettingsPageController(context: context, focus: focus, page: { push in
        var page = TelepathSettingsPage(title: { $0.settingsAppearance }, entries: { strings, pageData in
            let callListSettings = pageData.callListSettings
            var b = TelepathSettingsBuilder()

            // a preview row comes first in its section with an id past the section's other rows (the list orders rows
            // by their place, not their id), so the ids of the rows after it stay as they were.
            b.header(strings.appearanceTabsHeader)
            b.add(id: b.id(50), .tabsPreview(TelepathTabsPreviewState(showContactsTab: TelepathFlags.showContactsTab, showCallsTab: callListSettings.showTab, showNewsTab: TelepathFlags.showNewsTab, showTabNames: TelepathFlags.showTabNames, wideTabBar: TelepathFlags.wideTabBar, badgeChats: TelepathFlags.tabBarBadgeChats, badgeSettings: TelepathFlags.tabBarBadgeSettings)), place: 1, deepLink: "appearance/tabs")
            b.add(id: b.id(1), .toggle(strings.appearanceShowContactsTab, TelepathFlags.showContactsTab, enabled: true), deepLink: "appearance/show-contacts-tab")
            b.add(id: b.id(2), .toggle(strings.appearanceShowCallsTab, callListSettings.showTab, enabled: true), deepLink: "appearance/show-calls-tab")
            b.add(id: b.id(3), .toggle(strings.appearanceShowNewsTab, TelepathFlags.showNewsTab, enabled: true), deepLink: "appearance/show-news-tab")
            b.add(id: b.id(4), .toggle(strings.appearanceShowTabNames, TelepathFlags.showTabNames, enabled: true), deepLink: "appearance/show-tab-names")
            b.add(id: b.id(5), .toggle(strings.appearanceWideTabBar, TelepathFlags.wideTabBar, enabled: true), deepLink: "appearance/wide-tab-bar")
            // Telepath: which tabs show their badge.
            b.add(id: b.id(6), .choice(strings.appearanceTabBarBadge, telepathTabBarBadgeTitle(strings: strings)), deepLink: "appearance/tab-badges")

            b.header(strings.appearanceFoldersHeader)
            b.add(id: b.id(50), .foldersPreview(TelepathFoldersPreviewState(foldersAtBottom: TelepathFlags.foldersAtBottom, hideAllChats: TelepathFlags.hideAllChats, smallerSpacing: TelepathFlags.smallerFolderSpacing, allChatsTitle: TelepathFlags.allChatsTitle, folderBadge: TelepathFlags.folderBadge)), place: 1, deepLink: "appearance/folders")
            b.add(id: b.id(1), .toggle(strings.appearanceFoldersAtBottom, TelepathFlags.foldersAtBottom, enabled: true), deepLink: "appearance/folders-at-bottom")
            b.add(id: b.id(2), .toggle(strings.appearanceHideAllChats, TelepathFlags.hideAllChats, enabled: true), deepLink: "appearance/hide-all-chats")
            b.add(id: b.id(3), .toggle(strings.appearanceSmallerSpacing, TelepathFlags.smallerFolderSpacing, enabled: true), deepLink: "appearance/smaller-folder-spacing")
            let allChatsTitle: String
            switch TelepathFlags.allChatsTitle {
            case .automatic:
                allChatsTitle = strings.appearanceAllChatsTitleDefault
            case .short:
                allChatsTitle = strings.appearanceAllChatsTitleShort
            case .long:
                allChatsTitle = strings.appearanceAllChatsTitleLong
            }
            b.add(id: b.id(4), .choice(strings.appearanceAllChatsTitle, allChatsTitle), deepLink: "appearance/all-chats-title")
            b.add(id: b.id(5), .toggle(strings.appearanceOpenLastFolder, TelepathFlags.openLastFolder, enabled: true), deepLink: "appearance/open-last-folder")
            b.add(id: b.id(6), .toggle(strings.appearanceFolderBadge, TelepathFlags.folderBadge, enabled: true), deepLink: "appearance/folder-badge")

            // the switches below "hide reactions" have nothing to do while it is on; the preview
            // shows while the bar follows the chosen reactions (neither hidden nor telegram's own).
            b.header(strings.appearanceReactionsHeader)
            let hideReactions = TelepathFlags.hideReactions
            b.add(id: b.id(1), .toggle(strings.appearanceHideReactions, hideReactions, enabled: true), deepLink: "appearance/hide-reactions")
            b.add(id: b.id(2), .toggle(strings.appearanceDoubleTapReactions, TelepathFlags.doubleTapReactions, enabled: !hideReactions), deepLink: "appearance/double-tap-reactions")
            b.add(id: b.id(3), .toggle(strings.appearanceTripleTapReactions, TelepathFlags.tripleTapReactions, enabled: !hideReactions), deepLink: "appearance/triple-tap-reactions")
            if !hideReactions && TelepathFlags.tripleTapReactions {
                b.add(id: b.id(4), .choice(strings.appearanceTripleTapReaction, TelepathFlags.tripleTapReaction), deepLink: "appearance/triple-tap-reaction")
            }
            let availableReactionValues = pageData.availableReactions?.reactions.filter { $0.isEnabled }.map { $0.value } ?? []
            let quickReactions = Array(TelepathFlags.effectiveQuickReactions(available: availableReactionValues).prefix(TelepathFlags.quickReactionsVisibleCount))
            quickReactionsState.reactions = quickReactions
            quickReactionsState.availableReactions = pageData.availableReactions
            let editsQuickReactions = !hideReactions && !TelepathFlags.hideSuggestedReactions && !TelepathFlags.serverSuggestedReactions && !quickReactions.isEmpty
            if editsQuickReactions {
                b.add(id: b.id(5), .quickReactionsPreview(author: telepathQuickReactionsPreviewAuthor(accountPeer: pageData.accountPeer), reactions: quickReactions, availableReactions: pageData.availableReactions), deepLink: "appearance/quick-reactions")
            }
            b.add(id: b.id(6), .toggle(strings.appearanceHideSuggestedReactions, TelepathFlags.hideSuggestedReactions, enabled: !hideReactions), deepLink: "appearance/hide-suggested-reactions")
            if !hideReactions && !TelepathFlags.hideSuggestedReactions {
                b.add(id: b.id(7), .toggle(strings.appearanceServerSuggestedReactions, TelepathFlags.serverSuggestedReactions, enabled: true), deepLink: "appearance/server-suggested-reactions")
            }
            if editsQuickReactions {
                b.add(id: b.id(8), .info(strings.appearanceQuickReactionsInfo))
            }

            b.header(strings.appearanceGalleryHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceGalleryCamera, TelepathFlags.galleryCamera, enabled: true), deepLink: "appearance/gallery-camera")
            b.add(id: b.id(2), .toggle(strings.appearanceGalleryCameraPreview, TelepathFlags.galleryCameraPreview, enabled: TelepathFlags.galleryCamera), deepLink: "appearance/gallery-camera-preview")

            b.header(strings.appearanceAdsHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceDisableAds, TelepathFlags.disableAds, enabled: true), deepLink: "appearance/disable-ads")
            b.add(id: b.id(2), .toggle(strings.appearanceDisableProxySponsor, TelepathFlags.disableProxySponsor, enabled: true), deepLink: "appearance/disable-proxy-sponsor")

            b.header(strings.appearanceNamesHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceFixInvisibleName, TelepathFlags.fixInvisibleName, enabled: true), deepLink: "appearance/fix-invisible-name")

            b.header(strings.appearanceOtherHeader)
            b.add(id: b.id(1), .link(strings.appearanceStickersAndEmoji), deepLink: "appearance/stickers")
            b.add(id: b.id(2), .toggle(strings.appearanceChatSnowfall, TelepathFlags.chatSnowfall, enabled: true), deepLink: "appearance/chat-snowfall")
            b.add(id: b.id(3), .link(strings.appearanceChatsAndChannels), deepLink: "appearance/chats")
            // Telepath: which rows telegram's settings screen shows.
            b.add(id: b.id(4), .link(strings.settingsMenu), deepLink: "appearance/settings-menu")

            // Last, so the sections above keep their row ids.
            b.header(strings.appearanceBadgesHeader)
            b.add(id: b.id(1), .toggle(strings.appearanceShowBadges, TelepathFlags.showBadges, enabled: true), deepLink: "appearance/show-badges")
            b.add(id: b.id(2), .toggle(strings.appearanceBadgeParticles, TelepathFlags.badgeParticles, enabled: TelepathFlags.showBadges), deepLink: "appearance/badge-particles")
            // Telepath: how the account's own badges are arranged (`TelepathMyBadgesController.swift`).
            b.add(id: b.id(3), .link(strings.myBadges), deepLink: "appearance/my-badges")

            return b.entries
        }, toggle: { id, value in
            switch id {
            case 1:
                TelepathFlags.showContactsTab = value
            case 2:
                let _ = updateCallListSettingsInteractively(accountManager: accountManager, { settings in
                    var settings = settings
                    settings.showTab = value
                    return settings
                }).start()
            case 3:
                TelepathFlags.showNewsTab = value
            case 4:
                TelepathFlags.showTabNames = value
            case 5:
                TelepathFlags.wideTabBar = value
            case 101:
                TelepathFlags.foldersAtBottom = value
            case 102:
                TelepathFlags.hideAllChats = value
            case 103:
                TelepathFlags.smallerFolderSpacing = value
            case 105:
                TelepathFlags.openLastFolder = value
            case 106:
                TelepathFlags.folderBadge = value
            case 201:
                TelepathFlags.hideReactions = value
            case 202:
                TelepathFlags.doubleTapReactions = value
            case 203:
                TelepathFlags.tripleTapReactions = value
            case 206:
                TelepathFlags.hideSuggestedReactions = value
            case 207:
                TelepathFlags.serverSuggestedReactions = value
            case 301:
                TelepathFlags.galleryCamera = value
            case 302:
                TelepathFlags.galleryCameraPreview = value
            case 401:
                TelepathFlags.disableAds = value
            case 402:
                TelepathFlags.disableProxySponsor = value
            case 501:
                TelepathFlags.fixInvisibleName = value
            case 602:
                TelepathFlags.chatSnowfall = value
            case 701:
                TelepathFlags.showBadges = value
            case 702:
                TelepathFlags.badgeParticles = value
            default:
                break
            }
        }, select: { id in
            switch id {
            case 601:
                push(telepathStickersSettingsController(context: context))
            case 603:
                push(telepathChatsSettingsController(context: context))
            case 604:
                push(telepathSettingsMenuController(context: context))
            case 703:
                push(telepathMyBadgesController(context: context))
            default:
                break
            }
        })
        page.menu = { id, strings in
            switch id {
            case 6:
                // Telepath: the tabs stack, so each is switched on its own; "disable all" is neither of them.
                let chats = TelepathFlags.tabBarBadgeChats
                let settings = TelepathFlags.tabBarBadgeSettings
                return [
                    TelepathPickerOption(title: strings.appearanceTabBarBadgeDisableAll, isSelected: !chats && !settings, action: {
                        TelepathFlags.tabBarBadgeChats = false
                        TelepathFlags.tabBarBadgeSettings = false
                    }),
                    TelepathPickerOption(title: strings.appearanceTabBarBadgeChats, isSelected: chats, action: {
                        TelepathFlags.tabBarBadgeChats = !chats
                    }),
                    TelepathPickerOption(title: strings.appearanceTabBarBadgeSettings, isSelected: settings, action: {
                        TelepathFlags.tabBarBadgeSettings = !settings
                    })
                ]
            case 104:
                let current = TelepathFlags.allChatsTitle
                return [
                    TelepathPickerOption(title: strings.appearanceAllChatsTitleDefault, isSelected: current == .automatic, action: {
                        TelepathFlags.allChatsTitle = .automatic
                    }),
                    TelepathPickerOption(title: strings.appearanceAllChatsTitleShort, isSelected: current == .short, action: {
                        TelepathFlags.allChatsTitle = .short
                    }),
                    TelepathPickerOption(title: strings.appearanceAllChatsTitleLong, isSelected: current == .long, action: {
                        TelepathFlags.allChatsTitle = .long
                    })
                ]
            case 204:
                let current = TelepathFlags.tripleTapReaction
                return telepathTripleTapReactions.map { reaction in
                    return TelepathPickerOption(title: reaction, isSelected: reaction == current, action: {
                        TelepathFlags.tripleTapReaction = reaction
                    })
                }
            default:
                return nil
            }
        }
        page.selectQuickReaction = { index, sourceView in
            telepathPresentQuickReactionPicker(context: context, reactions: quickReactionsState.reactions, availableReactions: quickReactionsState.availableReactions, index: index, sourceView: sourceView)
        }
        page.moveQuickReaction = { fromIndex, toIndex in
            telepathMoveQuickReaction(reactions: quickReactionsState.reactions, fromIndex: fromIndex, toIndex: toIndex)
        }
        return page
    })
}

/// Telepath: the notification badge row's value: the tabs that show their badge, or "disable all" with neither.
private func telepathTabBarBadgeTitle(strings: TelepathStrings) -> String {
    var parts: [String] = []
    if TelepathFlags.tabBarBadgeChats {
        parts.append(strings.appearanceTabBarBadgeChats)
    }
    if TelepathFlags.tabBarBadgeSettings {
        parts.append(strings.appearanceTabBarBadgeSettings)
    }
    if parts.isEmpty {
        return strings.appearanceTabBarBadgeDisableAll
    }
    return parts.joined(separator: ", ")
}

/// the quick reactions preview's message author: the account's own name, photo and colour on another id, so the
/// message is drawn incoming, with its avatar and name.
private func telepathQuickReactionsPreviewAuthor(accountPeer: EnginePeer?) -> TelegramUser {
    let authorId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(2))
    if let accountPeer, case let .user(user) = accountPeer {
        return TelegramUser(id: authorId, accessHash: user.accessHash, firstName: user.firstName ?? "telepath", lastName: user.lastName, username: nil, phone: nil, photo: user.photo, botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: user.nameColor ?? .preset(.blue), backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
    }
    return TelegramUser(id: authorId, accessHash: nil, firstName: "telepath", lastName: "", username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: .preset(.blue), backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
}

// MARK: - Settings

private func telepathAppSettingsController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    return telepathSettingsPageController(context: context, focus: focus, page: { push in
        var page = TelepathSettingsPage(title: { $0.settingsSettings }, entries: { strings, _ in
            var b = TelepathSettingsBuilder()
            b.header(strings.settingsProfiles.uppercased())
            b.add(id: b.id(1), .link(strings.settingsProfiles), deepLink: "settings/profiles")
            b.add(id: b.id(2), .info(strings.settingsProfilesInfo))
            b.header(strings.settingsLanguageHeader)
            let language: String
            switch TelepathFlags.menuLanguage {
            case .automatic:
                language = strings.settingsMenuLanguageAutomatic
            case .english:
                language = "English"
            case .russian:
                language = "Русский"
            }
            b.add(id: b.id(1), .choice(strings.settingsMenuLanguage, language), deepLink: "settings/menu-language")
            b.add(id: b.id(2), .toggle(strings.settingsLowercaseInterface, TelepathFlags.lowercaseInterface, enabled: true), deepLink: "settings/lowercase-interface")
            b.add(id: b.id(3), .info(strings.settingsLowercaseInterfaceInfo))
            b.add(id: b.id(4), .toggle(strings.settingsShowTouches, TelepathFlags.showTouches, enabled: true), deepLink: "settings/show-touches")
            b.add(id: b.id(5), .info(strings.settingsShowTouchesInfo))
            b.header(strings.settingsDebugHeader)
            b.add(id: b.id(1), .link(strings.settingsCrashLogs), deepLink: "settings/crash-logs")
            b.add(id: b.id(2), .action(strings.settingsReloadBadges), deepLink: "settings/reload-badges")
            return b.entries
        }, toggle: { id, value in
            switch id {
            case 102:
                TelepathFlags.lowercaseInterface = value
            case 104:
                TelepathFlags.showTouches = value
            default:
                break
            }
        }, select: { id in
            if id == 1 {
                push(telepathSettingsProfilesController(context: context))
            } else if id == 201 {
                push(telepathCrashLogsController(context: context))
            } else if id == 202 {
                TelepathBadgeStore.shared.reload()
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                let strings = TelepathStrings(presentationData.strings)
                context.sharedContext.presentGlobalController(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: strings.settingsReloadBadgesDone, timeout: nil, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), nil)
            }
        })
        page.menu = { id, strings in
            guard id == 101 else {
                return nil
            }
            let current = TelepathFlags.menuLanguage
            return [
                TelepathPickerOption(title: strings.settingsMenuLanguageAutomatic, isSelected: current == .automatic, action: {
                    TelepathFlags.menuLanguage = .automatic
                }),
                TelepathPickerOption(title: "English", isSelected: current == .english, action: {
                    TelepathFlags.menuLanguage = .english
                }),
                TelepathPickerOption(title: "Русский", isSelected: current == .russian, action: {
                    TelepathFlags.menuLanguage = .russian
                })
            ]
        }
        return page
    })
}
