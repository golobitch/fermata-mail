import AppKit
import FermataCore
import SwiftUI
import Testing
import WebKit
@testable import Fermata
@testable import FermataScreens

/// Bug 1 (2026-12-02): a long message didn't scroll with the pointer over its body. The body
/// is as tall as its page inside the reading pane's scroll view, and the web view kept every
/// scroll for itself.
@MainActor
struct MessageBodyScrollTests {
    @Test func scrollingOverALongBodyScrollsThePane() async throws {
        let model = try fixtureModel()
        let message = try #require(model.messages.first)
        let paragraphs = (1...200).map { "<p>Paragraph \($0) of a long message, with enough words to wrap.</p>" }.joined()
        model.bodies.removeAll { $0.messageID == message.id }
        model.bodies.append(MessageBody(id: UUID(), messageID: message.id, plainText: nil, sanitizedHTML: paragraphs))
        let reading = try #require(ReadingPaneModel(messageID: message.id, model: model, appearance: .light))

        let frame = NSRect(x: 0, y: 0, width: 600, height: 700)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: ReadingPane(pane: reading).environment(model))
        window.contentView = host
        host.frame = frame
        host.layoutSubtreeIfNeeded()
        let webView = try #require(descendants(of: host).compactMap { $0 as? WKWebView }.first)
        let pane = try #require(descendants(of: host).compactMap { $0 as? NSScrollView }.first)

        // The body grows to its page's height once it has loaded.
        let deadline = ContinuousClock.now + .seconds(10)
        while webView.frame.height < 2 * frame.height, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
            host.layoutSubtreeIfNeeded()
        }
        try #require(webView.frame.height >= 2 * frame.height, "the body never grew past the window")

        webView.scrollWheel(with: try wheel(dx: 0, dy: -200))
        try await Task.sleep(for: .milliseconds(500))
        #expect(pane.contentView.bounds.origin.y > 0)
    }

    /// A page wider than the pane still scrolls sideways in the body, and a trackpad gesture
    /// stays with whichever started it, momentum included, however it drifts.
    @Test func aGestureKeepsTheDirectionItStartedIn() throws {
        var routing = BodyScrollRouting()
        #expect(routing.scrollsPane(try wheel(dx: 0, dy: -40)))
        #expect(!routing.scrollsPane(try wheel(dx: -40, dy: 0)))

        #expect(!routing.scrollsPane(try wheel(dx: -30, dy: -2, phase: .began)))
        #expect(!routing.scrollsPane(try wheel(dx: -2, dy: -30, phase: .changed)))
        #expect(!routing.scrollsPane(try wheel(dx: 0, dy: -10, momentum: .changed)))

        #expect(routing.scrollsPane(try wheel(dx: -2, dy: -30, phase: .began)))
        #expect(routing.scrollsPane(try wheel(dx: -30, dy: -2, phase: .changed)))
        #expect(routing.scrollsPane(try wheel(dx: -10, dy: 0, momentum: .changed)))
    }

    /// A scroll event as a mouse wheel or trackpad sends it, in points; negative `dy` scrolls
    /// down. A trackpad's events carry the gesture's phase, then its momentum's.
    private func wheel(dx: Int32, dy: Int32, phase: NSEvent.Phase = [], momentum: NSEvent.Phase = []) throws -> NSEvent {
        let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        // CGScrollPhase and CGMomentumScrollPhase number the phases differently from NSEvent.
        let scrollPhase: [UInt: Int64] = [NSEvent.Phase.began.rawValue: 1, NSEvent.Phase.changed.rawValue: 2]
        let momentumPhase: [UInt: Int64] = [NSEvent.Phase.began.rawValue: 1, NSEvent.Phase.changed.rawValue: 2]
        if !phase.isEmpty { event.setIntegerValueField(.scrollWheelEventScrollPhase, value: try #require(scrollPhase[phase.rawValue])) }
        if !momentum.isEmpty { event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: try #require(momentumPhase[momentum.rawValue])) }
        let converted = try #require(NSEvent(cgEvent: event))
        try #require(converted.phase == phase && converted.momentumPhase == momentum)
        return converted
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
