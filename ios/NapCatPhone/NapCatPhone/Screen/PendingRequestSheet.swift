import NapCatWire
import SwiftUI

/// The sheet's clock: what time it is, and a wait until a moment. A test
/// seam, like the inbox's clock. The system's wait runs on the continuous
/// clock, so time the phone spends asleep counts toward it.
struct SheetClock: Sendable {
    let now: @Sendable () -> Date
    let sleep: @Sendable (Date) async throws -> Void

    static let system = SheetClock(now: Date.init) { moment in
        try await Task.sleep(for: .seconds(max(0, moment.timeIntervalSinceNow)))
    }
}

/// A prompt's sheet: the page of one prompt. The page takes the prompt's ID as
/// its identity, so another prompt's page begins with its own moment, clock,
/// gates, scroll and measures, and one prompt's page stays through every read
/// and every answer.
struct PendingRequestSheet: View {
    let inbox: RequestInbox
    let id: PromptID
    let clock: SheetClock
    let touchClock: TouchClock

    init(inbox: RequestInbox, id: PromptID, clock: SheetClock = .system, touchClock: TouchClock = .system) {
        self.inbox = inbox
        self.id = id
        self.clock = clock
        self.touchClock = touchClock
    }

    /// Now, then each whole minute before `until` from now on (now itself
    /// when it is one), then `until`: the moments the screen changes, just
    /// after each. Just now once the window has closed.
    static func schedule(now: Date, until: Date?) -> [Date] {
        guard let until, until > now else { return [now] }
        var marks: [Date] = [until]
        var mark = until.addingTimeInterval(-60)
        while mark >= now {
            marks.append(mark)
            mark = mark.addingTimeInterval(-60)
        }
        return [now] + marks.reversed()
    }

    /// When `id`'s screen next changes with time alone: its window's close,
    /// while an answer from here can still go out; nil once the state is
    /// final (sent, answered, expired, withdrawn), whose screen never
    /// changes again.
    static func closes(_ inbox: RequestInbox, _ id: PromptID, at moment: Date) -> Date? {
        guard case .pending(let until)? = inbox.phase(of: id, at: moment),
              let status = inbox.status(of: id, at: moment), !PendingRequestScreen.mutesCard(status) else { return nil }
        return until
    }

    /// The first moment after `mark`. A reading holds through its mark (60 s
    /// left still reads "1 min"), so the screen is drawn for the moment past
    /// it, never for the mark itself.
    static func justAfter(_ mark: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: mark.timeIntervalSinceReferenceDate.nextUp)
    }

    /// Keeps the screen's moment current while the sheet is open: redraws at
    /// once, then past each moment in `schedule` until the state is final,
    /// then returns. Cancelled (the sheet closed, or its page gave way to
    /// another prompt's), it returns at once.
    static func follow(clock: SheetClock, closes: (Date) -> Date?, redraw: (Date) -> Void) async {
        var moment = clock.now()
        redraw(moment)
        while let mark = schedule(now: moment, until: closes(moment)).dropFirst().first {
            do { try await clock.sleep(mark) } catch { return }
            moment = max(clock.now(), justAfter(mark))
            redraw(moment)
        }
    }

    /// What the screen re-reads as it appears and as the app returns to the
    /// foreground: the biometrics and the pairing, asking for nothing (the
    /// owner may have changed Settings, or re-enrolled Face ID, meanwhile).
    static func refresh(_ inbox: RequestInbox) {
        inbox.refreshBiometry()
        inbox.refreshKeyHealth()
    }

    var body: some View {
        PromptPage(inbox: inbox, id: id, clock: clock, touchClock: touchClock)
            .id(id)
    }
}

/// The request screen over the inbox, as a sheet with Close. It redraws at
/// each minute its expiry line changes and at the instant the window closes,
/// so the answers leave the screen when they stop counting (the inbox checks
/// the window again before anything is written, whatever the screen shows).
/// Nothing animates the change. The clock stops once the state is final or
/// the sheet closes. It hands the screen how many other prompts wait, and
/// what its answers take a touch on (#422): the touches' clock and whether
/// the app is active. The title in its bar is drawn from the status the
/// screen is drawn from (`PromptTitle`).
private struct PromptPage: View {
    let inbox: RequestInbox
    let id: PromptID
    let clock: SheetClock
    let touchClock: TouchClock

    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    /// The moment the screen is drawn for, kept current by `follow`.
    @State private var now: Date

