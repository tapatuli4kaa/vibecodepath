import Foundation

/// Which client's muxer wrote a round video, read from the MP4 container's own fields.
///
/// Like `TelepathVoiceOrigin`, these are fields of an ordinary file, not a stamp the server vouches
/// for: they name the muxer that wrote the file, and anyone can write any of them deliberately. A
/// round video is sent as recorded, so what the official clients' recorders write is what arrives:
///
/// - **iOS** (`VideoMessageCameraScreen` / the legacy recorder) and **macOS** write through
///   `AVAssetWriter`. Measured with `AVAssetWriter(fileType: .mp4)`: `ftyp` `mp42`, handler names
///   `Core Media Video` / `Core Media Audio`, no encoder tag. The two platforms cannot be told apart.
/// - **Android** writes through `MP4Builder` (DrKLO/Telegram `video/MP4Builder.java`): `ftyp` `isom`
///   with `isom iso2 avc1 mp41`, handler names `VideoHandle` / `SoundHandle`, no encoder tag.
/// - **Telegram Desktop** writes through FFmpeg's `mp4` muxer (tdesktop
///   `ui/controls/round_video_recorder.cpp`): handler names `VideoHandler` / `SoundHandler` and
///   `©too` = `Lavf<version>` (`libavformat/movenc.c`). Its `ftyp` is the same as Android's, so the
///   handler names are what separate the two. A bot that runs FFmpeg reads the same.
///
/// Nothing is searched for in the media data: only the box tree is walked, so the answer cannot come
/// from a byte pattern that happens to occur inside compressed video.
public struct TelepathMP4Fingerprint: Equatable {
    public var majorBrand: String?
    public var compatibleBrands: [String] = []
    /// Handler name of each track's `mdia/hdlr`, keyed by its handler type (`vide`, `soun`, …).
    public var handlerNames: [String: String] = [:]
    /// `©too` from `moov/udta/meta/ilst` (MP4 style) or `moov/udta` (QuickTime style).
    public var encodingTool: String?

    public init() {
    }
}

public enum TelepathRoundVideoOrigin: Equatable {
    case apple
    case android
    case desktop(tool: String)
    case unrecognized

    /// English title, translated by the caller.
    public var title: String {
        switch self {
        case .apple: return "iPhone / macOS"
        case .android: return "Android"
        case .desktop: return "Telegram Desktop"
        case .unrecognized: return "Unknown"
        }
    }

    public static func classify(_ fingerprint: TelepathMP4Fingerprint) -> TelepathRoundVideoOrigin {
        let video = fingerprint.handlerNames["vide"]
        if let tool = fingerprint.encodingTool, tool.hasPrefix("Lavf") {
            return .desktop(tool: tool)
        }
        if video == "Core Media Video" {
            return .apple
        }
        if video == "VideoHandle", fingerprint.majorBrand == "isom", fingerprint.encodingTool == nil {
            return .android
        }
        return .unrecognized
    }

    /// Largest `moov` read into memory. A one-minute round's sample tables come to tens of kilobytes;
    /// anything this large is not a recorder's file and is not worth reading.
    static let maximumMovieBoxSize = 8 * 1024 * 1024
    /// Top-level boxes walked before giving up (a round has three or four).
    static let maximumTopLevelBoxes = 64

