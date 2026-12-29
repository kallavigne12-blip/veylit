// The tour scenes for what this app adds to Veylit: Today, Needs You, the note that
// becomes cards, and the locked screen. Everyone and everything in them is made up.

import AppKit
import SwiftUI

extension TourFrame {
    // MARK: Today

    @ViewBuilder var today: some View {
        let at = path(CGPoint(x: 360, y: 190), [(0.7, 1.5, CGPoint(x: 300, y: 10)), (3.4, 4.2, CGPoint(x: 394, y: 64)), (5.3, 6.1, CGPoint(x: 440, y: 214))])
        window("Design review", 280, 150) {
            HStack(spacing: 8) { ForEach([("A", Color.purple), ("S", Color.teal)], id: \.0) { p in
                RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.16)).overlay(Text(p.0).font(.system(size: 20, weight: .bold)).foregroundStyle(.white).frame(width: 46, height: 46).background(Circle().fill(p.1.gradient)))
            } }.padding(10)
        }.scaleEffect(0.95 + 0.05 * pop(5.0)).opacity(seen(5.0)).position(x: 256, y: 132)
        island(value([(0, 156), (1.5, Self.wide), (4.7, Self.closed)]), value([(0, 20), (1.5, 130), (4.7, 20)])) {
            slim("calendar", "5m", Color(red: 0.82, green: 0.68, blue: 0.95)).frame(width: 156, height: 20).opacity(1 - seen(1.5, fade: 0.1))
            card(1) {
                VStack(spacing: 3) {
                    day("Now", "Stats", "B-204", on: true) { Text("5 min left").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Ink.focus) }
                    day("11:00 AM", "Design review", nil) { chip("Join", Ink.focus, .black, size: 9, down: abs(t - 4.4) < 0.12) }
                    day("12:00 PM", "Free for 2 h", nil, free: true) { EmptyView() }
                    HStack(spacing: 6) { due("Lab report", "tomorrow", Ink.alarm); due("Essay", "in 6 days", Ink.secondary); Spacer() }.padding(.top, 3)
                }
            }.frame(height: 130).opacity(seen(1.65, 4.75, fade: 0.12))
        }
        pointer(at, clicks: [4.4])
    }
    private func day<V: View>(_ time: String, _ title: String, _ place: String?, on: Bool = false, free: Bool = false, @ViewBuilder _ end: () -> V) -> some View {
        HStack(spacing: 8) {
            Text(time).font(.system(size: 9, weight: .medium)).monospacedDigit().foregroundStyle(Ink.secondary).frame(width: 46, alignment: .leading)
            RoundedRectangle(cornerRadius: 1).fill(on ? Ink.focus : Ink.secondary).opacity(free ? 0.4 : 1).frame(width: 2.5, height: 14)
            Text(title).font(.system(size: 10, weight: free ? .regular : .semibold)).foregroundStyle(free ? Ink.secondary : Ink.primary)
            if let place { Text(place).font(.system(size: 9)).foregroundStyle(Ink.tertiary) }
            Spacer(minLength: 0); end()
        }.lineLimit(1).padding(.horizontal, 6).frame(height: 21)
    }
    private func due(_ title: String, _ when: String, _ tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "flag.fill").font(.system(size: 7)).foregroundStyle(tint)
            Text(title).font(.system(size: 9, weight: .semibold)); Text(when).font(.system(size: 8.5)).foregroundStyle(Ink.secondary)
        }.padding(.horizontal, 8).frame(height: 19).background(Capsule().fill(Ink.fill))
    }

    // MARK: Needs You

    @ViewBuilder var needs: some View {
        let at = path(CGPoint(x: 360, y: 200), [(0.3, 1.1, CGPoint(x: 300, y: 10)), (2.7, 3.5, CGPoint(x: 386, y: 44)), (5.2, 6.0, CGPoint(x: 386, y: 136)), (6.9, 7.7, CGPoint(x: 150, y: 200)), (8.7, 9.3, CGPoint(x: 148, y: 97))])
        let reply = "Hi Sam, 2 PM works for me. See you there!"
        window("Reply to Sam Rivera", 260, 126) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "paperplane.fill").font(.system(size: 9)).foregroundStyle(.white).frame(width: 24, height: 17)
                        .background(RoundedRectangle(cornerRadius: 5).fill(.blue)).scaleEffect(abs(t - 9.5) < 0.12 ? 0.88 : 1)
                    Text("To:  Sam Rivera").font(.system(size: 9)); Spacer()
                }
                Divider().overlay(.black.opacity(0.1))
                Text(reply).font(.system(size: 10)).opacity(seen(8.4))
            }.padding(10)
        }.scaleEffect(0.95 + 0.05 * pop(7.2)).opacity(seen(7.2)).position(x: 256, y: 122)
        island(value([(0, Self.closed), (1.05, Self.wide), (6.8, Self.closed)]), value([(0, 20), (1.05, 156), (6.8, 20)])) {
            card(7) {
                if t < 3.8 {
                    VStack(spacing: 4) {
                        person("S", "Sam Rivera", "Thursday's meeting", "Asks if 2 PM still works for you", nil, "See Draft", down: abs(t - 3.7) < 0.12)
                        person("A", "Alex Roy", "2 h ago", "Asks if you're coming tonight", ("message.fill", .green), "See Draft")
                        person("L", "Lea Martin", "5 min ago", "Are you bringing the charger?", ("bolt.horizontal.circle.fill", .blue), "Open")
                        HStack { Text("Checked just now. Nothing is sent until you send it.").font(.system(size: 8.5)).foregroundStyle(Ink.secondary); Spacer(); Image(systemName: "arrow.clockwise").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Ink.secondary) }.frame(height: 16)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 7) {
                            Image(systemName: "chevron.left").font(.system(size: 8, weight: .bold)).frame(width: 18, height: 18).background(Circle().fill(Ink.fill))
                            Text("Reply to Sam Rivera").font(.system(size: 10.5, weight: .semibold)); Text("Thursday's meeting").font(.system(size: 9)).foregroundStyle(Ink.tertiary); Spacer()
                        }
                        Text(reply).font(.system(size: 10.5)).padding(9).frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64, alignment: .topLeading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.well))
                        HStack { chip("No Answer Needed", size: 9); Spacer(); chip("Open in Gmail", size: 9); chip(t > 6.2 ? "Copied" : "Copy Draft", Ink.focus, .black, size: 9, down: abs(t - 6.2) < 0.12).frame(width: 74, alignment: .trailing) }
                    }.opacity(seen(3.8, fade: 0.2))
                }
            }.frame(height: 156).opacity(seen(1.2, 6.85, fade: 0.12))
        }
        keys(["⌘", "V"], 8.0)
        pointer(at, clicks: [3.7, 6.2, 9.5])
    }
    private func person(_ letter: String, _ name: String, _ when: String, _ why: String, _ badge: (symbol: String, tint: Color)?, _ action: String, down: Bool = false) -> some View {
        HStack(spacing: 9) {
            Text(letter).font(.system(size: 10, weight: .semibold, design: .rounded)).frame(width: 22, height: 22).background(Circle().fill(Ink.selected))
                .overlay(alignment: .bottomTrailing) { if let badge { Image(systemName: badge.symbol).font(.system(size: 7.5)).foregroundStyle(badge.tint).offset(x: 2, y: 2) } }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) { Text(name).font(.system(size: 10, weight: .semibold)); Text(when).font(.system(size: 8.5)).foregroundStyle(Ink.tertiary) }
                Text(why).font(.system(size: 9)).foregroundStyle(Ink.secondary)
            }
            Spacer(minLength: 0)
            Text(action).font(.system(size: 9, weight: .semibold)).foregroundStyle(Ink.secondary)
            Image(systemName: "chevron.right").font(.system(size: 7.5, weight: .bold)).foregroundStyle(Ink.tertiary)
        }.lineLimit(1).padding(.horizontal, 9).frame(height: 32).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(down ? Ink.selected : Ink.well))
    }

    // MARK: The note

    @ViewBuilder var note: some View {
        let words = "exam stats feb 12, buy a gift, dinner sam jan 9 7pm"
        let sent = t > 7.4, done = t > 9
        let at = path(CGPoint(x: 330, y: 214), [(7.7, 8.7, CGPoint(x: 101, y: 75))])
        site.position(x: 256, y: 134)
        island(value([(0, Self.closed), (1.0, Self.wide), (10.2, Self.closed)]), value([(0, 20), (1.0, 92), (2.5, 118), (3.25, 139), (4.5, 160), (7.4, 142), (10.2, 20)])) {
            card(-1) {
                VStack(spacing: 5) {
                    HStack(spacing: 1) {
                        if t < 1.5 { Text("exam stats feb 12 30%, dinner saturday 7pm").foregroundStyle(Ink.quaternary) }
                        else if !sent { Text(typed(words, 1.5, 4.6)); Rectangle().fill(Ink.focus).frame(width: 1.2, height: 12).opacity(Int(t * 2) % 2 == 0 ? 1 : 0) }
                        else { Text("exam stats feb 12 30%, dinner saturday 7pm").foregroundStyle(Ink.quaternary) }
                        Spacer(minLength: 0)
                    }.font(.system(size: 10.5)).lineLimit(1).padding(.horizontal, 9).frame(height: 32).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.well))
                    if sent {
                        waiting("Stats: Exam", "Feb 12", .red, done: done); waiting("Dinner with Sam", "Jan 9, 7:00 PM", .blue, done: false)
                    } else if t > 2.5 {
                        VStack(spacing: 0) {
                            line(0, .red, "Stats: Exam", "Feb 12").opacity(seen(2.55))
                            if t > 3.25 { line(2, Ink.quaternary, "Buy a gift", "No date").opacity(seen(3.3)) }
                            if t > 4.5 { line(3, .blue, "Dinner with Sam", "Jan 9, 7:00 PM").opacity(seen(4.55)) }
                        }
                    }
                    HStack(spacing: 6) {
                        if done { Image(systemName: "checkmark.circle.fill").font(.system(size: 9)).foregroundStyle(Ink.focus) }
                        Text(done ? "Stats: Exam is in your calendar" : sent ? "Click a circle to put it in your calendar" : t > 6 ? "Claude is checking your cards, then they go to Trello…" : "Each thing you write becomes a card or an event.")
                            .font(.system(size: 8.5)).foregroundStyle(done ? Ink.primary : Ink.tertiary)
                        Spacer(minLength: 0)
                        if !sent, t < 6 { chip(t > 4.55 ? "Create 3  ⌘↩" : "Create  ⌘↩", t > 2.5 ? Ink.focus : Ink.fill, t > 2.5 ? .black : Ink.secondary, size: 9, down: abs(t - 5.9) < 0.12) }
                    }.lineLimit(1).frame(height: 21)
                }
            }.frame(height: t < 2.5 ? 92 : sent ? 142 : t < 3.25 ? 118 : t < 4.5 ? 139 : 160).opacity(seen(1.15, 10.25))
        }
        keys(["⌃", "⌥", "N"], 0.65); keys(["⌘", "return"], 5.7)
        pointer(at, clicks: [9]).opacity(go(7.5, 0.2))
    }
    /// A line of the note before it is sent: its list, its label, its title and its date.
    private func line(_ list: Int, _ dot: Color, _ title: String, _ date: String) -> some View {
        HStack(spacing: 7) {
            HStack(spacing: 0) {
                ForEach(Array(["ÉVAL", "SCHOOL", "OTHER", "EVENT"].enumerated()), id: \.offset) { i, name in
                    Text(name).font(.system(size: 6.5, weight: .bold)).foregroundStyle(i == list ? Color.black : Ink.tertiary)
                        .padding(.horizontal, 5).frame(height: 13).background(Capsule().fill(i == list ? Color.white.opacity(0.92) : .clear))
                }
            }.fixedSize().padding(1.5).background(Capsule().fill(Ink.well))
            Circle().fill(dot).frame(width: 5, height: 5)
            Text(title).font(.system(size: 9.5, weight: .semibold)); Spacer(minLength: 0)
            Text(date).font(.system(size: 8.5)).foregroundStyle(date == "No date" ? Ink.quaternary : Ink.secondary)
        }.lineLimit(1).frame(height: 21)
    }
    /// An exam or an event that waits for a click.
    private func waiting(_ title: String, _ date: String, _ dot: Color, done: Bool) -> some View {
        HStack(spacing: 7) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 12, weight: .medium)).foregroundStyle(done ? Ink.focus : Ink.secondary).frame(width: 18)
            Circle().fill(dot).frame(width: 5, height: 5)
            Text(title).font(.system(size: 9.5, weight: .semibold)); Spacer(minLength: 0)
            Text(date).font(.system(size: 8.5)).foregroundStyle(Ink.secondary)
        }.lineLimit(1).frame(height: 21).opacity(done ? 0.55 : 1)
    }

    // MARK: The locked screen

    @ViewBuilder var lock: some View {
        let story = "City opens its new waterfront tram line", locked = seen(1.5, 6.3, fade: 0.14)
        let at = path(CGPoint(x: 300, y: 200), [(3.5, 4.4, CGPoint(x: 472, y: 131)), (6.6, 7.4, CGPoint(x: 440, y: 214))])
        if t < 4 { site.position(x: 256, y: 134) }
        else {
            window("News", 300, 176) {
                VStack(alignment: .leading, spacing: 9) { Text(story).font(.system(size: 13, weight: .bold)); photo(5).frame(width: 272, height: 60); lines([250, 262, 200, 240]) }.padding(14)
            }.position(x: 256, y: 130)
        }
        island(Self.closed, 20) { EmptyView() }
        ZStack(alignment: .top) {
            if let sky = TourSky.picture { Image(nsImage: sky).resizable().scaledToFill().frame(width: Self.screen.width, height: Self.screen.height).clipped() }
            else { LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.37), Color(red: 0.82, green: 0.51, blue: 0.42), Color(red: 0.96, green: 0.68, blue: 0.4)], startPoint: .top, endPoint: .bottom) }
            VStack(spacing: -2) {
                Text("Monday, January 11").font(.system(size: 9.5, weight: .semibold))
                Text("4:21").font(.system(size: 46, weight: .semibold)).tracking(-1)
                Text("−3° · Clear").font(.system(size: 8, weight: .medium))
            }.shadow(color: .black.opacity(0.28), radius: 4, y: 0.5).padding(.top, 38)
            dots.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 16).padding(.top, 41)
            VStack(spacing: 6) {
                glass("World", "Trade talks enter a second day", "BBC · 20 min ago")
                glass("News", story, "CBC · 35 min ago", lit: abs(t - 4.7) < 0.15)
                glass("Up next", "Class", "In 40 min, until 6:30")
            }.frame(width: 138).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 14).padding(.top, 38)
        }
        .frame(width: Self.screen.width, height: Self.screen.height).opacity(locked)
        island(value([(0, 190), (4.75, 230)]), 28) {
            Text(t > 4.75 ? "Opens when you unlock" : "Away for 42 min     84%").font(.system(size: 9, weight: .light)).monospacedDigit().frame(height: 28)
        }.opacity(locked)
        keys(["⌃", "⌘", "Q"], 0.35)
        keys(["Touch ID"], 5.9)
        pointer(at, clicks: [4.7]).opacity(go(3.3, 0.2))
    }
    private func glass(_ name: String, _ title: String, _ detail: String, lit: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: 7))
            Text(title).font(.system(size: 9, weight: .light)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(detail).font(.system(size: 7, weight: .light)).opacity(0.95)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(red: 0.055, green: 0.094, blue: 0.22).opacity(lit ? 0.6 : 0.34)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.7))
    }
    /// Where the Claude plan goes, with nothing that says so: the same quiet dots as the real one.
    private var dots: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Text("54%").font(.system(size: 9, weight: .medium)).monospacedDigit()
                Capsule().fill(.white.opacity(0.25)).frame(width: 74, height: 3).overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 40, height: 3) }
            }
            ForEach(Array([7, 5, 4, 3, 1].enumerated()), id: \.offset) { _, n in
                HStack(spacing: 3) { ForEach(0..<14, id: \.self) { i in Circle().strokeBorder(.white.opacity(i < n ? 1 : 0.35), lineWidth: i < n ? 2.25 : 0.6).frame(width: 4.5, height: 4.5) } }
            }
        }
    }
}

/// One clear evening, painted the way the locked screen paints the real one.
@MainActor private enum TourSky {
    static let picture: NSImage? = LockSky.image(SkyPainter.paint(SkyMoment(altitude: 5, highest: 22, day: 0.84, moon: 0.3), cover: 0.35, gloom: 0, drift: 40, width: 1024, height: 472))
}
