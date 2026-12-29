// The note that becomes Trello cards: what you're typing, what it will make, and sending it.
// CardNote.swift reads the words. TrelloClient.swift makes the cards. Evaluations also get an all-day event
// in the calendar, with a reminder a week before, and the event follows when the card's date changes.

import AppKit
@preconcurrency import EventKit
import Observation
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

@MainActor
enum CardCalendar {
    private static let store = EKEventStore()

    static var allowed: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        return status == .fullAccess || status == .authorized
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

    /// The one picked in Settings, or the main calendar of the Google account.
    static var target: EKCalendar? {
        guard allowed else { return nil }
        let all = choices
        if let id = P.defaults.string(forKey: "noteCalendar"), let picked = all.first(where: { $0.calendarIdentifier == id }) { return picked }
        let google = all.filter(isGoogle)
        // Google names the main calendar after the account.
        return google.first { $0.title.contains("@") || $0.title == $0.source?.title } ?? google.first ?? store.defaultCalendarForNewEvents
    }

    static func add(_ title: String, on day: Date, link: String?) throws -> String {
        guard let calendar = target else { throw CocoaError(.featureUnsupported) }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.isAllDay = true
        event.startDate = Calendar.current.startOfDay(for: day)
        event.endDate = event.startDate
        event.url = link.flatMap { URL(string: $0) }
        // An all-day event starts at midnight: a week before, at 9 in the morning.
        event.addAlarm(EKAlarm(relativeOffset: (-7 * 24 + 9) * 3600))
        try store.save(event, span: .thisEvent, commit: true)
        return event.eventIdentifier ?? ""
    }

    private static func find(_ link: CardEvent) -> EKEvent? {
        if let event = store.event(withIdentifier: link.event) { return event }
        // Google can give an event a new ID when it syncs.
        let start = Calendar.current.startOfDay(for: link.day)
        let near = store.predicateForEvents(withStart: start, end: start.addingTimeInterval(86400), calendars: nil)
        return store.events(matching: near).first { $0.isAllDay && $0.title == link.title }
    }

