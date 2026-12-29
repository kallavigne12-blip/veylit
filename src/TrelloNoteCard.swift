// The Note tab: where you write, and the cards it will make. TrelloNote.swift does the work.

import AppKit
@preconcurrency import EventKit
import SwiftUI

private extension CardList {
    var short: String {
        switch self {
        case .evaluations: return "ÉVAL"
        case .school: return "SCHOOL"
        case .other: return "OTHER"
        case .event: return "EVENT"
        }
    }
}

private extension CardKind {
    var color: Color {
        switch self {
        case .exam: return .red
        case .handIn: return .orange
        case .presentation: return .purple
        case .study: return .yellow
        case .meeting: return .blue
        case .plain: return Ink.quaternary
        }
    }
}

struct TrelloNoteCard: View {
    static let row: CGFloat = 32
    static let checkRow: CGFloat = 56
    private static let editor: CGFloat = 60
    private static let foot: CGFloat = 28
    /// More than this scroll.
    private static let rows = 3
    /// Two, because the writing box is above them.
    private static let confirmRows = 2
    @FocusState private var typing: Bool

    @MainActor static var height: CGFloat {
        let note = TrelloNoteModel.shared
        if note.checking { return foot * 2 + Space.s + CGFloat(max(1, min(rows, note.added.count))) * checkRow }
        let list = note.drafts.isEmpty ? CGFloat(min(confirmRows, note.unconfirmed.count)) * checkRow : CGFloat(min(rows, note.drafts.count)) * row
        return editor + Space.s + foot + (list > 0 ? list + Space.s : 0)
    }

    var body: some View {
        let note = TrelloNoteModel.shared
        Group { if note.checking { check } else { write } }
            .frame(height: Self.height, alignment: .top)
            .onAppear { note.lookAtCalendar(); if !note.checking { note.refresh() } }
    }

    // MARK: writing

    private var write: some View {
        let note = TrelloNoteModel.shared
        return VStack(spacing: Space.s) {
            writing
            if !note.drafts.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(note.drafts.indices, id: \.self) { i in
                            if note.drafts.indices.contains(i) {
                                CardLine(card: note.drafts[i]) { note.change(i, to: $0) }
                            }
                        }
                    }
                }
                .scrollDisabled(note.drafts.count <= Self.rows)
                .frame(height: CGFloat(min(Self.rows, note.drafts.count)) * Self.row)
            } else if !note.unconfirmed.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) { ForEach(note.unconfirmed) { one in ConfirmRow(one: one) } }
                }
                .scrollDisabled(note.unconfirmed.count <= Self.confirmRows)
                .frame(height: CGFloat(min(Self.confirmRows, note.unconfirmed.count)) * Self.checkRow)
            }
            NoteFoot()
        }
        .modifier(PastesPictures())
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { typing = true } }
    }

    private var writing: some View {
        let note = TrelloNoteModel.shared
        return ZStack(alignment: .topLeading) {
            TextEditor(text: Binding(get: { note.text }, set: { note.text = $0 }))
                .font(.system(size: 14)).foregroundStyle(Ink.primary)
                .scrollContentBackground(.hidden).scrollIndicators(.never)
                .focused($typing)
                .onExitCommand { IslandController.shared?.collapse() }
            if note.text.isEmpty, note.pictures.isEmpty {
                // The editor keeps 5 points free on its left.
                Text("exam stats 12 feb 30%, souper samedi 19h, or paste a picture").font(.system(size: 14)).foregroundStyle(Ink.quaternary)
                    .padding(.leading, 5).allowsHitTesting(false)
            }
        }
        .padding(.trailing, note.pictures.isEmpty ? 0 : CGFloat(note.pictures.count) * (40 + Space.xs) + Space.s)
        .overlay(alignment: .trailing) { NotePictureStrip() }
        .padding(.horizontal, Space.s).padding(.vertical, Space.s)
        .frame(height: Self.editor)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.well))
    }

    // MARK: checking

    private var check: some View {
        let note = TrelloNoteModel.shared
        return VStack(spacing: 0) {
            HStack(spacing: Space.s) {
                Image(systemName: "checklist").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.focus)
                Text(CardCheck.title(note.added.count)).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
            .frame(height: Self.foot)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) { ForEach(note.added) { one in CheckRow(one: one) } }
            }
            .scrollDisabled(note.added.count <= Self.rows)
            .frame(height: CGFloat(max(1, min(Self.rows, note.added.count))) * Self.checkRow)
            .padding(.bottom, Space.s)
            HStack(spacing: Space.s) {
                NoteStatus(quiet: "Evaluations and events go in your calendar when you press All good.")
                Spacer(minLength: 0)
                Button("Later") { note.postponeCheck() }.buttonStyle(ChipButtonStyle())
                Button("All good  ⌘↩") { note.finishCheck() }
                    .buttonStyle(ChipButtonStyle(prominent: note.phase != .sending, tint: Ink.focus))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(note.phase == .sending)
            }
            .frame(height: Self.foot)
        }
    }
}

