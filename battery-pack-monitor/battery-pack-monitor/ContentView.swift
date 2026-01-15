//
//  ContentView.swift
//  battery-pack-monitor
//
//  Created by feie9454 on 2026/1/7.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var state = AppState()

    var body: some View {
        NavigationStack(path: $state.path) {
            WelcomeView()
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .myBatteryPacks:
                        MyBatteryPacksView()
                    case .history:
                        HistoryView()
                    case .systemSettings:
                        SystemSettingsView()
                    case .batteryMain(let pack):
                        BatteryMainView(pack: pack)
                    }
                }
        }
        .environmentObject(state)
        .environment(\.locale, Locale(identifier: state.selectedLanguage.localeIdentifier))
    }
}

#Preview {
    ContentView()
}
