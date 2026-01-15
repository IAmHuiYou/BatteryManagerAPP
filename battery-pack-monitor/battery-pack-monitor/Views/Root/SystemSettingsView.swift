import SwiftUI

struct SystemSettingsView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Form {
            Section {
                Picker(L10n.sectionLanguage, selection: $state.selectedLanguage) {
                    ForEach(AppState.Language.allCases) { lang in
                        Text(lang.rawValue).tag(lang)
                    }
                }
                .pickerStyle(.navigationLink)
            } header: {
                Text(L10n.sectionLanguage)
            }

            Section(L10n.sectionAbout) {
                LabeledContent(L10n.labelVersion) {
                    Text("1.0")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(L10n.navSystemSettings)
    }
}

#Preview {
    NavigationStack {
        SystemSettingsView()
            .environmentObject(AppState())
    }
}
