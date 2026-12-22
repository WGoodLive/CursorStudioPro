import AppKit
import CursorStudioCore
import SwiftUI
import UniformTypeIdentifiers

struct ThemeGalleryView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var themeManager: ThemeManager

    private let columns = [
        GridItem(.adaptive(minimum: 340, maximum: 460), spacing: 16)
    ]

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    accessibilityNoticeCard

                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(themeManager.themes) { theme in
                            ThemeCardView(
                                theme: theme,
                                isApplied: themeManager.appliedThemeID == theme.id,
                                onApply: { controller.applyTheme(theme) },
                                onInspect: { controller.inspectedTheme = theme }
                            )
                        }
                    }
                }
                .padding(20)
            }
        }
        .overlay {
            if controller.isDropTargeted {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .background(Color.accentColor.opacity(0.08))
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.down.on.square.fill")
                                .font(.system(size: 36))
                                .foregroundStyle(Color.accentColor)
                            Text("松开即可导入并安装鼠标主题 (.cape / Xcursor 压缩包或目录)")
                                .font(.headline)
                        }
                    }
                    .padding(12)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $controller.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .sheet(item: $controller.inspectedTheme) { (theme: CapeTheme) in
            ThemeAllRolesSheet(theme: theme) {
                controller.applyTheme(theme)
            }
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(themeManager.appliedThemeID == nil ? Color.secondary : Color.green)
                        .frame(width: 9, height: 9)
                    Text(activeThemeSummary)
                        .font(.headline)
                }
                Text("已内置 \(themeManager.themes.count) 套高人气 Retina 主题 · 支持拖拽导入 .cape 与 GitHub Xcursor 主题包")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 8) {
                Text("指针尺寸 \(String(format: "%.2f×", themeManager.cursorScale))")
                    .font(.subheadline.monospacedDigit())
                    .frame(width: 108, alignment: .trailing)
                Slider(
                    value: Binding(
                        get: { themeManager.cursorScale },
                        set: { controller.updateCursorScale($0) }
                    ),
                    in: 0.80...2.20,
                    step: 0.05
                )
                .frame(width: 130)
            }

            Button {
                openImportPanel()
            } label: {
                Label("导入主题", systemImage: "plus.circle")
            }

            Button(role: .destructive) {
                controller.restoreNativeCursors()
            } label: {
                Label("恢复系统默认", systemImage: "arrow.counterclockwise")
            }
            .disabled(themeManager.appliedThemeID == nil)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.bar)
    }

    private var accessibilityNoticeCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text("SkyLight 硬件光标层零延迟渲染")
                    .font(.subheadline.weight(.semibold))
                Text("主题直接注册至 macOS WindowServer，全局所有 App 与网页的悬停、拖拽、文本、缩放与旋转加载均零延迟生效。若曾在「系统设置 → 辅助功能 → 显示 → 指针」修改过指针填充色，请点击“重置颜色”以免系统覆盖自定义贴图。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("启动时自动挂载上次主题", isOn: Binding(
                get: { themeManager.reapplyOnLaunch },
                set: {
                    themeManager.reapplyOnLaunch = $0
                    themeManager.savePersistedState()
                }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private var activeThemeSummary: String {
        if let id = themeManager.appliedThemeID,
           let theme = themeManager.themes.first(where: { $0.id == id }) {
            return "当前主题：\(theme.name)"
        }
        return "当前主题：macOS 系统原生指针"
    }

    private func openImportPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "选择 Mousecape (.cape) 文件，或 Xcursor 主题文件夹 / .tar.xz / .tar.gz / .tar.bz2 / .zip 压缩包"
        if panel.runModal() == .OK, let url = panel.url {
            controller.importThemeFromURL(url)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else {
                return
            }
            Task { @MainActor in
                controller.importThemeFromURL(url)
            }
        }
        return true
    }
}

// MARK: - Individual Theme Card

private struct ThemeCardView: View {
    let theme: CapeTheme
    let isApplied: Bool
    let onApply: () -> Void
    let onInspect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(theme.name)
                            .font(.headline)
                        if isApplied {
                            Text("使用中")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.green.opacity(0.2)))
                                .foregroundStyle(.green)
                        }
                    }
                    Text("作者：\(theme.author) · 已映射 \(theme.cursors.count) 个系统槽位")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("全部动作") {
                    onInspect()
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }

            // 8-action preview grid (with live animated Wait spinner!)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(CursorRole.previewRoles, id: \.rawValue) { role in
                    CursorPreviewCell(definition: theme.definition(for: role), label: role.shortLabel)
                }
            }

            HStack {
                Button {
                    onApply()
                } label: {
                    HStack {
                        Image(systemName: isApplied ? "checkmark.circle.fill" : "wand.and.stars")
                        Text(isApplied ? "重新应用当前主题" : "一键启用此主题")
                            .fontWeight(.medium)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(isApplied ? .green : .accentColor)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(
                    isApplied ? Color.green.opacity(0.8) : Color.primary.opacity(0.08),
                    lineWidth: isApplied ? 2.0 : 1.0
                )
        )
    }
}

struct CursorPreviewCell: View {
    let definition: CapeCursorDefinition?
    let label: String

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.primary.opacity(0.06),
                                Color.primary.opacity(0.12)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: 46)

                if let def = definition, !def.representations.isEmpty {
                    AnimatedCursorFrameView(definition: def)
                        .frame(width: 30, height: 30)
                } else {
                    Image(systemName: "questionmark.dashed")
                        .foregroundStyle(.tertiary)
                }
            }
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

@MainActor
private enum DecodedCursorFrameCache {
    private static var cache: [Int: [NSImage]] = [:]

    static func images(for definition: CapeCursorDefinition) -> [NSImage] {
        var hasher = Hasher()
        hasher.combine(definition.representations.count)
        if let first = definition.representations.first {
            hasher.combine(first.count)
            hasher.combine(first.prefix(64))
        }
        if let last = definition.representations.last {
            hasher.combine(last.prefix(32))
        }
        let key = hasher.finalize()
        if let cached = cache[key] {
            return cached
        }
        let decoded = definition.representations.compactMap { NSImage(data: $0) }
        if cache.count > 512 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = decoded
        return decoded
    }
}

struct AnimatedCursorFrameView: View {
    let definition: CapeCursorDefinition

    var body: some View {
        let decodedFrames = DecodedCursorFrameCache.images(for: definition)
        if decodedFrames.count <= 1 {
            if let first = decodedFrames.first {
                Image(nsImage: first)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
        } else {
            let interval = max(0.025, definition.frameDuration)
            TimelineView(.periodic(from: .now, by: interval)) { timeline in
                let idx = Int(timeline.date.timeIntervalSinceReferenceDate / interval) % decodedFrames.count
                Image(nsImage: decodedFrames[idx])
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
        }
    }
}

private struct ThemeAllRolesSheet: View {
    let theme: CapeTheme
    let onApply: () -> Void
    @Environment(\.dismiss) private var dismiss

    private let cols = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(theme.name) — 全动作状态矩阵")
                        .font(.title3.bold())
                    Text("覆盖 \(CursorRole.allCases.count) 类语义鼠标动作 · 共 \(theme.cursors.count) 个 macOS 底层指针 ID")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("启用主题") {
                    onApply()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                Button("关闭") {
                    dismiss()
                }
            }

            ScrollView {
                LazyVGrid(columns: cols, spacing: 10) {
                    ForEach(CursorRole.allCases, id: \.rawValue) { role in
                        CursorPreviewCell(
                            definition: theme.definition(for: role),
                            label: role.shortLabel
                        )
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 620, height: 500)
    }
}
