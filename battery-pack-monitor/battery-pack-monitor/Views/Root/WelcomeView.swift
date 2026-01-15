import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                VStack(spacing: 10) {
                    Image("icon_1")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 56)

                    Image("icon_2")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 56)
                }
                .padding(.bottom, 20)

                Text(L10n.welcomeTitle)
                    .font(.largeTitle)
                    .fontWeight(.semibold)
                Text("Battery Pack Monitor")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 32)

            VStack(spacing: 12) {
                NavigationLink(value: AppRoute.myBatteryPacks) {
                    rowButton(title: L10n.menuMyPacksTitle, subtitle: L10n.menuMyPacksSubtitle)
                }

                NavigationLink(value: AppRoute.history) {
                    rowButton(title: L10n.menuHistoryTitle, subtitle: L10n.menuHistorySubtitle)
                }

                NavigationLink(value: AppRoute.systemSettings) {
                    rowButton(title: L10n.menuSettingsTitle, subtitle: L10n.menuSettingsSubtitle)
                }
            }
            .padding(.top, 20)

            Spacer()
        }
        .padding(.horizontal, 16)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func rowButton(title: LocalizedStringKey, subtitle: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

#Preview {
    NavigationStack {
        WelcomeView()
            .environmentObject(AppState())
    }
}
