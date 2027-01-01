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
        guard !isBirthday(title: title, body: body) else { return nil }
        let when = date ?? (all["date"] as? Double).map(Date.init(timeIntervalSinceReferenceDate:)) ?? all["date"] as? Date
        guard let when else { return nil }
        return MessengerNote(from: title, words: String(body.prefix(300)), date: when, id: "\(Int(when.timeIntervalSinceReferenceDate)) \(id.suffix(40))")
    }

    /// Facebook announcing a birthday, in English or French. A friend who writes about one still counts:
    /// the announcement names the person it's about, or says it in the title, or tells you to wish them well.
    static func isBirthday(title: String, body: String) -> Bool {
        func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().replacingOccurrences(of: "’", with: "'") }
        func has(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }
        let t = fold(title), b = fold(body)
        let says = #"^\W*((today is|it's|it is|today,? it's) .{1,80}('s|s') birthday|.{1,80} (has a birthday|have birthdays|is celebrating (a|his|her|their) birthday|are celebrating their birthdays?)|(aujourd'hui,? )?c'est (aujourd'hui )?(l'anniversaire|la fete) d|.{1,80} (fete|fetent|celebre|celebrent) (son|leur|leurs) anniversaires?)"#
        let wish = #"^\W*(wish|help|say happy birthday to|send (them|him|her|.{1,60}) (a )?(birthday|best wishes)|souhaite[zr]?|dites|aidez|envoyez)\b.{0,80}(birthday|celebrate|anniversaire|bonne fete|best wishes)"#
        let heading = #"^\W*((today's |upcoming )?birthdays?( today| reminder)?|(rappel d')?anniversaires?( du jour| aujourd'hui| a venir)?)\W*$"#
        if has(t, says) || has(t, wish) || has(t, heading) { return true }
        // The second sentence often does the asking: "It's Lea's birthday today. Wish her well!"
        let parts = b.split(whereSeparator: { ".!\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
        if has(b, says) {
            let first = t.split(separator: " ").first.map(String.init) ?? ""
            return (first.count > 1 && b.contains(first)) || parts.dropFirst().contains { has($0, wish) || has($0, #"^(wish|souhaite|envoie|envoye|dites-|let (him|her|them) know)"#) }
        }
        return has(b, #"^\W*(wish|help) .{1,80} (a happy birthday|celebrate)"#) && !b.contains("?")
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
