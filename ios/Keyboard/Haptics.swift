import UIKit

/// How a key feels as it goes down.
enum Feel: String {
    /// Letters, marks, shift, 123, the language key and suggestions.
    case tap
    /// Delete, space and return: a touch firmer.
    case firm
    /// A swiped word landing. Nothing plays while the finger moves.
    case word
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

/// Subtle taps through the Taptic Engine, which iOS lets a keyboard use only with Full Access.
@MainActor final class Taptic: Haptics {
    var isOn = true
    var hasFullAccess = false
    private unowned let view: UIView
    private lazy var soft = UIImpactFeedbackGenerator(style: .soft, view: view)
    private lazy var light = UIImpactFeedbackGenerator(style: .light, view: view)

    init(view: UIView) { self.view = view }

    func prepare() {
        guard isOn, hasFullAccess else { return }
        soft.prepare()
        light.prepare()
    }

    func play(_ feel: Feel) -> Played {
        guard isOn else { return .off }
        guard hasFullAccess else { return .noFullAccess }
        switch feel {
        case .tap: soft.impactOccurred(intensity: 0.5)
        case .firm: light.impactOccurred(intensity: 0.55)
        case .word: soft.impactOccurred(intensity: 0.75)
        }
        return .yes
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