/// One card: its list, its title and its date. All three can be changed here.
private struct CardLine: View {
    let card: CardDraft
    var urgent = false
    /// False when the card sits in a list the note doesn't use.
    var listed = true
    var showsPlace = true
    /// Why the date looks wrong.
    var doubt: String?
    let change: (CardDraft) -> Void
    @State private var picking = false

    private func with(_ edit: (inout CardDraft) -> Void) { var new = card; edit(&new); change(new) }

    var body: some View {
        HStack(spacing: Space.s) {
            lists
            Circle().fill(card.list == .event ? Color.blue : card.kind.color).frame(width: 7, height: 7).help(card.list == .event ? "No Trello card" : card.kind.label.map { "The \($0) label" } ?? "No label")
            TextField("Title", text: Binding(get: { card.title }, set: { title in if title != card.title { with { $0.title = title } } }))
                .textFieldStyle(.plain).font(.system(size: 13, weight: .semibold)).help(card.title)
            if showsPlace, let place = card.place {
                Text(place).font(.system(size: 11.5)).foregroundStyle(Ink.tertiary).lineLimit(1).fixedSize()
            }
            date
        }
        .frame(height: TrelloNoteCard.row)
    }

    private var lists: some View {
        HStack(spacing: 0) {
            ForEach(CardList.allCases, id: \.self) { list in
                let on = listed && card.list == list
                Button { with { $0.list = list } } label: {
                    Text(list.short).font(.system(size: 9.5, weight: .bold)).foregroundStyle(on ? Color.black : Ink.tertiary)
                        .padding(.horizontal, 7).frame(height: 19)
                        .background(Capsule().fill(on ? Color.white.opacity(0.92) : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).help(list == .event ? "Only in your calendar, without a Trello card" : "Put it in \(list.name)").accessibilityLabel(list.name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(Capsule().fill(Ink.well)).fixedSize()
    }

    private func set(_ date: Date) { with { $0.date = $0.hasTime ? date : Calendar.current.startOfDay(for: date) } }

    @ViewBuilder private var date: some View {
        if picking {
            DatePicker("Date", selection: Binding(get: { card.date ?? Date() }, set: { set($0) }), displayedComponents: card.hasTime ? [.date, .hourAndMinute] : .date)
                .labelsHidden().datePickerStyle(.field).controlSize(.small).fixedSize()
            Button { picking = false } label: { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                .buttonStyle(IconButtonStyle(size: 22, filled: true)).help("Keep this date").accessibilityLabel("Keep this date")
        } else {
            let missing = card.needsDate && listed
            Button {
                if card.date == nil { set(Date().addingTimeInterval(86400)) }
                picking = true
            } label: {
                Text(when(missing)).font(.system(size: 11.5, weight: missing || doubt != nil ? .semibold : .medium)).monospacedDigit()
                    .foregroundStyle(missing || doubt != nil ? Ink.alarm : (card.date == nil ? Ink.quaternary : Ink.secondary)).lineLimit(1).fixedSize()
                    .padding(.horizontal, missing ? 8 : 0).frame(height: 22)
                    .background(Capsule().fill(missing ? Ink.alarm.opacity(urgent ? 0.34 : 0.16) : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(missing ? "Your calendar needs a date" : doubt ?? "Change the date")
        }
    }

    private func when(_ missing: Bool) -> String {
        guard let date = card.date else { return missing ? "Add a date" : "No date" }
        let day = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return card.hasTime ? day + ", " + date.formatted(date: .omitted, time: .shortened) : day
    }
}

/// An evaluation that is in Trello and not in the calendar yet. The circle confirms it.
private struct ConfirmRow: View {
    let one: AddedCard
    @State private var hover = false

    var body: some View {
        let note = TrelloNoteModel.shared
        let card = note.checked(one), off = note.dropped.contains(one.id)
        HStack(alignment: .top, spacing: Space.s) {
            Button { note.confirm(one) } label: {
                Image(systemName: hover ? "checkmark.circle.fill" : "circle").font(.system(size: 16, weight: .medium)).foregroundStyle(hover ? Ink.focus : Ink.secondary)
                    .frame(width: 24, height: TrelloNoteCard.row).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hover = $0 }.disabled(note.phase == .sending)
            .help(off ? (one.isLocal ? "Forget it" : "Take it off the board") : (card.list == .evaluations || card.list == .event ? "It's right. Put it in my calendar" : "It's right"))
            .accessibilityLabel("Confirm \(card.title)")
            CheckRow(one: one)
        }
    }
}

/// A card that is already in Trello, with the words it came from.
private struct CheckRow: View {
    let one: AddedCard

    var body: some View {
        let note = TrelloNoteModel.shared
        let card = note.checked(one), off = note.dropped.contains(one.id), doubt = note.doubt(one)
        VStack(spacing: 0) {
            CardLine(card: card, urgent: note.asksForDate, listed: !one.elsewhere || card.list != one.card.list, showsPlace: false, doubt: doubt) { note.fix(one.id, to: $0) }
                .disabled(off)
            HStack(spacing: Space.s) {
                Text(one.card.words.isEmpty ? "On your Trello board, and not in your calendar" : (one.before == nil ? "You wrote: " : "Updated card. You wrote: ") + one.card.words).font(.system(size: 11.5)).foregroundStyle(Ink.tertiary).lineLimit(1).truncationMode(.tail).help(one.card.words)
                if let doubt {
                    Label(doubt, systemImage: "exclamationmark.triangle.fill").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.alarm)
                        .lineLimit(1).truncationMode(.tail).layoutPriority(1).help(doubt)
                } else if !one.filled.isEmpty {
                    let added = CardFill.summary(one.filled) + (one.noMail == true ? ". Gmail wasn't checked" : "")
                    Label(added, systemImage: "sparkles").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.focus)
                        .lineLimit(1).truncationMode(.tail).layoutPriority(1).help(added)
                } else if !one.seen, P.bool("noteFill", true) {
                    Text("AI didn't check this one").font(.system(size: 11.5)).foregroundStyle(Ink.alarm).lineLimit(1).fixedSize()
                } else if one.noMail == true {
                    Text("Gmail wasn't checked").font(.system(size: 11.5)).foregroundStyle(Ink.alarm).lineLimit(1).fixedSize()
                }
                Spacer(minLength: 0)
                if let mail = one.mail, let url = URL(string: mail) {
                    Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "envelope").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Ink.focus) }
                        .buttonStyle(IconButtonStyle(size: 20)).help("Open the email this came from").accessibilityLabel("Open the email this came from")
                }
                Image(systemName: "mappin").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.quaternary)
                TextField("No room", text: Binding(get: { card.place ?? "" }, set: { text in
                    guard text != (card.place ?? "") else { return }
                    var new = card
                    new.place = text.isEmpty ? nil : text
                    note.fix(one.id, to: new)
                }))
                .textFieldStyle(.plain).font(.system(size: 11.5)).frame(width: 96).disabled(off)
                Button { note.drop(one.id) } label: {
                    Image(systemName: off ? "arrow.uturn.backward" : "archivebox").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(off ? Ink.alarm : Ink.secondary)
                }
                .buttonStyle(IconButtonStyle(size: 20))
                .help(off ? "Keep this" : one.isLocal ? "Forget this when you confirm" : (one.before == nil ? "Archive this card when you confirm" : "Put the card back as it was when you confirm"))
                .accessibilityLabel(off ? "Keep this" : one.isLocal ? "Forget this" : (one.before == nil ? "Archive this card" : "Put the card back as it was"))
            }
            .frame(height: 20)
        }
        .opacity(off ? 0.45 : 1)
        .frame(height: TrelloNoteCard.checkRow, alignment: .top)
    }
}

private struct NoteFoot: View {
    var body: some View {
        let note = TrelloNoteModel.shared
        HStack(spacing: Space.s) {
            NoteStatus(quiet: hint(note))
            Spacer(minLength: 0)
            if note.canUndo { Button("Undo") { note.undo() }.buttonStyle(ChipButtonStyle()) }
            else if !note.waiting.isEmpty { Button("Undo") { note.takeBack() }.buttonStyle(ChipButtonStyle()).help("Get the note back").disabled(note.phase == .sending) }
            if note.connected, note.drafts.isEmpty, note.pictures.isEmpty, note.waiting.isEmpty, !note.added.isEmpty {
                Button("Check \(note.added.count)") { withAnimation(Motion.pick(Motion.morph)) { note.checking = true } }
                    .buttonStyle(ChipButtonStyle(tinted: Ink.focus)).help(CardCheck.title(note.added.count))
            }
            if !note.connected {
                Button("Connect Trello…") { AppDelegate.shared?.openSettings(pane: .notes) }.buttonStyle(ChipButtonStyle(tinted: Ink.focus))
            } else if (!note.canUndo && note.waiting.isEmpty) || !note.drafts.isEmpty || !note.pictures.isEmpty {
                Button(!note.pictures.isEmpty ? "Read and create  ⌘↩" : Self.create(note.drafts)) { note.send() }
                    .buttonStyle(ChipButtonStyle(prominent: note.canSend, tint: Ink.focus))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!note.canSend)
            }
        }
        .frame(height: 28)
    }

    private static func create(_ drafts: [CardDraft]) -> String {
        let events = drafts.filter { $0.list == .event }.count, n = drafts.count
        if events == 0 { return n > 1 ? "Create \(n) cards  ⌘↩" : "Create card  ⌘↩" }
        return events == n ? (n > 1 ? "Save \(n) events  ⌘↩" : "Save event  ⌘↩") : "Create \(n)  ⌘↩"
    }

    private func hint(_ note: TrelloNoteModel) -> String {
        if !note.unconfirmed.isEmpty {
            guard let name = note.calendarName else { return CardCalendar.allowed ? "First add Google Calendar in Settings > Notes." : "First connect your calendar in Settings > Notes." }
            return "Click a circle to put it in your calendar, \(name)."
        }
        guard note.drafts.contains(where: { $0.list == .evaluations || $0.list == .event }) else { return "Each thing you write becomes a card or an event." }
        guard let name = note.calendarName else { return "Your calendar isn't connected. Do it in Settings > Notes." }
        return "Goes in your calendar, \(name), once you check it."
    }
}

/// What is going on, or `quiet` when nothing is.
private struct NoteStatus: View {
    let quiet: String

    var body: some View {
        let note = TrelloNoteModel.shared
        HStack(spacing: Space.s) {
            if note.asksForDate { line("When is it? Your calendar needs a date.", Ink.alarm) } else { progress(note.phase) }
        }
    }

    @ViewBuilder private func progress(_ phase: TrelloNoteModel.Phase) -> some View {
        switch phase {
        case .sending:
            ProgressView().controlSize(.small)
            line("Talking to Trello…", Ink.secondary)
        case .sent(let text):
            Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.focus)
            line(text, Ink.primary)
        case .failed(let text): line(text, Ink.alarm)
        case .writing:
            let reading = TrelloNoteModel.shared.reading
            if TrelloNoteModel.shared.readsPicture {
                ProgressView().controlSize(.small)
                line("Claude is reading your picture, then the cards go to Trello…", Ink.secondary)
            } else if reading > 0 {
                ProgressView().controlSize(.small)
                line(reading == 1 ? "Claude is checking your card, then it goes to Trello…" : "Claude is checking \(reading) cards, then they go to Trello…", Ink.secondary)
            } else { line(quiet, Ink.tertiary) }
        }
    }

    private func line(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(color).lineLimit(1).truncationMode(.tail).help(text)
    }
}

// MARK: - Settings

/// Goes at the top of Settings > Notes.
struct TrelloSettings: View {
    @AppStorage("noteCalendar") private var calendar = ""
    @AppStorage("noteCheck") private var check = true
    @AppStorage("noteFill") private var fill = true
    @AppStorage("noteFillMail") private var mail = true
    @AppStorage("noteCheckMinute") private var minute = CardCheck.usualMinute
    @State private var key = ""
    @State private var token = ""
    @State private var courses = TrelloNoteModel.shared.courses.joined(separator: ", ")

