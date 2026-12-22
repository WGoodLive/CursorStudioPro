import Foundation
import Testing
@testable import CursorStudioCore

final class MockCursorBridge: CursorSystemBridge, @unchecked Sendable {
    var isAvailable: Bool = true
    var registered: [String: CapeCursorDefinition] = [:]
    var resetCoreCallCount: Int = 0
    var registerHistory: [(String, CapeCursorDefinition)] = []

    init() {
        let nativeArrow = CapeCursorDefinition(
            frameCount: 1,
            frameDuration: 0,
            hotSpotX: 5.0,
            hotSpotY: 5.0,
            pointsWide: 28.0,
            pointsHigh: 40.0,
            representations: [Data([0xAA, 0xBB, 0xCC])] // sentinel native bytes
        )
        for id in SkyLightCursorBridge.coreGraphicsDefaultIdentifiers {
            registered[id] = nativeArrow
        }
    }

    func copyRegisteredCursor(identifier: String) -> CapeCursorDefinition? {
        registered[identifier]
    }

    func registerCursor(identifier: String, definition: CapeCursorDefinition) -> Bool {
        registered[identifier] = definition
        registerHistory.append((identifier, definition))
        return true
    }

    func resetSystemCoreCursors() -> Bool {
        resetCoreCallCount += 1
        registered = registered.filter { !$0.key.hasPrefix("com.apple.cursor.") }
        return true
    }
}

@Suite("SkyLightCursorBridge & ThemeManager Tests")
struct ThemeManagerTests {

    @Test("First apply persists native backup once; second apply never overwrites backup with skinned cursor")
    @MainActor
    func firstApplyPersistsSystemBackupOnceAndSecondApplyNeverOverwritesBackup() throws {
        let storageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tm-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let mock = MockCursorBridge()
        let manager = ThemeManager(bridge: mock, storageDirectory: storageDir)

        let themeA = Self.sampleTheme(id: "theme.a", name: "Theme A", markerByte: 0x11)
        let themeB = Self.sampleTheme(id: "theme.b", name: "Theme B", markerByte: 0x22)

        try manager.apply(theme: themeA)
        #expect(manager.appliedThemeID == "theme.a")
        #expect(FileManager.default.fileExists(atPath: manager.backupFileURL.path))

        // Apply Theme B while Theme A is currently active in WindowServer
        try manager.apply(theme: themeB)
        #expect(manager.appliedThemeID == "theme.b")

        // Decode persisted backup: must STILL hold pristine native bytes [0xAA, 0xBB, 0xCC], NOT 0x11!
        let backupData = try Data(contentsOf: manager.backupFileURL)
        let backupTheme = try CapeThemeCodec.decode(plistData: backupData)
        let backedUpArrow = try #require(backupTheme.cursors["com.apple.coregraphics.Arrow"])
        #expect(backedUpArrow.representations == [Data([0xAA, 0xBB, 0xCC])])
    }

    @Test("Restore system defaults replays persisted coregraphics backup and resets HIServices core cursors")
    @MainActor
    func restoreSystemDefaultsReplaysPersistedBackupAndResetsCoreCursors() throws {
        let storageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tm-restore-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let mock = MockCursorBridge()
        let manager = ThemeManager(bridge: mock, storageDirectory: storageDir)

        let themeA = Self.sampleTheme(id: "theme.a", name: "Theme A", markerByte: 0x44)
        try manager.apply(theme: themeA)
        #expect(mock.registered["com.apple.coregraphics.Arrow"]?.representations == [themeA.cursors["com.apple.coregraphics.Arrow"]!.representations[0]])
        #expect(mock.registered["com.apple.cursor.13"] != nil)

        try manager.restoreSystemDefaults()
        #expect(manager.appliedThemeID == nil)
        #expect(mock.resetCoreCallCount >= 1)
        #expect(mock.registered["com.apple.coregraphics.Arrow"]?.representations == [Data([0xAA, 0xBB, 0xCC])])
        #expect(mock.registered["com.apple.cursor.13"] == nil)
    }

