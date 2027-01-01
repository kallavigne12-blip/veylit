// Text messages that wait for an answer: who counts, what Claude gets to see, and how the words are read.
import Foundation
#if canImport(SQLite3)
import SQLite3
#endif

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }
let now = Date(timeIntervalSince1970: 1_800_000_000)
func line(_ words: String, mine: Bool = false, hours: Double = 1, who: String = "Alex") -> TextLine { TextLine(mine: mine, who: mine ? "" : who, words: words, date: now.addingTimeInterval(-hours * 3600), id: "\(words)-\(hours)") }
func chat(_ id: String, _ lines: [TextLine], known: Bool = true, group: Bool = false) -> TextChat { TextChat(id: id, name: "Alex", group: group, known: known, lines: lines) }

let friend = chat("+15145550123", [line("hey", mine: true, hours: 5), line("You coming tonight?")])
func waits(_ c: TextChat) -> Bool { !TextCheck.waiting([c], now: now).isEmpty }
check(waits(friend), "a friend's question")
check(!waits(chat("+15145550123", [line("You coming?", hours: 2), line("yes", mine: true)])), "not once you answered")
check(!waits(chat("+15145550123", [line("You coming?", hours: 200)])), "not after a week")
check(!waits(chat("+15145550199", [line("Win a phone?")], known: false)), "not from a stranger")
check(!waits(chat("72345", [line("STOP to end", mine: true, hours: 3), line("Your code is 123456")])) && !waits(chat("BANK", [line("Is this you?")])), "not from a short code")
check(waits(chat("g", [line("me", mine: true, hours: 4), line("who comes?")], group: true)) && !waits(chat("g", [line("who comes?")], group: true)), "a group you write in")

check(TextCheck.skipped([friend, chat("+15145550199", [line("Hi there")], known: false), chat("72345", [line("STOP")], known: false), chat("g", [line("who?")], group: true)], now: now).map(\.why.first) == ["N", "A"], "says who it doesn't look at, without the shops")

check(TextCheck.asks(friend) && !TextCheck.asks(chat("1", [line("Ok merci!")])) && !TextCheck.asks(chat("1", [line("👍")])), "leaves out the end of a chat")
check(TextCheck.asks(chat("1", [line("Can you call me?", hours: 2), line("thanks")])), "a question before the thanks still waits")
check(!TextCheck.asks(chat("g", [line("I'm bringing chips")], group: true)), "a group only with a question")

func verdict(_ n: Int, fixed: Bool = false, needs: Bool = false) -> TextVerdict { TextVerdict(key: "k\(n)", from: "Alex", words: "bring the charger", needs: needs, why: "Only shares a plan", time: now, fixed: fixed) }
let many = TextVerdict.add((1..<200).map { verdict($0) }, to: [verdict(0, fixed: true)])
check(many.count == 151 && many[0].fixed && TextVerdict.add([verdict(5, fixed: true, needs: true)], to: [verdict(5)]) == [verdict(5, fixed: true, needs: true)], "keeps the lessons, and your word is the last")
check(TextCheck.question([friend], lessons: [verdict(1, fixed: true, needs: true)], now: now).contains("- \"bring the charger\" -> needs a response, although you said \"Only shares a plan\""), "Claude sees what you corrected")
check(TextCheck.since(chat("1", [line("old"), line("me", mine: true), line("Your code is 123456"), line("say \"hi\"")])) == "Your code is ••• / say 'hi'", "a lesson has no codes")

let question = TextCheck.question([friend, chat("2", [line("Your code is 123 456, see you at 8")])], now: now)
check(question.contains("Conversation 1, with Alex") && question.contains("Me: hey") && question.contains("Them: You coming tonight?"), "the question")
check(!question.contains("123 456") && question.contains("•••") && !question.contains("5145550123"), "without codes and numbers")
check(TextCheck.question([chat("1", (0..<30).map { line("m\($0)", hours: Double(40 - $0)) })], now: now).components(separatedBy: "Them:").count == 11, "only the last ten")
let arguments = TextCheck.arguments(model: "sonnet")
check(arguments[arguments.firstIndex(of: "--tools")! + 1] == "" && arguments.contains("--strict-mcp-config") && !arguments.contains("--allowedTools"), "Claude gets no tools")
check((try? JSONSerialization.jsonObject(with: Data(TextCheck.schema.utf8))) != nil, "the answer's shape is valid JSON")

