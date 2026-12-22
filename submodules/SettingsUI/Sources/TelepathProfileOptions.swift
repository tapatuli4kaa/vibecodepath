import Foundation
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences

// telepath: what a settings profile holds: telepath's options with their names, defaults and the values they may take.
//
// every option lives in the app's user defaults under a key starting with "telepath.". only the ones listed here are
// saved in a profile, shared or imported: things that belong to one account or device (the account switched off for
// notifications, the chat a sent media claims to come from, the last folder) stay out. the list is checked against the
// options themselves by build-system/Make/tests/test_telepath_profiles.py.

enum TelepathProfileValue: Codable, Equatable {
    case bool(Bool)
    case int(Int64)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            self = .int(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .bool(value):
            try container.encode(value)
        case let .int(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        }
    }
}

enum TelepathProfileCategory: Int32, CaseIterable {
    case accounts = 0
    case messages
    case contextMenu
    case recording
    case chats
    case appearance
    case stickers
    case settings

    func title(_ strings: TelepathStrings) -> String {
        switch self {
        case .accounts:
            return strings.settingsAccounts
        case .messages:
            return strings.settingsMessages
        case .contextMenu:
            return strings.contextMenuSettings
        case .recording:
            return strings.recordingTitle
        case .chats:
            return strings.chatsTitle
        case .appearance:
            return strings.settingsAppearance
        case .stickers:
            return strings.stickersTitle
        case .settings:
            return strings.settingsSettings
        }
    }
}

struct TelepathProfileOption {
    /// how a value reads in "current → new"; nil for a value with no short text (an order, a set of switches).
    typealias Describe = (TelepathProfileValue) -> String?

    let key: String
    let category: TelepathProfileCategory
    let title: String
    let defaultValue: TelepathProfileValue
    let range: ClosedRange<Int64>?
    let describe: Describe

    /// `value` as this option may hold it, or nil when it is of another kind.
    func sanitized(_ value: TelepathProfileValue) -> TelepathProfileValue? {
        switch (self.defaultValue, value) {
        case (.bool, .bool):
            return value
        case let (.int, .int(number)):
            guard let range = self.range else {
                return value
            }
            return range.contains(number) ? value : nil
        case let (.string, .string(text)):
            return text.count <= 4096 ? value : nil
        default:
            return nil
        }
    }

    /// what the option is set to in `values`: its default when they do not have it.
    func value(in values: [String: TelepathProfileValue]) -> TelepathProfileValue {
        return values[self.key].flatMap(self.sanitized) ?? self.defaultValue
    }
}

private let telepathAutoTuneKeyNames: [String] = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

/// collects the options one statement at a time.
private struct TelepathProfileOptionsBuilder {
    let strings: TelepathStrings
    var category: TelepathProfileCategory = .accounts
    var options: [TelepathProfileOption] = []

    init(strings: TelepathStrings) {
        self.strings = strings
    }

    mutating func bool(key: String, _ defaultValue: Bool, _ title: String, inverted: Bool = false) {
        let on = inverted ? self.strings.profilesValueOff : self.strings.profilesValueOn
        let off = inverted ? self.strings.profilesValueOn : self.strings.profilesValueOff
        self.options.append(TelepathProfileOption(key: key, category: self.category, title: title, defaultValue: .bool(defaultValue), range: nil, describe: { value in
            if case let .bool(value) = value {
                return value ? on : off
            }
            return nil
        }))
    }

    mutating func bool(_ name: String, _ defaultValue: Bool, _ title: String, inverted: Bool = false) {
        self.bool(key: "telepath.flags." + name, defaultValue, title, inverted: inverted)
    }

    mutating func int(_ name: String, _ defaultValue: Int64, _ title: String, range: ClosedRange<Int64>, describe: @escaping (Int64) -> String) {
        self.options.append(TelepathProfileOption(key: "telepath.flags." + name, category: self.category, title: title, defaultValue: .int(defaultValue), range: range, describe: { value in
            if case let .int(value) = value {
                return describe(value)
            }
            return nil
        }))
    }

