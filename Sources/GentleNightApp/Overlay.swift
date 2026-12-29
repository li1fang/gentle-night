import AppKit
import MetalKit
import CoreGraphics
import GentleNightCore

/// One click-through mask window covering one display.
@MainActor final class Overlay {
    let window: NSWindow
    let view: MTKView
    var frames = FrameTracker()
    init(frame: NSRect, device: MTLDevice) {
        // `frame` is in global coordinates. Do not pass `screen:` here: that initializer treats
        // contentRect as screen-relative and would offset the window twice on secondary displays.
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear; window.isOpaque = false; window.hasShadow = false
        window.level = .screenSaver; window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        view = MTKView(frame: NSRect(origin: .zero, size: frame.size), device: device)
        view.colorPixelFormat = .bgra8Unorm; view.isPaused = true; view.enableSetNeedsDisplay = false
        view.clearColor = MTLClearColorMake(0,0,0,0)
        view.wantsLayer = true; view.layer?.isOpaque = false
        window.contentView = view
        window.setFrame(frame, display: false)
    }
    func close() {
        frames.close()
        window.orderOut(nil)
        window.close()
    }
}

extension NSScreen {
    /// Stable across reconnects and restarts, unlike CGDirectDisplayID.
    var displayKey: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
