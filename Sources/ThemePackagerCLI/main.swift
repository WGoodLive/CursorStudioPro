import CursorStudioCore
import Foundation

// Usage:
//   ThemePackagerCLI --verify-roundtrip <themesDir>
//   ThemePackagerCLI --restore
//   ThemePackagerCLI <extractedThemeDir> <themeID> <themeName> <author> <outputCapePath> [basePointSize]
let args = CommandLine.arguments

if args.count >= 2 && args[1] == "--restore" {
    try MainActor.assumeIsolated {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("CursorStudioPro", isDirectory: true)
        let manager = ThemeManager(bridge: SkyLightCursorBridge(), storageDirectory: appSupport)
        try manager.restoreSystemDefaults()
        print("✔ Restored macOS native system cursors.")
    }
    exit(0)
}

if args.count >= 3 && args[1] == "--verify-roundtrip" {
    let themesDir = URL(fileURLWithPath: args[2], isDirectory: true)
    try MainActor.assumeIsolated {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("CursorStudioPro", isDirectory: true)
        let bridge = SkyLightCursorBridge()
        guard bridge.isAvailable else {
            FileHandle.standardError.write(Data("✘ SkyLight bridge unavailable\n".utf8))
            exit(1)
        }
        let manager = ThemeManager(bridge: bridge, storageDirectory: appSupport)
        try manager.loadThemes(bundledDirectory: themesDir)
        guard let bibata = manager.themes.first(where: { $0.id.contains("bibata-modern-ice") }) else {
            FileHandle.standardError.write(Data("✘ Bibata theme missing\n".utf8))
            exit(1)
        }

        try manager.apply(theme: bibata, scale: 1.0)
        let skinnedArrow = bridge.copyRegisteredCursor(identifier: "com.apple.coregraphics.Arrow")!
        let skinnedHover = bridge.copyRegisteredCursor(identifier: "com.apple.cursor.13")!
        let skinnedOpen = bridge.copyRegisteredCursor(identifier: "com.apple.cursor.12")!
        let skinnedClosed = bridge.copyRegisteredCursor(identifier: "com.apple.cursor.11")!
        let skinnedWait = bridge.copyRegisteredCursor(identifier: "com.apple.coregraphics.Wait")!
        print("✔ Applied '\(bibata.name)': Arrow=\(skinnedArrow.pointsWide)x\(skinnedArrow.pointsHigh) Hover=\(skinnedHover.pointsWide)x\(skinnedHover.pointsHigh) Open=\(skinnedOpen.pointsWide)x\(skinnedOpen.pointsHigh) Closed=\(skinnedClosed.pointsWide)x\(skinnedClosed.pointsHigh) WaitFrames=\(skinnedWait.frameCount)")

        try manager.restoreSystemDefaults()
        let restoredArrow = bridge.copyRegisteredCursor(identifier: "com.apple.coregraphics.Arrow")!
        print("✔ Restored native macOS Arrow: \(restoredArrow.pointsWide)x\(restoredArrow.pointsHigh)")

        // Re-apply Bibata Modern Ice so initial launch starts with the popular theme active!
        try manager.apply(theme: bibata, scale: 1.0)
        print("✔ Active default theme ready: \(bibata.name)")
    }
    exit(0)
}

guard args.count >= 6 else {
    FileHandle.standardError.write(
        Data("Usage: ThemePackagerCLI <sourceDir> <id> <name> <author> <output.cape> [basePointSize]\n".utf8)
    )
    exit(1)
}

let sourceURL = URL(fileURLWithPath: args[1], isDirectory: true)
let themeID = args[2]
let themeName = args[3]
let author = args[4]
let outputURL = URL(fileURLWithPath: args[5])
let basePointSize = args.count >= 7 ? (Double(args[6]) ?? 28.0) : 28.0

do {
    let cape = try CapeThemeCodec.convertXcursorDirectory(
        at: sourceURL,
        id: themeID,
        name: themeName,
        author: author,
        basePointSize: basePointSize
    )
    let encoded = try CapeThemeCodec.encode(theme: cape)
    try FileManager.default.createDirectory(
        at: outputURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try encoded.write(to: outputURL, options: .atomic)
    print("✔ Packaged \(themeName) (\(cape.cursors.count) macOS slots) -> \(outputURL.lastPathComponent)")
} catch {
    FileHandle.standardError.write(Data("✘ Failed packaging \(themeName): \(error)\n".utf8))
    exit(2)
}
