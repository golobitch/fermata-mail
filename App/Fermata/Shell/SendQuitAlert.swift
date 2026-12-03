import AppKit
import FermataScreens

/// The quit question and, after Send Now and Quit, what shows in its place. The app's is
/// `SendQuitAlert`; tests answer with their own.
protocol QuitAsking {
    /// Shows the question and waits for the answer.
    func ask(_ question: QuitQuestion) -> QuitAnswer
    /// "Sending 1 message…" in the question's place, until Fermata quits (R19).
    func showSending(_ text: String)
}

/// The quit question (SendQuit.dc.html, R21): an NSAlert with the mock's title, detail, icon and
/// three buttons, run modally. Light, as every Fermata window is (`preferredColorScheme(.light)`).
final class SendQuitAlert: QuitAsking {
    /// Where the question was, for the panel that takes its place.
    private var questionFrame: NSRect?
    /// Kept until Fermata quits.
    private var sendingPanel: NSPanel?

    func ask(_ question: QuitQuestion) -> QuitAnswer {
        let alert = Self.alert(for: question)
        // A quit from the Dock or by AppleScript can come while Fermata is in the background:
        // bring it forward, so the alert is key and Return and Esc reach it.
        NSApp.activate()
        let response = alert.runModal()
        questionFrame = alert.window.frame
        return Self.answer(for: response)
    }

    /// A small plain panel with a spinner and the text, centred where the question was. No buttons:
    /// it goes when Fermata quits, 10 s later at most (R19).
    func showSending(_ text: String) {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.startAnimation(nil)
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13)
        let row = NSStackView(views: [spinner, label])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)

        let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.appearance = NSAppearance(named: .aqua)
        panel.level = .modalPanel
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = row
        panel.setContentSize(row.fittingSize)
        if let questionFrame {
            panel.setFrameOrigin(NSPoint(x: questionFrame.midX - panel.frame.width / 2, y: questionFrame.midY - panel.frame.height / 2))
        } else {
            panel.center()
        }
        panel.orderFrontRegardless()
        sendingPanel = panel
    }

    /// The question, not yet shown.
    static func alert(for question: QuitQuestion) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.detail
        alert.icon = icon
        // The first button added is the default: Send Now and Quit. Esc chooses Don’t Quit. The
        // mock's row reads Quit, Don’t Quit, Send Now and Quit; macOS 27 stacks three buttons,
        // the default on top and Esc's button at the bottom.
        alert.addButton(withTitle: "Send Now and Quit")
        alert.addButton(withTitle: "Don’t Quit").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Quit")
        alert.window.appearance = NSAppearance(named: .aqua)
        return alert
    }

    static func answer(for response: NSApplication.ModalResponse) -> QuitAnswer {
        switch response {
        case .alertFirstButtonReturn: .sendNowAndQuit
        case .alertThirdButtonReturn: .quit
        // Don’t Quit, or the question went without an answer: stay.
        default: .dontQuit
        }
    }

    /// The mock's glyph, an arrow up out of a tray, in `accent` on a 40 pt square of `accentTint`
    /// with corners of 10. NSAlert draws its icon 64 pt square, so the square sits at the bottom
    /// left of a 64 pt image: 40 pt on screen, in line with the text, just above the title.
    static let icon: NSImage = {
        let accent = NSColor(Theme.accent), tint = NSColor(Theme.accentTint)
        return NSImage(size: NSSize(width: 64, height: 64), flipped: true) { _ in
            let square = NSRect(x: 0, y: 24, width: 40, height: 40)
            tint.setFill()
            NSBezierPath(roundedRect: square, xRadius: 10, yRadius: 10).fill()
            accent.setStroke()
            glyph(centredIn: square).stroke()
            return true
        }
    }()

    /// The mock's SVG path, "M12 15V5M8 9l4-4 4 4M5 14v4a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-4", in
    /// its 24-unit box drawn 22 pt square with a 1.9-unit round stroke, centred in `square`.
    private nonisolated static func glyph(centredIn square: NSRect) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 12, y: 15))
        path.line(to: NSPoint(x: 12, y: 5))
        path.move(to: NSPoint(x: 8, y: 9))
        path.line(to: NSPoint(x: 12, y: 5))
        path.line(to: NSPoint(x: 16, y: 9))
        path.move(to: NSPoint(x: 5, y: 14))
        path.line(to: NSPoint(x: 5, y: 18))
        path.appendArc(from: NSPoint(x: 5, y: 19), to: NSPoint(x: 6, y: 19), radius: 1)
        path.line(to: NSPoint(x: 18, y: 19))
        path.appendArc(from: NSPoint(x: 19, y: 19), to: NSPoint(x: 19, y: 18), radius: 1)
        path.line(to: NSPoint(x: 19, y: 14))
        let side: CGFloat = 22, scale = side / 24
        path.transform(using: AffineTransform(m11: scale, m12: 0, m21: 0, m22: scale,
                                              tX: square.midX - side / 2, tY: square.midY - side / 2))
        path.lineWidth = 1.9 * scale
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }
}
