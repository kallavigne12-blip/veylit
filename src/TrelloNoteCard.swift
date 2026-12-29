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
    private static let editor: CGFloat = 60
    private static let foot: CGFloat = 28
    /// More than this scroll.
    private static let rows = 3
    @FocusState private var typing: Bool

    @MainActor static var height: CGFloat {
        let count = CGFloat(min(rows, TrelloNoteModel.shared.drafts.count))
        return editor + Space.s + foot + (count > 0 ? count * row + Space.s : 0)
    }

    var body: some View {
        let note = TrelloNoteModel.shared
        VStack(spacing: Space.s) {
            writing
            if !note.drafts.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(note.drafts.indices, id: \.self) { i in DraftRow(index: i) }
                    }
                }
                .scrollDisabled(note.drafts.count <= Self.rows)
                .frame(height: CGFloat(min(Self.rows, note.drafts.count)) * Self.row)
            }
            NoteFoot()
        }
        .frame(height: Self.height, alignment: .top)
        .onAppear {
            note.lookAtCalendar()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { typing = true }
        }
    }

    private var writing: some View {
        let note = TrelloNoteModel.shared
        return ZStack(alignment: .topLeading) {
            TextEditor(text: Binding(get: { note.text }, set: { note.text = $0 }))
                .font(.system(size: 14)).foregroundStyle(Ink.primary)
                .scrollContentBackground(.hidden).scrollIndicators(.never)
                .focused($typing)
                .onExitCommand { IslandController.shared?.collapse() }
            if note.text.isEmpty {
                // The editor keeps 5 points free on its left.
                Text("exam stats 12 feb 30%, meeting mardi 14h").font(.system(size: 14)).foregroundStyle(Ink.quaternary)
                    .padding(.leading, 5).allowsHitTesting(false)
            }
        }
        .padding(.horizontal, Space.s).padding(.vertical, Space.s)
        .frame(height: Self.editor)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Ink.well))
    }
}

/// One card: its list, its title and its date. All three can be changed here.
private struct DraftRow: View {
    let index: Int
    @State private var picking = false

    private var draft: CardDraft? {
        let all = TrelloNoteModel.shared.drafts
        return all.indices.contains(index) ? all[index] : nil
    }

    var body: some View {
        if let draft {
            HStack(spacing: Space.s) {
                lists(draft)
                Circle().fill(draft.kind.color).frame(width: 7, height: 7).help(draft.kind.label.map { "Gets the \($0) label" } ?? "No label")
                TextField("Title", text: Binding(get: { self.draft?.title ?? "" }, set: { TrelloNoteModel.shared.rename(index, $0) }))
                    .textFieldStyle(.plain).font(.system(size: 13, weight: .semibold))
                    .help(draft.title)
                date(draft)
            }
            .frame(height: TrelloNoteCard.row)
        }
    }

