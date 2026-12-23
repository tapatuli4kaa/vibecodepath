import Foundation

/// Telepath: whether push tokens belong to apple's sandbox. Upstream tells it by the build configuration (debug is
/// sandbox, release is production), but telepath is signed again on the user's side, so the profile it was signed with
/// decides. Anything but a production profile is sandbox: sideloading uses development certificates.
let telepathPushTokensAreSandbox: Bool = {
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url) else {
        return true
    }
    // The profile is a signed container with the property list inside as plain text.
    guard let key = data.range(of: Data("<key>aps-environment</key>".utf8)) else {
        return true
    }
    guard let valueEnd = data.range(of: Data("</string>".utf8), options: [], in: key.upperBound ..< data.endIndex) else {
        return true
    }
    return data.range(of: Data("production".utf8), options: [], in: key.upperBound ..< valueEnd.lowerBound) == nil
}()
