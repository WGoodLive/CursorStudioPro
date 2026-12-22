import AppKit
import CursorStudioCore
import SwiftUI

struct EffectsLabView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerBar
                haloDesignSection
                interactionSection
                magnifierSection
            }
            .padding(20)
        }
        .onAppear {
            controller.refreshPermissionState()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 16) {
            Toggle(isOn: $controller.overlayConfig.isOverlayEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("启用 Cursor Pro 实时交互动效引擎")
                        .font(.headline)
                    Text("独立点击穿透悬浮层 · 静止自动休眠零 CPU 占用 · 支持全屏与多显示器空间")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            Spacer()

            Button {
                controller.pulseFindMyCursor()
            } label: {
                Label("测试聚光找回脉冲", systemImage: "location.magnifyingglass")
            }
            .buttonStyle(.bordered)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
    }

    private var haloDesignSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Toggle("显示鼠标跟随光环 (Pointer Halo)", isOn: $controller.overlayConfig.haloEnabled)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Picker("造型", selection: $controller.overlayConfig.haloShape) {
                        ForEach(HaloShape.allCases, id: \.self) { shape in
                            Text(shape.displayName).tag(shape)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 360)
                }

                Divider()

                HStack(spacing: 24) {
                    // Live mini preview canvas
                    HaloPreviewCard(config: controller.overlayConfig)
                        .frame(width: 150, height: 130)

                    VStack(spacing: 10) {
                        sliderRow(
                            title: "光环半径",
                            valueText: "\(Int(controller.overlayConfig.haloRadius)) pt",
                            value: $controller.overlayConfig.haloRadius,
                            range: 12...54
                        )
                        sliderRow(
                            title: "描边粗细",
                            valueText: String(format: "%.1f pt", controller.overlayConfig.haloLineWidth),
                            value: $controller.overlayConfig.haloLineWidth,
                            range: 1.0...6.0
                        )
                        sliderRow(
                            title: "内填充浓度",
                            valueText: "\(Int(controller.overlayConfig.haloFillOpacity * 100))%",
                            value: $controller.overlayConfig.haloFillOpacity,
                            range: 0.0...0.45
                        )
                        sliderRow(
                            title: "霓虹外发光",
                            valueText: "\(Int(controller.overlayConfig.glowIntensity * 100))%",
                            value: $controller.overlayConfig.glowIntensity,
                            range: 0.0...1.0
                        )
                    }
                }

                Divider()

                HStack(spacing: 18) {
                    rgbaColorPicker("常规跟随色", rgba: $controller.overlayConfig.normalColor)
                    rgbaColorPicker("左键点击色", rgba: $controller.overlayConfig.leftClickColor)
                    rgbaColorPicker("右键点击色", rgba: $controller.overlayConfig.rightClickColor)
                    rgbaColorPicker("按住拖拽色", rgba: $controller.overlayConfig.dragColor)

                    Spacer()

                    Menu("一键配色预设") {
                        Button("赛博冰蓝 (默认)") {
                            controller.overlayConfig.normalColor = .cyanAccent
                            controller.overlayConfig.leftClickColor = .leftClickAmber
                            controller.overlayConfig.rightClickColor = .rightClickMagenta
                            controller.overlayConfig.dragColor = .dragEmerald
                        }
                        Button("莫兰迪暗夜紫 (配 Catppuccin)") {
                            controller.overlayConfig.normalColor = RGBAColor(r: 0.79, g: 0.65, b: 0.97, a: 0.92)
                            controller.overlayConfig.leftClickColor = RGBAColor(r: 0.98, g: 0.70, b: 0.53, a: 0.95)
                            controller.overlayConfig.rightClickColor = RGBAColor(r: 0.95, g: 0.55, b: 0.66, a: 0.95)
                            controller.overlayConfig.dragColor = RGBAColor(r: 0.65, g: 0.89, b: 0.63, a: 0.95)
                        }
                        Button("演讲高对比金") {
                            controller.overlayConfig.normalColor = RGBAColor(r: 1.0, g: 0.82, b: 0.15, a: 0.95)
                            controller.overlayConfig.leftClickColor = RGBAColor(r: 1.0, g: 0.32, b: 0.25, a: 0.98)
                            controller.overlayConfig.rightClickColor = RGBAColor(r: 0.25, g: 0.68, b: 1.0, a: 0.98)
                            controller.overlayConfig.dragColor = RGBAColor(r: 0.22, g: 0.92, b: 0.55, a: 0.98)
                        }
                    }
                    .frame(width: 130)
                }
            }
            .padding(8)
        } label: {
            Label("光环造型与语义配色 (Cursor Halo)", systemImage: "circle.hexagongrid")
                .font(.headline)
        }
    }

    private var interactionSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 28) {
                    Toggle("左右键语义点击扩散波纹 & 弹性微缩", isOn: $controller.overlayConfig.clickRipplesEnabled)
                    Toggle("按住拖拽彗星轨迹 (Drag Trail)", isOn: $controller.overlayConfig.dragTrailEnabled)
                    Toggle("快速左右晃动找回鼠标 (Beg for Attention)", isOn: $controller.overlayConfig.shakeToFindEnabled)
                }

                Divider()

                HStack(spacing: 16) {
                    Toggle("静止 / 打字时自动渐隐光环 (Auto-Hide)", isOn: $controller.overlayConfig.autoHideEnabled)
                    Spacer()
                    if controller.overlayConfig.autoHideEnabled {
                        Text("静止延迟：\(String(format: "%.1f 秒", controller.overlayConfig.autoHideDelay))")
                            .font(.subheadline.monospacedDigit())
                        Slider(value: $controller.overlayConfig.autoHideDelay, in: 0.8...8.0, step: 0.2)
                            .frame(width: 180)
                    }
                }
            }
            .padding(8)
        } label: {
            Label("点击 / 拖拽反馈与智能显隐", systemImage: "hand.tap")
                .font(.headline)
        }
    }

    private var magnifierSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Toggle("启用快捷键实时局部放大镜 (Screen Magnifier)", isOn: $controller.overlayConfig.magnifierEnabled)
                        .font(.subheadline.weight(.semibold))

                    Spacer()

                    HStack(spacing: 6) {
                        Circle()
                            .fill(controller.hasScreenCaptureAccess ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(controller.hasScreenCaptureAccess ? "录屏权限已就绪" : "按需开启录屏权限")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !controller.hasScreenCaptureAccess {
                        Button("请求录屏权限并启用") {
                            controller.requestMagnifierPermissionAndEnable()
                        }
                        .controlSize(.small)
                    }
                }

                HStack(spacing: 24) {
                    Picker("呼出修饰键", selection: $controller.overlayConfig.magnifierModifier) {
                        ForEach(MagnifierModifier.allCases, id: \.self) { mod in
                            Text(mod.displayName).tag(mod)
                        }
                    }
                    .frame(width: 220)

                    Picker("渲染模式", selection: $controller.overlayConfig.magnifierMode) {
                        ForEach(MagnifierFilterMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .frame(width: 240)

                    Spacer()
                }

                HStack(spacing: 24) {
                    sliderRow(
                        title: "放大倍率",
                        valueText: String(format: "%.1f×", controller.overlayConfig.magnifierZoom),
                        value: $controller.overlayConfig.magnifierZoom,
                        range: 1.5...8.0
                    )
                    sliderRow(
                        title: "镜片半径",
                        valueText: "\(Int(controller.overlayConfig.magnifierRadius)) pt",
                        value: $controller.overlayConfig.magnifierRadius,
                        range: 64...145
                    )
                }
            }
            .padding(8)
        } label: {
            Label("局部放大镜 (可选增强 · 参考 Cursor Pro)", systemImage: "plus.magnifyingglass")
                .font(.headline)
        }
    }

    private func sliderRow(title: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .frame(width: 78, alignment: .leading)
            Slider(value: value, in: range)
            Text(valueText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .trailing)
        }
    }

    private func rgbaColorPicker(_ label: String, rgba: Binding<RGBAColor>) -> some View {
        ColorPicker(
            label,
            selection: Binding(
                get: {
                    Color(.sRGB, red: rgba.wrappedValue.r, green: rgba.wrappedValue.g, blue: rgba.wrappedValue.b, opacity: rgba.wrappedValue.a)
                },
                set: { newColor in
                    if let cg = NSColor(newColor).usingColorSpace(.sRGB) {
                        rgba.wrappedValue = RGBAColor(
                            r: Double(cg.redComponent),
                            g: Double(cg.greenComponent),
                            b: Double(cg.blueComponent),
                            a: Double(cg.alphaComponent)
                        )
                    }
                }
            ),
            supportsOpacity: true
        )
        .font(.subheadline)
    }
}

private struct HaloPreviewCard: View {
    let config: OverlayConfiguration

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(
                    LinearGradient(
                        colors: [Color.black.opacity(0.75), Color.blue.opacity(0.25)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let path = Path(
                    OverlayCanvasNSView.haloPath(
                        shape: config.haloShape,
                        center: center,
                        radius: CGFloat(min(config.haloRadius, 46))
                    )
                )
                let strokeColor = Color(
                    .sRGB,
                    red: config.normalColor.r,
                    green: config.normalColor.g,
                    blue: config.normalColor.b,
                    opacity: config.normalColor.a
                )
                context.fill(path, with: .color(strokeColor.opacity(config.haloFillOpacity)))
                context.stroke(path, with: .color(strokeColor), lineWidth: CGFloat(config.haloLineWidth))
            }

            Image(systemName: "cursorarrow")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .shadow(radius: 2)
        }
    }
}
