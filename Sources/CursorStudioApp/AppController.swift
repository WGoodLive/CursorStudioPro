import AppKit
import Combine
import CursorStudioCore
import Foundation

@MainActor
final class AppController: ObservableObject {
    let themeManager: ThemeManager
    let magnifierService = MagnifierCaptureService()

    @Published var overlayConfig: OverlayConfiguration {
        didSet {
            overlayEngine.configuration = overlayConfig
            saveOverlayConfig()
            refreshOverlayFrame()
        }
    }
    @Published var statusBanner: String?
    @Published var isErrorBanner: Bool = false
    @Published var hasScreenCaptureAccess: Bool = false
    @Published var selectedTab: StudioTab = .themes
    @Published var inspectedTheme: CapeTheme?
    @Published var isDropTargeted: Bool = false

    private var overlayEngine: OverlayStateEngine
    private let overlayWindow = CursorOverlayWindowController()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private let storageDir: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("CursorStudioPro", isDirectory: true)
        self.storageDir = dir

        let savedConfig = Self.loadOverlayConfig(from: dir) ?? OverlayConfiguration()
        self.overlayConfig = savedConfig
        self.overlayEngine = OverlayStateEngine(configuration: savedConfig)
        self.themeManager = ThemeManager(bridge: SkyLightCursorBridge(), storageDirectory: dir)
        self.hasScreenCaptureAccess = magnifierService.hasScreenCapturePermission

        overlayWindow.setTickHandler { [weak self] in
            self?.refreshOverlayFrame()
        }

        reloadThemeLibrary()
        themeManager.applySavedThemeIfNeeded()
        installEventMonitors()

