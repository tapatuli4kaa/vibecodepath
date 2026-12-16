import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import AppBundle

// telepath: settings ▸ telepath ▸ appearance ▸ settings menu. its rows keep the icons telegram's settings screen
// shows them with; telepath's other settings rows have none.

/// a row of telegram's settings screen, with the icon and title it has there.
private struct TelepathSettingsMenuRow {
    let id: String
    let title: String
    let icon: UIImage?
}

private func telepathSettingsMenuRows(presentationData: PresentationData) -> [TelepathSettingsMenuRow] {
    let strings = presentationData.strings
    let accent = presentationData.theme.list.itemAccentColor
    // the header's buttons and the edit rows draw bundle glyphs the list does not tint, so they take the accent here.
    func tinted(_ name: String) -> UIImage? {
        return generateTintedImage(image: UIImage(bundleImageName: name), color: accent)
    }
    return [
        TelepathSettingsMenuRow(id: "qrCode", title: strings.PeerInfo_QRCode_Title, icon: tinted("Settings/QrIcon")),
        TelepathSettingsMenuRow(id: "search", title: strings.Common_Search, icon: tinted("Chat List/SearchIcon")),
        TelepathSettingsMenuRow(id: "editProfile", title: strings.Common_Edit, icon: nil),
        TelepathSettingsMenuRow(id: "emojiStatus", title: strings.PeerInfo_SetEmojiStatus, icon: tinted("Settings/SetEmojiStatus")),
        TelepathSettingsMenuRow(id: "profileColor", title: strings.PeerInfo_ChangeProfileColor, icon: tinted("Premium/BoostPerk/CoverColor")),
        TelepathSettingsMenuRow(id: "avatar", title: strings.Settings_SetProfilePhotoOrVideo, icon: tinted("Settings/SetAvatar")),
        TelepathSettingsMenuRow(id: "username", title: strings.Settings_SetUsername, icon: tinted("Settings/SetUsername")),
        TelepathSettingsMenuRow(id: "myProfile", title: strings.Settings_MyProfile, icon: PresentationResourcesSettings.myProfile),
        TelepathSettingsMenuRow(id: "money", title: strings.Settings_Money, icon: PresentationResourcesSettings.money),
        TelepathSettingsMenuRow(id: "proxy", title: strings.Settings_Proxy, icon: PresentationResourcesSettings.proxy),
        TelepathSettingsMenuRow(id: "savedMessages", title: strings.Settings_SavedMessages, icon: PresentationResourcesSettings.savedMessages),
        TelepathSettingsMenuRow(id: "recentCalls", title: strings.CallSettings_RecentCalls, icon: PresentationResourcesSettings.recentCalls),
        TelepathSettingsMenuRow(id: "contacts", title: strings.Contacts_Title, icon: PresentationResourcesSettings.contacts),
        TelepathSettingsMenuRow(id: "devices", title: strings.Settings_Devices, icon: PresentationResourcesSettings.devices),
        TelepathSettingsMenuRow(id: "chatFolders", title: strings.Settings_ChatFolders, icon: PresentationResourcesSettings.chatFolders),
        TelepathSettingsMenuRow(id: "notifications", title: strings.Settings_NotificationsAndSounds, icon: PresentationResourcesSettings.notifications),
        TelepathSettingsMenuRow(id: "privacy", title: strings.Settings_PrivacySettings, icon: PresentationResourcesSettings.security),
        TelepathSettingsMenuRow(id: "dataAndStorage", title: strings.Settings_ChatSettings, icon: PresentationResourcesSettings.dataAndStorage),
        TelepathSettingsMenuRow(id: "appearance", title: strings.Settings_Appearance, icon: PresentationResourcesSettings.appearance),
        TelepathSettingsMenuRow(id: "powerSaving", title: strings.Settings_PowerSaving, icon: PresentationResourcesSettings.powerSaving),
        TelepathSettingsMenuRow(id: "language", title: strings.Settings_AppLanguage, icon: PresentationResourcesSettings.language),
        TelepathSettingsMenuRow(id: "premium", title: strings.Settings_Premium, icon: PresentationResourcesSettings.premium),
        TelepathSettingsMenuRow(id: "stars", title: strings.Settings_Stars, icon: PresentationResourcesSettings.stars),
        TelepathSettingsMenuRow(id: "ton", title: strings.Settings_MyTon, icon: PresentationResourcesSettings.gramEarnings),
        TelepathSettingsMenuRow(id: "business", title: strings.Settings_Business, icon: PresentationResourcesSettings.business),
        TelepathSettingsMenuRow(id: "sendGift", title: strings.Settings_SendGift, icon: PresentationResourcesSettings.premiumGift),
        TelepathSettingsMenuRow(id: "passport", title: strings.Settings_Passport, icon: PresentationResourcesSettings.passport),
        TelepathSettingsMenuRow(id: "watch", title: strings.Settings_AppleWatch, icon: PresentationResourcesSettings.watch),
        TelepathSettingsMenuRow(id: "support", title: strings.Settings_Support, icon: PresentationResourcesSettings.support),
        TelepathSettingsMenuRow(id: "faq", title: strings.Settings_FAQ, icon: PresentationResourcesSettings.faq),
        TelepathSettingsMenuRow(id: "tips", title: strings.Settings_Tips, icon: PresentationResourcesSettings.tips)
    ]
}

