// The live sky on the locked screen, with a clock, the news, what's next and what
// happened while you were away.
//
// It sits above macOS's own lock screen and never takes a key, so your password goes where
// it always goes. Press a key or click, and it steps aside. A click on a widget is kept, and
// opens its page once you unlock.

import AppKit
import SwiftUI
import Observation

@MainActor @Observable
final class LockSky {
    static let shared = LockSky()

    private(set) var now = Date()
    private(set) var picture: NSImage?
    private(set) var soft: NSImage?
    private(set) var dark = false
    private(set) var weather: LockWeather?
    private(set) var world: [Headline] = []
    private(set) var news: [Headline] = []
    private(set) var away = AwayLine(since: Date())
    private(set) var battery: Int?
    /// False while you type your password.
    private(set) var covering = true
    private(set) var cityNote: String?
    @ObservationIgnored private(set) var shown = false
    /// Under the pointer, and what opens once you unlock.
    private(set) var hover: LockTarget?
    private(set) var waiting: LockTarget?
    @ObservationIgnored private var clicked = Date.distantPast
    @ObservationIgnored var spots: [LockSpot] = []

    @ObservationIgnored private var panel: LockStatusPanel?
    @ObservationIgnored private var previewPanel: LockStatusPanel?
    @ObservationIgnored private var previewWork: DispatchWorkItem?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var locked = false
    @ObservationIgnored private var awake = Date()
    @ObservationIgnored private var painted = Date.distantPast
    @ObservationIgnored private var painting = false
    @ObservationIgnored private var askedWeather = Date.distantPast
    @ObservationIgnored private var askedNews = Date.distantPast
    @ObservationIgnored private var downloads: DownloadWatch?

    // MARK: city

    static var city: LockCity {
        guard let name = P.defaults.string(forKey: "skyCity"), P.defaults.object(forKey: "skyLatitude") != nil else { return .montreal }
        return LockCity(name: name, latitude: P.defaults.double(forKey: "skyLatitude"), longitude: P.defaults.double(forKey: "skyLongitude"))
    }

    func setCity(_ typed: String) async {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != Self.city.name else { return }
        cityNote = "Looking for \(name)…"
        guard let url = LockCity.search(name), let data = await Self.load(url) else { cityNote = "Couldn't look it up. Check your connection and try again."; return }
        guard let found = LockCity.parse(data) else { cityNote = "No city called \(name) was found."; return }
        P.defaults.set(found.name, forKey: "skyCity")
        P.defaults.set(found.latitude, forKey: "skyLatitude"); P.defaults.set(found.longitude, forKey: "skyLongitude")
        cityNote = "Set to \(found.name)."
        weather = nil; askedWeather = .distantPast; painted = .distantPast
        refresh()
    }

    // MARK: locking

    /// The screen locked. Called again on every change, so only the first one counts.
    func began() {
        guard !locked else { return }
        locked = true
        awake = Date()
        battery = WakeTint.batteryPercent()
        away = AwayLine(since: Date(), battery: battery)
        covering = true
        downloads = DownloadWatch { Task { @MainActor in LockSky.shared.away.downloads += 1 } }
    }

    func ended() {
        guard locked else { return }
        locked = false
        downloads?.stop(); downloads = nil
        hover = nil
        guard let target = waiting else { return }
        waiting = nil
        guard Date().timeIntervalSince(clicked) < LockTarget.patience else { return }
        // The desktop needs a moment to come back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { MainActor.assumeIsolated { if !LockCards.isLocked { Self.open(target) } } }
    }

    // MARK: clicks

    /// The window lets every click through, except over a widget.
    private func follow() {
        guard let panel = shown ? panel : previewPanel else { return }
        let at = NSEvent.mouseLocation, f = panel.frame
        let spot = LockSpot.at(CGPoint(x: at.x - f.minX, y: f.maxY - at.y), in: spots)
        if panel.ignoresMouseEvents != (spot == nil) { panel.ignoresMouseEvents = spot == nil }
        if hover != spot?.target { withAnimation(.easeOut(duration: 0.12)) { hover = spot?.target } }
        if waiting != nil, Date().timeIntervalSince(clicked) >= LockTarget.patience { waiting = nil }
    }

    func click(_ p: CGPoint) {
        guard let target = LockSpot.at(p, in: spots)?.target else { return }
        if LockCards.isLocked { clicked = Date(); withAnimation(.easeOut(duration: 0.2)) { waiting = target } }
        else { endPreview(); Self.open(target) }
    }

