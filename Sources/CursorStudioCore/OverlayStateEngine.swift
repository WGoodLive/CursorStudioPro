import CoreGraphics
import Foundation

public enum HaloShape: String, CaseIterable, Codable, Sendable {
    case circle
    case squircle
    case diamond

    public var displayName: String {
        switch self {
        case .circle: return "灵动圆环 (Circle)"
        case .squircle: return "苹果超椭圆 (Squircle)"
        case .diamond: return "几何菱形 (Diamond)"
        }
    }
}

public enum MouseButtonKind: String, Codable, Sendable {
    case left
    case right
    case other
}

public enum MagnifierModifier: String, CaseIterable, Codable, Sendable {
    case option
    case control
    case fn

    public var displayName: String {
        switch self {
        case .option: return "按住 Option (⌥)"
        case .control: return "按住 Control (⌃)"
        case .fn: return "按住 Fn (🌐)"
        }
    }
}

public enum MagnifierFilterMode: String, CaseIterable, Codable, Sendable {
    case smooth
    case pixelCrisp

    public var displayName: String {
        switch self {
        case .smooth: return "平滑抗锯齿 (Smooth)"
        case .pixelCrisp: return "像素级锐利 (Crisp)"
        }
    }
}

public struct RGBAColor: Codable, Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static let cyanAccent = RGBAColor(r: 0.20, g: 0.72, b: 1.0, a: 0.92)
    public static let leftClickAmber = RGBAColor(r: 1.0, g: 0.62, b: 0.16, a: 0.95)
    public static let rightClickMagenta = RGBAColor(r: 0.95, g: 0.30, b: 0.68, a: 0.95)
    public static let dragEmerald = RGBAColor(r: 0.20, g: 0.88, b: 0.56, a: 0.95)
}

public struct OverlayConfiguration: Codable, Equatable, Sendable {
    public var isOverlayEnabled: Bool = true
    public var haloEnabled: Bool = true
    public var haloShape: HaloShape = .squircle
    public var haloRadius: Double = 22.0
    public var haloLineWidth: Double = 2.4
    public var haloFillOpacity: Double = 0.10
    public var glowIntensity: Double = 0.45

    public var normalColor: RGBAColor = .cyanAccent
    public var leftClickColor: RGBAColor = .leftClickAmber
    public var rightClickColor: RGBAColor = .rightClickMagenta
    public var dragColor: RGBAColor = .dragEmerald

    public var clickRipplesEnabled: Bool = true
    public var dragTrailEnabled: Bool = true

    public var autoHideEnabled: Bool = true
    public var autoHideDelay: TimeInterval = 2.5

    public var shakeToFindEnabled: Bool = true

    public var magnifierEnabled: Bool = false
    public var magnifierModifier: MagnifierModifier = .option
    public var magnifierZoom: Double = 2.5
    public var magnifierRadius: Double = 96.0
    public var magnifierMode: MagnifierFilterMode = .smooth

    public init() {}
}

public struct ClickRipple: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let button: MouseButtonKind
    public let color: RGBAColor
    public let startTime: TimeInterval
    public let duration: TimeInterval

    public init(
        id: UUID = UUID(),
        button: MouseButtonKind,
        color: RGBAColor,
        startTime: TimeInterval,
        duration: TimeInterval = 0.42
    ) {
        self.id = id
        self.button = button
        self.color = color
        self.startTime = startTime
        self.duration = duration
    }

    public func progress(at now: TimeInterval) -> Double {
        guard duration > 0 else { return 1.0 }
        return min(max((now - startTime) / duration, 0.0), 1.0)
    }
}

public struct DragTrailPoint: Equatable, Sendable {
    public let location: CGPoint
    public let timestamp: TimeInterval

    public init(location: CGPoint, timestamp: TimeInterval) {
        self.location = location
        self.timestamp = timestamp
    }
}

public struct OverlayRenderSnapshot: Equatable, Sendable {
    public let cursorLocation: CGPoint
    public let haloOpacity: Double
    public let pressScale: Double
    public let attentionScale: Double
    public let activeColor: RGBAColor
    public let isDragging: Bool
    public let activeRipples: [ClickRipple]
    public let trailPoints: [DragTrailPoint]
    public let isMagnifierVisible: Bool
    public let needsContinuousAnimationTicks: Bool
}

