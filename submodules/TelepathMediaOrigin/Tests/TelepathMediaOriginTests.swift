import XCTest
import TelepathMediaOrigin

final class TelepathMediaOriginTests: XCTestCase {
    func testNoSignatureIsAPrefixOfAnother() {
        // the lookup has no ordering and no longest-match rule, which is only correct while this
        // holds. the second spec edits this table, so it is pinned rather than assumed.
        // compared by index, not by label: several entries deliberately share the label "desktop",
        // and skipping equal labels would silently stop checking exactly those pairs.
        let signatures = TelepathMediaOrigin.signatures
        for outer in signatures.indices {
            for inner in signatures.indices where inner != outer {
                XCTAssertFalse(
                    signatures[inner].prefix.starts(with: signatures[outer].prefix),
                    "entry \(outer) (\(signatures[outer].client ?? "unlabelled")) is a prefix of entry \(inner) (\(signatures[inner].client ?? "unlabelled"))"
                )
            }
        }
    }

    func testRequiredPrefixLengthCoversEveryEntry() {
        let longest = TelepathMediaOrigin.signatures.map({ $0.prefix.count }).max() ?? 0
        XCTAssertLessThanOrEqual(longest, TelepathMediaOrigin.requiredPrefixLength)
    }

    func testEverySignatureMatchesItself() {
        for signature in TelepathMediaOrigin.signatures {
            var data = Data(signature.prefix)
            data.append(contentsOf: [UInt8](repeating: 0x00, count: TelepathMediaOrigin.requiredPrefixLength))
            let match = TelepathMediaOrigin.match(prefix: data)
            guard let expected = signature.client else {
                // the catch-all: recognised, identifies nobody, so it answers as if nothing matched.
                guard case .unrecognized = match else {
                    XCTFail("the unlabelled entry should identify nobody")
                    continue
                }
                continue
            }
            guard case let .client(client) = match else {
                XCTFail("\(expected) did not match itself")
                continue
            }
            XCTAssertEqual(client, expected)
        }
    }

    func testExactlyOneEntryIdentifiesNobody() {
        // if a second one ever appears, whoever adds it should have to think about this test rather
        // than quietly widening the set of files the app declines to identify.
        XCTAssertEqual(TelepathMediaOrigin.signatures.filter({ $0.client == nil }).count, 1)
    }

    func testTheNearestMissIsNotConfused() {
        // "android, old" and "ios, share menu" agree for 42 bytes and diverge at the 43rd, where the
        // second reads 6170706c — ascii "appl". this is the pair a careless matcher gets wrong.
        let shared = "FFD8FFE000104A46494600010101004800480000FFE202284943435F50524F46494C4500010100000218"
        for (tail, expected) in [("00000000", "Android, old"), ("6170706C", "iOS, Share menu")] {
            var data = Data(hexString: shared + tail)
            data.append(contentsOf: [UInt8](repeating: 0x00, count: TelepathMediaOrigin.requiredPrefixLength))
            guard case let .client(client) = TelepathMediaOrigin.match(prefix: data) else {
                XCTFail("\(expected) did not match")
                continue
            }
            XCTAssertEqual(client, expected)
        }
    }

    func testEveryTargetIsReadBackAsItsOwnClient() {
        // the reason the reader was built first: a wrong density, or a profile one byte off, fails
        // here rather than on a device.
        for target in TelepathMediaOrigin.targets {
            var data = Data(target.expectedPrefix)
            data.append(contentsOf: [UInt8](repeating: 0x00, count: TelepathMediaOrigin.requiredPrefixLength))
            guard case let .client(client) = TelepathMediaOrigin.match(prefix: data) else {
                XCTFail("target \(target.id) is not recognised by the table it is aimed at")
                continue
            }
            XCTAssertEqual(client, target.client)
        }
    }

