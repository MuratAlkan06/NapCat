import Foundation
import Observation

/// THE seam the stop is written through: the stop record, created once; one
/// there already reads as stopped. Live, `CloudKitStopWriter`; tests hand
/// in fakes.
protocol StopWriter: Sendable {
    func stop() async -> StopOutcome
}

/// Stop remote control, from the phone (F4.1, #368): Settings' Stop Remote
/// Control writes the stop record, the one record that stops remote control
/// at the Mac until the owner switches it back on there. Design:
/// design/remote-approvals.md, "Replies on the iPhone, live".
///
/// - No biometric match, and no pairing needed: a phone with no committed
///   key stops too.
/// - One stop at a time: a tap while one is out does nothing.
/// - The record is created, never deleted or overwritten, by anything on
///   the phone (`CloudKitStopWriter`); one there already reads as stopped.
/// - After a stop that saved or may have saved, the phone's own two
///   switches go off (`switchesOff`): Settings writes them off.
@MainActor
@Observable
final class RemoteStop {
    /// Where the last stop stands.
    enum Phase: Equatable, Sendable {
        case idle
        case stopping
        /// The stop record is saved: now, or already.
        case stopped
        /// Nothing was saved.
        case failed
        /// It may or may not have been saved.
        case unconfirmed
    }

    private(set) var phase = Phase.idle
    @ObservationIgnored private let writer: any StopWriter

    init(writer: any StopWriter) {
        self.writer = writer
    }

    /// Writes the stop, unless one is out already (then nothing). Returns
    /// whether the phone's own switches go off: after a stop that saved or
    /// may have saved.
    func stop() async -> Bool {
        guard phase != .stopping else { return false }
        phase = .stopping
        let outcome = await writer.stop()
        phase = switch outcome {
        case .stopped: .stopped
        case .failed: .failed
        case .unconfirmed: .unconfirmed
        }
        return Self.switchesOff(after: outcome)
    }

    /// Whether a stop that came to `outcome` turns the phone's own two
    /// switches off: unless nothing was saved.
    nonisolated static func switchesOff(after outcome: StopOutcome) -> Bool {
        switch outcome {
        case .stopped, .unconfirmed: true
        case .failed: false
        }
    }
}
