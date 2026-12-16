import Foundation
import TelegramCore
import SettingsModel

// telepath: the rows of settings v2 that telepath ▸ appearance ▸ settings menu can switch off, by the ids the classic
// screen uses (`telepathSettingsMenuRowId(section:itemId:)` in PeerInfoScreen, `TelepathSettingsMenuRow` in
// SettingsUI). a row not named here (the accounts, the telepath row, the suggestion, the bots) always shows.
func telepathSettingsV2MenuRowId(_ row: SettingsRow) -> String? {
    switch row {
    case .setEmojiStatus:
        return "emojiStatus"
    case .profileColor:
        return "profileColor"
    case .photo:
        return "avatar"
    case .setUsername:
        return "username"
    case .myProfile:
        return "myProfile"
    case .wallet:
        return "money"
    case .proxy:
        return "proxy"
    case .savedMessages:
        return "savedMessages"
    case .recentCalls:
        return "recentCalls"
    case .contacts:
        return "contacts"
    case .devices:
        return "devices"
    case .chatFolders:
        return "chatFolders"
    case .notifications:
        return "notifications"
    case .privacy:
        return "privacy"
    case .dataAndStorage:
        return "dataAndStorage"
    case .appearance:
        return "appearance"
    case .powerSaving:
        return "powerSaving"
    case .language:
        return "language"
    case .premium:
        return "premium"
    case .stars:
        return "stars"
    case .ton:
        return "ton"
    case .business:
        return "business"
    case .sendGift:
        return "sendGift"
    case .passport:
        return "passport"
    case .watch:
        return "watch"
    case .askQuestion:
        return "support"
    case .faq:
        return "faq"
    case .features:
        return "tips"
    case .suggestion, .account, .addAccount, .bot, .telepath:
        return nil
    }
}

/// telepath: the settings list without the rows switched off in telepath ▸ appearance ▸ settings menu; a section left
/// without rows is left out, as `settingsSections` leaves out an empty one.
func telepathFilteredSettingsSections(_ sections: [(section: SettingsSection, rows: [SettingsRow])]) -> [(section: SettingsSection, rows: [SettingsRow])] {
    var result: [(section: SettingsSection, rows: [SettingsRow])] = []
    for entry in sections {
        let rows = entry.rows.filter { row in
            guard let id = telepathSettingsV2MenuRowId(row) else {
                return true
            }
            return TelepathFlags.showsSettingsRow(id)
        }
        if !rows.isEmpty {
            result.append((section: entry.section, rows: rows))
        }
    }
    return result
}

/// telepath: the explanatory lines under the profile editing fields show (telepath ▸ appearance ▸ settings menu), in
/// settings v2's edit mode and in my profile's on profile v2.
var telepathShowsProfileEditDescriptions: Bool {
    return TelepathFlags.showsSettingsRow("profile.descriptions")
}