    private func lists(_ draft: CardDraft) -> some View {
        HStack(spacing: 0) {
            ForEach(CardList.allCases, id: \.self) { list in
                let on = draft.list == list
                Button { TrelloNoteModel.shared.move(index, to: list) } label: {
                    Text(list.short).font(.system(size: 9.5, weight: .bold)).foregroundStyle(on ? Color.black : Ink.tertiary)
                        .padding(.horizontal, 7).frame(height: 19)
                        .background(Capsule().fill(on ? Color.white.opacity(0.92) : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).help("Put it in \(list.name)").accessibilityLabel(list.name).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(Capsule().fill(Ink.well)).fixedSize()
    }

    @ViewBuilder private func date(_ draft: CardDraft) -> some View {
        if picking {
            DatePicker("Date", selection: Binding(get: { self.draft?.date ?? Date() }, set: { TrelloNoteModel.shared.setDate(index, $0) }), displayedComponents: .date)
                .labelsHidden().datePickerStyle(.field).controlSize(.small).fixedSize()
            Button { picking = false } label: { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                .buttonStyle(IconButtonStyle(size: 22, filled: true)).help("Keep this date")
        } else {
            let missing = draft.needsDate
            Button {
                if draft.date == nil { TrelloNoteModel.shared.setDate(index, Date().addingTimeInterval(86400)) }
                picking = true
            } label: {
                Text(DraftRow.when(draft)).font(.system(size: 11.5, weight: missing ? .semibold : .medium)).monospacedDigit()
                    .foregroundStyle(missing ? Ink.alarm : (draft.date == nil ? Ink.quaternary : Ink.secondary)).lineLimit(1).fixedSize()
                    .padding(.horizontal, missing ? 8 : 0).frame(height: 22)
                    .background(Capsule().fill(missing ? Ink.alarm.opacity(TrelloNoteModel.shared.asksForDate ? 0.34 : 0.16) : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(missing ? "An evaluation needs a date" : "Change the date")
        }
    }

    static func when(_ draft: CardDraft) -> String {
        guard let date = draft.date else { return draft.needsDate ? "Add a date" : "No date" }
        let day = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return draft.hasTime ? day + ", " + date.formatted(date: .omitted, time: .shortened) : day
    }
}

private struct NoteFoot: View {
    var body: some View {
        let note = TrelloNoteModel.shared
        HStack(spacing: Space.s) {
            status(note)
            Spacer(minLength: 0)
            if note.canUndo { Button("Undo") { note.undo() }.buttonStyle(ChipButtonStyle()) }
            if !note.connected {
                Button("Connect Trello…") { AppDelegate.shared?.openSettings(pane: .notes) }.buttonStyle(ChipButtonStyle(tinted: Ink.focus))
            } else if !note.canUndo || !note.drafts.isEmpty {
                Button(note.drafts.count > 1 ? "Create \(note.drafts.count) cards  ⌘↩" : "Create card  ⌘↩") { note.send() }
                    .buttonStyle(ChipButtonStyle(prominent: note.canSend && !note.missingDate, tint: Ink.focus))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!note.canSend)
            }
        }
        .frame(height: 28)
    }

    @ViewBuilder private func status(_ note: TrelloNoteModel) -> some View {
        if note.asksForDate { line("When is it? Add the date, then send.", Ink.alarm) } else { progress(note) }
    }

    @ViewBuilder private func progress(_ note: TrelloNoteModel) -> some View {
        switch note.phase {
        case .sending:
            ProgressView().controlSize(.small)
            line("Talking to Trello…", Ink.secondary)
        case .sent(let text):
            Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.focus)
            line(text, Ink.primary)
        case .failed(let text):
            line(text, Ink.alarm).help(text)
        case .writing:
            if note.drafts.contains(where: { $0.list == .evaluations }) {
                line(note.calendarName.map { "Also goes in your calendar: \($0)" } ?? "Your calendar isn't connected, so only Trello gets it.", Ink.tertiary)
            } else { line("Each thing you write becomes a card.", Ink.tertiary) }
        }
    }

    private func line(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 11.5)).foregroundStyle(color).lineLimit(1).truncationMode(.tail)
    }
}

// MARK: - Settings

/// Goes at the top of Settings > Notes.
struct TrelloSettings: View {
    @AppStorage("noteCalendar") private var calendar = ""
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
            Text("Press ⌃⌥N and write. Exam words go to ÉVALUATIONS, school words to SCHOOL and the rest to OTHER. The key and token stay in this Mac's keychain.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: note.connected) { _, on in if on { key = ""; token = "" } }

        Section {
            if CalendarModel.shared.connected || CardCalendar.allowed {
                Picker("Calendar for evaluations", selection: $calendar) {
                    Text("Automatic (\(note.calendarName ?? "none"))").tag("")
                    ForEach(CardCalendar.choices, id: \.calendarIdentifier) { c in Text("\(c.title) · \(c.source?.title ?? "")").tag(c.calendarIdentifier) }
                }
                .onChange(of: calendar) { _, _ in note.lookAtCalendar() }
            } else {
                LabeledContent("Calendar for evaluations") { Button("Connect Calendar…") { CalendarEngine.shared.connect() } }
            }
            TextField("Your courses", text: $courses, prompt: Text("Stats, Thermo"))
                .onChange(of: courses) { _, new in
                    note.courses = new.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                }
        } footer: {
            Text("Evaluations also go in this calendar as all-day events, with a reminder one week before. A course name alone is enough to send a card to SCHOOL, and new ones are added when you write an exam.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { note.lookAtCalendar() }
    }
}
