import Foundation
import Testing
@testable import CursorStudioCore

@Suite("CapeThemeCodec & Resampler Tests")
struct CapeThemeCodecTests {

    @Test("Mousecape .cape plist round-trip preserves exact schema keys")
    func capePlistRoundTripMatchesMousecapeSchemaKeys() throws {
        let arrowDef = CapeCursorDefinition(
            frameCount: 1,
            frameDuration: 0.0,
            hotSpotX: 4.5,
            hotSpotY: 3.0,
            pointsWide: 28.0,
            pointsHigh: 28.0,
            representations: [Data([0x89, 0x50, 0x4E, 0x47])]
        )
        let original = CapeTheme(
            id: "com.cursorstudio.test.bibata",
            name: "Bibata Test",
            author: "Abdulkaiz",
            version: 2.0,
            hiDPI: true,
            cursors: ["com.apple.coregraphics.Arrow": arrowDef]
        )

        let encoded = try CapeThemeCodec.encode(theme: original)
        let rawPlist = try #require(
            PropertyListSerialization.propertyList(from: encoded, format: nil) as? [String: Any]
        )

        #expect(rawPlist["CapeName"] as? String == "Bibata Test")
        #expect(rawPlist["Identifier"] as? String == "com.cursorstudio.test.bibata")
        #expect(rawPlist["Author"] as? String == "Abdulkaiz")
        #expect(rawPlist["HiDPI"] as? Bool == true)

        let cursorsDict = try #require(rawPlist["Cursors"] as? [String: [String: Any]])
        let rawArrow = try #require(cursorsDict["com.apple.coregraphics.Arrow"])
        #expect(rawArrow["FrameCount"] as? Int == 1)
        #expect(rawArrow["PointsWide"] as? Double == 28.0)
        #expect(rawArrow["HotSpotX"] as? Double == 4.5)

        let decoded = try CapeThemeCodec.decode(plistData: encoded)
        #expect(decoded == original)
    }

    @Test("Resamples 60-frame spinner down to 24 frames while preserving total period")
    func resamples60FrameSpinnerTo24FramesPreservingTotalRotationPeriod() {
        let frames = (0..<60).map { Data([UInt8($0)]) }
        let input = CapeCursorDefinition(
            frameCount: 60,
            frameDuration: 0.02, // 60 * 0.02 = 1.20s rotation cycle
            hotSpotX: 14.0,
            hotSpotY: 14.0,
            pointsWide: 28.0,
            pointsHigh: 28.0,
            representations: frames
        )

        let resampled = CapeThemeCodec.resampleFramesIfNeeded(input, maxFrames: 24)
        #expect(resampled.frameCount == 24)
        #expect(resampled.representations.count == 24)
        #expect(abs(resampled.frameDuration - 0.05) < 0.0001)
        #expect(abs(Double(resampled.frameCount) * resampled.frameDuration - 1.20) < 0.001)
        #expect(resampled.representations.first == Data([0]))
    }

    @Test("Scaling cursor definition scales logical points and clamps hotspot safely inside bounds")
    func scaledDefinitionScalesLogicalPointsAndClampsHotspotInsideBounds() {
        let def = CapeCursorDefinition(
            frameCount: 1,
            frameDuration: 0,
            hotSpotX: 28.0, // right on edge
            hotSpotY: 10.0,
            pointsWide: 28.0,
            pointsHigh: 28.0,
            representations: [Data([1, 2, 3])]
        )

        let scaled = CapeThemeCodec.scaled(def, scale: 1.5)
        #expect(abs(scaled.pointsWide - 42.0) < 0.001)
        #expect(abs(scaled.pointsHigh - 42.0) < 0.001)
        #expect(abs(scaled.hotSpotY - 15.0) < 0.001)
        #expect(scaled.hotSpotX >= 0)
        #expect(scaled.hotSpotX < scaled.pointsWide)
    }

    @Test("Converts extracted Xcursor folder (including symlinks & 36-frame wait) into multi-slot CapeTheme")
    func convertsXcursorThemeDirectoryWithSymlinksIntoMultiSlotCapeTheme() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xcur-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let singleChunk = XcursorParserTests.makeSyntheticXcursor(chunks: [
            (subtype: 64, width: 64, height: 64, xhot: 16, yhot: 8, delay: 0, pixels: [UInt32](repeating: 0xFFFFFFFF, count: 64 * 64))
        ])
        let animatedChunks = (0..<36).map { idx in
            (
                subtype: UInt32(64),
                width: UInt32(64),
                height: UInt32(64),
                xhot: UInt32(32),
                yhot: UInt32(32),
                delay: UInt32(30),
                pixels: [UInt32](repeating: 0xFF000000 | UInt32(idx), count: 64 * 64)
            )
        }
        let waitData = XcursorParserTests.makeSyntheticXcursor(chunks: animatedChunks)

        for name in ["left_ptr", "hand2", "openhand", "closedhand", "xterm", "not-allowed", "ew-resize", "ns-resize"] {
            try singleChunk.write(to: tempDir.appendingPathComponent(name))
        }
        try waitData.write(to: tempDir.appendingPathComponent("wait"))
        try FileManager.default.createSymbolicLink(
            at: tempDir.appendingPathComponent("pointer"),
            withDestinationURL: tempDir.appendingPathComponent("hand2")
        )

        let cape = try CapeThemeCodec.convertXcursorDirectory(
            at: tempDir,
            id: "com.cursorstudio.synthetic",
            name: "Synthetic Theme",
            author: "Tester",
            basePointSize: 28.0
        )

        #expect(cape.cursors["com.apple.coregraphics.Arrow"] != nil)
        #expect(cape.cursors["com.apple.cursor.13"] != nil) // PointingHand
        #expect(cape.cursors["com.apple.cursor.12"] != nil) // OpenHand
        #expect(cape.cursors["com.apple.cursor.11"] != nil) // ClosedHand
        #expect(cape.cursors["com.apple.coregraphics.IBeam"] != nil)
        #expect(cape.cursors["com.apple.cursor.3"] != nil)  // Forbidden
        #expect(cape.cursors["com.apple.cursor.19"] != nil) // Resize E-W
        #expect(cape.cursors["com.apple.cursor.17"] != nil) // Fallback Resize Left -> Resize Horizontal!

        let waitDef = try #require(cape.cursors["com.apple.coregraphics.Wait"])
        #expect(waitDef.frameCount == 24) // Resampled from 36 -> 24!
        #expect(abs(waitDef.hotSpotX - 14.0) < 0.01) // 32/64 * 28.0 = 14.0
        #expect(abs(waitDef.hotSpotY - 14.0) < 0.01)
    }
}