    mutating func string(_ name: String, _ defaultValue: String, _ title: String, describe: @escaping (String) -> String? = { _ in return nil }) {
        self.options.append(TelepathProfileOption(key: "telepath.flags." + name, category: self.category, title: title, defaultValue: .string(defaultValue), range: nil, describe: { value in
            if case let .string(value) = value {
                return describe(value)
            }
            return nil
        }))
    }
}

/// every option a profile holds, in the order the settings list them.
func telepathProfileOptions(_ strings: TelepathStrings) -> [TelepathProfileOption] {
    var b = TelepathProfileOptionsBuilder(strings: strings)

    b.category = .accounts
    b.bool("unlimitedAccounts", true, strings.accountsUnlimited)
    b.bool(key: "telepath.showPeerIds", true, strings.settingsShowIds)
    b.bool("showDataCenter", true, strings.accountsShowDataCenter)
    b.bool("showDataCenterWithId", false, strings.accountsDataCenterWithId)
    b.bool("showMutualContact", true, strings.accountsMutualContact)
    b.bool(key: "telepath.showJoinDates", true, strings.settingsJoinDates)
    for own in [true, false] {
        let place = own ? strings.profilesInMyProfile : strings.profilesInOtherProfiles
        for field in TelepathProfileField.allCases {
            let title: String
            switch field {
            case .phone:
                title = strings.accountsHidePhone
            case .id:
                title = strings.accountsHideId
            case .usernames:
                title = strings.accountsHideUsernames
            }
            let prefix = "profileCovering." + (own ? "my." : "other.") + field.rawValue + "."
            b.bool(prefix + "full", false, "\(title) (\(place)): \(strings.accountsCoveringFull)")
            b.bool(prefix + "spoiler", false, "\(title) (\(place)): \(strings.accountsCoveringSpoiler)")
            b.bool(prefix + "capture", false, "\(title) (\(place)): \(strings.accountsCoveringCapture)")
        }
    }
    b.bool("hideMyProfileVisualBalance", false, "\(strings.accountsHideBalance) (\(strings.profilesInMyProfile))")
    b.bool("hideOtherProfilesVisualBalance", false, "\(strings.accountsHideBalance) (\(strings.profilesInOtherProfiles))")

    b.category = .messages
    b.bool(key: "telepath.showMessageSeconds", false, strings.messagingSecondsInTimes)
    b.bool("secondsInBubbles", true, "\(strings.messagingSecondsInTimes): \(strings.messagingSecondsInBubbles)")
    b.bool("secondsInChatList", false, "\(strings.messagingSecondsInTimes): \(strings.messagingSecondsInChatList)")
    b.bool("secondsInLastSeen", false, "\(strings.messagingSecondsInTimes): \(strings.messagingSecondsInLastSeen)")
    b.bool("secondsInOtherPlaces", false, "\(strings.messagingSecondsInTimes): \(strings.messagingSecondsInOtherPlaces)")
    b.bool(key: "telepath.showForwardDates", true, strings.settingsForwardDates)
    b.bool("hideNotifications", false, strings.hideNotifications)
    b.bool("hideReactionNotifications", false, "\(strings.hideNotifications): \(strings.hideNotificationsReactions)")
    b.bool("hideMentionNotifications", false, "\(strings.hideNotifications): \(strings.hideNotificationsMentions)")
    b.bool("hideMoneyNotifications", false, "\(strings.hideNotifications): \(strings.hideNotificationsMoney)")
    b.bool("disableTextSpoilers", false, strings.disableTextSpoilers)
    b.bool("disableMediaSpoilers", false, strings.disableMediaSpoilers)
    b.bool("warnMisleadingLinks", true, strings.warnMisleadingLinks)
    b.bool("readActionsMentions", true, strings.readActionsMentions)
    b.bool("readActionsReactions", true, strings.readActionsReactions)
    b.bool("readActionsAllChats", true, strings.readActionsAllChats)
    b.bool("chatExport", false, strings.settingsChatExport)
    b.bool("editTextWhenForwarding", true, strings.settingsEditTextWhenForwarding)
    b.bool("showMediaOrigin", true, strings.messagesShowMediaOrigin)
    b.bool("sendMediaInHighQuality", false, strings.messagesSendMediaInHighQuality)
    b.bool("openVideoFilesInGallery", false, strings.messagesOpenVideoFilesInGallery)
    b.bool("openMessageMenuOnTap", false, strings.messagesOpenMenuOnTap)
    b.bool("doubleTapToEditMessages", false, strings.messagesDoubleTapToEdit)
    b.bool("hidePreviewLinks", false, strings.messagesHidePreviewLinks)
    b.bool("showForwardCounts", false, strings.messagesForwardCounts)
    b.bool("exactViewCounts", false, strings.messagesExactViewCounts)
    b.bool("disableWidgets", false, strings.messagesDisableWidgets)
    b.bool("rememberSendAsPeer", false, strings.messagesRememberSendAs)
    b.bool("messageDeletionEffects", true, strings.messagingDeletionEffects)
    b.bool("sendInlineResultsWithoutVia", false, strings.messagingSendWithoutVia)

    b.category = .contextMenu
    b.string("contextMenuHiddenActions", "selectFromUser,hideForwardName,restrict", strings.profilesContextMenuActions)
    b.string("contextMenuOrder", "", strings.profilesContextMenuOrder)
    b.bool("messageShot", true, strings.shotEnabled)
    b.string("shotSettings", "", strings.shotAllSettings)

    b.category = .recording
    b.bool("roundVideoSelectCamera", false, strings.recordingSelectCamera)
    b.bool("roundVideoRearCamera", false, strings.recordingRearCameraDefault)
    b.bool("roundVideoHD", false, strings.recordingHD)
    b.bool("roundVideoForce60FPS", false, strings.recordingForce60FPS)
    b.bool("roundVideoForce05Zoom", false, strings.recordingForce05Zoom)
    b.bool("rememberVoicePlayback", false, strings.recordingRememberPlayback)
    b.bool("customVoicePitchEnabled", false, strings.recordingCustomPitch)
    b.int("voicePitch", 0, strings.recordingPitch, range: -10 ... 10, describe: { value in
        return value > 0 ? "+\(value)" : "\(value)"
    })
    b.bool("voiceAutoTuneEnabled", false, strings.recordingAutoTune)
    b.int("voiceAutoTuneKey", 0, strings.recordingAutoTuneKey, range: 0 ... 11, describe: { value in
        return telepathAutoTuneKeyNames[Int(max(0, min(11, value)))]
    })
    b.int("voiceAutoTuneScale", 0, strings.recordingAutoTuneScale, range: 0 ... 2, describe: { value in
        switch value {
        case 1:
            return strings.recordingAutoTuneScaleMinor
        case 2:
            return strings.recordingAutoTuneScaleChromatic
        default:
            return strings.recordingAutoTuneScaleMajor
        }
    })
    b.int("voiceAutoTuneStrength", 100, strings.recordingAutoTuneStrength, range: 0 ... 100, describe: { value in
        return "\(value)%"
    })
    b.bool("showVoiceOrigin", false, strings.recordingShowOrigin)

    b.category = .chats
    b.bool("chatListSwipeOptions", true, strings.chatsSwipeOptions)
    b.bool("swipeToDeleteChat", true, strings.chatsSwipeToDelete)
    b.bool("compactChatList", false, strings.chatsCompactChatList)
    b.bool("unlimitedPinnedChats", true, strings.chatsUnlimitedPinnedChats)
    b.bool("disableWelcomeMessage", false, strings.chatsDisableWelcomeMessage)
    b.bool("disableChannelJoinedMessage", false, strings.chatsDisableJoinMessage)
    b.bool("disableSimilarChannels", false, strings.chatsDisableSimilarChannels)
    b.bool("pullToNextChannel", true, strings.chatsPullToNextChannel)
    b.bool("pullToNextTopic", true, strings.chatsPullToNextTopic)
    b.bool("disableCustomBackground", false, strings.chatsDisableCustomBackground)
    b.bool("chatAvatarOnlineIndicator", false, strings.chatsAvatarOnlineIndicator)

    b.category = .appearance
    b.bool("showContactsTab", true, strings.appearanceShowContactsTab)
    b.bool("showNewsTab", true, strings.appearanceShowNewsTab)
    b.bool("showTabNames", true, strings.appearanceShowTabNames)
    b.bool("wideTabBar", true, strings.appearanceWideTabBar)
    b.bool("tabBarBadgeChats", true, "\(strings.appearanceTabBarBadge): \(strings.appearanceTabBarBadgeChats)")
    b.bool("tabBarBadgeSettings", true, "\(strings.appearanceTabBarBadge): \(strings.appearanceTabBarBadgeSettings)")
    b.bool("foldersAtBottom", false, strings.appearanceFoldersAtBottom)
    b.bool("hideAllChats", false, strings.appearanceHideAllChats)
    b.bool("smallerFolderSpacing", false, strings.appearanceSmallerSpacing)
    b.int("allChatsTitle", 0, strings.appearanceAllChatsTitle, range: 0 ... 2, describe: { value in
        switch value {
        case 1:
            return strings.appearanceAllChatsTitleShort
        case 2:
            return strings.appearanceAllChatsTitleLong
        default:
            return strings.appearanceAllChatsTitleDefault
        }
    })
    b.bool("openLastFolder", false, strings.appearanceOpenLastFolder)
    b.bool("folderBadge", true, strings.appearanceFolderBadge)
    b.bool("hideReactions", false, strings.appearanceHideReactions)
    b.bool("doubleTapReactions", true, strings.appearanceDoubleTapReactions)
    b.bool("tripleTapReactions", false, strings.appearanceTripleTapReactions)
    b.string("tripleTapReaction", "❤", strings.appearanceTripleTapReaction, describe: { value in
        return value.hasPrefix("custom:") ? nil : value
    })
    b.bool("hideSuggestedReactions", false, strings.appearanceHideSuggestedReactions)
    b.bool("serverSuggestedReactions", true, strings.appearanceServerSuggestedReactions)
    b.string("quickReactions", "", strings.profilesQuickReactions)
    b.bool("galleryCamera", true, strings.appearanceGalleryCamera)
    b.bool("galleryCameraPreview", true, strings.appearanceGalleryCameraPreview)
    b.bool("disableAds", false, strings.appearanceDisableAds)
    b.bool("disableProxySponsor", false, strings.appearanceDisableProxySponsor)
    b.bool("showBadges", true, strings.appearanceShowBadges)
    b.bool("badgeParticles", true, strings.appearanceBadgeParticles)
    b.bool("fixInvisibleName", true, strings.appearanceFixInvisibleName)
    b.bool("chatSnowfall", false, strings.appearanceChatSnowfall)
    b.string("hiddenSettingsRows", "", strings.settingsMenu)

    b.category = .stickers
    b.int("stickerSize", 100, strings.stickersSize, range: 0 ... 100, describe: { value in
        return "\(value)%"
    })
    b.bool("stickerTimestamp", true, strings.stickersShowTimestamp)
    b.bool("keyboardAttachButton", true, "\(strings.profilesKeyboard): \(strings.stickersKeyboardAttach)")
    b.bool("keyboardCommandsButton", true, "\(strings.profilesKeyboard): \(strings.stickersKeyboardCommands)")
    b.bool("keyboardTTLButton", true, "\(strings.profilesKeyboard): \(strings.stickersKeyboardTTL)")
    b.bool("keyboardEmojiButton", true, "\(strings.profilesKeyboard): \(strings.stickersKeyboardEmoji)")
    b.bool("keyboardGiftButton", true, "\(strings.profilesKeyboard): \(strings.stickersKeyboardGift)")
    b.bool("keyboardAIEditorButton", true, "\(strings.profilesKeyboard): \(strings.stickersKeyboardAIEditor)")
    // stored as "hide", shown as the switches on the page are.
    b.bool("hideExpandInputButton", false, "\(strings.profilesKeyboard): \(strings.stickersKeyboardArticle)", inverted: true)
    b.bool("hideSendAsButton", false, "\(strings.profilesKeyboard): \(strings.stickersKeyboardSendAs)", inverted: true)
    b.bool("voiceRecordingButton", true, "\(strings.stickersRecordingButton): \(strings.stickersRecordingVoice)")
    b.bool("roundVideoRecordingButton", true, "\(strings.stickersRecordingButton): \(strings.stickersRecordingRoundVideos)")
    b.bool("confirmBeforeSendingStickers", false, "\(strings.stickersConfirmBeforeSending): \(strings.stickersConfirmStickers)")
    b.bool("confirmBeforeSendingGIFs", false, "\(strings.stickersConfirmBeforeSending): \(strings.stickersConfirmGifs)")
    b.bool("confirmBeforeSendingVoiceAndRoundMessages", false, "\(strings.stickersConfirmBeforeSending): \(strings.stickersConfirmVoiceAndRound)")
    b.bool("emojiTabFirst", false, strings.stickersEmojiTabFirst)
    b.bool("standardEmojisFirst", false, strings.stickersStandardEmojisFirst)

    b.category = .settings
    b.int("menuLanguage", 0, strings.settingsMenuLanguage, range: 0 ... 2, describe: { value in
        switch value {
        case 1:
            return "English"
        case 2:
            return "Русский"
        default:
            return strings.settingsMenuLanguageAutomatic
        }
    })
    b.bool("lowercaseInterface", false, strings.settingsLowercaseInterface)
    b.bool("showTouches", false, strings.settingsShowTouches)

    return b.options
}