    /// nil when the file is unreadable, is not an MP4, or has no complete `moov`.
    public static func readFingerprint(path: String) -> TelepathMP4Fingerprint? {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            return nil
        }
        defer { handle.closeFile() }
        let fileSize = handle.seekToEndOfFile()
        return self.readFingerprint(size: fileSize, read: { offset, length in
            handle.seek(toFileOffset: offset)
            return handle.readData(ofLength: length)
        })
    }

    public static func readFingerprint(data: Data) -> TelepathMP4Fingerprint? {
        return self.readFingerprint(size: UInt64(data.count), read: { offset, length in
            let start = Int(offset)
            guard start <= data.count else {
                return Data()
            }
            return data.subdata(in: start ..< min(data.count, start + length))
        })
    }

    private static func readFingerprint(size fileSize: UInt64, read: (UInt64, Int) -> Data) -> TelepathMP4Fingerprint? {
        var fingerprint = TelepathMP4Fingerprint()
        var sawFileType = false
        var offset: UInt64 = 0
        var count = 0
        while offset + 8 <= fileSize && count < self.maximumTopLevelBoxes {
            count += 1
            let header = [UInt8](read(offset, 16))
            guard let (type, headerLength, boxSize) = self.boxHeader(header, at: 0, available: fileSize - offset) else {
                return nil
            }
            // The first box of an MP4 is its file type; anything else is not one.
            if count == 1 && type != "ftyp" {
                return nil
            }
            let bodyLength = boxSize - UInt64(headerLength)
            if type == "ftyp" {
                guard bodyLength >= 8, bodyLength <= 1024 else {
                    return nil
                }
                let body = [UInt8](read(offset + UInt64(headerLength), Int(bodyLength)))
                guard body.count == Int(bodyLength) else {
                    return nil
                }
                fingerprint.majorBrand = self.fourCC(body, 0)
                fingerprint.compatibleBrands = stride(from: 8, to: body.count - 3, by: 4).map { self.fourCC(body, $0) }
                sawFileType = true
            } else if type == "moov" {
                guard sawFileType, bodyLength <= UInt64(self.maximumMovieBoxSize) else {
                    return nil
                }
                let body = [UInt8](read(offset + UInt64(headerLength), Int(bodyLength)))
                guard body.count == Int(bodyLength) else {
                    return nil
                }
                self.walkMovie(body, 0 ..< body.count, into: &fingerprint)
                return fingerprint
            }
            offset += boxSize
        }
        return nil
    }

    /// (type, header length, total size) of the box at `index`, or nil if it is malformed or overruns
    /// `available` bytes.
    private static func boxHeader(_ bytes: [UInt8], at index: Int, available: UInt64) -> (String, Int, UInt64)? {
        guard index + 8 <= bytes.count else {
            return nil
        }
        var size = UInt64(self.uint32(bytes, index))
        let type = self.fourCC(bytes, index + 4)
        var headerLength = 8
        if size == 1 {
            guard index + 16 <= bytes.count else {
                return nil
            }
            size = UInt64(self.uint32(bytes, index + 8)) << 32 | UInt64(self.uint32(bytes, index + 12))
            headerLength = 16
        } else if size == 0 {
            // Extends to the end of the enclosing space.
            size = available
        }
        guard size >= UInt64(headerLength), size <= available else {
            return nil
        }
        return (type, headerLength, size)
    }

    private static func children(_ bytes: [UInt8], _ range: Range<Int>, _ body: (String, Range<Int>) -> Void) {
        var index = range.lowerBound
        while index + 8 <= range.upperBound {
            guard let (type, headerLength, size) = self.boxHeader(bytes, at: index, available: UInt64(range.upperBound - index)) else {
                return
            }
            let end = index + Int(size)
            body(type, index + headerLength ..< end)
            index = end
        }
    }

    private static func walkMovie(_ bytes: [UInt8], _ range: Range<Int>, into fingerprint: inout TelepathMP4Fingerprint) {
        self.children(bytes, range) { type, body in
            switch type {
            case "trak":
                self.children(bytes, body) { type, body in
                    guard type == "mdia" else { return }
                    self.children(bytes, body) { type, body in
                        guard type == "hdlr", let (handlerType, name) = self.handler(bytes, body) else { return }
                        if fingerprint.handlerNames[handlerType] == nil {
                            fingerprint.handlerNames[handlerType] = name
                        }
                    }
                }
            case "udta":
                self.children(bytes, body) { type, body in
                    if type == "meta" {
                        self.walkMetadata(bytes, body, into: &fingerprint)
                    } else if type == "\u{A9}too", fingerprint.encodingTool == nil, body.count >= 4 {
                        // QuickTime user data: 16-bit length, 16-bit language, then the text.
                        let length = Int(bytes[body.lowerBound]) << 8 | Int(bytes[body.lowerBound + 1])
                        let start = body.lowerBound + 4
                        if length <= body.upperBound - start {
                            fingerprint.encodingTool = self.text(bytes, start ..< start + length)
                        }
                    }
                }
            default:
                break
            }
        }
    }

    private static func walkMetadata(_ bytes: [UInt8], _ range: Range<Int>, into fingerprint: inout TelepathMP4Fingerprint) {
        // An ISO `meta` is a full box (four bytes of version and flags before its children); a
        // QuickTime one is not. Its first child is always `hdlr`, which tells the two apart.
        var start = range.lowerBound
        if range.count >= 12, self.fourCC(bytes, start + 4) != "hdlr" {
            start += 4
        }
        self.children(bytes, start ..< range.upperBound) { type, body in
            guard type == "ilst" else { return }
            self.children(bytes, body) { type, body in
                guard type == "\u{A9}too" else { return }
                self.children(bytes, body) { type, body in
                    // `data`: four bytes of type indicator and four of locale, then the value.
                    guard type == "data", body.count >= 8, fingerprint.encodingTool == nil else { return }
                    fingerprint.encodingTool = self.text(bytes, body.lowerBound + 8 ..< body.upperBound)
                }
            }
        }
    }

    /// `hdlr`: version and flags (4), pre_defined (4), handler type (4), reserved (12), name.
    private static func handler(_ bytes: [UInt8], _ range: Range<Int>) -> (String, String)? {
        guard range.count >= 24 else {
            return nil
        }
        let type = self.fourCC(bytes, range.lowerBound + 8)
        var nameRange = range.lowerBound + 24 ..< range.upperBound
        // QuickTime writers store a Pascal string here instead of a C string.
        if let first = nameRange.first, Int(bytes[first]) == nameRange.count - 1, nameRange.count > 1 {
            nameRange = nameRange.lowerBound + 1 ..< nameRange.upperBound
        }
        return (type, self.text(bytes, nameRange) ?? "")
    }

    private static func text(_ bytes: [UInt8], _ range: Range<Int>) -> String? {
        var slice = bytes[range]
        while let last = slice.last, last == 0 {
            slice = slice.dropLast()
        }
        guard slice.count <= 256 else {
            return nil
        }
        return String(bytes: slice, encoding: .utf8)
    }

    private static func uint32(_ bytes: [UInt8], _ index: Int) -> UInt32 {
        return UInt32(bytes[index]) << 24 | UInt32(bytes[index + 1]) << 16 | UInt32(bytes[index + 2]) << 8 | UInt32(bytes[index + 3])
    }

    private static func fourCC(_ bytes: [UInt8], _ index: Int) -> String {
        // Latin-1, so the 0xA9 of `©too` reads as "©".
        return String(bytes: bytes[index ..< index + 4], encoding: .isoLatin1) ?? ""
    }
}
