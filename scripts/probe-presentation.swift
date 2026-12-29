// Independent hosted-runner control. Use MetalKit's normal draw loop and a
// simple clear pass, without Gentle Night, its overlay or its timer.
import AppKit
import MetalKit

@MainActor final class Probe: NSObject, NSApplicationDelegate, MTKViewDelegate {
    var window: NSWindow!
    var queue: MTLCommandQueue!
    var submitted = 0
    var completed = 0
    var callbacks = 0
    var confirmed = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NSScreen.screens.first, let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else { exit(1) }
        queue = commandQueue
        let rect = NSRect(x: screen.frame.midX, y: screen.frame.midY, width: 64, height: 64)
        window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.ignoresMouseEvents = true
        let view = MTKView(frame: NSRect(origin: .zero, size: rect.size), device: device)
        view.preferredFramesPerSecond = 10
        view.delegate = self
        window.contentView = view
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in
            window.orderOut(nil)
            print("MetalKit control submitted=\(submitted) completed=\(completed) callbacks=\(callbacks) positive=\(confirmed)")
            guard completed > 0 else { exit(1) }
            exit(confirmed > 0 ? 0 : 77)
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        view.clearColor = MTLClearColorMake(submitted.isMultiple(of: 2) ? 0.1 : 0.3, 0, 0, 1)
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.endEncoding()
        command.addCompletedHandler { [self] buffer in
            if buffer.status == .completed { DispatchQueue.main.async { self.completed += 1 } }
        }
        drawable.addPresentedHandler { [self] frame in
            let time = frame.presentedTime
            DispatchQueue.main.async {
                self.callbacks += 1
                if time > 0 { self.confirmed += 1 }
            }
        }
        command.present(drawable)
        command.commit()
        submitted += 1
    }
}

DispatchQueue.global().asyncAfter(deadline: .now() + 15) { exit(124) }
MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let probe = Probe()
    app.delegate = probe
    withExtendedLifetime(probe) { app.run() }
}
