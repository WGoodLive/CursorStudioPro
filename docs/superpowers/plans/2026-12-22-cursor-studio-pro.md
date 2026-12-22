# CursorStudio Pro Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and package **CursorStudio Pro** (`CursorStudioPro.app`), a native macOS Swift application combining zero-lag `SkyLight` system cursor theme replacement (with 5 pre-installed popular cursor themes covering 22 mouse actions / 41 system slots) and a *Mac Cursor Pro*-inspired click-through interactive overlay engine (halos, click ripples, drag trails, auto-hide, shake-to-find, and modifier-key magnifier).

**Architecture:** A two-target SwiftPM workspace (`CursorStudioCore` library + `CursorStudioApp` executable + `CursorStudioCoreTests` XCTest suite) targeting `macOS 15.0+` (`arm64`). `CursorStudioCore` isolates binary `Xcursor` parsing, `.cape` theme serialization/resampling, `SkyLight`/`HIServices` dynamic symbol bridging with persistent system-cursor backup/restore, and the deterministic overlay animation state machine; `CursorStudioApp` wires `NSEvent` global/local monitors, a compact click-through non-shared `NSWindow` renderer, `SCScreenshotManager` magnifier capture, `MenuBarExtra`, and the SwiftUI studio window, packaged into `dist/CursorStudioPro.app`.

**Tech Stack:** Swift 6.0 language mode (Swift 6.4 toolchain), SwiftUI, AppKit, CoreGraphics, ImageIO, ScreenCaptureKit, `dlopen`/`dlsym` (`SkyLight.framework` & `HIServices.framework`), XCTest, Python 3 build-time theme archive fetcher.

**Spec:** `docs/superpowers/specs/2026-12-22-cursor-studio-pro-design.md`

## Global Constraints

- Must compile and test cleanly with Command Line Tools (`swift build` and `swift test`) without `xcodebuild` / full `Xcode.app`.
- Target platform: `.macOS(.v15)` on `arm64`, zero external Swift package dependencies.
- `CGSRegisterCursorWithImages` animated cursor `frameCount` must always be clamped/resampled into `1...24` with proportional `frameDuration` scaling so total animation loop duration stays unchanged.
- Applying any theme must first guarantee a persisted native cursor backup file (`SystemCursorBackup.cape`) exists so system cursors can always be restored across restarts.
- Overlay window must set `ignoresMouseEvents = true` and `sharingType = .none` (preventing Hall-of-Mirrors capture in Magnifier) and stop its tick timer when idle/hidden.

## Review Focus

1. **Corrupted or truncated `Xcursor` binary files**: `XcursorParser.parse(data:)` must return controlled `XcursorParseError` errors (never trap on out-of-bounds `UInt32` offsets or integer overflow in `width * height * 4`).
2. **Animated cursors exceeding 24 frames (e.g. 60-frame Bibata spinners)**: `CapeThemeConverter` must downsample `> 24` frames down to `24` frames and multiply `frameDuration` by `Double(originalCount) / 24.0` so `SkyLight` never rejects the cursor.
3. **ARGB / BGRA channel swap in Xcursor pixel decoding**: Little-endian `0xAARRGGBB` premultiplied pixels must decode with red, green, blue, and alpha channels intact (verified by pixel-channel unit test).
4. **Hotspot drift under HiDPI & user scale multiplier (`0.8x...2.5x`)**: Logical `PointsWide`/`PointsHigh` and `HotSpotX`/`HotSpotY` must scale together from pixel dimensions, clamping hotspot inside `[0, pointsSize - 0.01]`.
5. **System cursor restore idempotency**: Calling `ThemeManager.Apply` multiple times in a row must NOT overwrite `SystemCursorBackup.cape` with an already-skinned cursor! Backup only captures `com.apple.coregraphics.*` when no custom backup exists yet.

---

