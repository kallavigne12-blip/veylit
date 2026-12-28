// The Today, Needs You and Ask cards. What they show comes from Brain.swift.

import AppKit
import SwiftUI

/// Says that what you see is made up.
private struct SampleTag: View {
    var body: some View {
        if BrainModel.shared.isSample {
            Text("Sample").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.alarm)
                .padding(.horizontal, 6).frame(height: 16).background(Capsule().fill(Ink.alarm.opacity(0.16)))
                .help("Made-up data, until the helper app is connected.")
        }
    }
}

// MARK: - Today

enum DayLayout {
    static let row: CGFloat = 34

    /// How many lines of the day fit beside whatever else is going on.
    @MainActor static var lines: Int {
        let live = LiveCenter.shared
        let room = max(1, 4 - min(2, live.activities.count) - (live.notices.isEmpty ? 0 : 1))
        return min(room, max(1, DaySlot.rest(of: BrainModel.shared.state.events, now: Date()).count))
    }
    @MainActor static var showsDeadlines: Bool {
        LiveCenter.shared.activities.count < 2 && !DaySlot.ahead(BrainModel.shared.state.deadlines, now: Date()).isEmpty
    }
    @MainActor static var height: CGFloat {
        let live = LiveCenter.shared
        let activities = min(2, live.activities.count)
        var h = CGFloat(activities) * 60 + CGFloat(lines) * row + 46
        var blocks = activities + 2
        if showsDeadlines { h += 30; blocks += 1 }
        if !live.notices.isEmpty { h += 30; blocks += 1 }
        return h + CGFloat(blocks - 1) * Space.s
    }
}

struct DayCard: View {
    var body: some View {
        let live = LiveCenter.shared
        VStack(spacing: Space.s) {
            ForEach(live.activities.prefix(2)) { a in
                Well(vertical: 6) { ActivityRow(activity: a) }.frame(height: 60)
            }
            TimelineView(.periodic(from: .now, by: 30)) { context in
                DayList(now: context.date)
            }
            .frame(height: CGFloat(DayLayout.lines) * DayLayout.row)
            if DayLayout.showsDeadlines { DeadlineRow() }
            AlarmRow()
            if let latest = live.notices.first { NoticeRow(notice: latest) }
            Spacer(minLength: 0)
        }
    }
}

private struct DayList: View {
    let now: Date
    var body: some View {
        let slots = DaySlot.rest(of: BrainModel.shared.state.events, now: now)
        if slots.isEmpty {
            HStack(spacing: Space.m) {
                Image(systemName: "checkmark.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.focus).frame(width: 22)
                Text("Nothing left today").font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.m).frame(maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(slots) { slot in SlotRow(slot: slot, now: now) }
                }
            }
        }
    }
}

private struct SlotRow: View {
    let slot: DaySlot
    let now: Date

    var body: some View {
        HStack(spacing: Space.m) {
            switch slot {
            case .event(let event): planned(event)
            case .free(let from, let to): gap(from, to)
            }
        }
        .padding(.horizontal, Space.m)
        .frame(height: DayLayout.row)
    }

    @ViewBuilder private func planned(_ event: BrainState.Event) -> some View {
        let on = event.start <= now
        time(event.start)
        RoundedRectangle(cornerRadius: 1.5).fill(on ? Ink.focus : Ink.secondary).frame(width: 3, height: 20)
        Text(event.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
        if let place = event.place { Text(place).font(.system(size: 12)).foregroundStyle(Ink.tertiary).lineLimit(1) }
        Spacer(minLength: 4)
        if on {
            Text("\(DaySlot.length(event.end.timeIntervalSince(now))) left").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.focus)
        } else {
            Text(DaySlot.length(event.end.timeIntervalSince(event.start))).font(.system(size: 11)).foregroundStyle(Ink.tertiary)
        }
        if event.join != nil {
            Button("Join") { BrainModel.open(event.join) }
                .buttonStyle(ChipButtonStyle(prominent: event.start.timeIntervalSince(now) < 900, tint: Ink.focus))
        }
    }

    @ViewBuilder private func gap(_ from: Date, _ to: Date?) -> some View {
        time(from)
        RoundedRectangle(cornerRadius: 1.5).strokeBorder(Ink.quaternary, style: StrokeStyle(lineWidth: 1, dash: [2, 2])).frame(width: 3, height: 20)
        Text(to.map { "Free for \(DaySlot.length($0.timeIntervalSince(from)))" } ?? "Free for the rest of the day")
            .font(.system(size: 12.5)).foregroundStyle(Ink.secondary).lineLimit(1)
        Spacer(minLength: 0)
    }

    private func time(_ date: Date) -> some View {
        Text(date <= now ? "Now" : date.formatted(date: .omitted, time: .shortened))
            .font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(Ink.secondary)
            .frame(width: 60, alignment: .leading)
    }
}

