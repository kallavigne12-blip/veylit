// The Today and Needs You cards. What they show comes from Brain.swift.

import AppKit
import SwiftUI

// MARK: - Today

enum DayLayout {
    static let row: CGFloat = 34

    /// How many lines of the day fit beside whatever else is going on.
    @MainActor static var lines: Int {
        let live = LiveCenter.shared
        let room = max(1, 4 - min(2, live.activities.count) - (live.notices.isEmpty ? 0 : 1))
        return min(room, max(1, DaySlot.rest(of: BrainModel.shared.events, now: Date()).count))
    }
    @MainActor static var showsDeadlines: Bool {
        LiveCenter.shared.activities.count < 2 && !DaySlot.ahead(BrainModel.shared.deadlines, now: Date()).isEmpty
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
        .onAppear { BrainModel.shared.openedDay() }
    }
}

private struct DayList: View {
    let now: Date
    var body: some View {
        let events = BrainModel.shared.events, slots = DaySlot.rest(of: events, now: now), calendar = CalendarModel.shared
        if !calendar.connected {
            HStack(spacing: Space.m) {
                Image(systemName: "calendar").font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.secondary).frame(width: 22)
                Text(!P.showCalendar ? "Your calendar is switched off in Settings" : (calendar.denied ? "Calendar access is off" : "See your day here")).font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
                if P.showCalendar {
                    Button(calendar.denied ? "Open Settings" : "Connect") {
                        if calendar.denied, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
                        else { CalendarEngine.shared.connect() }
                    }
                    .buttonStyle(ChipButtonStyle())
                }
            }
            .padding(.horizontal, Space.m).frame(maxHeight: .infinity)
        } else if slots.isEmpty {
            Button { BrainModel.openCalendar(DaySlot.next(of: events, now: now)?.start ?? now) } label: { HStack(spacing: Space.m) {
                Image(systemName: "checkmark.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.focus).frame(width: 22)
                Text("Nothing left today").font(.system(size: 13, weight: .medium)).fixedSize()
                if let next = DaySlot.next(of: events, now: now) {
                    Text("Next: \(next.title), \(next.start.formatted(.dateTime.weekday(.abbreviated).hour().minute()))").font(.system(size: 12)).foregroundStyle(Ink.tertiary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.m).frame(maxHeight: .infinity).contentShape(Rectangle()) }
            .buttonStyle(.plain).help("Open Google Calendar")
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
    @State private var hover = false

    var body: some View {
        HStack(spacing: Space.m) {
            Button { BrainModel.openCalendar(day) } label: {
                HStack(spacing: Space.m) {
                    switch slot {
                    case .event(let event): planned(event)
                    case .free(let from, let to): gap(from, to)
                    }
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Open this day in Google Calendar")
            if case .event(let event) = slot, event.join != nil {
                Button("Join") { BrainModel.open(event.join) }
                    .buttonStyle(ChipButtonStyle(prominent: event.start.timeIntervalSince(now) < 900, tint: Ink.focus))
            }
        }
        .padding(.horizontal, Space.m)
        .frame(height: DayLayout.row)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hover ? Ink.fill : .clear))
        .onHover { hover = $0 }
    }

    private var day: Date {
        switch slot {
        case .event(let event): return event.start
        case .free(let from, _): return from
        }
    }

    @ViewBuilder private func planned(_ event: BrainState.Event) -> some View {
        let on = event.start <= now
        if event.allDay {
            Text("All day").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.secondary).frame(width: 60, alignment: .leading)
        } else { time(event.start) }
        RoundedRectangle(cornerRadius: 1.5).fill(on ? Ink.focus : Ink.secondary).frame(width: 3, height: 20)
        Text(event.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
        if let place = event.place { Text(place).font(.system(size: 12)).foregroundStyle(Ink.tertiary).lineLimit(1) }
        Spacer(minLength: 4)
        if event.allDay {
            EmptyView()
        } else if on {
            Text("\(DaySlot.length(event.end.timeIntervalSince(now))) left").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.focus)
        } else {
            Text(DaySlot.length(event.end.timeIntervalSince(event.start))).font(.system(size: 11)).foregroundStyle(Ink.tertiary)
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
        let all = DaySlot.ahead(BrainModel.shared.deadlines, now: Date()), next = all.prefix(2)
        HStack(spacing: Space.s) {
            ForEach(Array(next)) { deadline in
                let when = DaySlot.when(deadline.due, now: Date())
                Button { BrainModel.open(deadline.link) } label: { HStack(spacing: 5) {
                    Image(systemName: "flag.fill").font(.system(size: 9.5)).foregroundStyle(when == "today" || when == "tomorrow" ? Ink.alarm : Ink.secondary)
                    Text(deadline.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(when).font(.system(size: 11.5)).foregroundStyle(Ink.secondary).fixedSize()
                }
                .padding(.horizontal, 10).frame(height: 26).background(Capsule().fill(Ink.fill)).contentShape(Capsule()) }
                .buttonStyle(PressScaleStyle()).help(deadline.title + ", " + deadline.due.formatted(date: .abbreviated, time: .omitted) + ". Click to open it in Trello.")
            }
            Spacer(minLength: 0)
            if all.count > 2, let board = TrelloNoteModel.shared.board {
                Button("\(all.count - 2) more") { BrainModel.open(URL(string: board.url)) }
                    .buttonStyle(.plain).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.tertiary).fixedSize().help("Open the board")
            }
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
        let brain = BrainModel.shared, mails = brain.mails
        Group {
            if let mail = mails.first(where: { $0.id == openID }) {
                DraftView(mail: mail) { withAnimation(Motion.snappy) { openID = nil } }
            } else if mails.isEmpty {
                VStack(spacing: 6) {
                    if !BrainModel.wantsMail, BrainModel.texts == .off, !BrainModel.wantsMessenger {
                        EmptyCard(symbol: "exclamationmark.circle", title: "Looking through your messages is off", detail: "Turn it on in Settings > Today & Alerts.")
                    } else if brain.blocked, brain.problem == nil {
                        EmptyCard(symbol: "message", title: "Veylit can't read your messages yet", detail: "Turn on Full Disk Access for Veylit, then open Veylit again.", actionTitle: "Open System Settings", action: { BrainModel.openDiskAccess() })
                    } else if !BrainModel.wantsMail {
                        EmptyCard(symbol: "checkmark.circle", title: "Nobody is waiting on you", detail: brain.textProblem ?? brain.messengerProblem ?? "Messages that need your answer show up here.")
                    } else if brain.checking {
                        EmptyCard(symbol: "envelope", title: "Looking through your mail…", detail: "Claude is searching for people who wait for your answer. It takes a minute or two.")
                    } else if let problem = brain.problem {
                        EmptyCard(symbol: "exclamationmark.triangle", title: problem, detail: "Veylit tries again by itself.", actionTitle: "Try Again", action: { brain.checkMail() })
                    } else if brain.checked == nil {
                        EmptyCard(symbol: "envelope", title: "Your mail hasn't been checked yet", detail: "Claude looks for people who wait for your answer.", actionTitle: "Check Now", action: { brain.checkMail() })
                    } else {
                        EmptyCard(symbol: "checkmark.circle", title: "Nobody is waiting on you", detail: BrainModel.texts == .off && !BrainModel.wantsMessenger ? "Emails that need your answer show up here." : "Emails and messages that need your answer show up here.")
                    }
                    if BrainModel.wantsMail { MailFoot() }
                }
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
                    if BrainModel.wantsMail { MailFoot() }
                }
            }
        }
        .frame(height: Self.height)
        .onAppear { brain.openedMail() }
    }
}

/// When Claude last looked, and a button to look again.
private struct MailFoot: View {
    var body: some View {
        let brain = BrainModel.shared
        HStack(spacing: Space.s) {
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Text(line(brain)).font(.system(size: 11)).foregroundStyle((brain.problem == nil && !brain.blocked) || brain.checking ? Ink.secondary : Ink.alarm).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            if brain.blocked, !brain.checking { Button("Allow…") { BrainModel.openDiskAccess() }.buttonStyle(ChipButtonStyle()).help("Turn on Full Disk Access, then open Veylit again") }
            if brain.checking { ProgressView().controlSize(.small) }
            else {
                Button { brain.checkMail(); brain.checkTexts(opened: true, now: true); brain.checkMessenger() } label: { Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(IconButtonStyle(size: 24)).help("Check everything now").accessibilityLabel("Check everything now")
            }
        }
        .frame(height: 26)
    }

    private func line(_ brain: BrainModel) -> String {
        if brain.checking { return "Claude is looking through your mail…" }
        if let problem = brain.problem { return problem }
        if brain.blocked { return "macOS blocks your \(brain.textsBlocked ? "texts" : "Messenger messages"). Allow Full Disk Access." }
        if let problem = brain.textProblem ?? brain.messengerProblem { return problem }
        guard let checked = brain.checked else { return "" }
        let ago = Date().timeIntervalSince(checked)
        return (ago < 60 ? "Checked just now" : "Checked \(DaySlot.length(ago)) ago") + ". Nothing is sent until you send it."
    }
}

private struct MailRow: View {
    let mail: BrainState.Mail
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) { HStack(spacing: Space.m) {
                Text(String(mail.from.prefix(1)).uppercased()).font(.system(size: 13, weight: .semibold, design: .rounded))
                    .frame(width: 30, height: 30).background(Circle().fill(Ink.selected))
                    .overlay(alignment: .bottomTrailing) {
                        if mail.isText { Image(systemName: "message.fill").font(.system(size: 9)).foregroundStyle(.green).offset(x: 2, y: 2).accessibilityLabel("Text message") }
                        else if mail.messenger == true { Image(systemName: "bolt.horizontal.circle.fill").font(.system(size: 11)).foregroundStyle(.blue).offset(x: 2, y: 2).accessibilityLabel("Messenger") }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(mail.from).font(.system(size: 13, weight: .semibold)).lineLimit(1).layoutPriority(1)
                        Text(mail.subject).font(.system(size: 12)).foregroundStyle(Ink.tertiary).lineLimit(1)
                    }
                    Text(mail.why).font(.system(size: 12)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(mail.draft.isEmpty ? "Open" : "See Draft").font(.system(size: 12, weight: .semibold)).foregroundStyle(hover ? Ink.primary : Ink.secondary)
            }
            .padding(.leading, Space.m).padding(.trailing, Space.s).frame(maxHeight: .infinity).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel("\(mail.from), \(mail.subject). \(mail.why)").accessibilityHint("Shows the message")
            // Only clears it. "No Answer Needed", inside, also teaches Claude.
            Button { BrainModel.shared.hide(mail); haptic() } label: { Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)) }
                .buttonStyle(IconButtonStyle(size: 26)).help("Remove it, until they write again").accessibilityLabel("Remove \(mail.from)")
                .padding(.trailing, Space.s)
        }
        .frame(height: NeedsCard.row - 2)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hover ? Ink.fillHover : Ink.fill))
        .onHover { hover = $0 }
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
                Text(mail.draft.isEmpty ? mail.from : "Reply to \(mail.from)").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(mail.subject).font(.system(size: 12)).foregroundStyle(Ink.tertiary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 26)
            ScrollView(.vertical) {
                Text(mail.draft.isEmpty ? mail.why : mail.draft).font(.system(size: 13)).foregroundStyle(Ink.primary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Space.m).frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.well))
            HStack(spacing: Space.s) {
                Button("No Answer Needed") { BrainModel.shared.correct(mail, needs: false); BrainModel.shared.hide(mail); back() }.buttonStyle(ChipButtonStyle())
                    .help(mail.isText && BrainModel.texts == .drafts ? "Hides it, and Claude learns from it" : "Hides it, until they write again")
                Spacer(minLength: 0)
                if mail.link != nil {
                    Button(mail.messenger == true ? "Open Messenger" : mail.isText ? "Open in Messages" : "Open in Gmail") {
                        guard mail.messenger == true else { return BrainModel.open(mail.link) }
                        // Veylit can't see your answer there, so opening it counts as one.
                        BrainModel.openInChrome(mail.link); BrainModel.shared.hide(mail); back()
                    }.buttonStyle(ChipButtonStyle())
                }
                if !mail.draft.isEmpty { Button(copied ? "Copied" : "Copy Draft") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(mail.draft, forType: .string)
                    copied = true
                    haptic()
                }
                .buttonStyle(ChipButtonStyle(prominent: true, tint: Ink.focus)) }
            }
            .frame(height: 28)
        }
    }
}