    func testNoTargetLandsOnTheEntryThatIdentifiesNobody() {
        // aiming a target at the catch-all would give the picker a choice that reads back as unknown.
        for target in TelepathMediaOrigin.targets {
            var data = Data(target.expectedPrefix)
            data.append(contentsOf: [UInt8](repeating: 0x00, count: TelepathMediaOrigin.requiredPrefixLength))
            if case .unrecognized = TelepathMediaOrigin.match(prefix: data) {
                XCTFail("target \(target.id) lands on the entry that identifies nobody")
            }
        }
    }

    func testAnIccTargetDeclaresTheSegmentLengthItsTableRowExpects() {
        // the declared length is the profile's size plus sixteen. a target whose profile is the
        // wrong size produces a different prefix, which the test above would catch — this one says
        // why, so the failure names the cause rather than the symptom.
        for target in TelepathMediaOrigin.targets {
            guard let body = target.iccSegmentBody, let profile = target.iccProfile else {
                continue
            }
            XCTAssertEqual(body.count + 2, profile.count + 16, "target \(target.id)")
        }
    }

    func testTheCustomMarkerDensityMatchesNothing() {
        // the whole point of that density: it must not land on a table entry, or the marker mode
        // would still be reported as some other client. it is only correct relative to the rows.
        var bytes: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]
        bytes.append(contentsOf: Array("JFIF".utf8))
        bytes.append(0x00)
        bytes.append(contentsOf: [0x01, 0x01, TelepathMediaOrigin.customMarkerDensityUnit])
        let density = TelepathMediaOrigin.customMarkerDensity
        bytes.append(contentsOf: [UInt8(density >> 8), UInt8(density & 0xFF)])
        bytes.append(contentsOf: [UInt8(density >> 8), UInt8(density & 0xFF)])
        bytes.append(contentsOf: [0x00, 0x00, 0xFF, 0xDB, 0x00])
        var data = Data(bytes)
        data.append(contentsOf: [UInt8](repeating: 0x00, count: TelepathMediaOrigin.requiredPrefixLength))
        guard case .unrecognized = TelepathMediaOrigin.match(prefix: data) else {
            return XCTFail("the custom marker density is claimed by a table entry")
        }
    }

    func testACommentSegmentIsRead() {
        let marker = "telepath"
        var bytes: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]
        bytes.append(contentsOf: Array("JFIF".utf8))
        bytes.append(contentsOf: [0x00, 0x01, 0x01, 0x01, 0x00, 0xC8, 0x00, 0xC8, 0x00, 0x00])
        let text = Array(marker.utf8)
        bytes.append(contentsOf: [0xFF, 0xFE, UInt8((text.count + 2) >> 8), UInt8((text.count + 2) & 0xFF)])
        bytes.append(contentsOf: text)
        bytes.append(contentsOf: [0xFF, 0xDB, 0x00, 0x43])
        XCTAssertEqual(TelepathMediaOrigin.comment(prefix: Data(bytes)), marker)
    }

    func testHelloCustomMarkerIsCompatibleWithTheSenderFormat() {
        XCTAssertEqual(TelepathMediaOrigin.comment(prefix: commentJPEG("Hello")), "Hello")
    }

    func testReceiverReadCoversTheFullSenderLimitIncludingUnicode() {
        for text in [String(repeating: "a", count: 60), String(repeating: "🙂", count: 15)] {
            let prefix = Data(commentJPEG(text).prefix(TelepathMediaOrigin.requiredCommentPrefixLength))
            XCTAssertEqual(TelepathMediaOrigin.comment(prefix: prefix), text)
        }
    }

    func testCommentAfterMetadataIsReadWithinTheBound() {
        var data = Data([0xFF, 0xD8, 0xFF, 0xE1, 0x01, 0x02])
        data.append(contentsOf: [UInt8](repeating: 0, count: 256))
        data.append(commentJPEG("Hello").dropFirst(2))
        XCTAssertEqual(TelepathMediaOrigin.comment(prefix: data), "Hello")
    }

    func testCommentBeyondReadBoundIsIgnoredEvenWithFullFileInput() {
        var data = Data([0xFF, 0xD8, 0xFF, 0xE1, 0x10, 0x02])
        data.append(contentsOf: [UInt8](repeating: 0, count: 4096))
        data.append(commentJPEG("Hello").dropFirst(2))
        XCTAssertNil(TelepathMediaOrigin.comment(prefix: data))
    }

    func testCommentAfterStartOfScanIsNotRead() {
        var data = Data([0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x02])
        data.append(commentJPEG("Hello").dropFirst(2))
        XCTAssertNil(TelepathMediaOrigin.comment(prefix: data))
    }

    func testTruncatedCommentDoesNotBecomeAPartialOrigin() {
        let data = commentJPEG(String(repeating: "a", count: 60))
        XCTAssertNil(TelepathMediaOrigin.comment(prefix: Data(data.prefix(64))))
    }

    func testMalformedOrUnsafeCommentsAreRejected() {
        for text in [String(repeating: "a", count: 61), "Hello\nWorld", "Hello\u{0000}World", "Hello\u{202E}World", "   "] {
            XCTAssertNil(TelepathMediaOrigin.comment(prefix: commentJPEG(text)))
        }
        XCTAssertNil(TelepathMediaOrigin.comment(prefix: Data([0xFF, 0xD8, 0xFF, 0xFE, 0x00, 0x03, 0xFF])))
        XCTAssertNil(TelepathMediaOrigin.comment(prefix: Data([0xFF, 0xD8, 0xFF, 0xFE, 0x00, 0x01])))
    }

    func testCommentAfterMarkerFillBytesIsRead() {
        var data = Data([0xFF, 0xD8, 0xFF])
        data.append(commentJPEG("Hello").dropFirst(2))
        XCTAssertEqual(TelepathMediaOrigin.comment(prefix: data), "Hello")
    }

    func testCommentAfterEndOfImageIsNotRead() {
        var data = Data([0xFF, 0xD8, 0xFF, 0xD9, 0x00, 0x02])
        data.append(commentJPEG("Hello").dropFirst(2))
        XCTAssertNil(TelepathMediaOrigin.comment(prefix: data))
    }

    private func commentJPEG(_ text: String) -> Data {
        var data = Data(hexString: "FFD8FFE000104A4649460001010100C800C80000")
        let bytes = Array(text.utf8)
        data.append(contentsOf: [0xFF, 0xFE, UInt8((bytes.count + 2) >> 8), UInt8((bytes.count + 2) & 0xFF)])
        data.append(contentsOf: bytes)
        return data
    }

    func testAFileWithoutACommentHasNone() {
        for signature in TelepathMediaOrigin.signatures {
            var data = Data(signature.prefix)
            data.append(contentsOf: [UInt8](repeating: 0x00, count: TelepathMediaOrigin.requiredPrefixLength))
            // reading a comment out of arbitrary trailing bytes would put junk in the row.
            XCTAssertNil(TelepathMediaOrigin.comment(prefix: data), "\(signature.client ?? "unlabelled")")
        }
    }

    func testAJpegWithAnUnknownHeaderIsUnrecognized() {
        var data = Data([0xFF, 0xD8, 0xFF, 0xE1])
        data.append(contentsOf: [UInt8](repeating: 0x5A, count: TelepathMediaOrigin.requiredPrefixLength))
        guard case .unrecognized = TelepathMediaOrigin.match(prefix: data) else {
            return XCTFail("expected unrecognized")
        }
    }

    func testANonJpegMakesNoClaim() {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        guard case .undetermined = TelepathMediaOrigin.match(prefix: png) else {
            return XCTFail("expected undetermined")
        }
    }

    func testATruncatedJpegMakesNoClaim() {
        guard case .undetermined = TelepathMediaOrigin.match(prefix: Data([0xFF, 0xD8, 0xFF])) else {
            return XCTFail("expected undetermined")
        }
    }
}

private extension Data {
    init(hexString: String) {
        var bytes: [UInt8] = []
        var index = hexString.startIndex
        while index < hexString.endIndex {
            let next = hexString.index(index, offsetBy: 2)
            bytes.append(UInt8(hexString[index ..< next], radix: 16)!)
            index = next
        }
        self = Data(bytes)
    }
}
