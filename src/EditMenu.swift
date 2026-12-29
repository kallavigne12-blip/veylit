// The menu that makes ⌘C, ⌘V, ⌘X, ⌘A, ⌘Z and ⌘W work in Settings.
//
// A menu bar app shows no menus of its own, but macOS still finds these keys through one.
// Without it, text boxes in an ordinary window can only be pasted into with a right-click.

import AppKit

@MainActor
enum EditMenu {
    static func make() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(name: String, action: String, key: String)]) {
            let menu = NSMenu(title: title), holder = NSMenuItem()
            // No target, so each one goes to the box being typed in.
            for one in items { menu.addItem(withTitle: one.name, action: NSSelectorFromString(one.action), keyEquivalent: one.key) }
            holder.submenu = menu
            bar.addItem(holder)
        }
        add("Veylit", [])   // macOS keeps the first one for the app itself
        add("Edit", [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")])
        add("Window", [("Close", "performClose:", "w")])
        return bar
    }
}
