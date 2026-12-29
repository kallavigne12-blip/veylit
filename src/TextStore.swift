// Reads the last two weeks of the Messages app on this Mac, and the names in Contacts. Both files are opened for reading
// only, and only with the Full Disk Access that you give in System Settings.

import Foundation
import SQLite3

enum TextStore {
    enum Failure: Error { case noAccess, unreadable }

    private static let messages = NSHomeDirectory() + "/Library/Messages/chat.db"
    private static let contacts = NSHomeDirectory() + "/Library/Application Support/AddressBook"

    /// Asking also puts the app in the list in System Settings, so there is a switch to turn on.
    static var allowed: Bool {
        guard let h = FileHandle(forReadingAtPath: messages) else { return false }
        defer { try? h.close() }
        return (try? h.read(upToCount: 16)) != nil
    }

    static func chats(now: Date = Date(), path: String? = nil, names given: [String: String]? = nil) throws -> [TextChat] {
        if path == nil, !allowed { throw Failure.noAccess }
        let names = given ?? people()
        let since = Int64((now.timeIntervalSinceReferenceDate - 14 * 86400) * 1e9)
        var out: [String: TextChat] = [:]
        // The newest first, so a very busy fortnight loses its oldest lines.
        try rows(path ?? messages, """
            SELECT c.guid, c.style, c.chat_identifier, c.display_name, m.guid, m.text, m.attributedBody, m.is_from_me, m.date, h.id, m.associated_message_type, m.item_type
            FROM message m JOIN chat_message_join j ON j.message_id = m.ROWID JOIN chat c ON c.ROWID = j.chat_id LEFT JOIN handle h ON h.ROWID = m.handle_id
            WHERE m.date > \(since) ORDER BY m.date DESC LIMIT 5000
            """) { r in
            let group = r.int(1) == 43, mine = r.int(7) == 1, reaction = r.int(10) >= 2000
            // Somebody joined or left, or liked something. Your own like is an answer.
            guard r.int(11) == 0, mine || !reaction else { return }
            let address = r.text(2) ?? "", id = group ? r.text(0) ?? address : address, key = group ? id : TextCheck.bare(address)
            guard !key.isEmpty else { return }
            let sender = r.text(9).map { names[TextCheck.bare($0)] ?? $0 } ?? ""
            let words = reaction ? "(a reaction)" : (r.text(5).flatMap { $0.isEmpty ? nil : $0 } ?? r.data(6).flatMap(TextCheck.words) ?? "")
                .replacingOccurrences(of: "\u{fffc}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            let line = TextLine(mine: mine, who: sender, words: words.isEmpty ? "(a picture or attachment)" : words,
                                date: Date(timeIntervalSinceReferenceDate: Double(r.int(8)) / 1e9), id: r.text(4) ?? "")
            let name = names[key], title = r.text(3).flatMap { $0.isEmpty ? nil : $0 }
            out[key, default: TextChat(id: id, name: group ? title ?? "Group chat" : name ?? address, group: group, known: name != nil, lines: [])].lines.append(line)
        }
        return out.values.map { var c = $0; c.lines.reverse(); return c }
    }

    /// Names by number and address. Without them, the number shows.
    private static func people() -> [String: String] {
        var out: [String: String] = [:]
        let sources = (try? FileManager.default.contentsOfDirectory(atPath: contacts + "/Sources")) ?? []
        for file in [contacts + "/AddressBook-v22.abcddb"] + sources.map({ contacts + "/Sources/\($0)/AddressBook-v22.abcddb" }) where FileManager.default.fileExists(atPath: file) {
            for (table, column) in [("ZABCDPHONENUMBER", "ZFULLNUMBER"), ("ZABCDEMAILADDRESS", "ZADDRESS")] {
                try? rows(file, "SELECT t.\(column), r.ZFIRSTNAME, r.ZLASTNAME, r.ZORGANIZATION FROM \(table) t JOIN ZABCDRECORD r ON r.Z_PK = t.ZOWNER") { r in
                    guard let handle = r.text(0) else { return }
                    let name = [r.text(1), r.text(2)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                    let shown = name.isEmpty ? r.text(3) ?? "" : name
                    if !shown.isEmpty { out[TextCheck.bare(handle)] = shown }
                }
            }
        }
        return out
    }

    private struct Row {
        let s: OpaquePointer
        func int(_ i: Int32) -> Int64 { sqlite3_column_int64(s, i) }
        func text(_ i: Int32) -> String? { sqlite3_column_text(s, i).map { String(cString: $0) } }
        func data(_ i: Int32) -> Data? { sqlite3_column_blob(s, i).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(s, i))) } }
    }

    private static func rows(_ path: String, _ sql: String, _ each: (Row) -> Void) throws {
        var db: OpaquePointer?, s: OpaquePointer?
        defer { sqlite3_finalize(s); sqlite3_close(db) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else { throw Failure.unreadable }
        sqlite3_busy_timeout(db, 1500)
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw Failure.unreadable }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: each(Row(s: s))
            case SQLITE_DONE: return
            default: throw Failure.unreadable
            }
        }
    }
}