/// Telepath: a row's name in a tp://settings link, by the id it is stored under.
private func telepathSettingsMenuDeepLink(rowId: String) -> String? {
    switch rowId {
    case "qrCode":
        return telepathRow(deepLink: "settings-menu/qr-code")
    case "search":
        return telepathRow(deepLink: "settings-menu/search")
    case "editProfile":
        return telepathRow(deepLink: "settings-menu/edit-profile")
    case "emojiStatus":
        return telepathRow(deepLink: "settings-menu/emoji-status")
    case "profileColor":
        return telepathRow(deepLink: "settings-menu/profile-color")
    case "avatar":
        return telepathRow(deepLink: "settings-menu/avatar")
    case "username":
        return telepathRow(deepLink: "settings-menu/username")
    case "myProfile":
        return telepathRow(deepLink: "settings-menu/my-profile")
    case "money":
        return telepathRow(deepLink: "settings-menu/money")
    case "proxy":
        return telepathRow(deepLink: "settings-menu/proxy")
    case "savedMessages":
        return telepathRow(deepLink: "settings-menu/saved-messages")
    case "recentCalls":
        return telepathRow(deepLink: "settings-menu/recent-calls")
    case "contacts":
        return telepathRow(deepLink: "settings-menu/contacts")
    case "devices":
        return telepathRow(deepLink: "settings-menu/devices")
    case "chatFolders":
        return telepathRow(deepLink: "settings-menu/chat-folders")
    case "notifications":
        return telepathRow(deepLink: "settings-menu/notifications")
    case "privacy":
        return telepathRow(deepLink: "settings-menu/privacy")
    case "dataAndStorage":
        return telepathRow(deepLink: "settings-menu/data-and-storage")
    case "appearance":
        return telepathRow(deepLink: "settings-menu/appearance")
    case "powerSaving":
        return telepathRow(deepLink: "settings-menu/power-saving")
    case "language":
        return telepathRow(deepLink: "settings-menu/language")
    case "premium":
        return telepathRow(deepLink: "settings-menu/premium")
    case "stars":
        return telepathRow(deepLink: "settings-menu/stars")
    case "ton":
        return telepathRow(deepLink: "settings-menu/ton")
    case "business":
        return telepathRow(deepLink: "settings-menu/business")
    case "sendGift":
        return telepathRow(deepLink: "settings-menu/send-gift")
    case "passport":
        return telepathRow(deepLink: "settings-menu/passport")
    case "watch":
        return telepathRow(deepLink: "settings-menu/watch")
    case "support":
        return telepathRow(deepLink: "settings-menu/support")
    case "faq":
        return telepathRow(deepLink: "settings-menu/faq")
    case "tips":
        return telepathRow(deepLink: "settings-menu/tips")
    case "folders.unread":
        return telepathRow(deepLink: "settings-menu/folders-unread")
    case "folders.personal":
        return telepathRow(deepLink: "settings-menu/folders-personal")
    case "profile.descriptions":
        return telepathRow(deepLink: "settings-menu/profile-descriptions")
    default:
        return nil
    }
}

private final class TelepathSettingsMenuArguments {
    let updateRow: (String, Bool) -> Void

    init(updateRow: @escaping (String, Bool) -> Void) {
        self.updateRow = updateRow
    }
}

private enum TelepathSettingsMenuEntry: ItemListNodeEntry {
    case header(section: Int32, id: Int32, text: String)
    case row(section: Int32, id: Int32, rowId: String, title: String, icon: UIImage?, value: Bool)
    case footer(section: Int32, id: Int32, text: String)

