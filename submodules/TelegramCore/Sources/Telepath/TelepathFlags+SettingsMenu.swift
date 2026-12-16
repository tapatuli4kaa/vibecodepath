import Foundation

// telepath: settings ▸ telepath ▸ appearance ▸ settings menu: which rows of telegram's settings screen show, which
// recommended folders the chat folders screen offers, and whether the explanatory lines under the profile editing
// fields show.
extension TelepathFlags {
    /// the ids of what is switched off. a list of exceptions rather than of what shows, so anything not named here
    /// (a row telegram adds later included) shows.
    public static var hiddenSettingsRows: Set<String> {
        get {
            let value = string("hiddenSettingsRows", "")
            return Set(value.split(separator: ",").map { String($0) })
        }
        set {
            setString("hiddenSettingsRows", newValue.sorted().joined(separator: ","))
        }
    }

    public static func showsSettingsRow(_ id: String) -> Bool {
        return !hiddenSettingsRows.contains(id)
    }

    public static func setShowsSettingsRow(_ id: String, _ value: Bool) {
        var hidden = hiddenSettingsRows
        if value {
            hidden.remove(id)
        } else {
            hidden.insert(id)
        }
        hiddenSettingsRows = hidden
    }
}
