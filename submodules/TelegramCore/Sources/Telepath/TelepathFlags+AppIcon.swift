import Foundation

// Telepath: the app icon picked in Appearance.
extension TelepathFlags {
    /// The app's own icon, set while no alternate one is.
    public static let defaultAppIcon: String = "TelepathBlue"

    /// The name of the icon in use. Kept here as well as in the system: the settings row draws it without asking the
    /// system, and an app signed again after it was built can have its alternate icon shown but not reported.
    public static var appIcon: String {
        get { return string("appIcon", defaultAppIcon) }
        set {
            if newValue != string("appIcon", defaultAppIcon) {
                setString("appIcon", newValue)
            }
        }
    }
}
