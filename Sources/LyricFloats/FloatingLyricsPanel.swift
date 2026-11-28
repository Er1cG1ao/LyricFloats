import AppKit

@MainActor
final class FloatingLyricsPanel: NSPanel {
    private var clickThrough = true
    private var dragging = false
    private var lastCaptureState: Bool?

    func updateMouseHandling(clickThrough: Bool) {
        self.clickThrough = clickThrough
        guard !dragging else { return }

        let commandHeld = NSEvent.modifierFlags.contains(.command)
        let capturesMouse = !clickThrough || (commandHeld && frame.contains(NSEvent.mouseLocation))
        guard lastCaptureState != capturesMouse else { return }
        lastCaptureState = capturesMouse
        // Keep a hit surface on transparent pixels only while the window accepts input.
        backgroundColor = capturesMouse ? NSColor.black.withAlphaComponent(0.006) : .clear
        ignoresMouseEvents = !capturesMouse
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .leftMouseDown, event.modifierFlags.contains(.command) else {
            super.sendEvent(event)
            return
        }
        dragging = true
        defer {
            dragging = false
            updateMouseHandling(clickThrough: clickThrough)
        }
        performDrag(with: event)
    }
}
