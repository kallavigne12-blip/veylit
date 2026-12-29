// Where your Claude plan goes: the dots on the locked screen, and the Claude Usage page in Settings.
//
// Claude only tells how much of the week is used, as one number. What each automation used comes from this Mac:
// Veylit writes down the size of its own questions, and Claude Code keeps the size of each answer in its logs.
// Only sizes, times, models and folders are read. The rest of the week went to chats and to work in the cloud.

import Foundation

/// One question that Veylit asked Claude. Nothing of the question or the answer is kept.
struct UsageRun: Codable, Equatable {
    enum Kind: String, Codable { case mail, cards }
    var time: Date, kind: Kind, model: String, cost: Double, ok: Bool
}

enum UsageLog {
    /// Nil in tests, and then nothing is written down.
    nonisolated(unsafe) static var file: URL?
    private static let queue = DispatchQueue(label: "veylit.usage")

    /// Reads the size of an answer that Claude Code printed. A question without an answer counts as a run too.
    static func run(_ kind: UsageRun.Kind, _ data: Data, finished: Bool, now: Date = Date()) -> UsageRun {
        struct End: Decodable { var type: String?; var is_error: Bool?; var total_cost_usd: Double?; var modelUsage: [String: Cost]? }
        struct Cost: Decodable { var costUSD: Double? }
        let lines = [data] + data.split(separator: UInt8(ascii: "\n")).reversed()
        let end = lines.lazy.compactMap { try? JSONDecoder().decode(End.self, from: $0) }.first { $0.type == "result" || $0.total_cost_usd != nil }
        let model = end?.modelUsage?.max { ($0.value.costUSD ?? 0) < ($1.value.costUSD ?? 0) }?.key ?? ""
        return UsageRun(time: now, kind: kind, model: model, cost: max(0, end?.total_cost_usd ?? 0), ok: finished && end?.is_error == false)
    }

    static func add(_ run: UsageRun) {
        guard let file else { return }
        queue.async {
            guard let line = try? JSONEncoder().encode(run) else { return }
            let files = FileManager.default
            if !files.fileExists(atPath: file.path) {
                try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                files.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            guard let h = try? FileHandle(forWritingTo: file) else { return }
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: line + Data("\n".utf8))
        }
    }

    static func all(since: Date) -> [UsageRun] {
        guard let file else { return [] }
        return queue.sync {
            guard let data = try? Data(contentsOf: file) else { return [] }
            return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(UsageRun.self, from: $0) }.filter { $0.time >= since }
        }
    }
}

/// What `/usage` says about the week. Asking costs nothing.
struct UsageWeek: Codable, Equatable {
    var percent: Double, resets: Date, read: Date
    var start: Date { resets.addingTimeInterval(-7 * 86400) }

    static let arguments = ["-p", "/usage", "--output-format", "json", "--setting-sources", "", "--no-session-persistence"]

    /// Nil when it says anything else than expected, so a wrong number never shows.
    static func parse(_ data: Data, now: Date) -> UsageWeek? {
        struct Answer: Decodable { var is_error: Bool?; var result: String? }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), a.is_error == false, let text = a.result else { return nil }
        guard let line = text.split(separator: "\n").first(where: { $0.contains("Current week (all models)") }).map(String.init),
              let used = groups(#"(\d+(?:\.\d+)?)% used"#, line)?[0], let percent = Double(used), (0...100).contains(percent),
              let words = groups(#"resets (.+)$"#, line)?[0], let resets = date(words, now: now) else { return nil }
        guard resets > now, resets.timeIntervalSince(now) <= 7 * 86400 + 3600 else { return nil }
        return UsageWeek(percent: percent, resets: resets, read: now)
    }

    /// "Jan 4, 2027 at 3pm (America/Toronto)", "Jan 4 at 2:50pm" or "3pm".
    static func date(_ words: String, now: Date) -> Date? {
        guard let g = groups(#"^(?:([A-Z][a-z]{2})[a-z]* (\d{1,2})(?:, (\d{4}))?(?: at|,) )?(\d{1,2})(?::(\d{2}))? ?([ap]m)(?: \(([A-Za-z_/+\-0-9]+)\))?"#, words) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        if !g[6].isEmpty { guard let zone = TimeZone(identifier: g[6]) else { return nil }; cal.timeZone = zone }
        guard let h = Int(g[3]), (1...12).contains(h) else { return nil }
        var parts = DateComponents()
        parts.hour = h % 12 + (g[5] == "pm" ? 12 : 0); parts.minute = Int(g[4]) ?? 0
        guard !g[0].isEmpty else { return cal.nextDate(after: now, matching: parts, matchingPolicy: .nextTime) }
        guard let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].firstIndex(of: g[0]) else { return nil }
        parts.month = month + 1; parts.day = Int(g[1])
        if let year = Int(g[2]) { parts.year = year; return cal.date(from: parts) }
        return cal.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
    }

    private static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: pattern), let m = r.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}

