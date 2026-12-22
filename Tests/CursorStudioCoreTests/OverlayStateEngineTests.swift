import CoreGraphics
import Testing
@testable import CursorStudioCore

@Suite("Cursor Pro OverlayStateEngine Tests")
struct OverlayStateEngineTests {

    @Test("Left and right clicks spawn distinct semantic ripples and compress halo")
    func leftAndRightClicksSpawnDistinctRipplesAndCompressHalo() {
        var engine = OverlayStateEngine()
        let pt = CGPoint(x: 200, y: 300)

        engine.handleMouseMoved(to: pt, at: 10.0)
        engine.handleMouseDown(button: .left, location: pt, at: 10.1)

        let leftSnap = engine.snapshot(at: 10.12)
        #expect(leftSnap.cursorLocation == pt)
        #expect(leftSnap.pressScale < 0.90)
        #expect(leftSnap.activeColor == engine.configuration.leftClickColor)
        #expect(leftSnap.activeRipples.count == 1)
        #expect(leftSnap.activeRipples.first?.button == .left)
        #expect(leftSnap.needsContinuousAnimationTicks == true)

        engine.handleMouseUp(button: .left, location: pt, at: 10.2)
        engine.handleMouseDown(button: .right, location: pt, at: 10.25)

        let rightSnap = engine.snapshot(at: 10.26)
        #expect(rightSnap.activeColor == engine.configuration.rightClickColor)
        #expect(rightSnap.activeRipples.count == 2)
        #expect(rightSnap.activeRipples.last?.button == .right)

        // After ripple duration expires, activeRipples clears automatically
        engine.handleMouseUp(button: .right, location: pt, at: 10.30)
        let afterRipples = engine.snapshot(at: 11.0)
        #expect(afterRipples.activeRipples.isEmpty)
        #expect(afterRipples.pressScale == 1.0)
    }

    @Test("Drag state morphs halo color, records bounded trail, and exits drag on mouseUp")
    func dragStateMorphsColorRecordsBoundedTrailAndClearsOnMouseUp() {
        var engine = OverlayStateEngine()
        engine.handleMouseDown(button: .left, location: CGPoint(x: 100, y: 100), at: 1.0)

        for step in 1...35 {
            engine.handleMouseDragged(
                to: CGPoint(x: 100 + Double(step * 5), y: 100 + Double(step * 2)),
                at: 1.0 + Double(step) * 0.005
            )
        }

        let dragSnap = engine.snapshot(at: 1.18)
        #expect(dragSnap.isDragging == true)
        #expect(dragSnap.activeColor == engine.configuration.dragColor)
        #expect(!dragSnap.trailPoints.isEmpty)
        #expect(dragSnap.trailPoints.count <= 28)

        engine.handleMouseUp(button: .left, location: CGPoint(x: 275, y: 170), at: 1.20)
        let released = engine.snapshot(at: 2.0)
        #expect(released.isDragging == false)
        #expect(released.trailPoints.isEmpty)
    }

    @Test("Auto-hide fades out halo after idle timeout and drops continuous tick requirement to zero")
    func autoHideFadesOutHaloAfterInactivityAndStopsTickRequirement() {
        var config = OverlayConfiguration()
        config.autoHideEnabled = true
        config.autoHideDelay = 2.0
        var engine = OverlayStateEngine(configuration: config)

        engine.handleMouseMoved(to: CGPoint(x: 400, y: 400), at: 0.0)
        let active = engine.snapshot(at: 0.5)
        #expect(active.haloOpacity == 1.0)

        // Mid-fade right after 2.0s delay
        let fading = engine.snapshot(at: 2.15)
        #expect(fading.haloOpacity > 0.0 && fading.haloOpacity < 1.0)
        #expect(fading.needsContinuousAnimationTicks == true)

        // Fully hidden after fade completes -> 0% CPU idle state
        let sleeping = engine.snapshot(at: 3.0)
        #expect(sleeping.haloOpacity == 0.0)
        #expect(sleeping.needsContinuousAnimationTicks == false)
    }

    @Test("Rapid horizontal shake reversals trigger Beg-for-Attention pulse")
    func rapidShakeReversalsTriggerBegForAttentionPulse() {
        var engine = OverlayStateEngine()
        let xs: [Double] = [100, 220, 90, 240, 80, 250]
        for (idx, x) in xs.enumerated() {
            engine.handleMouseMoved(to: CGPoint(x: x, y: 300), at: 5.0 + Double(idx) * 0.07)
        }

        let pulsed = engine.snapshot(at: 5.40)
        #expect(pulsed.attentionScale > 1.3)
        #expect(pulsed.needsContinuousAnimationTicks == true)
    }

    @Test("Modifier key hold activates magnifier only when magnifier module is enabled")
    func modifierHoldTogglesMagnifierOnlyWhenEnabled() {
        var engine = OverlayStateEngine()
        engine.configuration.magnifierEnabled = false
        engine.configuration.magnifierModifier = .option

        engine.handleModifierFlags(option: true, control: false, fn: false, at: 1.0)
        #expect(engine.snapshot(at: 1.0).isMagnifierVisible == false)

        engine.configuration.magnifierEnabled = true
        engine.handleModifierFlags(option: true, control: false, fn: false, at: 1.1)
        #expect(engine.snapshot(at: 1.1).isMagnifierVisible == true)

        engine.handleModifierFlags(option: false, control: false, fn: false, at: 1.2)
        #expect(engine.snapshot(at: 1.2).isMagnifierVisible == false)
    }
}
