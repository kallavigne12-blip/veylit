// Keeps the Today and Needs You tabs up to date.
//
// Events come from macOS Calendar the moment they change (CalendarEngine reads them). Deadlines come from your Trello
// board, with the key you gave the note. Emails come from Claude, which searches your Gmail (MailCheck.swift).
// Text messages come from the Messages app on this Mac, if you turn that on (TextStore.swift and TextCheck.swift).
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
    private var texts: [BrainState.Mail] = []
    private var notes: [MessengerNote] = []
    private(set) var messengerProblem: String?
    /// Texts, Messenger notifications and emails that wait for you.
    var mails: [BrainState.Mail] { (texts + notes.map { Messenger.mail($0, now: Date()) } + found).filter { !hidden.contains($0.key) } }

    private(set) var checking = false
    /// The last time Claude really looked.
    private(set) var checked = P.defaults.object(forKey: "mailChecked") as? Date { didSet { P.set(checked, "mailChecked") } }
    /// Why the last look didn't work.
    private(set) var problem: String?

    private(set) var textProblem: String?
    /// Who was left out, with the reason. Shown in Settings, and never saved on the disk.
    private var leftOut: [BrainState.Mail] = [], skipped: [BrainState.Mail] = []
    var textsLeftOut: [BrainState.Mail] { leftOut + skipped }
    /// Messages and notifications may only be read once you turn on Full Disk Access.
    private(set) var textsBlocked = false
    private(set) var messengerBlocked = false
    var blocked: Bool { textsBlocked || messengerBlocked }
    @ObservationIgnored private var tried: Date?
    @ObservationIgnored private var textsRead = Date.distantPast
    @ObservationIgnored private var textsAsked: Date?
    @ObservationIgnored private var readingTexts = false
    /// Conversations Claude has already looked at, up to their latest message. They cost nothing again.
    @ObservationIgnored private var judged: [String] = P.defaults.stringArray(forKey: "textsAsked2") ?? [] { didSet { P.set(judged, "textsAsked2") } }
    @ObservationIgnored private var pretending = false
    @ObservationIgnored private var cardsRead = Date.distantPast
    @ObservationIgnored private var readingCards = false
    @ObservationIgnored private var timer: Timer?

    static var wantsMail: Bool { P.bool("needsMail", true) }
    static var wantsMessenger: Bool { P.bool("needsMessenger", false) }
    static var texts: TextCheck.Mode { TextCheck.Mode(rawValue: P.defaults.string(forKey: "needsTexts") ?? "") ?? .off }
    private static var every: Int { P.defaults.object(forKey: "mailEvery") as? Int ?? 1 }
    private static var textFile: URL { P.support("Brain").appendingPathComponent("texts.json") }
    private static var file: URL { P.support("Brain").appendingPathComponent("mails.json") }

    func start() {
        if let data = try? Data(contentsOf: Self.file) { found = (try? JSONDecoder().decode([BrainState.Mail].self, from: data)) ?? [] }
        if Self.texts == .drafts, let data = try? Data(contentsOf: Self.textFile) { texts = (try? JSONDecoder().decode([BrainState.Mail].self, from: data)) ?? [] }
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
        if !P.testCopy, !LockCards.isLocked, !Activities.shared.privacy, MailCheck.isDue(tried, now: Date(), opened: false, every: Self.every) { checkMail() }
        if !LockCards.isLocked { checkTexts(opened: false); checkMessenger() }
        if !LockCards.isLocked { UsageModel.shared.refresh() }
    }

    /// The Today tab opened.
    func openedDay() { guard !pretending else { return }; CalendarEngine.shared.refresh(); readCards(after: 15) }
    /// The Needs You tab opened.
    func openedMail() {
        guard !pretending else { return }
        if MailCheck.isDue(tried, now: Date(), opened: true) { checkMail() }
        checkTexts(opened: true)
        checkMessenger()
    }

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

    // MARK: the texts

    /// Reading them here is free, so that happens often. Claude is only asked about new messages, as often as for your mail.
    func checkTexts(opened: Bool, now: Bool = false) {
        let mode = Self.texts
        guard mode != .off, !P.testCopy, !pretending, !readingTexts, !Activities.shared.privacy, now || Date().timeIntervalSince(textsRead) >= (opened ? 10 : 240) else { return }
        readingTexts = true; textsRead = Date()
        Task {
            defer { readingTexts = false }
            let read = await Task.detached(priority: .utility) { Result { try TextStore.chats() } }.value
            guard Self.texts == mode else { return }
            let waiting: [TextChat]
            switch read {
            case .success(let all): textsBlocked = false; textProblem = nil; waiting = TextCheck.waiting(all, now: Date()); skipped = TextCheck.skipped(all, now: Date())
            case .failure(TextStore.Failure.noAccess): textsBlocked = true; textProblem = "Veylit can't read your texts yet."; setTexts([]); return
            case .failure: textProblem = "Your texts couldn't be read."; return
            }
            if mode == .names {
                setTexts(waiting.filter(TextCheck.asks).prefix(8).map { TextCheck.mail($0, now: Date()) })
                leftOut = waiting.filter { !TextCheck.asks($0) }.map { TextCheck.mail($0, why: $0.group ? "Nobody asked a question" : "Reads like the end of a chat", now: Date()) }
                return
            }
            // What you answered since leaves by itself.
            func key(_ c: TextChat) -> String { TextCheck.mail(c, now: Date()).key }
            let open = Dictionary(waiting.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
            func still(_ all: [BrainState.Mail]) -> [BrainState.Mail] {
                all.compactMap { old in open[old.key]?.lines.last.map { last in var new = old; new.subject = TextCheck.ago(last.date, now: Date()); return new } }
            }
            let kept = still(texts), left = still(leftOut)
            setTexts(kept)
            if left != leftOut { leftOut = left }
            // The button asks again about the ones that were left out.
            let new = Array(waiting.filter { c in !kept.contains { $0.key == key(c) } && (now || !judged.contains(key(c))) }.prefix(15))
            guard !new.isEmpty, now || MailCheck.isDue(textsAsked, now: Date(), opened: opened, every: Self.every) else { return }
            guard let program = CardFill.program() else { textProblem = "Claude Code isn't installed on this Mac."; return }
            textsAsked = Date()
            let answer = await TextCheck.ask(new, program: program, model: P.defaults.string(forKey: "mailModel") ?? "sonnet")
            guard Self.texts == mode else { return }
            guard let answer else { textProblem = "Claude didn't answer about your texts."; return }
            judged = Array((judged + new.map(key)).suffix(300))
            setTexts(answer.needs + kept)
            let asked = Set(new.map(key))
            leftOut = answer.left + left.filter { !asked.contains($0.key) }
        }
    }

    func checkMessenger() {
        guard Self.wantsMessenger, !P.testCopy, !pretending, !Activities.shared.privacy else { return }
        Task {
            let read = await Task.detached(priority: .utility) { Result { try MessengerStore.notes() } }.value
            guard Self.wantsMessenger else { return }
            switch read {
            case .success(let new):
                messengerBlocked = false; messengerProblem = nil
                let all = Messenger.merge(new, into: notes, now: Date())
                if all != notes { withAnimation(Motion.smooth) { notes = all } }
            case .failure(TextStore.Failure.noAccess): messengerBlocked = true; messengerProblem = "Veylit can't read your notifications yet."
            case .failure: messengerProblem = "Your Messenger notifications couldn't be read."
            }
        }
    }

    func messengerChanged() { notes = []; messengerBlocked = false; messengerProblem = nil; checkMessenger() }

    private func setTexts(_ new: [BrainState.Mail]) {
        guard new != texts else { return }
        withAnimation(Motion.smooth) { texts = new }
        // Only drafts are worth keeping: the rest is read again at any time.
        if Self.texts == .drafts { Self.write(new, to: Self.textFile) }
    }

    /// Another choice in Settings: start again, and keep nothing of the old one.
    func textsChanged() {
        texts = []; leftOut = []; skipped = []; judged = []; textProblem = nil; textsBlocked = false; textsAsked = nil
        try? FileManager.default.removeItem(at: Self.textFile)
        checkTexts(opened: true, now: true)
    }

    /// You don't want to answer this one.
    func hide(_ mail: BrainState.Mail) { withAnimation(Motion.smooth) { hidden = Array((hidden + [mail.key]).suffix(200)) } }

    /// Switched off in Settings: nothing from your mail stays on the disk.
    func forgetMail() {
        found = []; hidden = []; checked = nil; tried = nil; problem = nil
        try? FileManager.default.removeItem(at: Self.file)
    }

    private func save() { Self.write(found, to: Self.file) }

    private static func write(_ mails: [BrainState.Mail], to file: URL) {
        let folder = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(mails) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Made-up data, for tests/Pictures.swift.
    func pretend(_ e: [BrainState.Event], _ d: [BrainState.Deadline], _ m: [BrainState.Mail]) { pretending = true; events = e; deadlines = d; found = m; tried = Date(); checked = tried }

    static func openDiskAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) }
    }

    /// Only ordinary web links and conversations in Messages: they come from outside the app.
    static func open(_ link: URL?) {
        guard let link, ["https", "sms"].contains(link.scheme?.lowercased()) else { return }
        NSWorkspace.shared.open(link)
    }

    /// Google Calendar, in Chrome when it's there and in your usual browser when it isn't.
    static func openCalendar(_ date: Date) { openInChrome(DaySlot.calendarLink(date, now: Date())) }

    static func openInChrome(_ link: URL?) {
        guard let link else { return }
        guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else { return open(link) }
        NSWorkspace.shared.open([link], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration())
    }
}
