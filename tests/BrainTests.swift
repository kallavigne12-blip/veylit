// The free time between plans, the deadlines, and what Now Playing remembers.
import AppKit
import EventKit

@MainActor
func check(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: \(message)"); exit(1) }
}

@MainActor
func runTests() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Toronto")!
    func at(_ hour: Int, _ minute: Int = 0, day: Int = 11) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }
    func event(_ id: String, _ start: Date, _ end: Date) -> BrainState.Event { .init(id: id, title: id, start: start, end: end, place: nil, join: nil) }

    let day = [event("b", at(13), at(14)), event("a", at(9), at(10)), event("past", at(7), at(8)), event("tomorrow", at(9, day: 12), at(10, day: 12))]
    let slots = DaySlot.rest(of: day, now: at(8, 15), calendar: calendar)
    check(slots == [.free(from: at(8, 15), to: at(9)), .event(day[1]), .free(from: at(10), to: at(13)), .event(day[0]), .free(from: at(14), to: nil)],
          "the rest of the day, in order, with the gaps")
    check(DaySlot.rest(of: day, now: at(8, 45), calendar: calendar).first == .event(day[1]), "a short gap gets no line")
    check(DaySlot.rest(of: day, now: at(9, 30), calendar: calendar).first == .event(day[1]), "what's on now stays")
    let overlap = [event("long", at(9), at(12)), event("inside", at(10), at(11)), event("after", at(12), at(13))]
    check(DaySlot.rest(of: overlap, now: at(9), calendar: calendar).filter { if case .free = $0 { return true }; return false } == [.free(from: at(13), to: nil)],
          "no free time inside something longer")
    check(DaySlot.rest(of: day, now: at(20), calendar: calendar).isEmpty, "an evening with nothing left")
    check(Set(slots.map(\.id)).count == slots.count, "every line has an ID of its own")

    let due = [BrainState.Deadline(id: "later", title: "", due: at(9, day: 20)), .init(id: "today", title: "", due: at(1)), .init(id: "missed", title: "", due: at(9, day: 9))]
    check(DaySlot.ahead(due, now: at(15), calendar: calendar).map(\.id) == ["today", "later"], "due today still counts, soonest first")
    check(DaySlot.when(at(9, day: 12), now: at(23), calendar: calendar) == "tomorrow" && DaySlot.when(at(1, day: 14), now: at(23), calendar: calendar) == "in 3 days", "days are counted by date")
    check(DaySlot.length(5400) == "1 h 30 min" && DaySlot.length(7200) == "2 h" && DaySlot.length(1500) == "25 min", "lengths")

    var party = event("party", at(0), at(0, day: 12)); party.allDay = true
    check(DaySlot.rest(of: day + [party], now: at(8, 45), calendar: calendar).prefix(2) == [.event(party), .event(day[1])], "an all-day event stands first and takes no time")
    check(DaySlot.rest(of: [party], now: at(20), calendar: calendar) == [.event(party)], "and doesn't make the evening busy")
    check(DaySlot.next(of: day + [party], now: at(20), calendar: calendar)?.id == "tomorrow", "the first thing after today")

    let media = MediaModel.shared
    media.active = true; media.bundleID = "com.google.Chrome"; media.duration = 600; media.album = ""
    check(media.skips15, "videos jump by 15 seconds")
    media.album = "Black Sands"
    check(!media.skips15, "music sites go to the next song")
    check(MediaModel.nextRepeat(1) == 3 && MediaModel.nextRepeat(3) == 2 && MediaModel.nextRepeat(2) == 1, "repeat goes around")
    P.supportRoot = FileManager.default.temporaryDirectory.appendingPathComponent("veylit-played-\(ProcessInfo.processInfo.processIdentifier)")
    PlayedModel.shared.forget()
    media.title = "Kiara"; media.artist = "Bonobo"; media.playing = true
    PlayedModel.shared.keep(media)
    check(PlayedModel.shared.songs.isEmpty, "nothing from a browser is remembered")
    let uri = "spotify:track:" + String(repeating: "a1", count: 11)
    media.bundleID = "com.spotify.client"
    SecondPlayer.shared.heard("com.spotify.client", title: "Kiara", artist: "Bonobo", state: "Playing", uri: uri)
    PlayedModel.shared.keep(media); PlayedModel.shared.keep(media)
    check(PlayedModel.shared.songs.map(\.uri) == [uri] && PlayedModel.shared.before.isEmpty, "a song is kept once, and isn't in its own past")
    media.title = "Kong"
    check(PlayedModel.shared.before.count == 1 && PlayedModel.shared.uri(for: media) == nil, "the link belongs to one song")
    PlayedModel.shared.forget()
    try? FileManager.default.removeItem(at: P.supportRoot!)
    check(PlayedSong.webLink(uri)?.absoluteString == "https://open.spotify.com/track/" + String(repeating: "a1", count: 11), "the link to share")
    check(SecondPlayer.playScript("spotify:track:x\" to quit") == nil && PlayedSong.checked("https://bad.example") == nil, "only a real address reaches Spotify")
    check(PlayedSong.words("Kiara", "Bonobo", uri: nil) == "Kiara by Bonobo", "or the words, without a link")
    check(SleepTimer.isOver(.at(at(9)), now: at(9), track: "a", left: 100) && !SleepTimer.isOver(.at(at(10)), now: at(9), track: "b", left: 0), "stops at the time you picked")
    check(SleepTimer.isOver(.song("a"), now: at(9), track: "a", left: 1) && SleepTimer.isOver(.song("a"), now: at(9), track: "b", left: 99) && !SleepTimer.isOver(.song("a"), now: at(9), track: "a", left: 60), "or when the song ends")
    media.active = false; media.playing = false; media.title = ""; media.bundleID = ""; media.duration = 0; media.album = ""

    check(IslandTab.bar.contains(.today) && IslandTab.bar.contains(.needs), "both tabs are in the bar")
    P.set(true, "spacesTab")
    check(!P.spaces && !P.spacesDrag && !IslandTab.bar.contains(.spaces), "no Desktops tab, even for someone who had turned it on")
    P.defaults.removeObject(forKey: "spacesTab")
    let island = IslandModel.shared
    island.tab = .note
    check(!IslandTab.bar.contains(.note) && island.relevantTab != .note, "the note opens from its shortcut only")
    island.tab = .media
    check(!Help.announce(), "no card of shortcuts after an update")
    let keys = EditMenu.make().items.flatMap { $0.submenu?.items ?? [] }
    check(keys.contains { $0.keyEquivalent == "v" && $0.action == #selector(NSText.paste(_:)) && $0.target == nil && $0.keyEquivalentModifierMask == .command }, "⌘V reaches the text boxes in Settings")
    check(!P.drop && !IslandTab.bar.contains(.drop) && IslandTab.bar.contains(.shelf), "no Drop, and the Shelf stays")
    check(CardCalendar.allows(.notDetermined, granted: true) && !CardCalendar.allows(.notDetermined, granted: false) && !CardCalendar.allows(.denied, granted: true), "a yes counts at once, and a later no wins")
    island.mode = .expanded; island.tab = IslandTab.bar[0]
    island.step(-1)
    check(island.tab == IslandTab.bar.last, "the arrows go around")
    island.step(1)
    check(island.tab == IslandTab.bar[0], "both ways")
    island.tab = .note; island.step(1)
    check(island.tab == IslandTab.bar[0], "and start from the note")
    island.mode = .compact; island.step(1)
    check(island.tab == IslandTab.bar[0], "not while it is closed")
    media.active = true; media.bundleID = "com.google.Chrome"
    check(!LockCards.showsMedia, "no browser video on the lock screen")
    media.active = false; media.bundleID = ""
    print("PASS: free time, deadlines, and Now Playing")
    exit(0)
}

DispatchQueue.main.async { MainActor.assumeIsolated { do { try runTests() } catch { print("FAIL: \(error)"); exit(1) } } }
dispatchMain()
