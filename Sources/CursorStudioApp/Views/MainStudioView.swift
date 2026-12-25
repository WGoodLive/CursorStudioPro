import AppKit
import CursorStudioCore
import SwiftUI

enum StudioTab: String, CaseIterable, Identifiable {
    case themes
    case effects
    case playground

    var id: String { rawValue }

    var title: String {
        switch self {
        case .themes: return "热门主题工坊"
        case .effects: return "Cursor Pro 动效"
        case .playground: return "全动作演练场"
        }
    }

    var icon: String {
        switch self {
        case .themes: return "paintbrush.pointed.fill"
        case .effects: return "sparkles"
        case .playground: return "hand.tap.fill"
        }
    }
}

struct MainStudioView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        NavigationSplitView {
            List(StudioTab.allCases, selection: $controller.selectedTab) { tab in
                Label(tab.title, systemImage: tab.icon)
                    .font(.body.weight(.medium))
                    .padding(.vertical, 4)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 195, ideal: 210, max: 240)
            .safeAreaInset(edge: .bottom) {
                sidebarFooter
            }
        } detail: {
            VStack(spacing: 0) {
                if let banner = controller.statusBanner {
                    HStack(spacing: 8) {
                        Image(systemName: controller.isErrorBanner ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                            .foregroundStyle(controller.isErrorBanner ? .red : .green)
                        Text(banner)
                            .font(.subheadline)
                        Spacer()
                        Button {
                            controller.statusBanner = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(controller.isErrorBanner ? Color.red.opacity(0.14) : Color.green.opacity(0.14))
                }

                switch controller.selectedTab {
                case .themes:
                    ThemeGalleryView(controller: controller, themeManager: controller.themeManager)
                case .effects:
                    EffectsLabView(controller: controller)
                case .playground:
                    ActionPlaygroundView()
                }
            }
        }
        .frame(minWidth: 940, minHeight: 640)
        .onAppear {
            controller.refreshLaunchAtLoginState()
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { controller.launchAtLoginEnabled },
            set: { controller.setLaunchAtLogin($0) }
        )
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Toggle("动效层总开关", isOn: $controller.overlayConfig.isOverlayEnabled)
                .font(.caption.weight(.semibold))
            Toggle("开机自动启动", isOn: launchAtLoginBinding)
                .font(.caption.weight(.semibold))
            if controller.launchAtLoginRequiresApproval {
                Button {
                    controller.openLoginItemsSettings()
                } label: {
                    Label("前往系统设置允许自启", systemImage: "gearshape")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
            }
            Button {
                controller.restoreNativeCursors()
            } label: {
                Label("一键还原原生指针", systemImage: "arrow.uturn.backward.circle")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.small)
        }
        .padding(14)
    }
}

struct MenuBarControlView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var themeManager: ThemeManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("CursorStudio Pro")
                .font(.headline)

            Divider()

            Toggle("启用 Cursor Pro 跟随光环与点击动效", isOn: $controller.overlayConfig.isOverlayEnabled)
            Toggle("按住快捷键局部放大镜", isOn: $controller.overlayConfig.magnifierEnabled)

            Button("脉冲聚光找回鼠标") {
                controller.pulseFindMyCursor()
            }

            Divider()

            Text("快捷切换鼠标主题")
                .font(.caption)
                .foregroundStyle(.secondary)

            ForEach(themeManager.themes) { theme in
                Button {
                    controller.applyTheme(theme)
                } label: {
                    HStack {
                        Image(systemName: themeManager.appliedThemeID == theme.id ? "checkmark.circle.fill" : "circle")
                        Text(theme.name)
                    }
                }
            }

            Button("恢复 macOS 系统默认指针") {
                controller.restoreNativeCursors()
            }
            .disabled(themeManager.appliedThemeID == nil)

            Divider()

            Toggle(
                "开机自动启动",
                isOn: Binding(
                    get: { controller.launchAtLoginEnabled },
                    set: { controller.setLaunchAtLogin($0) }
                )
            )

            if controller.launchAtLoginRequiresApproval {
                Button("前往系统设置允许自启…") {
                    controller.openLoginItemsSettings()
                }
            }

            Button("打开主控面板…") {
                openWindow(id: "studio")
                NSApp.activate(ignoringOtherApps: true)
            }

            Button("退出 CursorStudio Pro") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding(4)
        .onAppear {
            controller.refreshLaunchAtLoginState()
        }
    }
}
