import AppKit
import MetalKit
import CoreGraphics
import IOKit.pwr_mgt
import GentleNightCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let renderer: Renderer
    let defaults = UserDefaults.standard
    var engine = SessionEngine(now: ProcessInfo.processInfo.systemUptime)
    var overlays = [Overlay]()
    var status: NSStatusItem!
    var timer: Timer?
    var assertion: IOPMAssertionID = 0
    var cursorHidden = false
    var pausedUntil = 0.0
    var previewStart: Double?
    var previewRecovery: (Double, Double)?
    var seed = UInt32.random(in: 1...UInt32.max)
    var activity = DisplayActivity()
    var lastAudioCheck = -1.0
    var audioActive: Bool? = false
    let smoke: WindowSmoke?
    let accelerated = CommandLine.arguments.contains("--accelerated")
    var sessionStart = 0.0
    var sawBlack = false
    var enabled: Bool { accelerated || defaults.bool(forKey: "enabled") }
    var mode: UInt32 { UInt32(max(0, min(2, defaults.integer(forKey: "mode")))) }
    /// Stores exclusions so newly connected displays dim by default.
    var selection: DisplaySelection {
        DisplaySelection(excluded: Set(defaults.stringArray(forKey: "excludedDisplays") ?? []))
    }
    var selectedScreens: [NSScreen] {
        let current = smoke?.selection ?? selection
        return NSScreen.screens.enumerated().compactMap { index, screen in
            let key = smoke == nil ? screen.displayKey : String(index)
            return current.includes(key) ? screen : nil
        }
    }
    var now: Double { ProcessInfo.processInfo.systemUptime }

    init(renderer: Renderer, smoke: Bool) {
        self.renderer = renderer; self.smoke = smoke ? WindowSmoke() : nil
        super.init()
        defaults.register(defaults: ["enabled": false, "mode": 2, "startMinutes": 10.0, "blackMinutes": 60.0, "recoverySeconds": 0.8, "audioHold": true, "hideCursor": false])
        reloadSchedule()
    }
    func reloadSchedule() {
        if accelerated { engine = SessionEngine(schedule: try! FadeSchedule(startAfter: 3, blackAfter: 12), now: now); return }
        engine = SessionEngine(schedule: (try? FadeSchedule(startAfter: defaults.double(forKey: "startMinutes")*60, blackAfter: defaults.double(forKey: "blackMinutes")*60, maximumRecoveryDuration: defaults.double(forKey: "recoverySeconds"))) ?? .standard, now: now)
    }
    func applicationWillFinishLaunching(_ notification: Notification) {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(activityChanged(_:)), name: name, object: nil)
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if smoke == nil {
            status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            status.button?.title = "☾"
            rebuildMenu()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged(_:)), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        sessionStart = now
        if let smoke {
            smoke.prepare(device: renderer.device)
            sessionStart = now
            engine = SessionEngine(schedule: WindowSmoke.schedule, now: sessionStart)
        }
        updatePower()
        scheduleTick(after: 0.05)
    }
    func scheduleTick(after interval: Double) {
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }
    func tick() {
        let time = now
        if accelerated && time-sessionStart >= 45 {
            print("LIVE SESSION: black endpoint observed = \(sawBlack); terminating and clearing overlay."); fflush(stdout)
            NSApplication.shared.terminate(nil); return
        }
        var u = 0.0
        if let smoke {
            let elapsed = time - sessionStart
            smoke.checkFocus()
            if elapsed >= 4 {
                // Check natural removal before any forced cleanup can hide a failure.
                let clean = overlays.isEmpty && engine.progress == 0 && !cursorHidden && assertion == 0
                if !smoke.finishCycle(clean: clean) {
                    clear()
                    exit(1)
                }
                if smoke.finished { exit(0) }
                sessionStart = now
                engine.reset(now: sessionStart)
                scheduleTick(after: 0.05)
                return
            }
            let fakeIdle = elapsed < 2.4 ? elapsed : elapsed - 2.4
            engine.update(now: time, inputIdle: fakeIdle, paused: elapsed >= 3.3)
            u = engine.progress
        } else if !activity.active {
            // Keep the bounded accelerated session clock running while suspended.
            u = 0
        } else if let start = previewStart {
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if time-start > 0.3 && idle < time-start-0.15 && previewRecovery == nil {
                previewRecovery = (time, min(1, (time-start)/8))
            }
            if time-start >= 10 && previewRecovery == nil { previewRecovery = (time, 1) }
            if let (began, from) = previewRecovery {
                u = engine.schedule.recoveryProgress(from: from, elapsed: time-began)
                if u == 0 { previewStart = nil; previewRecovery = nil; engine.reset(now: time) }
            } else { u = min(1, (time-start)/8) }
        } else if enabled {
            if time-lastAudioCheck >= 1 {
                audioActive = defaults.bool(forKey: "audioHold") && !accelerated ? AudioState.outputActive() : false
                lastAudioCheck = time
            }
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            // A failed audio query holds the screen visible; it is not evidence of silence.
            engine.update(now: time, inputIdle: idle, audio: audioActive != false, paused: time < pausedUntil)
            u = engine.progress
        }
        let recovering = engine.recovering || previewRecovery != nil
        if u > 0 {
            if overlays.isEmpty { createOverlays() }
            let requested = smoke == nil && defaults.bool(forKey: "hideCursor")
            let covered = requested && overlays.contains { $0.window.frame.contains(NSEvent.mouseLocation) }
            setCursorHidden(activity.shouldHideCursor(requested: requested, recovering: recovering, pointerCovered: covered))
            let interval = recovering ? 1.0/60 : (previewStart != nil || smoke != nil ? 1.0/30 : 1)
            draw(progress: Float(u), recovering: recovering, time: time, interval: interval)
            if accelerated && previewStart == nil && !recovering && u == 1 && !sawBlack && !overlays.isEmpty && overlays.allSatisfy({ $0.frames.blackPresented }) {
                sawBlack = true
                print("LIVE SESSION: black presented on all \(overlays.count) selected displays.")
                fflush(stdout)
            }
        } else { clear() }
        let interval = !overlays.isEmpty ? (recovering ? 1.0/60 : 0.1) : (smoke != nil || previewStart != nil ? 0.05 : 1)
        scheduleTick(after: interval)
    }
    func draw(progress: Float, recovering: Bool, time: Double, interval: Double) {
        let uniforms = MaskUniforms(progress: progress, mode: mode, seed: seed)
        for (index, overlay) in overlays.enumerated() {
            guard overlay.frames.needsFrame(progress, now: time, interval: interval) else { continue }
            if smoke?.skipDraw(index: index, frames: overlay.frames, progress: progress) == true { continue }
            let start = now
            let submitted = renderer.draw(view: overlay.view, uniforms: uniforms) { [weak overlay, weak smoke = self.smoke] timestamp in
                guard let overlay, !overlay.frames.closed else { return }
                if smoke?.dropConfirmation(index: index, progress: progress) == true { return }
                overlay.frames.presented(progress, at: timestamp, recovering: recovering)
            }
            let end = now
            if (smoke != nil || accelerated) && end - start > 0.1 {
                print("Slow Metal draw on window \(index + 1), \(Int((end - start) * 1000)) ms")
            }
            if submitted { overlay.frames.submitted(progress, at: end) }
        }
    }
    func createOverlays() {
        let frames = selectedScreens.map { screen in
            smoke == nil ? screen.frame : WindowSmoke.smallRect(on: screen)
        }
        overlays = frames.map { Overlay(frame: $0, device: renderer.device) }
        for overlay in overlays { overlay.window.orderFrontRegardless() }
        smoke?.checkWindows(overlays)
    }
    func setCursorHidden(_ hidden: Bool) {
        guard hidden != cursorHidden else { return }
        let id = CGMainDisplayID()
        let result = hidden ? CGDisplayHideCursor(id) : CGDisplayShowCursor(id)
        // Keep ownership if showing fails, so the next clear can try again.
        if result == .success { cursorHidden = hidden }
    }
    func clear() {
        for overlay in overlays { overlay.close() }
        if !overlays.isEmpty { smoke?.recordRemoval(overlays) }
        overlays.removeAll()
        setCursorHidden(false)
    }
    func updatePower() {
        let needed = activity.needsPower(enabled: enabled, smoke: smoke != nil, hasSelection: !selectedScreens.isEmpty)
        if needed && assertion == 0 {
            var id: IOPMAssertionID = 0
            let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Gentle Night visual idle protection" as CFString, &id)
            if result == 0 { assertion = id }
        } else if !needed && assertion != 0 {
            if IOPMAssertionRelease(assertion) == 0 { assertion = 0 }
        }
    }
    func rebuildMenu() {
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector, checked: Bool = false, tag: Int = 0) {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self; entry.state = checked ? .on : .off; entry.tag = tag; menu.addItem(entry)
        }
        item("Enable automatic fading", #selector(toggleEnabled), checked: enabled)
        item("Pause for 1 hour", #selector(pause))
        item("Restore now / cancel preview", #selector(restore))
        item("Preview: 8 seconds (auto-restores)", #selector(preview))
        menu.addItem(.separator())
        for (i, name) in ["Uniform", "Soft iris", "Probabilistic disappearance"].enumerated() {
            item(name, #selector(changeMode(_:)), checked: mode == UInt32(i), tag: i)
        }
        menu.addItem(.separator())
        let displays = NSMenuItem(title: "Displays to dim", action: nil, keyEquivalent: "")
        let displayMenu = NSMenu()
        let current = selection
        for screen in NSScreen.screens {
            guard let key = screen.displayKey, !key.isEmpty else {
                let unavailable = NSMenuItem(title: screen.localizedName + " (unavailable)", action: nil, keyEquivalent: "")
                unavailable.isEnabled = false
                displayMenu.addItem(unavailable)
                continue
            }
            let entry = NSMenuItem(title: screen.localizedName, action: #selector(toggleDisplay(_:)), keyEquivalent: "")
            entry.target = self; entry.representedObject = key; entry.state = current.includes(key) ? .on : .off
            displayMenu.addItem(entry)
        }
        displays.submenu = displayMenu; menu.addItem(displays)
        item("Hold while audio output is active", #selector(toggleAudio), checked: defaults.bool(forKey: "audioHold"))
        item("Try hiding cursor (experimental)", #selector(toggleCursor), checked: defaults.bool(forKey: "hideCursor"))
        item("Timing settings…", #selector(settings))
        item("Quit Gentle Night", #selector(quit))
        status.menu = menu
    }
    @objc func toggleEnabled() { if accelerated { quit(); return }; defaults.set(!enabled, forKey: "enabled"); restore(); updatePower(); rebuildMenu() }
    @objc func pause() { pausedUntil = now+3600; restore() }
    @objc func restore() { previewStart = nil; previewRecovery = nil; engine.reset(now: now); clear() }
    @objc func preview() { restore(); seed = .random(in: 1...UInt32.max); previewStart = now }
    @objc func changeMode(_ item: NSMenuItem) { defaults.set(item.tag, forKey: "mode"); restore(); rebuildMenu() }
    @objc func toggleDisplay(_ item: NSMenuItem) {
        guard let key = item.representedObject as? String else { return }
        var current = selection
        current.toggle(key)
        defaults.set(current.excluded.sorted(), forKey: "excludedDisplays")
        restore(); updatePower(); rebuildMenu()
    }
    @objc func toggleAudio() { defaults.set(!defaults.bool(forKey: "audioHold"), forKey: "audioHold"); lastAudioCheck = -1; restore(); rebuildMenu() }
    @objc func toggleCursor() { defaults.set(!defaults.bool(forKey: "hideCursor"), forKey: "hideCursor"); restore(); rebuildMenu() }
    @objc func activityChanged(_ notification: Notification) {
        switch notification.name {
        case NSWorkspace.willSleepNotification: activity.set(.systemSleep, blocked: true)
        case NSWorkspace.didWakeNotification: activity.set(.systemSleep, blocked: false)
        case NSWorkspace.screensDidSleepNotification: activity.set(.screenSleep, blocked: true)
        case NSWorkspace.screensDidWakeNotification: activity.set(.screenSleep, blocked: false)
        case NSWorkspace.sessionDidResignActiveNotification: activity.set(.inactiveSession, blocked: true)
        case NSWorkspace.sessionDidBecomeActiveNotification: activity.set(.inactiveSession, blocked: false)
        default: return
        }
        displayChanged(notification)
    }
    @objc func displayChanged(_ notification: Notification) {
        if smoke != nil {
            clear()
            print("WINDOW FAIL: display or session changed during smoke test.")
            fflush(stdout)
            exit(1)
        }
        restore()
        lastAudioCheck = -1
        guard status != nil else { return }
        updatePower()
        rebuildMenu()
    }
    @objc func settings() {
        restore()
        let alert = NSAlert(); alert.messageText = "Gentle Night timing"
        alert.informativeText = "Start / full black in total idle minutes; maximum recovery in seconds. Audio detection checks output streams, including possibly silent streams. Automatic screensavers must be configured separately."
        let stack = NSStackView(); stack.orientation = .vertical; stack.spacing = 8
        let keys = ["startMinutes", "blackMinutes", "recoverySeconds"]
        let labels = ["Start after minutes", "Black at minutes", "Maximum recovery seconds"]
        var fields = [NSTextField]()
        for (key,label) in zip(keys,labels) {
            stack.addArrangedSubview(NSTextField(labelWithString: label))
            let field = NSTextField(string: String(defaults.double(forKey:key))); fields.append(field); stack.addArrangedSubview(field)
        }
        stack.frame = NSRect(x:0,y:0,width:320,height:160); alert.accessoryView = stack
        alert.addButton(withTitle:"Save"); alert.addButton(withTitle:"Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let start = Double(fields[0].stringValue), let black = Double(fields[1].stringValue), let recovery = Double(fields[2].stringValue),
              recovery <= 5, (try? FadeSchedule(startAfter:start*60, blackAfter:black*60, maximumRecoveryDuration: recovery)) != nil else {
            let error = NSAlert(); error.messageText = "Use finite values: 0 ≤ start < black, recovery 0–5 seconds."; error.runModal(); return
        }
        for (key,field) in zip(keys,fields) { defaults.set(Double(field.stringValue)!,forKey:key) }; reloadSchedule()
    }
    @objc func quit() { NSApplication.shared.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) { timer?.invalidate(); clear(); if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 } }
}

@main struct Entry {
    @MainActor static func main() {
        do {
            let renderer = try Renderer()
            if CommandLine.arguments.contains("--diagnostics") {
                let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
                let audio: Any = AudioState.outputActive().map { $0 as Any } ?? NSNull()
                let data = try JSONSerialization.data(withJSONObject: ["inputIdleSeconds": idle, "audioOutputActive": audio], options: [.sortedKeys])
                print(String(decoding: data, as: UTF8.self)); return
            }
            if CommandLine.arguments.contains("--self-test") { try renderer.selfTest(); return }
            let application = NSApplication.shared
            if let id = Bundle.main.bundleIdentifier,
               NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
                FileHandle.standardError.write(Data("Gentle Night is already running. Quit the existing instance first.\n".utf8)); exit(1)
            }
            application.setActivationPolicy(.accessory)
            let delegate = AppDelegate(renderer: renderer, smoke: CommandLine.arguments.contains("--smoke-test"))
            application.delegate = delegate
            withExtendedLifetime(delegate) { application.run() }
        } catch {
            FileHandle.standardError.write(Data("Gentle Night: \(error)\n".utf8)); exit(1)
        }
    }
}
