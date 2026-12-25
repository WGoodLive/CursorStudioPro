import AppKit
import Combine
import CursorStudioCore
import Foundation

@MainActor
final class AppController: ObservableObject {
    let themeManager: ThemeManager
    let magnifierService = MagnifierCaptureService()
    private let launchAtLoginService = LaunchAtLoginService()

    @Published var overlayConfig: OverlayConfiguration {
        didSet {
            if overlayConfig.magnifierEnabled && !magnifierService.hasScreenCapturePermission {
                hasScreenCaptureAccess = magnifierService.requestPermission()
                if !hasScreenCaptureAccess {
                    overlayConfig.magnifierEnabled = false
                    showBanner("请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中授权 CursorStudio Pro 后再开启放大镜", isError: false)
                }
            }
            var effective = overlayConfig
            if !hasScreenCaptureAccess {
                effective.magnifierEnabled = false
            }
            overlayEngine.configuration = effective
            scheduleSaveOverlayConfig()
            refreshOverlayFrame()
        }
    }
    @Published var statusBanner: String?
    @Published var isErrorBanner: Bool = false
    @Published var hasScreenCaptureAccess: Bool = false
    @Published var launchAtLoginEnabled: Bool = false
    @Published var launchAtLoginRequiresApproval: Bool = false
    @Published var selectedTab: StudioTab = .themes
    @Published var inspectedTheme: CapeTheme?
    @Published var isDropTargeted: Bool = false

    private var overlayEngine: OverlayStateEngine
    private let overlayWindow = CursorOverlayWindowController()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var terminationObserver: NSObjectProtocol?
    private var scaleDebounceTask: Task<Void, Never>?
    private var configSaveDebounceTask: Task<Void, Never>?
    private let storageDir: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("CursorStudioPro", isDirectory: true)
        self.storageDir = dir

        let hasCapturePerm = CGPreflightScreenCaptureAccess()
        var savedConfig = Self.loadOverlayConfig(from: dir) ?? OverlayConfiguration()
        if !hasCapturePerm {
            savedConfig.magnifierEnabled = false
        }

        self.overlayConfig = savedConfig
        self.overlayEngine = OverlayStateEngine(configuration: savedConfig)
        self.themeManager = ThemeManager(bridge: SkyLightCursorBridge(), storageDirectory: dir)
        self.hasScreenCaptureAccess = hasCapturePerm
        self.launchAtLoginEnabled = launchAtLoginService.isEnabled
        self.launchAtLoginRequiresApproval = launchAtLoginService.requiresApproval

        overlayWindow.setTickHandler { [weak self] in
            self?.refreshOverlayFrame()
        }

