// The note that becomes Trello cards: what you're typing, what it will make, and sending it.
// CardNote.swift reads the words. TrelloClient.swift makes the cards. CardCheck.swift knows when to look them over.
// Evaluations also get an all-day event
// in the calendar, with a reminder a week before, and the event follows when the card's date changes.
// Parties, meetings and other events get no card: they wait under the note until you put them in the calendar.

import AppKit
@preconcurrency import EventKit
import Observation
import os
import Security
import SwiftUI

// MARK: - The key and the token

/// Kept in the login keychain, so they aren't in a file anyone can read.
enum TrelloVault {
    private static let service = "app.veylit.mac.trello"
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service + (P.testCopy ? ".test" : ""), kSecAttrAccount as String: "trello"]
    }

    static func read() -> TrelloKeys? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(TrelloKeys.self, from: data)
    }

    @discardableResult static func save(_ keys: TrelloKeys) -> Bool {
        guard let data = try? JSONEncoder().encode(keys) else { return false }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = data
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func forget() { SecItemDelete(query as CFDictionary) }
}

// MARK: - The calendar

enum CalendarProblem: Error {
    case closed, noGoogle, refused(String)
    var text: String {
        switch self {
        case .closed: return "Connect your calendar in Settings > Notes, then try again."
        case .noGoogle: return "No Google calendar found. Add or pick one in Settings > Notes."
        case .refused(let why): return "Your calendar didn't take it. " + why
        }
    }
}

@MainActor
enum CardCalendar {
    private static var store = EKEventStore()
    /// You just said yes. macOS can go on answering "not asked yet" to an app that is already open.
    private static var granted = false

    static var allowed: Bool { allows(EKEventStore.authorizationStatus(for: .event), granted: granted) }
    static func allows(_ status: EKAuthorizationStatus, granted: Bool) -> Bool {
        status == .fullAccess || status == .authorized || (granted && status == .notDetermined)
    }

    /// A store made before the answer can stay empty, so a new one takes its place.
    static func grant() async {
        granted = true
        store = await openStore()
    }
    /// Asking again shows nothing once you have answered.
    static func openStore() async -> EKEventStore {
        let new = EKEventStore()
        _ = try? await new.requestFullAccessToEvents()
        return new
    }

    /// Calendars that events can be added to.
    static var choices: [EKCalendar] {
        guard allowed else { return [] }
        return store.calendars(for: .event).filter(\.allowsContentModifications)
            .sorted { ($0.source?.title ?? "", $0.title) < ($1.source?.title ?? "", $1.title) }
    }

    static func isGoogle(_ calendar: EKCalendar) -> Bool {
        let account = calendar.source?.title.lowercased() ?? ""
        return account.contains("google") || account.contains("gmail") || calendar.title.lowercased().contains("@gmail.")
    }

    /// The one picked in Settings, or the main calendar of the Google account. Never another one by itself.
    static var target: EKCalendar? {
        guard allowed else { return nil }
        let all = choices
        if let id = P.defaults.string(forKey: "noteCalendar"), let picked = all.first(where: { $0.calendarIdentifier == id }) { return picked }
        let google = all.filter(isGoogle)
        // Google names the main calendar after the account. Someone who shares theirs with you has an address for a name too.
        let usual = store.defaultCalendarForNewEvents
        return google.first { $0.title == $0.source?.title } ?? google.first { $0.calendarIdentifier == usual?.calendarIdentifier }
            ?? google.first { $0.title.contains("@") } ?? google.first
    }

    /// Why there is nowhere to put an event, if there isn't.
    static var problem: CalendarProblem? { !allowed ? .closed : (target == nil ? .noGoogle : nil) }

    /// What the AI can look through: the next eight weeks, without guests or descriptions.
    static func clues(now: Date = Date()) -> [CardClue] {
        guard allowed, let end = Calendar.current.date(byAdding: .day, value: 56, to: now) else { return [] }
        let range = store.predicateForEvents(withStart: Calendar.current.startOfDay(for: now), end: end, calendars: nil)
        return store.events(matching: range).sorted { $0.startDate < $1.startDate }.prefix(250).map {
            CardClue.event($0.title ?? "", start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay, place: $0.location)
        }
    }

    static func add(_ card: CardDraft, on day: Date, link: String?) throws -> String {
        guard let calendar = target else { throw CocoaError(.featureUnsupported) }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = card.title
        event.location = card.place
        event.isAllDay = true
        event.startDate = Calendar.current.startOfDay(for: day)
        event.endDate = event.startDate
        event.url = link.flatMap { URL(string: $0) }
        // An all-day event starts at midnight: a week before, at 9 in the morning.
        event.addAlarm(EKAlarm(relativeOffset: (-7 * 24 + 9) * 3600))
        try store.save(event, span: .thisEvent, commit: true)
        guard let id = event.eventIdentifier, !id.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        return id
    }