    @Test("Applying scale multiplier registers proportionally scaled cursor dimensions")
    @MainActor
    func applyingScaleMultiplierRegistersProportionallyScaledDefinitions() throws {
        let storageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tm-scale-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: storageDir) }

        let mock = MockCursorBridge()
        let manager = ThemeManager(bridge: mock, storageDirectory: storageDir)
        let theme = Self.sampleTheme(id: "theme.scaled", name: "Scaled", markerByte: 0x55)

        try manager.apply(theme: theme, scale: 1.5)
        let arrow = try #require(mock.registered["com.apple.coregraphics.Arrow"])
        let arrowS = try #require(mock.registered["com.apple.coregraphics.ArrowS"])
        #expect(abs(arrow.pointsWide - 42.0) < 0.01) // 28.0 * 1.5
        #expect(abs(arrow.pointsHigh - 42.0) < 0.01)
        #expect(abs(arrowS.pointsWide - 42.0) < 0.01)
        #expect(abs(arrowS.pointsHigh - 42.0) < 0.01)
    }

    @Test("Live SkyLightCursorBridge resolves dynamic symbols and reads native Arrow non-destructively")
    func skyLightBridgeResolvesLiveSymbolsAndCopiesSystemArrowNonDestructively() throws {
        let liveBridge = SkyLightCursorBridge()
        #expect(liveBridge.isAvailable == true)

        let arrow = try #require(liveBridge.copyRegisteredCursor(identifier: "com.apple.coregraphics.Arrow"))
        #expect(arrow.frameCount >= 1)
        #expect(arrow.pointsWide > 0)
        #expect(arrow.pointsHigh > 0)
        #expect(!arrow.representations.isEmpty)
    }

    @Test("Refuses to apply theme if native cursor backup fails or existing backup file is corrupted")
    @MainActor
    func refusesToApplyWhenNativeBackupCannotBeCapturedOrIsCorrupted() throws {
        let storageDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tm-guard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: storageDir) }

        // Case 1: Bridge returns nil for all native cursors -> must throw backupCreationFailed, NOT apply!
        let emptyBridge = MockCursorBridge()
        emptyBridge.registered.removeAll()
        let manager1 = ThemeManager(bridge: emptyBridge, storageDirectory: storageDir)
        let theme = Self.sampleTheme(id: "theme.guard", name: "Guard", markerByte: 0x77)

        #expect(throws: ThemeManagerError.backupCreationFailed) {
            try manager1.apply(theme: theme)
        }
        #expect(emptyBridge.registerHistory.isEmpty)

        // Case 2: Corrupted backup file already exists on disk -> must throw corruptedSystemBackup, NEVER overwrite it!
        let corruptBytes = Data("not-a-valid-plist".utf8)
        try corruptBytes.write(to: manager1.backupFileURL)
        let healthyBridge = MockCursorBridge()
        let manager2 = ThemeManager(bridge: healthyBridge, storageDirectory: storageDir)

        #expect(throws: ThemeManagerError.corruptedSystemBackup) {
            try manager2.apply(theme: theme)
        }
        #expect(try Data(contentsOf: manager2.backupFileURL) == corruptBytes)
    }

    private static func sampleTheme(id: String, name: String, markerByte: UInt8) -> CapeTheme {
        let rawXcur = XcursorParserTests.makeSyntheticXcursor(chunks: [
            (subtype: 32, width: 2, height: 2, xhot: 0, yhot: 0, delay: 0, pixels: [UInt32](repeating: 0xFF000000 | UInt32(markerByte), count: 4))
        ])
        let png = try! XcursorParser.parse(data: rawXcur).frames[0].pngData
        let def = CapeCursorDefinition(
            frameCount: 1,
            frameDuration: 0,
            hotSpotX: 4.0,
            hotSpotY: 4.0,
            pointsWide: 28.0,
            pointsHigh: 28.0,
            representations: [png]
        )
        return CapeTheme(
            id: id,
            name: name,
            author: "Test",
            cursors: [
                "com.apple.coregraphics.Arrow": def,
                "com.apple.cursor.13": def,
                "com.apple.cursor.12": def,
                "com.apple.cursor.11": def
            ]
        )
    }
}
