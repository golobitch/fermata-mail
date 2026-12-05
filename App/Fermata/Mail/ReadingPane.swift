import FermataCore
import FermataScreens
import SwiftUI

/// The reading pane (Main.dc.html, main section): toolbar, header, invite card, body, quick reply.
/// "Summarise" sits after the toolbar's spacer, and the thread's summary between the subject and
/// the sender row (MainSummary.dc.html; plan, call 10).
/// In List only it takes the list's place, with a way back at the start of its toolbar.
struct ReadingPane: View {
    /// The back button: the list's title, and what going back does. Esc does the same.
    struct Back {
        let title: String
        let action: () -> Void
    }

    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let pane: ReadingPaneModel
    var back: Back? = nil
    @State private var reply = ""

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Rectangle().fill(Theme.hairline).frame(height: 1)
            VStack(alignment: .leading, spacing: 18) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        if let card = pane.invite { InviteCard(card: card) }
                        if pane.showsOriginal { OriginalColoursBar(pane: pane) }
                        messageBody
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.automatic)
                quickReply
            }
            .padding(.top, 24)
            .padding(.horizontal, 32)
            .padding(.bottom, 20)
        }
    }

    /// The body is at most 620 pt wide, as in the mock; an email in its own colours sits on a
    /// light page of up to 640 (DarkOriginal.dc.html), which `MessageBodyView` sizes itself. Plain
    /// text shown in its original colours (DM6) keeps its column on a light page of its own, which
    /// `PlainTextBody` sizes.
    @ViewBuilder private var messageBody: some View {
        switch pane.body {
        case .html(let html):
            let message = model.messages.first { $0.id == pane.messageID }
            let remote = message.map { RemoteContentDecision.mode(for: $0, model: model) } ?? .blocked
            VStack(alignment: .leading, spacing: 12) {
                if let message, remote == .blocked, RemoteContentDecision.hasRemoteContent(html) {
                    RemoteContentBar(message: message)
                        .frame(maxWidth: 620, alignment: .leading)
                }
                MessageBodyView(html: html, remote: remote, inline: model.inlineParts[pane.messageID] ?? [], original: pane.showsOriginal) { url in
                    NSWorkspace.shared.open(url)
                }
                AttachmentChips(messageID: pane.messageID)
                    .frame(maxWidth: 620, alignment: .leading)
            }
            .frame(maxWidth: 640, alignment: .leading)
            .task(id: pane.messageID) {
                // Task 2.7a: a body that shows images from its own parts gets them once.
                guard model.inlineParts[pane.messageID] == nil, html.range(of: "cid:", options: .caseInsensitive) != nil,
                    let loader = model.inlinePartsLoader
                else { return }
                model.inlineParts[pane.messageID] = await loader(pane.messageID)
            }
        case .paragraphs(let paragraphs):
            VStack(alignment: .leading, spacing: 10) {
                PlainTextBody(paragraphs: paragraphs, original: pane.showsOriginal)
                AttachmentChips(messageID: pane.messageID)
                    .frame(maxWidth: 620, alignment: .leading)
            }
        case .loading:
            Text("Loading…").font(.system(size: 14)).foregroundStyle(Theme.secondary)
                .frame(maxWidth: 620, alignment: .leading)
        }
    }

    /// Opens a draft that a toolbar action started (task 2.5b).
    private func compose(_ draftID: Draft.ID?) {
        if let draftID { openWindow(id: WindowID.compose, value: draftID) }
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            if let back {
                Button(action: back.action) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                        Text(back.title).font(Theme.body).lineLimit(1)
                    }
                    .foregroundStyle(Theme.toolbarIcon)
                    .padding(.horizontal, 6)
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyboardMap.shortcut("Back to List"))
                .help("Back to the list (\(KeyboardMap.entry("Back to List")?.display ?? ""))")
                .accessibilityLabel("Back to \(back.title)")
                Rectangle().fill(Theme.hairline).frame(width: 1, height: 20).padding(.horizontal, 6)
            }
            ToolbarIcon(label: "Archive", systemImage: "archivebox") { MailActions(model: model).archiveSelection() }
            ToolbarIcon(label: "Delete", systemImage: "trash") { MailActions(model: model).deleteSelection() }
            SnoozeMenu()
            ToolbarIcon(label: "Flag", systemImage: "flag") { MailActions(model: model).toggleFlag() }
            Spacer()
            SummariseControl(messageID: pane.messageID)
            if let message = model.messages.first(where: { $0.id == pane.messageID }), MailActions(model: model).isDraft(message) {
                ToolbarIcon(label: "Edit Draft", systemImage: "pencil") { compose(MailActions(model: model).startEditingDraft(message)) }
            }
            ToolbarIcon(label: "Reply", systemImage: "arrowshape.turn.up.left") { compose(MailActions(model: model).startReply(all: false)) }
            ToolbarIcon(label: "Forward", systemImage: "arrowshape.turn.up.right") { compose(MailActions(model: model).startForward()) }
            Menu {
                Button("Reply All") { compose(MailActions(model: model).startReply(all: true)) }
                Button("Mark as Read or Unread") { MailActions(model: model).toggleRead() }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(Theme.toolbarIcon)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More actions")
            .accessibilityLabel("More actions")
        }
        .padding(.horizontal, 16)
        .frame(height: Theme.headerHeight)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(pane.subject).font(Theme.messageTitle).kerning(-0.2)
            SummarySlot(messageID: pane.messageID)
            HStack(spacing: 10) {
                Text(pane.initials)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(Theme.avatar, in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(pane.senderName).font(.system(size: 13, weight: .semibold))
                    Text(pane.recipientsLine).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Text(pane.dateLabel).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                if let label = pane.showOriginalLabel {
                    // "Show original" or "Back to dark" (DM6), only in dark on a darkened email.
                    Button { pane.toggleOriginal(in: model) } label: {
                        Text(label)
                            .font(.system(size: 12))
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.control))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(pane.showsOriginal ? .isSelected : [])
                }
            }
        }
    }

    private var quickReply: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(pane.replyPlaceholder, text: $reply, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(2)
                .frame(height: Theme.lines(2, ofSize: 14), alignment: .topLeading)
            HStack(spacing: 8) {
                Button {} label: {
                    Text("Insert my free times")
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.control))
                }
                .buttonStyle(.plain)
                Text(pane.sendingFrom).font(Theme.label).foregroundStyle(Theme.secondary)
                Spacer()
                AccentButton(title: "Send") {}
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.control))
    }
}

/// A plain-text body: its paragraphs in 14 pt text, in a column at most 620 pt wide. Shown in its
/// original colours (DM6), the same column sits dark on the light page, which grows round it by its
/// padding to at most 660 (DarkMain.dc.html). Where the pane has room, the text keeps its width and
/// its line breaks.
struct PlainTextBody: View {
    private static let column: CGFloat = 620
    private static let side: CGFloat = 20
    let paragraphs: [String]
    var original = false

    var body: some View {
        let column = texts.frame(maxWidth: Self.column, alignment: .leading)
        if original {
            OwnColoursPage(isOn: true, saysWhy: false, width: Self.column + 2 * Self.side) {
                column
                    .foregroundStyle(Color(rgba: PaletteColour.text.light))
                    .padding(.vertical, 16)
                    .padding(.horizontal, Self.side)
            }
        } else {
            column
        }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .font(.system(size: 14))
                    .lineSpacing(7)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A 32 x 28 toolbar icon button.
struct ToolbarIcon: View {
    let label: String
    let systemImage: String
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15))
                .foregroundStyle(Theme.toolbarIcon)
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
