import Foundation

/// "Spoof round video origin": which client an outgoing round video should look recorded by.
///
/// Two things name the recorder of a round video, and both are changed together:
///
/// - the MP4 **container fields** `TelepathRoundVideoOrigin` reads (ftyp brands, handler names,
///   `©too`). Those are patched in place in the recorded file (`patchContainer`) where the camera
///   hands over its unedited recording, so the box tree keeps its sizes and no sample offset moves;
/// - the document's **file name** attribute (the exteraGram-style heuristic): the official iOS
///   client sends `video.mp4`, Telegram Desktop `round_<…>.mp4`, and Android sends none at all. The
///   camera names the file this way only when it patched the container, so the two never disagree:
///   a recording that is re-exported (trimmed, or recorded in several takes) goes out unspoofed.
public enum TelepathRoundVideoSpoof: String, CaseIterable {
    case off = ""
    case iphone
    case android
    case desktop

    public static var current: TelepathRoundVideoSpoof {
        return TelepathRoundVideoSpoof(rawValue: TelepathFlags.roundVideoOriginTargetId) ?? .off
    }

    /// English title, translated by the caller.
    public var title: String {
        switch self {
        case .off: return "Off"
        case .iphone: return "iPhone / macOS"
        case .android: return "Android"
        case .desktop: return "Telegram Desktop"
        }
    }

    /// The file name attribute to send, nil to send none. Only meaningful when not `.off`.
    public func fileName(date: Date = Date()) -> String? {
        switch self {
        case .off, .iphone:
            return "video.mp4"
        case .android:
            return nil
        case .desktop:
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            return "round_\(formatter.string(from: date)).mp4"
        }
    }

    private var majorBrand: String {
        switch self {
        case .off, .iphone: return "mp42"
        case .android, .desktop: return "isom"
        }
    }

    private var compatibleBrands: [String] {
        switch self {
        case .off, .iphone: return ["isom", "mp42"]
        case .android, .desktop: return ["isom", "iso2", "avc1", "mp41"]
        }
    }

    private func handlerName(type: String) -> String? {
        switch (self, type) {
        case (.iphone, "vide"): return "Core Media Video"
        case (.iphone, "soun"): return "Core Media Audio"
        case (.android, "vide"): return "VideoHandle"
        case (.android, "soun"): return "SoundHandle"
        case (.desktop, "vide"): return "VideoHandler"
        case (.desktop, "soun"): return "SoundHandler"
        default: return nil
        }
    }

    /// Rewrites the container fields of a recorded MP4 to this target's. Every change keeps each
    /// box's size: brands are four bytes; a handler name is written into the slot the old one
    /// occupied and padded with NULs (a name too long for its slot is left alone). The one growth is
    /// Telegram Desktop's `©too`, added only when `moov` is the file's last box, so the sample
    /// offsets into `mdat` stay valid. Returns false (and leaves `data` untouched) for a file that is
    /// not a well-formed MP4.
    public func patchContainer(_ data: inout Data) -> Bool {
        if self == .off {
            return true
        }
        var bytes = [UInt8](data)
        var offset = 0
        var moovRange: (start: Int, header: Int, size: Int)?
        var sawFileType = false
        var count = 0
        while offset + 8 <= bytes.count && count < 64 {
            count += 1
            guard let (type, header, size) = Self.box(bytes, at: offset, end: bytes.count) else {
                return false
            }
            if count == 1 && type != "ftyp" {
                return false
            }
            if type == "ftyp" {
                let body = offset + header
                guard size - header >= 8 else {
                    return false
                }
                Self.writeFourCC(&bytes, body, self.majorBrand)
                let brands = self.compatibleBrands
                var index = 0
                for position in stride(from: body + 8, to: offset + size - 3, by: 4) {
                    Self.writeFourCC(&bytes, position, index < brands.count ? brands[index] : brands[brands.count - 1])
                    index += 1
                }
                sawFileType = true
            } else if type == "moov" {
                guard sawFileType else {
                    return false
                }
                moovRange = (offset, header, size)
            }
            offset += size
        }
        guard let moov = moovRange else {
            return false
        }
        var hasEncodingTool = false
        Self.children(bytes, moov.start + moov.header, moov.start + moov.size) { type, start, header, size in
            if type == "trak" {
                Self.children(bytes, start + header, start + size) { type, start, header, size in
                    guard type == "mdia" else { return }
                    Self.children(bytes, start + header, start + size) { type, start, header, size in
                        guard type == "hdlr", size - header >= 24 else { return }
                        let body = start + header
                        let handlerType = String(bytes: bytes[body + 8 ..< body + 12], encoding: .isoLatin1) ?? ""
                        guard let name = self.handlerName(type: handlerType) else { return }
                        let slot = body + 24 ..< start + size
                        let encoded = Array(name.utf8)
                        guard encoded.count + 1 <= slot.count else { return }
                        for position in slot {
                            let index = position - slot.lowerBound
                            bytes[position] = index < encoded.count ? encoded[index] : 0
                        }
                    }
                }
            } else if type == "udta" {
                hasEncodingTool = true
            }
        }
        if self == .desktop && !hasEncodingTool && moov.start + moov.size == bytes.count {
            // QuickTime-style user data: `udta` > `©too` with a 16-bit length, a 16-bit language and
            // the text — what `TelepathRoundVideoOrigin` reads as the encoding tool.
            let tool = Array("Lavf61.7.100".utf8)
            let tooSize = 8 + 4 + tool.count
            let udtaSize = 8 + tooSize
            var udta: [UInt8] = []
            udta += Self.uint32Bytes(UInt32(udtaSize)) + Array("udta".utf8)
            udta += Self.uint32Bytes(UInt32(tooSize)) + [0xA9] + Array("too".utf8)
            udta += [UInt8(tool.count >> 8), UInt8(tool.count & 0xff), 0x55, 0xC4]
            udta += tool
            guard moov.header == 8, let newSize = UInt32(exactly: moov.size + udtaSize) else {
                data = Data(bytes)
                return true
            }
            let sizeBytes = Self.uint32Bytes(newSize)
            for index in 0 ..< 4 {
                bytes[moov.start + index] = sizeBytes[index]
            }
            bytes += udta
        }
        data = Data(bytes)
        return true
    }

