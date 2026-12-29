// What the AI may add to a card. Nothing goes online: a small script stands in for Claude Code.

import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "  ok   \(what)" : "  FAIL \(what)"); if !ok { failures += 1 } }

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Toronto")!
func at(_ d: Int, _ h: Int = 0, _ m: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: d, hour: h, minute: m))! }

let now = at(4, 10)
let clues = [CardClue.event("Stats", start: at(12, 9, 30), end: at(12, 12, 20), allDay: false, place: "Local B-314\n", calendar: calendar),
             CardClue.card(TrelloClient.Card(id: "x", name: "Stats: Chapter 4", due: "2027-01-11T14:00:00.000Z"), calendar: calendar)]
let bare = CardDraft(title: "Stats: Exam", list: .evaluations, kind: .exam, words: "exam stats prochain cours")

print("The question")
check(clues[0].line == "calendar | Tue 2027-01-12 | 09:30-12:20 | Stats | Local B-314", "an event is one line")
let q = CardFill.question([bare], note: "exam stats prochain cours", clues: clues, now: now, calendar: calendar)
check(q.contains("words: exam stats prochain cours | set by hand: nothing | missing: date, time, place") && q.contains("1. calendar | Tue"), "says what is missing")
check((try? JSONSerialization.jsonObject(with: Data(CardFill.schema.utf8))) != nil, "the schema is valid JSON")
let plain = CardFill.arguments(mail: false), withMail = CardFill.arguments(mail: true)
check(plain.contains("--strict-mcp-config") && !plain.contains("--allowedTools") && plain[plain.firstIndex(of: "--tools")! + 1] == "", "Claude gets no tools")
check(withMail[withMail.firstIndex(of: "--allowedTools")! + 1] == "mcp__claude_ai_Gmail__search_threads,mcp__claude_ai_Gmail__get_thread,mcp__claude_ai_Gmail__get_message" && withMail.contains("dontAsk"), "in Gmail it can only search and read")
check(withMail[withMail.firstIndex(of: "--disallowedTools")! + 1].contains("mcp__claude_ai_Gmail__send_message") && Set(CardFill.neverTools).isDisjoint(with: CardFill.mailTools), "and the tools that send or delete are taken away")
let around = CardFill.surroundings(["ANTHROPIC_API_KEY": "x", "PATH": "/bin"], mail: true)
check(around["ANTHROPIC_API_KEY"] == nil && around["MCP_CONNECTION_NONBLOCKING"] == "0" && CardFill.surroundings([:], mail: false)["MCP_CONNECTION_NONBLOCKING"] == nil, "waits for Gmail before it starts, and uses the person's plan")

print("The answer")
let full = CardFill.Answer(card: 1, date: "2027-01-12", date_source: 1, time: "09:30", time_source: 1, place: "Local B-314", place_source: 1)
let (done, filled) = CardFill.apply(full, to: bare, clues: clues, now: now, calendar: calendar)
check(done.date == at(12, 9, 30) && done.hasTime && done.place == "Local B-314", "fills the date, time and room")
check(CardFill.summary(filled) == "AI added date, time and room from Stats, Jan 12", "says where they came from")
let asEvent = CardFill.Answer(card: 1, list: .event, kind: .meeting)
check(CardFill.apply(asEvent, to: bare, clues: clues, now: now, calendar: calendar).0.list == bare.list, "an event needs a day")
var dated = bare; dated.date = at(12)
check(CardFill.apply(asEvent, to: dated, clues: clues, now: now, calendar: calendar).0.list == .event, "with one, the AI can say it's an event")
var mine = bare; mine.date = at(20, 14); mine.hasTime = true; mine.place = "Local A-1"; mine.mine = [.date]
check(CardFill.apply(full, to: mine, clues: clues, now: now, calendar: calendar).0 == mine, "never changes what you wrote")
var wrong = full; wrong.date_source = 9; wrong.time_source = nil; wrong.place_source = 40
check(CardFill.apply(wrong, to: bare, clues: clues, now: now, calendar: calendar).0 == bare, "drops an answer with no real line behind it")
wrong = full; wrong.place = "Local Z-999"
check(CardFill.apply(wrong, to: bare, clues: clues, now: now, calendar: calendar).0.place == nil, "drops a room that is written nowhere")
wrong = full; wrong.date = "2026-01-12"; wrong.time = "25:00"
check(CardFill.apply(wrong, to: bare, clues: clues, now: now, calendar: calendar).0.date == nil, "drops a day that has passed")

let mailed = CardFill.Answer(card: 1, place: "Local C-9", place_source: -1, mail: "Salle de l'intra")
check(CardFill.summary(CardFill.apply(mailed, to: bare, clues: clues, now: now, calendar: calendar).1) == "AI added room from the email \"Salle de l'intra\"", "names the email a room came from")
var nameless = mailed; nameless.mail = nil
check(CardFill.apply(nameless, to: bare, clues: clues, now: now, calendar: calendar).0.place == nil, "drops an email answer that names no email")

