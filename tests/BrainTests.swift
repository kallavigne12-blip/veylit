// Checks the file the helper writes, and the free time between plans.
import Foundation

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

    let json = """
    {"updated":"2027-01-11T13:00:00Z","events":[{"id":"1","title":"Class","start":"2027-01-11T14:00:00Z","end":"2027-01-11T15:00:00Z"}],
     "deadlines":[{"id":"d","title":"Form","due":"2027-01-11T22:00:00-05:00"}],
     "mails":[{"id":"m","from":"Sam","subject":"Hi","why":"Asks","draft":"Hello","link":"https://mail.google.com/x"}]}
    """
    let state = try BrainState.read(Data(json.utf8))
    check(state.events[0].start == at(9) && state.events[0].join == nil && state.mails[0].link != nil, "reads the helper's file")
    check((try? BrainState.read(Data("{}".utf8))) == nil, "refuses a file that isn't one")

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
    print("PASS: helper file, free time, and deadlines")
    exit(0)
}

DispatchQueue.main.async { MainActor.assumeIsolated { do { try runTests() } catch { print("FAIL: \(error)"); exit(1) } } }
dispatchMain()
