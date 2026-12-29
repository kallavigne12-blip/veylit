// What the widgets on the locked screen say. Anyone can read a locked screen, so
// the calendar is boiled down to "Class" or "Busy" here, before anything is drawn.

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// MARK: - Weather (Open-Meteo, no account)

struct LockWeather: Equatable, Sendable {
    var degrees: Int, code: Int
    /// 0 to 1.
    var cover: Double
    var read: Date

    enum Falling: Equatable { case nothing, rain, snow }
    var falling: Falling {
        switch code {
        case 51...67, 80...82, 95...99: return .rain
        case 71...77, 85, 86: return .snow
        default: return .nothing
        }
    }
    var gloom: Double { falling != .nothing ? 1 : code == 45 || code == 48 ? 0.9 : max(0, cover - 0.7) * 2 }
    var words: String {
        switch code {
        case 0: return "clear"
        case 1: return "mostly clear"
        case 2: return "partly cloudy"
        case 3: return "cloudy"
        case 45, 48: return "foggy"
        case 51...57: return "drizzle"
        case 61, 80: return "light rain"
        case 63, 81: return "rain"
        case 65, 82: return "heavy rain"
        case 66, 67: return "freezing rain"
        case 71, 77, 85: return "light snow"
        case 73: return "snow"
        case 75, 86: return "heavy snow"
        case 95...99: return "thunderstorms"
        default: return ""
        }
    }
    func line(_ city: String) -> String { "\(degrees < 0 ? "−" : "")\(abs(degrees))°" + (words.isEmpty ? "" : " and \(words)") + " in \(city)" }

    static func parse(_ data: Data, now: Date) -> LockWeather? {
        struct Answer: Decodable { struct Current: Decodable { var temperature_2m: Double; var weather_code: Int; var cloud_cover: Double }; var current: Current }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data).current else { return nil }
        return LockWeather(degrees: Int(a.temperature_2m.rounded()), code: a.weather_code, cover: max(0, min(1, a.cloud_cover / 100)), read: now)
    }

    static func address(latitude: Double, longitude: Double) -> URL {
        URL(string: String(format: "https://api.open-meteo.com/v1/forecast?latitude=%.2f&longitude=%.2f&current=temperature_2m,weather_code,cloud_cover", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude))!
    }
}

struct LockCity: Equatable, Sendable {
    var name: String, latitude: Double, longitude: Double
    static let montreal = LockCity(name: "Montreal", latitude: 45.51, longitude: -73.59)

    static func search(_ name: String) -> URL? {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1")]
        return c.url
    }
    static func parse(_ data: Data) -> LockCity? {
        struct Answer: Decodable { struct Place: Decodable { var name: String; var latitude: Double; var longitude: Double }; var results: [Place]? }
        return (try? JSONDecoder().decode(Answer.self, from: data))?.results?.first.map { LockCity(name: $0.name, latitude: $0.latitude, longitude: $0.longitude) }
    }
}

// MARK: - Headlines (RSS)

struct Headline: Equatable, Sendable {
    var title: String, date: Date?
    var topic = ""
    var link: URL? = nil

    /// Only a secure page of the site itself.
    static func page(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme == "https", url.user == nil, let host = url.host?.lowercased() else { return nil }
        return ["bbc.com", "bbc.co.uk", "cbc.ca"].contains { host == $0 || host.hasSuffix("." + $0) } ? url : nil
    }

    static func parse(_ data: Data) -> [Headline] {
        let reader = Reader(), parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.found
    }

    /// The newest stories first, without repeats. Feeds pin old stories at the top.
    static func pick(_ all: [Headline], now: Date, count: Int = 2) -> [Headline] {
        var seen = Set<String>()
        let fresh = all.filter { !$0.title.isEmpty && seen.insert($0.title).inserted }
        let recent = fresh.filter { $0.date.map { now.timeIntervalSince($0) < 86400 } ?? true }
        return Array((recent.count >= count ? recent : fresh).prefix(count))
    }

    func detail(_ source: String, now: Date) -> String {
        guard let date else { return source }
        let m = Int(now.timeIntervalSince(date) / 60)
        if m < 1 { return "\(source), just now" }
        return "\(source), " + (m < 60 ? "\(m) min ago" : m < 1440 ? "\(m / 60) h ago" : m < 2880 ? "yesterday" : "\(m / 1440) days ago")
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var found: [Headline] = []
        private var inside = false, text = "", title = "", topic = "", link: URL?, date: Date?
        private let formatter: DateFormatter = {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"; return f
        }()
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if name == "item" { inside = true; title = ""; topic = ""; link = nil; date = nil }
            text = ""
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard inside else { return }
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "title": title = t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            case "pubDate": date = formatter.date(from: t)
            case "link": link = Headline.page(t)
            case "category": topic += t + " "
            case "item": inside = false; found.append(Headline(title: title, date: date, topic: topic.trimmingCharacters(in: .whitespaces), link: link))
            default: break
            }
        }
    }
}

// MARK: - Up next