    var body: some View {
        let note = TrelloNoteModel.shared
        Section {
            if let board = note.board {
                LabeledContent("Board") { if let url = URL(string: board.url) { Link(board.name, destination: url) } else { Text(board.name) } }
                LabeledContent("Trello") { Button("Disconnect") { note.disconnect() } }
            } else {
                LabeledContent {
                    Button("Open Trello…") { NSWorkspace.shared.open(TrelloNoteModel.keyPage) }
                } label: {
                    Text("1. Get your key")
                    Text("Press New, choose the kind that doesn't use Power-Up capabilities, and give it any name. Then open its Trello Auth tab, generate an API key and copy it.").font(.caption).foregroundStyle(.secondary)
                }
                TextField("API key", text: $key)
                LabeledContent {
                    Button("Allow Veylit…") { if let page = TrelloNoteModel.tokenPage(key) { NSWorkspace.shared.open(page) } }.disabled(TrelloNoteModel.tokenPage(key) == nil)
                } label: {
                    Text("2. Let Veylit add cards")
                    Text("Press Allow on Trello's page, then copy the token it shows.").font(.caption).foregroundStyle(.secondary)
                }
                SecureField("Token", text: $token)
                LabeledContent {
                    Button(note.connecting ? "Connecting…" : "Connect") { note.connect(key: key, token: token) }.disabled(key.isEmpty || token.isEmpty || note.connecting)
                } label: { if let problem = note.problem { Text(problem).foregroundStyle(.red) } else { Text("3. Connect") } }
            }
        } header: { Text("Notes to Trello cards") } footer: {
            Text("Press ⌃⌥N and write. Exam words go to ÉVALUATIONS, school words to SCHOOL and the rest to OTHER. What you attend on a date, like a party or a meeting, only goes in your calendar. The key and token stay in this Mac's keychain.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: note.connected) { _, on in if on { key = ""; token = "" } }

        Section {
            if CalendarModel.shared.connected || CardCalendar.allowed {
                Picker("Calendar for evaluations and events", selection: $calendar) {
                    Text("Automatic (\(note.calendarName ?? "none"))").tag("")
                    ForEach(CardCalendar.choices, id: \.calendarIdentifier) { c in Text("\(c.title) · \(c.source?.title ?? "")").tag(c.calendarIdentifier) }
                }
                .onChange(of: calendar) { _, _ in note.lookAtCalendar() }
                if !CardCalendar.choices.contains(where: CardCalendar.isGoogle) {
                    LabeledContent { Button("Add Google…") { CalendarEngine.addAccount() } } label: {
                        Text("No Google calendar found")
                        Text("Add your account in Internet Accounts and leave Calendars on. Veylit finds it by itself.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                LabeledContent("Calendar for evaluations and events") { Button("Connect Calendar…") { CalendarEngine.shared.connect() } }
            }
            TextField("Your courses", text: $courses, prompt: Text("Stats, Thermo"))
                .onChange(of: courses) { _, new in
                    note.courses = new.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                }
        } footer: {
            Text("Once you check them, evaluations go in this calendar as all-day events, with a reminder one week before. Events go in it too, at their time, for one hour unless you write an end. A course name alone is enough to send a card to SCHOOL, and new ones are added when you write an exam.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { note.lookAtCalendar() }

        Section {
            Toggle("Let Claude check cards before Trello", isOn: $fill)
            if fill {
                Toggle("Look in Gmail too", isOn: $mail)
                LabeledContent("Learned from your fixes") {
                    if note.lessons.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
                    else { Button("Forget \(note.lessons.count)") { note.forgetLessons() } }
                }
                LabeledContent("Claude Code") {
                    if TrelloNoteModel.program != nil { Text("Installed").foregroundStyle(.secondary) }
                    else if let page = URL(string: "https://code.claude.com/docs/en/setup") { Link("Install…", destination: page) }
                }
            }
        } footer: {
            Text("Before a card goes to Trello, Claude corrects a wrong list, title or date, and looks for a missing date, time or room in your next eight weeks of events, your Trello cards and your mail. It never changes what you set by hand. If it doesn't answer within two minutes, the card goes to Trello as it is. It uses your Claude plan through Claude Code, so your note, those events, those cards, the pictures you paste and the mail it opens are sent to Claude. In Gmail it can only search and read, through the Gmail connector of your Claude account.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section {
            Toggle("Check the day's new cards", isOn: $check)
            if check {
                DatePicker("Ask me at", selection: Binding(get: {
                    Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
                }, set: { time in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: time)
                    minute = (c.hour ?? 21) * 60 + (c.minute ?? 0)
                }), displayedComponents: .hourAndMinute)
            }
        } footer: {
            Text("Once a day, the island shows the cards your notes made, beside the words you wrote. You can fix a list, date, title or room there, and Trello follows. Evaluations and events go in your calendar only once you confirm them. You can also do that any time, with the circles under the note.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
