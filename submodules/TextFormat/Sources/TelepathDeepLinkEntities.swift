import Foundation
import TelegramCore

// telepath: tp:// deep links (telepath's settings links). the server marks none of them and NSDataDetector is not
// relied on for a custom scheme, so the client finds them itself and makes each a `.Url` entity, tappable and
// long-pressable like any other link. tapping one goes through the ordinary url path: `resolveUrlImpl` hands a
// tp://settings link on as an external url, and `openCheckedExternalUrl` opens the setting.

private let telepathDeepLinkScheme = "tp://"

// characters a link never continues past: ascii only, and none of the brackets and quotes text wraps links in.
private let telepathDeepLinkAllowedSet: CharacterSet = {
    var set = CharacterSet(charactersIn: "a".unicodeScalars.first! ... "z".unicodeScalars.first!)
    set.insert(charactersIn: "A".unicodeScalars.first! ... "Z".unicodeScalars.first!)
    set.insert(charactersIn: "0".unicodeScalars.first! ... "9".unicodeScalars.first!)
    set.insert(charactersIn: "-._~:/?#@!$&*+,;=%")
    return set
}()

// punctuation that ends a sentence rather than the link.
private let telepathDeepLinkTrailingSet = CharacterSet(charactersIn: ".,;:!?")

// a scheme glued to a word ("stp://") is not a tp link.
private let telepathDeepLinkWordSet: CharacterSet = {
    var set = CharacterSet.alphanumerics
    set.insert("_")
    return set
}()

// only the links the client can open are linked: the shape `TelepathSettingsDeepLink.parse` (SettingsUI, which this
// module cannot import) accepts, host "settings" and a path of [a-z0-9-] segments, no query, fragment, user or port.
// an unknown page name inside that shape is still linked and opens nothing.
private func telepathDeepLinkBodyIsOpenable(_ body: String) -> Bool {
    let lowercased = body.lowercased()
    // a link to a published settings profile (`TelepathProfileSharing.parseLink`): its code and nothing after it.
    if lowercased.hasPrefix("profile/") {
        let code = lowercased.dropFirst("profile/".count)
        return code.count == 12 && code.allSatisfy { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") }
    }
    let host = "settings"
    guard lowercased.hasPrefix(host) else {
        return false
    }
    let path = lowercased.dropFirst(host.count)
    if !path.isEmpty && !path.hasPrefix("/") {
        return false
    }
    return path.allSatisfy { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "-" || $0 == "/" }
}

/// the utf-16 ranges of the openable tp:// links in `text` (tp://settings and its pages).
public func telepathDeepLinkRanges(_ text: String) -> [Range<Int>] {
    let nsText = text as NSString
    let length = nsText.length
    let schemeLength = (telepathDeepLinkScheme as NSString).length
    if length <= schemeLength {
        return []
    }
    var result: [Range<Int>] = []
    var searchLocation = 0
    while searchLocation < length {
        let found = nsText.range(of: telepathDeepLinkScheme, options: [.caseInsensitive], range: NSRange(location: searchLocation, length: length - searchLocation))
        if found.location == NSNotFound {
            break
        }
        let start = found.location
        let bodyStart = start + found.length

        var isWordStart = true
        if start > 0, let previous = UnicodeScalar(nsText.character(at: start - 1)), telepathDeepLinkWordSet.contains(previous) {
            isWordStart = false
        }

        var end = bodyStart
        while end < length {
            guard let scalar = UnicodeScalar(nsText.character(at: end)), telepathDeepLinkAllowedSet.contains(scalar) else {
                break
            }
            end += 1
        }
        while end > bodyStart {
            guard let scalar = UnicodeScalar(nsText.character(at: end - 1)), telepathDeepLinkTrailingSet.contains(scalar) else {
                break
            }
            end -= 1
        }

        if isWordStart && end > bodyStart && telepathDeepLinkBodyIsOpenable(nsText.substring(with: NSRange(location: bodyStart, length: end - bodyStart))) {
            result.append(start ..< end)
        }
        searchLocation = max(end, bodyStart)
    }
    return result
}

private func telepathDeepLinkEntityIsReplaceable(_ type: MessageTextEntityType) -> Bool {
    switch type {
    case .Url, .BotCommand, .Hashtag, .Mention, .PhoneNumber, .Email, .BankCard:
        return true
    default:
        return false
    }
}

private func telepathDeepLinkEntityIsFormatting(_ type: MessageTextEntityType) -> Bool {
    switch type {
    case .Bold, .Italic, .Underline, .Strikethrough, .Spoiler, .BlockQuote:
        return true
    default:
        return false
    }
}

/// adds a `.Url` entity for every tp:// link in `text`. the entities a detector read inside one (the "/settings" bot
/// command, a partial url) give way to it; a link the text already marks otherwise (a text url, code, a mention of a
/// user, custom emoji) stays as it is. returns whether `entities` changed.
public func telepathAddDeepLinkEntities(_ text: String, entities: inout [MessageTextEntity]) -> Bool {
    let ranges = telepathDeepLinkRanges(text)
    if ranges.isEmpty {
        return false
    }
    var changed = false
    for range in ranges {
        var blocked = false
        var replaced: [Int] = []
        for i in 0 ..< entities.count {
            let entity = entities[i]
            if !entity.range.overlaps(range) {
                continue
            }
            if telepathDeepLinkEntityIsFormatting(entity.type) {
                continue
            }
            if case .Url = entity.type, entity.range == range {
                blocked = true
                break
            }
            if telepathDeepLinkEntityIsReplaceable(entity.type) && entity.range.lowerBound >= range.lowerBound && entity.range.upperBound <= range.upperBound {
                replaced.append(i)
            } else {
                blocked = true
                break
            }
        }
        if blocked {
            continue
        }
        for i in replaced.reversed() {
            entities.remove(at: i)
        }
        entities.append(MessageTextEntity(range: range, type: .Url))
        changed = true
    }
    return changed
}
