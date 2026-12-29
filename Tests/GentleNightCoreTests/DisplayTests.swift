import Testing
@testable import GentleNightCore

struct DisplayTests {
    @Test func exclusionsSurviveDisconnectAndRelaunch() {
        var selection = DisplaySelection(excluded: [])
        #expect(selection.includes("external"))
        selection.toggle("external")
        selection.toggle("built-in")
        let reloaded = DisplaySelection(excluded: Set(selection.excluded.sorted()))
        let connected: [String?] = ["built-in", nil, ""]
        #expect(connected.filter { reloaded.includes($0) }.isEmpty)
        #expect(!reloaded.includes("external"))
        #expect(reloaded.includes("new"))
        selection.toggle("external")
        #expect(selection.includes("external"))
    }

    @Test func overlappingWakeAndSessionTransitions() {
        var activity = DisplayActivity()
        #expect(activity.needsPower(enabled: true, smoke: false, hasSelection: true))
        #expect(!activity.needsPower(enabled: true, smoke: false, hasSelection: false))
        #expect(!activity.needsPower(enabled: false, smoke: false, hasSelection: true))
        #expect(!activity.needsPower(enabled: true, smoke: true, hasSelection: true))
        activity.set(.inactiveSession, blocked: true)
        activity.set(.screenSleep, blocked: true)
        activity.set(.systemSleep, blocked: true)
        activity.set(.systemSleep, blocked: false)
        activity.set(.screenSleep, blocked: false)
        #expect(!activity.active)
        #expect(!activity.needsPower(enabled: true, smoke: false, hasSelection: true))
        activity.set(.inactiveSession, blocked: false)
        #expect(activity.active)
    }

    @Test func cursorIsLimitedToTheCoveredPointerOutsideRecovery() {
        var activity = DisplayActivity()
        #expect(activity.shouldHideCursor(requested: true, recovering: false, pointerCovered: true))
        #expect(!activity.shouldHideCursor(requested: true, recovering: false, pointerCovered: false))
        #expect(!activity.shouldHideCursor(requested: true, recovering: true, pointerCovered: true))
        #expect(!activity.shouldHideCursor(requested: false, recovering: false, pointerCovered: true))
        activity.set(.screenSleep, blocked: true)
        #expect(!activity.shouldHideCursor(requested: true, recovering: false, pointerCovered: true))
    }

    @Test func droppedBlackRetriesUntilConfirmed() {
        var frames = FrameTracker()
        frames.submitted(0.98, at: 0.99)
        #expect(frames.needsFrame(1, now: 1, interval: 1))
        frames.submitted(1, at: 1)
        frames.presented(1, at: 0, recovering: false)
        #expect(!frames.blackPresented)
        #expect(!frames.needsFrame(1, now: 1.24, interval: 1))
        #expect(frames.needsFrame(1, now: 1.25, interval: 1))
        frames.submitted(1, at: 1.25)
        frames.presented(1, at: 1.26, recovering: false)
        #expect(!frames.needsFrame(1, now: 100, interval: 1))
        #expect(frames.needsFrame(0.9, now: 101, interval: 1.0 / 60))
    }

    @Test func unavailableDrawableAndStaleCallbacks() {
        var frames = FrameTracker()
        #expect(frames.needsFrame(0.4, now: 2, interval: 1))
        // No drawable, so nothing was submitted. The next tick must try again.
        #expect(frames.needsFrame(0.4, now: 2.1, interval: 1))
        frames.submitted(0.4, at: 2.1)
        frames.presented(0.4, at: 2.2, recovering: false)
        frames.presented(0.4, at: 2.3, recovering: false)
        frames.presented(1, at: 2.15, recovering: false)
        #expect(frames.fadeSteps == 1)
        #expect(!frames.blackPresented)
        frames.close()
        frames.presented(1, at: 3, recovering: false)
        #expect(!frames.blackPresented)
        #expect(!frames.needsFrame(1, now: 3, interval: 1))
    }

    @Test func sixEarlyFramesAndAFrozenSecondaryCannotPass() {
        var good = FrameTracker()
        var frozen = FrameTracker()
        frozen.presented(0.1, at: 1, recovering: false)
        for i in 1...6 {
            good.presented(Float(i) / 10, at: Double(i), recovering: false)
        }
        var early = good
        early.close()
        #expect(!early.completeCycle)
        good.presented(1, at: 7, recovering: false)
        good.presented(0.8, at: 8, recovering: true)
        good.presented(0.9, at: 9, recovering: true)
        #expect(good.recoverySteps == 1)
        good.presented(0.2, at: 10, recovering: true)
        #expect(!good.completeCycle)
        good.close()
        frozen.close()
        #expect(good.completeCycle)
        let both = [good, frozen]
        #expect(!both.allSatisfy { $0.completeCycle })
    }
}
