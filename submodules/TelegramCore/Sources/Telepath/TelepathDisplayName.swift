import Foundation
import Postbox

// Telepath: the "fix invisible name" sanitizer. It lives in TelegramCore so every way of naming a peer
// (`EnginePeer.displayTitle` / `compactDisplayTitle` in LocalizedPeerData, `Peer.debugDisplayTitle` here, and
// plain-text signatures) applies one rule. Gated on `TelepathFlags.fixInvisibleName`.

// Characters that draw nothing but are not spaces, so they have no role in a display name and break CoreText layout
// when a name is made of them. These are the ones no category covers: fillers and blanks Unicode classes as letters or
// symbols. Format and control characters (bidi overrides, joiners, invisible operators, tag characters) are covered by
// `CharacterSet.controlCharacters` below, which is all of Cc and Cf.
//
// ZWNJ/ZWJ (0x200C/0x200D) are format characters and are kept: they matter in emoji sequences and several scripts.
// VARIATION SELECTOR-16 (0xFE0F) is kept as well: it is what makes an emoji an emoji.
private let telepathStrippedNameScalars: Set<UInt32> = [
    0x034F,                                     // COMBINING GRAPHEME JOINER
    0x115F, 0x1160,                             // HANGUL CHOSEONG / JUNGSEONG FILLER
    0x17B4, 0x17B5,                             // KHMER INHERENT VOWELS (invisible)
    0x180E,                                     // MONGOLIAN VOWEL SEPARATOR
    0x2028, 0x2029,                             // line / paragraph separators
    0x2800,                                     // BRAILLE PATTERN BLANK
    0x3164,                                     // HANGUL FILLER
    0xFFA0,                                     // HALFWIDTH HANGUL FILLER
    0xFE00, 0xFE01, 0xFE02, 0xFE03,             // variation selectors 1-15; 0xFE0F is kept
    0xFE04, 0xFE05, 0xFE06, 0xFE07,
    0xFE08, 0xFE09, 0xFE0A, 0xFE0B,
    0xFE0C, 0xFE0D, 0xFE0E
]

/// Scalars kept even though the rule below would drop them.
private let telepathPreservedNameScalars: Set<UInt32> = [
    0x200C,                                     // ZERO WIDTH NON-JOINER
    0x200D                                      // ZERO WIDTH JOINER
]

private func telepathIsStrippedNameScalar(_ scalar: Unicode.Scalar) -> Bool {
    // Latin and cyrillic letters, digits and punctuation: every name goes through here on each layout, and nothing in
    // these ranges is ever stripped (0xAD, the soft hyphen, is).
    switch scalar.value {
    case 0x20 ... 0x7E, 0xA0 ... 0xAC, 0xAE ... 0x02FF, 0x0400 ... 0x052F:
        return false
    default:
        break
    }
    if telepathPreservedNameScalars.contains(scalar.value) {
        return false
    }
    if telepathStrippedNameScalars.contains(scalar.value) {
        return true
    }
    // Reserved default-ignorable scalars (such as U+FFF4) are Cn, not Cc/Cf, but still draw nothing.
    if scalar.properties.generalCategory == .unassigned && scalar.properties.isDefaultIgnorableCodePoint {
        return true
    }
    // Categories Cc and Cf in one membership test.
    return CharacterSet.controlCharacters.contains(scalar)
}

/// The name without its invisible characters; unchanged while "fix invisible name" is off.
public func telepathSanitizedDisplayName(_ string: String) -> String {
    if !TelepathFlags.fixInvisibleName {
        return string
    }
    var needsSanitizing = false
    for scalar in string.unicodeScalars {
        if telepathIsStrippedNameScalar(scalar) {
            needsSanitizing = true
            break
        }
    }
    if !needsSanitizing {
        return string
    }
    var scalars = String.UnicodeScalarView()
    for scalar in string.unicodeScalars {
        if !telepathIsStrippedNameScalar(scalar) {
            scalars.append(scalar)
        }
    }
    return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
}

