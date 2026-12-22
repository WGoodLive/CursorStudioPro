import AppKit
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

    @Test("Decodes original Mousecape multi-DPI static and vertical sprite-sheet animated .cape plist")
    func decodesOriginalMousecapeMultiDPIAndVerticalSpriteSheetFormat() throws {
        // 1x (16x16) and 2x (32x32) static arrow representations -> should pick highest resolution (32x32) with frameCount == 1
        let png16 = Self.makeSolidPNG(width: 16, height: 16, r: 10, g: 20, b: 30)
        let png32 = Self.makeSolidPNG(width: 32, height: 32, r: 200, g: 100, b: 50)

        // 4-frame vertical sprite sheet: 20px wide x 80px tall (each frame 20x20)
        let verticalStrip = Self.makeVerticalStripPNG(frameWidth: 20, frameHeight: 20, frameRedValues: [40, 90, 140, 220])

        let legacyMousecapePlist: [String: Any] = [
            "CapeName": "Classic Mousecape Pack",
            "Identifier": "com.alexzielenski.test.classic",
            "Author": "Alex",
            "CapeVersion": 1.0,
            "HiDPI": true,
            "Cursors": [
                "com.apple.coregraphics.Arrow": [
                    "FrameCount": 1,
                    "FrameDuration": 0.0,
                    "HotSpotX": 4.0,
                    "HotSpotY": 4.0,
                    "PointsWide": 16.0,
                    "PointsHigh": 16.0,
                    "Representations": [png16, png32]
                ],
                "com.apple.coregraphics.Wait": [
                    "FrameCount": 4,
                    "FrameDuration": 0.05,
                    "HotSpotX": 10.0,
                    "HotSpotY": 10.0,
                    "PointsWide": 20.0,
                    "PointsHigh": 20.0,
                    "Representations": [verticalStrip]
                ]
            ]
        ]

        let plistData = try PropertyListSerialization.data(fromPropertyList: legacyMousecapePlist, format: .binary, options: 0)
        let theme = try CapeThemeCodec.decode(plistData: plistData)

        let arrow = try #require(theme.cursors["com.apple.coregraphics.Arrow"])
        #expect(arrow.frameCount == 1)
        #expect(arrow.representations.count == 1)
        let arrowRep = try #require(NSBitmapImageRep(data: arrow.representations[0]))
        #expect(arrowRep.pixelsWide == 32)

        let wait = try #require(theme.cursors["com.apple.coregraphics.Wait"])
        #expect(wait.frameCount == 4)
        #expect(wait.representations.count == 4)
        for (idx, expectedRed) in [40, 90, 140, 220].enumerated() {
            let rep = try #require(NSBitmapImageRep(data: wait.representations[idx]))
            #expect(rep.pixelsWide == 20)
            #expect(rep.pixelsHigh == 20)
            var px = [Int](repeating: 0, count: 4)
            rep.getPixel(&px, atX: 10, y: 10)
            #expect(px[0] == expectedRed)
        }
    }

    private static func makeSolidPNG(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) -> Data {
        let word: UInt32 = 0xFF00_0000 | (UInt32(r) << 16) | (UInt32(g) << 8) | UInt32(b)
        let xcur = XcursorParserTests.makeSyntheticXcursor(chunks: [
            (subtype: UInt32(width), width: UInt32(width), height: UInt32(height), xhot: 0, yhot: 0, delay: 0, pixels: [UInt32](repeating: word, count: width * height))
        ])
        return try! XcursorParser.parse(data: xcur).frames[0].pngData
    }

    private static func makeVerticalStripPNG(frameWidth: Int, frameHeight: Int, frameRedValues: [UInt8]) -> Data {
        var pixels: [UInt32] = []
        for red in frameRedValues {
            let word: UInt32 = 0xFF00_0000 | (UInt32(red) << 16)
            pixels.append(contentsOf: [UInt32](repeating: word, count: frameWidth * frameHeight))
        }
        let totalH = frameHeight * frameRedValues.count
        let xcur = XcursorParserTests.makeSyntheticXcursor(chunks: [
            (subtype: UInt32(frameWidth), width: UInt32(frameWidth), height: UInt32(totalH), xhot: 0, yhot: 0, delay: 0, pixels: pixels)
        ])
        return try! XcursorParser.parse(data: xcur).frames[0].pngData
    }
}
