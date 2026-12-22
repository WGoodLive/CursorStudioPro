import AppKit
import CoreGraphics
import CursorStudioCore
import Foundation

@MainActor
final class CursorOverlayWindowController {
    private let baseWindowSize: CGFloat = 380.0
    private let maxWindowDimension: CGFloat = 1400.0
    private let window: NSWindow
    private let canvasView: OverlayCanvasNSView
    private var displayTimer: Timer?
    private var tickProvider: (() -> Void)?

    init() {
        let frame = NSRect(x: 0, y: 0, width: baseWindowSize, height: baseWindowSize)
        canvasView = OverlayCanvasNSView(frame: frame)

        window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        // Prevent ScreenCaptureKit magnifier from capturing our own halo/magnifier window!
        window.sharingType = .none
        window.level = .screenSaver
        window.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        window.isReleasedWhenClosed = false
        window.contentView = canvasView
    }

    func setTickHandler(_ handler: @escaping () -> Void) {
        self.tickProvider = handler
    }

    func render(
        snapshot: OverlayRenderSnapshot,
        configuration: OverlayConfiguration,
        now: TimeInterval,
        magnifierImage: CGImage?
    ) {
        let shouldShowSomething = configuration.isOverlayEnabled && (
            snapshot.haloOpacity > 0.002
            || !snapshot.activeRipples.isEmpty
            || !snapshot.trailPoints.isEmpty
            || snapshot.isMagnifierVisible
            || snapshot.attentionScale > 1.005
        )

        guard shouldShowSomething else {
            if window.isVisible {
                window.orderOut(nil)
            }
            if !snapshot.needsContinuousAnimationTicks {
                stopTimer()
            }
            return
        }

        let targetFrame = computeRequiredWindowFrame(snapshot: snapshot, configuration: configuration)
        if window.frame != targetFrame {
            window.setFrame(targetFrame, display: false)
            canvasView.frame = NSRect(origin: .zero, size: targetFrame.size)
        }
        if !window.isVisible {
            window.orderFrontRegardless()
        }

        canvasView.update(
            snapshot: snapshot,
            configuration: configuration,
            windowOrigin: targetFrame.origin,
            now: now,
            magnifierImage: magnifierImage
        )

        if snapshot.needsContinuousAnimationTicks {
            startTimerIfNeeded()
        } else {
            stopTimer()
        }
    }

    func shutdown() {
        stopTimer()
        window.orderOut(nil)
    }

    private func computeRequiredWindowFrame(
        snapshot: OverlayRenderSnapshot,
        configuration: OverlayConfiguration
    ) -> NSRect {
        let haloExtent = CGFloat(configuration.haloRadius * snapshot.pressScale * snapshot.attentionScale * 1.25 + 32.0)
        let rippleExtent = snapshot.activeRipples.isEmpty ? 0.0 : CGFloat(configuration.haloRadius * 2.5 + 24.0)
        let magnifierExtent = snapshot.isMagnifierVisible ? CGFloat(configuration.magnifierRadius + 28.0) : 0.0
        let coreHalf = max(baseWindowSize * 0.5, haloExtent, rippleExtent, magnifierExtent)

        var minX = snapshot.cursorLocation.x - coreHalf
        var maxX = snapshot.cursorLocation.x + coreHalf
        var minY = snapshot.cursorLocation.y - coreHalf
        var maxY = snapshot.cursorLocation.y + coreHalf

        if !snapshot.trailPoints.isEmpty {
            let trailPad: CGFloat = 22.0
            for pt in snapshot.trailPoints {
                minX = min(minX, pt.location.x - trailPad)
                maxX = max(maxX, pt.location.x + trailPad)
                minY = min(minY, pt.location.y - trailPad)
                maxY = max(maxY, pt.location.y + trailPad)
            }
        }

        let width = min(maxX - minX, maxWindowDimension)
        let height = min(maxY - minY, maxWindowDimension)
        // Ensure cursor remains inside clamped bounds
        let clampedMinX = min(max(minX, snapshot.cursorLocation.x - width + coreHalf), snapshot.cursorLocation.x - coreHalf)
        let clampedMinY = min(max(minY, snapshot.cursorLocation.y - height + coreHalf), snapshot.cursorLocation.y - coreHalf)

        return NSRect(
            x: floor(clampedMinX),
            y: floor(clampedMinY),
            width: ceil(width),
            height: ceil(height)
        )
    }

