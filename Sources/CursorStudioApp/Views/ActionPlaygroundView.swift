import AppKit
import CursorStudioCore
import SwiftUI

@MainActor
final class PlaygroundViewModel: ObservableObject {
    @Published var sampleText: String = "把鼠标移到这里体验 I-Beam 文本输入指针…"
    @Published var dragOffset: CGSize = .zero
    @Published var clickCounter: Int = 0
    @Published var isDraggingNow: Bool = false
    @Published var lastActionLog: String = "在下方卡片上悬停、点击、按住拖动，立即体验新主题的全部指针动作！"
}

/// Interactive test sandbox inside the app so users can immediately test Hover, Drag (Open/Closed Hand),
/// Text I-Beam, Forbidden, Copy, Crosshair, Context Menu, Window Resize, and Left/Right Click Ripples.
struct ActionPlaygroundView: View {
    @StateObject private var vm = PlaygroundViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Image(systemName: "gamecontroller.fill")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("鼠标全动作实时演练场 (Action Playground)")
                            .font(.title3.bold())
                        Text(vm.lastActionLog)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("累计点击测试：\(vm.clickCounter) 次")
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))

                // Row 1: Hover Link, Click Ripple Pad, Draggable Card
                HStack(spacing: 16) {
                    NativeCursorRegionCard(
                        title: "1. 网页链接悬停 (Hover)",
                        subtitle: "移入自动切换 Pointing Hand 手型指针",
                        icon: "hand.point.up.left.fill",
                        tint: .blue,
                        cursor: .pointingHand
                    ) {
                        vm.clickCounter += 1
                        vm.lastActionLog = "触发了悬停链接点击（Pointing Hand + 左键点击波纹）"
                    }

                    NativeCursorRegionCard(
                        title: "2. 左右键波纹测试板",
                        subtitle: "试着左键单击 / 右键单击观察双色波纹",
                        icon: "target",
                        tint: .orange,
                        cursor: .arrow
                    ) {
                        vm.clickCounter += 1
                        vm.lastActionLog = "触发了标准箭头点击（Arrow + Cursor Pro 动态波纹）"
                    }

                    DraggableHandTestCard(vm: vm)
                }
                .frame(height: 150)

                // Row 2: Text I-Beam
                VStack(alignment: .leading, spacing: 8) {
                    Label("4. 文本编辑悬停区 (I-Beam 指针)", systemImage: "character.cursor.ibeam")
                        .font(.subheadline.weight(.semibold))
                    TextField("输入任意文字测试", text: $vm.sampleText)
                        .textFieldStyle(.roundedBorder)
                        .font(.body)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))

                // Row 3: Resize Horizontal, Resize Vertical, Crosshair, Forbidden, Drag Copy, Context Menu
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                    NativeCursorRegionCard(
                        title: "5. 左右边缘拉伸",
                        subtitle: "Resize Left-Right",
                        icon: "arrow.left.and.right",
                        tint: .teal,
                        cursor: .resizeLeftRight
                    ) {
                        vm.lastActionLog = "测试了左右缩放指针 (Resize Left-Right)"
                    }
                    .frame(height: 112)

                    NativeCursorRegionCard(
                        title: "6. 上下边缘拉伸",
                        subtitle: "Resize Up-Down",
                        icon: "arrow.up.and.down",
                        tint: .indigo,
                        cursor: .resizeUpDown
                    ) {
                        vm.lastActionLog = "测试了上下缩放指针 (Resize Up-Down)"
                    }
                    .frame(height: 112)

                    NativeCursorRegionCard(
                        title: "7. 精准十字准星",
                        subtitle: "Crosshair 截图/绘图态",
                        icon: "scope",
                        tint: .purple,
                        cursor: .crosshair
                    ) {
                        vm.lastActionLog = "测试了十字准星指针 (Crosshair)"
                    }
                    .frame(height: 112)

                    NativeCursorRegionCard(
                        title: "8. 禁止操作 / 禁放区",
                        subtitle: "Forbidden / Not Allowed",
                        icon: "nosign",
                        tint: .red,
                        cursor: .operationNotAllowed
                    ) {
                        vm.lastActionLog = "测试了禁止操作指针 (Not Allowed)"
                    }
                    .frame(height: 112)

                    NativeCursorRegionCard(
                        title: "9. 拖拽复制态",
                        subtitle: "Drag Copy (+)",
                        icon: "doc.on.doc.fill",
                        tint: .green,
                        cursor: .dragCopy
                    ) {
                        vm.lastActionLog = "测试了拖拽复制指针 (Drag Copy)"
                    }
                    .frame(height: 112)

                    NativeCursorRegionCard(
                        title: "10. 右键上下文提示",
                        subtitle: "Contextual Menu",
                        icon: "contextualmenu.and.cursorarrow",
                        tint: .pink,
                        cursor: .contextualMenu
                    ) {
                        vm.lastActionLog = "测试了上下文菜单指针 (Contextual Menu)"
                    }
                    .frame(height: 112)
                }
            }
            .padding(20)
        }
    }
}

