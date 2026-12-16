import Foundation

// telepath: the media options of settings ▸ telepath ▸ messages, with their defaults.
extension TelepathFlags {
    /// the gallery's more menu of a photo or video ends with a row naming its datacenter and the client whose jpeg
    /// encoder wrote it (read from the file's header).
    public static var showMediaOrigin: Bool {
        get { return bool("showMediaOrigin", true) }
        set { setBool("showMediaOrigin", newValue) }
    }

    /// what outgoing jpegs claim about the client that wrote them: "" (off, the encoder's own header), a target id of
    /// `TelepathMediaOrigin.targets`, or `TelepathMediaOrigin.unknownTargetId` ("unknown", a random density). the
    /// encoder (ImageCompression) picks the value up on its next encode.
    public static var mediaOriginTargetId: String {
        get { return string("mediaOriginTargetId", "") }
        set { setString("mediaOriginTargetId", newValue) }
    }

    /// every photo and video send starts in hd; the picker's quality switch and its "send in sd" item still send one in
    /// sd. stored at "telepath.flags.sendMediaInHighQuality", which legacy components (objective-c) read directly. the
    /// setter also sets the pickers' remembered photo quality (TG_photoHighQuality_v0), which the legacy pickers and the
    /// camera read directly, so turning the option off does not leave hd remembered from it.
    public static var sendMediaInHighQuality: Bool {
        get { return bool("sendMediaInHighQuality", false) }
        set {
            setBool("sendMediaInHighQuality", newValue)
            UserDefaults.standard.set(newValue, forKey: "TG_photoHighQuality_v0")
        }
    }

    /// a downloaded video sent as a file (mp4, mov, m4v) opens in the app's gallery player, which a swipe closes, rather
    /// than in the system's viewer.
    public static var openVideoFilesInGallery: Bool {
        get { return bool("openVideoFilesInGallery", false) }
        set { setBool("openVideoFilesInGallery", newValue) }
    }
}
