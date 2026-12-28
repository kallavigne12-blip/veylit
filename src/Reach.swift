// Where the island is, and when it takes the pointer: following you from screen to screen, and letting
// clicks through to whatever is underneath until a shortcut opens it.

import AppKit

extension P {
    /// What `preferredDisplay` holds when the island goes to the screen the pointer is on.
    static let pointerDisplay = "pointer"
    static var followsPointer: Bool { preferredDisplay == pointerDisplay }
    static var clickThrough: Bool { bool("clickThrough", false) }
}

enum Reach {
    /// How long the pointer stays on another screen before the island follows, so that crossing one doesn't move it.
    static let settle: TimeInterval = 0.35

    /// The screen a point is on. A point on the very top edge belongs to the screen below it.
    static func screen(at p: CGPoint, in frames: [CGRect]) -> Int? {
        frames.firstIndex { NSMouseInRect(p, $0, false) }
    }

    /// Whether the island takes the pointer. While clicks pass through, a closed island only takes
    /// something being dragged, so files can still be dropped on it.
    static func takesPointer(near: Bool, open: Bool, clickThrough: Bool, dragging: Bool) -> Bool {
        near && (open || !clickThrough || dragging)
    }
}