struct UpNext: Equatable, Sendable {
    struct Later: Equatable, Sendable { var kind: String, time: String }
    var title: String, detail: String, later: [Later] = []

    /// Only what kind of thing it is. The name, room and people never leave this function.
    static func kind(_ title: String) -> String {
        title.range(of: #"\b[A-Z]{3,4}[ -]?[0-9]{3,4}[A-Z]?\b"#, options: .regularExpression) != nil ? "Class" : "Busy"
    }

    /// The day the widget is about.
    static func day(_ events: [BrainState.Event], now: Date) -> Date {
        max(now, events.filter { !$0.allDay && $0.end > now }.map(\.start).min() ?? now)
    }

    static func make(_ events: [BrainState.Event], now: Date, calendar: Calendar = .current, locale: Locale = .current) -> UpNext {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = locale
        func text(_ d: Date, _ template: String) -> String {
            f.setLocalizedDateFormatFromTemplate(template)
            return f.string(from: d).replacingOccurrences(of: "\u{202F}", with: " ")
        }
        func time(_ d: Date) -> String { text(d, "jmm") }
        func days(_ d: Date) -> Int { calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: d)).day ?? 0 }
        func dayName(_ d: Date) -> String { days(d) == 1 ? "tomorrow" : text(d, "EEEE") }

        let coming = events.filter { !$0.allDay && $0.end > now }.sorted { $0.start < $1.start }
        guard let first = coming.first else { return UpNext(title: "Nothing coming up", detail: "Your next seven days are free") }
        let kind = kind(first.title)
        var out: UpNext
        if first.start <= now {
            out = UpNext(title: "\(kind) now", detail: "Until \(time(first.end))")
        } else if days(first.start) == 0 {
            let m = Int((first.start.timeIntervalSince(now) / 60).rounded(.up))
            let wait = m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
            out = UpNext(title: "\(kind) in \(wait)", detail: "\(time(first.start)) to \(time(first.end))")
        } else {
            out = UpNext(title: "Free until \(dayName(first.start))", detail: "\(kind) at \(time(first.start))")
        }
        out.later = coming.dropFirst().prefix(2).map { e in
            let day = dayName(e.start)
            return Later(kind: Self.kind(e.title), time: days(e.start) <= 0 ? time(e.start) : day.prefix(1).uppercased() + day.dropFirst() + ", " + time(e.start))
        }
        return out
    }
}

// MARK: - While you were away

struct AwayLine: Equatable, Sendable {
    var since: Date
    var battery: Int?
    var downloads = 0

    func parts(now: Date, battery level: Int?) -> (away: String, battery: String?, downloads: String?) {
        let m = max(0, Int(now.timeIntervalSince(since) / 60))
        let away = m < 1 ? "Just locked" : "Away " + (m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min")
        let power = level.map { l -> String in
            guard let was = battery, was != l else { return "Battery \(l)%" }
            return "Battery \(l)%, " + (l < was ? "down \(was - l)%" : "up \(l - was)%")
        }
        return (away, power, downloads == 0 ? nil : downloads == 1 ? "Download finished" : "\(downloads) downloads finished")
    }

    /// A browser gives a download its real name only when it's done.
    static func isDownload(from: String, to: String) -> Bool {
        func unfinished(_ p: String) -> Bool { [".crdownload", ".opdownload", ".part", ".download"].contains { p.hasSuffix($0) || p.contains($0 + "/") } }
        return to.contains("/Downloads/") && unfinished(from) && !unfinished(to)
    }
}

// MARK: - Clicks

/// What a click on the locked screen opens. Nothing can open over a locked screen, so it waits until you unlock.
enum LockTarget: Equatable, Sendable {
    case web(URL), calendar(Date), folder(String), needs, board, claude, usage

    static let patience = 120.0
    static func world() -> LockTarget { .web(URL(string: "https://www.bbc.com/news/world")!) }
    static func news() -> LockTarget { .web(URL(string: "https://www.cbc.ca/news")!) }
    static func limits() -> LockTarget { .web(URL(string: "https://claude.ai/settings/usage")!) }

    static func usage(_ key: String) -> LockTarget {
        switch key {
        case UsageRow.mail: return .needs
        case UsageRow.cards: return .board
        case UsageRow.rest: return .web(URL(string: "https://claude.ai/recents")!)
        case UsageRow.cowork: return .claude
        default: return key.hasPrefix("/") ? .folder(key) : .usage
        }
    }
}

struct LockSpot: Equatable, Sendable {
    var target: LockTarget, rect: CGRect
    /// The smallest one wins: a story sits inside its widget.
    static func at(_ p: CGPoint, in all: [LockSpot]) -> LockSpot? {
        all.filter { $0.rect.contains(p) }.min { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
    }
}

// MARK: - The sky steps aside

/// The sky covers the password field until you press a key or click. It never takes the
/// key itself, so the first letter of your password still counts.
enum SkyCover {
    static let back = 12.0
    /// All in seconds ago. The press that woke the screen doesn't count.
    static func covers(input: Double, awake: Double) -> Bool { !(input < back && input < awake - 0.7) }
}
