// Talks to Trello, and to nothing else: finds the board, makes the cards, and takes them back on Undo.
// It uses your own Trello key and token. They stay in this Mac's keychain (see TrelloNote.swift) and
// travel in a header, never in a link.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct TrelloKeys: Codable, Equatable, Sendable {
    var key: String
    var token: String
}

/// The board the note writes to: which list and which label is which.
struct TrelloBoard: Codable, Equatable, Sendable {
    var id: String
    var name: String
    var url: String
    var lists: [String: String]          // CardList.rawValue: Trello's ID
    var labels: [String: String]         // colour: Trello's ID
}

/// An event that belongs to a card, so it can follow the card's date.
struct CardEvent: Codable, Equatable, Sendable {
    var card: String
    var event: String
    var title: String
    var day: Date

    /// Which events have to move because their card did.
    static func moved(_ links: [CardEvent], _ cards: [TrelloClient.Card], calendar: Calendar = .current) -> [(link: CardEvent, day: Date)] {
        var dates: [String: Date] = [:]
        for card in cards { if let date = card.date { dates[card.id] = calendar.startOfDay(for: date) } }
        return links.compactMap { link in
            guard let day = dates[link.card], day != calendar.startOfDay(for: link.day) else { return nil }
            return (link, day)
        }
    }

    static func summary(_ all: [CardDraft], updated: Int = 0) -> String {
        let cards = all.filter { $0.list != .event }, events = all.count - cards.count
        let wait = events == 0 ? "" : events == 1 ? "1 event waits for your click" : "\(events) events wait for your click"
        guard !cards.isEmpty else { return wait }
        let s = updated == cards.count ? (updated == 1 ? "Updated the card you already had" : "Updated \(updated) cards you already had")
            : updated > 0 ? "\(cards.count - updated) added, \(updated) updated"
            : cards.count == 1 ? "Added to \(cards[0].list.name)" : "\(cards.count) cards added"
        guard wait.isEmpty else { return s + ". " + wait }
        return s + (cards.contains { $0.list == .evaluations } ? ". Your calendar gets it once you check it" : "")
    }
}

enum TrelloProblem: Error, Equatable {
    case refused, noBoard, offline, busy, other(Int)
    var text: String {
        switch self {
        case .refused: return "Trello didn't accept the key or the token. Connect it again in Settings."
        case .noBoard: return "No open board has the lists ÉVALUATIONS, SCHOOL and OTHER."
        case .offline: return "Trello can't be reached. Check your internet connection."
        case .busy: return "Trello is busy. Try again in a few seconds."
        case .other(let code): return "Trello answered with error \(code)."
        }
    }
}

