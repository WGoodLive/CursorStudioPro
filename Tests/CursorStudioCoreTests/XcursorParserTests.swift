import AppKit
import Foundation
import Testing
@testable import CursorStudioCore

@Suite("CursorRole & XcursorParser Tests")
struct XcursorParserTests {

    @Test("All semantic roles cover >= 40 macOS cursor slots and hover/drag aliases")
    func allSemanticRolesCoverMacOSIdentifiersAndHoverDragStates() {
        let allIdentifiers = Set(CursorRole.allCases.flatMap(\.macOSIdentifiers))

        #expect(allIdentifiers.count >= 40)
        #expect(allIdentifiers.contains("com.apple.coregraphics.Arrow"))
        #expect(allIdentifiers.contains("com.apple.coregraphics.ArrowS"))
        #expect(allIdentifiers.contains("com.apple.coregraphics.IBeam"))
        #expect(allIdentifiers.contains("com.apple.coregraphics.IBeamS"))
        #expect(allIdentifiers.contains("com.apple.coregraphics.Wait"))
        #expect(allIdentifiers.contains("com.apple.cursor.13")) // PointingHand (Hover)
        #expect(allIdentifiers.contains("com.apple.cursor.12")) // OpenHand (Drag ready)
        #expect(allIdentifiers.contains("com.apple.cursor.11")) // ClosedHand (Dragging)
        #expect(allIdentifiers.contains("com.apple.cursor.3"))  // Forbidden
        #expect(allIdentifiers.contains("com.apple.cursor.4"))  // Busy
        #expect(allIdentifiers.contains("com.apple.cursor.19")) // Resize W-E
        #expect(allIdentifiers.contains("com.apple.cursor.23")) // Resize N-S
        #expect(allIdentifiers.contains("com.apple.cursor.34")) // Resize NW-SE
        #expect(allIdentifiers.contains("com.apple.cursor.30")) // Resize NE-SW

        #expect(CursorRole.role(forXcursorFilename: "left_ptr") == .arrow)
        #expect(CursorRole.role(forXcursorFilename: "hand2") == .pointingHand)
        #expect(CursorRole.role(forXcursorFilename: "pointer") == .pointingHand)
        #expect(CursorRole.role(forXcursorFilename: "openhand") == .openHand)
        #expect(CursorRole.role(forXcursorFilename: "grab") == .openHand)
        #expect(CursorRole.role(forXcursorFilename: "closedhand") == .closedHand)
        #expect(CursorRole.role(forXcursorFilename: "grabbing") == .closedHand)
        #expect(CursorRole.role(forXcursorFilename: "xterm") == .iBeam)
        #expect(CursorRole.role(forXcursorFilename: "wait") == .wait)
        #expect(CursorRole.role(forXcursorFilename: "left_ptr_watch") == .busy)
        #expect(CursorRole.role(forXcursorFilename: "not-allowed") == .notAllowed)
    }

    @Test("Parses single-frame Xcursor preserving exact RGBA channels and hotspot")
    func parsesSingleFrameXcursorPreservingExactRGBAChannelsAndHotspot() throws {
        // 3x3 pixels in Xcursor ARGB32 premultiplied format (0xAARRGGBB):
        // (0,0) = Opaque Red    0xFFFF0000
        // (1,0) = Opaque Green  0xFF00FF00
        // (2,0) = Opaque Blue   0xFF0000FF
        // (0,1) = Transparent   0x00000000
        let pixels: [UInt32] = [
            0xFFFF0000, 0xFF00FF00, 0xFF0000FF,
            0x00000000, 0xFFFFFFFF, 0x80800000,
            0xFF112233, 0xFF445566, 0xFF778899
        ]
        let raw = Self.makeSyntheticXcursor(chunks: [
            (subtype: 32, width: 3, height: 3, xhot: 1, yhot: 2, delay: 0, pixels: pixels)
        ])

        let parsed = try XcursorParser.parse(data: raw, preferredSize: 64)
        #expect(parsed.nominalSize == 32)
        #expect(parsed.frames.count == 1)

        let frame = parsed.frames[0]
        #expect(frame.width == 3)
        #expect(frame.height == 3)
        #expect(frame.hotSpotX == 1)
        #expect(frame.hotSpotY == 2)

        let rep = try #require(NSBitmapImageRep(data: frame.pngData))
        #expect(rep.pixelsWide == 3)
        #expect(rep.pixelsHigh == 3)

        var px = [Int](repeating: 0, count: 4)
        rep.getPixel(&px, atX: 0, y: 0)
        #expect(px == [255, 0, 0, 255])

        rep.getPixel(&px, atX: 1, y: 0)
        #expect(px == [0, 255, 0, 255])

        rep.getPixel(&px, atX: 2, y: 0)
        #expect(px == [0, 0, 255, 255])

        rep.getPixel(&px, atX: 0, y: 1)
        #expect(px[3] == 0)

        rep.getPixel(&px, atX: 0, y: 2)
        #expect(px == [0x11, 0x22, 0x33, 0xFF])
    }

