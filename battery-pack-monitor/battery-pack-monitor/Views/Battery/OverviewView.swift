import SwiftUI
import BatteryManager

struct OverviewView: View {
    @EnvironmentObject private var state: AppState

    let pack: BatteryPack

    var body: some View {
        List {
            Section(L10n.sectionOverview) {
                if let msg = state.lastErrorMessage, !msg.isEmpty {
                    Text(msg)
                        .foregroundStyle(.red)
                }

                LabeledContent(L10n.labelConnected) {
                    if state.isConnected {
                        Text(L10n.valueYes)
                    } else {
                        Text(L10n.valueNo)
                    }
                }
                LabeledContent(L10n.labelSoc) {
                    Text("\(Int(state.batteryData?.stateOfCharge ?? 0))%")
                }
                LabeledContent(L10n.labelTemperature) {
                    Text("\(state.batteryData?.temperature ?? 0)°C")
                }

                LabeledContent(L10n.labelBmsStatus) {
                    Text(state.batteryData?.bmsStatus.localizedDescription(localeIdentifier: state.selectedLanguage.localeIdentifier) ?? "-")
                        .foregroundStyle(.secondary)
                }
            }

            Section(L10n.sectionBasicInfo) {
                LabeledContent(L10n.labelPackName) {
                    Text(state.packNameOverride.isEmpty ? pack.displayName : state.packNameOverride)
                }
                LabeledContent(L10n.labelPackModel) {
                    Text(state.batteryData?.model ?? pack.model)
                }
                LabeledContent(L10n.labelPackIdentifier) {
                    Text(state.batteryData?.identifier ?? pack.identifier)
                }
                LabeledContent(L10n.labelSerialNumber) {
                    Text(pack.serialNumber)
                }

                LabeledContent(L10n.labelMac) {
                    Text(state.batteryData?.macAddress ?? "-")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

#Preview {
    OverviewView(pack: BatteryPack(displayName: "Demo", model: "-", identifier: "-", serialNumber: "-"))
        .environmentObject(AppState())
}
