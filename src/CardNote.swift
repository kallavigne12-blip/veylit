// Reads a quick note and works out which Trello cards it asks for.
//
// "exam chimie feb 12 30%, meeting bcd just apres" becomes two cards:
//   ÉVALUATIONS  Chimie: Exam (30%)   Feb 12
//   CALENDAR     Meeting BCD              Feb 12
// What you do becomes a card. What you attend on a date, like a party or a meeting, goes in the calendar
// once you confirm it, and never in Trello.
//
// French, English or both. Nothing leaves the Mac here: this only reads text, so the
// tests can step through it. TrelloNote.swift sends the cards.

import Foundation

enum CardList: String, CaseIterable, Codable, Sendable {
    case evaluations, school, other, event
    /// The lists of the Trello board. An event has no card.
    static let onBoard: [CardList] = [.evaluations, .school, .other]
    /// The list's name on the board. Capitals and accents don't have to match.
    var name: String {
        switch self {
        case .evaluations: return "ÉVALUATIONS"
        case .school: return "SCHOOL"
        case .other: return "OTHER"
        case .event: return "CALENDAR"
        }
    }
}

enum CardKind: String, Codable, Sendable {
    case exam, handIn, presentation, study, meeting, plain
    /// The Trello label that goes on the card.
    var label: String? {
        switch self {
        case .exam: return "red"
        case .handIn: return "orange"
        case .presentation: return "purple"
        case .study: return "yellow"
        case .meeting: return "blue"
        case .plain: return nil
        }
    }
}

enum CardField: String, Codable, Sendable {
    case list, title, date, time, place
    var name: String { self == .place ? "room" : rawValue }
}

struct CardDraft: Codable, Equatable, Sendable {
    var title: String
    var list: CardList
    var kind: CardKind
    /// Midnight of the day, or the exact time when the note gives one.
    var date: Date?
    var hasTime = false
    /// What the exam is about, when the note says so.
    var course: String?
    /// The room: "Local B-314".
    var place: String?
    /// The part of the note it came from, to check it against.
    var words = ""
    /// What you set by hand. The AI leaves these alone.
    var mine: [CardField] = []
    /// How long it takes, when the note gives an end: "14h à 16h".
    var minutes: Int?

    /// An evaluation or an event can't go without its date.
    var needsDate: Bool { (list == .evaluations || list == .event) && date == nil }
}

// MARK: - Words

/// Every word is compared in lower case and without accents.
private enum Words {
    static let exam: Set<String> = ["exam", "exams", "examen", "examens", "test", "tests", "minitest", "mini-test", "quiz", "quizz", "quizzes",
                                    "intra", "intras", "midterm", "midterms", "final", "finals", "finale", "controle", "controles", "cp", "ef", "oral"]
    static let handIn: Set<String> = ["remise", "remises", "remettre", "rapport", "rapports", "report", "reports", "projet", "projets", "project", "projects"]
    static let presentation: Set<String> = ["presentation", "presentations", "pres", "soutenance"]
    /// "Final" says which one when it sits beside these, and is an exam when it doesn't.
    static let finals: Set<String> = ["final", "finale"]
    /// Part of the name of an evaluation when they touch it: "mini test", "written exam".
    static let modifiers: Set<String> = ["mini", "final", "finale", "ecrit", "ecrite", "written", "oral", "orale", "reprise", "partiel", "periodique"]
    /// What you can hand in: "remise devoir 2".
    static let handInObjects: Set<String> = ["devoir", "devoirs", "lab", "labo", "essay", "essai", "dissertation", "assignment", "travail", "resume"]

