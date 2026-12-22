import Foundation
import SwiftSignalKit

/// Telepath's appearance options (Settings ▸ telepath ▸ Appearance).
///
/// They live here, in TelegramCore, because some are read by the core itself (ads) and the rest by UI modules that all
/// import TelegramCore. Each value is read from the app's user defaults once and then served from memory, since chat
/// list and message layout read them often; setters write both and announce the change on `updated`.
public enum TelepathFlags {
    /// The "All Chats" folder's title.
    public enum AllChatsTitle: Int32 {
        /// Telegram's own choice.
        case automatic = 0
        /// "All".
        case short = 1
        /// "All Chats".
        case long = 2
    }

    private static let lock = NSLock()
    private static var boolCache: [String: Bool] = [:]
    private static var intCache: [String: Int32] = [:]
    private static var stringCache: [String: String] = [:]
    private static let updatedPipe = ValuePipe<Void>()

    /// Fires after any option changes, on the thread that changed it (the main thread, from settings).
    public static var updated: Signal<Void, NoError> {
        return updatedPipe.signal()
    }

    private static func key(_ name: String) -> String {
        return "telepath.flags." + name
    }

    /// Storage for options declared in extensions of this type in other files.
    static func bool(_ name: String, _ defaultValue: Bool) -> Bool {
        lock.lock()
        defer {
            lock.unlock()
        }
        if let value = boolCache[name] {
            return value
        }
        let value = (UserDefaults.standard.object(forKey: key(name)) as? Bool) ?? defaultValue
        boolCache[name] = value
        return value
    }

    static func setBool(_ name: String, _ value: Bool) {
        lock.lock()
        boolCache[name] = value
        lock.unlock()
        UserDefaults.standard.set(value, forKey: key(name))
        updatedPipe.putNext(Void())
    }

    static func int(_ name: String, _ defaultValue: Int32) -> Int32 {
        lock.lock()
        defer {
            lock.unlock()
        }
        if let value = intCache[name] {
            return value
        }
        let value = (UserDefaults.standard.object(forKey: key(name)) as? NSNumber)?.int32Value ?? defaultValue
        intCache[name] = value
        return value
    }

    static func setInt(_ name: String, _ value: Int32) {
        lock.lock()
        intCache[name] = value
        lock.unlock()
        UserDefaults.standard.set(NSNumber(value: value), forKey: key(name))
        updatedPipe.putNext(Void())
    }

    static func string(_ name: String, _ defaultValue: String) -> String {
        lock.lock()
        defer {
            lock.unlock()
        }
        if let value = stringCache[name] {
            return value
        }
        let value = (UserDefaults.standard.object(forKey: key(name)) as? String) ?? defaultValue
        stringCache[name] = value
        return value
    }

    static func setString(_ name: String, _ value: String) {
        lock.lock()
        stringCache[name] = value
        lock.unlock()
        UserDefaults.standard.set(value, forKey: key(name))
        updatedPipe.putNext(Void())
    }

    /// Several options changed at once, announced as one change.
    static func setStrings(_ values: [String: String]) {
        lock.lock()
        for (name, value) in values {
            stringCache[name] = value
        }
        lock.unlock()
        for (name, value) in values {
            UserDefaults.standard.set(value, forKey: key(name))
        }
        updatedPipe.putNext(Void())
    }

    // Telepath: after the user defaults were rewritten behind the setters' back (a settings profile was applied),
    // forgets every cached value so the next read comes from user defaults, and announces the change.
    public static func reloadFromDefaults() {
        lock.lock()
        boolCache.removeAll()
        intCache.removeAll()
        stringCache.removeAll()
        lock.unlock()
        updatedPipe.putNext(Void())
    }

    // MARK: - Tabs

    /// The Contacts tab in the tab bar.
    public static var showContactsTab: Bool {
        get { return bool("showContactsTab", true) }
        set { setBool("showContactsTab", newValue) }
    }

    /// The News tab in the tab bar, where Telegram offers it.
    public static var showNewsTab: Bool {
        get { return bool("showNewsTab", true) }
        set { setBool("showNewsTab", newValue) }
    }

    /// The tabs' titles under their icons.
    public static var showTabNames: Bool {
        get { return bool("showTabNames", true) }
        set { setBool("showTabNames", newValue) }
    }