print("Corrections")
var off = CardDraft(title: "Stats prochain", list: .other, kind: .plain, date: at(12, 14), hasTime: true, words: "gros exam stats le 13")
let fix = CardFill.Answer(card: 1, list: .evaluations, kind: .exam, title: "Stats: Exam", date: "2027-01-13", date_source: 0)
let (better, why) = CardFill.apply(fix, to: off, clues: clues, now: now, calendar: calendar)
check(better.list == .evaluations && better.kind == .exam && better.title == "Stats: Exam" && better.date == at(13, 14), "corrects the list, title and day, and keeps the time")
check(CardFill.summary(why) == "AI changed list (was OTHER), title (was Stats prochain), date (was Jan 12)", "says what it changed")
off.mine = [.list, .title, .date]
check(CardFill.apply(fix, to: off, clues: clues, now: now, calendar: calendar).0 == off, "leaves alone what you set by hand")
var other = fix; other.list = nil; other.title = nil; other.date_source = 1; off.mine = []
check(CardFill.apply(other, to: off, clues: clues, now: now, calendar: calendar).0 == off, "only your own words can change a date you gave")
let kept = WaitingNote(text: "a", cards: [ReadCard(card: better, filled: why, seen: true)], ready: true)
check((try? JSONDecoder().decode(WaitingNote.self, from: JSONEncoder().encode(kept))) == kept, "a waiting note survives a restart")

print("Learning")
var fixedCard = better; fixedCard.list = .other; fixedCard.words = "gros exam stats le 13"
let lesson = CardLesson(from: better, to: fixedCard, calendar: calendar)
check(lesson?.said == "list is OTHER, not ÉVALUATIONS" && CardLesson(from: better, to: better, calendar: calendar) == nil, "remembers what you corrected")
check(CardFill.question([bare], note: "", clues: [], lessons: [lesson!], now: now, calendar: calendar).contains("- gros exam stats le 13 -> list is OTHER"), "tells the AI next time")
var many: [CardLesson] = []
for i in 0..<50 { var c = fixedCard; c.words = "note \(i)"; var o = better; o.words = c.words; many = CardLesson.add([CardLesson(from: o, to: c, calendar: calendar)!], to: many) }
check(many.count == 40 && many.last?.words == "note 49" && CardLesson.add([many[5]], to: many).count == 40, "keeps the newest forty, once each")

print("The same card")
let board = TrelloBoard(id: "b", name: "B", url: "", lists: ["evaluations": "l3", "school": "l1", "other": "l4"], labels: [:])
let there = TrelloClient.Card(id: "c7", name: "Stats: Exam", due: "2027-01-12T14:00:00.000Z", idList: "l3", desc: "Local B-314\nBring a calculator")
let shown = clues + [CardClue.card(there, calendar: calendar)]
check(CardMatch.same(CardFill.Answer(card: 1, same_as: 3), clues: shown)?.id == "c7", "finds the card")
check(CardMatch.same(CardFill.Answer(card: 1, same_as: 1), clues: shown) == nil && CardMatch.same(CardFill.Answer(card: 1, same_as: 9), clues: shown) == nil, "an event or a made-up line isn't a card")
let was = CardCheck.draft(there, on: board, calendar: calendar)
check(was.card.date == at(12) && !was.card.hasTime && was.card.place == "Local B-314" && was.more == "Bring a calculator" && was.card.list == .evaluations, "reads it the way the note does")
var moved = CardDraft(title: "Stats: Exam (30%)", list: .evaluations, kind: .exam, date: at(14), words: "exam stats moved to 14 jan 30%")
let (merged, news) = CardMatch.merge(moved, into: was.card, filled: [], calendar: calendar)
check(merged.date == at(14) && merged.title == "Stats: Exam (30%)" && merged.place == "Local B-314", "moves the day, adds the weight and keeps the rest")
check(CardFill.summary(news) == "AI changed date (was Jan 12), title (was Stats: Exam)", "says what is different")
moved.date = nil; moved.title = "Stats"
check(CardMatch.merge(moved, into: was.card, filled: [], calendar: calendar).1.isEmpty, "changes nothing without news")

print("Dates that don't fit")
let term = [5, 12, 19, 26].map { CardClue.event("Stats", start: at($0, 9, 30), end: at($0, 12), allDay: false, place: nil, calendar: calendar) }
let regular = CardMatch.classTitle(CardFill.Answer(card: 1, class_line: 1), clues: term)
check(regular == "Stats" && CardMatch.classTitle(CardFill.Answer(card: 1, class_line: 1), clues: clues) == nil, "a class comes back every week")
var test = CardDraft(title: "Stats: Exam", list: .evaluations, kind: .exam, date: at(13))
check(CardMatch.doubt(test, classTitle: regular, clues: term, calendar: calendar) == "No Stats that day. It's usually on Tuesday", "doubts a day without class")
test.date = at(12, 14)
check(CardMatch.doubt(test, classTitle: regular, clues: term, calendar: calendar) == nil, "trusts a day with class")
test.date = at(13); test.kind = .handIn
check(CardMatch.doubt(test, classTitle: regular, clues: term, calendar: calendar) == nil, "work can be handed in any day")

