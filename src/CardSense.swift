// What makes the note smarter with time: it learns from corrections, spots a card that exists already,
// and doubts a date that doesn't fit the class schedule.

import Foundation

/// A correction you made, in words the AI can follow.
struct CardLesson: Codable, Equatable, Sendable {
    var words: String
    var said: String

    /// Nil when nothing was corrected.
    init?(from old: CardDraft, to new: CardDraft, calendar: Calendar = .current) {
        var all: [String] = []
        let day = CardFill.stamp("EEE yyyy-MM-dd HH:mm", calendar)
        if new.list != old.list { all.append("list is \(new.list.name), not \(old.list.name)") }
        if new.title != old.title { all.append("title is \"\(CardFill.oneLine(new.title))\", not \"\(CardFill.oneLine(old.title))\"") }
        if new.date != old.date, let date = new.date { all.append("date is \(day.string(from: date)), not \(old.date.map(day.string) ?? "empty")") }
        if (new.place ?? "") != (old.place ?? "") { all.append("room is \(new.place.map(CardFill.oneLine) ?? "empty"), not \(old.place.map(CardFill.oneLine) ?? "empty")") }
        guard !all.isEmpty, !new.words.isEmpty else { return nil }
        words = CardFill.oneLine(new.words)
        said = all.joined(separator: ", ")
    }

    /// A list you picked by hand before sending.
    init?(picked card: CardDraft) {
        guard card.mine.contains(.list), !card.words.isEmpty else { return nil }
        words = CardFill.oneLine(card.words)
        said = "list is \(card.list.name)"
    }

    /// The newest forty. A new correction of the same words replaces the old one.
    static func add(_ new: [CardLesson], to all: [CardLesson]) -> [CardLesson] {
        let words = Set(new.map(\.words))
        return Array((all.filter { !words.contains($0.words) } + new).suffix(40))
    }
}

enum CardMatch {
    /// The card on the board that the AI says is the same task. It has to be one of the cards it was shown.
    static func same(_ answer: CardFill.Answer, clues: [CardClue]) -> TrelloClient.Card? {
        guard let n = answer.same_as, clues.indices.contains(n - 1) else { return nil }
        return clues[n - 1].card
    }

    /// Puts what is new into a card that exists. It keeps its list and its title.
    static func merge(_ new: CardDraft, into old: CardDraft, filled: [CardBlank], calendar: Calendar = .current) -> (CardDraft, [CardBlank]) {
        var card = old, changes: [CardBlank] = []
        card.kind = new.kind; card.course = new.course ?? old.course; card.words = new.words; card.mine = new.mine
        func note(_ field: CardField, _ was: String?) {
            changes.append(CardBlank(field: field, source: filled.first { $0.field == field }?.source ?? "your note", was: was))
        }
        if let date = new.date {
            var wanted = date, timed = new.hasTime
            if !timed, old.hasTime, let was = old.date {
                let clock = calendar.dateComponents([.hour, .minute], from: was)
                wanted = calendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: 0, of: date) ?? date
                timed = true
            }
            if wanted != old.date || timed != old.hasTime {
                card.date = wanted; card.hasTime = timed
                let sameDay = old.date.map { calendar.isDate($0, inSameDayAs: wanted) } ?? false
                note(sameDay ? .time : .date, old.date.map { CardFill.stamp(sameDay ? "HH:mm" : "MMM d", calendar).string(from: $0) })
            }
        }
        if let place = new.place, !place.isEmpty, place != old.place { card.place = place; note(.place, old.place) }
        if let weight = new.title.range(of: #"\(\d+([.,]\d+)? ?%\)"#, options: .regularExpression), !old.title.contains("%") {
            card.title = old.title + " " + new.title[weight]
            note(.title, old.title)
        }
        return (card, changes)
    }

    /// The course's regular class, as the AI pointed it out. It has to be a calendar line that comes back.
    static func classTitle(_ answer: CardFill.Answer, clues: [CardClue]) -> String? {
        guard let n = answer.class_line, clues.indices.contains(n - 1), let title = clues[n - 1].event else { return nil }
        return days(of: title, clues).count > 1 ? title : nil
    }

    private static func days(of title: String, _ clues: [CardClue]) -> [Date] {
        clues.filter { $0.event == title }.compactMap(\.day)
    }

    /// Why a date looks wrong: the course has no class that day. Only exams and presentations happen in class.
    static func doubt(_ card: CardDraft, classTitle: String?, clues: [CardClue], calendar: Calendar = .current) -> String? {
        guard card.list == .evaluations, card.kind == .exam || card.kind == .presentation, let date = card.date, let title = classTitle else { return nil }
        let days = days(of: title, clues)
        guard days.count > 1, let first = days.min(), let last = days.max(), !days.contains(where: { calendar.isDate($0, inSameDayAs: date) }),
              date >= calendar.startOfDay(for: first), date <= last else { return nil }
        let name = CardFill.stamp("EEEE", calendar)
        var count: [String: Int] = [:]
        for day in days { count[name.string(from: day), default: 0] += 1 }
        let top = count.values.max() ?? 0
        let usual = count.filter { $0.value == top }.map(\.key)
        return "No \(title) that day" + (usual.count == 1 ? ". It's usually on \(usual[0])" : "")
    }
}