    /// The tab bar spans the screen's width.
    public static var wideTabBar: Bool {
        get { return bool("wideTabBar", true) }
        set { setBool("wideTabBar", newValue) }
    }

    // MARK: - Chat folders

    /// The folder tabs under the chat list instead of over it.
    public static var foldersAtBottom: Bool {
        get { return bool("foldersAtBottom", false) }
        set { setBool("foldersAtBottom", newValue) }
    }

    /// No "All Chats" tab among the folders.
    public static var hideAllChats: Bool {
        get { return bool("hideAllChats", false) }
        set { setBool("hideAllChats", newValue) }
    }

    /// Less space between the folder tabs.
    public static var smallerFolderSpacing: Bool {
        get { return bool("smallerFolderSpacing", false) }
        set { setBool("smallerFolderSpacing", newValue) }
    }

    public static var allChatsTitle: AllChatsTitle {
        get { return AllChatsTitle(rawValue: int("allChatsTitle", AllChatsTitle.automatic.rawValue)) ?? .automatic }
        set { setInt("allChatsTitle", newValue.rawValue) }
    }

    /// The chat list opens on the folder it was last left on.
    public static var openLastFolder: Bool {
        get { return bool("openLastFolder", false) }
        set { setBool("openLastFolder", newValue) }
    }

    /// The folder that was shown last, for `openLastFolder`, per account (`accountPeerId`); nil for All Chats.
    public static func lastFolderId(accountPeerId: Int64) -> Int32? {
        let value = int("lastFolderId.\(accountPeerId)", -1)
        return value >= 0 ? value : nil
    }

    public static func setLastFolderId(_ folderId: Int32?, accountPeerId: Int64) {
        let value = folderId ?? -1
        if int("lastFolderId.\(accountPeerId)", -1) != value {
            lock.lock()
            intCache["lastFolderId.\(accountPeerId)"] = value
            lock.unlock()
            UserDefaults.standard.set(NSNumber(value: value), forKey: key("lastFolderId.\(accountPeerId)"))
        }
    }

    /// The unread counters on the folder tabs.
    public static var folderBadge: Bool {
        get { return bool("folderBadge", true) }
        set { setBool("folderBadge", newValue) }
    }

    // MARK: - Badges

    /// Telepath badges (`TelepathBadgeStore`) beside names; off, none are shown or fetched.
    public static var showBadges: Bool {
        get { return bool("showBadges", true) }
        set { setBool("showBadges", newValue) }
    }

    /// A collectible gift's particles around each badge.
    public static var badgeParticles: Bool {
        get { return bool("badgeParticles", true) }
        set { setBool("badgeParticles", newValue) }
    }

    // MARK: - Reactions

    /// No reactions under messages.
    public static var hideReactions: Bool {
        get { return bool("hideReactions", false) }
        set { setBool("hideReactions", newValue) }
    }

    /// A double tap on a message sends the quick reaction.
    public static var doubleTapReactions: Bool {
        get { return bool("doubleTapReactions", true) }
        set { setBool("doubleTapReactions", newValue) }
    }

    /// A triple tap on a message sends `tripleTapReaction`.
    public static var tripleTapReactions: Bool {
        get { return bool("tripleTapReactions", false) }
        set { setBool("tripleTapReactions", newValue) }
    }

    /// The emoji a triple tap sends.
    public static var tripleTapReaction: String {
        get { return string("tripleTapReaction", "❤") }
        set { setString("tripleTapReaction", newValue) }
    }

    /// no reaction bar in a message's context menu ("hide suggested"). the saved messages' tag bar
    /// stays.
    public static var hideSuggestedReactions: Bool {
        get { return bool("hideSuggestedReactions", false) }
        set { setBool("hideSuggestedReactions", newValue) }
    }

    /// the context menu's reaction bar keeps telegram's own order (the account's top reactions, the chat's allowed
    /// set) instead of leading with `quickReactions` ("telegram's suggestions"). on by default.
    public static var serverSuggestedReactions: Bool {
        get { return bool("serverSuggestedReactions", true) }
        set { setBool("serverSuggestedReactions", newValue) }
    }

    /// how many quick reactions the settings' preview shows and edits.
    public static let quickReactionsVisibleCount = 7

