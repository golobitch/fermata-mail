import AppKit
import FermataScreens
import SwiftUI

/// "Times that work for me" (Compose.dc.html): offered slots are filled, the rest dashed.
struct FreeTimesBlock: View {
    let freeTimes: FreeTimesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "calendar").font(.system(size: 13)).foregroundStyle(Theme.accentText)
                Text("Times that work for me").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                Text(freeTimes.summary).font(Theme.label).foregroundStyle(Theme.secondary)
            }
            FlowLayout(spacing: 8, rowSpacing: 8) {
                ForEach(freeTimes.slots) { slot in
                    Button { freeTimes.toggle(slot.id) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(slot.day).font(.system(size: 13, weight: .semibold))
                            Text(slot.time).font(.system(size: 12))
                        }
                        .foregroundStyle(slot.isOffered ? Theme.onAccent : Theme.text)
                        .padding(.vertical, 7)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 132, alignment: .leading)
                        .background(slot.isOffered ? Theme.accent : Theme.elevated, in: RoundedRectangle(cornerRadius: 9))
                        .overlay {
                            if !slot.isOffered {
                                RoundedRectangle(cornerRadius: 9)
                                    .strokeBorder(Theme.ring, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityAddTraits(slot.isOffered ? .isSelected : [])
                }
            }
            Text("Offered slots are held on your calendar as tentative until someone picks one. The rest are released automatically.")
                .font(Theme.label)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.text)
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.content)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline))
    }

    /// The block's height at a width, for the text attachment's bounds.
    static func height(for freeTimes: FreeTimesModel, width: CGFloat) -> CGFloat {
        let host = NSHostingView(rootView: FreeTimesBlock(freeTimes: freeTimes).frame(width: width))
        return ceil(host.fittingSize.height)
    }
}
