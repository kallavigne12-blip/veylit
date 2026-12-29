// The mails that need an answer and the deadlines on the board, without Gmail or Trello.
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) { print((ok ? "  ok   " : "  FAIL ") + what); if !ok { failures += 1 } }

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Toronto")!
func at(_ d: Int, _ h: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: d, hour: h))! }

print("Deadlines")
let lists = [TrelloClient.List(id: "l1", name: "SCHOOL"), .init(id: "l2", name: "TODAY"), .init(id: "l3", name: "ÉVALUATIONS"), .init(id: "l5", name: "FINI")]
func card(_ id: String, _ list: String, _ due: String?, done: Bool? = nil) -> TrelloClient.Card { .init(id: id, name: id, due: due, url: "https://trello.com/c/" + id, idList: list, dueComplete: done) }
let shown = BrainState.deadlines([
    card("exam", "l3", "2027-01-20T14:00:00.000Z"), card("no date", "l1", nil), card("over", "l1", "2027-01-05T14:00:00.000Z"), card("ticked", "l1", "2027-01-13T14:00:00.000Z", done: true),
    card("finished", "l5", "2027-01-14T14:00:00.000Z"), card("for today", "l2", nil), card("late", "l2", "2027-01-05T14:00:00.000Z"), card("reading", "l1", "2027-01-13T14:00:00.000Z"),
], lists: lists, now: at(12, 15), calendar: calendar)
check(shown.map(\.id) == ["for today", "late", "reading", "exam"], "dated cards, and everything in the Today list, soonest first")
check(shown[0].due == at(12) && shown[1].due == at(12), "the Today list is for today, also without a date")
check(shown.last?.link?.absoluteString == "https://trello.com/c/exam", "each one opens its card")

print("Google Calendar")
check(DaySlot.calendarLink(at(14, 9), now: at(12, 15), calendar: calendar)?.absoluteString == "https://calendar.google.com/calendar/r/day/2027/1/14", "opens the day")
check(DaySlot.calendarLink(at(9), now: at(12, 15), calendar: calendar)?.absoluteString.hasSuffix("/2027/1/12") == true, "or today for something that began before")

print("When to look")
check(MailCheck.isDue(nil, now: at(12, 9), opened: false, calendar: calendar), "the first time")
check(!MailCheck.isDue(at(12, 9), now: at(12, 9).addingTimeInterval(1800), opened: false, calendar: calendar) && MailCheck.isDue(at(12, 9), now: at(12, 10), opened: false, calendar: calendar), "once an hour")
check(!MailCheck.isDue(nil, now: at(12, 3), opened: false, calendar: calendar) && MailCheck.isDue(nil, now: at(12, 3), opened: true, calendar: calendar), "at night only when you open the tab")
check(!MailCheck.isDue(at(12, 9), now: at(12, 9).addingTimeInterval(300), opened: true, calendar: calendar), "opening the tab twice looks once")

print("What Claude may do")
let arguments = MailCheck.arguments()
let allowed = arguments[arguments.firstIndex(of: "--allowedTools")! + 1]
check(allowed.split(separator: ",").count == 3 && !allowed.contains("send") && !allowed.contains("draft"), "search and read only")
check(arguments[arguments.firstIndex(of: "--disallowedTools")! + 1].contains("send_message") && arguments[arguments.firstIndex(of: "--permission-mode")! + 1] == "dontAsk", "and nothing gets sent")
check((try? JSONSerialization.jsonObject(with: Data(MailCheck.schema.utf8))) != nil, "the answer's shape is valid JSON")

print("The answer")
let tools = #"{"type":"system","subtype":"init","tools":["mcp__claude_ai_Gmail__search_threads"]}"#
func reply(_ mails: String) -> String { #"{"type":"result","is_error":false,"structured_output":{"mails":["# + mails + "]}}" }
func mail(_ id: String) -> String { #"{"thread_id":"\#(id)","message_id":"18c2f0a1b2c3d4ff","from":"Sam Rivera","subject":"Thursday","why":"Asks if 2 PM works for you","draft":"Hi Sam,\n\n2 PM works."}"# }
let good = "18c2f0a1b2c3d4e5"
let read = MailCheck.read(Data((tools + "\n" + reply([mail(good), mail(good), mail("../bad")].joined(separator: ",")) + "\n").utf8))
check(read?.count == 1 && read?.first?.link?.absoluteString == "https://mail.google.com/mail/u/0/#all/" + good, "each conversation once, with a link only for a real ID")
check(read?.first?.draft.contains("\n\n") == true, "keeps the lines of the draft")
let again = BrainState.Mail(id: good, latest: "other", from: "", subject: "", why: "", draft: "")
check(read?.first?.key != again.key, "a new message brings a hidden conversation back")

Task {
    let script = FileManager.default.temporaryDirectory.appendingPathComponent("mail-stand-in-\(ProcessInfo.processInfo.processIdentifier)")
    func stand(_ lines: [String]) {
        let body = "#!/bin/sh\ncat > /dev/null\n" + lines.map { "cat <<'END'\n\($0)\nEND\n" }.joined()
        try? body.write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }
    stand([tools, reply(mail(good))])
    if case .mails(let all) = await MailCheck.ask(program: script.path) { check(all.count == 1, "reads the mails") } else { check(false, "reads the mails") }
    stand([reply("")])
    let blind = await MailCheck.ask(program: script.path)
    check(blind == .noGmail, "no Gmail isn't the same as no mail")
    stand([tools, #"{"type":"result","is_error":true,"result":"Not logged in"}"#])
    let refused = await MailCheck.ask(program: script.path)
    check(refused == .noAnswer, "says so when Claude isn't signed in")
    try? FileManager.default.removeItem(at: script)
    print(failures == 0 ? "Mail: all passed" : "Mail: \(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
dispatchMain()
