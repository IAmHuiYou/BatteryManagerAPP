import SwiftUI
import BatteryManager

struct BatteryMainView: View {
    @EnvironmentObject private var state: AppState

    let pack: BatteryPack

    var body: some View {
        TabView {
            OverviewView(pack: pack)
                .tabItem { Label(L10n.tabOverview, systemImage: "rectangle.grid.2x2") }

            MonitorView(pack: pack)
                .tabItem { Label(L10n.tabMonitor, systemImage: "waveform.path.ecg") }

            HealthView(pack: pack)
                .tabItem { Label(L10n.tabHealth, systemImage: "heart.text.square") }

            PackSettingsView(pack: pack)
                .tabItem { Label(L10n.tabSettings, systemImage: "gearshape") }
        }
        // 连接后的界面：禁用返回按钮与侧滑返回，只允许通过“断开连接”退出
        .navigationBarBackButtonHidden(true)
        .background(NavigationBackControl(disabled: true))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    Task { await state.refreshBatteryData() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel(L10n.buttonRefreshData)
                .disabled(!state.isConnected)
            }

            ToolbarItem(placement: .principal) {
                TitleWithRefreshStatus(title: titleText, isRefreshing: state.isRefreshing)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n.buttonDisconnect) {
                    state.disconnect()
                }
                .disabled(!state.isConnected)
            }
        }
        .onChange(of: state.connectedPack) { _, newValue in
            if newValue == nil {
                state.path.removeAll()
            }
        }
    }

    private var titleText: String {
        if let dataName = state.batteryData?.name, !dataName.isEmpty {
            return dataName
        }
        if !state.packNameOverride.isEmpty {
            return state.packNameOverride
        }
        return pack.displayName
    }
}

private struct TitleWithRefreshStatus: View {
    let title: String
    let isRefreshing: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.tail)

            if isRefreshing {
                Text(L10n.statusRefreshing)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NavigationBackControl: UIViewControllerRepresentable {
    let disabled: Bool

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.disabled = disabled
        return controller
    }

    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.disabled = disabled
    }

    final class Controller: UIViewController {
        var disabled: Bool = false {
            didSet { apply() }
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // 离开该页面时恢复（避免影响其他页面的侧滑返回）
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }

        private func apply() {
            navigationItem.hidesBackButton = disabled
            navigationController?.interactivePopGestureRecognizer?.isEnabled = !disabled
        }
    }
}

#Preview {
    NavigationStack {
        BatteryMainView(pack: BatteryPack(displayName: "Demo", model: "-", identifier: "-", serialNumber: "-"))
            .environmentObject(AppState())
    }
}