    private static func open(_ target: LockTarget) {
        switch target {
        case .web(let url): BrainModel.openInChrome(url)
        case .calendar(let date): BrainModel.openCalendar(date)
        case .needs: IslandController.shared?.open(.needs)
        case .board: BrainModel.openInChrome(TrelloNoteModel.shared.board.flatMap { URL(string: $0.url) } ?? URL(string: "https://trello.com")!)
        case .folder(let path):
            var folder: ObjCBool = false
            // Shown in Finder, never run.
            if FileManager.default.fileExists(atPath: path, isDirectory: &folder), folder.boolValue { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path) }
            else { AppDelegate.shared?.openSettings(pane: .usage) }
        case .claude:
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") else { return BrainModel.openInChrome(URL(string: "https://claude.ai")!) }
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        case .usage: AppDelegate.shared?.openSettings(pane: .usage)
        }
    }

    func show(in space: LockSpace) -> LockStatusPanel? {
        if panel == nil { panel = makePanel() }
        guard let panel, let screen = Self.screen else { return nil }
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: true) }
        space.show(panel)
        panel.orderFrontRegardless()
        guard space.holds(panel) else { panel.orderOut(nil); return nil }
        shown = true
        covering = true
        watchScreen()
        run()
        return panel
    }

    func hide() {
        guard shown else { return }
        shown = false
        panel?.orderOut(nil)
        if previewPanel == nil { stop() }
        for o in observers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        observers = []
    }

    /// Nothing runs while the screen is dark.
    private func watchScreen() {
        guard observers.isEmpty else { return }
        let c = NSWorkspace.shared.notificationCenter
        observers = [
            c.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { LockSky.shared.stop() } },
            c.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    let s = LockSky.shared
                    guard s.shown else { return }
                    s.awake = Date(); s.covering = true; s.run()
                }
            },
        ]
    }

    // MARK: running

    private func run() {
        refresh()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.2, repeats: true) { _ in MainActor.assumeIsolated { LockSky.shared.tick() } }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stop() { timer?.invalidate(); timer = nil }

    private func tick() {
        follow()
        if shown {
            // If the unlock message ever goes missing, this still clears the screen.
            guard LockCards.isLocked else { return LockCards.shared.reconcile() }
            let input = min(CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown),
                            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDown))
            let covers = SkyCover.covers(input: input, awake: Date().timeIntervalSince(awake))
            if covers != covering { withAnimation(.easeInOut(duration: covers ? 0.9 : 0.18)) { covering = covers } }
        }
        let date = Date()
        if Int(date.timeIntervalSince1970 / 60) != Int(now.timeIntervalSince1970 / 60) { refresh() }
    }

    /// Once a minute, and when the screen lights up.
    private func refresh() {
        now = Date()
        battery = WakeTint.batteryPercent()
        UsageModel.shared.refresh()
        if now.timeIntervalSince(painted) > 240 { paint() }
        if now.timeIntervalSince(askedWeather) > 900 {
            askedWeather = now
            let city = Self.city
            Task {
                guard let data = await Self.load(LockWeather.address(latitude: city.latitude, longitude: city.longitude)),
                      let new = LockWeather.parse(data, now: Date()), city == Self.city else { askedWeather = Date().addingTimeInterval(-780); return }
                weather = new
                paint()
            }
        }
        if now.timeIntervalSince(askedNews) > 1200 {
            askedNews = now
            Task {
                async let a = Self.load(URL(string: "https://feeds.bbci.co.uk/news/world/rss.xml")!)
                async let b = Self.load(URL(string: "https://www.cbc.ca/webfeed/rss/rss-topstories")!)
                let (bbc, cbc) = await (a.map(Headline.parse) ?? [], b.map(Headline.parse) ?? [])
                if !bbc.isEmpty { world = Headline.pick(bbc, now: Date()) }
                // World stories already have their own widget.
                if !cbc.isEmpty { news = Headline.pick(cbc.filter { !$0.topic.contains("World") }, now: Date()) }
                if bbc.isEmpty || cbc.isEmpty { askedNews = Date().addingTimeInterval(-1080) }
            }
        }
    }

    private static func load(_ url: URL) async -> Data? {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12; c.httpCookieStorage = nil
        let session = URLSession(configuration: c); defer { session.finishTasksAndInvalidate() }
        guard let (data, answer) = try? await session.data(from: url), (answer as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    private func paint() {
        guard !painting else { return }
        painting = true; painted = Date()
        let city = Self.city, date = Date(), w = weatherNow
        // The shape of the screen, so the sun stays round.
        let size = Self.screen?.frame.size ?? CGSize(width: 16, height: 10)
        let height = max(600, min(1440, Int((1440 * size.height / max(1, size.width) / 30).rounded()) * 30))
        Task.detached(priority: .userInitiated) {
            let moment = SkyMoment(date, latitude: city.latitude, longitude: city.longitude)
            let p = SkyPainter.paint(moment, cover: w?.cover ?? 0.3, gloom: w?.gloom ?? 0, drift: date.timeIntervalSince1970 / 3600 * 0.15, height: height)
            let small = p.glass()
            await MainActor.run {
                let s = LockSky.shared
                s.painting = false
                withAnimation(.easeInOut(duration: s.picture == nil ? 0 : 1.6)) {
                    s.picture = Self.image(p); s.soft = Self.image(small); s.dark = moment.altitude < -4
                }
            }
        }
    }

    private static func image(_ p: SkyPicture) -> NSImage? {
        guard let data = CGDataProvider(data: Data(p.pixels) as CFData),
              let cg = CGImage(width: p.width, height: p.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: p.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: p.width, height: p.height))
    }

    /// Weather from hours ago says nothing about now.
    var weatherNow: LockWeather? { weather.flatMap { Date().timeIntervalSince($0.read) < 10800 ? $0 : nil } }

    // MARK: window

    static var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first }

    private func makePanel() -> LockStatusPanel? {
        guard let screen = Self.screen else { return nil }
        let p = LockStatusPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.canBecomeVisibleWithoutLogin = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.level = .screenSaver
        let host = LockSkyHost(rootView: LockSkyView())
        host.sizingOptions = []
        host.safeAreaRegions = []
        p.contentView = host
        return p
    }

    /// Shows it on the desktop for eight seconds.
    func preview() {
        guard !shown else { return }
        endPreview()
        if !locked { battery = WakeTint.batteryPercent(); away = AwayLine(since: Date(), battery: battery); covering = true }
        previewPanel = makePanel()
        previewPanel?.orderFrontRegardless()
        run()
        let work = DispatchWorkItem { MainActor.assumeIsolated { LockSky.shared.endPreview() } }
        previewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    func endPreview() {
        previewWork?.cancel(); previewWork = nil
        previewPanel?.orderOut(nil); previewPanel = nil
        hover = nil
        if !shown { stop() }
    }

    /// For the pictures: made-up data, and the sky of one moment.
    func pretend(_ date: Date, weather w: LockWeather, world a: [Headline], news b: [Headline], away line: AwayLine, battery level: Int) {
        (now, weather, world, news, away, battery, covering) = (date, w, a, b, line, level, true)
        let m = SkyMoment(date, latitude: Self.city.latitude, longitude: Self.city.longitude)
        let p = SkyPainter.paint(m, cover: w.cover, gloom: w.gloom, drift: 0, height: 930)
        (picture, soft, dark) = (Self.image(p), Self.image(p.glass()), m.altitude < -4)
    }
}