    private func startTimerIfNeeded() {
        guard displayTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickProvider?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        displayTimer = timer
    }

    private func stopTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }
}

// MARK: - High-Performance CoreGraphics Canvas

final class OverlayCanvasNSView: NSView {
    private var snapshot: OverlayRenderSnapshot?
    private var configuration = OverlayConfiguration()
    private var windowOrigin: CGPoint = .zero
    private var renderTime: TimeInterval = 0
    private var magnifierImage: CGImage?

    override var isOpaque: Bool { false }

    func update(
        snapshot: OverlayRenderSnapshot,
        configuration: OverlayConfiguration,
        windowOrigin: CGPoint,
        now: TimeInterval,
        magnifierImage: CGImage?
    ) {
        self.snapshot = snapshot
        self.configuration = configuration
        self.windowOrigin = windowOrigin
        self.renderTime = now
        self.magnifierImage = magnifierImage
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext,
              let snap = snapshot else {
            return
        }

        ctx.clear(bounds)
        let center = CGPoint(
            x: snap.cursorLocation.x - windowOrigin.x,
            y: snap.cursorLocation.y - windowOrigin.y
        )

        // 1. Drag Trail
        if snap.trailPoints.count >= 2 {
            drawDragTrail(in: ctx, points: snap.trailPoints, color: configuration.dragColor)
        }

        // 2. Click Ripples
        for ripple in snap.activeRipples {
            drawRipple(in: ctx, center: center, ripple: ripple)
        }

        // 3. Magnifier Loupe (if held)
        if snap.isMagnifierVisible {
            drawMagnifier(in: ctx, center: center)
        }

        // 4. Cursor Pro Halo
        if snap.haloOpacity > 0.002 && !snap.isMagnifierVisible {
            drawHalo(in: ctx, center: center, snapshot: snap)
        }
    }

