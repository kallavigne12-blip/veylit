// Where the Claude plan goes: what /usage says, the sizes in the logs, the split, and the dots.
import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }
let iso = ISO8601DateFormatter()
func at(_ s: String) -> Date { iso.date(from: s)! }
func close(_ a: Double, _ b: Double, _ by: Double = 0.01) -> Bool { abs(a - b) < by }

// The week.
let now = at("2026-12-29T15:00:00Z")
func says(_ line: String, error: Bool = false) -> UsageWeek? {
    let all: [String: Any] = ["type": "result", "is_error": error, "result": "Current session: 28% used · 39m of 5h · resets Dec 29 at 2:50pm (America/Toronto)\n" + line]
    return UsageWeek.parse(try! JSONSerialization.data(withJSONObject: all), now: now)
}
let week = says("Current week (all models): 20% used · day 1 of 7 · resets Jan 4, 2027 at 3pm (America/Toronto)")!
check(week.percent == 20 && week.resets == at("2027-01-04T20:00:00Z") && week.start == at("2026-12-28T20:00:00Z"), "the week")
check(says("Current week (all models): 20% used · resets Jan 4 at 3:30pm (America/Toronto)")?.resets == at("2027-01-04T20:30:00Z"), "without a year")
check(says("Current week (all models): 91% used · resets 12pm (America/Toronto)")?.resets == at("2026-12-29T17:00:00Z"), "the last day")
check(says("Current week (all models): lots · resets soon") == nil && says("Current week (Opus): 20% used · resets Jan 4 at 3pm") == nil, "other words show nothing")
check(says("Current week (all models): 20% used · resets Jan 4, 2027 at 3pm (America/Toronto)", error: true) == nil && UsageWeek.parse(Data("no".utf8), now: now) == nil, "an error shows nothing")
check(says("Current week (all models): 20% used · resets Mar 4, 2027 at 3pm (America/Toronto)") == nil, "a week isn't that long")