        reloadThemeLibrary()
        themeManager.applySavedThemeIfNeeded()
        installEventMonitors()

        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.shutdown()
            }
        }

        let now = ProcessInfo.processInfo.systemUptime
        overlayEngine.handleMouseMoved(to: NSEvent.mouseLocation, at: now)
        refreshOverlayFrame()
    }

    var configFileURL: URL {
        storageDir.appendingPathComponent("OverlayConfig.json")
    }

    func shutdown() {
        scaleDebounceTask?.cancel()
        configSaveDebounceTask?.cancel()
        saveOverlayConfigNow()
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let terminationObserver {
            NotificationCenter.default.removeObserver(terminationObserver)
            self.terminationObserver = nil
        }
        overlayWindow.shutdown()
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
        scaleDebounceTask?.cancel()
        scaleDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled, let self else { return }
            self.themeManager.savePersistedState()
            if let activeID = self.themeManager.appliedThemeID,
               let activeTheme = self.themeManager.themes.first(where: { $0.id == activeID }) {
                try? self.themeManager.apply(theme: activeTheme, scale: newScale)
            }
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
        showBanner("正在解析并转换主题「\(url.lastPathComponent)」…", isError: false)
        Task { @MainActor in
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }

            let parsedResult = await Task.detached(priority: .userInitiated) {
                Result { try ThemeManager.parseExternalThemeSource(at: url) }
            }.value

            switch parsedResult {
            case .failure:
                showBanner("导入主题失败：请拖入有效的 .cape 文件或 Xcursor 主题压缩包/目录", isError: true)
            case .success(let imported):
                do {
                    try themeManager.persistImportedTheme(imported)
                    try themeManager.apply(theme: imported)
                    showBanner("成功导入并启用主题「\(imported.name)」", isError: false)
                } catch {
                    showBanner("主题已导入但应用到系统时出错：\(error)", isError: true)
                }
            }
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
            showBanner("局部放大镜已就绪，\(overlayConfig.magnifierModifier.displayName) 即可呼出", isError: false)
        } else {
            showBanner("请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中勾选允许 CursorStudio Pro", isError: false)
        }
    }

    func refreshPermissionState() {
        hasScreenCaptureAccess = magnifierService.hasScreenCapturePermission
    }

    func refreshLaunchAtLoginState() {
        launchAtLoginEnabled = launchAtLoginService.isEnabled
        launchAtLoginRequiresApproval = launchAtLoginService.requiresApproval
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try launchAtLoginService.setEnabled(enabled)
            refreshLaunchAtLoginState()
            if enabled {
                if launchAtLoginRequiresApproval {
                    showBanner("已提交开机自启，请在「系统设置 → 通用 → 登录项」中允许 CursorStudio Pro", isError: false)
                } else {
                    showBanner("已开启开机自动启动", isError: false)
                }
            } else {
                showBanner("已关闭开机自动启动", isError: false)
            }
        } catch {
            refreshLaunchAtLoginState()
            showBanner("设置开机自启失败：\(error.localizedDescription)", isError: true)
        }
    }

    func openLoginItemsSettings() {
        launchAtLoginService.openSystemLoginItemsSettings()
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
            let eventType = event.type
            let flags = event.modifierFlags
            let loc = NSEvent.mouseLocation
            let now = ProcessInfo.processInfo.systemUptime

            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.processCapturedEvent(type: eventType, flags: flags, location: loc, timestamp: now)
                }
            } else {
                Task { @MainActor in
                    self?.processCapturedEvent(type: eventType, flags: flags, location: loc, timestamp: now)
                }
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let loc = NSEvent.mouseLocation
            let now = ProcessInfo.processInfo.systemUptime
            self?.processCapturedEvent(type: event.type, flags: event.modifierFlags, location: loc, timestamp: now)
            return event
        }
    }

    private func processCapturedEvent(
        type: NSEvent.EventType,
        flags: NSEvent.ModifierFlags,
        location loc: CGPoint,
        timestamp now: TimeInterval
    ) {
        switch type {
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
            overlayEngine.handleModifierFlags(
                option: flags.contains(.option),
                control: flags.contains(.control),
                fn: flags.contains(.function),
                at: now
            )
        default:
            break
        }

        refreshOverlayFrame(at: now)
    }

    private func refreshOverlayFrame(at timestamp: TimeInterval? = nil) {
        let now = timestamp ?? ProcessInfo.processInfo.systemUptime
        let snap = overlayEngine.snapshot(at: now)

        if snap.isMagnifierVisible && hasScreenCaptureAccess {
            let sourceDiameter = CGFloat((overlayConfig.magnifierRadius * 2.0) / max(1.1, overlayConfig.magnifierZoom))
            magnifierService.captureAround(
                appKitScreenPoint: snap.cursorLocation,
                sourceDiameterPoints: sourceDiameter
            ) { [weak self] img in
                guard let self else { return }
                let tickNow = ProcessInfo.processInfo.systemUptime
                let updated = self.overlayEngine.snapshot(at: tickNow)
                self.overlayWindow.render(
                    snapshot: updated,
                    configuration: self.overlayConfig,
                    now: tickNow,
                    magnifierImage: img
                )
            }
        } else {
            magnifierService.clear()
        }

        overlayWindow.render(
            snapshot: snap,
            configuration: overlayConfig,
            now: now,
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

    private func scheduleSaveOverlayConfig() {
        configSaveDebounceTask?.cancel()
        configSaveDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.saveOverlayConfigNow()
        }
    }

    private func saveOverlayConfigNow() {
        try? FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(overlayConfig) {
            try? data.write(to: configFileURL, options: .atomic)
        }
    }
}
