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

    print("The evening check")
    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: d, hour: h, minute: m))! }
    func due(_ now: Date, _ last: Date?, _ made: [AddedCard]) -> Bool { CardCheck.isDue(made, now: now, last: last, minute: CardCheck.usualMinute, calendar: calendar) }
    let one = AddedCard(id: "c1", url: nil, added: at(12, 15), card: exam)
    check(!due(at(12, 20, 59), nil, [one]) && due(at(12, 21), nil, [one]), "asks at 9 PM, not before")
    check(!due(at(12, 21, 5), at(12, 21), [one]) && due(at(13, 21), at(12, 21), [one]), "asks once a day")
    check(due(at(13, 8), at(11, 21), [one]), "asks the next morning if the Mac was asleep")
    check(!due(at(12, 22), nil, []) && !due(at(12, 23), at(11, 21), [AddedCard(id: "x", url: nil, added: at(12, 22), card: exam)]), "nothing new, nothing asked")

    let seen = [TrelloClient.Card(id: "c1", name: "Stats: Exam", due: "2027-01-12T14:00:00.000Z", idList: "l3")]
    check(CardCheck.refreshed([one], seen, on: board, calendar: calendar) == [one], "a card nobody touched looks the same")
    let changed = CardCheck.refreshed([one], [TrelloClient.Card(id: "c1", name: "Stats: Final", due: "2027-01-14T18:00:00.000Z", idList: "l1")], on: board, calendar: calendar)
    check(changed.first?.card.title == "Stats: Final" && changed.first?.card.date == at(14, 13) && changed.first?.card.list == .school, "shows what Trello says now")
    check(CardCheck.refreshed([one], [TrelloClient.Card(id: "c1", name: "Stats: Exam", due: "2027-01-12T14:00:00.000Z", idList: "l2")], on: board, calendar: calendar).first?.elsewhere == true, "knows when you moved it to another list")
    check(CardCheck.refreshed([one], [], on: board, calendar: calendar).isEmpty, "skips cards that are gone")

    var later = exam; later.date = at(20, 0)
    var school = exam; school.list = .school
    let list = CardCheck.evaluations([AddedCard(id: "b", url: nil, added: at(12, 15), card: later), AddedCard(id: "s", url: nil, added: at(12, 15), card: school), one,
                                      AddedCard(id: "m", url: nil, added: at(12, 15), card: exam, elsewhere: true)])
    check(list.map(\.id) == ["c1", "b"], "only evaluations wait for a click, soonest first")

    func onBoard(_ id: String, _ list: String, _ due: String?, done: Bool? = nil) -> TrelloClient.Card { .init(id: id, name: id, due: due, idList: list, dueComplete: done) }
    let lost = CardCheck.forgotten([onBoard("lost", "l3", "2027-01-13T14:00:00.000Z"), onBoard("known", "l3", "2027-01-13T14:00:00.000Z"), onBoard("over", "l3", "2027-01-11T14:00:00.000Z"),
                                    onBoard("no date", "l3", nil), onBoard("done", "l3", "2027-01-13T14:00:00.000Z", done: true), onBoard("school", "l1", "2027-01-13T14:00:00.000Z")],
                                   on: board, known: ["known"], now: at(12, 23), calendar: calendar)
    check(lost.map(\.id) == ["lost"] && lost[0].card.list == .evaluations && lost[0].card.date == at(13, 0), "an evaluation without an event comes back")

    StandIn.asked = []
    StandIn.answers["PUT /1/cards/c1"] = (200, "{}")
    try await trello.update("c1", from: exam, to: exam, on: board, calendar: calendar)
    check(StandIn.asked.isEmpty, "sends nothing when nothing changed")
    var right = exam; right.date = day(13); right.place = "Local B-314"
    try await trello.update("c1", from: exam, to: right, on: board, calendar: calendar)
    check(StandIn.asked.last?.method == "PUT" && StandIn.asked.last?.body == ["due": "2027-01-13T14:00:00Z", "desc": "Local B-314"], "sends only what you corrected")
    let room = CardCheck.refreshed([one], [TrelloClient.Card(id: "c1", name: "Stats: Exam", due: "2027-01-12T14:00:00.000Z", idList: "l3", desc: "Local A-1\nBring a calculator")], on: board, calendar: calendar)[0]
    check(room.card.place == "Local A-1" && room.more == "Bring a calculator", "reads the room from the description")
    right = room.card; right.place = "Local A-2"
    try await trello.update("c1", from: room.card, to: right, more: room.more, on: board, calendar: calendar)
    check(StandIn.asked.last?.body == ["desc": "Local A-2\nBring a calculator"], "a new room keeps what you wrote under it")
    let long = "Chapters one to four, and everything from the last two labs"
    check(CardCheck.place(long).0 == nil && CardCheck.place(long).1 == long && CardCheck.place("").0 == nil, "a long description isn't a room")
    try await trello.archive("c1")
    check(StandIn.asked.last?.body == ["closed": "true"], "a card you take off is archived, not deleted")
    let saved = try JSONDecoder().decode([AddedCard].self, from: JSONEncoder().encode([one]))
    check(saved == [one], "remembers the cards after a restart")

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
    check(CardEvent.summary([exam]) == "Added to ÉVALUATIONS. Your calendar gets it once you check it", "says the calendar waits")
    check(CardCheck.summary(corrected: 1, events: 1, withoutEvent: 0) == "Checked, and 1 card corrected. 1 date is in your calendar", "says what the check did")

    print("Events")
    let party = CardDraft(title: "Party", list: .event, kind: .plain, date: day(9), words: "party jan 9")
    let waits = AddedCard(id: AddedCard.newID(), url: nil, added: day(1), card: party)
    check(CardEvent.summary([party]) == "1 event waits for your click" && CardEvent.summary([exam, party, party]) == "Added to ÉVALUATIONS. 2 events wait for your click", "says that events wait")
    check(CardCheck.refreshed([waits], [], on: board, calendar: calendar) == [waits], "an event stays, although Trello doesn't have it")
    check(CardCheck.evaluations([waits]).count == 1 && waits.isLocal && CardCheck.isDue([waits], now: day(2, 22), last: nil, minute: 21 * 60, calendar: calendar), "it waits under the note, and in the evening check")
    check(CardDraft(title: "x", list: .event, kind: .plain).needsDate && !CardList.onBoard.contains(.event), "it needs a date, and has no list on the board")
}

Task { @MainActor in
    do { try await run() } catch { print("  FAIL \(error)"); failures += 1 }
    print(failures == 0 ? "Trello: all passed" : "Trello: \(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
dispatchMain()