    /// A party or a meeting: all day, or for an hour unless the note gives an end. Twice the same makes one.
    static func addEvent(_ card: CardDraft) throws {
        if let problem { throw problem }
        guard let calendar = target, let date = card.date else { throw CalendarProblem.refused("") }
        let start = card.hasTime ? date : Calendar.current.startOfDay(for: date), end = card.hasTime ? start.addingTimeInterval(Double(card.minutes ?? 60) * 60) : start
        let near = store.predicateForEvents(withStart: start, end: start.addingTimeInterval(card.hasTime ? 60 : 86400), calendars: [calendar])
        if store.events(matching: near).contains(where: { $0.title == card.title && $0.isAllDay != card.hasTime && ($0.isAllDay || $0.startDate == start) }) { return }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = card.title
        event.location = card.place
        event.isAllDay = !card.hasTime
        event.startDate = start
        event.endDate = end
        do { try store.save(event, span: .thisEvent, commit: true) } catch {
            Logger(subsystem: "app.veylit.mac", category: "calendar").error("Couldn't save an event: \(error.localizedDescription, privacy: .public)")
            throw CalendarProblem.refused(error.localizedDescription)
        }
    }

    private static func find(_ link: CardEvent) -> EKEvent? {
        if let event = store.event(withIdentifier: link.event) { return event }
        // Google can give an event a new ID when it syncs.
        let start = Calendar.current.startOfDay(for: link.day)
        let near = store.predicateForEvents(withStart: start, end: start.addingTimeInterval(86400), calendars: nil)
        return store.events(matching: near).first { $0.isAllDay && $0.title == link.title }
    }

    static func has(_ link: CardEvent) -> Bool { allowed && find(link) != nil }

    /// An event you already have for it, so it isn't added twice.
    static func existing(_ title: String, on date: Date, card: String) -> CardEvent? {
        guard allowed else { return nil }
        let link = CardEvent(card: card, event: "", title: title, day: Calendar.current.startOfDay(for: date))
        return find(link)?.eventIdentifier.map { CardEvent(card: card, event: $0, title: title, day: link.day) }
    }

    static func move(_ link: CardEvent, to day: Date) -> CardEvent? {
        change(link) { event in
            event.startDate = Calendar.current.startOfDay(for: day)
            event.endDate = event.startDate
        }
    }

    /// Makes the event say what the card says.
    static func match(_ link: CardEvent, _ card: CardDraft) -> CardEvent? {
        change(link) { event in
            event.title = card.title
            event.location = card.place
            if let date = card.date {
                event.startDate = Calendar.current.startOfDay(for: date)
                event.endDate = event.startDate
            }
        }
    }

    private static func change(_ link: CardEvent, _ edit: (EKEvent) -> Void) -> CardEvent? {
        guard allowed, let event = find(link) else { return nil }
        edit(event)
        do { try store.save(event, span: .thisEvent, commit: true) } catch { return nil }
        var new = link
        new.day = event.startDate
        new.title = event.title ?? link.title
        new.event = event.eventIdentifier ?? link.event
        return new
    }

    static func remove(_ link: CardEvent) {
        guard allowed, let event = find(link) else { return }
        try? store.remove(event, span: .thisEvent, commit: true)
    }
}

// MARK: - The note

@MainActor @Observable
final class TrelloNoteModel {
    static let shared = TrelloNoteModel()

    enum Phase: Equatable { case writing, sending, sent(String), failed(String) }

    /// What you changed by hand on a card in the preview. It wins over what the words say.
    private struct Change { var title: String?; var list: CardList?; var date: Date?; var hasTime = false; var place: String? }