// MARK: - Values

private func telepathStoredProfileValue(_ value: Any) -> TelepathProfileValue? {
    if let value = value as? String {
        return .string(value)
    }
    if let number = value as? NSNumber {
        if CFGetTypeID(number) == CFBooleanGetTypeID() {
            return .bool(number.boolValue)
        }
        return .int(number.int64Value)
    }
    return nil
}

/// the options as they are now, without the ones at their defaults.
func telepathCurrentProfileValues(_ options: [TelepathProfileOption]) -> [String: TelepathProfileValue] {
    var stored: [String: TelepathProfileValue] = [:]
    for option in options {
        if let object = UserDefaults.standard.object(forKey: option.key), let value = telepathStoredProfileValue(object) {
            stored[option.key] = value
        }
    }
    return telepathSanitizedProfileValues(stored, options: options)
}

/// what of `values` a profile may hold: known options with values of their kind, the defaults left out.
func telepathSanitizedProfileValues(_ values: [String: TelepathProfileValue], options: [TelepathProfileOption]) -> [String: TelepathProfileValue] {
    var result: [String: TelepathProfileValue] = [:]
    for option in options {
        let value = option.value(in: values)
        if value != option.defaultValue {
            result[option.key] = value
        }
    }
    return result
}

/// one option a profile would change.
struct TelepathProfileChange {
    let option: TelepathProfileOption
    let current: TelepathProfileValue
    let new: TelepathProfileValue
}