/// Something that used Claude at one moment. The cost only compares one use with another.
struct UsageEntry: Equatable { var key: String, time: Date, cost: Double, run: String, ok = true }

/// One line of dots.
struct UsageRow: Equatable, Identifiable {
    var key: String
    /// In percent of the week's limit.
    var share: Double
    /// What it takes by this point of an ordinary week. Nil until there is enough to compare with.
    var usual: Double?
    var runs = 0, failed = 0
    var id: String { key }

    static let mail = "mail", cards = "cards", rest = "rest", cowork = "cowork", other = "other"

    var name: String {
        switch key {
        case Self.mail: return "Needs You"
        case Self.cards: return "Trello cards"
        case Self.rest: return "Chats and cloud"
        case Self.cowork: return "Cowork"
        case Self.other: return "Other projects"
        default:
            let last = (key as NSString).lastPathComponent.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            return last.prefix(1).uppercased() + last.dropFirst()
        }
    }

    /// Well above its ordinary share, and by enough to matter.
    var isOver: Bool { usual.map { share > $0 * 1.5 && share - $0 >= 2 } ?? false }
    var times: Double? { isOver ? usual.flatMap { $0 >= 0.3 ? share / $0 : nil } : nil }

    static let places = 20

    /// Splits twenty dots between the rows, by what each one took of the part already used. Together they are always twenty,
    /// and even a small use gets one. The dots in `over` are above the ordinary share.
    static func dots(_ rows: [UsageRow]) -> [(full: Int, over: Int)] {
        let used = rows.reduce(0) { $0 + $1.share }
        guard used >= 0.25 else { return rows.map { _ in (0, 0) } }
        let exact = rows.map { $0.share / used * Double(places) }
        var all = zip(rows, exact).map { $0.share >= 0.25 ? max(1, Int($1)) : 0 }
        while all.reduce(0, +) < places {
            guard let i = all.indices.filter({ all[$0] > 0 }).max(by: { exact[$0] - Double(all[$0]) < exact[$1] - Double(all[$1]) }) else { break }
            all[i] += 1
        }
        while all.reduce(0, +) > places, let i = all.indices.max(by: { all[$0] < all[$1] }), all[i] > 1 { all[i] -= 1 }
        return zip(rows, all).map { row, n in
            guard row.isOver, n > 0, let usual = row.usual else { return (n, 0) }
            let full = min(n - 1, Int((usual / used * Double(places)).rounded()))
            return (full, n - full)
        }
    }
}

enum UsageMath {
    /// What a token costs, compared with the others: input, output, and reading the cache, per million.
    static func price(_ model: String) -> (input: Double, output: Double, read: Double) {
        if model.contains("haiku") { return (0.1, 0.5, 0.01) }
        if model.contains("sonnet") { return (2, 10, 0.1) }
        if model.contains("fable") || model.contains("mythos") { return (8, 40, 0.2) }
        return (4, 20, 0.2)
    }

    struct Sample: Codable, Equatable { var resets: Date, percent: Double, local: Double }

    /// How much cost is one percent of the week. Chats and cloud work move the percentage without any cost here,
    /// so the highest rate seen is the closest one.
    static func rate(_ samples: [Sample]) -> Double? {
        var best: Double?
        for (i, a) in samples.enumerated() {
            for b in samples[(i + 1)...] where abs(a.resets.timeIntervalSince(b.resets)) < 7200 && b.percent - a.percent >= 4 && b.local > a.local {
                best = max(best ?? 0, (b.local - a.local) / (b.percent - a.percent))
            }
        }
        return best
    }