    var section: ItemListSectionId {
        switch self {
        case let .header(section, _, _), let .row(section, _, _, _, _, _), let .footer(section, _, _):
            return section
        }
    }

    var stableId: Int32 {
        switch self {
        case let .header(_, id, _), let .row(_, id, _, _, _, _), let .footer(_, id, _):
            return id
        }
    }

    static func ==(lhs: TelepathSettingsMenuEntry, rhs: TelepathSettingsMenuEntry) -> Bool {
        switch lhs {
        case let .header(lhsSection, lhsId, lhsText):
            if case let .header(rhsSection, rhsId, rhsText) = rhs {
                return lhsSection == rhsSection && lhsId == rhsId && lhsText == rhsText
            }
            return false
        case let .row(lhsSection, lhsId, lhsRowId, lhsTitle, _, lhsValue):
            // the icons are drawn again for every state; they change only with the theme, which redraws every row.
            if case let .row(rhsSection, rhsId, rhsRowId, rhsTitle, _, rhsValue) = rhs {
                return lhsSection == rhsSection && lhsId == rhsId && lhsRowId == rhsRowId && lhsTitle == rhsTitle && lhsValue == rhsValue
            }
            return false
        case let .footer(lhsSection, lhsId, lhsText):
            if case let .footer(rhsSection, rhsId, rhsText) = rhs {
                return lhsSection == rhsSection && lhsId == rhsId && lhsText == rhsText
            }
            return false
        }
    }

    /// Telepath: the row's name in a tp://settings link.
    var deepLink: String? {
        if case let .row(_, _, rowId, _, _, _) = self {
            return telepathSettingsMenuDeepLink(rowId: rowId)
        }
        return nil
    }

    static func <(lhs: TelepathSettingsMenuEntry, rhs: TelepathSettingsMenuEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! TelepathSettingsMenuArguments
        switch self {
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .row(_, _, rowId, title, icon, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.updateRow(rowId, value)
            })
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

// Telepath: `focus`, a tp://settings link's row.
func telepathSettingsMenuController(context: AccountContext, focus: TelepathSettingsFocus? = nil) -> ViewController {
    let arguments = TelepathSettingsMenuArguments(updateRow: { rowId, value in
        TelepathFlags.setShowsSettingsRow(rowId, value)
    })

    let flagsUpdated: Signal<Void, NoError> = .single(Void()) |> then(TelepathFlags.updated)

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, flagsUpdated)
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = TelepathStrings(presentationData.strings)
        var entries: [TelepathSettingsMenuEntry] = []

        entries.append(.header(section: 0, id: 0, text: strings.settingsMenuRowsHeader))
        for (index, row) in telepathSettingsMenuRows(presentationData: presentationData).enumerated() {
            entries.append(.row(section: 0, id: 1 + Int32(index), rowId: row.id, title: row.title, icon: row.icon, value: TelepathFlags.showsSettingsRow(row.id)))
        }
        entries.append(.footer(section: 0, id: 999, text: strings.settingsMenuRowsInfo))

        entries.append(.header(section: 1, id: 1000, text: strings.settingsMenuFoldersHeader))
        entries.append(.row(section: 1, id: 1001, rowId: "folders.unread", title: presentationData.strings.ChatListFolder_NameUnread, icon: nil, value: TelepathFlags.showsSettingsRow("folders.unread")))
        entries.append(.row(section: 1, id: 1002, rowId: "folders.personal", title: presentationData.strings.ChatListFolder_CategoryContacts, icon: nil, value: TelepathFlags.showsSettingsRow("folders.personal")))
        entries.append(.footer(section: 1, id: 1999, text: strings.settingsMenuFoldersInfo))

        entries.append(.header(section: 2, id: 2000, text: strings.settingsMenuProfileHeader))
        entries.append(.row(section: 2, id: 2001, rowId: "profile.descriptions", title: strings.settingsMenuDescriptions, icon: nil, value: TelepathFlags.showsSettingsRow("profile.descriptions")))
        entries.append(.footer(section: 2, id: 2999, text: strings.settingsMenuDescriptionsInfo))

        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.settingsMenu), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let scrollToItem = focus?.update(rows: entries.map { $0.deepLink })
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scrollToItem, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    focus?.install(in: controller, context: context)
    return controller
}
