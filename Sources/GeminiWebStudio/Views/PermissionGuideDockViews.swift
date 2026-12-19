import AppKit

@MainActor
final class DockedGuidePanel: NSPanel {
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }
}

/// Full-width 44pt native AppKit draggable row exporting `Gemini Web Studio.app` as an `NSURL`.
@MainActor
final class DockedDraggableAppRow: NSView, NSDraggingSource {
    private let appURL: URL
    private let dragBegan: () -> Void
    private let dragEnded: (NSDragOperation) -> Void
    private let reportFailure: () -> Void
    private let icon: NSImage
    private let hintLabel: NSTextField

    init(
        appURL: URL,
        finderLabel: String,
        dragHint: String,
        dragBegan: @escaping () -> Void,
        dragEnded: @escaping (NSDragOperation) -> Void,
        reportFailure: @escaping () -> Void
    ) {
        self.appURL = appURL
        self.dragBegan = dragBegan
        self.dragEnded = dragEnded
        self.reportFailure = reportFailure
        self.icon = NSWorkspace.shared.icon(forFile: appURL.path)
        let hintLabel = NSTextField(labelWithString: dragHint)
        hintLabel.font = .systemFont(ofSize: 12, weight: .regular)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        self.hintLabel = hintLabel
        super.init(frame: .zero)

        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 0.5

        let image = NSImageView(image: icon)
        image.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: appURL.lastPathComponent)
        nameLabel.font = .systemFont(ofSize: 14.5, weight: .medium)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false

        let grip = NSImageView()
        grip.image = NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .medium))
        grip.contentTintColor = .tertiaryLabelColor
        grip.translatesAutoresizingMaskIntoConstraints = false

        addSubview(image)
        addSubview(nameLabel)
        addSubview(hintLabel)
        addSubview(grip)

        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 30),
            image.heightAnchor.constraint(equalToConstant: 30),

            nameLabel.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 10),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

            grip.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            grip.centerYAnchor.constraint(equalTo: centerYAnchor),

            hintLabel.trailingAnchor.constraint(equalTo: grip.leadingAnchor, constant: -8),
            hintLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: hintLabel.leadingAnchor, constant: -10),
        ])

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(appURL.lastPathComponent)
        setAccessibilityHelp(finderLabel)

        let contextMenu = NSMenu()
        let revealItem = NSMenuItem(title: finderLabel, action: #selector(showInFinder), keyEquivalent: "")
        revealItem.target = self
        contextMenu.addItem(revealItem)
        self.menu = contextMenu

        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }
    override var needsPanelToBecomeKey: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateColors() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateColors() }

    func updateDragHint(_ hint: String) {
        hintLabel.stringValue = hint
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func mouseDragged(with event: NSEvent) {
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            reportFailure()
            return
        }
        let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        let dragIcon = NSWorkspace.shared.icon(forFile: appURL.path)
        dragIcon.size = NSSize(width: 36, height: 36)
        item.setDraggingFrame(NSRect(x: 10, y: 4, width: 36, height: 36), contents: dragIcon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func accessibilityPerformPress() -> Bool {
        showInFinder()
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 49 {
            showInFinder()
        } else {
            super.keyDown(with: event)
        }
    }

    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        dragBegan()
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragEnded(operation)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }

    @objc private func showInFinder() {
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            reportFailure()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([appURL])
    }
}