    var text = "" { didSet { if text != oldValue { reread() } } }
    private(set) var drafts: [CardDraft] = []
    /// File names of the pictures in the note.
    private(set) var pictures: [String] = P.defaults.stringArray(forKey: "notePictures") ?? [] { didSet { P.set(pictures, "notePictures") } }
    private(set) var phase = Phase.writing
    /// Notes the AI is checking, or that Trello couldn't take yet.
    private(set) var waiting: [WaitingNote] = []
    /// True when the check was confirmed with a date missing, so the card asks for it.
    private(set) var asksForDate = false
    /// Cards nobody has checked yet, as they are in Trello.
    private(set) var added: [AddedCard] = []
    /// The same cards with your corrections, while the check is open.
    private(set) var fixed: [String: CardDraft] = [:]
    /// Your next weeks, to compare dates with.
    private(set) var schedule: [CardClue] = []
    /// Cards to take off the board when the check is saved.
    private(set) var dropped: Set<String> = []
    /// Shows the check in place of the note.
    var checking = false { didSet { if checking && !oldValue { openCheck() } } }
    private(set) var board: TrelloBoard?
    private(set) var connecting = false
    /// Why connecting didn't work.
    private(set) var problem: String?
    /// Where evaluations go, for the line under the note.
    private(set) var calendarName: String?

    @ObservationIgnored private var changes: [Int: Change] = [:]
    @ObservationIgnored private var keys: TrelloKeys?
    @ObservationIgnored private var lastSent: (text: String, pictures: [String], cards: [String], events: [String], changed: [AddedCard])?
    @ObservationIgnored private var sentCount = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var following = false
    @ObservationIgnored private var working = false

    var connected: Bool { board != nil }
    var canSend: Bool { connected && !(drafts.isEmpty && pictures.isEmpty) && phase != .sending }
    /// A check was asked for, and not done or put off yet.
    private(set) var asked = P.bool("noteCheckWaits", false) { didSet { P.set(asked, "noteCheckWaits") } }
    var checkWaits: Bool { asked && !added.isEmpty && connected }
    /// Shown under the empty note, each with a circle that puts it in the calendar.
    var unconfirmed: [AddedCard] { connected && drafts.isEmpty && pictures.isEmpty ? CardCheck.evaluations(added) : [] }
    /// How many cards the AI is looking at now.
    var readsPicture: Bool { waiting.first.map { !$0.ready && !$0.pictures.isEmpty } ?? false }
    var reading: Int { waiting.first.map { $0.ready ? 0 : $0.cards.count } ?? 0 }
    var canUndo: Bool { if case .sent = phase { return lastSent != nil } else { return false } }

    /// Subjects seen before, so a course name alone counts as school.
    var courses: [String] {
        get { (P.defaults.stringArray(forKey: "noteCourses") ?? []) }
        set { P.set(newValue, "noteCourses"); reread() }
    }

    func start() {
        if let data = P.defaults.data(forKey: "trelloBoard") { board = try? JSONDecoder().decode(TrelloBoard.self, from: data) }
        if let data = try? Data(contentsOf: Self.file) { links = (try? JSONDecoder().decode([CardEvent].self, from: data)) ?? [] }
        if let data = try? Data(contentsOf: Self.addedFile) { added = (try? JSONDecoder().decode([AddedCard].self, from: data)) ?? [] }
        if let data = try? Data(contentsOf: Self.waitingFile) { waiting = (try? JSONDecoder().decode([WaitingNote].self, from: data)) ?? [] }
        text = P.defaults.string(forKey: "noteText") ?? ""
        let t = Timer(timeInterval: 300, repeats: true) { _ in MainActor.assumeIsolated { TrelloNoteModel.shared.follow(); TrelloNoteModel.shared.work(); TrelloNoteModel.shared.askForCheck() } }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
        cleanPictures()
        follow()
        work()
    }

    func lookAtCalendar() { calendarName = CardCalendar.target?.title }

    // MARK: writing

    private func reread() {
        P.set(text.isEmpty ? nil : text, "noteText")
        // Undo stays for its few seconds, even if you start the next note.
        if case .failed = phase { phase = .writing }
        asksForDate = false
        let found = NoteReader.read(text, now: Date(), courses: courses)
        changes = changes.filter { $0.key < found.count }
        var new: [CardDraft] = []
        for (i, draft) in found.enumerated() {
            var d = draft
            if let c = changes[i] {
                if let title = c.title { d.title = title; d.mine.append(.title) }
                if let list = c.list { d.list = list; d.mine.append(.list) }
                if let date = c.date { d.date = date; d.hasTime = c.hasTime; d.mine.append(.date) }
                if let place = c.place { d.place = place; d.mine.append(.place) }
            }
            new.append(d)
        }
        // The card grows and shrinks with the number of rows.
        if new.count == drafts.count { drafts = new } else { withAnimation(Motion.pick(Motion.morph)) { drafts = new } }
    }