    /// the reactions a message's context menu offers first, in order, as chosen in the settings' preview: a
    /// built-in one is stored as its emoji, a custom one as `custom:<fileId>`. empty means `defaultQuickReactions`.
    public static var quickReactions: [String] {
        get {
            let value = string("quickReactions", "")
            if value.isEmpty {
                return []
            }
            return value.components(separatedBy: "\n").filter { !$0.isEmpty }
        }
        set { setString("quickReactions", newValue.joined(separator: "\n")) }
    }

    /// `quickReactions` as reactions; anything unparseable is dropped.
    public static var quickReactionValues: [MessageReaction.Reaction] {
        return quickReactions.compactMap(parseQuickReaction)
    }

    /// the order used while nothing is stored: the first enabled reactions telegram makes available, so the
    /// settings' preview and the menu agree.
    public static func defaultQuickReactions(available: [MessageReaction.Reaction]) -> [MessageReaction.Reaction] {
        var result: [MessageReaction.Reaction] = []
        for reaction in available {
            if formatQuickReaction(reaction) == nil || result.contains(reaction) {
                continue
            }
            result.append(reaction)
            if result.count == quickReactionsVisibleCount {
                break
            }
        }
        return result
    }

    /// the stored quick reactions, or the defaults while none are stored.
    public static func effectiveQuickReactions(available: [MessageReaction.Reaction]) -> [MessageReaction.Reaction] {
        let stored = quickReactionValues
        if !stored.isEmpty {
            return stored
        }
        return defaultQuickReactions(available: available)
    }

    public static func formatQuickReaction(_ reaction: MessageReaction.Reaction) -> String? {
        switch reaction {
        case let .builtin(value):
            return value.isEmpty ? nil : value
        case let .custom(fileId):
            return "custom:\(fileId)"
        case .stars:
            // a paid reaction is a payment, not a preference.
            return nil
        }
    }

    public static func parseQuickReaction(_ value: String) -> MessageReaction.Reaction? {
        if value.hasPrefix("custom:") {
            guard let fileId = Int64(value.dropFirst("custom:".count)) else {
                return nil
            }
            return .custom(fileId)
        }
        if value.isEmpty {
            return nil
        }
        return .builtin(value)
    }

    // MARK: - Gallery

    /// The camera tile in the attachment gallery.
    public static var galleryCamera: Bool {
        get { return bool("galleryCamera", true) }
        set { setBool("galleryCamera", newValue) }
    }

    /// The camera tile shows the live camera.
    public static var galleryCameraPreview: Bool {
        get { return bool("galleryCameraPreview", true) }
        set { setBool("galleryCameraPreview", newValue) }
    }

    // MARK: - Ads

    /// No sponsored messages, ads in search or in the feed.
    public static var disableAds: Bool {
        get { return bool("disableAds", false) }
        set { setBool("disableAds", newValue) }
    }

    /// No channel promoted by the proxy at the top of the chat list.
    public static var disableProxySponsor: Bool {
        get { return bool("disableProxySponsor", false) }
        set { setBool("disableProxySponsor", newValue) }
    }

    // MARK: - Names

    /// Invisible characters (zero-width, blank Hangul fillers and the like) are stripped from names; a name made only
    /// of them falls back to the username or the phone number instead of showing blank.
    public static var fixInvisibleName: Bool {
        get { return bool("fixInvisibleName", true) }
        set { setBool("fixInvisibleName", newValue) }
    }

    // MARK: - Settings

    /// The language of telepath's own menus.
    public enum MenuLanguage: Int32 {
        /// Russian when the app's language is Russian, English otherwise.
        case automatic = 0
        case english = 1
        case russian = 2
    }

    public static var menuLanguage: MenuLanguage {
        get { return MenuLanguage(rawValue: int("menuLanguage", MenuLanguage.automatic.rawValue)) ?? .automatic }
        set { setInt("menuLanguage", newValue.rawValue) }
    }

    /// The whole interface in lowercase letters.
    public static var lowercaseInterface: Bool {
        get { return bool("lowercaseInterface", false) }
        set { setBool("lowercaseInterface", newValue) }
    }

    /// Circles where the screen is touched, for screen recordings.
    public static var showTouches: Bool {
        get { return bool("showTouches", false) }
        set { setBool("showTouches", newValue) }
    }

    // MARK: - Other

    /// Snow falling in chats.
    public static var chatSnowfall: Bool {
        get { return bool("chatSnowfall", false) }
        set { setBool("chatSnowfall", newValue) }
    }
}
