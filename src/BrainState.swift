// What the Today and Needs You tabs show, and how the day is laid out. Brain.swift keeps it up to date.

import Foundation

enum BrainState {
    struct Event: Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var place: String?
        var join: URL?
        var allDay = false
    }
    struct Deadline: Equatable, Identifiable, Sendable {
        var id: String
        var title: String
        var due: Date
        /// The card in Trello.
        var link: URL?
    }
    struct Mail: Codable, Equatable, Identifiable, Sendable {
        /// Gmail's ID for the conversation.
        var id: String
        /// The latest message, so a new one brings back a conversation you hid.
        var latest: String
        var from: String
        var subject: String
        /// One line on what they want.
        var why: String
        var draft: String
        /// For a text message: the number or address, or nothing for a group. Nil for an email.
        var chat: String? = nil
        var isText: Bool { chat != nil }
        /// A Messenger notification.
        var messenger: Bool? = nil
        var link: URL? { messenger == true ? Messenger.home : isText ? TextCheck.link(chat) : CardFill.mailLink(id).flatMap { URL(string: $0) } }
        var key: String { id + " " + latest }
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().trimmingCharacters(in: .whitespaces)
    }

    /// Cards with a date, and everything in a list called Today. What is done stays out.
    static func deadlines(_ cards: [TrelloClient.Card], lists: [TrelloClient.List], now: Date, calendar: Calendar = .current) -> [Deadline] {
        var names: [String: String] = [:]
        for list in lists { names[list.id] = fold(list.name) }
        let today = calendar.startOfDay(for: now)
        return cards.compactMap { card in
            let list = card.idList.flatMap { names[$0] } ?? ""
            guard card.dueComplete != true, !["fini", "finis", "fait", "done", "termine", "completed"].contains(list) else { return nil }
            let inToday = ["today", "aujourd'hui", "aujourd’hui"].contains(list)
            guard let due = inToday ? max(card.date ?? today, today) : card.date, due >= today else { return nil }
            return Deadline(id: card.id, title: card.name, due: due, link: card.url.flatMap { URL(string: $0) })
        }.sorted { ($0.due, $0.title) < ($1.due, $1.title) }
    }
}

/// One line of the day: something planned, or the free time around it.
enum DaySlot: Equatable, Identifiable {
    case event(BrainState.Event)
    case free(from: Date, to: Date?)

    var id: String {
        switch self {
        case .event(let e): return "event " + e.id
        case .free(let from, _): return "free \(from.timeIntervalSinceReferenceDate)"
        }
    }

    /// A gap shorter than this isn't worth a line.
    static let shortestGap: TimeInterval = 30 * 60

    /// What's left of today, with the free time between.
    static func rest(of events: [BrainState.Event], now: Date, calendar: Calendar = .current) -> [DaySlot] {
        // An all-day event takes no time away, so it stands above the rest.
        var out: [DaySlot] = events.filter { $0.allDay && $0.start <= now && $0.end > now }.map(DaySlot.event)
        let left = events.filter { !$0.allDay && $0.end > now && (calendar.isDate($0.start, inSameDayAs: now) || $0.start < now) }.sorted { $0.start < $1.start }
        guard !left.isEmpty else { return out }
        var cursor = now
        for event in left {
            if event.start.timeIntervalSince(cursor) >= shortestGap { out.append(.free(from: cursor, to: event.start)) }
            out.append(.event(event))
            cursor = max(cursor, event.end)
        }
        if calendar.isDate(cursor, inSameDayAs: now) { out.append(.free(from: cursor, to: nil)) }
        return out
    }

    /// The first thing after today, for an evening with nothing left.
    static func next(of events: [BrainState.Event], now: Date, calendar: Calendar = .current) -> BrainState.Event? {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return events.filter { !$0.allDay && $0.start >= tomorrow }.min { $0.start < $1.start }
    }

    /// One day in Google Calendar. Something that began on an earlier day opens today.
    static func calendarLink(_ date: Date, now: Date, calendar: Calendar = .current) -> URL? {
        var days = Calendar(identifier: .gregorian)
        days.timeZone = calendar.timeZone
        let d = days.dateComponents([.year, .month, .day], from: max(date, days.startOfDay(for: now)))
        return URL(string: "https://calendar.google.com/calendar/r/day/\(d.year!)/\(d.month!)/\(d.day!)")
    }

    /// Deadlines that are still ahead, or due today, soonest first.
    static func ahead(_ deadlines: [BrainState.Deadline], now: Date, calendar: Calendar = .current) -> [BrainState.Deadline] {
        deadlines.filter { $0.due >= calendar.startOfDay(for: now) }.sorted { $0.due < $1.due }
    }

    static func when(_ due: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        switch days {
        case ..<1: return "today"
        case 1: return "tomorrow"
        default: return "in \(days) days"
        }
    }

    static func length(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
