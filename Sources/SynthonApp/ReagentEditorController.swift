import AppKit

final class ReagentEditorController: NSViewController, NSTextFieldDelegate {
    var onChange: ((String, String) -> Void)?
    private let topField = NSTextField()
    private let bottomField = NSTextField()

    init(top: String, bottom: String) {
        super.init(nibName: nil, bundle: nil)
        topField.stringValue = top
        bottomField.stringValue = bottom
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 118))

        let topLabel = NSTextField(labelWithString: "Above arrow")
        topLabel.font = Theme.font(size: 11)
        topLabel.textColor = Theme.slate
        topLabel.frame = NSRect(x: 12, y: 86, width: 76, height: 17)
        container.addSubview(topLabel)

        let bottomLabel = NSTextField(labelWithString: "Below arrow")
        bottomLabel.font = Theme.font(size: 11)
        bottomLabel.textColor = Theme.slate
        bottomLabel.frame = NSRect(x: 12, y: 50, width: 76, height: 17)
        container.addSubview(bottomLabel)

        topField.frame = NSRect(x: 94, y: 80, width: 174, height: 24)
        bottomField.frame = NSRect(x: 94, y: 42, width: 174, height: 24)
        for field in [topField, bottomField] {
            field.font = Theme.font(size: 12)
            field.placeholderString = "Reagent"
            field.delegate = self
            field.bezelStyle = .roundedBezel
            container.addSubview(field)
        }

        let hint = NSTextField(labelWithString: "Live updates arrow length and Auto Layout")
        hint.font = Theme.font(size: 10)
        hint.textColor = Theme.slate
        hint.frame = NSRect(x: 12, y: 14, width: 256, height: 16)
        container.addSubview(hint)

        view = container
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(topField)
    }

    func controlTextDidChange(_ obj: Notification) {
        onChange?(topField.stringValue, bottomField.stringValue)
    }
}
