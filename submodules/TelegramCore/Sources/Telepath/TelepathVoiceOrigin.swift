import Foundation

/// Vendor signatures are hints about an encoder, not proof of the sender's platform.
public enum TelepathVoiceOrigin: String, CaseIterable {
    case off = ""
    case android
    case desktop
    case macos
    case telegramX
    case webK
    case webA
    case unknown

    public var title: String {
        switch self {
        case .off: return "Off"
        case .android: return "Android"
        case .desktop: return "Telegram Desktop"
        case .macos: return "macOS native"
        case .telegramX: return "Telegram X"
        case .webK: return "Telegram Web K"
        case .webA: return "Telegram Web A"
        case .unknown: return "Unknown"
        }
    }

    public var vendor: String? {
        switch self {
        case .off: return nil
        case .android: return "libopus unknown-fixed"
        case .desktop: return "Lavf60.16.101"
        case .macos: return "libopus 1.3.1-fixed"
        case .telegramX: return "libopus unknown"
        case .webK: return "tweb"
        case .webA: return "telegram-web-a"
        case .unknown: return ""
        }
    }

    public static func title(vendor: String) -> String {
        if vendor == "libopus 1.5.1" {
            return "iPhone"
        }
        return self.allCases.first(where: { $0.vendor == vendor })?.title ?? "Unknown"
    }

    /// Reads bounded Ogg pages, reassembling continued packets rather than searching audio bytes.
    /// nil means missing, unsupported or incomplete headers; an empty string is a valid vendor.
    public static func readVendor(path: String) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { handle.closeFile() }
        return self.readVendor(data: handle.readData(ofLength: 256 * 1024))
    }

    public static func readVendor(data: Data) -> String? {
        let bytes = [UInt8](data.prefix(256 * 1024))
        var offset = 0
        var packet: [UInt8] = []
        var packetIndex = 0
        var serial: [UInt8]?
        while offset + 27 <= bytes.count {
            guard Array(bytes[offset ..< offset + 4]) == Array("OggS".utf8), bytes[offset + 4] == 0 else { return nil }
            let pageSerial = Array(bytes[offset + 14 ..< offset + 18])
            if let serial, serial != pageSerial { return nil }
            serial = pageSerial
            guard (bytes[offset + 5] & 1 != 0) == !packet.isEmpty else { return nil }
            let segmentCount = Int(bytes[offset + 26])
            let body = offset + 27 + segmentCount
            guard body <= bytes.count else { return nil }
            var cursor = body
            for segment in bytes[offset + 27 ..< body] {
                let length = Int(segment)
                guard cursor + length <= bytes.count else { return nil }
                packet.append(contentsOf: bytes[cursor ..< cursor + length])
                cursor += length
                if length < 255 {
                    if packetIndex == 0 {
                        guard packet.count >= 19, packet.starts(with: "OpusHead".utf8) else { return nil }
                    } else if packetIndex == 1 {
                        guard packet.count >= 16, packet.starts(with: "OpusTags".utf8) else { return nil }
                        let length = Int(UInt32(packet[8]) | UInt32(packet[9]) << 8 | UInt32(packet[10]) << 16 | UInt32(packet[11]) << 24)
                        guard length <= packet.count - 16 else { return nil }
                        return String(bytes: packet[12 ..< 12 + length], encoding: .utf8)
                    }
                    packetIndex += 1
                    packet.removeAll(keepingCapacity: true)
                }
            }
            offset = cursor
        }
        return nil
    }
}

