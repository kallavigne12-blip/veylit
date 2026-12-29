// The evening check: every card the note made since the last one, beside the words it came from, so a
// wrong date or room doesn't go unnoticed. TrelloNoteCard.swift shows it, TrelloNote.swift saves the corrections.

import Foundation

/// A card the note made that nobody has checked yet.
struct AddedCard: Codable, Equatable, Identifiable, Sendable {
    /// Trello's ID.
    var id: String
    var url: String?
    var added: Date
    /// The card as it is in Trello, as far as we know.
    var card: CardDraft
    /// You put it in a list the note doesn't use, such as one for today.
    var elsewhere = false
    /// What Trello's description says under the room.
    var more = ""
    /// What the AI added or changed, and where it found it.
    var filled: [CardBlank] = []
    /// False when the AI didn't look at it.
    var seen = false
    /// The card before the note changed it. Nil when the note made the card.
    var before: CardDraft?
    var moreBefore = ""
    /// The email an answer came from.
    var mail: String?
    /// Gmail was wanted, but Claude Code couldn't reach it.
    var noMail: Bool?
    /// The course's regular class in the calendar.
    var classTitle: String?

    private static let localID = "event-"
    static func newID() -> String { localID + UUID().uuidString }
    /// An event that waits for your click. Trello doesn't know about it.
    var isLocal: Bool { id.hasPrefix(Self.localID) }
}

enum CardCheck {
    /// 9 PM, in minutes. Settings can change it.
    static let usualMinute = 21 * 60

    /// The last time a check should have started: today's, or yesterday's while it's still too early.
    static func moment(_ now: Date, minute: Int, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let at = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: today) ?? today
        return now >= at ? at : (calendar.date(byAdding: .day, value: -1, to: at) ?? at)
    }

    /// Once a day, and only with something to check. If the Mac was asleep, it asks when you're back.
    static func isDue(_ added: [AddedCard], now: Date, last: Date?, minute: Int, calendar: Calendar = .current) -> Bool {
        let start = moment(now, minute: minute, calendar: calendar)
        if let last, last >= start { return false }
        return added.contains { $0.added < start }
    }

    /// The evaluations and events that aren't in the calendar yet because nobody confirmed them, soonest first.
    /// One you just moved to another list stays in sight until you confirm it.
    static func evaluations(_ added: [AddedCard]) -> [AddedCard] {
        added.filter { ($0.card.list == .evaluations && !$0.elsewhere) || $0.isLocal }.sorted { ($0.card.date ?? .distantPast) < ($1.card.date ?? .distantPast) }
    }

    /// Dated cards in ÉVALUATIONS that nobody was asked about, or whose event was never saved. The ones that are over stay out.
    static func forgotten(_ cards: [TrelloClient.Card], on board: TrelloBoard, known: Set<String>, now: Date, calendar: Calendar = .current) -> [AddedCard] {
        cards.filter { card in
            card.idList != nil && card.idList == board.lists[CardList.evaluations.rawValue] && card.dueComplete != true && !known.contains(card.id)
                && (card.date.map { $0 >= calendar.startOfDay(for: now) } ?? false)
        }.map { card in
            var one = draft(card, on: board, calendar: calendar)
            one.seen = true
            return one
        }
    }

    /// What Trello says now. Cards that were archived or deleted there need no check.
    static func refreshed(_ added: [AddedCard], _ cards: [TrelloClient.Card], on board: TrelloBoard, calendar: Calendar = .current) -> [AddedCard] {
        var now: [String: TrelloClient.Card] = [:]
        for card in cards { now[card.id] = card }
        var lists: [String: CardList] = [:]
        for list in CardList.onBoard { if let id = board.lists[list.rawValue] { lists[id] = list } }
        return added.compactMap { one in
            if one.isLocal { return one }
            guard let seen = now[one.id] else { return nil }
            var new = one
            new.card.title = seen.name
            if let id = seen.idList {
                if let list = lists[id] { new.card.list = list; new.elsewhere = false } else { new.elsewhere = true }
            }
            let sent = TrelloClient.due(one.card, calendar: calendar).flatMap(TrelloClient.date)
            if seen.date != sent {
                new.card.date = seen.date
                new.card.hasTime = seen.date != nil
            }
            if let desc = seen.desc { (new.card.place, new.more) = place(desc) }
            return new
        }
    }

    /// A card from the board, the way the note sees it. Without a time, a card is due at 9 AM.
    static func draft(_ card: TrelloClient.Card, on board: TrelloBoard, calendar: Calendar = .current) -> AddedCard {
        let list = CardList.onBoard.first { board.lists[$0.rawValue] == card.idList }
        let (room, more) = place(card.desc ?? "")
        var new = CardDraft(title: card.name, list: list ?? .other, kind: .plain, date: card.date, place: room)
        if let date = card.date {
            let clock = calendar.dateComponents([.hour, .minute], from: date)
            new.hasTime = clock.hour != 9 || clock.minute != 0
            if !new.hasTime { new.date = calendar.startOfDay(for: date) }
        }
        return AddedCard(id: card.id, url: card.url, added: Date(), card: new, elsewhere: list == nil, more: more)
    }

    /// The room is the description's first line. A long first line is something you wrote there.
    static func place(_ desc: String) -> (String?, String) {
        let lines = desc.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let first = lines.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !first.isEmpty, first.count <= 40 else { return (nil, desc) }
        return (first, lines.count > 1 ? String(lines[1]) : "")
    }

    /// What the check did, for the line under the note.
    static func summary(corrected: Int, events: Int, withoutEvent: Int) -> String {
        var s = corrected == 0 ? "All checked" : (corrected == 1 ? "Checked, and 1 card corrected" : "Checked, and \(corrected) cards corrected")
        if events > 0 { s += events == 1 ? ". 1 date is in your calendar" : ". \(events) dates are in your calendar" }
        if withoutEvent > 0 { s += ". Not in your calendar: connect it in Settings" }
        return s
    }

    static func title(_ count: Int) -> String { count == 1 ? "1 new card to check" : "\(count) new cards to check" }
}
