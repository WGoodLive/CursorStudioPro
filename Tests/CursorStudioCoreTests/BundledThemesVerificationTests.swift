import Foundation
import Testing
@testable import CursorStudioCore

@Suite("Bundled Popular Cursor Themes Verification")
struct BundledThemesVerificationTests {

    static let expectedThemeFiles = [
        "01-bibata-modern-ice.cape",
        "02-bibata-modern-classic.cape",
        "03-catppuccin-mocha-dark.cape",
        "04-phinger-cursors-dark.cape",
        "05-capitaine-cursors.cape"
    ]

    @Test("All 5 popular themes exist in Resources/Themes and cover hover, drag, text, resize, and animated wait states")
    func allFivePopularThemesDecodeAndCoverCoreActions() throws {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let themesDir = packageRoot.appendingPathComponent("Resources/Themes", isDirectory: true)

        let requiredIdentifiers = [
            "com.apple.coregraphics.Arrow",
            "com.apple.coregraphics.ArrowS",
            "com.apple.cursor.13", // Hover PointingHand
            "com.apple.cursor.12", // Drag OpenHand
            "com.apple.cursor.11", // Drag ClosedHand
            "com.apple.coregraphics.IBeam",
            "com.apple.coregraphics.IBeamS",
            "com.apple.cursor.3",  // NotAllowed / Forbidden
            "com.apple.cursor.19", // Resize W-E
            "com.apple.cursor.23", // Resize N-S
            "com.apple.cursor.34", // Resize NW-SE
            "com.apple.cursor.30", // Resize NE-SW
            "com.apple.coregraphics.Wait"
        ]

        for filename in Self.expectedThemeFiles {
            let url = themesDir.appendingPathComponent(filename)
            #expect(FileManager.default.fileExists(atPath: url.path), "Missing bundled theme \(filename)")

            let data = try Data(contentsOf: url)
            let theme = try CapeThemeCodec.decode(plistData: data)
            #expect(theme.cursors.count >= 35, "\(theme.name) only mapped \(theme.cursors.count) slots")

            for id in requiredIdentifiers {
                let def = try #require(theme.cursors[id], "\(theme.name) missing slot \(id)")
                #expect(!def.representations.isEmpty)
                #expect(def.pointsWide > 0 && def.pointsHigh > 0)
            }

            let waitDef = try #require(theme.cursors["com.apple.coregraphics.Wait"])
            #expect(waitDef.frameCount >= 2 && waitDef.frameCount <= 24, "\(theme.name) Wait frameCount=\(waitDef.frameCount)")
            #expect(waitDef.frameDuration > 0)
        }
    }
}