/// Notices browsers finishing a download. It only sees file names change, and never opens a file.
final class DownloadWatch {
    private var stream: FSEventStreamRef?
    private final class Box { let done: () -> Void; var waiting: [UInt64: String] = [:]; init(_ d: @escaping () -> Void) { done = d } }

    init(_ done: @escaping () -> Void) {
        let box = Unmanaged.passRetained(Box(done))
        var context = FSEventStreamContext(version: 0, info: box.toOpaque(), retain: nil, release: { p in p.map { Unmanaged<Box>.fromOpaque($0).release() } }, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: CFArray.self) as NSArray
            for i in 0..<count where flags[i] & UInt32(kFSEventStreamEventFlagItemRenamed) != 0 {
                guard let e = list[i] as? [String: Any], let path = e[kFSEventStreamEventExtendedDataPathKey as String] as? String,
                      let id = (e[kFSEventStreamEventExtendedFileIDKey as String] as? NSNumber)?.uint64Value else { continue }
                if let old = box.waiting.removeValue(forKey: id), old != path {
                    if AwayLine.isDownload(from: old, to: path) { box.done() }
                } else { box.waiting[id] = path }
            }
        }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagUseExtendedData
        guard let s = FSEventStreamCreate(nil, callback, &context, [NSHomeDirectory() + "/Downloads"] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1, UInt32(flags)) else { box.release(); return }
        FSEventStreamSetDispatchQueue(s, DispatchQueue(label: "veylit.downloads", qos: .utility))
        FSEventStreamStart(s)
        stream = s
    }

    func stop() {
        guard let s = stream else { return }
        FSEventStreamStop(s); FSEventStreamInvalidate(s); FSEventStreamRelease(s); stream = nil
    }
}

// MARK: - Views

