import UIKit

/// How a key feels as it goes down.
enum Feel: String {
    /// Letters, marks, shift, 123, the language key and suggestions.
    case tap
    /// Delete, space and return: a touch firmer.
    case firm
    /// A swiped word landing.
    case word
    /// The finger crossing onto another letter mid-swipe: the lightest of all.
    case hover
}

enum Played: String { case yes, off, noFullAccess }

@MainActor protocol Haptics: AnyObject {
    @discardableResult func play(_ feel: Feel) -> Played
}

extension KeyAction {
    var feel: Feel {
        switch self {
        case .delete, .space, .return: .firm
        case .character, .shift, .layer, .language, .globe: .tap
        }
    }
}

/// Taps through the Taptic Engine. iOS keeps it silent for a keyboard without Full Access, so this plays regardless
/// and only reports whether it could be felt.
@MainActor final class Taptic: Haptics {
    var isOn = true
    var hasFullAccess = false
    private lazy var light = UIImpactFeedbackGenerator(style: .light)
    private lazy var medium = UIImpactFeedbackGenerator(style: .medium)

    func prepare() {
        guard isOn else { return }
        light.prepare()
        medium.prepare()
    }

    func play(_ feel: Feel) -> Played {
        guard isOn else { return .off }
        switch feel {
        case .tap: light.impactOccurred(intensity: 0.85)
        case .firm: medium.impactOccurred(intensity: 0.75)
        case .word: medium.impactOccurred(intensity: 1.0)
        case .hover: light.impactOccurred(intensity: 0.5)
        }
        return hasFullAccess ? .yes : .noFullAccess
    }
}

#if DEBUG
/// Passes each feel on and lists the latest ones, with what came of them, where a UI test can read them.
@MainActor final class HapticsProbe: Haptics {
    private let inner: Haptics
    private let element = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private var heard: [String] = []

    init(_ inner: Haptics, in view: UIView) {
        self.inner = inner
        element.isUserInteractionEnabled = false
        element.isAccessibilityElement = true
        element.accessibilityIdentifier = "haptics.probe"
        element.accessibilityValue = ""
        view.addSubview(element)
    }

    func play(_ feel: Feel) -> Played {
        let played = inner.play(feel)
        heard = (heard + ["\(feel.rawValue):\(played.rawValue)"]).suffix(6)
        element.accessibilityValue = heard.joined(separator: " ")
        return played
    }
}
#endif