print("Pictures and emails")
let shot = CardFill.Answer(card: 0, list: .evaluations, kind: .exam, title: "Stats: Quiz", date: "2027-01-19", date_source: 0, place: "B-200", place_source: 0, words: "Quiz le 19 janvier au B-200")
let found = CardFill.pictured([full, shot], clues: clues, now: now, calendar: calendar)
check(found.count == 1 && found[0].card.title == "Stats: Quiz" && found[0].card.list == .evaluations && found[0].card.date == at(19) && found[0].card.place == "B-200", "makes a card from a picture")
check(CardFill.summary(found[0].filled) == "AI added date and room from the picture" && found[0].seen, "says it came from the picture")
check(CardFill.pictured([CardFill.Answer(card: 0)], clues: clues, now: now, calendar: calendar).isEmpty, "no title, no card")
let sent = String(data: CardFill.message("hello", [Data([1, 2, 3])]), encoding: .utf8)!
let parsed = (try? JSONSerialization.jsonObject(with: Data(sent.utf8))) as? [String: Any]
check(((parsed?["message"] as? [String: Any])?["content"] as? [Any])?.count == 2 && sent.filter { $0 == "\n" }.count == 1 && CardFill.message("hello", []) == Data("hello".utf8), "sends a picture as one line")
check(CardFill.arguments(mail: false, pictures: true).contains("--input-format") && !CardFill.arguments(mail: false).contains("--input-format"), "asks for the picture format only with pictures")
let printed = #"{"type":"system","subtype":"init"}"# + "\n" + #"{"type":"result","is_error":false,"structured_output":{"cards":[{"card":0,"title":"Quiz"}]}}"# + "\n"
check(CardFill.read(Data(printed.utf8))?.first?.title == "Quiz", "finds the answer among the lines")
var withMailID = mailed; withMailID.mail_id = "18c2f0a1b2c3d4e5"
let (roomy, from) = CardFill.apply(withMailID, to: bare, clues: clues, now: now, calendar: calendar)
let linked = CardFill.finish(withMailID, roomy, from, clues: clues)
check(linked.mail == "https://mail.google.com/mail/u/0/#all/18c2f0a1b2c3d4e5", "links the email")
check(CardFill.mailLink("https://bad.example") == nil && CardFill.finish(withMailID, bare, [], clues: clues).mail == nil, "no link without a real ID, or when the email wasn't used")
let desc = CardFill.withLink("Bring a calculator", linked.mail)
check(desc.hasSuffix("18c2f0a1b2c3d4e5") && CardFill.withLink(desc, linked.mail) == desc && CardCheck.place(CardFill.withLink("", linked.mail)).0 == nil, "adds the link once, and doesn't take it for a room")

print("Asking")
Task {
    let script = FileManager.default.temporaryDirectory.appendingPathComponent("stand-in-\(ProcessInfo.processInfo.processIdentifier)")
    func stand(_ body: String) { try? ("#!/bin/sh\n" + body).write(to: script, atomically: true, encoding: .utf8); try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path) }
    stand(#"grep -q "exam stats" || exit 3; echo '{"is_error":false,"structured_output":{"cards":[{"card":1,"date":"2027-01-12","date_source":1,"time":null,"time_source":null,"place":null,"place_source":null}]}}'"#)
    let answer = await CardFill.ask(q, program: script.path)
    check(answer?.answers.first?.date == "2027-01-12" && answer?.answers.first?.place == nil, "reads the answer")
    check(answer?.sawMail == false, "notices that Gmail wasn't there")
    stand(#"cat > /dev/null; echo '{"type":"system","subtype":"init","tools":["mcp__claude_ai_Gmail__search_threads"]}'; echo '{"type":"result","is_error":false,"structured_output":{"cards":[]}}'"#)
    let seen = await CardFill.ask(q, program: script.path, mail: true)
    check(seen?.sawMail == true, "and when it was")
    stand(#"cat > /dev/null; echo '{"is_error":true,"result":"Not logged in"}'"#)
    let refused = await CardFill.ask(q, program: script.path)
    check(refused == nil, "no answer when Claude isn't signed in")
    stand("exec sleep 20")
    let start = Date()
    let slow = await CardFill.ask(q, program: script.path, seconds: 1)
    check(slow == nil && Date().timeIntervalSince(start) < 10, "stops waiting")
    let none = await CardFill.ask(q, program: "/nowhere/claude")
    check(none == nil && CardFill.program(home: "/nowhere", exists: { _ in false }) == nil, "says so when Claude Code isn't there")
    try? FileManager.default.removeItem(at: script)
    print(failures == 0 ? "Card fill: all passed" : "Card fill: \(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
dispatchMain()