    static let study: Set<String> = ["etudier", "etude", "etudes", "study", "studying", "reviser", "revision", "revisions", "review", "pratiquer", "practice",
                                     "preparer", "prep", "prepare", "relire", "lire", "read", "lecture"]
    static let meeting: Set<String> = ["meeting", "meet", "rencontre", "rencontrer", "reunion", "rdv", "rendez-vous", "appel", "appeler", "call", "entrevue", "interview", "zoom"]
    static let school: Set<String> = ["cours", "classe", "class", "devoir", "devoirs", "homework", "hw", "exo", "exos", "exercice", "exercices", "exercise", "exercises",
                                      "etudier", "etude", "etudes", "study", "reviser", "revision", "revisions", "chap", "chapitre", "chapitres", "chapter", "chapters",
                                      "manuel", "textbook", "ndc", "fdn", "lab", "labs", "labo", "labos", "prof", "profs", "professeur", "teacher", "ecole", "school",
                                      "universite", "university", "campus", "semestre", "semester", "assignment", "assignments", "lecture", "lectures", "tutorat",
                                      "bibliotheque", "library"]
    /// Something you attend, when it has a date.
    static let events: Set<String> = ["fete", "fetes", "party", "anniversaire", "anniv", "birthday", "bday", "souper", "diner", "dinner", "brunch", "lunch", "dejeuner",
                                      "match", "game", "concert", "spectacle", "festival", "mariage", "wedding", "shower", "bapteme", "gala", "conference", "atelier", "workshop",
                                      "sortie", "voyage", "trip", "vol", "flight", "dentiste", "dentist", "medecin", "doctor", "coiffeur", "5a7", "5@7"]
    /// Something to do for an event, even without a verb: "cadeau fête Léa".
    static let errands: Set<String> = ["cadeau", "cadeaux", "gift", "gifts", "present", "gateau", "cake", "billet", "billets", "ticket", "tickets", "carte", "card",
                                       "plan", "organize", "bring", "order", "confirm", "wrap", "invite"]
    /// "sam" after these is a person, not Saturday: "fête sam 2 janvier".
    static let beforeName: Set<String> = ["fete", "anniversaire", "anniv", "birthday", "bday", "avec", "with", "chez", "de"]
    /// Where the subject stops and the details start: "exam stats chapitres 1 à 5".
    static let rooms: Set<String> = ["salle", "local", "room"]
    static let buildings: Set<String> = ["pavillon", "building"]
    static let details: Set<String> = ["chap", "chapitre", "chapitres", "chapter", "chapters", "ch", "salle", "local", "room", "pavillon", "building", "section", "sections", "partie", "part",
                                       "pages", "page", "groupe", "group", "avec", "with", "sur", "about", "sans", "without"]
    /// English verbs that start a new thing to do. French ones are known by their ending.
    static let verbs: Set<String> = ["buy", "call", "email", "send", "finish", "do", "make", "book", "pay", "write", "read", "study", "review", "prepare", "ask", "get",
                                     "pick", "clean", "submit", "print", "check", "meet", "text", "faire", "lire", "ecrire", "prendre", "repondre", "rendre", "relire"]
    /// Loose at the end of a title once the date is gone.
    static let small: Set<String> = ["le", "la", "les", "l'", "de", "du", "des", "d'", "un", "une", "en", "a", "au", "aux", "pour", "the", "of", "for", "in", "on", "at",
                                     "by", "due", "et", "and", "my", "mon", "ma", "mes", "-", "–", "—", ":", "|", "&", "+", "@", ","]
    /// In front of a date, and gone with it: "due on", "pour le", "d'ici".
    static let beforeDate: Set<String> = ["le", "la", "on", "du", "de", "d'", "ici", "pour", "for", "by", "due", "au", "a", "avant", "before", "@", "at", "the", "of",
                                          "this", "ce", "cette", "jusqu'", "vers", "-", "–", "—", "|"]

    static let months: [String: Int] = [
        "janvier": 1, "janv": 1, "jan": 1, "january": 1, "fevrier": 2, "fevr": 2, "fev": 2, "feb": 2, "february": 2, "mars": 3, "mar": 3, "march": 3,
        "avril": 4, "avr": 4, "apr": 4, "april": 4, "mai": 5, "may": 5, "juin": 6, "jun": 6, "june": 6, "juillet": 7, "juil": 7, "jul": 7, "july": 7,
        "aout": 8, "aug": 8, "august": 8, "septembre": 9, "sept": 9, "sep": 9, "september": 9, "octobre": 10, "oct": 10, "october": 10,
        "novembre": 11, "nov": 11, "november": 11, "decembre": 12, "dec": 12, "december": 12,
    ]
    /// Monday is 0.
    static let days: [String: Int] = [
        "lundi": 0, "monday": 0, "lun": 0, "mardi": 1, "tuesday": 1, "tue": 1, "tues": 1, "mercredi": 2, "wednesday": 2,
        "jeudi": 3, "thursday": 3, "thu": 3, "thur": 3, "thurs": 3, "vendredi": 4, "friday": 4, "ven": 4, "fri": 4,
        "samedi": 5, "saturday": 5, "dimanche": 6, "sunday": 6,
    ]
    /// Also ordinary words ("mon projet"), so these count as days only beside something that proves it.
    static let shortDays: [String: Int] = ["mon": 0, "mer": 2, "wed": 2, "jeu": 3, "sam": 5, "sat": 5, "dim": 6, "sun": 6]
    static let next: Set<String> = ["prochain", "prochaine", "next"]
    static let numbers: [String: Int] = ["un": 1, "une": 1, "one": 1, "a": 1, "deux": 2, "two": 2, "trois": 3, "three": 3, "quatre": 4, "four": 4]
    static let partOfDay: [String: Int] = ["matin": 9, "morning": 9, "apres-midi": 14, "aprem": 14, "afternoon": 14, "soir": 18, "evening": 18, "night": 18]
    /// "Cours 1/2" isn't the first of February.
    static let counted: Set<String> = ["cours", "heure", "heures", "partie", "part", "ch", "chap", "chapitre", "chapitres", "chapter", "exo", "exos", "page", "pages",
                                       "test", "quiz", "devoir", "groupe", "group", "h"]
    /// Typed without vowels, but not initials.
    static let notInitials: Set<String> = ["mr", "mrs", "ms", "dr", "vs", "st", "nd", "rd", "th", "pls", "plz", "txt", "msg", "btw", "nxt", "wknd", "hr", "hrs", "km", "kg",
                                           "cm", "mm", "ml", "ch", "pp", "qc", "ds", "pr", "tmrw", "tmr", "bcp", "tt", "sm", "my", "by"]
}

