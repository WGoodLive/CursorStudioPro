import CursorStudioCore
import Foundation

// Usage: ThemePackagerCLI <extractedThemeDir> <themeID> <themeName> <author> <outputCapePath> [basePointSize]
let args = CommandLine.arguments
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
