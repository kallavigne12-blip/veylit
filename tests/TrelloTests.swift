// What is sent to Trello and what is made of its answers. A stand-in answers, so nothing goes out.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "  ok   \(what)" : "  FAIL \(what)"); if !ok { failures += 1 } }

final class StandIn: URLProtocol {
    nonisolated(unsafe) static var answers: [String: (Int, String)] = [:]
    nonisolated(unsafe) static var asked: [(method: String, url: URL, auth: String, body: [String: String])] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let n = stream.read(&buffer, maxLength: 4096), n > 0 { data.append(contentsOf: buffer[0..<n]) }
            stream.close()
        }
        let method = request.httpMethod ?? "GET", url = request.url!
        StandIn.asked.append((method, url, request.value(forHTTPHeaderField: "Authorization") ?? "", (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]))
        let (code, text) = StandIn.answers["\(method) \(url.path)"] ?? (404, "")
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor func run() async throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Toronto")!
    func day(_ d: Int, _ h: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: d, hour: h))! }

    let setup = URLSessionConfiguration.ephemeral
    setup.protocolClasses = [StandIn.self]
    let trello = TrelloClient(keys: TrelloKeys(key: "KEY", token: "TOKEN"), session: URLSession(configuration: setup))

    print("Finding the board")
    StandIn.answers["GET /1/members/me/boards"] = (200, """
    [{"id":"b1","name":"Home","url":"https://trello.com/b/1","lists":[{"id":"x","name":"To do"}]},
     {"id":"b2","name":"Studies","url":"https://trello.com/b/2","lists":[{"id":"l1","name":"school"},{"id":"l2","name":"TODAY"},{"id":"l3","name":"Evaluations "},{"id":"l4","name":"OTHER"}]}]
    """)
    StandIn.answers["GET /1/boards/b2/labels"] = (200, #"[{"id":"r","name":"","color":"red"},{"id":"r2","name":"Other","color":"red"},{"id":"b","name":"","color":"blue"},{"id":"n","name":"None","color":null}]"#)
    let board = try await trello.findBoard()
    check(board.id == "b2" && board.lists == ["school": "l1", "evaluations": "l3", "other": "l4"], "picks the board with the three lists, whatever the accents and capitals")
    check(board.labels == ["red": "r", "blue": "b"], "knows the labels by colour")
    check(StandIn.asked.allSatisfy { $0.auth == #"OAuth oauth_consumer_key="KEY", oauth_token="TOKEN""# }, "signs every request")
    check(StandIn.asked.allSatisfy { !$0.url.absoluteString.contains("TOKEN") && !$0.url.absoluteString.contains("KEY") }, "never puts the key or token in a link")
    check(StandIn.asked.allSatisfy { $0.url.host == "api.trello.com" && $0.url.scheme == "https" }, "talks only to Trello")

    print("Making cards")
    StandIn.asked = []
    StandIn.answers["POST /1/cards"] = (200, #"{"id":"c1","name":"Stats: Exam","due":"2027-01-12T14:00:00.000Z","url":"https://trello.com/c/1"}"#)
    let exam = CardDraft(title: "Stats: Exam", list: .evaluations, kind: .exam, date: day(12))
    let card = try await trello.create(exam, on: board, calendar: calendar)
    check(StandIn.asked[0].body == ["idList": "l3", "name": "Stats: Exam", "pos": "bottom", "due": "2027-01-12T14:00:00Z", "idLabels": "r"], "sends the list, title, date and label")
    check(card.id == "c1" && card.date == day(12, 9), "a card without a time is due at 9 AM")
    _ = try await trello.create(CardDraft(title: "Meeting", list: .other, kind: .meeting, date: day(12, 14), hasTime: true), on: board, calendar: calendar)
    check(StandIn.asked[1].body["due"] == "2027-01-12T19:00:00Z" && StandIn.asked[1].body["idLabels"] == "b", "keeps the time when there is one")
    _ = try await trello.create(CardDraft(title: "Pay rent", list: .other, kind: .plain, date: nil), on: board, calendar: calendar)
    check(StandIn.asked[2].body == ["idList": "l4", "name": "Pay rent", "pos": "bottom"], "no date and no label when the note has none")
    StandIn.answers["DELETE /1/cards/c1"] = (200, "{}")
    try await trello.delete("c1")
    check(StandIn.asked.last?.method == "DELETE" && StandIn.asked.last?.url.path == "/1/cards/c1", "undo removes that card")

    print("When it goes wrong")
    func problem(_ code: Int) async -> TrelloProblem? {
        StandIn.answers["POST /1/cards"] = (code, "no")
        do { _ = try await trello.create(exam, on: board, calendar: calendar); return nil } catch { return error as? TrelloProblem }
    }
    let refused = await problem(401), busy = await problem(429), other = await problem(400)
    check(refused == .refused && busy == .busy && other == .other(400), "says what went wrong")
    StandIn.answers["GET /1/members/me/boards"] = (200, "[]")
    var none: TrelloProblem?
    do { _ = try await trello.findBoard() } catch { none = error as? TrelloProblem }
    check(none == .noBoard, "says so when no board fits")

    print("Following a card")
    let links = [CardEvent(card: "c1", event: "e1", title: "A", day: day(12)), CardEvent(card: "c2", event: "e2", title: "B", day: day(13)), CardEvent(card: "c3", event: "e3", title: "C", day: day(14))]
    let cards = [TrelloClient.Card(id: "c1", name: "A", due: "2027-01-12T22:00:00.000Z"), TrelloClient.Card(id: "c2", name: "B", due: "2027-01-20T14:00:00.000Z"), TrelloClient.Card(id: "c3", name: "C", due: nil)]
    let moved = CardEvent.moved(links, cards, calendar: calendar)
    check(moved.count == 1 && moved[0].link.card == "c2" && moved[0].day == day(20), "an event moves only when its card changes day")
    check(CardEvent.summary([exam], events: 1, withoutEvent: 0) == "Added to ÉVALUATIONS, with a calendar event", "says what it did")
}

Task { @MainActor in
    do { try await run() } catch { print("  FAIL \(error)"); failures += 1 }
    print(failures == 0 ? "Trello: all passed" : "Trello: \(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
dispatchMain()