    private func drawDragTrail(in ctx: CGContext, points: [DragTrailPoint], color: RGBAColor) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        for idx in 1..<points.count {
            let prev = points[idx - 1]
            let curr = points[idx]
            let age = max(0, renderTime - curr.timestamp)
            let lifeRatio = max(0.0, 1.0 - age / OverlayStateEngine.trailLifetime)
            let indexRatio = Double(idx) / Double(points.count)
            let alpha = lifeRatio * indexRatio * 0.72 * color.a
            guard alpha > 0.01 else { continue }

            let p0 = CGPoint(x: prev.location.x - windowOrigin.x, y: prev.location.y - windowOrigin.y)
            let p1 = CGPoint(x: curr.location.x - windowOrigin.x, y: curr.location.y - windowOrigin.y)

            ctx.setStrokeColor(Self.cgColor(color, alphaMultiplier: alpha))
            ctx.setLineWidth(CGFloat(2.0 + 5.5 * indexRatio * lifeRatio))
            ctx.setLineCap(.round)
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
        }
    }

    private func drawRipple(in ctx: CGContext, center: CGPoint, ripple: ClickRipple) {
        let p = ripple.progress(at: renderTime)
        let eased = 1.0 - pow(1.0 - p, 3.0)
        let startRadius = CGFloat(configuration.haloRadius * 0.65)
        let endRadius = CGFloat(configuration.haloRadius * 2.35)
        let radius = startRadius + (endRadius - startRadius) * CGFloat(eased)
        let alpha = (1.0 - p) * 0.88

        ctx.saveGState()
        defer { ctx.restoreGState() }

        let path = Self.haloPath(shape: configuration.haloShape, center: center, radius: radius)
        ctx.addPath(path)
        ctx.setStrokeColor(Self.cgColor(ripple.color, alphaMultiplier: alpha))
        ctx.setLineWidth(CGFloat(max(1.2, configuration.haloLineWidth * (1.15 - 0.65 * p))))
        ctx.strokePath()
    }

    private func drawHalo(in ctx: CGContext, center: CGPoint, snapshot: OverlayRenderSnapshot) {
        let effectiveRadius = CGFloat(configuration.haloRadius * snapshot.pressScale * snapshot.attentionScale)
        let path = Self.haloPath(shape: configuration.haloShape, center: center, radius: effectiveRadius)

        ctx.saveGState()
        defer { ctx.restoreGState() }

        if configuration.haloFillOpacity > 0.005 {
            ctx.addPath(path)
            ctx.setFillColor(
                Self.cgColor(
                    snapshot.activeColor,
                    alphaMultiplier: snapshot.haloOpacity * configuration.haloFillOpacity
                )
            )
            ctx.fillPath()
        }

        if configuration.glowIntensity > 0.01 {
            ctx.setShadow(
                offset: .zero,
                blur: CGFloat(6.0 + 12.0 * configuration.glowIntensity),
                color: Self.cgColor(
                    snapshot.activeColor,
                    alphaMultiplier: snapshot.haloOpacity * configuration.glowIntensity
                )
            )
        }

        ctx.addPath(path)
        ctx.setStrokeColor(Self.cgColor(snapshot.activeColor, alphaMultiplier: snapshot.haloOpacity))
        ctx.setLineWidth(CGFloat(configuration.haloLineWidth))
        ctx.strokePath()
    }

    private func drawMagnifier(in ctx: CGContext, center: CGPoint) {
        let radius = CGFloat(configuration.magnifierRadius)
        let lensRect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2.0,
            height: radius * 2.0
        )
        let lensPath = CGPath(ellipseIn: lensRect, transform: nil)

        ctx.saveGState()
        defer { ctx.restoreGState() }

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 16, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.addPath(lensPath)
        ctx.setFillColor(NSColor(srgbRed: 0.12, green: 0.12, blue: 0.14, alpha: 0.92).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(lensPath)
        ctx.clip()

        if let image = magnifierImage {
            ctx.interpolationQuality = (configuration.magnifierMode == .pixelCrisp) ? .none : .high
            ctx.draw(image, in: lensRect)
        }

        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.45).cgColor)
        ctx.setLineWidth(1.0)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: center.x - 10, y: center.y))
        ctx.addLine(to: CGPoint(x: center.x + 10, y: center.y))
        ctx.move(to: CGPoint(x: center.x, y: center.y - 10))
        ctx.addLine(to: CGPoint(x: center.x, y: center.y + 10))
        ctx.strokePath()
        ctx.restoreGState()

        ctx.addPath(lensPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
        ctx.setLineWidth(3.0)
        ctx.strokePath()

        let outerRim = CGPath(ellipseIn: lensRect.insetBy(dx: -1.5, dy: -1.5), transform: nil)
        ctx.addPath(outerRim)
        ctx.setStrokeColor(Self.cgColor(configuration.normalColor, alphaMultiplier: 0.85))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }

    static func haloPath(shape: HaloShape, center: CGPoint, radius: CGFloat) -> CGPath {
        let rect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2.0,
            height: radius * 2.0
        )
        switch shape {
        case .circle:
            return CGPath(ellipseIn: rect, transform: nil)
        case .squircle:
            let corner = radius * 0.56
            return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        case .diamond:
            let path = CGMutablePath()
            path.move(to: CGPoint(x: center.x, y: center.y + radius * 1.12))
            path.addLine(to: CGPoint(x: center.x + radius * 1.12, y: center.y))
            path.addLine(to: CGPoint(x: center.x, y: center.y - radius * 1.12))
            path.addLine(to: CGPoint(x: center.x - radius * 1.12, y: center.y))
            path.closeSubpath()
            return path
        }
    }

    private static func cgColor(_ rgba: RGBAColor, alphaMultiplier: Double = 1.0) -> CGColor {
        NSColor(
            srgbRed: CGFloat(rgba.r),
            green: CGFloat(rgba.g),
            blue: CGFloat(rgba.b),
            alpha: CGFloat(min(max(rgba.a * alphaMultiplier, 0.0), 1.0))
        ).cgColor
    }
}
