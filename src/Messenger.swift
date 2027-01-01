// Messenger has no way in for a personal account. But Chrome shows its notifications on this Mac, and macOS keeps them in
// Notification Center. Off until you turn it on: then the new ones show in Needs You. Only the notifications of Chrome and
// Messenger are read, and only those from Facebook are kept. Nothing leaves this Mac.

import Foundation

struct MessengerNote: Equatable, Sendable { var from: String, words: String, date: Date, id: String }

enum Messenger {
    static let home = URL(string: "https://www.facebook.com/messages/")!

    /// One notification, as macOS stores it. Nil for anything that isn't a message on Facebook.
    static func read(_ data: Data, app: String, date: Date?) -> MessengerNote? {
        guard let all = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any], let r = all["req"] as? [String: Any] else { return nil }
        func text(_ key: String) -> String { CardFill.oneLine((r[key] as? String) ?? "") }
        let title = text("titl"), under = text("subt"), body = text("body"), id = text("iden")
        // Chrome speaks for every website, and names the site under the title or in the ID.
        if !app.lowercased().contains("facebook"), !app.lowercased().contains("messenger") {
            guard [under, id, body].contains(where: { isFacebook($0) }) else { return nil }
        }
        guard !title.isEmpty, !body.isEmpty, !["facebook", "messenger", "google chrome", "new notification", "nouvelle notification"].contains(title.lowercased()) else { return nil }
        guard !isBirthday(body), !isBirthday(title) else { return nil }
        let when = date ?? (all["date"] as? Double).map(Date.init(timeIntervalSinceReferenceDate:)) ?? all["date"] as? Date
        guard let when else { return nil }
        return MessengerNote(from: title, words: String(body.prefix(300)), date: when, id: "\(Int(when.timeIntervalSinceReferenceDate)) \(id.suffix(40))")
    }

    /// Facebook announcing a birthday, in English or French. Only when that is the whole text: a friend who asks something
    /// about a birthday still shows, and so does a group named after one.
    static func isBirthday(_ text: String) -> Bool {
        guard text.count < 200 else { return false }
        let s = text.replacingOccurrences(of: "’", with: "'").folding(options: .diacriticInsensitive, locale: nil)
        // Names start with a capital, or come as "Lea Martin, Max Roy and 2 others".
        let word = #"(?:\p{Lu}[\p{L}.'-]*|\d+|and|et|others?|other|friends?|autres?|personnes|amis?|de|d')"#
        let who = "\\p{Lu}[\\p{L}.'-]*(?:,? \(word))*"
        let notice = [
            "(?i:today is|today's|it's|today,? it's) (?:\(who)(?:'s|')|(?i:his|her|their)) (?i:birthday)(?i: today| tomorrow)?",
            "\(who)(?:'s|') (?i:birthday is (?:today|tomorrow))",
            "\(who) (?i:has a birthday|have (?:a |their )?birthdays?|(?:is|are) celebrating (?:his|her|their|a) birthdays?)(?i: today| tomorrow)?",
            "(?i:aujourd'hui,? )?(?i:c'est (?:aujourd'hui )?)(?:(?i:son anniversaire)|(?i:l'anniversaire) (?i:de |d')\(who))(?i: aujourd'hui| demain)?",
            "(?i:aujourd'hui,? )?\(who) (?i:fete|fetent|celebre|celebrent) (?i:son|leurs?) (?i:anniversaires?)(?i: aujourd'hui| demain)?",
            "(?i:wish|help) (?:\(who)|(?i:him|her|them)) (?i:a (?:very )?happy birthday|celebrate (?:his|her|their) birthday)(?i: today)?",
            "(?i:souhaite[sz]?)(?i:-lui|-leur)? (?i:un (?:tres )?(?:joyeux|bon) anniversaire)(?: a \(who))?",
        ].joined(separator: "|")
        let wish = #"(?:[ .!,]*(?i:(?:wish|help|send|write|souhaite[sz]?|envoye[sz]|dites|ecrivez|aidez)(?! me| us|-moi|-nous)|let (?:him|her|them) know|say happy)[^?]*)?"#
        return s.range(of: "^[^\\p{L}\\d]*(?:\(notice))\(wish)[^\\p{L}\\d?]*$", options: .regularExpression) != nil
    }

    static func isFacebook(_ s: String) -> Bool {
        s.range(of: #"(^|[^a-z0-9-])((www|web|m)\.)?(facebook|messenger)\.com($|[^a-z0-9.-])"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The newest message of each person, for two days. It stays when the notification goes away, until you open or clear it.
    static func merge(_ new: [MessengerNote], into old: [MessengerNote], now: Date) -> [MessengerNote] {
        var last: [String: MessengerNote] = [:]
        for n in old + new where now.timeIntervalSince(n.date) < 2 * 86400 { if let l = last[n.from], l.date > n.date { continue }; last[n.from] = n }
        return last.values.sorted { ($0.date, $1.from) > ($1.date, $0.from) }
    }

    static func mail(_ n: MessengerNote, now: Date) -> BrainState.Mail {
        BrainState.Mail(id: "messenger " + n.from, latest: n.id, from: n.from, subject: TextCheck.ago(n.date, now: now), why: n.words, draft: "", messenger: true)
    }
}
