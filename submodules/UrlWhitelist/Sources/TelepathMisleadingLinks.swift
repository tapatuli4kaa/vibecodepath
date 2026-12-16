import Foundation

// telepath: disguised links ("warn about disguised links", telepath ▸ messages): a formatted link whose visible text is
// itself an address other than the one it opens. text formatting draws such a link in red and records it
// (`telepathNoteMisleadingLink`); opening the address looks it up (`telepathMisleadingLinkText`) and asks first.

/// every character that may appear in a URL, unencoded (as `UrlWhitelist.swift`'s own private set).
private let telepathUrlCharacters = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~:/?#[]@!$&'()*+,;=%")

private func telepathComparableLinkHost(_ host: String) -> String {
    var host = (host.removingPercentEncoding ?? host).lowercased()
    while host.hasSuffix(".") {
        host.removeLast()
    }
    if host.hasPrefix("www.") {
        host.removeFirst(4)
    }
    return host
}

/// the host a link's visible text names, or nil when the text does not read as a web address. only text that is a
/// single address counts ("example.org", "https://example.org/path"); a phrase, an e-mail address or a bare word never
/// names a host.
private func telepathLinkTextHost(_ text: String) -> String? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty || text.contains(where: { $0.isWhitespace }) || text.contains("@") || !text.contains(".") {
        return nil
    }
    let lowercased = text.lowercased()
    let candidate: String
    if lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://") {
        candidate = text
    } else if text.contains("://") {
        return nil
    } else {
        candidate = "https://" + text
    }
    var parsed = URL(string: candidate)
    if parsed == nil, let encoded = candidate.addingPercentEncoding(withAllowedCharacters: telepathUrlCharacters) {
        parsed = URL(string: encoded)
    }
    guard let host = parsed?.host, !host.isEmpty else {
        return nil
    }
    let labels = telepathComparableLinkHost(host).split(separator: ".")
    guard labels.count >= 2, let tld = labels.last, tld.count >= 2, !tld.allSatisfy({ $0.isNumber }) else {
        return nil
    }
    return host
}

/// the whole text when it is a single address in a scheme other than http(s) ("tg://resolve?domain=x"). such text
/// names its destination exactly, host or not, so only the same address matches it. nil for anything else.
private func telepathLinkTextSchemeAddress(_ text: String) -> String? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty || text.contains(where: { $0.isWhitespace }) {
        return nil
    }
    guard let separator = text.range(of: "://"), separator.upperBound < text.endIndex else {
        return nil
    }
    let scheme = text[text.startIndex ..< separator.lowerBound]
    guard let first = scheme.unicodeScalars.first, CharacterSet.letters.contains(first), scheme.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "+-.".unicodeScalars.contains($0) }) else {
        return nil
    }
    let lowercasedScheme = scheme.lowercased()
    if lowercasedScheme == "http" || lowercasedScheme == "https" {
        return nil
    }
    return text
}

/// an address as compared with a scheme-address link text: percent-decoded, case-folded, without a trailing slash.
private func telepathComparableSchemeAddress(_ address: String) -> String {
    var address = (address.removingPercentEncoding ?? address).lowercased()
    while address.hasSuffix("/") {
        address.removeLast()
    }
    return address
}

/// where a formatted link really goes, when its visible text is itself an address on another host: text
/// "https://example.org" formatted as a link to another site reads as one site and opens another. text that is an
/// address in another scheme is held to the whole address. returns the address the link opens (as the opener parses
/// it), nil when the text names no host or names the one the link opens.
public func telepathMisleadingLinkDestination(text: String, url: String) -> String? {
    let trimmedUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
    if let textAddress = telepathLinkTextSchemeAddress(text) {
        if telepathComparableSchemeAddress(textAddress) == telepathComparableSchemeAddress(trimmedUrl) {
            return nil
        }
        if let destination = canonicalExternalUrl(from: trimmedUrl) {
            return urlRemovingLoginPart(destination).absoluteString
        }
        return trimmedUrl
    }
    guard let textHost = telepathLinkTextHost(text) else {
        return nil
    }
    let lowercasedUrl = trimmedUrl.lowercased()
    if lowercasedUrl.hasPrefix("mailto:") || lowercasedUrl.hasPrefix("tel:") {
        return trimmedUrl
    }
    let destination = canonicalExternalUrl(from: trimmedUrl)
    let destinationHost = destination.map { urlRemovingLoginPart($0) }?.host
    if let destinationHost, telepathComparableLinkHost(destinationHost) == telepathComparableLinkHost(textHost), externalUrlWithLoginPart(trimmedUrl) == nil {
        return nil
    }
    if let destination {
        return urlRemovingLoginPart(destination).absoluteString
    }
    return trimmedUrl
}

/// disguised links seen in message text, by the address they open, with the text that disguised them. bounded: the
/// oldest entries go first, and a link scrolled back into view is recorded again.
private final class TelepathMisleadingLinks: @unchecked Sendable {
    private static let limit = 256

    private let lock = NSLock()
    private var textByUrl: [String: String] = [:]
    private var order: [String] = []

    func note(url: String, text: String) {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        if self.textByUrl.updateValue(text, forKey: url) == nil {
            self.order.append(url)
            if self.order.count > TelepathMisleadingLinks.limit {
                self.textByUrl.removeValue(forKey: self.order.removeFirst())
            }
        }
    }

    func text(url: String) -> String? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.textByUrl[url]
    }
}

private let telepathMisleadingLinks = TelepathMisleadingLinks()

/// records that `url` was shown behind `text`, an address on another host (see `telepathMisleadingLinkDestination`).
public func telepathNoteMisleadingLink(url: String, text: String) {
    telepathMisleadingLinks.note(url: url, text: text)
}

/// the text a disguised link to `url` was shown with, if one has been recorded.
public func telepathMisleadingLinkText(for url: String) -> String? {
    return telepathMisleadingLinks.text(url: url)
}