    /// A correction made by hand in the preview.
    func change(_ i: Int, to new: CardDraft) {
        guard drafts.indices.contains(i) else { return }
        let old = drafts[i]
        var c = changes[i] ?? Change()
        if new.title != old.title { c.title = new.title }
        if new.list != old.list { c.list = new.list }
        if new.date != old.date { c.date = new.date; c.hasTime = new.hasTime }
        if new.place != old.place { c.place = new.place }
        changes[i] = c
        drafts[i] = new
        drafts[i].mine = [c.title == nil ? nil : .title, c.list == nil ? nil : .list, c.date == nil ? nil : .date, c.place == nil ? nil : .place].compactMap { $0 }
    }

    /// True when the clipboard had a picture to take.
    func pastePictures() -> Bool {
        guard !checking, IslandModel.shared.mode == .expanded, IslandModel.shared.tab == .note else { return false }
        let new = NotePictures.pasted()
        guard !new.isEmpty else { return false }
        if case .failed = phase { phase = .writing }
        withAnimation(Motion.pick(Motion.morph)) { pictures += new.prefix(max(0, NotePictures.most - pictures.count)).compactMap(NotePictures.save) }
        return true
    }
    func removePicture(_ name: String) { withAnimation(Motion.pick(Motion.morph)) { pictures.removeAll { $0 == name } }; cleanPictures() }
    private func cleanPictures() { NotePictures.clean(keep: Set(pictures + waiting.flatMap(\.pictures) + (lastSent?.pictures ?? []))) }

    /// Puts a note back where you write.
    private func giveBack(_ old: String, _ images: [String]) {
        text = text.isEmpty ? old : (old.isEmpty ? text : old + "\n" + text)
        pictures = images + pictures
    }

    // MARK: sending

    func client() -> TrelloClient? {
        if keys == nil { keys = TrelloVault.read() }
        return keys.map { TrelloClient(keys: $0) }
    }

    /// The note clears at once. Its cards wait for the AI, then go to Trello by themselves.
    func send() {
        guard canSend else { return }
        let wanted = drafts.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !wanted.isEmpty || !pictures.isEmpty else { return }
        guard pictures.isEmpty || (P.bool("noteFill", true) && Self.program != nil) else {
            phase = .failed("Only Claude can read a picture. Turn it on in Settings > Notes.")
            return
        }
        learn(wanted.compactMap { CardLesson(picked: $0) })
        setWaiting(waiting + [WaitingNote(text: text, cards: wanted.map { ReadCard(card: $0) }, pictures: pictures)])
        pictures = []
        changes = [:]
        text = ""
        haptic(.levelChange)
        work()
    }

    private static var waitingFile: URL { P.support("Trello").appendingPathComponent("waiting.json") }

