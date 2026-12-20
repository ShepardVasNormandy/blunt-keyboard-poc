import BluntCore
import CoreGraphics

enum KeyAction: Equatable {
    case character(Character)
    case shift, delete, space, `return`, globe, language
    case layer(ViewState.Layer)
}

struct KeySpec: Equatable {
    enum Style { case letter, modifier, space, action }

    var action: KeyAction
    /// In letter widths. nil shares what the row has left.
    var width: CGFloat?
    var style: Style
    var label = ""

    var id: String {
        switch action {
        case .character(let ch): "key.\(ch)"
        case .shift: "key.shift"
        case .delete: "key.delete"
        case .space: "key.space"
        case .return: "key.return"
        case .globe: "key.globe"
        case .language: "key.language"
        case .layer(let layer): "key.\(layer)"
        }
    }
}

enum RowItem: Equatable {
    case key(KeySpec)
    /// Takes what the row has left when no key does.
    case spring
}

/// Which keys are drawn, row by row. Everything that changes the keys goes in here.
/// Widths follow the iOS keyboard: shift and delete 1.36 letters, 123 and the language key 1.29, return 2.78.
struct KeyPlan: Equatable {
    struct Context: Equatable {
        var layout: Layout.ID
        var language: Language
        var layer: ViewState.Layer
        var numberRow: Bool
        var punctKeys: Bool
        var kind: HostTraits.Kind
        var needsGlobe: Bool
        var returnLabel: String
        var returnIsAction: Bool
    }

    let context: Context
    let rows: [[RowItem]]

    init(_ c: Context) {
        context = c
        func chars(_ s: String, width: CGFloat? = 1) -> [RowItem] {
            s.map { .key(KeySpec(action: .character($0), width: width, style: .letter)) }
        }
        let shift = RowItem.key(KeySpec(action: .shift, width: 1.36, style: .modifier))
        let delete = RowItem.key(KeySpec(action: .delete, width: 1.36, style: .modifier))
        var rows: [[RowItem]] = []

        switch c.layer {
        case .letters:
            let letters = Layout.of(c.layout).rows
            if c.numberRow { rows.append(chars(Layout.numberRow)) }
            rows.append([.spring] + chars(letters[0]) + [.spring])
            rows.append([.spring] + chars(letters[1]) + [.spring])
            rows.append([shift, .spring] + chars(letters[2]) + [.spring, delete])
        case .numbers, .symbols:
            let set = c.layer == .numbers ? Layout.numbers : Layout.symbols
            let other: ViewState.Layer = c.layer == .numbers ? .symbols : .numbers
            rows.append(chars(set[0]))
            rows.append(chars(set[1]))
            rows.append([.key(KeySpec(action: .layer(other), width: 1.36, style: .modifier, label: other == .symbols ? "#+=" : "123")), .spring]
                        + chars(set[2], width: 1.5) + [.spring, delete])
        }

        var bottom: [RowItem] = [.key(KeySpec(action: .layer(c.layer == .letters ? .numbers : .letters), width: 1.29, style: .modifier,
                                              label: c.layer == .letters ? "123" : "ABC"))]
        if c.needsGlobe { bottom.append(.key(KeySpec(action: .globe, width: 1.29, style: .modifier))) }
        bottom.append(.key(KeySpec(action: .language, width: 1.29, style: .modifier, label: c.language.rawValue.uppercased())))
        var marks: (Character, Character)? = switch c.kind {
        case .email: ("@", ".")
        case .url: ("/", ".")
        case .text, .number: c.punctKeys ? (",", ".") : nil
        }
        if c.layer != .letters { marks = nil }
        if let marks { bottom += chars(String(marks.0)) }
        bottom.append(.key(KeySpec(action: .space, width: nil, style: .space, label: c.language.name)))
        if let marks { bottom += chars(String(marks.1)) }
        bottom.append(.key(KeySpec(action: .return, width: c.needsGlobe ? 2 : 2.78, style: c.returnIsAction ? .action : .modifier, label: c.returnLabel)))
        rows.append(bottom)
        self.rows = rows
    }
}