    init(inbox: RequestInbox, id: PromptID, clock: SheetClock, touchClock: TouchClock) {
        self.inbox = inbox
        self.id = id
        self.clock = clock
        self.touchClock = touchClock
        _now = State(initialValue: clock.now())
    }

    var body: some View {
        let status = inbox.status(of: id, at: now)
        NavigationStack {
            ZStack {
                if let entry = inbox.entries[id], let status {
                    PendingRequestScreen(request: entry.request, decoded: entry.decoded, status: status, now: now,
                                         biometry: inbox.biometry,
                                         key: inbox.keyHealth, readOnly: inbox.isReadOnly,
                                         waiting: inbox.pendingRequests.filter { $0.id != id }.count,
                                         terms: TouchTerms(clock: touchClock, isActive: scenePhase == .active),
                                         allow: { Task { await inbox.allow(id) } },
                                         deny: { Task { await inbox.deny(id) } })
                }
            }
            .background(theme.ground.ignoresSafeArea())
            .navigationTitle(PendingRequestScreen.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(PendingRequestScreen.closeTitle) { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    PromptTitle(line: status.flatMap { PendingRequestScreen.titleLine($0, at: now, key: inbox.keyHealth, biometric: inbox.biometry.kind) })
                }
            }
        }
        .tint(theme.accent)
        .onAppear { PendingRequestSheet.refresh(inbox) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { PendingRequestSheet.refresh(inbox) }
        }
        .task { await PendingRequestSheet.follow(clock: clock, closes: { PendingRequestSheet.closes(inbox, id, at: $0) }, redraw: { now = $0 }) }
    }
}

/// The middle of the prompt sheet's bar (#422): the sheet's title, or, while
/// the request carries a note or an answer is under way, that line's first
/// word with its severity's glyph. It has one frame whatever it says, as large
/// as the largest of everything it can say, so neither the bar nor the page
/// moves as it changes. It is no control. VoiceOver reads it as one heading:
/// the whole line it stands for, or the title.
struct PromptTitle: View {
    /// The line it stands for (`PendingRequestScreen.titleLine`); nil for the
    /// title.
    let line: PhoneLine?

    @Environment(\.theme) private var theme

    /// Everything it can say, a line for each word; nil is the title. Its
    /// frame is measured with all of it.
    static let everything: [PhoneLine?] = [nil] + [
        RequestStatus.pending(until: .distantFuture, note: .notConfirmed), .pending(until: .distantFuture, note: .unsigned),
        .pending(until: .distantFuture, note: .unsent), .pending(until: .distantFuture, note: .unconfirmed(.allow)),
        .confirming(.allow), .sending(.allow),
    ].map { PendingRequestScreen.titleLine($0, at: .distantPast, key: .paired) }

    /// The line's first word: what stands before its dash.
    static func word(of line: PhoneLine) -> String {
        line.text.components(separatedBy: " — ").first ?? line.text
    }

    var body: some View {
        ZStack(alignment: Alignment(horizontal: .center, vertical: .firstTextBaseline)) {
            ForEach(Self.everything.indices, id: \.self) { face(Self.everything[$0]) }
                .hidden()
            face(line)
        }
        // VoiceOver's frame is the title's own too, not the drawn word's.
        .contentShape(.accessibility, Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line?.spoken ?? PendingRequestScreen.title)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func face(_ line: PhoneLine?) -> some View {
        if let line {
            GlyphAndWords(isOutcome: false) {
                if let glyph = line.severity.symbol {
                    Image(systemName: glyph)
                        .symbolVariant(theme.symbolVariant)
                        .fontWeight(theme.symbolWeight)
                        .foregroundStyle(theme.tint(for: line.severity))
                }
                Text(verbatim: Self.word(of: line))
                    .foregroundStyle(theme.ink)
            }
            .font(theme.sheetTitleFont)
            .imageScale(.large)
        } else {
            SheetTitle(title: PendingRequestScreen.title)
        }
    }
}
