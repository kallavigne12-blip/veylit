// Asks Claude for real about made-up conversations, to see if it keeps the right ones. It uses your Claude plan a little.
// Not one of the tests: ONLY=TextAsk ./scripts/test.sh
import Foundation

let now = Date()
func chat(_ id: Int, _ name: String, _ lines: [String], group: Bool = false) -> TextChat {
    TextChat(id: "+1514555010\(id)", name: name, group: group, known: true, lines: lines.enumerated().map { i, l in
        let mine = l.hasPrefix("Me: ")
        return TextLine(mine: mine, who: mine ? "" : name, words: mine ? String(l.dropFirst(4)) : l, date: now.addingTimeInterval(Double(i - lines.count) * 1800), id: "\(id)-\(i)")
    })
}
let cases: [(chat: TextChat, needs: Bool)] = [
    (chat(0, "Alex", ["Me: on se voit samedi", "je serai là à 18h, apporte le chargeur"]), true),
    (chat(1, "Robin", ["hey ça fait longtemps! je suis en ville cette semaine"]), true),
    (chat(2, "Jo", ["Me: here's the file", "perfect thanks!"]), false),
    (chat(3, "Max", ["tu viens au party vendredi?", "ça va être nice"]), true),
    (chat(4, "Charlie", ["Me: good night", "night!"]), false),
    (chat(5, "Kim", ["call me when you can"]), true),
    (chat(6, "Dentist", ["Reminder: your appointment is on January 14 at 10:00. Do not reply to this message."]), false),
    (chat(7, "Ski trip", ["Me: I'm in", "lol same", "I'm bringing chips"], group: true), false),
    (chat(8, "Sasha", ["Me: how was it", "I got the job!!"]), true),
]
Task {
    guard let program = CardFill.program(), let v = await TextCheck.ask(cases.map(\.chat), program: program, model: "sonnet", now: now) else { print("FAIL: Claude didn't answer"); exit(1) }
    var wrong = 0
    for c in cases {
        let id = "text " + c.chat.id, yes = v.needs.first { $0.id == id || ($0.isText && $0.from == c.chat.name) }, no = v.left.first { $0.from == c.chat.name }
        let ok = (yes != nil) == c.needs && (yes != nil || no != nil)
        if !ok { wrong += 1 }
        print("\(ok ? "ok  " : "FAIL") \(c.chat.name): \(yes != nil ? "needs you" : "left out"), \(yes?.why ?? no?.why ?? "no answer")")
    }
    print("TextAsk: \(cases.count - wrong) of \(cases.count) as wanted")
    exit(wrong == 0 ? 0 : 1)
}
dispatchMain()
