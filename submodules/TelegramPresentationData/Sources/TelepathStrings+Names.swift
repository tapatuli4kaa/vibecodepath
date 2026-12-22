import Foundation
import TelegramCore

// telepath: what stands in for a name made only of invisible characters.
extension TelepathStrings {
    public var unknownName: String { return self.text("unknown name", "неизвестное имя") }

    /// The @username or "unknown name" for a peer whose name draws nothing, nil for any other peer.
    public func fallbackName(for peer: EnginePeer) -> String? {
        guard peer.telepathNameIsFallback else {
            return nil
        }
        return telepathInvisibleNameFallback(username: peer.addressName, unknownName: self.unknownName)
    }
}