func telepathProfileChanges(from current: [String: TelepathProfileValue], to values: [String: TelepathProfileValue], options: [TelepathProfileOption]) -> [TelepathProfileChange] {
    return options.compactMap { option -> TelepathProfileChange? in
        let currentValue = option.value(in: current)
        let newValue = option.value(in: values)
        if currentValue == newValue {
            return nil
        }
        return TelepathProfileChange(option: option, current: currentValue, new: newValue)
    }
}

/// sets every option a profile holds: the ones `values` does not have go back to their defaults.
func telepathApplyProfileValues(_ values: [String: TelepathProfileValue], options: [TelepathProfileOption]) {
    let defaults = UserDefaults.standard
    for option in options {
        let value = option.value(in: values)
        if value == option.defaultValue {
            defaults.removeObject(forKey: option.key)
            continue
        }
        switch value {
        case let .bool(value):
            defaults.set(value, forKey: option.key)
        case let .int(value):
            defaults.set(NSNumber(value: value), forKey: option.key)
        case let .string(value):
            defaults.set(value, forKey: option.key)
        }
    }
    TelepathSettings.reloadFromDefaults()
    TelepathFlags.reloadFromDefaults()
}

// MARK: - Saved profiles

let telepathProfileMaximumNameLength = 64
let telepathProfileMaximumCount = 20

