import Foundation

// telepath: the rows of the settings screen that telepath ▸ appearance ▸ settings menu can switch off, by the
// section and id `settingsItems` gives them. a row not named here (the accounts, the telepath row, the
// suggestions, the bots) always shows. the names match `TelepathSettingsMenuRow` in SettingsUI.
func telepathSettingsMenuRowId(section: SettingsSection, itemId: AnyHashable) -> String? {
    guard let id = itemId.base as? Int else {
        return nil
    }
    switch section {
    case .edit:
        switch id {
        case 0:
            return "emojiStatus"
        case 1:
            return "profileColor"
        case 2:
            return "avatar"
        case 3:
            return "username"
        default:
            return nil
        }
    case .myProfile:
        return id == 0 ? "myProfile" : nil
    case .wallet:
        return id == 0 ? "money" : nil
    case .proxy:
        return id == 0 ? "proxy" : nil
    case .shortcuts:
        switch id {
        case 1:
            return "savedMessages"
        case 2:
            return "recentCalls"
        case 21:
            return "contacts"
        case 3:
            return "devices"
        case 4:
            return "chatFolders"
        default:
            return nil
        }
    case .advanced:
        switch id {
        case 0:
            return "notifications"
        case 1:
            return "privacy"
        case 2:
            return "dataAndStorage"
        case 3:
            return "appearance"
        case 6:
            return "powerSaving"
        case 4:
            return "language"
        default:
            return nil
        }
    case .payment:
        switch id {
        case 100:
            return "premium"
        case 102:
            return "stars"
        case 103:
            return "ton"
        case 104:
            return "business"
        case 105:
            return "sendGift"
        default:
            return nil
        }
    case .extra:
        switch id {
        case 0:
            return "passport"
        case 1:
            return "watch"
        default:
            return nil
        }
    case .support:
        switch id {
        case 0:
            return "support"
        case 1:
            return "faq"
        case 2:
            return "tips"
        default:
            return nil
        }
    default:
        return nil
    }
}
