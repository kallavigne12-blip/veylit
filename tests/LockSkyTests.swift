// The locked screen: the sun and moon, the weather, the headlines, and above all
// that nothing private about the calendar gets as far as the screen.
import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL: \(what)"); exit(1) } }

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "America/Toronto")!
let us = Locale(identifier: "en_US")
func at(_ day: Int, _ h: Int, _ m: Int = 0, month: Int = 12, year: Int = 2026) -> Date { cal.date(from: DateComponents(year: year, month: month, day: day, hour: h, minute: m))! }
func moment(_ d: Date) -> SkyMoment { SkyMoment(d, latitude: 43.65, longitude: -79.38) }

// Toronto on 29 December: sunrise near 7:51, sunset near 4:49.
check(moment(at(29, 7, 40)).day < 0 && moment(at(29, 8, 2)).day > 0, "sunrise")
check(moment(at(29, 16, 38)).day < 1 && moment(at(29, 17, 0)).day > 1, "sunset")
check(abs(moment(at(29, 12, 20)).altitude - 23.1) < 0.6, "the winter sun stays low")
check(abs(moment(at(21, 13, 18, month: 6)).altitude - 69.8) < 0.8, "and the summer sun gets high")
check(moment(at(29, 23)).altitude < -30, "night")
for h in 0..<24 { let s = moment(at(29, h)).sun; check(s.x < 1.1 && s.y > 0.42, "the sun stays under the dots, the clock and the widgets") }
// Full moon on 24 December 2026, new moon on 7 January 2027.
check(abs(moment(at(23, 20)).moon - 0.5) < 0.04, "full moon")
let new = moment(at(7, 15, month: 1, year: 2027)).moon
check(min(new, 1 - new) < 0.04, "new moon")

let noon = SkyPainter.paint(moment(at(29, 12)), cover: 0.2, gloom: 0, drift: 3, width: 288, height: 180)
let night = SkyPainter.paint(moment(at(29, 23)), cover: 0.2, gloom: 0, drift: 3, width: 288, height: 180)
func light(_ p: SkyPicture) -> Int { p.pixels.enumerated().reduce(0) { $1.offset % 4 == 3 ? $0 : $0 + Int($1.element) } / (p.width * p.height * 3) }
check(light(noon) > 100 && light(night) < 60, "day is bright and night is dark: \(light(noon)), \(light(night))")
check(noon.small().width == 9 && abs(light(noon.small()) - light(noon)) < 4, "the blurred copy has the same light")
let glass = noon.glass()
check(glass.width == 54 && abs(light(glass) - light(noon)) < 4, "so has the glass")
check((1..<glass.width).allSatisfy { abs(Int(glass.pixels[(10 * glass.width + $0) * 4]) - Int(glass.pixels[(10 * glass.width + $0 - 1) * 4])) < 16 }, "without steps")
check(SkyPainter.paint(moment(at(29, 12)), cover: 0.2, gloom: 0, drift: 3, width: 288, height: 180).pixels == noon.pixels, "the same moment looks the same")