    /// Splits the used part of the week. Everything together is always what Claude says.
    static func rows(_ entries: [UsageEntry], week: UsageWeek, rate: Double?, now: Date) -> [UsageRow] {
        let these = Dictionary(grouping: entries.filter { $0.time >= week.start && $0.time <= now }, by: \.key)
        let before = Dictionary(grouping: entries.filter { $0.time < week.start }, by: \.key)
        let total = these.values.joined().reduce(0) { $0 + $1.cost }
        let per = max(rate ?? 0, week.percent > 0 ? total / week.percent : 0)
        let days = max(1, now.timeIntervalSince(week.start) / 86400)
        var rows: [UsageRow] = Set(these.keys).union([UsageRow.mail, UsageRow.cards]).map { key in
            let mine = these[key] ?? [], cost = mine.reduce(0) { $0 + $1.cost }
            var usual: Double?
            if per > 0, let old = before[key], let first = old.map(\.time).min(), week.start.timeIntervalSince(first) >= 3 * 86400 {
                usual = old.reduce(0) { $0 + $1.cost } / (week.start.timeIntervalSince(first) / 86400) * days / per
            }
            return UsageRow(key: key, share: per > 0 ? cost / per : 0, usual: usual, runs: Set(mine.map(\.run)).count, failed: Set(mine.filter { !$0.ok }.map(\.run)).count)
        }
        rows.append(UsageRow(key: UsageRow.rest, share: max(0, week.percent - rows.reduce(0) { $0 + $1.share })))
        return rows
    }

    /// The same place for each one, every day: whoever knows the order can read the dots. New ones go to the bottom.
    static func order(_ rows: [UsageRow], saved: [String], room: Int = 6) -> (rows: [UsageRow], saved: [String]) {
        let fixed = [UsageRow.rest, UsageRow.mail, UsageRow.cards]
        let new = rows.filter { !saved.contains($0.key) && !fixed.contains($0.key) && $0.share >= 1 }.sorted { ($0.share, $1.key) > ($1.share, $0.key) }.map(\.key)
        var keys = saved
        if keys.isEmpty { keys = Array(new.prefix(1)) + [UsageRow.rest] + new.dropFirst().prefix(1) + [UsageRow.mail, UsageRow.cards] }
        keys += fixed.filter { !keys.contains($0) }
        for key in new where !keys.contains(key) {
            if keys.count >= room {
                // A project without any use this week gives its place away.
                guard let i = keys.firstIndex(where: { k in !fixed.contains(k) && (rows.first { $0.key == k }?.share ?? 0) < 0.25 }) else { continue }
                keys.remove(at: i)
            }
            keys.append(key)
        }
        var shown = keys.map { key in rows.first { $0.key == key } ?? UsageRow(key: key, share: 0) }
        let left = rows.filter { !keys.contains($0.key) }
        let share = left.reduce(0) { $0 + $1.share }
        if share >= 0.25 { shown.append(UsageRow(key: UsageRow.other, share: share, runs: left.reduce(0) { $0 + $1.runs })) }
        return (shown, keys)
    }
}

/// Reads the sizes in Claude Code's own logs, and only what is new since the last time.
final class UsageScan {
    private struct Line: Decodable {
        struct Message: Decodable { var id: String?; var model: String?; var usage: Use? }
        struct Use: Decodable {
            struct Made: Decodable { var ephemeral_5m_input_tokens: Int?; var ephemeral_1h_input_tokens: Int? }
            var input_tokens: Int?, output_tokens: Int?, cache_read_input_tokens: Int?, cache_creation_input_tokens: Int?
            var cache_creation: Made?
        }
        var type: String?, timestamp: String?, cwd: String?, sessionId: String?, message: Message?
    }
    private struct Found { var time: Date, cost: Double, folder: String, session: String, cowork: Bool }
    private var read: [String: UInt64] = [:]
    /// By message, because Claude Code writes one message several times.
    private var found: [String: Found] = [:]
    private let home: String
    private let stamp: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()

    init(home: String = NSHomeDirectory()) { self.home = home }

