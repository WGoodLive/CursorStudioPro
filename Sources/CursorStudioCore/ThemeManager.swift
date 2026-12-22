import Combine
import Foundation

public enum ThemeManagerError: Error, Equatable, Sendable {
    case bridgeUnavailable
    case backupCreationFailed
    case corruptedSystemBackup
    case registrationFailed(String)
    case unsupportedImportFormat
    case archiveExtractionFailed
}

private struct PersistedThemeState: Codable {
    var appliedThemeID: String?
    var cursorScale: Double
    var reapplyOnLaunch: Bool
}

@MainActor
public final class ThemeManager: ObservableObject {
    @Published public private(set) var themes: [CapeTheme] = []
    @Published public private(set) var appliedThemeID: String?
    @Published public var cursorScale: Double = 1.0
    @Published public var reapplyOnLaunch: Bool = true

    public let bridge: any CursorSystemBridge
    public let storageDirectory: URL
    private var cachedBackupTheme: CapeTheme?

    public init(bridge: any CursorSystemBridge, storageDirectory: URL) {
        self.bridge = bridge
        self.storageDirectory = storageDirectory
        loadPersistedState()
    }

    public var backupFileURL: URL {
        storageDirectory.appendingPathComponent("SystemCursorBackup.cape")
    }

    public var userThemesDirectory: URL {
        storageDirectory.appendingPathComponent("Themes", isDirectory: true)
    }

    private var stateFileURL: URL {
        storageDirectory.appendingPathComponent("ActiveThemeState.json")
    }