/// "unknown name" where the interface's strings are not at hand (`TelepathStrings.unknownName` elsewhere).
var telepathUnknownName: String {
    let isRussian: Bool
    switch TelepathFlags.menuLanguage {
    case .automatic:
        isRussian = Locale.preferredLanguages.first?.lowercased().hasPrefix("ru") ?? false
    case .english:
        isRussian = false
    case .russian:
        isRussian = true
    }
    return isRussian ? "неизвестное имя" : "unknown name"
}

/// For a peer whose name was made only of invisible characters (so it sanitizes to empty): the @username, else "unknown
/// name", so such a peer never shows blank or as a deleted account.
public func telepathInvisibleNameFallback(username: String?, unknownName: String? = nil) -> String {
    if let username = username, !username.isEmpty {
        return "@\(username)"
    }
    return unknownName ?? telepathUnknownName
}

public extension EnginePeer {
    /// The name consists only of invisible characters, so something else is shown in its place ("fix invisible name"):
    /// the places that draw names make it stand out.
    var telepathNameIsFallback: Bool {
        if !TelepathFlags.fixInvisibleName {
            return false
        }
        let rawName: String
        switch self {
        case let .user(user):
            rawName = (user.firstName ?? "") + (user.lastName ?? "")
        case let .legacyGroup(group):
            rawName = group.title
        case let .channel(channel):
            rawName = channel.title
        default:
            return false
        }
        return !rawName.isEmpty && telepathSanitizedDisplayName(rawName).isEmpty
    }
}

/// A group or channel title without its invisible characters; a title made only of them becomes the @username or
/// "unknown name". A title that was really empty stays empty.
public func telepathSanitizedTitleOrFallback(_ title: String, username: String?, unknownName: String? = nil) -> String {
    let sanitized = telepathSanitizedDisplayName(title)
    if !sanitized.isEmpty {
        return sanitized
    }
    if !title.isEmpty {
        return telepathInvisibleNameFallback(username: username, unknownName: unknownName)
    }
    return sanitized
}

/// A name that comes as plain text rather than a peer (a forward's hidden sender, a post's author signature, an
/// imported message's author): same rule as a title.
public func telepathSanitizedSignature(_ signature: String) -> String {
    return telepathSanitizedTitleOrFallback(signature, username: nil)
}

/// Whether `telepathSanitizedSignature` answers for this name with a stand-in, which is drawn so that it stands out.
public func telepathSignatureIsFallback(_ signature: String) -> Bool {
    return TelepathFlags.fixInvisibleName && !signature.isEmpty && telepathSanitizedDisplayName(signature).isEmpty
}

/// The display name of a raw Postbox peer, sanitized as `EnginePeer.displayTitle` is; `Peer.debugDisplayTitle` answers
/// with it while "fix invisible name" is on, so reply panels, reply quotes and notifications follow it too.
func telepathSanitizedPeerTitle(_ peer: Peer) -> String {
    switch peer {
    case let user as TelegramUser:
        let rawFirstName = user.firstName ?? ""
        let rawLastName = user.lastName ?? ""
        let firstName = telepathSanitizedDisplayName(rawFirstName)
        let lastName = telepathSanitizedDisplayName(rawLastName)
        if !firstName.isEmpty {
            if !lastName.isEmpty {
                return "\(firstName) \(lastName)"
            }
            return firstName
        } else if !lastName.isEmpty {
            return lastName
        } else if !rawFirstName.isEmpty || !rawLastName.isEmpty {
            return telepathInvisibleNameFallback(username: user.addressName)
        } else if let phone = user.phone, !phone.isEmpty {
            return phone
        } else {
            return ""
        }
    case let group as TelegramGroup:
        return telepathSanitizedTitleOrFallback(group.title, username: nil)
    case let channel as TelegramChannel:
        return telepathSanitizedTitleOrFallback(channel.title, username: channel.addressName)
    case let community as TelegramCommunity:
        return community.title
    default:
        return ""
    }
}