struct TrelloClient: Sendable {
    struct Card: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var due: String?
        var url: String?
        var idList: String?
        var desc: String?
        /// Ticked as done in Trello.
        var dueComplete: Bool?
        var date: Date? { due.flatMap(TrelloClient.date) }
    }
    struct List: Codable, Equatable, Sendable { var id: String; var name: String }
    private struct Board: Decodable {
        var id: String
        var name: String
        var url: String?
        var lists: [List]?
    }
    private struct Label: Decodable { var id: String; var name: String?; var color: String? }

    var keys: TrelloKeys
    var base = URL(string: "https://api.trello.com/1/")!
    var session = URLSession.shared

    // MARK: dates

    static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// A card without a time is due at 9 AM. Midnight could show as the day before in another time zone.
    static func due(_ draft: CardDraft, calendar: Calendar = .current) -> String? {
        guard let date = draft.date else { return nil }
        let at = draft.hasTime ? date : (calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date) ?? date)
        return ISO8601DateFormatter().string(from: at)
    }

    // MARK: calls

    /// Finds the open board that has the three lists.
    func findBoard() async throws -> TrelloBoard {
        let boards: [Board] = try await get("members/me/boards", ["filter": "open", "fields": "name,url", "lists": "open"])
        func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().trimmingCharacters(in: .whitespaces) }
        for board in boards {
            var lists: [String: String] = [:]
            for list in CardList.onBoard {
                if let match = board.lists?.first(where: { fold($0.name) == fold(list.name) }) { lists[list.rawValue] = match.id }
            }
            guard lists.count == CardList.onBoard.count else { continue }
            let all: [Label] = try await get("boards/\(board.id)/labels", ["limit": "100"])
            var labels: [String: String] = [:]
            for label in all { if let color = label.color, labels[color] == nil { labels[color] = label.id } }
            return TrelloBoard(id: board.id, name: board.name, url: board.url ?? "https://trello.com", lists: lists, labels: labels)
        }
        throw TrelloProblem.noBoard
    }

    func create(_ draft: CardDraft, more: String = "", on board: TrelloBoard, calendar: Calendar = .current) async throws -> Card {
        guard let list = board.lists[draft.list.rawValue] else { throw TrelloProblem.noBoard }
        var body = ["idList": list, "name": draft.title, "pos": "bottom"]
        if let due = TrelloClient.due(draft, calendar: calendar) { body["due"] = due }
        if let color = draft.kind.label, let label = board.labels[color] { body["idLabels"] = label }
        let desc = [draft.place ?? "", more].filter { !$0.isEmpty }.joined(separator: "\n")
        if !desc.isEmpty { body["desc"] = desc }
        return try await send("POST", "cards", body: body)
    }

    /// Sends only what is different, so nothing you changed in Trello is overwritten.
    /// `more` is what the description says under the room, and `oldMore` what it said when that changes too.
    func update(_ card: String, from old: CardDraft, to new: CardDraft, more: String = "", oldMore: String? = nil, on board: TrelloBoard, calendar: Calendar = .current) async throws {
        var body: [String: String] = [:]
        if new.title != old.title { body["name"] = new.title }
        if new.list != old.list, let list = board.lists[new.list.rawValue] { body["idList"] = list }
        if new.date != old.date || new.hasTime != old.hasTime, let due = TrelloClient.due(new, calendar: calendar) { body["due"] = due }
        if (new.place ?? "") != (old.place ?? "") || (oldMore ?? more) != more { body["desc"] = [new.place ?? "", more].filter { !$0.isEmpty }.joined(separator: "\n") }
        guard !body.isEmpty else { return }
        _ = try await raw(request("PUT", "cards/\(card)", body: body))
    }

    /// Puts the card in Trello's archive, where you can still get it back.
    func archive(_ card: String) async throws { _ = try await raw(request("PUT", "cards/\(card)", body: ["closed": "true"])) }

    func delete(_ card: String) async throws { _ = try await raw(request("DELETE", "cards/\(card)")) }

    /// The board's open cards.
    func cards(on board: String) async throws -> [Card] { try await get("boards/\(board)/cards/open", ["fields": "name,due,url,idList,desc,dueComplete"]) }

    /// The board's open lists.
    func lists(on board: String) async throws -> [List] { try await get("boards/\(board)/lists", ["filter": "open", "fields": "name"]) }

    // MARK: plumbing

    func request(_ method: String, _ path: String, query: [String: String] = [:], body: [String: String]? = nil) -> URLRequest {
        var parts = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: parts.url!)
        r.httpMethod = method
        r.timeoutInterval = 20
        r.setValue("OAuth oauth_consumer_key=\"\(keys.key)\", oauth_token=\"\(keys.token)\"", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONEncoder().encode(body)
        }
        return r
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        try JSONDecoder().decode(T.self, from: await raw(request("GET", path, query: query)))
    }
    private func send<T: Decodable>(_ method: String, _ path: String, body: [String: String]) async throws -> T {
        try JSONDecoder().decode(T.self, from: await raw(request(method, path, body: body)))
    }

    private func raw(_ request: URLRequest) async throws -> Data {
        let answer: (Data, URLResponse)
        do { answer = try await session.data(for: request) } catch { throw TrelloProblem.offline }
        let code = (answer.1 as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200..<300: return answer.0
        case 401, 403: throw TrelloProblem.refused
        case 429, 500...599: throw TrelloProblem.busy
        default: throw TrelloProblem.other(code)
        }
    }
}