public struct OverlayStateEngine: Sendable {
    public static let rippleDuration: TimeInterval = 0.42
    public static let trailLifetime: TimeInterval = 0.32
    public static let maxTrailPoints: Int = 28
    public static let autoHideFadeDuration: TimeInterval = 0.35
    public static let attentionDuration: TimeInterval = 1.10

    public var configuration: OverlayConfiguration

    private var cursorLocation: CGPoint = .zero
    private var lastActivityTime: TimeInterval = -1000
    private var pressedButton: MouseButtonKind?
    private var isDragging: Bool = false
    private var ripples: [ClickRipple] = []
    private var trail: [DragTrailPoint] = []

    // Shake-to-find detector state
    private var shakeAnchorX: Double?
    private var lastShakeDirection: Int = 0
    private var reversalTimestamps: [TimeInterval] = []
    private var attentionPulseStart: TimeInterval?

    // Modifier flags state
    private var isOptionHeld: Bool = false
    private var isControlHeld: Bool = false
    private var isFnHeld: Bool = false

    public init(configuration: OverlayConfiguration = OverlayConfiguration()) {
        self.configuration = configuration
    }

    public mutating func handleMouseMoved(to location: CGPoint, at time: TimeInterval) {
        cursorLocation = location
        lastActivityTime = time
        pruneExpiredItems(at: time)
        detectRapidShake(atX: Double(location.x), time: time)
    }

    public mutating func handleMouseDown(button: MouseButtonKind, location: CGPoint, at time: TimeInterval) {
        cursorLocation = location
        lastActivityTime = time
        pressedButton = button
        pruneExpiredItems(at: time)

        if configuration.isOverlayEnabled && configuration.clickRipplesEnabled {
            let rippleColor = color(for: button)
            ripples.append(
                ClickRipple(
                    button: button,
                    color: rippleColor,
                    startTime: time,
                    duration: Self.rippleDuration
                )
            )
            if ripples.count > 12 {
                ripples.removeFirst(ripples.count - 12)
            }
        }
    }

    public mutating func handleMouseDragged(to location: CGPoint, at time: TimeInterval) {
        cursorLocation = location
        lastActivityTime = time
        isDragging = true
        pruneExpiredItems(at: time)

        if configuration.isOverlayEnabled && configuration.dragTrailEnabled {
            trail.append(DragTrailPoint(location: location, timestamp: time))
            if trail.count > Self.maxTrailPoints {
                trail.removeFirst(trail.count - Self.maxTrailPoints)
            }
        }
    }

    public mutating func handleMouseUp(button: MouseButtonKind, location: CGPoint, at time: TimeInterval) {
        cursorLocation = location
        lastActivityTime = time
        if pressedButton == button || pressedButton != nil {
            pressedButton = nil
        }
        isDragging = false
        pruneExpiredItems(at: time)
    }

    public mutating func handleModifierFlags(option: Bool, control: Bool, fn: Bool, at time: TimeInterval) {
        isOptionHeld = option
        isControlHeld = control
        isFnHeld = fn
        if isMagnifierCurrentlyActive() {
            lastActivityTime = time
        }
    }

    public mutating func triggerAttentionPulse(at time: TimeInterval) {
        lastActivityTime = time
        attentionPulseStart = time
    }

