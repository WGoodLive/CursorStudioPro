# CursorStudio Pro — Native macOS Custom Cursor & Interactive Effects Design Spec

## 1. Intent & Why

Build a 100% native macOS application (**CursorStudio Pro**) in Swift (`SwiftUI + AppKit + CoreGraphics`) that fuses two distinct capabilities macOS users previously needed separate tools for:

1. **Zero-Lag System-Wide Cursor Themes** (covering 20+ mouse actions/states: normal arrow, link hover `PointingHand`, draggable hover `OpenHand`, active dragging `ClosedHand`, drag copy/alias/forbidden, horizontal/vertical text `IBeam`, 8-direction window resize, crosshair, zoom, and multi-frame animated `Wait`/`Busy` spinners), pre-bundled with **5 top-starred open-source cursor themes** (`Bibata Modern Ice`, `Bibata Modern Classic`, `Catppuccin Mocha Dark`, `Phinger Cursors`, `Capitaine Cursors`) plus drag-and-drop import for `.cape` and `Xcursor` packs.
2. **Mac Cursor Pro-Inspired Interactive Overlay Engine**: real-time click-through cursor halo (`Circle`, `Squircle`, `Diamond`), semantic left/right/middle click animations (ripples + perspective/elastic press), active drag highlight & trail, idle auto-hide, rapid-shake "Beg for Attention" cursor finder, and an optional modifier-key screen magnifier (`Smooth` vs `Pixel-Crisp`) powered by `ScreenCaptureKit`.

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- **Build & run natively via Command Line Tools (`Swift 6.4+`, `arm64-apple-macosx15.0+`)** using Swift Package Manager (`Package.swift`) and a reproducible `.app` bundle packager (`scripts/build_app.sh`), requiring no full `Xcode.app` installation.
- **Hardware-cursor latency for themes**: Register custom cursor frames directly with WindowServer via `SkyLight.framework` (`CGSRegisterCursorWithImages`) and restore cleanly via `HIServices` (`CoreCursorUnregisterAll` + `CoreCursorSet`) plus persistent backup of `com.apple.coregraphics.*` default cursors.
- **Full mouse action coverage**: Map themes across 21 semantic cursor roles covering 41 macOS cursor identifiers (`com.apple.coregraphics.*` and `com.apple.cursor.*`), plus live click/right-click/drag animations via the overlay engine.
- **Zero mandatory TCC lockouts on first launch**: Use `NSEvent.addGlobalMonitorForEvents` + `addLocalMonitorForEvents` for mouse move, click, drag, and modifier-key monitoring so halos, click ripples, drag trails, shake-to-find, and theme switching work immediately without forcing Accessibility or Screen Recording prompts. Screen Recording is only requested on demand if the user explicitly enables the Magnifier module.
- **Interactive Test Sandbox inside the app**: Include an interactive "Action Playground" card inside the main window where the user can immediately test Hover Link (`pointingHand`), Text Input (`iBeam`), Drag Card (`openHand` -> `closedHand`), Forbidden Zone (`notAllowed`), Resize Split, Left/Right Click ripples, and Animated Wait Spinner.

### Non-Goals
- Modifying SIP-protected system files on disk (`/System/Library/...`). All cursor overrides happen strictly in user-space WindowServer memory and can be reverted in one click.
- Building a pixel-by-pixel bitmap drawing editor from scratch (users can import any `.cape` or `Xcursor` theme directory/archive and adjust scale `0.8x`–`2.5x`).

### Anti-Goals (Failure Modes Even If Technically Functional)
- **Ghost double-cursors or jelly input lag**: Never hide the hardware cursor to draw a fake cursor sprite in an overlay window.
- **Unrecoverable system cursors**: Applying a theme without first persisting the original `com.apple.coregraphics.*` cursor images to `~/Library/Application Support/CursorStudioPro/SystemCursorBackup.cape` is forbidden. Even after app quit/relaunch, clicking "恢复系统默认" must restore genuine native macOS pointers.
- **Hall-of-mirrors magnifier feedback**: The overlay window must set `window.sharingType = .none` so `SCScreenshotManager.captureImage(in:)` never captures the halo or magnifier itself.
- **Idle CPU drain**: When the pointer is stationary and idle auto-hide completes with no active animations, the overlay render timer must pause (`0%` idle CPU).

