import Foundation
import PresentationStrings
import TelegramCore

// Telepath: "Lowercase interface" (`TelepathFlags.lowercaseInterface`).
//
// The generated PresentationStrings answer every localized string in lowercase while the switch is on (see
// `_TelepathSetLowercaseStrings` in build-system/GenerateStrings/GenerateStrings.py). The value is applied once,
// at launch, so the change takes effect after the app restarts: screens built before a change would otherwise
// keep their old text next to new text.
public enum TelepathLowercase {
    /// The value applied at launch.
    public private(set) static var isEnabled: Bool = false

    /// Reads `TelepathFlags.lowercaseInterface` and hands it to the generated strings. Called by the shared
    /// account context at launch.
    public static func applyAtLaunch() {
        let value = TelepathFlags.lowercaseInterface
        self.isEnabled = value
        setTelepathLowercaseStrings(value)
    }
}

/// Telepath: for text that is not read from the strings catalogue as is, such as a localized title the caller
/// uppercased afterwards. A no-op unless "Lowercase interface" was on at launch.
public func telepathLowercased(_ string: String) -> String {
    guard TelepathLowercase.isEnabled, !string.isEmpty else {
        return string
    }
    return string.lowercased()
}
