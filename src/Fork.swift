// What makes this app its own, and not Veylit.
//
// This app is a modified copy of Veylit (https://github.com/code-savan/veylit), MIT licensed.
// Our changes stay in files of their own where they can, so Veylit's fixes merge in cleanly.
// The name and the bundle ID live in `brand.env`; `scripts/brand.py` applies them when the app is built.

import Foundation

enum Fork {
    /// Veylit's updater would replace this app with the official one, so it stays off.
    static let takesVeylitUpdates = false
    /// Veylit counts the Macs that run it. This copy isn't one of them, and sends nothing.
    static let countsUsers = false
    /// The Desktops tab, its settings, and carrying windows to the notch. Off here, and nothing listens for drags.
    static let showsDesktops = false
    /// The ? in the island, and its card after an update. Off here: Settings > General lists the shortcuts.
    static let showsHelp = false
    /// The cog in the island. Off here: the menu bar icon has Settings, and so does opening the app again.
    static let showsCog = false
    /// Drop, which sends files to Windows PCs and Android phones. Off here: files dragged to the notch go to the Shelf.
    /// Its entry in Finder's Services menu is out of Info.plist too.
    static let showsDrop = false

    static let originalName = "Veylit"
    static let originalSource = URL(string: "https://github.com/code-savan/veylit")!
}
