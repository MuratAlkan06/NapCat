import Combine
import SwiftUI
import UIKit

/// The keyboard's own row over a reply's field (#415): Done, which puts the
/// keyboard away and does nothing else. The theme's ground fills it whole,
/// under a line, so nothing of the page is seen through it, and a touch
/// beside Done stays in it. Made for a field that can be typed in, and for no
/// other (`ReplyTextInput`). As the system's bars, its word grows no further
/// than the largest plain text size.
final class KeyboardDoneBar: UIView {
    /// Its word, and what VoiceOver reads, which tells it from the sheet's own
    /// Done.
    nonisolated static let title = "Done"
    nonisolated static let spoken = "Done typing"

    let done: UIButton

    init(for field: UITextView, theme: Theme) {
        done = UIButton(type: .system, primaryAction: UIAction(title: Self.title) { [weak field] _ in field?.resignFirstResponder() })
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: theme.minTouchTarget))
        autoresizingMask = .flexibleHeight
        maximumContentSizeCategory = .extraExtraExtraLarge
        isOpaque = true
        backgroundColor = UIColor(theme.ground)
        tintColor = UIColor(theme.accent)
        let line = UIView()
        line.backgroundColor = UIColor(theme.hairline)
        done.accessibilityLabel = Self.spoken
        done.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        done.titleLabel?.adjustsFontForContentSizeCategory = true
        for part in [line, done] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.heightAnchor.constraint(equalToConstant: theme.dividerWidth),
            done.topAnchor.constraint(equalTo: topAnchor),
            done.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor),
            done.heightAnchor.constraint(equalToConstant: theme.minTouchTarget),
            done.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -theme.margin),
            done.widthAnchor.constraint(greaterThanOrEqualToConstant: theme.minTouchTarget),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// As tall as its parts, the safe area under them included.
    override var intrinsicContentSize: CGSize { .zero }
}

/// Whether a keyboard may stand over a reply page (#415): up from the
/// beginning of a field's editing until the system says, with no field of the
/// page edited any more, that the keyboard has gone. One for the page's life
/// (`ReplyScreen`); while it is up no Send of the page is on offer.
///
/// A field counts as edited from the beginning of its editing to its end or
/// the field's removal, whichever comes first, and each field for itself. The
/// system's word counts in the turn it is said; one that comes while a field
/// is edited changes nothing, and nothing is taken from it. Whatever is not
/// known counts as up.
@MainActor @Observable final class KeyboardCover {
    private(set) var isUp = false
    @ObservationIgnored private var edited: Set<ObjectIdentifier> = []
    @ObservationIgnored private var word: AnyCancellable?

    init(center: NotificationCenter = .default) {
        word = center.publisher(for: UIResponder.keyboardDidHideNotification).sink { [weak self] _ in self?.keyboardHasGone() }
    }

    /// `field` begins to be edited.
    func begins(_ field: UITextView) {
        edited.insert(ObjectIdentifier(field))
        isUp = true
    }

    /// `field` is edited no more: its editing ended, or it was removed. Safe to
    /// say twice.
    func ends(_ field: UITextView) {
        edited.remove(ObjectIdentifier(field))
    }

    private func keyboardHasGone() {
        if edited.isEmpty { isUp = false }
    }
}

/// The part of a reply's card that stays together over the keyboard (#415):
/// from the field's top, over the preview, to the lower edge of the line that
/// says what the rule makes of the draft. Its height, as laid out, and the
/// draft it is drawn from, as one value; the field's coordinator reads the
/// height. The draft's text is kept to be compared with the next one's, and
/// goes nowhere else. A class: a new measure draws nothing again.
@MainActor final class DraftPart {
    struct Measure: Equatable, Sendable {
        var height: CGFloat = 0
        var draft = ""
    }

    /// As last told.
    var measure = Measure() {
        didSet { if measure.height != oldValue.height && measure.draft != oldValue.draft { grown?() } }
    }
    var height: CGFloat { measure.height }
    /// Told where the height changed together with the draft, while the field
    /// is edited; of a height or a draft that changed alone it is told nothing.
    var grown: (() -> Void)?
}

extension EnvironmentValues {
    /// The page's own; nil where no page handed one down, which counts as up.
    @Entry var keyboardCover: KeyboardCover?
    /// The card's own, for its field.
    @Entry var draftPart: DraftPart?
}
