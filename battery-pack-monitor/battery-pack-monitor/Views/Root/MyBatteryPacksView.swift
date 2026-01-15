import SwiftUI
import CoreBluetooth

struct MyBatteryPacksView: View {
    @EnvironmentObject private var state: AppState

    private var bluetoothStateText: String {
        let localeId = state.selectedLanguage.localeIdentifier
        switch state.bluetoothState {
        case .unknown:
            return L10n.string(L10n.bluetoothStateUnknownKey, localeIdentifier: localeId)
        case .resetting:
            return L10n.string(L10n.bluetoothStateResettingKey, localeIdentifier: localeId)
        case .unsupported:
            return L10n.string(L10n.bluetoothStateUnsupportedKey, localeIdentifier: localeId)
        case .unauthorized:
            return L10n.string(L10n.bluetoothStateUnauthorizedKey, localeIdentifier: localeId)
        case .poweredOff:
            return L10n.string(L10n.bluetoothStatePoweredOffKey, localeIdentifier: localeId)
        case .poweredOn:
            return L10n.string(L10n.bluetoothStatePoweredOnKey, localeIdentifier: localeId)
        @unknown default:
            return L10n.string(L10n.bluetoothStateUnknownKey, localeIdentifier: localeId)
        }
    }

    private func isPlaceholder(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        // 兼容旧数据：之前可能写入过“未知/Unknown/Неизвестно”等占位
        return trimmed == "未知" || trimmed == "Unknown" || trimmed == "Неизвестно"
    }

    var body: some View {
        ZStack {
            List {
                Section(L10n.sectionBluetooth) {
                    LabeledContent(L10n.labelStatus) {
                        Text(verbatim: bluetoothStateText)
                            .foregroundColor(state.bluetoothState == .poweredOn ? .secondary : .red)
                    }

                    if let msg = state.lastErrorMessage, !msg.isEmpty {
                        Text(verbatim: msg)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    if state.isScanning {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(L10n.scanningInProgress)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(L10n.scanningStopped)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        state.isScanning ? state.stopScan() : state.startScan()
                    } label: {
                        Text(state.isScanning ? L10n.buttonStopScan : L10n.buttonStartScan)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(state.bluetoothState != .poweredOn)
                }

                Section(L10n.sectionNearbyPacks) {
                    if state.discoveredPacks.isEmpty {
                        Text(L10n.emptyNoPacksFound)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(state.discoveredPacks) { pack in
                        Button {
                            Task { await state.connect(to: pack) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pack.displayName)
                                    .font(.headline)

                                let modelValue = isPlaceholder(pack.model) ? BatteryPack.defaultModel : pack.model
                                let identifierValue = isPlaceholder(pack.identifier) ? BatteryPack.defaultIdentifier : pack.identifier
                                (
                                    Text(L10n.labelModelShort)
                                    + Text("：")
                                    + Text(verbatim: modelValue)
                                    + Text("  ·  ")
                                    + Text(L10n.labelIdentifierShort)
                                    + Text("：")
                                    + Text(verbatim: identifierValue)
                                )
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)

                                let serialValue = isPlaceholder(pack.serialNumber) ? BatteryPack.defaultSerialNumber : pack.serialNumber
                                (
                                    Text(L10n.labelSerialNumberShort)
                                    + Text("：")
                                    + Text(verbatim: serialValue)
                                )
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .onAppear {
                state.startScan()
            }
            .navigationTitle(L10n.navMyBatteryPacks)

            if state.isConnecting {
                Color.black.opacity(0.25)
                    .ignoresSafeArea()

                VStack(spacing: 12) {
                    ProgressView()
                    Text(L10n.overlayConnecting)
                        .font(.headline)
                }
                .padding(18)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }
}

#Preview {
    NavigationStack {
        MyBatteryPacksView()
            .environmentObject(AppState())
    }
}