private struct DeadlineRow: View {
    var body: some View {
        let next = DaySlot.ahead(BrainModel.shared.state.deadlines, now: Date()).prefix(2)
        HStack(spacing: Space.s) {
            ForEach(Array(next)) { deadline in
                let when = DaySlot.when(deadline.due, now: Date())
                HStack(spacing: 5) {
                    Image(systemName: "flag.fill").font(.system(size: 9.5)).foregroundStyle(when == "today" || when == "tomorrow" ? Ink.alarm : Ink.secondary)
                    Text(deadline.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(when).font(.system(size: 11.5)).foregroundStyle(Ink.secondary).fixedSize()
                }
                .padding(.horizontal, 10).frame(height: 26).background(Capsule().fill(Ink.fill))
            }
            Spacer(minLength: 0)
            SampleTag()
        }
        .frame(height: 30)
    }
}

private struct NoticeRow: View {
    let notice: LiveNotice
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: notice.symbol).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(notice.tint).frame(width: 16)
            Text(notice.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(notice.detail).font(.system(size: 12)).foregroundStyle(Ink.tertiary).lineLimit(1)
            Spacer(minLength: 4)
            Button { withAnimation(Motion.smooth) { LiveCenter.shared.notices.removeAll() } } label: { Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)) }
                .buttonStyle(IconButtonStyle(size: 18)).help("Clear alerts")
        }
        .padding(.horizontal, 6).frame(height: 30)
    }
}

// MARK: - Needs you

struct NeedsCard: View {
    static let row: CGFloat = 52
    static let height: CGFloat = row * 3 + 12 + 26
    @State private var openID: String?

    var body: some View {
        let mails = BrainModel.shared.state.mails
        Group {
            if let mail = mails.first(where: { $0.id == openID }) {
                DraftView(mail: mail) { withAnimation(Motion.snappy) { openID = nil } }
            } else if mails.isEmpty {
                EmptyCard(symbol: "checkmark.circle", title: "Nobody is waiting on you", detail: "Emails that need your answer show up here.")
            } else {
                VStack(spacing: 6) {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(mails) { mail in
                                MailRow(mail: mail) { withAnimation(Motion.snappy) { openID = mail.id } }
                            }
                        }
                    }
                    .frame(height: Self.row * 3 + 12 - 6)
                    HStack {
                        Text(BrainModel.shared.problem ?? "Nothing is sent until you send it.").font(.system(size: 11)).foregroundStyle(Ink.secondary).lineLimit(1)
                        Spacer(minLength: Space.s)
                        SampleTag()
                    }
                    .frame(height: 26)
                }
            }
        }
        .frame(height: Self.height)
    }
}

private struct MailRow: View {
    let mail: BrainState.Mail
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.m) {
                Text(String(mail.from.prefix(1)).uppercased()).font(.system(size: 13, weight: .semibold, design: .rounded))
                    .frame(width: 30, height: 30).background(Circle().fill(Ink.selected))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(mail.from).font(.system(size: 13, weight: .semibold)).lineLimit(1).layoutPriority(1)
                        Text(mail.subject).font(.system(size: 12)).foregroundStyle(Ink.tertiary).lineLimit(1)
                    }
                    Text(mail.why).font(.system(size: 12)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("See Draft").font(.system(size: 12, weight: .semibold)).foregroundStyle(hover ? Ink.primary : Ink.secondary)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.tertiary)
            }
            .padding(.horizontal, Space.m).frame(height: NeedsCard.row - 2)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hover ? Ink.fillHover : Ink.fill))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel("\(mail.from), \(mail.subject). \(mail.why)").accessibilityHint("Shows the draft")
    }
}

private struct DraftView: View {
    let mail: BrainState.Mail
    let back: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)) }
                    .buttonStyle(IconButtonStyle(size: 26, filled: true)).help("Back").accessibilityLabel("Back")
                Text("Reply to \(mail.from)").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(mail.subject).font(.system(size: 12)).foregroundStyle(Ink.tertiary).lineLimit(1)
                Spacer(minLength: 0)
                SampleTag()
            }
            .frame(height: 26)
            ScrollView(.vertical) {
                Text(mail.draft).font(.system(size: 13)).foregroundStyle(Ink.primary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Space.m).frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.well))
            HStack(spacing: Space.s) {
                Spacer(minLength: 0)
                if mail.link != nil {
                    Button("Open in Gmail") { BrainModel.open(mail.link) }.buttonStyle(ChipButtonStyle())
                }
                Button(copied ? "Copied" : "Copy Draft") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(mail.draft, forType: .string)
                    copied = true
                    haptic()
                }
                .buttonStyle(ChipButtonStyle(prominent: true, tint: Ink.focus))
            }
            .frame(height: 28)
        }
    }
}

// MARK: - Ask

struct AskCard: View {
    static let height: CGFloat = 104
    @FocusState private var typing: Bool

    var body: some View {
        let brain = BrainModel.shared
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.focus)
                TextField("Ask Claude anything", text: Binding(get: { brain.question }, set: { brain.question = $0 }))
                    .textFieldStyle(.plain).font(.system(size: 15)).focused($typing)
                    .onSubmit { brain.ask() }
                Button { brain.ask() } label: { Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)) }
                    .buttonStyle(IconButtonStyle(size: 28, filled: true))
                    .disabled(BrainModel.askURL(brain.question) == nil)
                    .help("Ask Claude").accessibilityLabel("Ask Claude")
            }
            .padding(.horizontal, Space.m).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.well))
            HStack(spacing: Space.s) {
                ForEach(["Plan my afternoon", "Help me write an email"], id: \.self) { idea in
                    Button(idea) { brain.question = idea; typing = true }.buttonStyle(ChipButtonStyle())
                }
                Spacer(minLength: 0)
                Text("Opens in Claude").font(.system(size: 11)).foregroundStyle(Ink.tertiary)
            }
            .frame(height: 28)
        }
        .frame(height: Self.height)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { typing = true } }
    }
}