### Task 1: Package Scaffold, Cursor Roles (41 macOS IDs), and Pure-Swift `XcursorParser`

**Files:**
- Create: `Package.swift`
- Create: `Sources/CursorStudioCore/CursorRole.swift`
- Create: `Sources/CursorStudioCore/XcursorParser.swift`
- Test: `Tests/CursorStudioCoreTests/XcursorParserTests.swift`

**Interfaces:**
- Produces:
  - `public enum CursorRole: String, CaseIterable, Codable, Sendable` (22 semantic actions, `public var displayName: String`, `public var macOSIdentifiers: [String]`, `public var xcursorAliases: [String]`, `public static func role(forXcursorFilename: String) -> CursorRole?`)
  - `public struct XcursorFrame: Sendable { public let nominalSize: UInt32; public let width: Int; public let height: Int; public let hotSpotX: Int; public let hotSpotY: Int; public let delayMs: UInt32; public let pngData: Data }`
  - `public struct ParsedXcursor: Sendable { public let frames: [XcursorFrame]; public let nominalSize: UInt32 }`
  - `public enum XcursorParseError: Error, Equatable { case invalidMagic, truncatedHeader, truncatedTOC, truncatedChunk, invalidDimensions, imageEncodingFailed }`
  - `public enum XcursorParser { public static func parse(data: Data, preferredSize: UInt32 = 64) throws -> ParsedXcursor }`

