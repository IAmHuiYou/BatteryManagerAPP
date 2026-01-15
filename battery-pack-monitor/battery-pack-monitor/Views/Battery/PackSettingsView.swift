import SwiftUI

struct PackSettingsView: View {
    @EnvironmentObject private var state: AppState

    let pack: BatteryPack

    var body: some View {
        Form {
            Section(L10n.sectionPack) {
                TextField(L10n.fieldPackName, text: $state.packNameOverride)
                Text(L10n.notePackName)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(L10n.sectionDeviceParameters) {
                if let msg = state.lastErrorMessage, !msg.isEmpty {
                    Text(msg)
                        .foregroundStyle(.red)
                }

                Toggle(L10n.toggleBluetoothLock, isOn: $state.configDraft.bluetoothLocked)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.labelMinDischargeVoltage)
                        Spacer()
                        Text(String(format: "%.1f V", state.configDraft.minDischargeVoltageV))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.configDraft.minDischargeVoltageV, in: 2.6...3.3, step: 0.1)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.labelMaxChargeCurrent)
                        Spacer()
                        Text(String(format: "%.1f A", state.configDraft.maxChargeCurrentA))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.configDraft.maxChargeCurrentA, in: 2.0...6.0, step: 0.1)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.labelMaxDischargeCurrent)
                        Spacer()
                        Text(String(format: "%.1f A", state.configDraft.maxDischargeCurrentA))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.configDraft.maxDischargeCurrentA, in: 30.0...60.0, step: 0.1)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.labelMaxDischargeTemp)
                        Spacer()
                        Text(String(format: "%.0f ℃", state.configDraft.maxDischargeTemperatureC))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.configDraft.maxDischargeTemperatureC, in: 60...70, step: 1)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.labelMaxChargeTemp)
                        Spacer()
                        Text(String(format: "%.0f ℃", state.configDraft.maxChargeTemperatureC))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.configDraft.maxChargeTemperatureC, in: 40...58, step: 1)
                }

                if state.isConfigBusy {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(L10n.statusSyncing)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button {
                    Task { await state.readConfigFromDevice() }
                } label: {
                    Text(L10n.buttonReadFromDevice)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .disabled(state.isConfigBusy || !state.isConnected)

                Button {
                    Task { await state.writeConfigToDevice() }
                } label: {
                    Text(L10n.buttonWriteToDevice)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .disabled(state.isConfigBusy || !state.isConnected)
            }
        }
        .onAppear {
            Task { await state.readConfigFromDevice() }
        }
    }
}

#Preview {
    NavigationStack {
        PackSettingsView(pack: BatteryPack(displayName: "Demo", model: "-", identifier: "-", serialNumber: "-"))
            .environmentObject(AppState())
    }
}
