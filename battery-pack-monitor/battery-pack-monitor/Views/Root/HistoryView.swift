import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        List {
            if state.history.isEmpty {
                Text(L10n.emptyNoHistory)
                    .foregroundStyle(.secondary)
            }

            ForEach(state.history) { pack in
                Button {
                    state.connectFromHistory(pack)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pack.displayName)
                            .font(.headline)
                        Text("\(Text(L10n.labelSerialNumber))：\(pack.serialNumber)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        if let last = pack.lastConnectedAt {
                            HStack(spacing: 0) {
                                Text(L10n.labelLastConnected)
                                Text("：")
                                Text(last, format: .dateTime.year().month().day().hour().minute())
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete(perform: state.deleteHistory)
        }
        .navigationTitle(L10n.navHistory)
    }
}

#Preview {
    NavigationStack {
        HistoryView()
            .environmentObject(AppState())
    }
}
