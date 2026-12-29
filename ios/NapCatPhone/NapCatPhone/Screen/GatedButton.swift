import SwiftUI
import UIKit

/// THE gate in front of every control that does its work with no further step
/// (#422): a prompt's Allow and Deny and a reply card's Send, which ask for a
/// match, and the pairing sheet's Codes Match, which keeps this iPhone's new
/// key. The button hands its action on only if the gate takes the activation: the control
/// must have stood at one place on the screen, on offer, for the same target
/// and the same bytes, with the app active, for the whole shield time before
/// the touch began, and the touch must have begun on the control itself
/// (`TouchShield`). Every activation is the button's one action, VoiceOver's
/// and a key's too, so each passes here. One that is refused does nothing.
struct GatedButton<Words: View>: View {
    /// The prompt's ID, the reply card's slot, or the pairing's fingerprint.
    let target: [UInt8]
    /// The command as it is drawn, the draft, or the code as it is shown.
    let bytes: [UInt8]
    let isActive: Bool
    let action: () -> Void
    let words: Words

    /// Whether it is on offer: drawn, and on.
    @Environment(\.isEnabled) private var isEnabled
    @State private var gate: TouchGate

    init(target: [UInt8], bytes: [UInt8], terms: TouchTerms, action: @escaping () -> Void, @ViewBuilder words: () -> Words) {
        self.target = target
        self.bytes = bytes
        self.isActive = terms.isActive
        self.action = action
        self.words = words()
        _gate = State(initialValue: TouchGate(clock: terms.clock))
    }

    var body: some View {
        let use = TouchShield.Use(target: target, bytes: bytes, isOffered: isEnabled, isActive: isActive)
        Button(action: { if gate.takes(use) { action() } }) { words }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { gate.laidOut(at: $0) }
            .onChange(of: use, initial: true) { _, use in gate.stands(for: use) }
            .background { PlaceReader(gate: gate) }
            .gesture(TouchReader(gate: gate))
    }
}

/// What one control's gate knows: how it stands and since when, and when and
/// where the touch on it began.
@MainActor final class TouchGate {
    private let clock: TouchClock
    private var shield = TouchShield()
    private var touch = TouchBeginning()
    private var use: TouchShield.Use?
    private var frame: CGRect?
    /// Whether what holds the control has come to rest: false from the moment
    /// its sheet starts to slide or is pulled until it stands again.
    private var isAtRest = false
    /// A view that stands where the control does.
    weak var spot: UIView?

    init(clock: TouchClock) {
        self.clock = clock
    }

    func stands(for use: TouchShield.Use) {
        self.use = use
        read()
    }

    func laidOut(at frame: CGRect) {
        self.frame = frame
        read()
    }

    func comesToRest(_ isAtRest: Bool) {
        self.isAtRest = isAtRest
        read()
    }

    /// A finger came down: when, by the system's own stamp, and whether on
    /// the control, read against the view that stands where it does. With no
    /// such view it was not.
    func touchBegan(_ finger: UITouch) {
        look()
        let isOnControl: Bool = spot.map { $0.bounds.contains(finger.location(in: $0)) } ?? false
        touch.touchBegan(at: finger.timestamp, isOnControl: isOnControl)
    }

    func touchesEnded() {
        touch.touchesEnded(at: clock.now())
    }

    /// Whether the activation that comes now is taken.
    func takes(_ use: TouchShield.Use) -> Bool {
        stands(for: use)
        look()
        return shield.takes(touch.ofActivation(at: clock.now()))
    }

    private func read() {
        guard let use else { return }
        shield.stands(TouchShield.Stand(place: isAtRest ? frame : nil, use: use), at: clock.now())
    }

    /// Looks where the control is drawn at this moment: one that is not where
    /// it was laid out is on its way.
    private func look() {
        if isMoving { shield.moved(at: clock.now()) }
    }

    private var isMoving: Bool {
        guard let spot, let window = spot.window else { return true }
        let drawn = spot.layer.presentation() ?? spot.layer
        let shown = drawn.convert(drawn.bounds, to: window.layer.presentation() ?? window.layer)
        let laidOut = spot.convert(spot.bounds, to: window)
        return abs(shown.midX - laidOut.midX) > 0.5 || abs(shown.midY - laidOut.midY) > 0.5
    }
}

/// Tells the gate of each touch as it comes, so when and where it began: a
/// scroll view holds a button's press back for a moment, and never a
/// recognizer's touches. It recognizes nothing and is in no other gesture's
/// way.
struct TouchReader: UIGestureRecognizerRepresentable {
    let gate: TouchGate

    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        Recognizer(gate: gate)
    }

    final class Recognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
        private let gate: TouchGate
        private var down: Set<UITouch> = []

        init(gate: TouchGate) {
            self.gate = gate
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
            delegate = self
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            down.formUnion(touches)
            for touch in touches { gate.touchBegan(touch) }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches) }

        override func reset() {
            down = []
            gate.touchesEnded()
        }

        private func lift(_ touches: Set<UITouch>) {
            down.subtract(touches)
            guard down.isEmpty else { return }
            gate.touchesEnded()
            state = .failed
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    }
}

/// Stands where the control does and tells the gate when what holds it comes
/// to rest: a sheet that slides in, or is pulled and let go, is laid out at
/// its end from the start, and the system says so once it stands there.
struct PlaceReader: UIViewControllerRepresentable {
    let gate: TouchGate

    func makeUIViewController(context: Context) -> Controller {
        Controller(gate: gate)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        let gate: TouchGate

        init(gate: TouchGate) {
            self.gate = gate
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            gate.spot = view
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            gate.comesToRest(false)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            gate.comesToRest(true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            gate.comesToRest(false)
        }
    }
}
