import AppKit
import MetalKit
import GentleNightCore

/// Opt-in, bounded integration test. Never change the user's saved exclusions.
@MainActor final class WindowSmoke {
    static let schedule = try! FadeSchedule(startAfter: 0.2, blackAfter: 1.4)
    private let originalApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
    private let freezeSecond = CommandLine.arguments.contains("--smoke-freeze-second")
    private let dropBlack = CommandLine.arguments.contains("--smoke-drop-black")
    private let unavailable = CommandLine.arguments.contains("--smoke-unavailable")
    private let excludeFirst = CommandLine.arguments.contains("--smoke-exclude-first")
    private var remaining = 1
    private var cycle = 0
    private var injected = false
    private var failed = false
    private var removals = 0
    private var screens = [NSRect]()
    private var frames = [NSRect]()
    var selection: DisplaySelection { DisplaySelection(excluded: excludeFirst ? ["0"] : []) }

    static func smallRect(on screen: NSScreen) -> NSRect {
        NSRect(x: screen.frame.minX + 40, y: screen.frame.minY + 40, width: 256, height: 144)
    }
    var finished: Bool { remaining == 0 }

    func prepare(device: MTLDevice) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--smoke-cycles") {
            guard i + 1 < args.count, let n = Int(args[i + 1]), (1...1000).contains(n) else {
                print("Expected --smoke-cycles 1...1000")
                exit(2)
            }
            remaining = n
        }
        let connected = NSScreen.screens
        guard !connected.isEmpty else {
            print("WINDOW FAIL: no connected screen")
            exit(1)
        }
        print("WINDOW SCREENS \(connected.count)")
        if connected.count == 1 {
            print("MULTI-DISPLAY SKIP: only one logical screen")
            if freezeSecond || excludeFirst { exit(77) }
        }
        for (i, screen) in connected.enumerated() {
            let full = Overlay(frame: screen.frame, device: device)
            if full.window.frame != screen.frame { failed = true }
            full.close()
            if excludeFirst && i == 0 { continue }
            screens.append(screen.frame)
            frames.append(Self.smallRect(on: screen))
        }
        if frames.count != connected.count - (excludeFirst ? 1 : 0) { failed = true }
    }

    func checkFocus() {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != originalApp { failed = true }
    }

    func checkWindows(_ overlays: [Overlay]) {
        guard overlays.count == frames.count else { failed = true; return }
        for (i, overlay) in overlays.enumerated() {
            let window = overlay.window
            if !window.isVisible || !window.ignoresMouseEvents || window.frame != frames[i]
                || window.screen?.frame != screens[i] { failed = true }
        }
    }

    func skipDraw(index: Int, frames: FrameTracker, progress: Float) -> Bool {
        if freezeSecond && index == 1 && frames.lastSubmitted != nil {
            injected = true
            return true
        }
        if unavailable && index == 0 && progress == 1 && !injected {
            injected = true
            return true
        }
        return false
    }

    func dropConfirmation(index: Int, progress: Float) -> Bool {
        guard dropBlack && index == 0 && progress == 1 && !injected else { return false }
        injected = true
        return true
    }

    func recordRemoval(_ overlays: [Overlay]) {
        removals += 1
        if overlays.count != frames.count { failed = true }
        for (i, overlay) in overlays.enumerated() {
            let evidence = overlay.frames
            let ok = evidence.completeCycle && !overlay.window.isVisible
            if !ok { failed = true }
            print("WINDOW \(i + 1) fade=\(evidence.fadeSteps) black=\(evidence.blackPresented) recovery=\(evidence.recoverySteps) complete=\(ok)")
        }
    }

    func finishCycle(clean: Bool) -> Bool {
        cycle += 1
        remaining -= 1
        let exercised = !(dropBlack || unavailable || freezeSecond) || injected
        let pass = clean && !failed && removals == 1 && exercised
        let result = pass ? "PASS" : "FAIL"
        print("WINDOW \(result): cycle=\(cycle) windows=\(frames.count) clean=\(clean) injected=\(injected)")
        fflush(stdout)
        removals = 0
        injected = false
        return pass
    }
}
