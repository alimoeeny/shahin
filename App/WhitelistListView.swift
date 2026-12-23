import SwiftUI
import ProcWatchCore

/// A small, flat list of every whitelisted program, each with a Remove button.
/// Presented from the footer "Whitelist (N)" button or the icon's right-click
/// menu. Not a settings screen: one list, one action per row, in the app's style.
struct WhitelistListView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Whitelist")
                .font(.title3)
                .fontWeight(.semibold)
            Text("A whitelisted name never raises the icon, for every process with that name.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if model.whitelist.entries.isEmpty {
                Text("Nothing whitelisted")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                List {
                    ForEach(model.whitelist.entries, id: \.self) { key in
                        HStack(spacing: 12) {
                            Text(key)
                                .font(.body)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(key)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("Remove") { model.removeWhitelistEntry(key) }
                                .controlSize(.small)
                                .help(WhitelistManager.removeLabel(for: key))
                                .accessibilityLabel(Text(WhitelistManager.removeLabel(for: key)))
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(16)
        .frame(width: 380, height: 300)
    }
}