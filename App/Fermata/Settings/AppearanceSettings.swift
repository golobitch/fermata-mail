import FermataScreens
import SwiftUI

/// The Appearance pane (Appearance.dc.html): the Mail layout, chosen from two cards. The choice
/// is saved at once and the open Mail window follows it, with no restart (spec section 6).
struct AppearanceSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let chosen = model.mailLayout
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Appearance").font(Theme.settingsTitle)
                Text("How the Mail window is laid out.").font(Theme.body).foregroundStyle(Theme.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Mail layout").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                HStack(alignment: .top, spacing: 14) {
                    ForEach(MailLayout.allCases, id: \.self) { layout in
                        LayoutCard(layout: layout, isChosen: layout == chosen) { model.mailLayout = layout }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Mail layout")
                Text(chosen.settingsNote).font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One layout: a drawing of the window, a radio mark, the name and a line about it.
private struct LayoutCard: View {
    let layout: MailLayout
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 12) {
                LayoutDrawing(layout: layout)
                    .frame(height: 168)
                    .background(Theme.content)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.sidebarBorder))
                HStack(alignment: .top, spacing: 10) {
                    RadioMark(isOn: isChosen).padding(.top, 1)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(layout.title).font(.system(size: 13, weight: .semibold))
                        Text(layout.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isChosen ? Theme.accentText : Theme.hairline, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(layout.title)
        .accessibilityHint(layout.summary)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}

/// A 16 pt radio circle: a 5 pt accent ring when on, a 1.5 pt grey ring when off.
private struct RadioMark: View {
    let isOn: Bool

    var body: some View {
        Circle()
            .fill(Theme.elevated)
            .overlay(Circle().strokeBorder(isOn ? Theme.accentText : Theme.ring, lineWidth: isOn ? 5 : 1.5))
            .frame(width: 16, height: 16)
    }
}

/// The small window drawn on each card: sidebar, then the list beside a message (Split) or
/// one-line rows (List only), then the Today rail. Sizes are the mock's.
private struct LayoutDrawing: View {
    let layout: MailLayout

    private static let strong = Theme.secondary
    private static let mid = Theme.sketchMid
    private static let faint = Theme.sketchFaint
    private static let soft = Theme.sketchSoft
    private static let subjects: [CGFloat] = [0.22, 0.26, 0.18, 0.24, 0.30, 0.20, 0.27, 0.16, 0.23, 0.25]

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            HStack(spacing: 0) {
                sidebar.frame(width: width * 0.15)
                Rectangle().fill(Theme.sidebarBorder).frame(width: 1)
                switch layout {
                case .split:
                    splitList.frame(width: width * 0.31)
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    message
                case .list:
                    oneLineRows
                }
                Rectangle().fill(Theme.hairline).frame(width: 1)
                rail.frame(width: width * 0.17)
            }
        }
        .accessibilityHidden(true)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Bar(fraction: 0.8, color: Self.mid)
            Bar(fraction: 0.6, color: Self.faint)
            Bar(fraction: 0.7, color: Self.faint)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 7)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
    }

    private var splitList: some View {
        VStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { index in
                let on = index == 0
                VStack(alignment: .leading, spacing: 4) {
                    Bar(fraction: 0.45, color: on ? Theme.onAccent : Self.strong)
                    Bar(fraction: 0.8, color: on ? Theme.onAccent : Self.mid)
                    Bar(fraction: 0.95, color: on ? Theme.onAccent : Self.soft)
                }
                .padding(.top, 6)
                .padding(.horizontal, 6)
                .padding(.bottom, 7)
                .background(on ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 5))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 7) {
            Bar(fraction: 0.5, height: 6, color: Self.strong)
            Bar(fraction: 0.3, color: Self.faint)
            RoundedRectangle(cornerRadius: 5)
                .fill(Theme.accentTint)
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.sidebarBorder))
                .frame(height: 34)
                .padding(.vertical, 4)
            Bar(fraction: 1, color: Self.soft)
            Bar(fraction: 1, color: Self.soft)
            Bar(fraction: 0.7, color: Self.soft)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
    }

    private var oneLineRows: some View {
        VStack(spacing: 2) {
            ForEach(Array(Self.subjects.enumerated()), id: \.offset) { index, subject in
                OneLine(isOn: index == 0, subject: subject)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity)
    }

    private var rail: some View {
        VStack(alignment: .leading, spacing: 6) {
            Bar(fraction: 0.55, color: Self.mid)
            RoundedRectangle(cornerRadius: 4)
                .fill(Theme.elevated)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.hairline))
                .frame(height: 16)
            Bar(fraction: 0.8, color: Self.soft)
            Bar(fraction: 0.65, color: Self.soft)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 7)
        .frame(maxHeight: .infinity)
        .background(Theme.rail)
    }

    /// A 13 pt row: sender, subject, body and date as bars, the first row selected.
    private struct OneLine: View {
        let isOn: Bool
        let subject: CGFloat

        var body: some View {
            GeometryReader { proxy in
                let inner = max(0, proxy.size.width - 12)
                HStack(spacing: 6) {
                    capsule(isOn ? Theme.onAccent : LayoutDrawing.strong).frame(width: inner * 0.15)
                    capsule(isOn ? Theme.onAccent : LayoutDrawing.mid).frame(width: inner * subject)
                    capsule(isOn ? Theme.onAccent : LayoutDrawing.soft)
                    capsule(isOn ? Theme.onAccent : LayoutDrawing.soft).frame(width: inner * 0.08)
                }
                .padding(.horizontal, 6)
                .frame(height: 13)
            }
            .frame(height: 13)
            .background(isOn ? Theme.accent : .clear, in: RoundedRectangle(cornerRadius: 4))
        }

        private func capsule(_ color: Color) -> some View {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(height: 4)
        }
    }
}

/// A rounded bar a fraction of its container's width.
private struct Bar: View {
    let fraction: CGFloat
    var height: CGFloat = 4
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            RoundedRectangle(cornerRadius: height / 2).fill(color).frame(width: proxy.size.width * fraction, height: height)
        }
        .frame(height: height)
    }
}
