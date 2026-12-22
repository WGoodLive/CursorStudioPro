import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum CapeThemeError: Error, Equatable, Sendable {
    case invalidPlistFormat
    case missingCursorsDictionary
    case noSupportedCursorsFound
}

public enum CapeThemeCodec {

    public static func decode(plistData: Data) throws -> CapeTheme {
        guard let root = try? PropertyListSerialization.propertyList(
            from: plistData,
            options: [],
            format: nil
        ) as? [String: Any] else {
            throw CapeThemeError.invalidPlistFormat
        }

        guard let rawCursors = root["Cursors"] as? [String: Any] else {
            throw CapeThemeError.missingCursorsDictionary
        }

        let name = (root["CapeName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let identifier = (root["Identifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = (root["Author"] as? String) ?? "Community"
        let version = (root["CapeVersion"] as? NSNumber)?.doubleValue ?? 2.0
        let hiDPI = (root["HiDPI"] as? NSNumber)?.boolValue ?? true

        var parsedCursors: [String: CapeCursorDefinition] = [:]
        for (cursorID, value) in rawCursors {
            guard let dict = value as? [String: Any],
                  let reps = dict["Representations"] as? [Data],
                  !reps.isEmpty else {
                continue
            }

            let declaredFrameCount = max(1, (dict["FrameCount"] as? NSNumber)?.intValue ?? reps.count)
            let frameDuration = (dict["FrameDuration"] as? NSNumber)?.doubleValue ?? 0.0
            let hotSpotX = (dict["HotSpotX"] as? NSNumber)?.doubleValue ?? 0.0
            let hotSpotY = (dict["HotSpotY"] as? NSNumber)?.doubleValue ?? 0.0
            let pointsWide = (dict["PointsWide"] as? NSNumber)?.doubleValue ?? 24.0
            let pointsHigh = (dict["PointsHigh"] as? NSNumber)?.doubleValue ?? 24.0

            let normalizedFrames = normalizeRepresentations(
                reps: reps,
                declaredFrameCount: declaredFrameCount
            )
            guard !normalizedFrames.isEmpty else { continue }

            parsedCursors[cursorID] = CapeCursorDefinition(
                frameCount: normalizedFrames.count,
                frameDuration: max(0.0, frameDuration),
                hotSpotX: hotSpotX,
                hotSpotY: hotSpotY,
                pointsWide: max(1.0, pointsWide),
                pointsHigh: max(1.0, pointsHigh),
                representations: normalizedFrames
            )
        }

        guard !parsedCursors.isEmpty else {
            throw CapeThemeError.noSupportedCursorsFound
        }

        return CapeTheme(
            id: (identifier?.isEmpty == false) ? identifier! : "com.cursorstudio.imported.\(UUID().uuidString)",
            name: (name?.isEmpty == false) ? name! : "Imported Theme",
            author: author,
            version: version,
            hiDPI: hiDPI,
            cursors: parsedCursors
        )
    }

    public static func encode(theme: CapeTheme) throws -> Data {
        var cursorsDict: [String: [String: Any]] = [:]
        for (cursorID, def) in theme.cursors {
            cursorsDict[cursorID] = [
                "FrameCount": def.frameCount,
                "FrameDuration": def.frameDuration,
                "HotSpotX": def.hotSpotX,
                "HotSpotY": def.hotSpotY,
                "PointsWide": def.pointsWide,
                "PointsHigh": def.pointsHigh,
                "Representations": def.representations
            ]
        }

        let root: [String: Any] = [
            "Author": theme.author,
            "CapeName": theme.name,
            "CapeVersion": theme.version,
            "Cloud": false,
            "Cursors": cursorsDict,
            "HiDPI": theme.hiDPI,
            "Identifier": theme.id,
            "MinimumVersion": 2.0,
            "Version": 2.0
        ]

        guard let data = try? PropertyListSerialization.data(
            fromPropertyList: root,
            format: .binary,
            options: 0
        ) else {
            throw CapeThemeError.invalidPlistFormat
        }
        return data
    }

    /// SkyLight's `CGSRegisterCursorWithImages` accepts at most 24 frames.
    /// Evenly downsamples longer animations while adjusting `frameDuration` so loop speed stays identical.
    public static func resampleFramesIfNeeded(
        _ definition: CapeCursorDefinition,
        maxFrames: Int = 24
    ) -> CapeCursorDefinition {
        let safeMax = max(1, maxFrames)
        let originalCount = definition.representations.count
        guard originalCount > 0 else { return definition }

        if originalCount <= safeMax {
            var copy = definition
            copy.frameCount = originalCount
            return copy
        }

        var selected: [Data] = []
        selected.reserveCapacity(safeMax)
        for index in 0..<safeMax {
            let sourceIndex = (index * originalCount) / safeMax
            selected.append(definition.representations[sourceIndex])
        }

        let totalPeriod = Double(originalCount) * definition.frameDuration
        let adjustedDuration = totalPeriod > 0 ? (totalPeriod / Double(safeMax)) : definition.frameDuration

        return CapeCursorDefinition(
            frameCount: safeMax,
            frameDuration: adjustedDuration,
            hotSpotX: definition.hotSpotX,
            hotSpotY: definition.hotSpotY,
            pointsWide: definition.pointsWide,
            pointsHigh: definition.pointsHigh,
            representations: selected
        )
    }

    public static func scaled(
        _ definition: CapeCursorDefinition,
        scale: Double
    ) -> CapeCursorDefinition {
        let clampedScale = min(max(scale, 0.5), 4.0)
        let pointsWide = max(4.0, definition.pointsWide * clampedScale)
        let pointsHigh = max(4.0, definition.pointsHigh * clampedScale)
        let hotSpotX = min(max(0.0, definition.hotSpotX * clampedScale), pointsWide - 0.01)
        let hotSpotY = min(max(0.0, definition.hotSpotY * clampedScale), pointsHigh - 0.01)

        return CapeCursorDefinition(
            frameCount: definition.frameCount,
            frameDuration: definition.frameDuration,
            hotSpotX: hotSpotX,
            hotSpotY: hotSpotY,
            pointsWide: pointsWide,
            pointsHigh: pointsHigh,
            representations: definition.representations
        )
    }

    public static func convertXcursorDirectory(
        at directoryURL: URL,
        id: String,
        name: String,
        author: String,
        basePointSize: Double = 28.0
    ) throws -> CapeTheme {
        let fm = FileManager.default
        let nestedCursorsURL = directoryURL.appendingPathComponent("cursors", isDirectory: true)
        var isDir: ObjCBool = false
        let cursorsFolder: URL
        if fm.fileExists(atPath: nestedCursorsURL.path, isDirectory: &isDir), isDir.boolValue {
            cursorsFolder = nestedCursorsURL
        } else {
            cursorsFolder = directoryURL
        }

        guard let entries = try? fm.contentsOfDirectory(
            at: cursorsFolder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            throw CapeThemeError.noSupportedCursorsFound
        }

        var filesByLowerName: [String: URL] = [:]
        for url in entries {
            filesByLowerName[url.lastPathComponent.lowercased()] = url
        }

        var roleDefinitions: [CursorRole: CapeCursorDefinition] = [:]
        for role in CursorRole.allCases {
            for alias in role.xcursorAliases {
                guard let fileURL = filesByLowerName[alias.lowercased()],
                      let fileAttrs = try? fm.attributesOfItem(atPath: fileURL.resolvingSymlinksInPath().path),
                      let fileSize = (fileAttrs[.size] as? NSNumber)?.intValue,
                      fileSize > 0,
                      fileSize <= 32 * 1024 * 1024,
                      let rawData = try? Data(contentsOf: fileURL),
                      let parsed = try? XcursorParser.parse(data: rawData, preferredSize: 64),
                      let first = parsed.frames.first else {
                    continue
                }

                let maxDimension = Double(max(first.width, first.height))
                let pxToPt = basePointSize / max(1.0, maxDimension)
                let pointsWide = max(4.0, Double(first.width) * pxToPt)
                let pointsHigh = max(4.0, Double(first.height) * pxToPt)
                let hotSpotX = min(max(0.0, Double(first.hotSpotX) * pxToPt), pointsWide - 0.01)
                let hotSpotY = min(max(0.0, Double(first.hotSpotY) * pxToPt), pointsHigh - 0.01)

                let frameDuration: Double
                if parsed.frames.count > 1 {
                    let totalDelayMs = parsed.frames.reduce(0.0) { $0 + Double($1.delayMs) }
                    let avgSeconds = (totalDelayMs / Double(parsed.frames.count)) / 1000.0
                    frameDuration = avgSeconds > 0.004 ? avgSeconds : (1.0 / 30.0)
                } else {
                    frameDuration = 0.0
                }

                let rawDef = CapeCursorDefinition(
                    frameCount: parsed.frames.count,
                    frameDuration: frameDuration,
                    hotSpotX: hotSpotX,
                    hotSpotY: hotSpotY,
                    pointsWide: pointsWide,
                    pointsHigh: pointsHigh,
                    representations: parsed.frames.map(\.pngData)
                )

                roleDefinitions[role] = resampleFramesIfNeeded(rawDef, maxFrames: 24)
                break
            }
        }

        guard !roleDefinitions.isEmpty else {
            throw CapeThemeError.noSupportedCursorsFound
        }

        var resolvedCursors: [String: CapeCursorDefinition] = [:]
        for role in CursorRole.allCases {
            var candidate: CursorRole? = role
            var foundDef: CapeCursorDefinition?
            var hops = 0
            while let current = candidate, hops < 5 {
                if let def = roleDefinitions[current] {
                    foundDef = def
                    break
                }
                candidate = current.fallbackRole
                hops += 1
            }

            if let definition = foundDef {
                for macID in role.macOSIdentifiers {
                    resolvedCursors[macID] = definition
                }
            }
        }

        return CapeTheme(
            id: id,
            name: name,
            author: author,
            version: 2.0,
            hiDPI: true,
            cursors: resolvedCursors
        )
    }

    // MARK: - Mousecape Multi-DPI & Vertical Sprite-Sheet Normalization

    private static func normalizeRepresentations(
        reps: [Data],
        declaredFrameCount: Int
    ) -> [Data] {
        guard !reps.isEmpty else { return [] }

        // Static cursor (FrameCount == 1): if Mousecape stored [1x, 2x, ...], keep highest pixel resolution
        if declaredFrameCount <= 1 {
            if reps.count == 1 { return reps }
            var bestData = reps[0]
            var bestArea = 0
            for data in reps {
                if let cg = decodeCGImage(data) {
                    let area = cg.width * cg.height
                    if area > bestArea {
                        bestArea = area
                        bestData = encodePNG(cg) ?? data
                    }
                }
            }
            return [bestData]
        }

        // Animated cursor (FrameCount > 1):
        // Case A: CursorStudio per-frame array (reps.count == declaredFrameCount and images aren't vertical strips)
        if reps.count == declaredFrameCount {
            if let firstCG = decodeCGImage(reps[0]) {
                let looksLikeVerticalStrip = firstCG.height >= firstCG.width * declaredFrameCount
                if !looksLikeVerticalStrip {
                    return reps
                }
            } else {
                return reps
            }
        }

        // Case B: Original Mousecape vertical sprite sheet (1 tall strip per DPI variant)
        var bestStrip: CGImage?
        var bestWidth = 0
        for data in reps {
            if let cg = decodeCGImage(data), cg.width > bestWidth {
                bestWidth = cg.width
                bestStrip = cg
            }
        }

        guard let strip = bestStrip,
              strip.height >= declaredFrameCount else {
            return reps
        }

        let frameHeight = strip.height / declaredFrameCount
        guard frameHeight >= 1 else { return reps }

        var slicedFrames: [Data] = []
        slicedFrames.reserveCapacity(declaredFrameCount)
        for frameIdx in 0..<declaredFrameCount {
            let cropRect = CGRect(
                x: 0,
                y: frameIdx * frameHeight,
                width: strip.width,
                height: frameHeight
            )
            if let cropped = strip.cropping(to: cropRect),
               let png = encodePNG(cropped) {
                slicedFrames.append(png)
            }
        }

        return slicedFrames.isEmpty ? reps : slicedFrames
    }

    private static func decodeCGImage(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        guard let mutable = CFDataCreateMutable(kCFAllocatorDefault, 0),
              let dest = CGImageDestinationCreateWithData(
                mutable,
                UTType.png.identifier as CFString,
                1,
                nil
              ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutable as Data
    }
}
