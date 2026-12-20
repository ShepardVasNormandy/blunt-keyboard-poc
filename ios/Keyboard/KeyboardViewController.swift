import UIKit

final class KeyboardViewController: UIInputViewController {
    private let globe = UIButton(configuration: .gray())

    override func viewDidLoad() {
        super.viewDidLoad()

        let letter = UIButton(configuration: .gray())
        letter.configuration?.title = "a"
        letter.accessibilityIdentifier = "key.a"
        letter.addAction(UIAction { [weak self] _ in
            self?.textDocumentProxy.insertText("a")
        }, for: .touchUpInside)

        let delete = UIButton(configuration: .gray())
        delete.configuration?.image = UIImage(systemName: "delete.left")
        delete.accessibilityIdentifier = "key.delete"
        delete.accessibilityLabel = "Delete"
        delete.addAction(UIAction { [weak self] _ in
            self?.textDocumentProxy.deleteBackward()
        }, for: .touchUpInside)

        globe.configuration?.image = UIImage(systemName: "globe")
        globe.accessibilityIdentifier = "key.globe"
        globe.accessibilityLabel = "Next keyboard"
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let row = UIStackView(arrangedSubviews: [globe, letter, delete])
        row.spacing = 6
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(row)

        let height = view.heightAnchor.constraint(equalToConstant: 216)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height,
            row.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            row.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            row.heightAnchor.constraint(equalToConstant: 54),
        ])
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        globe.isHidden = !needsInputModeSwitchKey
    }
}