## 3. Environment & Constraints

- **Target OS**: macOS 15.0+ (verified on host `macOS 27.2.1`, Apple Silicon `arm64`, Swift `6.4.2`).
- **SkyLight frame limit**: `CGSRegisterCursorWithImages` accepts `1...24` frames per animated cursor. Animated Xcursor files with `> 24` frames (e.g., 60-frame spinners) must be evenly resampled to `24` frames while scaling `frameDuration` proportionally (`totalDuration / 24`) to preserve exact rotation period.
- **Accessibility pointer tint note**: Custom macOS Accessibility pointer fill/outline colors override `CGSRegisterCursorWithImages`; the UI surfaces a clear one-line tip if needed.

## 4. Approaches Considered

1. **Selected — Hybrid Dual-Engine (`SkyLight` WindowServer Cursor Registry + `Cursor Pro` Click-Through `NSWindow` Overlay)**:
   - *Pros*: Hardware-level zero-lag cursor icons across all apps/browsers with genuine OS hover/drag/text/resize detection, combined with 120Hz click ripples, squircle halos, drag trails, shake-to-find, and magnifier.
   - *Cons*: Coordinates two subsystems (`ThemeApplier` + `OverlayController`).
2. **Rejected — Pure Transparent Window Fake-Cursor Sprite**:
   - *Why rejected*: macOS prevents background apps from reliably hiding the hardware cursor over other apps (causing double pointers), introduces 1–2 frames of lag, and cannot detect DOM link hover states inside browsers.
3. **Rejected — Pure Static `SkyLight` Changer Only (Mousecape Clone)**:
   - *Why rejected*: macOS has no distinct WindowServer cursor ID for left/right mouse click press, missing the core *Mac Cursor Pro* visual feedback philosophy requested by the user.

## 5. Architecture & Component Design

### 5.1 Module Split (`Package.swift`)
- **`CursorStudioCore` (Library Target — 100% unit-tested via `swift test`)**:
  - `CursorRole.swift`: Enum `CursorRole` (21 semantic actions: `arrow`, `pointingHand`, `openHand`, `closedHand`, `iBeam`, `wait`, `busy`, `notAllowed`, `dragCopy`, `dragAlias`, `move`, `contextualMenu`, `help`, `crosshair`, `cell`, `zoomIn`, `zoomOut`, `poof`, `resizeHorizontal`, `resizeVertical`, `resizeNWSE`, `resizeNESW` — 22 cases) mapping both to macOS `SkyLight`/`HIServices` cursor IDs (41 identifiers) and X11/Freedesktop Xcursor filename aliases.
  - `XcursorParser.swift`: Pure-Swift binary parser for X11 `Xcursor` files (`"Xcur"` magic `0x72756358`), grouping image chunks by nominal `subtype` size, selecting highest HiDPI resolution (preferring `64` or `48` or largest available), preserving multi-frame animation sequence & `delay` (ms), and decoding premultiplied `0xAARRGGBB` little-endian pixels into `CGImage` + PNG `Data`.
  - `CapeTheme.swift` & `CapeThemeCodec.swift`: Codable/Plist data model compatible with Mousecape `.cape` dictionaries (`CapeName`, `Author`, `Identifier`, `CapeVersion`, `HiDPI`, `Cursors` -> `FrameCount`, `FrameDuration`, `HotSpotX`, `HotSpotY`, `PointsWide`, `PointsHigh`, `Representations`), plus `XcursorThemeConverter` that converts an extracted Xcursor theme folder into a ready-to-apply `CapeTheme` (with `<= 24` frame resampling and proportional logical-point hotspot scaling).
  - `SkyLightBridge.swift`: Protocol `CursorSystemApplying` + live `SkyLightCursorBridge` (`dlopen` on `SkyLight.framework` and `HIServices.framework`), plus `ThemeManager` handling persistent first-run backup (`SystemCursorBackup.cape`), applying any `CapeTheme` with configurable scale multiplier (`0.8x...2.5x`), left-handed optional flip, and full native restoration.
  - `OverlayStateEngine.swift`: Pure deterministic state machine driving Cursor Pro visual effects:
    - Halo configuration (`HaloShape`: `.circle`, `.squircle`, `.diamond`; radius, stroke width, primary/secondary/drag RGBA colors, glow opacity).
    - Click feedback (`MouseButtonKind`: `.left`, `.right`, `.other` -> spawns timed `ClickRipple` rings and spring-damped press compression factor).
    - Drag feedback (`isDragging` morphs halo color/scale and maintains a bounded `DragTrailPoint` ring buffer that decays smoothly).
    - Smart behaviors: Idle Auto-Hide (`idleTimeoutSeconds`, smooth opacity fade to `0`) and Shake-to-Find ("Beg for Attention": detects `>= 4` horizontal/vertical velocity sign reversals exceeding speed threshold within `0.6s`, triggering an attention pulse multiplier `2.4x`).
    - Magnifier state (`isMagnifierActive` toggled by configurable modifier key `.fn`, `.option`, `.control`, zoom `1.5x...10x`, `.smooth` vs `.pixelCrisp` interpolation).
