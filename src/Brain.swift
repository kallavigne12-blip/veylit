// What the Today, Needs You and Ask tabs know.
//
// A helper app writes one file, and this reads it: <Application Support>/<our name>/Brain/state.json.
// The island never talks to Gmail or Google Calendar itself. Until the file exists, the tabs show sample data
// and say so. docs/BRAIN.md describes the file.

import AppKit
import Observation
import SwiftUI

struct BrainState: Codable, Equatable {
    struct Event: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var place: String?
        var join: URL?
    }
    struct Deadline: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var due: Date
    }
    struct Mail: Codable, Equatable, Identifiable {
        var id: String
        var from: String
        var subject: String
        /// One line on what they want.
        var why: String
        var draft: String
        var link: URL?
    }
    var updated: Date
    var events: [Event]
    var deadlines: [Deadline]
    var mails: [Mail]

    static func read(_ data: Data) throws -> BrainState {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(BrainState.self, from: data)
    }

    /// Made-up people and plans, placed around the current time so that the tabs have something to show.
    static func sample(now: Date, calendar: Calendar = .current) -> BrainState {
        let half = 1800.0
        let next = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / half).rounded(.up) * half)
        func at(_ hours: Double) -> Date { next.addingTimeInterval(hours * 3600) }
        func days(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: now) ?? now }
        return BrainState(
            updated: now,
            events: [
                Event(id: "s1", title: "Team stand-up", start: at(0), end: at(0.5), place: "Online", join: URL(string: "https://meet.google.com/")),
                Event(id: "s2", title: "Lunch with Alex", start: at(1.5), end: at(2.5), place: "Café du Coin", join: nil),
                Event(id: "s3", title: "Project review", start: at(3), end: at(4), place: "Room 204", join: nil),
            ],
            deadlines: [
                Deadline(id: "d1", title: "Send the report", due: days(2)),
                Deadline(id: "d2", title: "Scholarship form", due: days(9)),
            ],
            mails: [
                Mail(id: "m1", from: "Sam Rivera", subject: "Thursday's meeting", why: "Asks if 2 PM still works for you",
                     draft: "Hi Sam,\n\n2 PM on Thursday works for me. See you then!", link: nil),
                Mail(id: "m2", from: "Maya Chen", subject: "Budget numbers", why: "Needs your numbers before Friday",
                     draft: "Hi Maya,\n\nI'll send you the final numbers by Thursday evening.", link: nil),
                Mail(id: "m3", from: "Leo Martin", subject: "Quick question", why: "Wants to know who owns the demo",
                     draft: "Hi Leo,\n\nI'm running the demo this time. Happy to walk you through it.", link: nil),
            ])
    }
}

/// One line of the day: something planned, or the free time around it.
enum DaySlot: Equatable, Identifiable {
    case event(BrainState.Event)
    case free(from: Date, to: Date?)

    var id: String {
        switch self {
        case .event(let e): return "event " + e.id
        case .free(let from, _): return "free \(from.timeIntervalSinceReferenceDate)"
        }
    }

    /// A gap shorter than this isn't worth a line.
    static let shortestGap: TimeInterval = 30 * 60

    /// What's left of today, with the free time between.
    static func rest(of events: [BrainState.Event], now: Date, calendar: Calendar = .current) -> [DaySlot] {
        let left = events.filter { calendar.isDate($0.start, inSameDayAs: now) && $0.end > now }.sorted { $0.start < $1.start }
        guard !left.isEmpty else { return [] }
        var out: [DaySlot] = []
        var cursor = now
        for event in left {
            if event.start.timeIntervalSince(cursor) >= shortestGap { out.append(.free(from: cursor, to: event.start)) }
            out.append(.event(event))
            cursor = max(cursor, event.end)
        }
        if calendar.isDate(cursor, inSameDayAs: now) { out.append(.free(from: cursor, to: nil)) }
        return out
    }

    /// Deadlines that are still ahead, or due today, soonest first.
    static func ahead(_ deadlines: [BrainState.Deadline], now: Date, calendar: Calendar = .current) -> [BrainState.Deadline] {
        deadlines.filter { $0.due >= calendar.startOfDay(for: now) }.sorted { $0.due < $1.due }
    }

    static func when(_ due: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        switch days {
        case ..<1: return "today"
        case 1: return "tomorrow"
        default: return "in \(days) days"
        }
    }

    static func length(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
}

@MainActor @Observable
final class BrainModel {
    static let shared = BrainModel()

    private(set) var state = BrainState.sample(now: Date())
    /// True until the helper has written its file.
    private(set) var isSample = true
    /// Set when the file is there but can't be read.
    private(set) var problem: String?
    /// The question being typed in Ask, kept when the island closes.
    var question = ""

    @ObservationIgnored private var seen: Date?
    @ObservationIgnored private var timer: Timer?

    static var file: URL { P.support("Brain").appendingPathComponent("state.json") }

    /// Looks at the file's date every few seconds, and reads it only when that has changed.
    func start() {
        refresh()
        let t = Timer(timeInterval: 5, repeats: true) { _ in MainActor.assumeIsolated { BrainModel.shared.refresh() } }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        let path = BrainModel.file
        guard let changed = (try? FileManager.default.attributesOfItem(atPath: path.path))?[.modificationDate] as? Date else { return }
        guard changed != seen else { return }
        seen = changed
        do {
            let fresh = try BrainState.read(Data(contentsOf: path))
            withAnimation(Motion.smooth) { state = fresh; isSample = false; problem = nil }
        } catch {
            problem = "The helper's file can't be read. Showing what was there before."
        }
    }

    /// Only ordinary web links: the file comes from outside the app.
    static func open(_ link: URL?) {
        guard let link, link.scheme?.lowercased() == "https" else { return }
        NSWorkspace.shared.open(link)
    }

    /// Claude's own page, with the question filled in and not sent yet.
    nonisolated static func askURL(_ question: String) -> URL? {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var parts = URLComponents(string: "https://claude.ai/new")
        parts?.queryItems = [URLQueryItem(name: "q", value: String(text.prefix(2000)))]
        // URLQueryItem leaves "+" alone, and a web page reads it as a space.
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        return parts?.url
    }

    func ask() {
        guard let url = BrainModel.askURL(question) else { return }
        NSWorkspace.shared.open(url)
        question = ""
        IslandController.shared?.collapse()
    }
}