    public func loadThemes(bundledDirectory: URL?) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: userThemesDirectory, withIntermediateDirectories: true)

        var loadedByID: [String: CapeTheme] = [:]
        var orderedIDs: [String] = []

        let directories = [bundledDirectory, userThemesDirectory].compactMap { $0 }
        for dir in directories where fm.fileExists(atPath: dir.path) {
            let files = (try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []

            for fileURL in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where fileURL.pathExtension.lowercased() == "cape" {
                guard let data = try? Data(contentsOf: fileURL),
                      let theme = try? CapeThemeCodec.decode(plistData: data) else {
                    continue
                }
                if loadedByID[theme.id] == nil {
                    orderedIDs.append(theme.id)
                }
                loadedByID[theme.id] = theme
            }
        }

        themes = orderedIDs.compactMap { loadedByID[$0] }
    }

    public func applySavedThemeIfNeeded() {
        guard reapplyOnLaunch,
              let savedID = appliedThemeID,
              let theme = themes.first(where: { $0.id == savedID }) else {
            return
        }
        try? apply(theme: theme, scale: cursorScale)
    }

    public func apply(theme: CapeTheme, scale: Double? = nil) throws {
        guard bridge.isAvailable else {
            throw ThemeManagerError.bridgeUnavailable
        }

        try ensureSystemBackupExists()

        let effectiveScale = min(max(scale ?? cursorScale, 0.75), 2.5)

        // Unlock core cursors without re-locking native vector Arrow/IBeam on macOS 26/27.
        _ = bridge.unregisterCoreCursors()
        replaySystemBackupIfPresent()

        var succeededCount = 0
        for (identifier, rawDefinition) in theme.cursors {
            let resampled = CapeThemeCodec.resampleFramesIfNeeded(rawDefinition, maxFrames: 24)
            let scaledDef = CapeThemeCodec.scaled(resampled, scale: effectiveScale)
            if bridge.registerCursor(identifier: identifier, definition: scaledDef) {
                succeededCount += 1
            }
        }
        // Mirror legacy Arrow & IBeam onto macOS 26/27 ArrowS/IBeamS and cursor.0/cursor.1 synonyms
        if let arrowDef = theme.cursors["com.apple.coregraphics.Arrow"] {
            let resampled = CapeThemeCodec.resampleFramesIfNeeded(arrowDef, maxFrames: 24)
            let scaledArrow = CapeThemeCodec.scaled(resampled, scale: effectiveScale)
            for syn in ["com.apple.coregraphics.ArrowS", "com.apple.cursor.0"] where theme.cursors[syn] == nil {
                if bridge.registerCursor(identifier: syn, definition: scaledArrow) {
                    succeededCount += 1
                }
            }
        }
        if let ibeamDef = theme.cursors["com.apple.coregraphics.IBeam"] {
            let resampled = CapeThemeCodec.resampleFramesIfNeeded(ibeamDef, maxFrames: 24)
            let scaledIBeam = CapeThemeCodec.scaled(resampled, scale: effectiveScale)
            for syn in ["com.apple.coregraphics.IBeamS", "com.apple.cursor.1"] where theme.cursors[syn] == nil {
                if bridge.registerCursor(identifier: syn, definition: scaledIBeam) {
                    succeededCount += 1
                }
            }
        }

        guard succeededCount > 0 else {
            appliedThemeID = nil
            savePersistedState()
            throw ThemeManagerError.registrationFailed(theme.name)
        }

        cursorScale = effectiveScale
        appliedThemeID = theme.id
        savePersistedState()
    }

    public func restoreSystemDefaults() throws {
        guard bridge.isAvailable else {
            throw ThemeManagerError.bridgeUnavailable
        }

        replaySystemBackupIfPresent()
        _ = bridge.resetSystemCoreCursors()

        appliedThemeID = nil
        savePersistedState()
    }

    public func importTheme(from sourceURL: URL) throws -> CapeTheme {
        let importedTheme = try Self.parseExternalThemeSource(at: sourceURL)
        try persistImportedTheme(importedTheme)
        return importedTheme
    }

    public func persistImportedTheme(_ importedTheme: CapeTheme) throws {
        try FileManager.default.createDirectory(at: userThemesDirectory, withIntermediateDirectories: true)
        let encoded = try CapeThemeCodec.encode(theme: importedTheme)
        let slug = importedTheme.id.replacingOccurrences(
            of: "[^A-Za-z0-9._-]",
            with: "-",
            options: .regularExpression
        )
        let targetURL = userThemesDirectory.appendingPathComponent("\(slug).cape")
        try encoded.write(to: targetURL, options: .atomic)

        if let existingIdx = themes.firstIndex(where: { $0.id == importedTheme.id }) {
            themes[existingIdx] = importedTheme
        } else {
            themes.append(importedTheme)
        }
    }

    /// Background-safe parser for `.cape` files, Xcursor directories, or compressed theme archives.
    public nonisolated static func parseExternalThemeSource(at sourceURL: URL) throws -> CapeTheme {
        let fm = FileManager.default
        let ext = sourceURL.pathExtension.lowercased()
        var isDir: ObjCBool = false
        let exists = fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir)
        guard exists else {
            throw ThemeManagerError.unsupportedImportFormat
        }

        if !isDir.boolValue && ext == "cape" {
            let raw = try Data(contentsOf: sourceURL)
            return try CapeThemeCodec.decode(plistData: raw)
        } else if isDir.boolValue {
            return try convertExtractedFolder(at: sourceURL)
        } else if ["xz", "gz", "tgz", "bz2", "tar", "zip"].contains(ext) {
            let tempExtract = fm.temporaryDirectory
                .appendingPathComponent("cursor-import-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tempExtract, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: tempExtract) }

            try extractArchive(at: sourceURL, into: tempExtract)
            return try convertExtractedFolder(
                at: tempExtract,
                fallbackName: cleanThemeDisplayName(from: sourceURL)
            )
        } else {
            throw ThemeManagerError.unsupportedImportFormat
        }
    }

    // MARK: - Private Helpers

    private func ensureSystemBackupExists() throws {
        if cachedBackupTheme != nil {
            return
        }

        let fm = FileManager.default
        try fm.createDirectory(at: storageDirectory, withIntermediateDirectories: true)

        if fm.fileExists(atPath: backupFileURL.path) {
            // Never overwrite an existing backup file on disk; if corrupted, fail safely!
            guard let existingData = try? Data(contentsOf: backupFileURL),
                  let decoded = try? CapeThemeCodec.decode(plistData: existingData),
                  decoded.cursors["com.apple.coregraphics.Arrow"] != nil else {
                throw ThemeManagerError.corruptedSystemBackup
            }
            cachedBackupTheme = decoded
            return
        }

        var nativeCursors: [String: CapeCursorDefinition] = [:]
        for identifier in SkyLightCursorBridge.coreGraphicsDefaultIdentifiers {
            if let copied = bridge.copyRegisteredCursor(identifier: identifier) {
                nativeCursors[identifier] = copied
            }
        }

        guard !nativeCursors.isEmpty,
              nativeCursors["com.apple.coregraphics.Arrow"] != nil else {
            throw ThemeManagerError.backupCreationFailed
        }

        let backupCape = CapeTheme(
            id: "com.cursorstudio.system-default-backup",
            name: "macOS Native System Backup",
            author: "Apple Inc.",
            version: 2.0,
            hiDPI: true,
            cursors: nativeCursors
        )
        let plistData = try CapeThemeCodec.encode(theme: backupCape)
        try plistData.write(to: backupFileURL, options: .atomic)
        cachedBackupTheme = backupCape
    }

    private func replaySystemBackupIfPresent() {
        let backup: CapeTheme?
        if let cachedBackupTheme {
            backup = cachedBackupTheme
        } else if let data = try? Data(contentsOf: backupFileURL),
                  let decoded = try? CapeThemeCodec.decode(plistData: data) {
            cachedBackupTheme = decoded
            backup = decoded
        } else {
            backup = nil
        }

        guard let backupTheme = backup else { return }
        for (identifier, def) in backupTheme.cursors {
            _ = bridge.registerCursor(identifier: identifier, definition: def)
        }
    }

    private nonisolated static func convertExtractedFolder(at rootURL: URL, fallbackName: String? = nil) throws -> CapeTheme {
        let candidateDir = findCursorsRoot(inside: rootURL) ?? rootURL
        let parsedMeta = parseIndexTheme(in: candidateDir)
        let displayName = parsedMeta.name ?? fallbackName ?? candidateDir.lastPathComponent
        let cleanSlug = displayName
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let id = "com.cursorstudio.user.\(cleanSlug.isEmpty ? UUID().uuidString : cleanSlug)"

        return try CapeThemeCodec.convertXcursorDirectory(
            at: candidateDir,
            id: id,
            name: displayName,
            author: parsedMeta.author ?? "Community"
        )
    }

    private nonisolated static func findCursorsRoot(inside rootURL: URL) -> URL? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        let directCursors = rootURL.appendingPathComponent("cursors", isDirectory: true)
        if fm.fileExists(atPath: directCursors.path, isDirectory: &isDir), isDir.boolValue {
            return rootURL
        }

        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        for case let url as URL in enumerator {
            if url.pathComponents.contains("__MACOSX") { continue }
            if url.lastPathComponent == "cursors",
               fm.fileExists(atPath: url.path, isDirectory: &isDir),
               isDir.boolValue {
                return url.deletingLastPathComponent()
            }
        }
        return nil
    }

    private nonisolated static func parseIndexTheme(in themeRoot: URL) -> (name: String?, author: String?) {
        let indexURL = themeRoot.appendingPathComponent("index.theme")
        guard let text = try? String(contentsOf: indexURL, encoding: .utf8) else {
            return (nil, nil)
        }
        var name: String?
        var comment: String?
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Name="), name == nil {
                name = String(trimmed.dropFirst("Name=".count)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("Comment="), comment == nil {
                comment = String(trimmed.dropFirst("Comment=".count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return (name, comment)
    }

    private nonisolated static func cleanThemeDisplayName(from archiveURL: URL) -> String {
        var base = archiveURL.lastPathComponent
        for suffix in [".tar.xz", ".tar.gz", ".tar.bz2", ".tgz", ".zip", ".tar"] {
            if base.lowercased().hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
                break
            }
        }
        return base.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
    }

    private nonisolated static func extractArchive(at archiveURL: URL, into destinationURL: URL) throws {
        let process = Process()
        if archiveURL.pathExtension.lowercased() == "zip" {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-x", "-k", archiveURL.path, destinationURL.path]
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            process.arguments = ["-xf", archiveURL.path, "-C", destinationURL.path]
        }
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ThemeManagerError.archiveExtractionFailed
        }
    }

    private func loadPersistedState() {
        guard let data = try? Data(contentsOf: stateFileURL),
              let state = try? JSONDecoder().decode(PersistedThemeState.self, from: data) else {
            return
        }
        appliedThemeID = state.appliedThemeID
        cursorScale = min(max(state.cursorScale, 0.75), 2.5)
        reapplyOnLaunch = state.reapplyOnLaunch
    }

    public func savePersistedState() {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        let state = PersistedThemeState(
            appliedThemeID: appliedThemeID,
            cursorScale: cursorScale,
            reapplyOnLaunch: reapplyOnLaunch
        )
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateFileURL, options: .atomic)
        }
    }
}
