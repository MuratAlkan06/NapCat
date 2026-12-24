import SwiftUI
import UIKit

/// How an outcome feels in the hand, quietest first: the system's three
/// notification haptics. Each says one thing: it went out, it may not have,
/// it failed.
enum OutcomeFeel: Comparable, Sendable {
    case success, warning, error

    /// The haptic of a line VoiceOver is told: the good one only where the
    /// screen draws it as a confirmation, the warning's for a warning, the
    /// error's for an error. None for a note, whose words are all there is to
    /// say, nor for a step on the way.
    init?(_ line: PhoneLine, isConfirmation: Bool) {
        switch line.severity {
        case .nominal:
            guard isConfirmation else { return nil }
            self = .success
        case .info: return nil
        case .warning: self = .warning
        case .error: self = .error
        }
    }

    @MainActor static func play(_ feel: OutcomeFeel) {
        let type: UINotificationFeedbackGenerator.FeedbackType = switch feel {
        case .success: .success
        case .warning: .warning
        case .error: .error
        }
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}

extension EnvironmentValues {
    private struct PlayFeel: EnvironmentKey {
        static let defaultValue: @MainActor @Sendable (OutcomeFeel) -> Void = { OutcomeFeel.play($0) }
    }

    /// What plays an outcome's haptic: the system's, or a test's.
    var playFeel: @MainActor @Sendable (OutcomeFeel) -> Void {
        get { self[PlayFeel.self] }
        set { self[PlayFeel.self] = newValue }
    }
}

extension View {
    /// Plays `feel` of each change of `value`, once; nothing for the value the
    /// view opens with.
    func outcomeFeel<Value: Equatable>(of value: Value, _ feel: @escaping (_ old: Value, _ new: Value) -> OutcomeFeel?) -> some View {
        modifier(OutcomeHaptic(value: value, feel: feel))
    }
}

private struct OutcomeHaptic<Value: Equatable>: ViewModifier {
    let value: Value
    let feel: (Value, Value) -> OutcomeFeel?

    @Environment(\.playFeel) private var play

    func body(content: Content) -> some View {
        content.onChange(of: value) { old, new in
            if let feel = feel(old, new) { play(feel) }
        }
    }
}