- **`ThemeImporterCLI` (Executable Helper / Build Tool)** or `scripts/fetch_themes.py` + `CursorStudioCore` test verification:
  - Fetches official release archives for the **5 bundled popular cursor themes**:
    1. **Bibata Modern Ice** (`ful1e5/Bibata_Cursor` v2.0.7)
    2. **Bibata Modern Classic** (`ful1e5/Bibata_Cursor` v2.0.7)
    3. **Catppuccin Mocha Dark** (`catppuccin/cursors` v2.0.0)
    4. **Phinger Cursors Dark** (`phisch/phinger-cursors` v2.2)
    5. **Capitaine Cursors** (`sainnhe/capitaine-cursors` r5)
  - Converts and embeds them into `Resources/Themes/*.cape` so the app launches with all 5 themes pre-installed offline!
- **`CursorStudioApp` (Executable macOS App Target)**:
  - `AppMain.swift` & `AppController.swift`: `@MainActor` observable coordinator connecting `ThemeManager`, `CursorOverlayWindowController`, `GlobalEventMonitor`, and `UserDefaults` persistence (re-applies active theme on launch if enabled).
  - `CursorOverlayWindowController.swift` & `OverlayRenderView.swift`: Borderless `380x380` click-through `NSWindow` (`ignoresMouseEvents = true`, `sharingType = .none`, `level = .screenSaver`, `.canJoinAllSpaces`, `.fullScreenAuxiliary`) centered on `NSEvent.mouseLocation`, drawing vector halo, click ripples, drag trail, shake-pulse, and `SCScreenshotManager` magnifier lens via CoreGraphics / SwiftUI Canvas, sleeping automatically at `0%` CPU when idle.
  - `MainStudioView.swift` & `MenuBarView.swift`: Polished native macOS translucent sidebar + detail UI:
    1. **主题工坊 (Theme Gallery)**: Grid of installed themes showing animated & multi-action cursor previews (`Arrow`, `Hover Hand`, `Open/Closed Drag`, `IBeam`, `Resize`, `Animated Wait`), scale slider (`0.8x`–`2.5x`), one-click Apply, one-click Restore System Default, and Drag-and-Drop / File Picker import for `.cape` or `Xcursor` theme folders/tarballs/zips.
    2. **Cursor Pro 动效实验室 (Effects Lab)**: Halo toggle, shape picker (`圆形` / `超椭圆 Squircle` / `菱形`), colors for Normal / Left Click / Right Click / Drag, click ripple & drag trail toggles, Auto-Hide timeout slider, and Shake-to-Find toggle.
    3. **局部放大镜 (Magnifier)**: Optional toggle, modifier key selector (`Option ⌥`, `Control ⌃`, `Fn`), zoom factor (`2x`–`8x`), Smooth vs Pixel-Crisp mode, and clear Screen Recording permission status badge.
    4. **动作演练场 (Action Playground)**: Built-in interactive test strip inside the app to hover links, type text, drag cards, hover forbidden targets, resize handles, and trigger wait cursors immediately.
