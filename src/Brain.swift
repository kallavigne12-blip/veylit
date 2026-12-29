// Keeps the Today and Needs You tabs up to date.
//
// Events come from macOS Calendar the moment they change (CalendarEngine reads them). Deadlines come from your Trello
// board, with the key you gave the note. Emails come from Claude, which searches your Gmail (MailCheck.swift).
// The mails are kept in a file only you can read, so they are there after a restart. Nothing here is in the repository.

import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class BrainModel {
    static let shared = BrainModel()

    private(set) var events: [BrainState.Event] = []
    private(set) var deadlines: [BrainState.Deadline] = []
    private var found: [BrainState.Mail] = []
    /// Conversations you hid, until something new arrives in them.
    private var hidden: [String] = P.defaults.stringArray(forKey: "mailHidden") ?? [] { didSet { P.set(hidden, "mailHidden") } }
    var mails: [BrainState.Mail] { found.filter { !hidden.contains($0.key) } }

    private(set) var checking = false
    /// The last time Claude really looked.
    private(set) var checked = P.defaults.object(forKey: "mailChecked") as? Date { didSet { P.set(checked, "mailChecked") } }
    /// Why the last look didn't work.
    private(set) var problem: String?

    @ObservationIgnored private var tried: Date?
    @ObservationIgnored private var pretending = false
    @ObservationIgnored private var cardsRead = Date.distantPast
    @ObservationIgnored private var readingCards = false
    @ObservationIgnored private var timer: Timer?

    static var wantsMail: Bool { P.bool("needsMail", true) }
    private static var file: URL { P.support("Brain").appendingPathComponent("mails.json") }

    func start() {
        if let data = try? Data(contentsOf: Self.file) { found = (try? JSONDecoder().decode([BrainState.Mail].self, from: data)) ?? [] }
        tried = checked
        UsageModel.shared.start()
        let t = Timer(timeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { BrainModel.shared.tick() } }
        t.tolerance = 15
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    private func tick() {
        readCards(after: 300)
        if !P.testCopy, !LockCards.isLocked, !Activities.shared.privacy, MailCheck.isDue(tried, now: Date(), opened: false, every: P.defaults.object(forKey: "mailEvery") as? Int ?? 1) { checkMail() }
        if !LockCards.isLocked { UsageModel.shared.refresh() }
    }

    /// The Today tab opened.
    func openedDay() { guard !pretending else { return }; CalendarEngine.shared.refresh(); readCards(after: 15) }
    /// The Needs You tab opened.
    func openedMail() { if !pretending, MailCheck.isDue(tried, now: Date(), opened: true) { checkMail() } }

    // MARK: the day

    func setEvents(_ new: [BrainState.Event]) { if new != events { withAnimation(Motion.smooth) { events = new } } }

    private func readCards(after seconds: TimeInterval) {
        let note = TrelloNoteModel.shared
        guard let board = note.board, let client = note.client() else { if !deadlines.isEmpty { deadlines = [] }; return }
        guard !readingCards, Date().timeIntervalSince(cardsRead) >= seconds else { return }
        readingCards = true
        Task {
            defer { readingCards = false }
            // Without an answer, what was there stays.
            guard let lists = try? await client.lists(on: board.id), let cards = try? await client.cards(on: board.id) else { return }
            cardsRead = Date()
            guard note.connected else { return }
            let new = BrainState.deadlines(cards, lists: lists, now: Date())
            if new != deadlines { withAnimation(Motion.smooth) { deadlines = new } }
        }
    }

    // MARK: the mail

    func checkMail() {
        guard Self.wantsMail, !checking else { return }
        guard let program = CardFill.program() else { problem = "Claude Code isn't installed on this Mac."; return }
        checking = true
        tried = Date()
        Task {
            let outcome = await MailCheck.ask(program: program, model: P.defaults.string(forKey: "mailModel") ?? "sonnet")
            checking = false
            guard Self.wantsMail else { return }
            switch outcome {
            case .mails(let new):
                problem = nil
                checked = Date()
                withAnimation(Motion.smooth) { found = new }
                save()
            case .noGmail: problem = "Claude couldn't reach your Gmail."
            case .noAnswer: problem = "Claude didn't answer. You may have to sign in to Claude Code again."
            }
        }
    }

    /// You don't want to answer this one.
    func hide(_ mail: BrainState.Mail) { withAnimation(Motion.smooth) { hidden = Array((hidden + [mail.key]).suffix(200)) } }

    /// Switched off in Settings: nothing from your mail stays on the disk.
    func forgetMail() {
        found = []; hidden = []; checked = nil; tried = nil; problem = nil
        try? FileManager.default.removeItem(at: Self.file)
    }

    private func save() {
        let folder = Self.file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(found) else { return }
        try? data.write(to: Self.file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.file.path)
    }

    /// Made-up data, for tests/Pictures.swift.
    func pretend(_ e: [BrainState.Event], _ d: [BrainState.Deadline], _ m: [BrainState.Mail]) { pretending = true; events = e; deadlines = d; found = m; tried = Date(); checked = tried }

    /// Only ordinary web links: they come from outside the app.
    static func open(_ link: URL?) {
        guard let link, link.scheme?.lowercased() == "https" else { return }
        NSWorkspace.shared.open(link)
    }
}
