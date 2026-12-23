import Foundation

/// Telepath: marks (in `userInfo`) a notification that stands in for a push with nothing to show: a read or a deleted
/// message, viewed stories. Dropping a push takes an entitlement apple grants to few apps, and without it the system
/// answers an empty content with the server's own text ("You have a new message"). So the notification extension hands
/// over an invisible one, and the extension and the app remove it from the notification center.
public let telepathHiddenNotificationKey = "telepath_hidden"
