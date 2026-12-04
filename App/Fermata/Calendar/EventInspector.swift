import FermataCore
import FermataScreens
import SwiftUI

/// The event inspector, 280 wide on the rail colour (Calendar.dc.html, aside).
struct EventInspector: View {
    @Environment(AppModel.self) private var model
    let inspector: EventInspectorModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    if let pill = inspector.statusPill {
                        Text(pill)
                            .font(Theme.labelBold)
                            .foregroundStyle(Theme.warningText)
                            .padding(.horizontal, 8)
                            .frame(height: 20)
                            .background(Theme.warningBackground, in: Capsule())
                    }
                    Text(inspector.title).font(.system(size: 18, weight: .bold))
                    Text(inspector.when).font(Theme.body)
                    Text(inspector.place).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                if inspector.showsRSVP {
                    FlowLayout {
                        AccentButton(title: "Accept") {}
                        OutlineButton(title: "Maybe") {}
                        OutlineButton(title: "Decline") {}
                    }
                }
                if let clash = inspector.clash {
                    WarningNote(text: clash)
                }
                if !inspector.people.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("People").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                        ForEach(Array(inspector.people.enumerated()), id: \.offset) { _, person in
                            HStack(spacing: 8) {
                                Text(person.initials)
                                    .font(.system(size: 10, weight: .semibold))
                                    .frame(width: 24, height: 24)
                                    .background(Theme.avatar, in: Circle())
                                Text(person.name).font(Theme.body)
                                Spacer()
                                Text(person.status).font(Theme.label).foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                }
                if let thread = inspector.thread {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("From this thread").font(Theme.labelBold).foregroundStyle(Theme.secondary)
                        LinkButton(link: .openThread(thread.messageID)) {
                            HStack(spacing: 10) {
                                Image(systemName: "envelope").font(.system(size: 14)).foregroundStyle(Theme.accentText)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(thread.sender).font(.system(size: 13, weight: .semibold))
                                    Text(thread.detail).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                                Text("Open").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accentText)
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 12)
                            .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline))
                        }
                    }
                }
                notes
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Private notes, kept in memory in phase 0 (Event.privateNotes).
    private var notes: some View {
        @Bindable var model = model
        let index = model.events.firstIndex { $0.id == inspector.eventID }!
        let text = Binding(
            get: { model.events[index].privateNotes ?? "" },
            set: { model.events[index].privateNotes = $0.isEmpty ? nil : $0 })
        return VStack(alignment: .leading, spacing: 6) {
            Text("My notes").font(Theme.labelBold).foregroundStyle(Theme.secondary)
            TextField("Private, stored on this Mac", text: text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .lineLimit(3)
                .frame(height: Theme.lines(3, ofSize: 13), alignment: .topLeading)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.control))
        }
    }
}