    private func setWaiting(_ new: [WaitingNote]) {
        withAnimation(Motion.pick(Motion.morph)) { waiting = new }
        try? FileManager.default.createDirectory(at: Self.waitingFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(new).write(to: Self.waitingFile, options: .atomic)
    }

    /// Gives you back the last note, before its cards are made.
    func takeBack() {
        guard phase != .sending, let last = waiting.last else { return }
        setWaiting(waiting.filter { $0.id != last.id })
        giveBack(last.text, last.pictures)
    }

    /// Takes the oldest note that waits: the AI first, then Trello. What fails is tried again by the timer.
    func work() {
        guard !working, let note = waiting.first, let board else { return }
        guard let client = client() else { phase = .failed(TrelloProblem.refused.text); return }
        working = true
        Task {
            let ready = note.ready ? note : await read(note, on: board, with: client)
            // You can take the note back while the AI reads it.
            guard waiting.contains(where: { $0.id == note.id }) else { working = false; return work() }
            if !ready.ready || ready.cards.isEmpty {
                // A picture without Claude is worth nothing, so you get it back.
                setWaiting(waiting.filter { $0.id != note.id })
                giveBack(note.text, note.pictures)
                phase = .failed(ready.ready ? "Claude found no task in the picture." : "Claude couldn't read the picture. Try again.")
                working = false
                return work()
            }
            setWaiting(waiting.map { $0.id == ready.id ? ready : $0 })
            while phase == .sending { try? await Task.sleep(for: .milliseconds(300)) }
            guard waiting.contains(where: { $0.id == note.id }) else { working = false; return work() }
            phase = .sending
            let made = await make(ready, on: board, with: client)
            working = false
            if made { work() }
        }
    }

    /// True when the note is done with.
    private func make(_ note: WaitingNote, on board: TrelloBoard, with client: TrelloClient) async -> Bool {
        var made: [AddedCard] = []
        do {
            for one in note.cards {
                if one.card.list == .event {
                    made.append(AddedCard(id: AddedCard.newID(), url: nil, added: Date(), card: one.card, filled: one.filled, seen: one.seen, mail: one.mail, noMail: one.noMail))
                    continue
                }
                if let same = one.same {
                    var old = CardCheck.draft(same, on: board)
                    let before = old.card
                    (old.card, old.filled) = CardMatch.merge(one.card, into: before, filled: one.filled)
                    old.before = before; old.moreBefore = old.more; old.mail = one.mail; old.noMail = one.noMail
                    old.more = CardFill.withLink(old.more, one.mail)
                    old.seen = one.seen; old.classTitle = one.classTitle
                    do {
                        try await client.update(old.id, from: before, to: old.card, more: old.more, oldMore: old.moreBefore, on: board)
                        made.append(old)
                        continue
                    } catch TrelloProblem.other(404) {
                        // Deleted in the meantime, so it's a new card after all.
                    }
                }
                let more = CardFill.withLink("", one.mail)
                let card = try await client.create(one.card, more: more, on: board)
                made.append(AddedCard(id: card.id, url: card.url, added: Date(), card: one.card, more: more, filled: one.filled, seen: one.seen, mail: one.mail, noMail: one.noMail, classTitle: one.classTitle))
            }
        } catch {
            // All or nothing: a second try mustn't make the first cards twice.
            var stuck = 0
            for one in made { do { try await takeOff(one, on: board, with: client) } catch { stuck += 1 } }
            let why = (error as? TrelloProblem)?.text ?? "Trello sent an answer that can't be read."
            guard stuck > 0 else { phase = .failed(why + " Your note is kept and will be sent again."); return false }
            setWaiting(waiting.filter { $0.id != note.id })
            giveBack(note.text, note.pictures)
            phase = .failed(why + " Check Trello: \(stuck) of the cards may be there already.")
            return true
        }

        setWaiting(waiting.filter { $0.id != note.id })
        learn(from: note.cards.map(\.card))
        let ids = Set(made.map(\.id)), changed = made.filter { $0.before != nil }
        setAdded(added.filter { !ids.contains($0.id) } + made)
        lastSent = (text: note.text, pictures: note.pictures, cards: made.filter { $0.before == nil && !$0.isLocal }.map(\.id), events: made.filter(\.isLocal).map(\.id), changed: changed)
        say(CardEvent.summary(made.map(\.card), updated: changed.count))
        return true
    }

    /// Removes a card the note made, or puts back one it changed.
    private func takeOff(_ one: AddedCard, on board: TrelloBoard, with client: TrelloClient) async throws {
        if one.isLocal { return }
        if let before = one.before { try await client.update(one.id, from: one.card, to: before, more: one.moreBefore, oldMore: one.more, on: board) }
        else { try await client.delete(one.id) }
    }

    /// Shows what was done for a few seconds. Undo goes away with it.
    private func say(_ text: String) {
        phase = .sent(text)
        haptic(.levelChange)
        sentCount += 1
        let mine = sentCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            MainActor.assumeIsolated {
                let model = TrelloNoteModel.shared
                guard model.sentCount == mine else { return }
                model.lastSent = nil
                model.cleanPictures()
                if case .sent = model.phase { model.phase = .writing }
            }
        }
    }

    /// Takes the cards and events back, and gives you the note again.
    func undo() {
        guard canUndo, let last = lastSent, let board, let client = client() else { return }
        lastSent = nil
        phase = .sending
        Task {
            var failed = 0
            for card in last.cards { do { try await client.delete(card) } catch { failed += 1 } }
            for one in last.changed { do { try await takeOff(one, on: board, with: client) } catch { failed += 1 } }
            // An event exists only if the card was checked in the meantime.
            for link in links where last.cards.contains(link.card) { CardCalendar.remove(link) }
            setLinks(links.filter { !last.cards.contains($0.card) })
            setAdded(added.filter { one in !last.cards.contains(one.id) && !last.events.contains(one.id) && !last.changed.contains { $0.id == one.id } })
            giveBack(last.text, last.pictures)
            phase = failed == 0 ? .writing : .failed("\(failed) of the cards couldn't be put back. Check Trello.")
        }
    }

    /// Remembers what an exam was about. Only exams: a presentation can be for a club.
    private func learn(from cards: [CardDraft]) {
        var known = courses
        for card in cards {
            guard card.list == .evaluations, let course = card.course, course.count > 1 else { continue }
            if !known.contains(where: { $0.caseInsensitiveCompare(course) == .orderedSame }) { known.append(course) }
        }
        if known != courses { P.set(known, "noteCourses") }
    }

