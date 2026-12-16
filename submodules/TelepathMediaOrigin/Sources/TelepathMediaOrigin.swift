import Foundation

// telepath: names the client whose jpeg encoder produced a file, from the first bytes of that file.
//
// these are not client stamps. they are ordinary jpeg header fields (the jfif density, the presence and length of an
// embedded icc profile, the start of the quantisation tables) that happen to differ between encoders. a match names
// the encoder that wrote the file and nothing more: a hint about the sending client, which anyone can forge.
public struct TelepathMediaOriginSignature {
    public let prefix: [UInt8]
    /// nil for the entry that is recognised but identifies nobody (see `signatures`).
    public let client: String?

    public init(prefix: [UInt8], client: String?) {
        self.prefix = prefix
        self.client = client
    }
}

public enum TelepathMediaOrigin {
    /// bytes needed to decide the encoder signatures, whose longest entries run to 46 bytes.
    public static let requiredPrefixLength = 64

    /// bounded header read for comments as well as encoder signatures.
    public static let requiredCommentPrefixLength = 4096

    /// the longest comment shown, in utf-8 bytes.
    public static let maximumCommentLength = 60

    /// no entry is a prefix of another (the tests pin it), so a file matches at most one entry and the lookup needs
    /// neither an order nor a longest-match rule. several entries share the label "Desktop" on purpose.
    ///
    /// one entry has no label: `units 1, 72 dpi, no icc` is the plainest jfif header there is, written by desktop
    /// linux, by unigram and by unrelated encoders (android's video-cover path among them). it matches and identifies
    /// nobody.
    public static let signatures: [TelepathMediaOriginSignature] = [
        signature("FFD8FFE000104A46494600010100000100010000FFDB004300090607", "iOS"),
        signature("FFD8FFE000104A46494600010101004800480000FFE201D84943435F50524F46494C45", "Android"),
        signature("FFD8FFE000104A464946000101010078", "Desktop"),
        signature("FFD8FFE000104A464946000101010060", "Desktop"),
        signature("FFD8FFE000104A46494600010101004800480000FFE201DB", "Desktop"),
        signature("FFD8FFE000104A46494600010101004800480000FFDB00", nil),
        signature("FFD8FFE000104A46494600010101004800480000FFE202284943435F50524F46494C450001010000021800000000", "Android, old"),
        signature("FFD8FFE000104A4649460001010101", "Desktop"),
        signature("FFD8FFE000104A46494600010101009000900000FFE201DB", "Desktop"),
        signature("FFD8FFE000104A46494600010100000100010000FFDB004300090606", "macOS"),
        signature("FFD8FFE000104A46494600010100000100010000FFDB004300080606", "macOS, 2"),
        signature("FFD8FFE000104A46494600010101009000900000FFDB004300", "macOS, 3"),
        signature("FFD8FFE000104A46494600010101004800480000FFE201F04943435F50524F46494C45", "Desktop"),
        signature("FFD8FFE000104A46494600010101004800480000FFE202284943435F50524F46494C45000101000002186170706C", "iOS, Share menu"),
        signature("FFD8FFE000104A46494600010101004800480000FFE202184943435F50524F46494C45", "Android, 2"),
        signature("FFD8FFE000104A46494600010101004800480000FFE202404943435F50524F46494C45", "Android, 3"),
        signature("FFD8FFE000104A46494600010100004800480000FFC000110801", "iOS, 2")
    ]

    public enum Match {
        /// the prefix matched an entry that names a client.
        case client(String)
        /// enough bytes were read and none matched (or the entry that identifies nobody did).
        case unrecognized
        /// not enough bytes, or not a jpeg at all: no claim is made.
        case undetermined
    }

    public static func match(prefix data: Data) -> Match {
        let bytes = [UInt8](data)
        guard bytes.count >= 2, bytes[0] == 0xFF, bytes[1] == 0xD8 else {
            return .undetermined
        }
        for signature in self.signatures where bytes.count >= signature.prefix.count {
            if Array(bytes[0 ..< signature.prefix.count]) == signature.prefix {
                guard let client = signature.client else {
                    return .unrecognized
                }
                return .client(client)
            }
        }
        if bytes.count < self.requiredPrefixLength {
            return .undetermined
        }
        return .unrecognized
    }

    /// the density an older custom-text mode wrote; kept so the tests can pin that it matches no entry.
    public static let customMarkerDensity: UInt16 = 200
    public static let customMarkerDensityUnit: UInt8 = 1

    /// a complete, printable utf-8 jpeg comment (a plain com segment) from the file's header, if there is one. never
    /// returns a partial comment and never scans entropy-coded image data.
    public static func comment(prefix data: Data) -> String? {
        let bytes = Array(data.prefix(self.requiredCommentPrefixLength))
        guard bytes.count >= 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else {
            return nil
        }
        var index = 2
        while index < bytes.count {
            guard bytes[index] == 0xFF else {
                return nil
            }
            // jpeg permits repeated 0xff fill bytes before a marker code.
            while index < bytes.count && bytes[index] == 0xFF {
                index += 1
            }
            guard index < bytes.count else {
                return nil
            }
            let marker = bytes[index]
            index += 1
            // scan and image boundaries and standalone markers have no segment length to walk.
            guard marker != 0x00, marker != 0x01, !(0xD0 ... 0xDA).contains(marker), index + 2 <= bytes.count else {
                return nil
            }
            let length = Int(bytes[index]) << 8 | Int(bytes[index + 1])
            guard length >= 2, length <= bytes.count - index else {
                return nil
            }
            let end = index + length
            if marker == 0xFE {
                let start = index + 2
                guard start < end, end - start <= self.maximumCommentLength,
                    let text = String(bytes: bytes[start ..< end], encoding: .utf8),
                    !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
                    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return nil
                }
                return text
            }
            index = end
        }
        return nil
    }

    private static func signature(_ hex: String, _ client: String?) -> TelepathMediaOriginSignature {
        // the force-unwrap is deliberate: the table is a constant in this file, and a typo in it should stop the
        // tests at once rather than become a signature that silently never matches.
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            bytes.append(UInt8(hex[index ..< next], radix: 16)!)
            index = next
        }
        return TelepathMediaOriginSignature(prefix: bytes, client: client)
    }
}

