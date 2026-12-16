import Foundation
import SwiftSignalKit

// Telepath: the options of the chat export and of editing a forward's text (telepath ▸ messages).
extension TelepathFlags {
    /// "export chat history" in a chat profile's ⋯ menu (and "export saved history" in saved messages): a whole
    /// chat, with the media picked in its sheet, into a zip of html and media kept under "exported chats".
    public static var chatExport: Bool {
        get { return bool("chatExport", false) }
        set { setBool("chatExport", newValue) }
    }

    /// "edit text" in the forward options menu: the forwarded message's text goes into the composer and is sent as a
    /// new message (with the original's media) in place of its forward.
    public static var editTextWhenForwarding: Bool {
        get { return bool("editTextWhenForwarding", true) }
        set { setBool("editTextWhenForwarding", newValue) }
    }
}