private final class LockSkyHost: NSHostingView<LockSkyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        LockSky.shared.click(CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y))
    }
}

struct LockSpots: PreferenceKey {
    static let defaultValue: [LockSpot] = []
    static func reduce(value: inout [LockSpot], nextValue: () -> [LockSpot]) { value += nextValue() }
}

extension View {
    /// Lights up under the pointer, and opens the target when you click it.
    func opens(_ target: LockTarget, radius: CGFloat, reach: CGFloat = 0) -> some View {
        overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(LockSky.shared.hover == target ? 0.13 : 0)).padding(-reach))
            .background(GeometryReader { g in
                Color.clear.preference(key: LockSpots.self, value: [LockSpot(target: target, rect: g.frame(in: .named("sky")).insetBy(dx: -reach, dy: -reach))])
            })
    }
}

struct LockSkyView: View {
    var body: some View {
        let sky = LockSky.shared, city = LockSky.city
        GeometryReader { geo in
            ZStack(alignment: .top) {
                ZStack(alignment: .top) {
                    Color(red: 0.06, green: 0.1, blue: 0.2)
                    if let p = sky.picture {
                        Image(nsImage: p).resizable().interpolation(.high).frame(width: geo.size.width, height: geo.size.height)
                            .id(ObjectIdentifier(p)).transition(.opacity)
                    }
                    if let falling = sky.weatherNow?.falling, falling != .nothing, !Motion.reduceMotion {
                        FallingView(snow: falling == .snow).frame(width: geo.size.width, height: geo.size.height)
                    }
                    VStack(spacing: 0) {
                        Text(sky.now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.system(size: 24, weight: .semibold))
                        Text(Self.clock(sky.now)).font(.system(size: 112, weight: .semibold)).monospacedDigit().tracking(-2)
                        if let w = sky.weatherNow { Text(w.line(city.name)).font(.system(size: 18, weight: .medium)) }
                    }
                    .shadow(color: .black.opacity(0.28), radius: 9, y: 1)
                    .padding(.top, geo.size.height * 0.14)
                    Text("Touch ID, or start typing your password").font(.system(size: 14, weight: .light))
                        .padding(.horizontal, 20).padding(.vertical, 8)
                        .background(Capsule().fill(Color(red: 0.05, green: 0.07, blue: 0.14).opacity(0.45)))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, geo.size.height * 0.08)
                }
                .opacity(sky.covering ? 1 : 0)
                LockAwayView(notch: LockSky.screen?.safeAreaInsets.top ?? 0)
                VStack(spacing: 14) {
                    if !sky.world.isEmpty { LockNewsCard(name: "World", source: "BBC", stories: sky.world, site: .world()) }
                    if !sky.news.isEmpty { LockNewsCard(name: "News", source: "CBC", stories: sky.news, site: .news()) }
                    if CalendarModel.shared.connected, !Activities.shared.privacy { LockNextCard() }
                }
                .frame(width: 340)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 36).padding(.top, Self.top(geo.size.height))
                UsageDots()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 36).padding(.top, Self.top(geo.size.height))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .coordinateSpace(name: "sky")
        .onPreferenceChange(LockSpots.self) { new in MainActor.assumeIsolated { LockSky.shared.spots = new } }
    }

    /// The dots and the widgets start where the letters of the date start, which is a little under the top of their line.
    static func top(_ height: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 24, weight: .semibold)
        return (height * 0.14 + font.ascender - font.capHeight).rounded()
    }

    /// The hour and minutes, as the lock screen writes them: no AM or PM.
    static func clock(_ date: Date) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("jmm")
        f.amSymbol = ""; f.pmSymbol = ""
        return f.string(from: date).trimmingCharacters(in: .whitespaces)
    }
}

/// Clear glass: the same sky behind it, blurred, with a thin edge.
private struct SkyGlass: ViewModifier {
    func body(content: Content) -> some View {
        let sky = LockSky.shared, shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.vertical, 16)
            .shadow(color: Color(red: 0.03, green: 0.05, blue: 0.13).opacity(0.45), radius: 1.5, y: 1)
            .background {
                GeometryReader { geo in
                    let here = geo.frame(in: .named("sky")), full = LockSky.screen?.frame.size ?? here.size
                    if let soft = sky.soft {
                        Image(nsImage: soft).resizable().interpolation(.high).frame(width: full.width, height: full.height)
                            .offset(x: -here.minX, y: -here.minY)
                    }
                    if sky.dark { Color.white.opacity(0.07) } else { Color(red: 0.055, green: 0.094, blue: 0.22).opacity(0.26) }
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(.white.opacity(0.2), lineWidth: 1))
    }
}