- [ ] **Step 1: Scaffold `Package.swift` and write failing tests in `Tests/CursorStudioCoreTests/XcursorParserTests.swift`**
  Test cases:
  - `testAllSemanticRolesCover41MacOSIdentifiersAndHoverDragStates()`
  - `testParsesSingleFrameXcursorPreservingExactRGBAChannelsAndHotspot()` (construct synthetic `"Xcur"` binary with `2x2` known pixels `0xFFFF0000` red, `0xFF00FF00` green, `0xFF0000FF` blue, `0x80FFFFFF` 50% white; decode returned `pngData` via `NSBitmapImageRep` and assert exact R, G, B, A values)
  - `testSelectsPreferredHiDPISizeAndPreservesMultiFrameAnimationOrder()`
  - `testRejectsInvalidMagicAndTruncatedOffsetsSafely()` (Review Focus #1 & #3)

- [ ] **Step 2: Run `swift test --filter XcursorParserTests` to verify RED failure**
  Expected: FAIL (missing `CursorRole` / `XcursorParser` implementations).

- [ ] **Step 3: Implement `CursorRole.swift` and `XcursorParser.swift`**
  Use safe bounds-checked little-endian `UInt32` reads and `CGContext` / `CGDataProvider` with `CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue`, encoding each frame to PNG via `CGImageDestination`.

- [ ] **Step 4: Run `swift test --filter XcursorParserTests` to verify GREEN**
  Expected: PASS (0 failures).

- [ ] **Step 5: Commit Task 1**
  `git add Package.swift Sources/CursorStudioCore/CursorRole.swift Sources/CursorStudioCore/XcursorParser.swift Tests/CursorStudioCoreTests/XcursorParserTests.swift && git commit -m "feat(core): add 22-role macOS cursor mapping and pure-Swift Xcursor parser"`

---

### Task 2: `.cape` Theme Model, Plist Codec, Frame Resampler, and Xcursor Directory Converter

**Files:**
- Create: `Sources/CursorStudioCore/CapeTheme.swift`
- Create: `Sources/CursorStudioCore/CapeThemeCodec.swift`
- Test: `Tests/CursorStudioCoreTests/CapeThemeCodecTests.swift`

**Interfaces:**
- Consumes: `CursorRole`, `XcursorParser`, `ParsedXcursor`
- Produces:
  - `public struct CapeCursorDefinition: Codable, Equatable, Sendable { public var frameCount: Int; public var frameDuration: Double; public var hotSpotX: Double; public var hotSpotY: Double; public var pointsWide: Double; public var pointsHigh: Double; public var representations: [Data] }`
  - `public struct CapeTheme: Codable, Equatable, Identifiable, Sendable { public var id: String; public var name: String; public var author: String; public var version: Double; public var hiDPI: Bool; public var cursors: [String: CapeCursorDefinition] }`
  - `public enum CapeThemeCodec`:
    - `public static func decode(plistData: Data) throws -> CapeTheme`
    - `public static func encode(theme: CapeTheme) throws -> Data`
    - `public static func resampleFramesIfNeeded(_ def: CapeCursorDefinition, maxFrames: Int = 24) -> CapeCursorDefinition`
    - `public static func scaled(_ def: CapeCursorDefinition, scale: Double) -> CapeCursorDefinition`
    - `public static func convertXcursorDirectory(at cursorsDir: URL, id: String, name: String, author: String, basePointSize: Double = 28.0) throws -> CapeTheme`

- [ ] **Step 1: Write failing tests in `Tests/CursorStudioCoreTests/CapeThemeCodecTests.swift`**
  Test cases:
  - `testCapePlistRoundTripMatchesMousecapeSchemaKeys()` (`CapeName`, `Identifier`, `Cursors`, `PointsWide`, `HotSpotX`, `Representations`, etc.)
  - `testResamples60FrameSpinnerTo24FramesPreservingTotalRotationPeriod()` (Review Focus #2: `60` frames @ `0.02s` -> `24` frames @ `0.05s`, total `1.20s`)
  - `testScaledDefinitionScalesLogicalPointsAndClampsHotspotInsideBounds()` (Review Focus #4)
  - `testConvertsXcursorThemeDirectoryWithSymlinksIntoMultiSlotCapeTheme()`

- [ ] **Step 2: Run `swift test --filter CapeThemeCodecTests` to verify RED**
  Expected: FAIL.

- [ ] **Step 3: Implement `CapeTheme.swift` and `CapeThemeCodec.swift`**

- [ ] **Step 4: Run `swift test` to verify GREEN**
  Expected: PASS (all tests green).

- [ ] **Step 5: Commit Task 2**
  `git add Sources/CursorStudioCore/CapeTheme.swift Sources/CursorStudioCore/CapeThemeCodec.swift Tests/CursorStudioCoreTests/CapeThemeCodecTests.swift && git commit -m "feat(core): add Mousecape .cape plist codec, 24-frame resampler, and Xcursor converter"`

---

### Task 3: `SkyLightCursorBridge` and Crash-Safe `ThemeManager` (Backup / Apply / Scale / Restore)

**Files:**
- Create: `Sources/CursorStudioCore/SkyLightCursorBridge.swift`
- Create: `Sources/CursorStudioCore/ThemeManager.swift`
- Test: `Tests/CursorStudioCoreTests/ThemeManagerTests.swift`

**Interfaces:**
- Consumes: `CapeTheme`, `CapeCursorDefinition`, `CapeThemeCodec`, `CursorRole`
- Produces:
  - `public protocol CursorSystemBridge: Sendable`:
    - `var isAvailable: Bool { get }`
    - `func copyRegisteredCursor(identifier: String) -> CapeCursorDefinition?`
    - `func registerCursor(identifier: String, definition: CapeCursorDefinition) -> Bool`
    - `func resetSystemCoreCursors() -> Bool`
  - `public final class SkyLightCursorBridge: CursorSystemBridge, @unchecked Sendable` (dynamic `dlopen` of `SkyLight.framework` + `HIServices.framework`, decoding PNG `Data` representations into sRGB `CGImage` array and calling `CGSRegisterCursorWithImages`, plus `CoreCursorUnregisterAll` + `CoreCursorSet(cid, 0..<45)`)
  - `@MainActor public final class ThemeManager: ObservableObject`:
    - `@Published public private(set) var themes: [CapeTheme]`
    - `@Published public private(set) var appliedThemeID: String?`
    - `@Published public var cursorScale: Double`
    - `public func loadThemes(bundledDirectory: URL?, userDirectory: URL) throws`
    - `public func apply(theme: CapeTheme, scale: Double? = nil) throws`
    - `public func restoreSystemDefaults() throws`
    - `public func importTheme(from url: URL) throws -> CapeTheme` (supports `.cape` file, extracted `Xcursor` folder, or `.tar.xz`/`.tar.gz`/`.tar.bz2`/`.zip` archive via `/usr/bin/tar` or `/usr/bin/ditto`)

- [ ] **Step 1: Write failing tests in `Tests/CursorStudioCoreTests/ThemeManagerTests.swift`**
  Test cases:
  - `testFirstApplyPersistsSystemBackupOnceAndSecondApplyNeverOverwritesBackup()` (Review Focus #5 — using mock `CursorSystemBridge`)
  - `testRestoreSystemDefaultsReplaysPersistedBackupAndResetsCoreCursors()`
  - `testApplyingScaleMultiplierRegistersProportionallyScaledDefinitions()`
  - `testSkyLightBridgeResolvesLiveSymbolsAndCopiesSystemArrowNonDestructively()` (live read-only symbol & `copyRegisteredCursor(identifier: "com.apple.coregraphics.Arrow")` verification on macOS!)

- [ ] **Step 2: Run `swift test --filter ThemeManagerTests` to verify RED**
  Expected: FAIL.

- [ ] **Step 3: Implement `SkyLightCursorBridge.swift` and `ThemeManager.swift`**

- [ ] **Step 4: Run `swift test` to verify GREEN**
  Expected: PASS.

- [ ] **Step 5: Commit Task 3**
  `git add Sources/CursorStudioCore/SkyLightCursorBridge.swift Sources/CursorStudioCore/ThemeManager.swift Tests/CursorStudioCoreTests/ThemeManagerTests.swift && git commit -m "feat(core): add SkyLight dynamic cursor bridge and crash-safe ThemeManager"`

---

### Task 4: Cursor Pro Interactive Overlay State Machine (`OverlayStateEngine`)

**Files:**
- Create: `Sources/CursorStudioCore/OverlayStateEngine.swift`
- Test: `Tests/CursorStudioCoreTests/OverlayStateEngineTests.swift`

**Interfaces:**
- Produces:
  - `public enum HaloShape: String, CaseIterable, Codable, Sendable { case circle, squircle, diamond }`
  - `public enum MouseButtonKind: String, Codable, Sendable { case left, right, other }`
  - `public enum MagnifierModifier: String, CaseIterable, Codable, Sendable { case option, control, fn }`
  - `public enum MagnifierFilterMode: String, CaseIterable, Codable, Sendable { case smooth, pixelCrisp }`
  - `public struct RGBAColor: Codable, Equatable, Sendable { public var r, g, b, a: Double }`
  - `public struct OverlayConfiguration: Codable, Equatable, Sendable` (halo enabled/shape/radius/lineWidth/glow, normal/leftClick/rightClick/drag `RGBAColor`s, clickRipplesEnabled, dragTrailEnabled, autoHideEnabled, autoHideDelay, shakeToFindEnabled, magnifierEnabled, magnifierModifier, magnifierZoom, magnifierMode)
  - `public struct ClickRipple: Equatable, Sendable { public let id: UUID; public let button: MouseButtonKind; public let startTime: TimeInterval; public let duration: TimeInterval; public func progress(at now: TimeInterval) -> Double }`
  - `public struct OverlayRenderSnapshot: Equatable, Sendable` (`cursorLocation: CGPoint`, `haloOpacity: Double`, `pressScale: Double`, `attentionScale: Double`, `activeColor: RGBAColor`, `isDragging: Bool`, `activeRipples: [ClickRipple]`, `trailPoints: [CGPoint]`, `isMagnifierVisible: Bool`, `needsContinuousAnimationTicks: Bool`)
  - `public struct OverlayStateEngine: Sendable` (pure value-type state machine handling `handleMouseMoved(to:at:)`, `handleMouseDown(button:at:location:)`, `handleMouseDragged(to:at:)`, `handleMouseUp(button:at:)`, `handleModifierFlags(option:control:fn:at:)`, `snapshot(at:)`)

- [ ] **Step 1: Write failing tests in `Tests/CursorStudioCoreTests/OverlayStateEngineTests.swift`**
  Test cases:
  - `testLeftAndRightClicksSpawnDistinctRipplesAndCompressHalo()`
  - `testDragStateMorphsColorRecordsBoundedTrailAndClearsOnMouseUp()`
  - `testAutoHideFadesOutHaloAfterInactivityAndStopsTickRequirement()`
  - `testRapidShakeReversalsTriggerBegForAttentionPulse()`
  - `testModifierHoldTogglesMagnifierOnlyWhenEnabled()`

- [ ] **Step 2: Run `swift test --filter OverlayStateEngineTests` to verify RED**
  Expected: FAIL.

- [ ] **Step 3: Implement `OverlayStateEngine.swift`**

- [ ] **Step 4: Run `swift test` to verify GREEN**
  Expected: PASS.

- [ ] **Step 5: Commit Task 4**
  `git add Sources/CursorStudioCore/OverlayStateEngine.swift Tests/CursorStudioCoreTests/OverlayStateEngineTests.swift && git commit -m "feat(core): add Cursor Pro overlay state machine for halo, ripples, drag, shake, and magnifier"`

---

### Task 5: Fetch, Convert, and Verify 5 Popular Open-Source Cursor Themes

**Files:**
- Create: `Sources/ThemePackagerCLI/main.swift` (and update `Package.swift` executable target `ThemePackagerCLI` using `CursorStudioCore`)
- Create: `scripts/install_popular_themes.sh`
- Create/Generate: `Resources/Themes/*.cape` (5 pre-installed themes: `bibata-modern-ice.cape`, `bibata-modern-classic.cape`, `catppuccin-mocha-dark.cape`, `phinger-cursors-dark.cape`, `capitaine-cursors.cape`)
- Test: `Tests/CursorStudioCoreTests/BundledThemesVerificationTests.swift`

**Interfaces:**
- Consumes: `CapeThemeCodec.convertXcursorDirectory`, `CapeThemeCodec.encode`, `CapeThemeCodec.decode`, `CursorRole`
- Produces: 5 verified `.cape` theme bundles in `Resources/Themes/` covering `Arrow`, `PointingHand` (hover), `OpenHand`/`ClosedHand` (drag), `IBeam`, `NotAllowed`, `Copy`, `Resize*`, and multi-frame animated `Wait`/`Busy`.

- [ ] **Step 1: Write failing verification test `Tests/CursorStudioCoreTests/BundledThemesVerificationTests.swift`**
  Asserts that `Resources/Themes/` contains all 5 `.cape` files and that EVERY single bundled theme decodes cleanly, has non-empty PNG frames for `Arrow`, `PointingHand` (`com.apple.cursor.13`), `OpenHand` (`com.apple.cursor.12`), `ClosedHand` (`com.apple.cursor.11`), `IBeam` (`com.apple.coregraphics.IBeam`), `Forbidden` (`com.apple.cursor.3`), `Resize W-E` (`com.apple.cursor.19`), and multi-frame animated `Wait` (`com.apple.coregraphics.Wait` with `2 <= frameCount <= 24`).

- [ ] **Step 2: Run `swift test --filter BundledThemesVerificationTests` to verify RED**
  Expected: FAIL (bundled `.cape` files not generated yet).

- [ ] **Step 3: Implement `ThemePackagerCLI` & `scripts/install_popular_themes.sh`, download the 5 official GitHub release archives, and generate `Resources/Themes/*.cape`**

- [ ] **Step 4: Run `swift test` to verify GREEN**
  Expected: PASS (all 5 real themes verified across all core hover/drag/text/resize/animated cursor slots!).

- [ ] **Step 5: Commit Task 5**
  `git add Package.swift Sources/ThemePackagerCLI scripts/install_popular_themes.sh Resources/Themes Tests/CursorStudioCoreTests/BundledThemesVerificationTests.swift && git commit -m "feat(themes): bundle and verify 5 popular cursor themes (Bibata, Catppuccin, Phinger, Capitaine)"`

---

### Task 6: Native SwiftUI + AppKit Studio Application, Magnifier & Overlay Window, and `.app` Packaging

**Files:**
- Create: `Sources/CursorStudioApp/AppController.swift`
- Create: `Sources/CursorStudioApp/CursorOverlayWindowController.swift`
- Create: `Sources/CursorStudioApp/MagnifierCaptureService.swift`
- Create: `Sources/CursorStudioApp/Views/MainStudioView.swift`
- Create: `Sources/CursorStudioApp/Views/ThemeGalleryView.swift`
- Create: `Sources/CursorStudioApp/Views/EffectsLabView.swift`
- Create: `Sources/CursorStudioApp/Views/ActionPlaygroundView.swift`
- Create: `Sources/CursorStudioApp/Views/MenuBarControlView.swift`
- Create: `Sources/CursorStudioApp/CursorStudioApp.swift`
- Create: `scripts/build_app.sh`

**Interfaces:**
- Consumes: `ThemeManager`, `CapeTheme`, `CursorRole`, `OverlayStateEngine`, `OverlayConfiguration`
- Produces:
  - Native macOS app binary `CursorStudioApp` and standalone signed (ad-hoc `codesign --force --deep -s -`) app bundle `dist/CursorStudioPro.app` (also copied/installed ready to open in `/Volumes/mac_T7/worksp/cursor_swift/dist/CursorStudioPro.app` and user themes pre-installed in `~/Library/Application Support/CursorStudioPro/Themes/`).

- [ ] **Step 1: Implement `MagnifierCaptureService.swift` (`SCScreenshotManager.captureImage(in:)`) and `CursorOverlayWindowController.swift` (`sharingType = .none`, `ignoresMouseEvents = true`, 60/120Hz active timer + 0% CPU idle sleep, CoreGraphics rendering of Circle/Squircle/Diamond halo, ripples, drag trail, and magnifier lens)**

- [ ] **Step 2: Implement `AppController.swift` (`NSEvent` global + local monitors, `UserDefaults` persistence, theme apply/restore orchestration, drag-and-drop theme import)**

- [ ] **Step 3: Implement polished macOS Studio UI (`MainStudioView`, `ThemeGalleryView` with animated frame preview, `EffectsLabView`, `ActionPlaygroundView` testing Hover/Drag/Text/Forbidden/Resize/Wait live, and `MenuBarControlView`)**

- [ ] **Step 4: Create `scripts/build_app.sh` generating `dist/CursorStudioPro.app` (with `Info.plist`, custom vector `.icns` icon, bundled `Resources/Themes/*.cape`, and ad-hoc `codesign`), build in Release mode (`swift build -c release`), and run full `swift test` + live `.app` smoke test**
  Expected: `swift test` 100% PASS, `scripts/build_app.sh` exits 0, `dist/CursorStudioPro.app` launches cleanly and `SkyLight` round-trip apply + restore succeeds without errors.

- [ ] **Step 5: Commit Task 6 and run independent `code-reviewer` subagent check**
  `git add Sources/CursorStudioApp scripts/build_app.sh .gitignore && git commit -m "feat(app): build native SwiftUI+AppKit CursorStudio Pro app and .app bundle packager"`
