import Foundation

// Telepath: the options of settings ▸ telepath ▸ messages that live in the chat's bubbles: the shot (a picture of
// messages) and the small options read by the same files, with their defaults.
extension TelepathFlags {
    // MARK: - Shot

    /// The shot action, in the message menu and the selection panel.
    public static var messageShot: Bool {
        get { return bool("messageShot", true) }
        set { setBool("messageShot", newValue) }
    }

    /// What a shot shows and how it looks.
    public static var shotSettings: TelepathShotSettings {
        get {
            let value = string("shotSettings", "")
            guard !value.isEmpty, let data = value.data(using: .utf8), let settings = try? JSONDecoder().decode(TelepathShotSettings.self, from: data) else {
                return TelepathShotSettings()
            }
            return settings
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue), let value = String(data: data, encoding: .utf8) else {
                return
            }
            setString("shotSettings", value)
        }
    }

    // MARK: - Messages

    /// A plain tap on a message opens its menu; links, media, buttons and replies still act on a tap.
    public static var openMessageMenuOnTap: Bool {
        get { return bool("openMessageMenuOnTap", false) }
        set { setBool("openMessageMenuOnTap", newValue) }
    }

    /// A double tap on an own message that can be edited starts editing it instead of the double-tap reaction.
    public static var doubleTapToEditMessages: Bool {
        get { return bool("doubleTapToEditMessages", false) }
        set { setBool("doubleTapToEditMessages", newValue) }
    }

    /// Messages are sent and edited without link previews unless a preview was asked for, the input panel builds
    /// none, and link previews in chats are not drawn.
    public static var hidePreviewLinks: Bool {
        get { return bool("hidePreviewLinks", false) }
        set { setBool("hidePreviewLinks", newValue) }
    }

    /// Channel posts show how many times they were forwarded, next to their views.
    public static var showForwardCounts: Bool {
        get { return bool("showForwardCounts", false) }
        set { setBool("showForwardCounts", newValue) }
    }

    /// Views, forwards and replies are counted in full (12 345) rather than rounded (12K).
    public static var exactViewCounts: Bool {
        get { return bool("exactViewCounts", false) }
        set { setBool("exactViewCounts", newValue) }
    }

    /// Message widgets are not run; their bubble shows the plain fallback.
    public static var disableWidgets: Bool {
        get { return bool("disableWidgets", false) }
        set { setBool("disableWidgets", newValue) }
    }

    /// The send-as peer last picked in a chat is preselected in every other chat that offers it. Turning it off
    /// forgets that peer.
    public static var rememberSendAsPeer: Bool {
        get { return bool("rememberSendAsPeer", false) }
        set {
            setBool("rememberSendAsPeer", newValue)
            if !newValue {
                defaultSendAsPeerId = nil
            }
        }
    }

    /// The send-as peer remembered by `rememberSendAsPeer`, as a raw peer id.
    public static var defaultSendAsPeerId: Int64? {
        get { return Int64(string("defaultSendAsPeerId", "")) }
        set { setString("defaultSendAsPeerId", newValue.flatMap { String($0) } ?? "") }
    }
}
