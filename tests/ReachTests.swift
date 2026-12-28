// Checks which screen the island follows to, and when a closed one lets clicks through.
import Foundation

@MainActor
func check(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: \(message)"); exit(1) }
}

@MainActor
func runTests() {
    // A laptop, a screen to its right, and one above the laptop.
    let frames = [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: 1440, y: 0, width: 1920, height: 1080), CGRect(x: 0, y: 900, width: 1440, height: 900)]
    func at(_ x: CGFloat, _ y: CGFloat) -> Int? { Reach.screen(at: CGPoint(x: x, y: y), in: frames) }
    check(at(700, 400) == 0 && at(2000, 500) == 1 && at(700, 1200) == 2, "each screen is found")
    check(at(700, 900) == 0, "the top edge belongs to the screen below it")
    check(at(5000, 5000) == nil, "nowhere is no screen")

    func takes(_ near: Bool, _ open: Bool, _ through: Bool, _ dragging: Bool) -> Bool { Reach.takesPointer(near: near, open: open, clickThrough: through, dragging: dragging) }
    check(takes(true, false, false, false), "normally, a closed island takes the pointer")
    check(!takes(true, false, true, false), "clicks go through a closed one when asked")
    check(takes(true, true, true, false), "an open one always takes them")
    check(takes(true, false, true, true), "a dragged file can still be dropped")
    check(!takes(false, true, true, true), "never away from the island")
    print("PASS: following the pointer and letting clicks through")
    exit(0)
}

DispatchQueue.main.async { MainActor.assumeIsolated { runTests() } }
dispatchMain()
