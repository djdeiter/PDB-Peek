import AppKit
import SceneKit

final class InteractiveMoleculeView: SCNView {
    var beganInteraction: (() -> Void)?
    var picked: ((NSPoint) -> Void)?
    private var down: NSPoint?
    private var dragged = false
    override func mouseDown(with event: NSEvent) {
        beganInteraction?()
        down = convert(event.locationInWindow, from: nil); dragged = false
        super.mouseDown(with: event)
    }
    override func mouseDragged(with event: NSEvent) {
        if let down {
            let p = convert(event.locationInWindow, from: nil)
            if hypot(p.x-down.x, p.y-down.y) > 4 { dragged = true }
        }
        super.mouseDragged(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        if down != nil && !dragged { picked?(convert(event.locationInWindow, from: nil)) }
        down = nil
    }
    override func scrollWheel(with event: NSEvent) { beganInteraction?(); super.scrollWheel(with: event) }
}
