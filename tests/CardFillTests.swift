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
check(withMail.last == "mcp__claude_ai_Gmail__search_threads,mcp__claude_ai_Gmail__get_thread,mcp__claude_ai_Gmail__get_message" && withMail.contains("dontAsk"), "in Gmail it can only search and read")

print("The answer")
let full = CardFill.Answer(card: 1, date: "2027-01-12", date_source: 1, time: "09:30", time_source: 1, place: "Local B-314", place_source: 1)
let (done, filled) = CardFill.apply(full, to: bare, clues: clues, now: now, calendar: calendar)
check(done.date == at(12, 9, 30) && done.hasTime && done.place == "Local B-314", "fills the date, time and room")
check(CardFill.summary(filled) == "AI added date, time and room from Stats, Jan 12", "says where they came from")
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

print("Asking")
Task {
    let script = FileManager.default.temporaryDirectory.appendingPathComponent("stand-in-\(ProcessInfo.processInfo.processIdentifier)")
    func stand(_ body: String) { try? ("#!/bin/sh\n" + body).write(to: script, atomically: true, encoding: .utf8); try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path) }
    stand(#"grep -q "exam stats" || exit 3; echo '{"is_error":false,"structured_output":{"cards":[{"card":1,"date":"2027-01-12","date_source":1,"time":null,"time_source":null,"place":null,"place_source":null}]}}'"#)
    let answer = await CardFill.ask(q, program: script.path)
    check(answer?.first?.date == "2027-01-12" && answer?.first?.place == nil, "reads the answer")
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