    func entries(since: Date) -> [UsageEntry] {
        for file in logs(home + "/.claude/projects", since: since) { take(file, cowork: false) }
        for folder in coworkFolders() { for file in logs(folder, since: since) { take(file, cowork: true) } }
        found = found.filter { $0.value.time >= since }
        let code = found.values.filter { !$0.cowork }
        let project = Self.projects(Set(code.map(\.folder)))
        // One conversation can move between folders. It belongs to the project where it worked the most.
        var names: [String: String] = [:]
        for (session, all) in Dictionary(grouping: code, by: \.session) {
            var sums: [String: Double] = [:]
            for f in all { sums[project[f.folder]?.key ?? f.folder, default: 0] += f.cost }
            let inside = sums.filter { s in !project.values.contains { $0.key == s.key && $0.shared } }
            names[session] = (inside.isEmpty ? sums : inside).max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        }
        return found.values.map { UsageEntry(key: $0.cowork ? UsageRow.cowork : names[$0.session] ?? $0.folder, time: $0.time, cost: $0.cost, run: $0.session) }
    }

    /// The project of each folder. A folder that holds several projects is shared, and its subfolders are the projects.
    static func projects(_ folders: Set<String>) -> [String: (key: String, shared: Bool)] {
        var out: [String: (key: String, shared: Bool)] = [:]
        for root in folders where !folders.contains(where: { root.hasPrefix($0 + "/") }) {
            let inside = folders.filter { $0.hasPrefix(root + "/") }
            func child(_ f: String) -> String { root + "/" + (f.dropFirst(root.count + 1).split(separator: "/").first.map(String.init) ?? "") }
            let shared = Set(inside.map(child)).count > 1
            out[root] = (root, shared)
            for f in inside { out[f] = (shared ? child(f) : root, false) }
        }
        return out
    }

    private func logs(_ folder: String, since: Date) -> [String] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let all = FileManager.default.enumerator(at: URL(fileURLWithPath: folder, isDirectory: true), includingPropertiesForKeys: keys) else { return [] }
        return all.compactMap { $0 as? URL }.filter {
            guard $0.pathExtension == "jsonl", let v = try? $0.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { return false }
            return (v.contentModificationDate ?? .distantPast) >= since
        }.map(\.path)
    }

    /// Cowork keeps the same logs, three folders down.
    private func coworkFolders() -> [String] {
        var level = [home + "/Library/Application Support/Claude/local-agent-mode-sessions"]
        for _ in 0..<3 { level = level.flatMap { p in ((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []).filter { !$0.hasPrefix(".") }.map { p + "/" + $0 } } }
        return level.map { $0 + "/.claude/projects" }.filter { FileManager.default.fileExists(atPath: $0) }
    }

    private func take(_ path: String, cowork: Bool) {
        guard let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        guard let size = try? h.seekToEnd() else { return }
        var at = read[path] ?? 0
        if at > size { at = 0 }
        guard at < size, (try? h.seek(toOffset: at)) != nil else { return }
        var rest = Data()
        while let more = try? h.read(upToCount: 1 << 22), !more.isEmpty {
            rest.append(more)
            // The last line may still be half written. It waits for the next time.
            guard let end = rest.lastIndex(of: UInt8(ascii: "\n")) else { continue }
            for line in rest[..<end].split(separator: UInt8(ascii: "\n")) { note(line, cowork: cowork) }
            at += UInt64(end - rest.startIndex + 1)
            rest = Data(rest[(end + 1)...])
        }
        read[path] = at
    }

    private func note(_ line: Data, cowork: Bool) {
        guard line.range(of: Data("\"usage\"".utf8)) != nil, let l = try? JSONDecoder().decode(Line.self, from: line), l.type == "assistant",
              let id = l.message?.id, let use = l.message?.usage, let time = l.timestamp.flatMap(stamp.date) else { return }
        let p = UsageMath.price(l.message?.model ?? "")
        let long = use.cache_creation?.ephemeral_1h_input_tokens ?? 0
        let short = use.cache_creation == nil ? use.cache_creation_input_tokens ?? 0 : use.cache_creation?.ephemeral_5m_input_tokens ?? 0
        let input = (Double(use.input_tokens ?? 0) + Double(short) * 1.25 + Double(long) * 2) * p.input
        let cost = (input + Double(use.output_tokens ?? 0) * p.output + Double(use.cache_read_input_tokens ?? 0) * p.read) / 1_000_000
        guard cost > 0, cost >= found[id]?.cost ?? 0 else { return }
        let folder = (l.cwd ?? "").split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "/")
        found[id] = Found(time: time, cost: cost, folder: "/" + folder, session: l.sessionId ?? id, cowork: cowork)
    }
}