struct TelepathSettingsProfile: Codable, Equatable {
    var id: String
    var name: String
    var values: [String: TelepathProfileValue]
    /// the link it was shared by, while it says the same as the profile.
    var published: TelepathProfileSharing.Published?
}

/// the name and options of a published profile, as the server keeps them.
struct TelepathPublishedProfile: Codable {
    var name: String
    var values: [String: TelepathProfileValue]
}

/// kept in user defaults outside the "telepath." prefix, so that a profile never holds the profiles.
enum TelepathProfileStore {
    private static let key = "telepathProfiles.v1"

    static func load() -> [TelepathSettingsProfile] {
        guard let data = UserDefaults.standard.data(forKey: key), let profiles = try? JSONDecoder().decode([TelepathSettingsProfile].self, from: data) else {
            return []
        }
        return profiles
    }

    private static func save(_ profiles: [TelepathSettingsProfile]) {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// adds a profile; false when there are as many as there may be.
    static func add(_ profile: TelepathSettingsProfile) -> Bool {
        var profiles = load()
        guard profiles.count < telepathProfileMaximumCount else {
            return false
        }
        profiles.append(profile)
        save(profiles)
        return true
    }

    static func update(id: String, _ f: (inout TelepathSettingsProfile) -> Void) {
        var profiles = load()
        for index in profiles.indices where profiles[index].id == id {
            f(&profiles[index])
        }
        save(profiles)
    }

    static func remove(id: String) {
        save(load().filter { $0.id != id })
    }

    /// `base`, with a number after it when a profile already has the name.
    static func uniqueName(_ base: String) -> String {
        let names = Set(load().map(\.name))
        if !names.contains(base) {
            return base
        }
        var index = 2
        while names.contains("\(base) \(index)") {
            index += 1
        }
        return "\(base) \(index)"
    }
}

/// a profile's name fit to show: no line breaks, control or direction characters, not too long; nil when nothing is
/// left of it.
func telepathProfileName(_ name: String) -> String? {
    let removed = CharacterSet.controlCharacters.union(.newlines).union(.illegalCharacters)
    let isDirection: (Unicode.Scalar) -> Bool = { scalar in
        switch scalar.value {
        case 0x200E, 0x200F, 0x202A ... 0x202E, 0x2066 ... 0x2069:
            return true
        default:
            return false
        }
    }
    var scalars = String.UnicodeScalarView()
    for scalar in name.unicodeScalars where scalar.value == 0x200D || !(removed.contains(scalar) || isDirection(scalar)) {
        scalars.append(scalar)
    }
    let result = String(String(scalars).trimmingCharacters(in: .whitespacesAndNewlines).prefix(telepathProfileMaximumNameLength))
    return result.isEmpty ? nil : result
}
