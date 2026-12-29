// The dots at the top left of the locked screen, and the Claude Usage page in Settings.

import AppKit
import SwiftUI
import Observation

@MainActor @Observable
final class UsageModel {
    static let shared = UsageModel()

    private(set) var week: UsageWeek?
    private(set) var rows: [UsageRow] = []
    private(set) var checking = false
    private(set) var problem: String?
    /// Until it has seen the week move while only this Mac worked, the split is rough.
    private(set) var learning = true
    @ObservationIgnored private var asked = Date.distantPast
    @ObservationIgnored private var pretending = false
    @ObservationIgnored private let reader = Reader()

    /// Reads the logs away from the main thread, one time after the other.
    private actor Reader {
        let scan = UsageScan()
        func entries(since: Date) -> [UsageEntry] {
            scan.entries(since: since) + UsageLog.all(since: since).enumerated().map { i, r in
                UsageEntry(key: r.kind == .mail ? UsageRow.mail : UsageRow.cards, time: r.time, cost: r.cost, run: "\(r.kind.rawValue)-\(i)", ok: r.ok)
            }
        }
    }

    static var on: Bool { P.bool("usageDots", true) }

    func start() {
        guard !P.testCopy else { return }
        UsageLog.file = P.support("Usage").appendingPathComponent("runs.jsonl")
        if let d = P.defaults.data(forKey: "usageWeek"), let w = try? JSONDecoder().decode(UsageWeek.self, from: d) { week = w }
    }

    /// The last answer counts for half a day, and never past the end of its week.
    var current: UsageWeek? { week.flatMap { pretending || ($0.resets > Date() && Date().timeIntervalSince($0.read) < 43200) ? $0 : nil } }

    /// Every ten minutes while the screen is on. Asking uses nothing of the plan.
    func refresh(after seconds: TimeInterval = 600) {
        guard Self.on, !pretending, !P.testCopy, !checking, Date().timeIntervalSince(asked) >= seconds, CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
        guard let program = CardFill.program() else { problem = "Claude Code isn't installed on this Mac."; return }
        checking = true; asked = Date()
        Task {
            defer { checking = false }
            let answer = await CardFill.run(Data(), program: program, arguments: UsageWeek.arguments, mail: false, seconds: 30)
            guard let new = answer.flatMap({ UsageWeek.parse($0, now: Date()) }) else { problem = "Claude didn't say how much of your week is used."; return }
            problem = nil
            week = new
            P.set(try? JSONEncoder().encode(new), "usageWeek")
            split(await reader.entries(since: Date().addingTimeInterval(-35 * 86400)), new)
        }
    }

    private func split(_ entries: [UsageEntry], _ week: UsageWeek) {
        let now = Date()
        let local = entries.filter { $0.time >= week.start }.reduce(0) { $0 + $1.cost }
        var samples = P.defaults.data(forKey: "usageSamples").flatMap { try? JSONDecoder().decode([UsageMath.Sample].self, from: $0) } ?? []
        if samples.last?.percent != week.percent || abs(samples.last!.resets.timeIntervalSince(week.resets)) > 7200 {
            samples.append(.init(resets: week.resets, percent: week.percent, local: local))
            samples = samples.filter { now.timeIntervalSince($0.resets) < 28 * 86400 }
            P.set(try? JSONEncoder().encode(samples), "usageSamples")
        }
        let rate = UsageMath.rate(samples)
        learning = rate == nil
        let sorted = UsageMath.order(UsageMath.rows(entries, week: week, rate: rate, now: now), saved: P.defaults.stringArray(forKey: "usageOrder") ?? [])
        P.set(sorted.saved, "usageOrder")
        withAnimation(Motion.smooth) { rows = sorted.rows }
    }

    func moveUp(_ row: UsageRow) {
        guard let i = rows.firstIndex(of: row), i > 0, row.key != UsageRow.other else { return }
        withAnimation(Motion.smooth) { rows.swapAt(i, i - 1) }
        P.set(rows.map(\.key).filter { $0 != UsageRow.other }, "usageOrder")
    }

    /// Made-up numbers, for tests/Pictures.swift.
    func pretend(_ percent: Double, _ new: [UsageRow]) {
        pretending = true; learning = false
        week = UsageWeek(percent: percent, resets: Date().addingTimeInterval(4 * 86400), read: Date()); rows = new
    }
}