private struct LockNewsCard: View {
    var name: String, source: String, stories: [Headline], site: LockTarget
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(name).font(.system(size: 14, weight: .regular))
            ForEach(stories, id: \.title) { s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.system(size: 16, weight: .light)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(s.detail(source, now: LockSky.shared.now)).font(.system(size: 13, weight: .light)).opacity(0.95)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opens(s.link.map { .web($0) } ?? site, radius: 9, reach: 5)
            }
        }
        .modifier(SkyGlass())
        .opens(site, radius: 22)
    }
}

private struct LockNextCard: View {
    var body: some View {
        let now = LockSky.shared.now, next = UpNext.make(BrainModel.shared.events, now: now)
        VStack(alignment: .leading, spacing: 10) {
            Text("Up next").font(.system(size: 14, weight: .regular))
            VStack(alignment: .leading, spacing: 2) {
                Text(next.title).font(.system(size: 20, weight: .light))
                Text(next.detail).font(.system(size: 13, weight: .light)).opacity(0.95)
            }
            ForEach(Array(next.later.enumerated()), id: \.offset) { _, l in
                HStack(alignment: .firstTextBaseline) {
                    Text(l.kind).font(.system(size: 16, weight: .light))
                    Spacer()
                    Text(l.time).font(.system(size: 13, weight: .light)).opacity(0.95)
                }
            }
        }
        .modifier(SkyGlass())
        .opens(.calendar(UpNext.day(BrainModel.shared.events, now: now)), radius: 22)
    }
}

/// One line that hangs from the notch.
private struct LockAwayView: View {
    var notch: CGFloat
    var body: some View {
        let sky = LockSky.shared, line = sky.away.parts(now: sky.now, battery: sky.battery)
        HStack(spacing: 22) {
            Text(line.away)
            if let b = line.battery { Label(b, systemImage: SystemModel.shared.batterySymbol) }
            if let d = line.downloads { Text(d) }
            if sky.waiting != nil { Text("Opens when you unlock").transition(.opacity) }
        }
        .font(.system(size: 15, weight: .light)).monospacedDigit()
        .padding(.horizontal, 28).padding(.top, notch + 8).padding(.bottom, 14)
        .frame(minWidth: 320)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 24, bottomTrailingRadius: 24, style: .continuous).fill(.black))
    }
}

/// Snow or rain, drawn by Core Animation so it costs next to nothing.
private struct FallingView: NSViewRepresentable {
    var snow: Bool

    final class Sheet: NSView {
        let emitter = CAEmitterLayer()
        var snow: Bool? { didSet { if snow != oldValue { fill() } } }
        override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.addSublayer(emitter); layer?.masksToBounds = true }
        required init?(coder: NSCoder) { nil }
        override func layout() {
            super.layout()
            emitter.frame = bounds
            emitter.emitterShape = .line
            emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 20)
            emitter.emitterSize = CGSize(width: bounds.width * 1.2, height: 1)
        }
        private func fill() {
            guard let snow else { return }
            let cell = CAEmitterCell()
            cell.contents = Self.drop(snow)
            cell.contentsScale = 2
            cell.emissionLongitude = -.pi / 2
            if snow {
                cell.birthRate = 9; cell.lifetime = 34; cell.velocity = 42; cell.velocityRange = 22; cell.emissionRange = 0.5
                cell.scale = 0.5; cell.scaleRange = 0.35; cell.alphaRange = 0.4; cell.color = CGColor(gray: 1, alpha: 0.9)
            } else {
                cell.birthRate = 90; cell.lifetime = 1.8; cell.velocity = 820; cell.velocityRange = 160
                cell.scale = 0.8; cell.scaleRange = 0.3; cell.color = CGColor(red: 0.86, green: 0.91, blue: 1, alpha: 0.4)
            }
            emitter.emitterCells = [cell]
            // Start with a full sky, not an empty one filling from the top.
            emitter.beginTime = CACurrentMediaTime() - (snow ? 30 : 2)
        }
        private static func drop(_ snow: Bool) -> CGImage? {
            let w = snow ? 12 : 3, h = snow ? 12 : 44
            guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            c.setFillColor(CGColor(gray: 1, alpha: 1))
            c.fillEllipse(in: CGRect(x: 0, y: 0, width: w, height: h))
            return c.makeImage()
        }
    }

    func makeNSView(context: Context) -> Sheet { let v = Sheet(frame: .zero); v.snow = snow; return v }
    func updateNSView(_ view: Sheet, context: Context) { view.snow = snow }
}
