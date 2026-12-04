import SwiftUI

/// A package Fermata is built with, and its licence. `scripts/acknowledgements.sh` writes the
/// list from the packages the app links; `scripts/check.sh` fails when it falls behind.
struct Acknowledgement: Decodable, Identifiable, Hashable {
    let name: String
    let url: URL
    let license: String
    /// Apache 2.0 packages may carry a NOTICE, which has to travel with the licence.
    let notice: String?

    var id: String { name }

    static func bundled() throws -> [Acknowledgement] {
        guard let file = Bundle.main.url(forResource: "Acknowledgements", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode([Acknowledgement].self, from: Data(contentsOf: file))
    }
}

/// The licences, as a sheet over About Fermata: the packages beside the chosen one's text.
struct AcknowledgementsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Acknowledgement.ID?
    private let packages = (try? Acknowledgement.bundled()) ?? []

    private var chosen: Acknowledgement? {
        packages.first { $0.id == selection } ?? packages.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                List(packages, selection: $selection) { package in
                    Text(package.name).font(Theme.body)
                }
                .frame(width: 220)
                Rectangle().fill(Theme.hairline).frame(width: 1)
                ScrollView {
                    if let package = chosen {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(package.name).font(Theme.paneTitle)
                                Link(package.url.absoluteString, destination: package.url)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.accentText)
                            }
                            if let notice = package.notice {
                                Text(notice)
                            }
                            Text(package.license)
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.text)
                        .textSelection(.enabled)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .id(chosen?.id)
                .background(Theme.content)
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            HStack {
                Text("Fermata is built with these open-source packages.")
                    .font(Theme.label)
                    .foregroundStyle(Theme.secondary)
                Spacer()
                AccentButton(title: "Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
        }
        .frame(width: 760, height: 540)
        .onAppear { selection = selection ?? packages.first?.id }
    }
}