    /// Corrections the AI follows next time.
    private(set) var lessons: [CardLesson] = (P.defaults.data(forKey: "noteLessons")).flatMap { try? JSONDecoder().decode([CardLesson].self, from: $0) } ?? [] {
        didSet { P.set(try? JSONEncoder().encode(lessons), "noteLessons") }
    }
    private func learn(_ new: [CardLesson]) { if !new.isEmpty { lessons = CardLesson.add(new, to: lessons) } }
    func forgetLessons() { lessons = [] }

    // MARK: the AI

    /// Made-up cards, for tests/Pictures.swift.
    func pretend(_ board: TrelloBoard, _ cards: [AddedCard]) { self.board = board; added = cards }

    /// What Settings says about it.
    static var program: String? { CardFill.program() }

    /// Lets Claude check the cards. Without an answer they go to Trello as they are, and the evening check says so.
    private func read(_ note: WaitingNote, on board: TrelloBoard, with client: TrelloClient) async -> WaitingNote {
        var new = note
        new.ready = true
        guard P.bool("noteFill", true), let program = Self.program else { new.ready = note.pictures.isEmpty; return new }
        let cards = (try? await client.cards(on: board.id)) ?? []
        let clues = CardCalendar.clues() + cards.suffix(200).map { CardClue.card($0) }
        let images = note.pictures.compactMap(NotePictures.data)
        let question = CardFill.question(note.cards.map(\.card), note: note.text, clues: clues, lessons: lessons, now: Date())
        let wantsMail = P.bool("noteFillMail", true)
        guard let reply = await CardFill.ask(question, program: program, mail: wantsMail, pictures: images, model: P.defaults.string(forKey: "cardModel") ?? "opus") else {
            new.ready = note.pictures.isEmpty
            return new
        }
        let answers = reply.answers
        for i in new.cards.indices {
            guard let answer = answers.first(where: { $0.card == i + 1 }) else { continue }
            let (card, filled) = CardFill.apply(answer, to: new.cards[i].card, clues: clues, now: Date())
            new.cards[i] = CardFill.finish(answer, card, filled, clues: clues)
        }
        if !images.isEmpty { new.cards += CardFill.pictured(answers, clues: clues, now: Date()) }
        if wantsMail, !reply.sawMail { for i in new.cards.indices { new.cards[i].noMail = true } }
        return new
    }

    // MARK: the evening check

    private static var addedFile: URL { P.support("Trello").appendingPathComponent("added.json") }