    static func move(_ link: CardEvent, to day: Date) -> CardEvent? {
        guard allowed, let event = find(link) else { return nil }
        event.startDate = Calendar.current.startOfDay(for: day)
        event.endDate = event.startDate
        do { try store.save(event, span: .thisEvent, commit: true) } catch { return nil }
        var moved = link
        moved.day = event.startDate
        moved.event = event.eventIdentifier ?? link.event
        return moved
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
    private struct Change { var title: String?; var list: CardList?; var date: Date? }

    var text = "" { didSet { if text != oldValue { reread() } } }
    private(set) var drafts: [CardDraft] = []
    private(set) var phase = Phase.writing
    /// True once Command + Return was pressed with a date missing, so the card asks for it.
    private(set) var asksForDate = false
    private(set) var board: TrelloBoard?
    private(set) var connecting = false
    /// Why connecting didn't work.
    private(set) var problem: String?
    /// Where evaluations go, for the line under the note.
    private(set) var calendarName: String?

    @ObservationIgnored private var changes: [Int: Change] = [:]
    @ObservationIgnored private var keys: TrelloKeys?
    @ObservationIgnored private var lastSent: (text: String, cards: [String], events: [CardEvent])?
    @ObservationIgnored private var sentCount = 0
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var following = false

    var connected: Bool { board != nil }
    var missingDate: Bool { drafts.contains(where: \.needsDate) }
    var canSend: Bool { connected && !drafts.isEmpty && phase != .sending }
    var canUndo: Bool { if case .sent = phase { return lastSent != nil } else { return false } }

    /// Subjects seen before, so a course name alone counts as school.
    var courses: [String] {
        get { (P.defaults.stringArray(forKey: "noteCourses") ?? []) }
        set { P.set(newValue, "noteCourses"); reread() }
    }

    func start() {
        if let data = P.defaults.data(forKey: "trelloBoard") { board = try? JSONDecoder().decode(TrelloBoard.self, from: data) }
        if let data = try? Data(contentsOf: Self.file) { links = (try? JSONDecoder().decode([CardEvent].self, from: data)) ?? [] }
        text = P.defaults.string(forKey: "noteText") ?? ""
        let t = Timer(timeInterval: 300, repeats: true) { _ in MainActor.assumeIsolated { TrelloNoteModel.shared.follow() } }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
        follow()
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
                if let title = c.title { d.title = title }
                if let list = c.list { d.list = list }
                if let date = c.date { d.date = date; d.hasTime = false }
            }
            new.append(d)
        }
        // The card grows and shrinks with the number of rows.
        if new.count == drafts.count { drafts = new } else { withAnimation(Motion.pick(Motion.morph)) { drafts = new } }
    }

    func rename(_ i: Int, _ title: String) {
        guard drafts.indices.contains(i), drafts[i].title != title else { return }
        changes[i, default: Change()].title = title
        drafts[i].title = title
    }
    func move(_ i: Int, to list: CardList) {
        guard drafts.indices.contains(i) else { return }
        changes[i, default: Change()].list = list
        drafts[i].list = list
    }
    func setDate(_ i: Int, _ date: Date) {
        guard drafts.indices.contains(i) else { return }
        let day = Calendar.current.startOfDay(for: date)
        changes[i, default: Change()].date = day
        drafts[i].date = day
        drafts[i].hasTime = false
        if !missingDate { asksForDate = false }
    }

    // MARK: sending

    private func client() -> TrelloClient? {
        if keys == nil { keys = TrelloVault.read() }
        return keys.map { TrelloClient(keys: $0) }
    }

    func send() {
        guard canSend, let board else { return }
        let wanted = drafts.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !wanted.isEmpty else { return }
        guard !missingDate else { asksForDate = true; haptic(.generic); return }
        guard let client = client() else { phase = .failed(TrelloProblem.refused.text); return }
        let note = text
        phase = .sending
        Task { await self.make(wanted, from: note, on: board, with: client) }
    }

    private func make(_ wanted: [CardDraft], from note: String, on board: TrelloBoard, with client: TrelloClient) async {
        var made: [(card: TrelloClient.Card, draft: CardDraft)] = []
        do {
            for draft in wanted {
                let card = try await client.create(draft, on: board)
                made.append((card: card, draft: draft))
            }
        } catch {
            // All or nothing: a second try mustn't make the first cards twice.
            var stuck = 0
            for one in made { do { try await client.delete(one.card.id) } catch { stuck += 1 } }
            let why = (error as? TrelloProblem)?.text ?? "Trello sent an answer that can't be read."
            phase = .failed(stuck == 0 ? why : why + " Check Trello: \(stuck) of the cards may be there already.")
            return
        }

        var events: [CardEvent] = [], withoutEvent = 0
        for one in made where one.draft.list == .evaluations {
            guard let date = one.draft.date else { continue }
            if CardCalendar.allowed, let id = try? CardCalendar.add(one.draft.title, on: date, link: one.card.url) {
                events.append(CardEvent(card: one.card.id, event: id, title: one.draft.title, day: Calendar.current.startOfDay(for: date)))
            } else { withoutEvent += 1 }
        }
        if !events.isEmpty { setLinks(links + events) }
        learn(from: wanted)

        lastSent = (text: note, cards: made.map { $0.card.id }, events: events)
        changes = [:]
        // Keep anything typed while the cards were on their way.
        if text == note { text = "" } else if text.hasPrefix(note) { text = String(text.dropFirst(note.count)) }
        phase = .sent(CardEvent.summary(wanted, events: events.count, withoutEvent: withoutEvent))
        haptic(.levelChange)
        sentCount += 1
        let mine = sentCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            MainActor.assumeIsolated {
                let model = TrelloNoteModel.shared
                guard model.sentCount == mine else { return }
                model.lastSent = nil
                if case .sent = model.phase { model.phase = .writing }
            }
        }
    }

    /// Takes the cards and events back, and gives you the note again.
    func undo() {
        guard canUndo, let last = lastSent, let client = client() else { return }
        lastSent = nil
        phase = .sending
        Task {
            var failed = 0
            for card in last.cards { do { try await client.delete(card) } catch { failed += 1 } }
            for event in last.events { CardCalendar.remove(event) }
            let gone = Set(last.events.map(\.card))
            if !gone.isEmpty { setLinks(links.filter { !gone.contains($0.card) }) }
            text = text.isEmpty ? last.text : last.text + "\n" + text
            phase = failed == 0 ? .writing : .failed("\(failed) of the cards couldn't be removed. Check Trello.")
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
            for (link, day) in CardEvent.moved(links, cards) {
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