func answer(_ s: String) -> TextCheck.Verdict? { TextCheck.read(Data(#"{"type":"result","is_error":false,"structured_output":{"texts":[\#(s)]}}"#.utf8), [friend], now: now) }
let one = #"{"chat":1,"needs":true,"why":"Asks if you come tonight","draft":"[yes / no]"}"#
let verdict = answer([one, one, #"{"chat":2,"needs":true,"why":"x","draft":"y"}"#, #"{"chat":0,"needs":true,"why":"x","draft":"y"}"#].joined(separator: ","))
let got = verdict?.needs
check(got?.count == 1 && verdict?.left.isEmpty == true && got?[0].from == "Alex" && got?[0].subject == "1 h ago" && got?[0].isText == true, "each conversation once, and no made-up one")
let out = answer(#"{"chat":1,"needs":false,"why":"Only says thanks","draft":""}"#)
check(out?.needs.isEmpty == true && out?.left.first?.why == "Only says thanks" && out?.left.first?.from == "Alex", "says why one was left out")
check(got?[0].link?.absoluteString == "sms:+15145550123" && TextCheck.link("")?.absoluteString == "sms:", "opens the conversation")
check(TextCheck.link("a&body=x?")?.absoluteString.contains("&") == false, "nothing sneaks into the link")
check(TextCheck.read(Data("{}".utf8), [friend], now: now) == nil && answer("") == TextCheck.Verdict(needs: [], left: []), "no answer isn't the same as nobody")
check(TextCheck.mail(friend, now: now).key != TextCheck.mail(chat("+15145550123", friend.lines + [line("??", hours: 0.5)]), now: now).key, "a new message brings it back")
let old = try! JSONDecoder().decode(BrainState.Mail.self, from: Data(#"{"id":"18c2f0a1b2c3d4e5","latest":"1","from":"","subject":"","why":"","draft":""}"#.utf8))
check(!old.isText && old.link != nil, "saved emails still open")

func note(_ title: String, _ under: String, _ body: String, id: String = "x", app: String = "com.google.Chrome", ago: Double = 60) -> MessengerNote? {
    let req: [String: Any] = ["titl": title, "subt": under, "body": body, "iden": id]
    let data = try! PropertyListSerialization.data(fromPropertyList: ["app": app, "req": req] as [String: Any], format: .binary, options: 0)
    return Messenger.read(data, app: app, date: now.addingTimeInterval(-ago))
}
check(note("Lea Martin", "www.facebook.com", "Are you there?")?.words == "Are you there?", "a Messenger notification")
check(note("Lea Martin", "", "Hi", id: "p#https://www.facebook.com/#0abc") != nil && note("Lea", "", "Hi", app: "com.facebook.Messenger") != nil, "the site can be in the ID, and Messenger speaks for itself")
check(note("Shop", "notfacebook.com", "Sale") == nil && note("Shop", "facebook.com.example.org", "Sale") == nil && note("News", "example.com", "See Facebook today") == nil, "no other website")
check(note("Facebook", "facebook.com", "You have memories") == nil && Messenger.read(Data("no".utf8), app: "com.google.Chrome", date: now) == nil, "nor what isn't a message")
let first = note("Lea", "facebook.com", "one", ago: 600)!, second = note("Lea", "facebook.com", "two", ago: 60)!, other = note("Max", "facebook.com", "hey", ago: 300)!
for (title, body) in [("Birthdays", "Lea Martin and 2 others have birthdays today"), ("Lea Martin", "It's Lea Martin's birthday today"), ("Lea Martin", "Lea Martin fête son anniversaire aujourd’hui."), ("Today", "It's Lea Martin's birthday today. Wish her well!"),
                      ("C’est l’anniversaire de Lea Martin", "Souhaitez-lui un joyeux anniversaire"), ("Lea Martin", "C'est l'anniversaire de Lea aujourd'hui"), ("Facebook notification", "Aujourd'hui, c'est l'anniversaire de Lea Martin. Envoyez-lui vos vœux!"), ("Reminder", "Wish Lea Martin a happy birthday"),
                      ("Notification", "It's Lea Martin's birthday today"), ("Notification", "Lea Martin, Max Roy and 2 others have birthdays today."), ("Notification", "C'est l'anniversaire de Léa Martin aujourd'hui"),
                      ("Notification", "Léa Martin et 2 autres personnes fêtent leur anniversaire aujourd'hui."), ("Lea Martin", "Souhaitez un bon anniversaire à Léa Martin"), ("Lea Martin", "Today is her birthday"), ("It's Lea Martin's birthday today", "Wish her well!")] {
    check(note(title, "facebook.com", body) == nil, "no birthday notices: \(title), \(body)")
}
for (title, body) in [("Alex Roy", "It's Lea's birthday tonight, are you coming?"), ("Alex Roy", "C'est l'anniversaire de Lea demain, tu viens?"), ("Alex Roy", "It's Lea's birthday friday. Let me know if you come"), ("Alex Roy", "Happy birthday!!"), ("Lea Martin", "Joyeux anniversaire!"), ("Alex Roy", "can you help me celebrate her birthday?"), ("Fête Lea", "on amène quoi?"), ("Fête Lea", "Lea fête son anniversaire samedi, vous venez?"), ("Lea & Max", "C'est l'anniversaire de Lea samedi, tu viens?"), ("Lea's party", "It's Lea's birthday tonight, are you coming?"),
                      ("Lea Martin", "Lea Roy is celebrating her birthday friday, want to come?"), ("Birthday", "who brings the cake?"), ("Wish list birthday", "can you pay me back?"), ("Lea Martin", "my birthday is saturday, you in?")] {
    check(note(title, "facebook.com", body) != nil, "a friend who writes about a birthday still shows: \(body)")
}
check(Messenger.merge([first, other], into: [second], now: now).map(\.words) == ["two", "hey"] && Messenger.merge([], into: [first], now: now.addingTimeInterval(3 * 86400)).isEmpty, "the newest of each person, for two days")
check(Messenger.mail(first, now: now).key != Messenger.mail(second, now: now).key && Messenger.mail(first, now: now).link == Messenger.home, "a new one comes back after you cleared it")

check(TextCheck.bare("+1 (514) 555-0123") == TextCheck.bare("5145550123") && TextCheck.bare("A@B.com") == "a@b.com", "the same number")
func archive(_ s: String) -> Data {
    let u = Array(s.utf8), size: [UInt8] = u.count < 0x80 ? [UInt8(u.count)] : [0x81, UInt8(u.count & 255), UInt8(u.count >> 8)]
    var d = Data([4, 11]); d += Data("streamtyped".utf8); d += Data([0x84, 1]); d += Data("NSString".utf8)
    d += Data([1, 0x94, 0x84, 1, 0x2b]); d += Data(size); d += Data(u); d += Data([0x86, 0x84])
    return d
}
check(TextCheck.words(archive("Ça va? 🙂")) == "Ça va? 🙂" && TextCheck.words(archive(String(repeating: "é", count: 200)))?.count == 200, "words in an archive")
check(TextCheck.words(archive("hello").dropLast(5)) == nil && TextCheck.words(Data("NSString".utf8)) == nil && TextCheck.words(Data()) == nil, "a broken one is left out")

#if canImport(SQLite3)
// A made-up copy of the file that Messages keeps.
let file = FileManager.default.temporaryDirectory.appendingPathComponent("texts-\(UUID().uuidString).db").path
var db: OpaquePointer?
check(sqlite3_open(file, &db) == SQLITE_OK, "a test file")
func at(_ hours: Double) -> Int64 { Int64((now.timeIntervalSinceReferenceDate - hours * 3600) * 1e9) }
let hex = archive("Archived words?").map { String(format: "%02x", $0) }.joined()
check(sqlite3_exec(db, """
    CREATE TABLE chat(guid TEXT, style INTEGER, chat_identifier TEXT, display_name TEXT); CREATE TABLE handle(id TEXT);
    CREATE TABLE message(guid TEXT, text TEXT, attributedBody BLOB, is_from_me INTEGER, date INTEGER, handle_id INTEGER, associated_message_type INTEGER, item_type INTEGER);
    CREATE TABLE chat_message_join(chat_id INTEGER, message_id INTEGER);
    INSERT INTO chat VALUES('i', 45, '+15145550123', ''), ('s', 45, '5145550123', ''), ('g', 43, 'chat99', 'Trip'); INSERT INTO handle VALUES('+15145550123');
    INSERT INTO message VALUES('a','hey',NULL,1,\(at(9)),0,0,0), ('b',NULL,x'\(hex)',0,\(at(8)),1,0,0), ('c','Liked',NULL,0,\(at(7)),1,2001,0), ('d','old',NULL,0,\(at(500)),1,0,0),
      ('e','who comes?',NULL,0,\(at(3)),1,0,0), ('f','Liked',NULL,1,\(at(2)),0,2001,0), ('h',NULL,NULL,0,\(at(1)),1,0,1);
    INSERT INTO chat_message_join VALUES(1,1),(2,2),(1,3),(1,4),(3,5),(3,6),(3,7);
    """, nil, nil, nil) == SQLITE_OK, "filled: \(String(cString: sqlite3_errmsg(db)))")
sqlite3_close(db)
let all = try! TextStore.chats(now: now, path: file, names: ["5145550123": "Alex Roy"])
let alex = all.first { !$0.group }!, trip = all.first { $0.group }!
check(all.count == 2 && alex.name == "Alex Roy" && alex.lines.map(\.words) == ["hey", "Archived words?"], "one person, on iMessage and SMS: \(alex.lines.map(\.words))")
check(TextCheck.waiting(all, now: now).map(\.name) == ["Alex Roy"] && trip.name == "Trip" && trip.lines.last?.mine == true, "your own like is an answer")
check((try? TextStore.chats(now: now, path: "/nowhere.db", names: [:])) == nil, "no file")
try? FileManager.default.removeItem(atPath: file)

check(sqlite3_open(file, &db) == SQLITE_OK, "a second test file")
func plist(_ title: String, _ under: String) -> String {
    try! PropertyListSerialization.data(fromPropertyList: ["req": ["titl": title, "subt": under, "body": "Hello", "iden": "i"]], format: .binary, options: 0).map { String(format: "%02x", $0) }.joined()
}
check(sqlite3_exec(db, """
    CREATE TABLE app(app_id INTEGER PRIMARY KEY, identifier VARCHAR); CREATE TABLE record(rec_id INTEGER PRIMARY KEY, app_id INTEGER, data BLOB, delivered_date REAL);
    INSERT INTO app VALUES(1,'com.google.Chrome'),(2,'com.example.bank');
    INSERT INTO record VALUES(1,1,x'\(plist("Lea", "www.facebook.com"))',700000000.5),(2,1,x'\(plist("Shop", "example.com"))',700000001),(3,2,x'\(plist("Bank", "facebook.com"))',700000002);
    """, nil, nil, nil) == SQLITE_OK, "filled")
sqlite3_close(db)
let kept = try! MessengerStore.notes(path: file)
check(kept.map(\.from) == ["Lea"] && kept[0].date == Date(timeIntervalSinceReferenceDate: 700000000.5), "only Facebook, only from Chrome")
try? FileManager.default.removeItem(atPath: file)
#endif
print("TextTests passed")
