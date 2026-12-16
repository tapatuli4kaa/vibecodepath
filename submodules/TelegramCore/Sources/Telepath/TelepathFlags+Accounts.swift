import Foundation
import SwiftSignalKit

// telepath: the options of settings ▸ telepath ▸ accounts, with their defaults.

/// a value of a profile that can be kept out of sight.
public enum TelepathProfileField: String, CaseIterable {
    case phone
    case id
    case usernames
}

/// how a profile value is kept out of sight. `full` leaves its row out altogether, so it never comes with the other
/// two; `spoiler` covers the value until it is tapped and `onCapture` keeps it out of screenshots and screen
/// recordings, and those two can be on together. all off shows the value as telegram does.
public struct TelepathProfileCovering: Equatable {
    public var full: Bool
    public var spoiler: Bool
    public var onCapture: Bool

    public init(full: Bool, spoiler: Bool, onCapture: Bool) {
        self.full = full
        self.spoiler = spoiler
        self.onCapture = onCapture
    }

    public var isEmpty: Bool {
        return !self.full && !self.spoiler && !self.onCapture
    }
}

extension TelepathFlags {
    // MARK: - Accounts

    /// no limit of three accounts (four with premium) when adding an account.
    public static var unlimitedAccounts: Bool {
        get { return bool("unlimitedAccounts", true) }
        set { setBool("unlimitedAccounts", newValue) }
    }

    /// the number of accounts that may be added while `unlimitedAccounts` is on: without and with a premium account.
    public static let unlimitedAccountsLimit: Int = 1337
    public static let unlimitedAccountsPremiumLimit: Int = 9999

    /// the accounts (their user ids) whose notifications are switched off: they are left out of the push
    /// registration, so the server sends nothing for them, and their in-app notifications are not shown.
    public static var notificationsDisabledAccounts: Set<Int64> {
        get {
            let value = string("notificationsDisabledAccounts", "")
            return Set(value.split(separator: ",").compactMap { Int64(String($0)) })
        }
        set {
            setString("notificationsDisabledAccounts", newValue.sorted().map { "\($0)" }.joined(separator: ","))
        }
    }

    // MARK: - Profile info

    /// the data center of a peer with a profile photo, next to its id (only while ids are shown).
    public static var showDataCenter: Bool {
        get { return bool("showDataCenter", true) }
        set { setBool("showDataCenter", newValue) }
    }

    /// the data center in the id's row ("123 (dc 2, amsterdam)") rather than in a row of its own.
    public static var showDataCenterWithId: Bool {
        get { return bool("showDataCenterWithId", false) }
        set { setBool("showDataCenterWithId", newValue) }
    }

    /// a "mutual contact" line in the profile of a user who has this account in their contacts too.
    public static var showMutualContact: Bool {
        get { return bool("showMutualContact", true) }
        set { setBool("showMutualContact", newValue) }
    }

    // MARK: - Profile values kept out of sight

    private static func profileCoveringKey(_ field: TelepathProfileField, own: Bool, _ part: String) -> String {
        return "profileCovering." + (own ? "my." : "other.") + field.rawValue + "." + part
    }

    /// how a value is kept out of sight in this account's own profile (`own`) or in everybody else's. the id of the
    /// own profile cannot be left out (`full` stays off for it), only covered.
    public static func profileCovering(_ field: TelepathProfileField, own: Bool) -> TelepathProfileCovering {
        let full = (own && field != .phone) ? false : bool(profileCoveringKey(field, own: own, "full"), false)
        return TelepathProfileCovering(
            full: full,
            spoiler: bool(profileCoveringKey(field, own: own, "spoiler"), false),
            onCapture: bool(profileCoveringKey(field, own: own, "capture"), false)
        )
    }

    public static func setProfileCovering(_ field: TelepathProfileField, own: Bool, _ covering: TelepathProfileCovering) {
        setBool(profileCoveringKey(field, own: own, "full"), covering.full)
        setBool(profileCoveringKey(field, own: own, "spoiler"), covering.spoiler)
        setBool(profileCoveringKey(field, own: own, "capture"), covering.onCapture)
    }

    /// whether a value is not to be shown as plain text anywhere a spoiler cannot cover it (a title, a header
    /// line): any covering does.
    public static func profileHidesInPlainText(_ field: TelepathProfileField, own: Bool) -> Bool {
        let covering = profileCovering(field, own: own)
        return covering.full || covering.spoiler
    }

    /// the wallet balance in the header of this account's own profile.
    public static var hideMyProfileVisualBalance: Bool {
        get { return bool("hideMyProfileVisualBalance", false) }
        set { setBool("hideMyProfileVisualBalance", newValue) }
    }

    /// the wallet balance in the header of other people's profiles.
    public static var hideOtherProfilesVisualBalance: Bool {
        get { return bool("hideOtherProfilesVisualBalance", false) }
        set { setBool("hideOtherProfilesVisualBalance", newValue) }
    }
}
