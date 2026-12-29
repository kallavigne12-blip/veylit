// Draws the tabs with made-up data, so their look can be checked without installing the app.
// Not one of the tests: ONLY=Pictures ./scripts/test.sh
import AppKit
import SwiftUI

@MainActor
func draw() {
    _ = NSApplication.shared
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PICTURES"] ?? "/tmp/veylit-pictures")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    P.supportRoot = FileManager.default.temporaryDirectory.appendingPathComponent("veylit-pictures-\(ProcessInfo.processInfo.processIdentifier)")
    let island = IslandModel.shared, media = MediaModel.shared, now = Date()
    island.mode = .expanded

    func shot<V: View>(_ name: String, _ view: V) {
        let size = NSSize(width: island.compact ? 460 : 528, height: island.expandedContentHeight)
        let all = view.frame(width: size.width, height: size.height, alignment: .top).padding(20).background(Color.black).foregroundStyle(Ink.primary).environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: all)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: size.width + 40, height: size.height + 40), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("FAIL: \(name)"); return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        let wanted = host.fittingSize.height - 40
        print("\(name): \(Int(size.width)) x \(Int(size.height))" + (wanted > size.height + 1 ? "  TOO TALL by \(Int(wanted - size.height))" : ""))
    }

    Debug.demoMedia(playing: true)
    media.bundleID = "com.spotify.client"
    for song in ["Kiara", "Kong", "Eyesdown", "Kerala"] { media.title = song; media.artist = "Bonobo"; PlayedModel.shared.keep(media) }
    Debug.demoMedia(playing: true)
    media.shuffle = true; media.repeats = 1
    island.tab = .media
    shot("playing", PlayerCard())
    SleepTimer.shared.set(minutes: 30)
    media.title = "A very long title for a song that nobody would ever be able to read in full on one line"
    shot("playing-timer", PlayerCard())
    media.bundleID = "com.apple.Safari"; media.appName = "Safari"; media.album = ""; media.title = "How bridges work"; media.artist = "Made-up Channel"
    shot("video", PlayerCard())
    media.active = false; media.playing = false
    shot("nothing-playing", PlayerCard())

    CalendarModel.shared.connected = true
    let calendar = Calendar.current, midnight = calendar.startOfDay(for: now)
    func soon(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3600) }
    let board = TrelloBoard(id: "b", name: "School", url: "https://trello.com/b/x", lists: [:], labels: [:])
    TrelloNoteModel.shared.pretend(board, [])
    let mails = [BrainState.Mail(id: "18c2f0a1b2c3d4e5", latest: "1", from: "Sam Rivera", subject: "Thursday's meeting", why: "Asks if 2 PM still works for you", draft: "Hi Sam,\n\n2 PM works for me."),
                 .init(id: "18c2f0a1b2c3d4e6", latest: "1", from: "Maya Chen", subject: "Budget numbers", why: "Needs your numbers before Friday", draft: "Hi Maya,"),
                 .init(id: "text 1", latest: "1", from: "Alex Roy", subject: "2 h ago", why: "Asks if you come tonight", draft: "Hey! [yes / no]", chat: "+15145550123"),
                 .init(id: "messenger Lea", latest: "1", from: "Lea Martin", subject: "5 min ago", why: "Are you bringing the charger?", draft: "", messenger: true)]
    BrainModel.shared.pretend([.init(id: "0", title: "Alex's birthday", start: midnight, end: midnight.addingTimeInterval(86400), allDay: true),
                               .init(id: "1", title: "Stats", start: soon(-0.5), end: soon(0.5), place: "B-204"),
                               .init(id: "2", title: "Club call", start: soon(1), end: soon(2), join: URL(string: "https://meet.google.com/"))],
                              [.init(id: "d1", title: "Stats: Exam", due: soon(48)), .init(id: "d2", title: "Lab report", due: soon(200)), .init(id: "d3", title: "Essay", due: soon(300))], mails)
    island.tab = .today
    shot("today", DayCard())
    island.tab = .needs
    shot("needs-you", NeedsCard())
    BrainModel.shared.pretend([.init(id: "9", title: "Thermo", start: soon(30), end: soon(32))], [], [])
    shot("needs-you-empty", NeedsCard())
    island.tab = .today
    shot("today-empty", DayCard())

    func exam(_ id: String, _ title: String, _ days: Double) -> AddedCard {
        AddedCard(id: id, url: nil, added: now, card: CardDraft(title: title, list: .evaluations, kind: .exam, date: calendar.startOfDay(for: soon(days * 24)), place: "B-204", words: "exam " + title), seen: true)
    }
    let party = AddedCard(id: AddedCard.newID(), url: nil, added: now, card: CardDraft(title: "Fête Alex", list: .event, kind: .plain, date: calendar.startOfDay(for: soon(72)), words: "fête alex 9 janvier"), seen: true)
    TrelloNoteModel.shared.pretend(board, [party, exam("1", "Stats: Exam (30%)", 8), exam("2", "Thermo: Quiz", 12)])
    island.tab = .note
    shot("note", TrelloNoteCard())
    TrelloNoteModel.shared.text = "fete alex 9 janvier, meeting bcd 2 janvier 14h30, acheter cadeau alex 9 janvier"
    shot("note-events", TrelloNoteCard())
    TrelloNoteModel.shared.text = ""

    // The tour: moments of each new scene, then every card. Never with the real desktop picture.
    TourWallpaper.picture = nil
    for (scene, times) in [(TourScene.music, [3.0]), (.today, [0.8, 2.8, 4.42, 6.3]), (.needs, [2.6, 4.6, 6.4, 9.5]), (.note, [1.4, 3.0, 4.2, 5.0, 6.6, 9.0]), (.lock, [0.8, 3.0, 4.9, 7.8]), (.privacy, [1.0, 3.0]), (.devices, [1.6, 2.2, 4.0]), (.shelf, [7.3])] {
        Tour.frames(of: scene, at: times, to: folder.appendingPathComponent("tour").path, scale: 2)
    }
    for i in TourStep.shown.indices {
        let host = NSHostingView(rootView: Tour.card(i).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: Tour.size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(3))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("FAIL: tour card \(i + 1)"); continue }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("tour-card-\(i + 1).png"))
        window.contentView = nil
    }
    print("tour: \(TourStep.shown.count) cards")

    // The locked screen, at the size of a 13-inch MacBook Air.
    var toronto = Calendar(identifier: .gregorian); toronto.timeZone = TimeZone(identifier: "America/Toronto")!
    for (name, hour, code, cover) in [("lock-morning", 9, 1, 0.3), ("lock-sunset", 16, 2, 0.4), ("lock-night-snow", 22, 71, 0.9)] {
        let at = toronto.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: hour, minute: 42))!
        BrainModel.shared.pretend([.init(id: "1", title: "ABC1234 - Made-up course", start: at.addingTimeInterval(2520), end: at.addingTimeInterval(9720), place: "B-204"),
                                   .init(id: "2", title: "Dentist", start: at.addingTimeInterval(12000), end: at.addingTimeInterval(15000)),
                                   .init(id: "3", title: "ABC4321", start: at.addingTimeInterval(80000), end: at.addingTimeInterval(90000))], [], [])
        UsageModel.shared.pretend(54, [UsageRow(key: "/x/first-app", share: 19, runs: 9), UsageRow(key: UsageRow.rest, share: 13), UsageRow(key: "/x/second-app", share: 7, runs: 3),
                                       UsageRow(key: UsageRow.mail, share: 12, usual: 4, runs: 31, failed: 1), UsageRow(key: UsageRow.cards, share: 3, usual: 3, runs: 8)])
        LockSky.shared.pretend(at, weather: LockWeather(degrees: -3, code: code, cover: cover, read: Date()),
                               world: [Headline(title: "Trade talks enter a second day", date: at.addingTimeInterval(-1200)), Headline(title: "A made-up headline that is long enough to need two whole lines", date: at.addingTimeInterval(-4000))],
                               news: [Headline(title: "City opens its new waterfront tram line", date: at.addingTimeInterval(-2100)), Headline(title: "Researchers map a deep ocean trench", date: at.addingTimeInterval(-7300))],
                               away: AwayLine(since: at.addingTimeInterval(-2520), battery: 84, downloads: 1), battery: 81)
        let size = NSSize(width: 1470, height: 956), host = NSHostingView(rootView: LockSkyView())
        let window = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("FAIL: \(name)"); continue }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        // Two widgets with two stories each, the calendar, the bar and five rows.
        print("\(name): \(Int(host.bounds.width)) x \(Int(host.bounds.height)), \(LockSky.shared.spots.count == 13 ? "13 places to click" : "FAIL: \(LockSky.shared.spots)")")
    }
    try? FileManager.default.removeItem(at: P.supportRoot!)
    print("Pictures are in \(folder.path)")
    exit(0)
}

DispatchQueue.main.async { MainActor.assumeIsolated { draw() } }
RunLoop.main.run()