/// No names: how much of the week is used, then a row of dots for each automation, always in the same place.
struct UsageDots: View {
    static let dot: CGFloat = 9.4, step: CGFloat = 13.775, width = dot + step * CGFloat(UsageRow.places - 1)
    private static let font = NSFont.systemFont(ofSize: 15, weight: .light)
    var body: some View {
        let m = UsageModel.shared
        if UsageModel.on, let week = m.current, !m.rows.isEmpty {
            let lines = UsageRow.dots(m.rows)
            let dot = Self.dot, step = Self.step, tall = Self.font.capHeight, first = tall + 14
            ZStack(alignment: .topLeading) {
                // The digits start exactly at the top, like the letters of the date.
                Text("\(Int(week.percent.rounded()))%").font(.system(size: 15, weight: .light)).monospacedDigit().fixedSize()
                    .offset(y: Self.font.capHeight - Self.font.ascender)
                Canvas { c, _ in
                    // The number keeps its room, so the bar never moves.
                    let bar = CGRect(x: 48, y: (tall - dot) / 2, width: Self.width - 48, height: dot)
                    c.stroke(Path(roundedRect: bar.insetBy(dx: 0.5, dy: 0.5), cornerRadius: dot / 2), with: .color(.white.opacity(0.75)), lineWidth: 1)
                    if week.percent > 0 {
                        c.fill(Path(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: max(dot, bar.width * min(1, week.percent / 100)), height: dot), cornerRadius: dot / 2), with: .color(.white))
                    }
                    for (r, line) in lines.enumerated() {
                        for i in 0..<UsageRow.places {
                            let box = CGRect(x: CGFloat(i) * step, y: first + step * CGFloat(r), width: dot, height: dot)
                            // Full up to the usual share, grey above it, and empty to the end of the bar.
                            if i < line.full + line.over { c.fill(Path(ellipseIn: box), with: .color(.white.opacity(i < line.full ? 1 : 0.5))) }
                            else { c.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(.white.opacity(0.75)), lineWidth: 1) }
                        }
                    }
                }
            }
            .frame(width: Self.width, height: first + step * CGFloat(lines.count - 1) + dot, alignment: .topLeading)
            .shadow(color: Color(red: 0.03, green: 0.05, blue: 0.13).opacity(0.35), radius: 2, y: 1)
            // The bar opens your limits, and each row what it stands for.
            .overlay(alignment: .topLeading) {
                Color.clear.frame(width: Self.width + 12, height: 22).opens(.limits(), radius: 7).offset(x: -6, y: (tall - 22) / 2)
                ForEach(Array(m.rows.enumerated()), id: \.element.key) { r, row in
                    Color.clear.frame(width: Self.width + 12, height: step).opens(.usage(row.key), radius: step / 2)
                        .offset(x: -6, y: first + step * CGFloat(r) - (step - dot) / 2)
                }
            }
            .accessibilityHidden(true)
        }
    }
}

struct UsagePane: View {
    @AppStorage("usageDots") private var dots = true
    @AppStorage("mailEvery") private var every = 1
    @AppStorage("mailModel") private var mailModel = "sonnet"
    @AppStorage("cardModel") private var cardModel = "opus"
    var body: some View {
        let m = UsageModel.shared
        Form {
            Section { PaneHeader(pane: .usage, detail: "See which of your automations use the most of your Claude plan, and make them use less.") }
            Section {
                Toggle("Show the dots on the lock screen", isOn: $dots).onChange(of: dots) { _, on in if on { m.refresh(after: 0) } }
                LabeledContent("This week") {
                    if let w = m.current { Text("\(Int(w.percent.rounded()))% used, starts again \(w.resets.formatted(.dateTime.weekday(.wide).hour().minute()))") }
                    else { Text(m.checking ? "Looking…" : m.problem ?? "Not read yet") }
                }
            } footer: {
                Text("The bar shows how much of your week is used. The 20 dots under it split that part between your automations, so each dot is 5% of what you used. Grey dots are above what that automation usually takes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if m.current != nil, !m.rows.isEmpty {
                Section {
                    ForEach(m.rows) { row in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.name)
                                Text(Self.detail(row)).font(.caption).foregroundStyle(row.isOver ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            }
                            Spacer()
                            Text(m.learning && row.key == UsageRow.rest ? "Not known yet" : Self.percent(row.share)).monospacedDigit().foregroundStyle(.secondary)
                            Button { m.moveUp(row) } label: { Image(systemName: "chevron.up") }
                                .buttonStyle(.borderless).help("Move up").accessibilityLabel("Move \(row.name) up")
                                .disabled(row.id == m.rows.first?.id || row.key == UsageRow.other)
                        }
                    }
                } header: { Text("Rows, from top to bottom") } footer: {
                    Text((m.learning ? "The split is still rough: until Veylit has seen your week move a little, chats and cloud work count with your projects. " : "")
                         + "Claude only shares one number for the whole week, so each part is an estimate, from the size of the work done on this Mac. Chats and cloud is what's left, and can't be split.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Look for emails", selection: $every) {
                    Text("Every hour").tag(1); Text("Every 2 hours").tag(2); Text("Every 4 hours").tag(4); Text("Only when I open Needs You").tag(0)
                }
                Picker("Model for Needs You", selection: $mailModel) { Text("Sonnet").tag("sonnet"); Text("Haiku, uses less").tag("haiku") }
                Picker("Model for Trello cards", selection: $cardModel) { Text("Opus").tag("opus"); Text("Sonnet, uses less").tag("sonnet"); Text("Haiku, uses the least").tag("haiku") }
            } header: { Text("Use less") } footer: {
                Text("A smaller model uses less of your plan and can make more mistakes.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { m.refresh(after: 60) }
    }

    static func percent(_ v: Double) -> String { v < 0.05 ? "0%" : v < 1 ? "\(v.formatted(.number.precision(.fractionLength(1))))%" : "\(Int(v.rounded()))%" }

    static func detail(_ row: UsageRow) -> String {
        guard row.key != UsageRow.rest else { return "What this Mac can't see" }
        let own = row.key == UsageRow.mail || row.key == UsageRow.cards
        var parts = [row.runs == 0 ? "Not used this week" : "\(row.runs) \(own ? "run" : "conversation")\(row.runs == 1 ? "" : "s")"]
        if row.runs > 0, row.share > 0 { parts.append("about \(max(0.01, row.share / Double(row.runs)).formatted(.number.precision(.significantDigits(1...2))))% each") }
        if row.failed > 0 { parts.append("\(row.failed) without an answer") }
        if let t = row.times { parts.append("\(t.formatted(.number.precision(.significantDigits(1...2)))) times the usual") } else if row.isOver { parts.append("more than usual") }
        return parts.joined(separator: ", ")
    }
}