// MARK: - AppKit Cursor-Rect Backed Hover Card

private struct NativeCursorRegionCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let cursor: NSCursor
    let onTap: () -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(tint.opacity(0.09))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(tint.opacity(0.32), lineWidth: 1.2)
                )

            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 24))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.subheadline.bold())
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(12)

            CursorRectOverlay(cursor: cursor, onTap: onTap)
        }
    }
}

private struct CursorRectOverlay: NSViewRepresentable {
    let cursor: NSCursor
    let onTap: () -> Void

    func makeNSView(context: Context) -> CursorTrackingNSView {
        let view = CursorTrackingNSView()
        view.targetCursor = cursor
        view.onTap = onTap
        return view
    }

    func updateNSView(_ nsView: CursorTrackingNSView, context: Context) {
        nsView.targetCursor = cursor
        nsView.onTap = onTap
        nsView.window?.invalidateCursorRects(for: nsView)
    }
}

final class CursorTrackingNSView: NSView {
    var targetCursor: NSCursor = .arrow
    var onTap: (() -> Void)?

    override func resetCursorRects() {
        discardCursorRects()
        addCursorRect(bounds, cursor: targetCursor)
    }

    override func mouseDown(with event: NSEvent) {
        onTap?()
        super.mouseDown(with: event)
    }
}

// MARK: - OpenHand -> ClosedHand Interactive Drag Card

private struct DraggableHandTestCard: View {
    @ObservedObject var vm: PlaygroundViewModel

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.green.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color.green.opacity(0.38), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                )

            VStack(spacing: 8) {
                Image(systemName: vm.isDraggingNow ? "hand.raised.fingers.spread.fill" : "hand.raised.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.green)
                Text("3. 抓手拖拽测试块")
                    .font(.subheadline.bold())
                Text(vm.isDraggingNow ? "拖动中：Closed Hand + 绿光尾迹！" : "悬停 Open Hand · 按住拖动变 Closed Hand")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(12)
            .offset(vm.dragOffset)

            DragHandNSViewRepresentable(
                onDragStart: {
                    vm.isDraggingNow = true
                    vm.lastActionLog = "按住拖动中：已切换 Closed Hand 抓紧指针 + Cursor Pro 拖拽尾迹"
                },
                onDragDelta: { dx, dy in
                    vm.dragOffset = CGSize(
                        width: min(max(vm.dragOffset.width + dx, -36), 36),
                        height: min(max(vm.dragOffset.height + dy, -28), 28)
                    )
                },
                onDragEnd: {
                    vm.isDraggingNow = false
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                        vm.dragOffset = .zero
                    }
                    vm.lastActionLog = "松开拖拽：恢复 Open Hand 悬停抓手指针"
                }
            )
        }
    }
}

private struct DragHandNSViewRepresentable: NSViewRepresentable {
    let onDragStart: () -> Void
    let onDragDelta: (CGFloat, CGFloat) -> Void
    let onDragEnd: () -> Void

    func makeNSView(context: Context) -> DragHandNSView {
        let v = DragHandNSView()
        v.onDragStart = onDragStart
        v.onDragDelta = onDragDelta
        v.onDragEnd = onDragEnd
        return v
    }

    func updateNSView(_ nsView: DragHandNSView, context: Context) {
        nsView.onDragStart = onDragStart
        nsView.onDragDelta = onDragDelta
        nsView.onDragEnd = onDragEnd
    }
}

final class DragHandNSView: NSView {
    var onDragStart: (() -> Void)?
    var onDragDelta: ((CGFloat, CGFloat) -> Void)?
    var onDragEnd: (() -> Void)?
    private var isPressing = false

    override func resetCursorRects() {
        discardCursorRects()
        addCursorRect(bounds, cursor: isPressing ? .closedHand : .openHand)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil && isPressing {
            isPressing = false
            NSCursor.arrow.set()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        isPressing = true
        window?.invalidateCursorRects(for: self)
        NSCursor.closedHand.set()
        onDragStart?()
    }

    override func mouseDragged(with event: NSEvent) {
        NSCursor.closedHand.set()
        onDragDelta?(event.deltaX, event.deltaY)
    }

    override func mouseUp(with event: NSEvent) {
        if isPressing {
            isPressing = false
            window?.invalidateCursorRects(for: self)
            NSCursor.openHand.set()
            onDragEnd?()
        }
    }
}