    @Test("Selects preferred HiDPI size and preserves multi-frame animation order")
    func selectsPreferredHiDPISizeAndPreservesMultiFrameAnimationOrder() throws {
        let raw = Self.makeSyntheticXcursor(chunks: [
            (subtype: 24, width: 1, height: 1, xhot: 0, yhot: 0, delay: 30, pixels: [0xFFFF0000]),
            (subtype: 64, width: 1, height: 1, xhot: 0, yhot: 0, delay: 40, pixels: [0xFF00FF00]),
            (subtype: 64, width: 1, height: 1, xhot: 0, yhot: 0, delay: 45, pixels: [0xFF0000FF]),
            (subtype: 96, width: 1, height: 1, xhot: 0, yhot: 0, delay: 50, pixels: [0xFFFFFFFF])
        ])

        let parsed = try XcursorParser.parse(data: raw, preferredSize: 64)
        #expect(parsed.nominalSize == 64)
        #expect(parsed.frames.count == 2)
        #expect(parsed.frames[0].delayMs == 40)
        #expect(parsed.frames[1].delayMs == 45)
    }

    @Test("Rejects invalid magic and truncated offsets safely")
    func rejectsInvalidMagicAndTruncatedOffsetsSafely() {
        #expect(throws: XcursorParseError.truncatedHeader) {
            try XcursorParser.parse(data: Data([0, 1, 2, 3]))
        }

        var badMagic = Data(repeating: 0, count: 16)
        badMagic[0] = 0x00
        #expect(throws: XcursorParseError.invalidMagic) {
            try XcursorParser.parse(data: badMagic)
        }

        var truncatedTOC = Data()
        Self.appendLE(&truncatedTOC, 0x72756358)
        Self.appendLE(&truncatedTOC, 16)
        Self.appendLE(&truncatedTOC, 0x00010000)
        Self.appendLE(&truncatedTOC, 5)
        #expect(throws: XcursorParseError.truncatedTOC) {
            try XcursorParser.parse(data: truncatedTOC)
        }

        var badOffset = Data()
        Self.appendLE(&badOffset, 0x72756358)
        Self.appendLE(&badOffset, 16)
        Self.appendLE(&badOffset, 0x00010000)
        Self.appendLE(&badOffset, 1)
        Self.appendLE(&badOffset, 0xfffd0002)
        Self.appendLE(&badOffset, 32)
        Self.appendLE(&badOffset, 99999)
        #expect(throws: XcursorParseError.truncatedChunk) {
            try XcursorParser.parse(data: badOffset)
        }
    }

    // MARK: - Test Helpers

    private static func appendLE(_ data: inout Data, _ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    static func makeSyntheticXcursor(
        chunks: [(subtype: UInt32, width: UInt32, height: UInt32, xhot: UInt32, yhot: UInt32, delay: UInt32, pixels: [UInt32])]
    ) -> Data {
        var headerAndTOC = Data()
        appendLE(&headerAndTOC, 0x72756358) // "Xcur"
        appendLE(&headerAndTOC, 16)
        appendLE(&headerAndTOC, 0x00010000)
        appendLE(&headerAndTOC, UInt32(chunks.count))

        let tocStartEnd = 16 + chunks.count * 12
        var body = Data()
        for chunk in chunks {
            let chunkOffset = UInt32(tocStartEnd + body.count)
            appendLE(&headerAndTOC, 0xfffd0002)
            appendLE(&headerAndTOC, chunk.subtype)
            appendLE(&headerAndTOC, chunkOffset)

            appendLE(&body, 36)
            appendLE(&body, 0xfffd0002)
            appendLE(&body, chunk.subtype)
            appendLE(&body, 1)
            appendLE(&body, chunk.width)
            appendLE(&body, chunk.height)
            appendLE(&body, chunk.xhot)
            appendLE(&body, chunk.yhot)
            appendLE(&body, chunk.delay)
            for px in chunk.pixels {
                appendLE(&body, px)
            }
        }
        return headerAndTOC + body
    }
}