// Veylit's own questions.
let end = #"{"type":"result","is_error":false,"result":"PRIVATE","total_cost_usd":0.042,"modelUsage":{"claude-haiku":{"costUSD":0.002},"claude-sonnet":{"costUSD":0.04}}}"#
let one = UsageLog.run(.mail, Data((#"{"type":"system"}"# + "\n" + end + "\n").utf8), finished: true, now: now)
check(one == UsageRun(time: now, kind: .mail, model: "claude-sonnet", cost: 0.042, ok: true), "the size of an answer")
check(UsageLog.run(.cards, Data(end.utf8), finished: true).cost == 0.042, "in one line too")
check(!UsageLog.run(.cards, Data(), finished: false).ok && UsageLog.run(.cards, Data(), finished: false).cost == 0, "no answer is still a run")
let home = FileManager.default.temporaryDirectory.appendingPathComponent("usage-\(UUID().uuidString)").path
UsageLog.add(one)
check(UsageLog.all(since: .distantPast).isEmpty, "nothing is written without a file")
UsageLog.file = URL(fileURLWithPath: home + "/Usage/runs.jsonl")
UsageLog.add(one); UsageLog.add(one)
check(UsageLog.all(since: now.addingTimeInterval(-1)).count == 2 && UsageLog.all(since: now.addingTimeInterval(1)).isEmpty, "written down")
check(!(try! String(contentsOfFile: home + "/Usage/runs.jsonl", encoding: .utf8)).contains("PRIVATE"), "without the answer")

// Claude Code's logs.
func line(_ id: String, _ folder: String, _ session: String, _ output: Int, model: String = "claude-opus-5-6", time: String = "2026-12-29T12:00:00.000Z") -> String {
    #"{"type":"assistant","timestamp":"\#(time)","cwd":"\#(folder)","sessionId":"\#(session)","message":{"id":"\#(id)","model":"\#(model)","content":[{"type":"text","text":"PRIVATE"}],"usage":{"input_tokens":0,"output_tokens":\#(output),"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"# + "\n"
}
func write(_ path: String, _ text: String) {
    let url = URL(fileURLWithPath: home + path)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(text.utf8).write(to: url)
}
let a = "/.claude/projects/a/1.jsonl", half = String(line("m9", "/w/first-app", "s1", 50000).dropLast(30))
let first = line("m1", "/w", "s1", 50000) + line("m2", "/w/first-app", "s1", 50000) + line("m2", "/w/first-app", "s1", 100000) + line("m3", "/w/first-app/tests", "s1", 50000)
write(a, first + #"{"type":"user","message":{"content":"usage"}}"# + "\n" + half)
write("/.claude/projects/b/2.jsonl", line("m2", "/w/first-app", "s1", 100000) + line("m4", "/w /second_app ", "s2", 100000, model: "claude-sonnet-5-6") + line("m5", "/w", "s3", 50000))
write("/Library/Application Support/Claude/local-agent-mode-sessions/x/y/local_z/.claude/projects/p/3.jsonl", line("m6", "/sessions/p", "c1", 50000))
let scan = UsageScan(home: home), since = at("2026-12-01T00:00:00Z")
func sums(_ e: [UsageEntry]) -> [String: Double] { e.reduce(into: [:]) { $0[$1.key, default: 0] += $1.cost } }
var got = sums(scan.entries(since: since))
check(close(got["/w/first-app"] ?? 0, 4) && close(got["/w/second_app"] ?? 0, 1) && close(got["/w"] ?? 0, 1) && close(got["cowork"] ?? 0, 1) && got.count == 4, "each message counts once, in its project: \(got)")
write(a, first + #"{"type":"user","message":{"content":"usage"}}"# + "\n" + line("m9", "/w/first-app", "s1", 50000))
got = sums(scan.entries(since: since))
check(close(got["/w/first-app"] ?? 0, 5), "a half written line waits until it's whole: \(got)")
check(scan.entries(since: at("2026-12-29T13:00:00Z")).isEmpty, "old use is left out")
let long = #"{"type":"assistant","timestamp":"2026-12-29T12:00:00.000Z","cwd":"/q","sessionId":"s","message":{"id":"z","model":"claude-opus-5-6","usage":{"input_tokens":100000,"output_tokens":0,"cache_read_input_tokens":1000000,"cache_creation_input_tokens":100000,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":100000}}}}"# + "\n"
write("/two/.claude/projects/a/1.jsonl", long)
check(close(sums(UsageScan(home: home + "/two").entries(since: since))["/q"] ?? 0, 0.4 + 0.8 + 0.2), "the cache costs less to read and more to write")

// The split.
typealias S = UsageMath.Sample
check(UsageMath.rate([S(resets: week.resets, percent: 10, local: 1), S(resets: week.resets, percent: 12, local: 9)]) == nil, "two percent is too rough")
check(close(UsageMath.rate([S(resets: week.resets, percent: 10, local: 1), S(resets: week.resets, percent: 14, local: 5), S(resets: week.resets, percent: 24, local: 5.5)]) ?? 0, 1), "the closest rate")
check(UsageMath.rate([S(resets: week.resets.addingTimeInterval(-604800), percent: 10, local: 1), S(resets: week.resets, percent: 20, local: 11)]) == nil, "never across two weeks")
func e(_ key: String, _ day: Double, _ cost: Double, _ run: String = UUID().uuidString) -> UsageEntry { UsageEntry(key: key, time: week.start.addingTimeInterval(day * 86400), cost: cost, run: run) }
let later = week.start.addingTimeInterval(2 * 86400), w = UsageWeek(percent: 20, resets: week.resets, read: later)
let use = [e("/w/first-app", 0.5, 4, "s1"), e("/w/first-app", 0.6, 2, "s1"), e("mail", 1, 6), e("mail", 1.5, 0), e("mail", -7, 3.5), e("mail", -2, 3.5), e("cards", 1, 1), e("cards", -1, 1)]
let rows = UsageMath.rows(use, week: w, rate: 1, now: later)
func row(_ k: String) -> UsageRow { rows.first { $0.key == k }! }
check(row("/w/first-app").share == 6 && row("/w/first-app").runs == 1 && row("mail").runs == 2 && row("rest").share == 7, "the split")
check(close(row("mail").usual ?? 0, 2) && row("mail").isOver && close(row("mail").times ?? 0, 3), "three times the usual")
check(row("cards").usual == nil && !row("cards").isOver, "too much only with something to compare")
let tight = UsageMath.rows(use, week: w, rate: 0.1, now: later)
check(close(tight.reduce(0) { $0 + $1.share }, 20) && tight.allSatisfy { $0.share >= 0 }, "never more than Claude says")
check(UsageMath.rows([], week: UsageWeek(percent: 0, resets: week.resets, read: later), rate: nil, now: later).allSatisfy { $0.share == 0 }, "an empty week")

func dots(_ shares: [(Double, Double?)]) -> [[Int]] { UsageRow.dots(shares.map { UsageRow(key: "x", share: $0.0, usual: $0.1) }).map { [$0.full, $0.over] } }
let split = dots([(19, nil), (13, nil), (7, nil), (12, 4), (3, 3)])
check(split == [[7, 0], [5, 0], [3, 0], [1, 3], [1, 0]], "the dots split what is used: \(split)")
check(dots([(97, nil), (0.5, nil), (0.5, nil), (0.5, nil), (0.1, nil)]) == [[17, 0], [1, 0], [1, 0], [1, 0], [0, 0]], "a small use still gets a dot, and together they stay twenty")
check(dots([(1, nil)]) == [[20, 0]] && dots([(0, nil), (0, nil)]) == [[0, 0], [0, 0]] && dots([]).isEmpty, "one, none, nothing")
check(dots([(60, nil), (2.6, 0.1)])[1] == [0, 1], "too much always shows")

// The places.
let begun = UsageMath.order(rows + [UsageRow(key: "/w/b", share: 3)], saved: [])
check(begun.saved == ["/w/first-app", "rest", "/w/b", "mail", "cards"], "the first order: \(begun.saved)")
let next = UsageMath.order([UsageRow(key: "/w/c", share: 9), UsageRow(key: "/w/b", share: 1), UsageRow(key: "/w/d", share: 5), UsageRow(key: "rest", share: 1)], saved: begun.saved)
check(next.saved == ["rest", "/w/b", "mail", "cards", "/w/c", "/w/d"] || next.saved == ["/w/first-app", "rest", "/w/b", "mail", "cards", "/w/c"], "places: \(next.saved)")
check(next.rows.contains { $0.key == "other" } != next.saved.contains("/w/d"), "the others share a row")
check(UsageRow(key: "/w/first-app", share: 1).name == "First app", "a name")

try? FileManager.default.removeItem(atPath: home)
print("UsageTests passed")
