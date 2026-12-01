import SwiftUI

extension View {
    /// The list column of Mail and Needs approval: 330 wide, and it keeps that width down to
    /// the window's minimum, because the pane beside it gives up width first (RF0-5).
    func listColumn() -> some View {
        frame(minWidth: 280, idealWidth: 330, maxWidth: 330).layoutPriority(1)
    }

    /// The pane beside a list column: the remaining width, 280 at the least.
    func detailColumn() -> some View {
        frame(minWidth: 280, maxWidth: .infinity)
    }
}