extension TelepathVoiceOrigin {
    /// Updates the comment packet produced by our recorder/trimmer without touching Opus frames.
    /// These writers put OpusTags on a single page. Unsupported layouts are left intact.
    public static func replacingVendor(in data: Data, with vendor: String) -> Data {
        let bytes = [UInt8](data)
        var offset = 0
        while offset + 27 <= bytes.count {
            guard bytes[offset ..< offset + 4].elementsEqual("OggS".utf8), bytes[offset + 4] == 0 else { return data }
            let segmentCount = Int(bytes[offset + 26])
            let body = offset + 27 + segmentCount
            guard body <= bytes.count else { return data }
            let laces = Array(bytes[offset + 27 ..< body])
            let end = body + laces.reduce(0, { $0 + Int($1) })
            guard end <= bytes.count else { return data }
            if bytes[offset + 5] & 1 == 0, end - body >= 16, bytes[body ..< body + 8].elementsEqual("OpusTags".utf8), let lastSegment = laces.firstIndex(where: { $0 < 255 }) {
                let packetLength = laces[0 ... lastSegment].reduce(0, { $0 + Int($1) })
                let oldLength = Int(UInt32(bytes[body + 8]) | UInt32(bytes[body + 9]) << 8 | UInt32(bytes[body + 10]) << 16 | UInt32(bytes[body + 11]) << 24)
                guard packetLength >= 16, oldLength <= packetLength - 16 else { return data }
                let replacement = Array(vendor.utf8)
                guard replacement.count <= 1024 else { return data }
                var packet = Array("OpusTags".utf8)
                let length = UInt32(replacement.count)
                packet += (0 ..< 4).map { UInt8(truncatingIfNeeded: length >> ($0 * 8)) }
                packet += replacement
                // FFmpeg's trimming pass may also add ENCODER=Lavf... as a user comment.
                // Keep gain/other metadata, but do not leave a contradictory encoder marker.
                func readUInt32(_ index: Int) -> UInt32 {
                    return UInt32(bytes[index]) | UInt32(bytes[index + 1]) << 8 | UInt32(bytes[index + 2]) << 16 | UInt32(bytes[index + 3]) << 24
                }
                var cursor = body + 12 + oldLength
                let commentCount = Int(readUInt32(cursor))
                cursor += 4
                let packetEnd = body + packetLength
                guard commentCount <= (packetEnd - cursor) / 4 else { return data }
                var comments: [[UInt8]] = []
                for _ in 0 ..< commentCount {
                    guard cursor + 4 <= packetEnd else { return data }
                    let count = Int(readUInt32(cursor))
                    cursor += 4
                    guard count <= packetEnd - cursor else { return data }
                    let comment = Array(bytes[cursor ..< cursor + count])
                    cursor += count
                    if !String(decoding: comment, as: UTF8.self).uppercased().hasPrefix("ENCODER=") {
                        comments.append(comment)
                    }
                }
                packet += (0 ..< 4).map { UInt8(truncatingIfNeeded: UInt32(comments.count) >> ($0 * 8)) }
                for comment in comments {
                    packet += (0 ..< 4).map { UInt8(truncatingIfNeeded: UInt32(comment.count) >> ($0 * 8)) }
                    packet += comment
                }
                packet += bytes[cursor ..< packetEnd]
                let newLaces = Array(repeating: UInt8(255), count: packet.count / 255) + [UInt8(packet.count % 255)] + Array(laces.dropFirst(lastSegment + 1))
                guard newLaces.count <= 255 else { return data }
                var page = Array(bytes[offset ..< offset + 27])
                page[26] = UInt8(newLaces.count)
                for i in 22 ... 25 { page[i] = 0 }
                page += newLaces
                page += packet
                page += bytes[body + packetLength ..< end]
                var crc: UInt32 = 0
                for byte in page {
                    crc ^= UInt32(byte) << 24
                    for _ in 0 ..< 8 {
                        crc = (crc & 0x80000000 != 0) ? (crc << 1) ^ 0x04c11db7 : crc << 1
                    }
                }
                for i in 0 ..< 4 { page[22 + i] = UInt8(truncatingIfNeeded: crc >> (i * 8)) }
                var result = Data(bytes[..<offset])
                result.append(contentsOf: page)
                result.append(contentsOf: bytes[end...])
                return result
            }
            offset = end
        }
        return data
    }
}