// MARK: - One word

private struct Word {
    /// As it was typed.
    var text: String
    /// Lower case, no accents, no punctuation around it.
    var key: String
    /// Part of a date or a weight, so it isn't part of the title.
    var gone = false

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased().replacingOccurrences(of: "’", with: "'")
    }

    init(_ text: String) {
        self.text = text
        let folded = Word.fold(text)
        let trimmed = folded.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]\"«»“”*"))
        key = trimmed.isEmpty ? folded : trimmed
    }

    /// Splits on spaces, and after the apostrophe in "l'exam" or "d'ici".
    static func split(_ s: String) -> [Word] {
        var out: [Word] = []
        for part in s.split(whereSeparator: \.isWhitespace) {
            let folded = fold(String(part))
            if let lead = ["l'", "d'", "qu'", "jusqu'"].first(where: { folded.hasPrefix($0) && folded.count > $0.count }) {
                out.append(Word(String(part.prefix(lead.count))))
                out.append(Word(String(part.dropFirst(lead.count))))
            } else {
                out.append(Word(String(part)))
            }
        }
        return out
    }

    /// "cp1" and "quiz2" are "cp" and "quiz".
    var stem: String {
        let letters = key.prefix { $0.isLetter || $0 == "-" }
        let rest = key.dropFirst(letters.count)
        return !letters.isEmpty && !rest.isEmpty && rest.allSatisfy(\.isNumber) ? String(letters) : key
    }

    /// 12, 1er, 2e, 12th
    var dayNumber: Int? {
        guard let m = key.wholeMatch(of: #/(\d{1,2})(er|e|st|nd|rd|th)?/#), let n = Int(m.1), (1...31).contains(n) else { return nil }
        return n
    }
    var isOrdinal: Bool { key.wholeMatch(of: #/\d{1,2}(er|st|nd|rd|th)/#) != nil }
    var small: Bool { Words.small.contains(key) }
}

// MARK: - Reading the note

enum NoteReader {
    /// `courses` are the subjects already known, so "devoir algo" is school even without the word.
    static func read(_ note: String, now: Date, courses: [String] = [], calendar: Calendar = .current) -> [CardDraft] {
        var drafts: [CardDraft] = []
        for piece in pieces(of: note, now: now, courses: courses, calendar: calendar) {
            let found = Fragment(piece, now: now, before: drafts.last?.date, courses: courses, calendar: calendar)
            if let draft = found.draft { drafts.append(draft) }
        }
        return drafts
    }

    /// One piece of text for each card.
    private static func pieces(of note: String, now: Date, courses: [String], calendar: Calendar) -> [String] {
        func look(_ s: String) -> Fragment { Fragment(s, now: now, before: now, courses: courses, calendar: calendar) }
        var out: [String] = []
        for line in note.split(whereSeparator: { $0.isNewline || $0 == ";" }) {
            var cards: [String] = []
            for part in commas(in: bare(String(line))) {
                // A comma starts a new card only when what follows is a thing of its own.
                if let last = cards.last, !look(last).isOnlyDate, !look(part).standsAlone {
                    cards[cards.count - 1] = last + ", " + part
                } else if let last = cards.last, look(last).isOnlyDate {
                    cards[cards.count - 1] = last + " " + part          // "demain, exam stats"
                } else {
                    cards.append(part)
                }
            }
            for card in cards { out += joined(card, look) }
        }
        return out
    }

    /// Without the "- " or "1. " that starts a line of a list.
    private static func bare(_ line: String) -> String {
        let t = line.trimmingCharacters(in: .whitespaces)
        if let m = t.prefixMatch(of: #/([-*•–]|\[ ?\]|\d{1,2}[.)])\s+/#) { return String(t[m.range.upperBound...]) }
        return t
    }

    /// Splits at commas, but not inside "6,7%".
    private static func commas(in line: String) -> [String] {
        var out: [String] = [], part = ""
        let chars = Array(line)
        for (i, c) in chars.enumerated() {
            let inNumber = i > 0 && i + 1 < chars.count && chars[i - 1].isNumber && chars[i + 1].isNumber
            if c == "," && !inNumber { out.append(part); part = "" } else { part.append(c) }
        }
        out.append(part)
        return out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// "exam stats mardi et remise projet vendredi" is two cards. "remise rapport et présentation vendredi" is one.
    private static func joined(_ text: String, _ look: (String) -> Fragment) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        for (i, word) in words.enumerated() where i > 0 && i + 1 < words.count {
            let key = Word.fold(word)
            let strong = ["puis", "ensuite", "then", "+"].contains(key)
            guard strong || ["et", "and", "&"].contains(key) else { continue }
            let left = look(words[..<i].joined(separator: " "))
            let rest = words[(i + 1)...].joined(separator: " ")
            let right = look(rest)
            guard left.hasContent, right.standsAlone else { continue }
            if strong || left.hasDate || (left.startsWithVerb && right.startsWithVerb) {
                return [words[..<i].joined(separator: " ")] + joined(rest, look)
            }
        }
        return [text]
    }
}

/// One card's worth of text, taken apart.
private struct Fragment {
    private var words: [Word]
    private let now: Date
    private let calendar: Calendar
    private let courses: [String]

    private var day: Date?
    private var time: (hour: Int, minute: Int)?
    /// "Next week", without saying which day.
    private var vague: [Int] = []
    private var minutes: Int?
    private var weight: String?
    private var place: String?
    private let source: String

    init(_ text: String, now: Date, before: Date?, courses: [String], calendar: Calendar) {
        words = Word.split(text)
        source = text
        self.now = now
        self.calendar = calendar
        self.courses = courses
        findWeight()
        findPlace()
        findDay(before: before)
        findTime()
    }

    // MARK: what it looks like, for splitting

    private var left: [Word] { words.filter { !$0.gone } }
    var hasDate: Bool { day != nil }
    var hasContent: Bool { left.contains { !$0.small } }
    var isOnlyDate: Bool { hasDate && !hasContent }
    var startsWithVerb: Bool {
        guard let first = left.first(where: { !$0.small })?.key else { return false }
        return Words.verbs.contains(first) || (first.count > 4 && (first.hasSuffix("er") || first.hasSuffix("ir")) && !["hier", "hiver", "papier", "cahier", "loisir", "souper", "diner", "dejeuner", "atelier"].contains(first))
    }
    var standsAlone: Bool {
        guard let first = left.first(where: { !$0.small }), !Words.details.contains(first.stem) else { return false }
        return hasDate || startsWithVerb || kind != .plain
    }

    // MARK: weight

    private mutating func findWeight() {
        for i in words.indices {
            let key = words[i].key
            var end = i
            var number = key
            if key.hasSuffix("%") { number = String(key.dropLast()) }
            else if i + 1 < words.count, words[i + 1].key == "%" { end = i + 1 }
            else { continue }
            guard number.wholeMatch(of: #/~?\d{1,3}([.,]\d+)?/#) != nil else { continue }
            weight = number + "%"
            for k in i...end { words[k].gone = true }
            var b = i - 1
            while b >= 0, ["vaut", "worth", "compte", "pour", "poids", "ponderation", "="].contains(words[b].key) { words[b].gone = true; b -= 1 }
            return
        }
    }

    // MARK: place

    /// local B-314, salle 302, room C 520, pavillon Lassonde, or a room number on its own: B-314.
    private mutating func findPlace() {
        for i in words.indices where !words[i].gone {
            let k = words[i].key
            var end = i
            if Words.rooms.contains(k) || Words.buildings.contains(k), i + 1 < words.count {
                end = i + 1
                let next = words[end].key
                let letters = next.count <= 2 && next.allSatisfy(\.isLetter)
                if letters, end + 1 < words.count, words[end + 1].key.first?.isNumber == true { end += 1 }
                guard Words.buildings.contains(k) || words[end].key.contains(where: \.isNumber) else { continue }
            } else if k.wholeMatch(of: #/[a-z]{1,2}-\d{3,4}(\.\d+)?/#) == nil { continue }
            let text = words[i...end].map { $0.text.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:()")) }.joined(separator: " ")
            place = Fragment.capital(text)
            for n in i...end { words[n].gone = true }
            var b = i - 1
            while b >= 0, !words[b].gone, ["au", "a", "in", "at", "en", "dans", "la", "le", "-", "@"].contains(words[b].key) { words[b].gone = true; b -= 1 }
            return
        }
    }

    // MARK: day

    private func key(_ i: Int) -> String { words.indices.contains(i) && !words[i].gone ? words[i].key : "" }

    private mutating func take(_ range: ClosedRange<Int>, _ date: Date) {
        day = date
        for i in range { words[i].gone = true }
        var b = range.lowerBound - 1
        while b >= 0, !words[b].gone, Words.beforeDate.contains(words[b].key) { words[b].gone = true; b -= 1 }
    }

    private var today: Date { calendar.startOfDay(for: now) }
    private func inDays(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: today) ?? today }
    private var weekday: Int { (calendar.component(.weekday, from: now) + 5) % 7 }
    /// The next one that comes, never today.
    private func coming(_ day: Int) -> Date { let gap = (day - weekday + 7) % 7; return inDays(gap == 0 ? 7 : gap) }
    /// In the week that starts next Monday.
    private func nextWeek(_ day: Int) -> Date { inDays(7 - weekday + day) }

    private func date(_ day: Int, _ month: Int, _ year: Int?) -> Date? {
        func make(_ y: Int) -> Date? {
            guard let d = calendar.date(from: DateComponents(year: y, month: month, day: day)), calendar.component(.day, from: d) == day else { return nil }
            return d
        }
        if let year { return make(year) }
        let this = calendar.component(.year, from: now)
        guard let d = make(this) else { return make(this + 1) }
        return d < today ? make(this + 1) : d
    }

    /// The next 12th, or the next Tuesday the 12th.
    private func date(_ number: Int, on weekday: Int?) -> Date? {
        var first: Date?
        for n in 0..<400 {
            let d = inDays(n)
            guard calendar.component(.day, from: d) == number else { continue }
            if first == nil { first = d }
            guard let weekday else { return d }
            if (calendar.component(.weekday, from: d) + 5) % 7 == weekday { return n < 70 ? d : first }
        }
        return first
    }

    /// "semaine prochaine" or "next week" starting at `i`: where it ends.
    private func weekPhrase(_ i: Int) -> Int? {
        if ["semaine", "sem"].contains(key(i)), Words.next.contains(key(i + 1)) { return i + 1 }
        if key(i) == "next", ["week", "semaine"].contains(key(i + 1)) { return i + 1 }
        return nil
    }

    private func year(_ i: Int) -> Int? {
        guard let n = Int(key(i)), (2000...2100).contains(n) else { return nil }
        return n
    }

    /// 12 janvier, janvier 12, 12 au 14 janvier, with a year or not.
    private func monthDate(_ i: Int) -> (end: Int, date: Date)? {
        guard words.indices.contains(i), !words[i].gone else { return nil }
        if let n = words[i].dayNumber {
            var m = i + 1
            if ["au", "to", "-", "–", "a", "et"].contains(key(m)), words.indices.contains(m + 1), words[m + 1].dayNumber != nil, Words.months[key(m + 2)] != nil { m += 2 }
            if key(m) == "de" || key(m) == "of" { m += 1 }
            guard let month = Words.months[key(m)] else { return nil }
            let y = year(m + 1)
            guard let d = date(n, month, y) else { return nil }
            return (y == nil ? m : m + 1, d)
        }
        if let month = Words.months[key(i)], words.indices.contains(i + 1), !words[i + 1].gone, let n = words[i + 1].dayNumber {
            // "1 mars 2" can't happen, and "mars 9h" is a time.
            let y = year(i + 2)
            guard let d = date(n, month, y) else { return nil }
            return (y == nil ? i + 1 : i + 2, d)
        }
        return nil
    }

    /// 2027-01-12, 12/01 or 12/01/2027.
    private func numericDate(_ i: Int) -> Date? {
        let k = key(i)
        if let m = k.wholeMatch(of: #/(20\d\d)-(\d{1,2})-(\d{1,2})/#), let y = Int(m.1), let mo = Int(m.2), let d = Int(m.3), (1...12).contains(mo) { return date(d, mo, y) }
        guard let m = k.wholeMatch(of: #/(\d{1,2})/(\d{1,2})(/(\d{4}|\d{2}))?/#), let a = Int(m.1), let b = Int(m.2) else { return nil }
        let before = key(i - 1)
        let y = m.4.flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
        let sure = y != nil || ["le", "on", "du", "due", "by", "pour", "au"].contains(before) || (m.1.count == 2 && m.2.count == 2)
        guard sure, !Words.counted.contains(before) else { return nil }
        if (1...12).contains(b) { return date(a, b, y) }            // the day comes first
        return (1...12).contains(a) ? date(b, a, y) : nil
    }

    private mutating func findDay(before: Date?) {
        findSameDay(before)
        guard day == nil else { return }
        for i in words.indices where !words[i].gone {
            let k = key(i)
            if let d = numericDate(i) { return take(i...i, d) }
            if let m = monthDate(i) { return take(i...m.end, m.date) }

            if k == "apres-demain" || k == "apres-dem" { return take(i...i, inDays(2)) }
            if k == "apres" && ["demain", "dem"].contains(key(i + 1)) { return take(i...(i + 1), inDays(2)) }
            if ["demain", "tomorrow", "tmrw", "tmr", "tmw"].contains(k) { return take(i...i, inDays(1)) }
            if ["aujourd'hui", "aujourdhui", "ajd", "auj", "today"].contains(k) { return take(i...i, today) }
            if k == "tonight" { time = (18, 0); return take(i...i, today) }
            if k == "ce" && key(i + 1) == "soir" { time = (18, 0); return take(i...(i + 1), today) }

            // dans 3 jours, in 2 weeks
            if k == "dans" || k == "in", let n = Int(key(i + 1)) ?? Words.numbers[key(i + 1)] {
                if ["jour", "jours", "day", "days"].contains(key(i + 2)) { return take(i...(i + 2), inDays(n)) }
                if ["semaine", "semaines", "week", "weeks", "sem"].contains(key(i + 2)) { return take(i...(i + 2), inDays(7 * n)) }
            }

            // semaine prochaine mardi
            if let end = weekPhrase(i) {
                var j = end + 1
                while Words.beforeDate.contains(key(j)) { j += 1 }
                if let d = Words.days[key(j)] ?? Words.shortDays[key(j)] { return take(i...j, nextWeek(d)) }
                vague = Array((i > 0 && key(i - 1) == "la" ? i - 1 : i)...end)
                continue
            }
            if k == "next" || k == "this", let d = Words.days[key(i + 1)] ?? Words.shortDays[key(i + 1)] {
                return take(i...(i + 1), k == "next" ? nextWeek(d) : coming(d))
            }
            if let found = weekdayDate(i) { return take(i...found.end, found.date) }
            // le 12, the 12th
            if k == "le" || k == "the", words.indices.contains(i + 1), !words[i + 1].gone, let n = words[i + 1].dayNumber, k == "le" || words[i + 1].isOrdinal {
                let after = key(i + 2)
                if after.isEmpty || (Words.beforeDate.contains(after) && Int(key(i + 3)) == nil), let d = date(n, on: nil) { return take(i...(i + 1), d) }
            }
        }
    }

    /// mardi, mardi prochain, mardi 12, mardi le 12 janvier, mardi de la semaine prochaine.
    private func weekdayDate(_ i: Int) -> (end: Int, date: Date)? {
        let long = Words.days[key(i)]
        guard let d = long ?? Words.shortDays[key(i)] else { return nil }
        if long == nil, key(i) == "sam", Words.beforeName.contains(key(i - 1)), Fragment.clock(key(i + 1)) == nil { return nil }
        if Words.next.contains(key(i + 1)) { return (i + 1, nextWeek(d)) }
        var j = i + 1
        while Words.beforeDate.contains(key(j)) { j += 1 }
        if let end = weekPhrase(j) { return (end, nextWeek(d)) }
        let n = ["le", "the"].contains(key(i + 1)) ? i + 2 : i + 1
        if let m = monthDate(n) { return (m.end, m.date) }
        if long != nil, words.indices.contains(n), !words[n].gone, let number = words[n].dayNumber, !["am", "pm", "h", "a"].contains(key(n + 1)), let date = date(number, on: d) {
            return (n, date)
        }
        // "sam" is a name and "mon" is French for "my", unless a time follows.
        guard long != nil || Fragment.clock(key(i + 1)) != nil else { return nil }
        return (i, coming(d))
    }

    /// "just après" means the same day as the card before.
    private mutating func findSameDay(_ before: Date?) {
        guard let before else { return }
        for i in words.indices where !words[i].gone {
            var end = i
            let k = key(i)
            if ["just", "juste", "right"].contains(k), ["apres", "after"].contains(key(i + 1)) { end = i + 1 }
            else if k == "apres" || k == "after" { end = i }
            else if (k == "meme" || k == "same"), ["jour", "day"].contains(key(i + 1)) {
                return take((i > 0 && ["le", "the"].contains(key(i - 1)) ? i - 1 : i)...(i + 1), calendar.startOfDay(for: before))
            } else { continue }
            // juste après l'exam, after that
            var j = end + 1
            while ["l'", "le", "la", "mon", "the", "my"].contains(key(j)) { j += 1 }
            let what = words.indices.contains(j) && !words[j].gone ? words[j].stem : ""
            let named = Words.exam.contains(what) || Words.presentation.contains(what) || ["cours", "class", "ca", "that", "cela"].contains(what)
            if named { end = j } else if end == i, i + 1 < words.count { continue }
            return take(i...end, calendar.startOfDay(for: before))
        }
    }

    // MARK: time

    /// 9h, 9h30, 13:30, 9am, 9:30pm, 14h-16h. The guess is weak for "3h", which could be how long it takes.
    static func clock(_ k: String) -> (hour: Int, minute: Int, weak: Bool)? {
        func valid(_ h: Int, _ m: Int, _ weak: Bool) -> (hour: Int, minute: Int, weak: Bool)? { (0...23).contains(h) && (0...59).contains(m) ? (h, m, weak) : nil }
        if let m = k.wholeMatch(of: #/(\d{1,2})(:(\d{2}))?(am|pm)(-.*)?/#), let h = Int(m.1), (1...12).contains(h) {
            return valid(h % 12 + (m.4 == "pm" ? 12 : 0), m.3.flatMap { Int($0) } ?? 0, false)
        }
        if let m = k.wholeMatch(of: #/(\d{1,2})h(\d{2})?(-\d{1,2}h(\d{2})?)?/#), let h = Int(m.1) { return valid(h, m.2.flatMap { Int($0) } ?? 0, h < 7) }
        if let m = k.wholeMatch(of: #/(\d{1,2}):(\d{2})(-\d{1,2}:\d{2})?/#), let h = Int(m.1), let min = Int(m.2) { return valid(h, min, false) }
        return nil
    }

    private mutating func findTime() {
        for i in words.indices where !words[i].gone {
            var end = i
            var found = Fragment.clock(key(i))
            if found == nil, Int(key(i)) != nil || key(i).contains(":"), ["am", "pm", "h"].contains(key(i + 1)) { found = Fragment.clock(key(i) + key(i + 1)); end = i + 1 }
            if found == nil, ["midi", "noon"].contains(key(i)) { found = (12, 0, false) }
            guard let clock = found else { continue }
            let asked = ["a", "at", "@", "vers", "pour", "by"].contains(key(i - 1))
            if clock.weak && !asked { continue }
            time = (clock.hour, clock.minute)
            // 14h-16h, 14h à 16h
            var until = key(i).firstIndex(of: "-").flatMap { Fragment.clock(String(key(i)[key(i).index(after: $0)...])) }
            if ["a", "to", "-", "–"].contains(key(end + 1)), let last = Fragment.clock(key(end + 2)) { until = last; end += 2 }
            if let until { let long = (until.hour - clock.hour) * 60 + until.minute - clock.minute; minutes = long > 0 ? long : nil }
            for k in i...end { words[k].gone = true }
            var b = i - 1
            while b >= 0, !words[b].gone, ["a", "at", "@", "vers", "-", "–", "pour", "by"].contains(words[b].key) { words[b].gone = true; b -= 1 }
            break
        }
        // mardi soir
        if day != nil, time == nil {
            for i in words.indices where i > 0 && words[i - 1].gone && !words[i].gone {
                guard let hour = Words.partOfDay[words[i].key] else { continue }
                time = (hour, 0); words[i].gone = true
                break
            }
        }
        guard let clock = time else { return }
        if day == nil {
            // A time on its own is today, or tomorrow once it has passed.
            let at = calendar.date(bySettingHour: clock.hour, minute: clock.minute, second: 0, of: now) ?? now
            day = at > now ? today : inDays(1)
        }
    }

    // MARK: what it is

    /// Whether "final" here is an exam, or only says which presentation.
    private func isExam(_ i: Int) -> Bool {
        let s = words[i].stem
        guard Words.exam.contains(s) else { return false }
        guard Words.finals.contains(s) else { return true }
        return !words.contains { !$0.gone && (Words.presentation.contains($0.stem) || Words.handIn.contains($0.stem)) }
    }
    private func isCore(_ i: Int) -> Bool {
        guard !words[i].gone else { return false }
        return isExam(i) || Words.handIn.contains(words[i].stem) || Words.presentation.contains(words[i].stem)
    }
    private var isEvaluation: Bool { words.indices.contains(where: isCore) }

    private var kind: CardKind {
        let shown = words.indices.filter { !words[$0].gone }
        // The first word that says what it is wins: "étudier exam stats" is studying.
        for i in shown {
            let s = words[i].stem
            if isCore(i) { break }
            if Words.study.contains(s) { return .study }
            if Words.meeting.contains(s) { return .meeting }
        }
        if shown.contains(where: { Words.presentation.contains(words[$0].stem) }) { return .presentation }
        if shown.contains(where: isExam) { return .exam }
        if shown.contains(where: { Words.handIn.contains(words[$0].stem) }) { return .handIn }
        return .plain
    }

    private var isSchool: Bool {
        let keys = left.map(\.stem)
        if keys.contains(where: { Words.school.contains($0) || $0 == "tp" || $0 == "td" }) { return true }
        let text = " " + left.map(\.key).joined(separator: " ") + " "
        return courses.contains { let c = Word.fold($0).trimmingCharacters(in: .whitespaces); return !c.isEmpty && text.contains(" " + c + " ") }
    }

    /// You go there on a day, and there is nothing to do before: a meeting, a party, an appointment.
    private var isEvent: Bool {
        let shown = left.filter { !$0.small }
        guard hasDate, let first = shown.first, !shown.contains(where: { Words.errands.contains($0.stem) }) else { return false }
        guard !startsWithVerb || ["rencontrer", "meet"].contains(first.key) else { return false }
        return kind == .meeting || (kind == .plain && shown.contains { Words.events.contains($0.key) })
    }

    // MARK: the card

    var draft: CardDraft? {
        var me = self
        // Studying for an exam isn't a deadline.
        let studies = isEvaluation && kind == .study
        let evaluation = isEvaluation && !studies
        // The date is asked for, so "next week" has done its job.
        if evaluation, day == nil { for i in vague { me.words[i].gone = true } }
        guard me.hasContent else { return nil }
        let list: CardList = evaluation ? .evaluations : isEvent ? .event : (isSchool || studies ? .school : .other)
        let kind = self.kind
        let named = evaluation && kind != .meeting ? me.evaluationTitle() : nil
        var title = named?.title ?? me.plainTitle(me.words.filter { !$0.gone })
        if let weight { title += " (\(weight))" }
        guard !title.isEmpty else { return nil }
        var when = day
        if let time, let day { when = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) }
        return CardDraft(title: title, list: list, kind: kind, date: when, hasTime: time != nil, course: kind == .exam ? named?.course : nil, place: place, words: source, minutes: minutes)
    }

    /// "Chimie: Exam, chapitres 1 à 5". Nil when the note reads like a sentence.
    private func evaluationTitle() -> (title: String, course: String?)? {
        let shown = words.indices.filter { !words[$0].gone }
        // "finir mon projet": something to do, in your own words.
        if startsWithVerb, let first = shown.first(where: { !words[$0].small }), !isCore(first) { return nil }
        // "Chimie: exam" is tidy already.
        if let colon = shown.firstIndex(where: { words[$0].text.hasSuffix(":") }), colon + 1 < shown.count, !shown[...colon].contains(where: isCore) {
            let head = plainTitle(shown[...colon].map { words[$0] }), tail = plainTitle(shown[(colon + 1)...].map { words[$0] })
            if !head.isEmpty, !tail.isEmpty { return (head + ": " + tail, head) }
        }
        var type = Set(shown.filter(isCore))
        let handsIn = shown.contains { ["remise", "remises", "remettre"].contains(words[$0].stem) }
        // Grow each name over the words that belong to it.
        var grew = true
        while grew {
            grew = false
            for (n, i) in shown.enumerated() where !type.contains(i) {
                let before = n > 0 && type.contains(shown[n - 1]) && !words[shown[n - 1]].text.hasSuffix(",")
                let after = n + 1 < shown.count && type.contains(shown[n + 1]) && !words[i].text.hasSuffix(",")
                let k = words[i].key, s = words[i].stem
                let link = ["de", "du", "d'", "of", "le", "la", "the", "et", "and", "&"].contains(k)
                let linked = link && before && n + 1 < shown.count && (type.contains(shown[n + 1]) || (handsIn && Words.handInObjects.contains(words[shown[n + 1]].stem)))
                let count = before && !words[i].text.hasPrefix("(") && k.wholeMatch(of: #/#?\d{1,2}/#) != nil
                let toDo = k == "a" && after && words[shown[n + 1]].key == "remettre"
                let object = handsIn && (before || after) && (Words.handInObjects.contains(s) || s == "tp" || s == "td")
                if linked || count || object || toDo || ((before || after) && Words.modifiers.contains(s)) { type.insert(i); grew = true }
            }
        }

        var names: [[Word]] = [], subject: [Word] = [], details: [Word] = []
        var inDetails = false, lastWasType = false
        for i in shown {
            if type.contains(i) {
                if lastWasType { names[names.count - 1].append(words[i]) } else { names.append([words[i]]) }
                lastWasType = true; inDetails = false
                continue
            }
            lastWasType = false
            if Words.details.contains(words[i].stem) || words[i].text.hasPrefix("(") { inDetails = true }
            if inDetails { details.append(words[i]) } else { subject.append(words[i]) }
        }
        if let i = names.firstIndex(where: { ["remise", "remises"].contains($0[0].stem) }), i > 0 { names.insert(names.remove(at: i), at: 0) }

        subject = Fragment.trim(subject)
        if subject.count > 1, ["cours", "class", "classe", "course"].contains(subject[0].key) { subject = Fragment.trim(Array(subject.dropFirst())) }
        guard subject.count <= 4 else { return nil }
        let name = Fragment.capital(Fragment.join(names.flatMap { $0 }))
        var title = name, course: String?
        if !subject.isEmpty {
            var s = Fragment.join(subject)
            let folded = Word.fold(s)
            if let known = courses.first(where: { Word.fold($0) == folded }) { s = known } else { s = Fragment.capital(s) }
            course = s
            title = s + ": " + name
        }
        details = Fragment.trim(details)
        if !details.isEmpty { title += ", " + Fragment.join(details) }
        return (title, course)
    }

    private func plainTitle(_ all: [Word]) -> String { Fragment.capital(Fragment.join(Fragment.trim(all))) }

    private static func trim(_ all: [Word]) -> [Word] {
        var w = all[...]
        while let f = w.first, f.small { w = w.dropFirst() }
        while let l = w.last, l.small { w = w.dropLast() }
        return Array(w)
    }

    /// Puts the words back together, with initials in capitals: "bcd" becomes "BCD".
    private static func join(_ all: [Word]) -> String {
        var out = ""
        for w in all {
            if !out.isEmpty, !out.hasSuffix("'"), !out.hasSuffix("’") { out += " " }
            let letters = w.key.filter(\.isLetter)
            let initials = (2...5).contains(letters.count) && letters.count + w.key.filter(\.isNumber).count == w.key.count
                && !letters.contains { "aeiouy".contains($0) } && !Words.notInitials.contains(letters) && w.text == w.text.lowercased()
            out += initials ? w.text.uppercased() : w.text
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: " ,:;.-–—"))
    }

    private static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