    private func setAdded(_ new: [AddedCard]) {
        added = new
        if new.isEmpty { asked = false }
        try? FileManager.default.createDirectory(at: Self.addedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(new).write(to: Self.addedFile, options: .atomic)
    }

    /// Once a day, at the time you picked.
    func askForCheck() {
        guard P.bool("noteCheck", true), connected, !LockCards.isLocked else { return }
        let last = P.defaults.object(forKey: "noteChecked") as? Date
        let minute = P.defaults.object(forKey: "noteCheckMinute") as? Int ?? CardCheck.usualMinute
        guard CardCheck.isDue(added, now: Date(), last: last, minute: minute) else { return }
        P.set(Date(), "noteChecked")
        asked = true
        LiveCenter.shared.post(title: CardCheck.title(added.count), detail: "Evaluations and events go in your calendar once you check them.", kind: "cards")
    }

    /// Reads the cards again, so the check shows what is in Trello and not what we remember.
    private func openCheck() {
        asksForDate = false
        refresh()
    }

    /// Asks Trello for the cards nobody has checked yet.
    func refresh() {
        schedule = CardCalendar.clues()
        guard phase != .sending, let board, let client = client() else { return }
        let start = Date()
        Task {
            guard let cards = try? await client.cards(on: board.id), phase != .sending else { return }
            // A card made while Trello was answering isn't in the answer, and it isn't gone either.
            var now = CardCheck.refreshed(added.filter { $0.added < start }, cards, on: board) + added.filter { $0.added >= start }
            // Evaluations on the board that never reached the calendar come back, so none gets lost.
            if CardCalendar.allowed {
                now += CardCheck.forgotten(cards, on: board, known: Set(now.map(\.id) + links.map(\.card)), now: start)
                    .filter { one in one.card.date.map { CardCalendar.existing(one.card.title, on: $0, card: one.id) == nil } ?? false }
            }
            // What changed in Trello is newer than a correction you haven't confirmed.
            for one in now where added.contains(where: { $0.id == one.id && $0.card != one.card }) { fixed[one.id] = nil }
            if now != added { withAnimation(Motion.pick(Motion.morph)) { setAdded(now) } }
            if now.isEmpty { checking = false }
        }
    }

    /// Not now. The cards wait for the next evening, or for a click on "Check".
    func postponeCheck() {
        asked = false
        withAnimation(Motion.pick(Motion.morph)) { checking = false }
    }

    /// Why the card's date looks wrong, if it does.
    func doubt(_ one: AddedCard) -> String? { CardMatch.doubt(checked(one), classTitle: one.classTitle, clues: schedule) }

    /// The card as you want it.
    func checked(_ one: AddedCard) -> CardDraft { fixed[one.id] ?? one.card }
    func fix(_ id: String, to new: CardDraft) { fixed[id] = new; asksForDate = false }
    func drop(_ id: String) { if dropped.contains(id) { dropped.remove(id) } else { dropped.insert(id) } }

    /// Sends your corrections to Trello and the calendar, and ends the check.
    func finishCheck() { finish(added) }

    /// The circle beside an evaluation under the note: this one is right, so it goes in the calendar now.
    func confirm(_ one: AddedCard) {
        asksForDate = false
        // Without a calendar there is nowhere to put it, so it stays under the note.
        if [.evaluations, .event].contains(checked(one).list), !dropped.contains(one.id), let problem = CardCalendar.problem {
            phase = .failed(problem.text)
            return
        }
        finish([one])
    }

    private func finish(_ all: [AddedCard]) {
        guard let board, phase != .sending else { return }
        guard let client = client() else { phase = .failed(TrelloProblem.refused.text); return }
        phase = .sending
        Task {
            var done: Set<String> = [], corrected = 0, events = 0, withoutEvent = 0, undated = false, why: String?
            for one in all {
                let new = checked(one)
                // It stays in the check until it has a date.
                if !dropped.contains(one.id), !one.elsewhere, new.needsDate { undated = true; continue }
                do {
                    if dropped.contains(one.id), one.isLocal {
                        corrected += 1
                    } else if !dropped.contains(one.id), new.list == .event {
                        try CardCalendar.addEvent(new)
                        events += 1
                        if let lesson = CardLesson(from: one.card, to: new) { learn([lesson]) }
                        // You turned a card into an event, so Trello's archive gets the card.
                        if !one.isLocal { corrected += 1; try matchEvent(one, nil); try await client.archive(one.id) }
                    } else if !dropped.contains(one.id), one.isLocal {
                        // It's a card after all.
                        let card = try await client.create(new, more: CardFill.withLink("", one.mail), on: board)
                        var real = one
                        real.id = card.id; real.url = card.url; real.card = new; real.more = CardFill.withLink("", one.mail)
                        setAdded(added.map { $0.id == one.id ? real : $0 })
                        fixed[one.id] = nil
                        corrected += 1
                        if let lesson = CardLesson(from: one.card, to: new) { learn([lesson]) }
                        try matchEvent(real, new)
                        if links.contains(where: { $0.card == real.id }) { events += 1 }
                        done.insert(real.id)
                    } else if dropped.contains(one.id), let before = one.before {
                        // You had this card before the note changed it, so it stays.
                        try await client.update(one.id, from: one.card, to: before, more: one.moreBefore, oldMore: one.more, on: board)
                        if links.contains(where: { $0.card == one.id }) { try matchEvent(one, before) }
                        corrected += 1
                    } else if dropped.contains(one.id) {
                        try await client.archive(one.id)
                        try matchEvent(one, nil)
                        corrected += 1
                    } else {
                        if new != one.card {
                            try await client.update(one.id, from: one.card, to: new, more: one.more, on: board)
                            corrected += 1
                            if let lesson = CardLesson(from: one.card, to: new) { learn([lesson]) }
                            // Trello has it now, also if the calendar fails below.
                            setAdded(added.map { var card = $0; if card.id == one.id { card.card = new }; return card })
                        }
                        // Evaluations go in the calendar here, and nowhere else. Without its event, one stays in the check.
                        try matchEvent(one, new)
                        if new.list == .evaluations, let date = new.date, date >= Calendar.current.startOfDay(for: Date()) {
                            if links.contains(where: { $0.card == one.id }) { events += 1 } else { withoutEvent += 1 }
                        }
                    }
                    done.insert(one.id)
                } catch { why = (error as? TrelloProblem)?.text ?? (error as? CalendarProblem)?.text ?? "Trello sent an answer that can't be read." }
            }
            // What failed stays in the check, with your corrections.
            setAdded(added.filter { !done.contains($0.id) })
            fixed = fixed.filter { !done.contains($0.key) }
            dropped.subtract(done)
            if let why { phase = .failed(why); return }
            if undated { phase = .writing; asksForDate = true; haptic(.generic); return }
            lastSent = nil
            withAnimation(Motion.pick(Motion.morph)) { checking = false }
            say(CardCheck.summary(corrected: corrected, events: events, withoutEvent: withoutEvent))
        }
    }

    /// Only evaluations have an event, so a card can gain or lose one when it changes list.
    private func matchEvent(_ one: AddedCard, _ new: CardDraft?) throws {
        let link = links.first { $0.card == one.id }
        guard let new, new.list == .evaluations, let date = new.date else {
            if let link { CardCalendar.remove(link); setLinks(links.filter { $0 != link }) }
            return
        }
        // Nothing to add for a day that has passed.
        guard link != nil || date >= Calendar.current.startOfDay(for: Date()) else { return }
        if let problem = CardCalendar.problem { throw problem }
        if let link, CardCalendar.has(link) {
            guard let changed = CardCalendar.match(link, new) else { throw CalendarProblem.refused("") }
            setLinks(links.map { $0 == link ? changed : $0 })
            return
        }
        // You confirmed it, so an event that is gone comes back.
        if let link { setLinks(links.filter { $0 != link }) }
        if let there = CardCalendar.existing(new.title, on: date, card: one.id) {
            setLinks(links + [there])
            return
        }
        do {
            let id = try CardCalendar.add(new, on: date, link: one.url)
            setLinks(links + [CardEvent(card: one.id, event: id, title: new.title, day: Calendar.current.startOfDay(for: date))])
        } catch {
            Logger(subsystem: "app.veylit.mac", category: "calendar").error("Couldn't save an evaluation: \(error.localizedDescription, privacy: .public)")
            throw CalendarProblem.refused(error.localizedDescription)
        }
    }

    // MARK: following the cards

    private static var file: URL { P.support("Trello").appendingPathComponent("events.json") }
    @ObservationIgnored private var links: [CardEvent] = []

    private func setLinks(_ new: [CardEvent]) {
        links = new
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(new).write(to: Self.file, options: .atomic)
    }

    /// Looks every five minutes, and only while a card with an event is still ahead.
    func follow() {
        let today = Calendar.current.startOfDay(for: Date())
        if links.contains(where: { $0.day < today }) { setLinks(links.filter { $0.day >= today }) }
        guard !links.isEmpty, !following, CardCalendar.allowed, let board, let client = client() else { return }
        following = true
        Task {
            defer { following = false }
            guard let cards = try? await client.cards(on: board.id) else { return }
            // A card the note just changed waits for your check.
            let unchecked = Set(added.filter { $0.before != nil }.map(\.id))
            for (link, day) in CardEvent.moved(links.filter { !unchecked.contains($0.card) }, cards) {
                guard let new = CardCalendar.move(link, to: day) else { continue }
                setLinks(links.map { $0 == link ? new : $0 })
            }
        }
    }

    // MARK: connecting

    /// Where Trello gives you a key. The page wants you to sign in there, never here.
    static let keyPage = URL(string: "https://trello.com/apps/admin")!
    /// Where you allow it. Trello then shows the token to copy.
    static func tokenPage(_ key: String) -> URL? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        var parts = URLComponents(string: "https://trello.com/1/authorize")
        parts?.queryItems = [URLQueryItem(name: "expiration", value: "never"), URLQueryItem(name: "scope", value: "read,write"),
                             URLQueryItem(name: "response_type", value: "token"), URLQueryItem(name: "name", value: "Veylit"), URLQueryItem(name: "key", value: key)]
        return parts?.url
    }

    func connect(key: String, token: String) {
        let new = TrelloKeys(key: key.trimmingCharacters(in: .whitespacesAndNewlines), token: token.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !new.key.isEmpty, !new.token.isEmpty, !connecting else { return }
        connecting = true; problem = nil
        Task {
            defer { connecting = false }
            do {
                let found = try await TrelloClient(keys: new).findBoard()
                guard TrelloVault.save(new) else { problem = "The keychain didn't keep the token. Try again."; return }
                keys = new
                P.set(try? JSONEncoder().encode(found), "trelloBoard")
                board = found
            } catch { problem = (error as? TrelloProblem)?.text ?? "Trello sent an answer that can't be read." }
        }
    }

    func disconnect() {
        TrelloVault.forget()
        P.set(nil, "trelloBoard")
        keys = nil; board = nil; problem = nil
    }
}