let w = LockWeather.parse(Data(#"{"timezone":"x","current":{"time":"2026-12-29T10:15","interval":900,"temperature_2m":-2.6,"weather_code":71,"cloud_cover":91}}"#.utf8), now: at(29, 10))!
check(w.line("Toronto") == "−3° and light snow in Toronto" && w.falling == .snow && w.gloom == 1, "weather: \(w.line("Toronto"))")
check(LockWeather.parse(Data("no".utf8), now: at(29, 10)) == nil, "a broken answer is left out")
check(LockWeather.address(latitude: 43.6532, longitude: -79.3839).absoluteString.contains("latitude=43.65&longitude=-79.38&"), "only a rounded place is sent")
check(LockCity.parse(Data(#"{"results":[{"name":"Paris","latitude":48.85,"longitude":2.35}]}"#.utf8))?.name == "Paris", "a city")
check(LockCity.parse(Data(#"{"generationtime_ms":0.1}"#.utf8)) == nil, "a city that doesn't exist")

let feed = """
<?xml version="1.0"?><rss><channel><title>Channel name</title>
<item><title><![CDATA[Old story]]></title><pubDate>Mon, 28 Dec 2026 02:00:00 GMT</pubDate></item>
<item><title><![CDATA[First & best]]></title><description><![CDATA[<img src='x'> text]]></description><pubDate>Tue, 29 Dec 2026 09:40:00 EST</pubDate><category>News/World</category></item>
<item><title>Second</title><link>https://www.bbc.com/news/articles/abc?at_medium=RSS</link><pubDate>Tue, 29 Dec 2026 12:00:00 GMT</pubDate></item></channel></rss>
"""
let stories = Headline.parse(Data(feed.utf8))
check(stories.map { $0.link?.host } == [nil, nil, "www.bbc.com"], "the page of a story")
check(["http://www.bbc.com/x", "https://bbc.com.example.org/", "https://notcbc.ca/", "javascript:alert(1)", "file:///x", "https://www.cbc.ca@example.org/"].allSatisfy { Headline.page($0) == nil }, "only pages of the BBC and CBC")
check(LockTarget.usage("mail") == .needs && LockTarget.usage("/w/a") == .folder("/w/a") && LockTarget.usage("other") == .usage, "where a row leads")
let big = LockSpot(target: .news(), rect: CGRect(x: 0, y: 0, width: 100, height: 100)), small = LockSpot(target: .needs, rect: CGRect(x: 10, y: 10, width: 50, height: 20))
check(LockSpot.at(CGPoint(x: 20, y: 20), in: [small, big]) == small && LockSpot.at(CGPoint(x: 90, y: 90), in: [small, big]) == big && LockSpot.at(CGPoint(x: 200, y: 0), in: [small, big]) == nil, "a story wins over its widget")
check(stories.map(\.title) == ["Old story", "First & best", "Second"], "titles: \(stories.map(\.title))")
let picked = Headline.pick(stories, now: at(29, 10))
check(picked.map(\.title) == ["First & best", "Second"] && picked[0].topic == "News/World", "old stories go")
check(picked[0].detail("CBC", now: at(29, 10)) == "CBC, 20 min ago" && picked[1].detail("BBC", now: at(29, 10)) == "BBC, 3 h ago", "EST and GMT")

func event(_ title: String, _ a: Date, _ b: Date, allDay: Bool = false) -> BrainState.Event { .init(id: title, title: title, start: a, end: b, place: "B-204", allDay: allDay) }
let day = [event("Secret: exam", at(29, 0), at(30, 0), allDay: true), event("ABC1234 - Made-up course", at(29, 13), at(29, 15, 50)),
           event("Dentist with Sam", at(29, 18), at(29, 19)), event("XYZ101", at(30, 8, 30), at(30, 11))]
func up(_ now: Date, _ list: [BrainState.Event] = day) -> UpNext { UpNext.make(list, now: now, calendar: cal, locale: us) }
let next = up(at(29, 12, 18))
check(next.title == "Class in 42 min" && next.detail == "1:00 PM to 3:50 PM", "next: \(next)")
check(next.later == [.init(kind: "Busy", time: "6:00 PM"), .init(kind: "Class", time: "Tomorrow, 8:30 AM")], "later: \(next.later)")
check(up(at(29, 14)).title == "Class now" && up(at(29, 14)).detail == "Until 3:50 PM", "during it")
check(up(at(29, 15, 55)).title == "Busy in 2 h 5 min", "hours")
check(up(at(29, 22)).title == "Free until tomorrow" && up(at(29, 22)).detail == "Class at 8:30 AM", "tomorrow")
check(up(at(29, 22), []).title == "Nothing coming up", "nothing")
for h in 0..<24 {
    let all = "\(up(at(29, h)))"
    for word in ["Secret", "exam", "ABC", "Made", "Dentist", "Sam", "XYZ", "B-204"] { check(!all.contains(word), "\(word) reached the locked screen") }
}

let left = AwayLine(since: at(29, 9), battery: 84)
check(left.parts(now: at(29, 9, 42), battery: 81) == (away: "Away 42 min", battery: "Battery 81%, down 3%", downloads: nil), "away")
check(left.parts(now: at(29, 11), battery: 90).battery == "Battery 90%, up 6%" && left.parts(now: at(29, 11), battery: nil).battery == nil, "charging, or no battery")
check(AwayLine.isDownload(from: "/Users/x/Downloads/Unconfirmed 12.crdownload", to: "/Users/x/Downloads/a.pdf"), "Chrome")
check(AwayLine.isDownload(from: "/Users/x/Downloads/a.pdf.download/a.pdf", to: "/Users/x/Downloads/a.pdf"), "Safari")
check(!AwayLine.isDownload(from: "/Users/x/Downloads/a.pdf", to: "/Users/x/Downloads/b.pdf"), "a rename is not a download")

check(SkyCover.covers(input: 30, awake: 5), "covered at rest")
check(SkyCover.covers(input: 5, awake: 5), "the press that wakes the screen doesn't count")
check(!SkyCover.covers(input: 0.1, awake: 5), "a key uncovers the password")
check(SkyCover.covers(input: 13, awake: 60), "and it comes back")
print("PASS: sun, moon, weather, headlines, a calendar that gives nothing away, and the sky steps aside")
exit(0)
