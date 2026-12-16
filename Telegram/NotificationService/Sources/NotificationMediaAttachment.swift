import Foundation
import TelegramCore

/// The media a message's push notification attaches, drawn in the clear by the system.
///
/// `payloadMedia` is the server's `attachb64`, `message` the stored message once the poll has read it (nil when it
/// has not, e.g. the poll gave up). A photo or video does not say whether it was sent under a spoiler, its message does,
/// so a stored message that hides its media outside the bubble (a spoiler, a timer, paid media) attaches nothing, not
/// even the payload's media (bugs.telegram.org/c/37234). Without a stored message only the payload's media is known.
/// telepath: `revealsMediaSpoilers` ("disable spoilers for media") lets media hidden only by a spoiler through; a timer
/// or paid media still hides it.
func notificationMediaAttachment(payloadMedia: EngineRawMedia?, message: EngineRawMessage?, revealsMediaSpoilers: Bool = false) -> EngineRawMedia? {
    guard let message else {
        return payloadMedia
    }
    if message.hidesMediaInNotifications {
        // telepath: a spoiler alone does not hide the media while media spoilers are disabled.
        let isHiddenOnlyBySpoiler = !message.containsSecretMedia && !message.media.contains(where: { $0 is TelegramMediaPaidContent })
        if !(revealsMediaSpoilers && isHiddenOnlyBySpoiler) {
            return nil
        }
    }
    return payloadMedia ?? message.media.first
}