// telepath: what to write into an outgoing jpeg's header so that a reader of the table above names a given client.
// it lives beside the signatures because the two are views of one fact; `expectedPrefix` lets the tests feed the
// header these parameters imply back through `match`.
public struct TelepathMediaOriginTarget {
    public let id: String
    public let client: String
    public let densityUnit: UInt8
    public let xDensity: UInt16
    public let yDensity: UInt16
    /// the profile itself, without the segment header the encoder wraps around it.
    public let iccProfile: [UInt8]?

    public init(id: String, client: String, densityUnit: UInt8, xDensity: UInt16, yDensity: UInt16, iccProfile: [UInt8]?) {
        self.id = id
        self.client = client
        self.densityUnit = densityUnit
        self.xDensity = xDensity
        self.yDensity = yDensity
        self.iccProfile = iccProfile
    }

    /// the body of the app2 segment: the identifier, the two chunk counters and the profile. the declared segment
    /// length is then the profile's size plus sixteen, which is what the table's icc entries encode.
    public var iccSegmentBody: [UInt8]? {
        guard let iccProfile = self.iccProfile else {
            return nil
        }
        var bytes = Array("ICC_PROFILE".utf8)
        bytes.append(0x00)
        bytes.append(contentsOf: [0x01, 0x01])
        bytes.append(contentsOf: iccProfile)
        return bytes
    }

    /// the header these parameters produce, as far as the table ever looks.
    public var expectedPrefix: [UInt8] {
        var bytes: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]
        bytes.append(contentsOf: Array("JFIF".utf8))
        bytes.append(0x00)
        bytes.append(contentsOf: [0x01, 0x01, self.densityUnit])
        bytes.append(contentsOf: [UInt8(self.xDensity >> 8), UInt8(self.xDensity & 0xFF)])
        bytes.append(contentsOf: [UInt8(self.yDensity >> 8), UInt8(self.yDensity & 0xFF)])
        bytes.append(contentsOf: [0x00, 0x00])
        if let body = self.iccSegmentBody {
            let segmentLength = body.count + 2
            bytes.append(contentsOf: [0xFF, 0xE2, UInt8(segmentLength >> 8), UInt8(segmentLength & 0xFF)])
            bytes.append(contentsOf: Array("ICC_PROFILE".utf8))
        } else {
            // with no profile the next marker is the quantisation table, whose length the encoder writes as 0x0043.
            bytes.append(contentsOf: [0xFF, 0xDB, 0x00])
        }
        return bytes
    }
}

public extension TelepathMediaOrigin {
    /// the id of the "unknown" choice: a fresh random jfif density for every jpeg, matching no entry.
    static let unknownTargetId = "unknown"

    /// only targets reachable with encoder settings and an embedded profile. macos is absent: its rows reach into the
    /// quantisation tables, which would need another encoder's tables, and a half-matching target would lie.
    static var targets: [TelepathMediaOriginTarget] {
        var result: [TelepathMediaOriginTarget] = [
            // 120 dpi rather than 72: at 72 with no profile this is the entry that identifies nobody.
            TelepathMediaOriginTarget(id: "desktop", client: "Desktop", densityUnit: 1, xDensity: 120, yDensity: 120, iccProfile: nil)
        ]
        if let androidProfile = TelepathMediaOriginProfiles.android {
            result.append(TelepathMediaOriginTarget(id: "android", client: "Android", densityUnit: 1, xDensity: 72, yDensity: 72, iccProfile: androidProfile))
        }
        return result
    }

    static func target(id: String) -> TelepathMediaOriginTarget? {
        return self.targets.first(where: { $0.id == id })
    }

    /// the choices of messages ▸ spoof media origin, in order: off (id ""), every target, unknown. the caller passes
    /// the localized words for off and unknown.
    static func pickerOptions(offTitle: String, unknownTitle: String) -> [(id: String, title: String)] {
        var result: [(id: String, title: String)] = [(id: "", title: offTitle)]
        for target in self.targets {
            result.append((id: target.id, title: target.client))
        }
        result.append((id: self.unknownTargetId, title: unknownTitle))
        return result
    }

    /// the label of messages ▸ spoof media origin for a stored id: the target's client, unknown, or off (also for an
    /// id that names no available target, which the encoder treats as off).
    static func pickerLabel(targetId: String, offTitle: String, unknownTitle: String) -> String {
        if targetId == self.unknownTargetId {
            return unknownTitle
        }
        if let target = self.target(id: targetId) {
            return target.client
        }
        return offTitle
    }
}
