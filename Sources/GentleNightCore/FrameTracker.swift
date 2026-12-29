/// One tracker per window lifetime. Only positive presentation timestamps
/// count as evidence. Monitor the fade in constant space, including long holds.
package struct FrameTracker: Sendable {
    package private(set) var lastSubmitted: Float?
    package private(set) var lastPresented: Float?
    package private(set) var fadeSteps = 0
    package private(set) var recoverySteps = 0
    package private(set) var blackPresented = false
    package private(set) var closed = false
    private var lastSubmitTime = -Double.infinity
    private var lastPresentationTime = 0.0
    private var highestFade: Float = 0
    private var lowestRecovery: Float = 1

    package init() {}

    package func needsFrame(_ progress: Float, now: Double, interval: Double) -> Bool {
        guard !closed, progress > 0 else { return false }
        if progress == 1 {
            // A dropped frame may never result in a callback. Bound the retry
            // rate even when the display is slow or temporarily unavailable.
            return !blackPresented && (lastSubmitted != 1 || now - lastSubmitTime >= 0.25)
        }
        return lastSubmitted != progress && now - lastSubmitTime >= interval
    }

    package mutating func submitted(_ progress: Float, at time: Double) {
        guard !closed else { return }
        lastSubmitted = progress
        lastSubmitTime = time
    }

    package mutating func presented(_ progress: Float, at time: Double, recovering: Bool) {
        guard !closed, time.isFinite, time > lastPresentationTime else { return }
        lastPresentationTime = time
        lastPresented = progress
        if progress == 1 {
            blackPresented = true
        } else if progress > 0 && progress < 1 {
            if recovering && blackPresented && progress < lowestRecovery {
                recoverySteps += 1
                lowestRecovery = progress
            } else if !recovering && !blackPresented && progress > highestFade {
                fadeSteps += 1
                highestFade = progress
            }
        }
    }

    package mutating func close() { closed = true }

    package var completeCycle: Bool {
        closed && fadeSteps >= 3 && blackPresented && recoverySteps >= 2
    }
}