    public func snapshot(at time: TimeInterval) -> OverlayRenderSnapshot {
        guard configuration.isOverlayEnabled else {
            return OverlayRenderSnapshot(
                cursorLocation: cursorLocation,
                haloOpacity: 0,
                pressScale: 1.0,
                attentionScale: 1.0,
                activeColor: configuration.normalColor,
                isDragging: false,
                activeRipples: [],
                trailPoints: [],
                isMagnifierVisible: false,
                needsContinuousAnimationTicks: false
            )
        }

        let liveRipples = ripples.filter { time >= $0.startTime && (time - $0.startTime) < $0.duration }
        let liveTrail = configuration.dragTrailEnabled
            ? trail.filter { time >= $0.timestamp && (time - $0.timestamp) < Self.trailLifetime }
            : []

        let attention = currentAttentionScale(at: time)
        let isAttentionActive = attention > 1.001
        let magnifierVisible = isMagnifierCurrentlyActive()

        let haloOpacity: Double
        if !configuration.haloEnabled && !isAttentionActive {
            haloOpacity = 0.0
        } else if isAttentionActive || pressedButton != nil || isDragging || magnifierVisible {
            haloOpacity = 1.0
        } else if !configuration.autoHideEnabled {
            haloOpacity = 1.0
        } else {
            let idleElapsed = time - lastActivityTime
            if idleElapsed < 0 || lastActivityTime < -500 {
                haloOpacity = 0.0
            } else if idleElapsed <= configuration.autoHideDelay {
                haloOpacity = 1.0
            } else if idleElapsed < configuration.autoHideDelay + Self.autoHideFadeDuration {
                let fadeProgress = (idleElapsed - configuration.autoHideDelay) / Self.autoHideFadeDuration
                haloOpacity = max(0.0, 1.0 - fadeProgress)
            } else {
                haloOpacity = 0.0
            }
        }

        let pressScale: Double
        if isDragging {
            pressScale = 1.08
        } else if pressedButton != nil {
            pressScale = 0.82
        } else {
            pressScale = 1.0
        }

        let activeColor: RGBAColor
        if isDragging {
            activeColor = configuration.dragColor
        } else if let button = pressedButton {
            activeColor = color(for: button)
        } else {
            activeColor = configuration.normalColor
        }

        let waitingOrFadingAutoHide = configuration.autoHideEnabled && haloOpacity > 0.0
        let needsTicks = !liveRipples.isEmpty
            || !liveTrail.isEmpty
            || isAttentionActive
            || magnifierVisible
            || waitingOrFadingAutoHide

        return OverlayRenderSnapshot(
            cursorLocation: cursorLocation,
            haloOpacity: haloOpacity,
            pressScale: pressScale,
            attentionScale: attention,
            activeColor: activeColor,
            isDragging: isDragging,
            activeRipples: liveRipples,
            trailPoints: liveTrail,
            isMagnifierVisible: magnifierVisible,
            needsContinuousAnimationTicks: needsTicks
        )
    }

    // MARK: - Private Helpers

    private func color(for button: MouseButtonKind) -> RGBAColor {
        switch button {
        case .left:
            return configuration.leftClickColor
        case .right:
            return configuration.rightClickColor
        case .other:
            return configuration.dragColor
        }
    }

    private func isMagnifierCurrentlyActive() -> Bool {
        guard configuration.isOverlayEnabled && configuration.magnifierEnabled else {
            return false
        }
        switch configuration.magnifierModifier {
        case .option:
            return isOptionHeld
        case .control:
            return isControlHeld
        case .fn:
            return isFnHeld
        }
    }

    private func currentAttentionScale(at time: TimeInterval) -> Double {
        guard let start = attentionPulseStart else { return 1.0 }
        let elapsed = time - start
        guard elapsed >= 0, elapsed < Self.attentionDuration else {
            return 1.0
        }
        let progress = elapsed / Self.attentionDuration
        let decay = 1.0 - progress
        let wave = 0.65 + 0.35 * abs(sin(progress * Double.pi * 3.0))
        return 1.0 + 1.35 * decay * wave
    }

    private mutating func detectRapidShake(atX x: Double, time: TimeInterval) {
        reversalTimestamps.removeAll { (time - $0) > 0.65 }

        guard let anchor = shakeAnchorX else {
            shakeAnchorX = x
            return
        }

        let delta = x - anchor
        guard abs(delta) >= 35.0 else { return }

        let dir = delta > 0 ? 1 : -1
        if lastShakeDirection != 0 && dir != lastShakeDirection {
            reversalTimestamps.append(time)
            if configuration.shakeToFindEnabled && reversalTimestamps.count >= 4 {
                attentionPulseStart = time
                reversalTimestamps.removeAll()
            }
        }
        lastShakeDirection = dir
        shakeAnchorX = x
    }

    private mutating func pruneExpiredItems(at time: TimeInterval) {
        ripples.removeAll { (time - $0.startTime) >= $0.duration }
        trail.removeAll { (time - $0.timestamp) >= Self.trailLifetime }
        if let start = attentionPulseStart, (time - start) >= Self.attentionDuration {
            attentionPulseStart = nil
        }
    }
}