    private static func box(_ bytes: [UInt8], at index: Int, end: Int) -> (String, Int, Int)? {
        guard index + 8 <= end else {
            return nil
        }
        var size = Int(uint32(bytes, index))
        let type = String(bytes: bytes[index + 4 ..< index + 8], encoding: .isoLatin1) ?? ""
        var header = 8
        if size == 1 {
            guard index + 16 <= end else {
                return nil
            }
            size = Int(uint32(bytes, index + 8)) << 32 | Int(uint32(bytes, index + 12))
            header = 16
        } else if size == 0 {
            size = end - index
        }
        guard size >= header, index + size <= end else {
            return nil
        }
        return (type, header, size)
    }

    private static func children(_ bytes: [UInt8], _ start: Int, _ end: Int, _ body: (String, Int, Int, Int) -> Void) {
        var index = start
        while index + 8 <= end {
            guard let (type, header, size) = box(bytes, at: index, end: end) else {
                return
            }
            body(type, index, header, size)
            index += size
        }
    }

    private static func uint32(_ bytes: [UInt8], _ index: Int) -> UInt32 {
        return UInt32(bytes[index]) << 24 | UInt32(bytes[index + 1]) << 16 | UInt32(bytes[index + 2]) << 8 | UInt32(bytes[index + 3])
    }

    private static func uint32Bytes(_ value: UInt32) -> [UInt8] {
        return [UInt8(value >> 24), UInt8((value >> 16) & 0xff), UInt8((value >> 8) & 0xff), UInt8(value & 0xff)]
    }

    private static func writeFourCC(_ bytes: inout [UInt8], _ index: Int, _ value: String) {
        let encoded = Array(value.utf8)
        for i in 0 ..< 4 {
            bytes[index + i] = i < encoded.count ? encoded[i] : 0x20
        }
    }
}

public extension TelepathRoundVideoOrigin {
    /// The exteraGram heuristic from the document's file name: the official iOS client names its round
    /// videos `video.mp4`, Telegram Desktop `round_<…>.mp4`, and Android sends no name. nil for any
    /// other name. Weaker than the container (`classify(_:)`): a name is one attribute any client sets.
    static func classify(fileName: String?) -> TelepathRoundVideoOrigin? {
        guard let fileName, !fileName.isEmpty else {
            return .android
        }
        let lowercased = fileName.lowercased()
        if lowercased == "video.mp4" {
            return .apple
        }
        if lowercased.hasPrefix("round_") && lowercased.hasSuffix(".mp4") {
            return .desktop(tool: "")
        }
        return nil
    }
}