        // Seed initial cursor position
        let now = ProcessInfo.processInfo.systemUptime
        overlayEngine.handleMouseMoved(to: NSEvent.mouseLocation, at: now)
        refreshOverlayFrame()
    }

    var configFileURL: URL {
        storageDir.appendingPathComponent("OverlayConfig.json")
    }

    func reloadThemeLibrary() {
        let bundled = Self.resolveBundledThemesDirectory()
        do {
            try themeManager.loadThemes(bundledDirectory: bundled)
        } catch {
            showBanner("加载主题库失败：\(error.localizedDescription)", isError: true)
        }
    }

    func applyTheme(_ theme: CapeTheme) {
        do {
            try themeManager.apply(theme: theme, scale: themeManager.cursorScale)
            showBanner("已应用主题「\(theme.name)」（覆盖 \(theme.cursors.count) 个系统动作槽位）", isError: false)
        } catch {
            showBanner("应用主题失败：\(error)", isError: true)
        }
    }

    func updateCursorScale(_ newScale: Double) {
        themeManager.cursorScale = newScale
        themeManager.savePersistedState()
        if let activeID = themeManager.appliedThemeID,
           let activeTheme = themeManager.themes.first(where: { $0.id == activeID }) {
            try? themeManager.apply(theme: activeTheme, scale: newScale)
        }
    }

    func restoreNativeCursors() {
        do {
            try themeManager.restoreSystemDefaults()
            showBanner("已无损恢复 macOS 系统原生鼠标指针", isError: false)
        } catch {
            showBanner("恢复默认指针失败：\(error)", isError: true)
        }
    }

    func importThemeFromURL(_ url: URL) {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let imported = try themeManager.importTheme(from: url)
            try themeManager.apply(theme: imported)
            showBanner("成功导入并启用主题「\(imported.name)」", isError: false)
        } catch {
            showBanner("导入主题失败：请拖入 .cape 文件或 Xcursor 主题压缩包/目录", isError: true)
        }
    }

    func pulseFindMyCursor() {
        overlayEngine.triggerAttentionPulse(at: ProcessInfo.processInfo.systemUptime)
        refreshOverlayFrame()
    }

    func requestMagnifierPermissionAndEnable() {
        let granted = magnifierService.requestPermission()
        hasScreenCaptureAccess = magnifierService.hasScreenCapturePermission || granted
        if hasScreenCaptureAccess {
            overlayConfig.magnifierEnabled = true
            showBanner("局部放大镜已就绪，按住 \(overlayConfig.magnifierModifier.displayName) 即可呼出", isError: false)
        } else {
            overlayConfig.magnifierEnabled = true
            showBanner("请在「系统设置 -> 隐私与安全性 -> 录屏与系统录音」中勾选允许 CursorStudio Pro", isError: false)
        }
    }

    func refreshPermissionState() {
        hasScreenCaptureAccess = magnifierService.hasScreenCapturePermission
    }

    // MARK: - Event Monitoring

    private func installEventMonitors() {
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDown,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseUp,
            .otherMouseDown,
            .otherMouseUp,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged,
            .flagsChanged
        ]

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            Task { @MainActor in
                self?.processEvent(event)
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.processEvent(event)
            return event
        }
    }

    private func processEvent(_ event: NSEvent) {
        let now = ProcessInfo.processInfo.systemUptime
        let loc = NSEvent.mouseLocation

        switch event.type {
        case .mouseMoved:
            overlayEngine.handleMouseMoved(to: loc, at: now)
        case .leftMouseDown:
            overlayEngine.handleMouseDown(button: .left, location: loc, at: now)
        case .rightMouseDown:
            overlayEngine.handleMouseDown(button: .right, location: loc, at: now)
        case .otherMouseDown:
            overlayEngine.handleMouseDown(button: .other, location: loc, at: now)
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            overlayEngine.handleMouseDragged(to: loc, at: now)
        case .leftMouseUp:
            overlayEngine.handleMouseUp(button: .left, location: loc, at: now)
        case .rightMouseUp:
            overlayEngine.handleMouseUp(button: .right, location: loc, at: now)
        case .otherMouseUp:
            overlayEngine.handleMouseUp(button: .other, location: loc, at: now)
        case .flagsChanged:
            let flags = event.modifierFlags
            overlayEngine.handleModifierFlags(
                option: flags.contains(.option),
                control: flags.contains(.control),
                fn: flags.contains(.function),
                at: now
            )
        default:
            break
        }

        refreshOverlayFrame()
    }

    private func refreshOverlayFrame() {
        let now = ProcessInfo.processInfo.systemUptime
        let snap = overlayEngine.snapshot(at: now)

        if snap.isMagnifierVisible {
            let sourceDiameter = CGFloat((overlayConfig.magnifierRadius * 2.0) / max(1.1, overlayConfig.magnifierZoom))
            magnifierService.captureAround(
                appKitScreenPoint: snap.cursorLocation,
                sourceDiameterPoints: sourceDiameter
            ) { [weak self] img in
                guard let self else { return }
                let updated = self.overlayEngine.snapshot(at: ProcessInfo.processInfo.systemUptime)
                self.overlayWindow.render(
                    snapshot: updated,
                    configuration: self.overlayConfig,
                    magnifierImage: img
                )
            }
        } else {
            magnifierService.clear()
        }

        overlayWindow.render(
            snapshot: snap,
            configuration: overlayConfig,
            magnifierImage: magnifierService.latestImage
        )
    }

    // MARK: - Persistence & Resource Lookup

    private func showBanner(_ text: String, isError: Bool) {
        statusBanner = text
        isErrorBanner = isError
    }

    private static func resolveBundledThemesDirectory() -> URL? {
        let fm = FileManager.default
        if let bundleThemes = Bundle.main.resourceURL?.appendingPathComponent("Themes", isDirectory: true),
           fm.fileExists(atPath: bundleThemes.path) {
            return bundleThemes
        }
        // Fallback for `swift run` during development
        let execDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/Themes"),
            execDir.appendingPathComponent("../../../Resources/Themes").standardizedFileURL
        ]
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }

    private static func loadOverlayConfig(from dir: URL) -> OverlayConfiguration? {
        let url = dir.appendingPathComponent("OverlayConfig.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(OverlayConfiguration.self, from: data)
    }

    private func saveOverlayConfig() {
        try? FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(overlayConfig) {
            try? data.write(to: configFileURL, options: .atomic)
        }
    }
}
