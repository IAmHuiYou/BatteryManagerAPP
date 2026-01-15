import Foundation
import SwiftUI

enum L10n {
    // MARK: - Helpers
    private static func bundle(for localeIdentifier: String) -> Bundle {
        if let path = Bundle.main.path(forResource: localeIdentifier, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        // Fallback: try language code only (e.g. "en")
        if let lang = localeIdentifier.split(separator: "-").first,
           let path = Bundle.main.path(forResource: String(lang), ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return .main
    }

    static func string(_ key: String, localeIdentifier: String) -> String {
        NSLocalizedString(key, tableName: nil, bundle: bundle(for: localeIdentifier), comment: "")
    }

    static func format(_ key: String, localeIdentifier: String, _ args: CVarArg...) -> String {
        let fmt = string(key, localeIdentifier: localeIdentifier)
        return String(format: fmt, locale: Locale(identifier: localeIdentifier), arguments: args)
    }

    // MARK: - Root / Navigation
    static let navMyBatteryPacks: LocalizedStringKey = "nav.myBatteryPacks"
    static let navHistory: LocalizedStringKey = "nav.history"
    static let navSystemSettings: LocalizedStringKey = "nav.systemSettings"

    static let sectionBluetooth: LocalizedStringKey = "section.bluetooth"
    static let labelStatus: LocalizedStringKey = "label.status"

    static let scanningInProgress: LocalizedStringKey = "scanning.inProgress"
    static let scanningStopped: LocalizedStringKey = "scanning.stopped"
    static let buttonStartScan: LocalizedStringKey = "button.startScan"
    static let buttonStopScan: LocalizedStringKey = "button.stopScan"

    static let sectionNearbyPacks: LocalizedStringKey = "section.nearbyPacks"
    static let emptyNoPacksFound: LocalizedStringKey = "empty.noPacksFound"

    static let overlayConnecting: LocalizedStringKey = "overlay.connecting"

    // MARK: - Welcome
    static let welcomeTitle: LocalizedStringKey = "welcome.title"
    static let menuMyPacksTitle: LocalizedStringKey = "menu.myPacks.title"
    static let menuMyPacksSubtitle: LocalizedStringKey = "menu.myPacks.subtitle"
    static let menuHistoryTitle: LocalizedStringKey = "menu.history.title"
    static let menuHistorySubtitle: LocalizedStringKey = "menu.history.subtitle"
    static let menuSettingsTitle: LocalizedStringKey = "menu.settings.title"
    static let menuSettingsSubtitle: LocalizedStringKey = "menu.settings.subtitle"
    static let menuExitTitle: LocalizedStringKey = "menu.exit.title"
    static let menuExitSubtitle: LocalizedStringKey = "menu.exit.subtitle"

    static let alertExitTitle: LocalizedStringKey = "alert.exit.title"
    static let alertExitOk: LocalizedStringKey = "alert.exit.ok"
    static let alertExitMessage: LocalizedStringKey = "alert.exit.message"

    // MARK: - History
    static let emptyNoHistory: LocalizedStringKey = "empty.noHistory"
    static let labelSerialNumber: LocalizedStringKey = "label.serialNumber"
    static let labelLastConnected: LocalizedStringKey = "label.lastConnected"

    // MARK: - Settings
    static let sectionLanguage: LocalizedStringKey = "section.language"
    static let sectionAbout: LocalizedStringKey = "section.about"
    static let labelVersion: LocalizedStringKey = "label.version"

    // MARK: - Battery Tabs
    static let tabOverview: LocalizedStringKey = "tab.overview"
    static let tabMonitor: LocalizedStringKey = "tab.monitor"
    static let tabHealth: LocalizedStringKey = "tab.health"
    static let tabSettings: LocalizedStringKey = "tab.settings"

    static let buttonDisconnect: LocalizedStringKey = "button.disconnect"

    // MARK: - Overview
    static let sectionOverview: LocalizedStringKey = "section.overview"
    static let labelConnected: LocalizedStringKey = "label.connected"
    static let valueYes: LocalizedStringKey = "value.yes"
    static let valueNo: LocalizedStringKey = "value.no"
    static let labelSoc: LocalizedStringKey = "label.soc"
    static let labelTemperature: LocalizedStringKey = "label.temperature"
    static let labelBmsStatus: LocalizedStringKey = "label.bmsStatus"
    static let buttonRefreshData: LocalizedStringKey = "button.refreshData"

    static let sectionBasicInfo: LocalizedStringKey = "section.basicInfo"
    static let labelPackName: LocalizedStringKey = "label.packName"
    static let labelPackModel: LocalizedStringKey = "label.packModel"
    static let labelPackIdentifier: LocalizedStringKey = "label.packIdentifier"
    static let labelMac: LocalizedStringKey = "label.mac"

    // MARK: - Monitor
    static let sectionLiveMonitor: LocalizedStringKey = "section.liveMonitor"
    static let labelLiveVoltage: LocalizedStringKey = "label.liveVoltage"
    static let labelLiveCurrent: LocalizedStringKey = "label.liveCurrent"
    static let buttonRefresh: LocalizedStringKey = "button.refresh"

    static let sectionCurrentChart: LocalizedStringKey = "section.currentChart"

    static let valueCurrentCharging: LocalizedStringKey = "value.current.charging"
    static let valueCurrentDischarging: LocalizedStringKey = "value.current.discharging"
    static let valueCurrentIdle: LocalizedStringKey = "value.current.idle"

    static let sectionCellVoltages: LocalizedStringKey = "section.cellVoltages"
    static let emptyNoData: LocalizedStringKey = "empty.noData"

    // MARK: - Health
    static let sectionHealthInfo: LocalizedStringKey = "section.healthInfo"
    static let labelCycleCount: LocalizedStringKey = "label.cycleCount"
    static let labelCapacity: LocalizedStringKey = "label.capacity"
    static let labelOverloadCount: LocalizedStringKey = "label.overloadCount"
    static let labelDeepDischargeCount: LocalizedStringKey = "label.deepDischargeCount"
    static let labelOverloadPercent: LocalizedStringKey = "label.overloadPercent"
    static let labelDeepDischargePercent: LocalizedStringKey = "label.deepDischargePercent"

    static let sectionTemperatureDistribution: LocalizedStringKey = "section.temperatureDistribution"

    // MARK: - Pack Settings
    static let sectionPack: LocalizedStringKey = "section.pack"
    static let fieldPackName: LocalizedStringKey = "field.packName"
    static let notePackName: LocalizedStringKey = "note.packName"

    static let sectionDeviceParameters: LocalizedStringKey = "section.deviceParameters"
    static let toggleBluetoothLock: LocalizedStringKey = "toggle.bluetoothLock"
    static let labelMinDischargeVoltage: LocalizedStringKey = "label.minDischargeVoltage"
    static let labelMaxChargeCurrent: LocalizedStringKey = "label.maxChargeCurrent"
    static let labelMaxDischargeCurrent: LocalizedStringKey = "label.maxDischargeCurrent"
    static let labelMaxDischargeTemp: LocalizedStringKey = "label.maxDischargeTemp"
    static let labelMaxChargeTemp: LocalizedStringKey = "label.maxChargeTemp"

    static let statusSyncing: LocalizedStringKey = "status.syncing"
    static let statusRefreshing: LocalizedStringKey = "status.refreshing"
    static let buttonReadFromDevice: LocalizedStringKey = "button.readFromDevice"
    static let buttonWriteToDevice: LocalizedStringKey = "button.writeToDevice"

    // MARK: - AppState (runtime messages)
    static let msgBluetoothPoweredOffKey = "msg.bluetooth.poweredOff"
    static let msgBluetoothUnauthorizedKey = "msg.bluetooth.unauthorized"
    static let msgBluetoothUnsupportedKey = "msg.bluetooth.unsupported"
    static let msgBluetoothInitializingKey = "msg.bluetooth.initializing"
    static let msgBluetoothAbnormalKey = "msg.bluetooth.abnormal"

    static let msgDeviceNotNearbyKey = "msg.device.notNearby"
    static let msgConnectTimeoutOrNotReadyKey = "msg.connect.timeoutOrNotReady"
    static let msgConfigServiceNotReadyKey = "msg.service.config.notReady"
    static let msgReadServiceNotReadyKey = "msg.service.read.notReady"

    static let errReadBatteryDataFailedKey = "error.readBatteryDataFailed"
    static let errReadConfigFailedKey = "error.readConfigFailed"
    static let errWriteConfigFailedKey = "error.writeConfigFailed"

    static let labelModelShort: LocalizedStringKey = "label.model.short"
    static let labelIdentifierShort: LocalizedStringKey = "label.identifier.short"
    static let labelSerialNumberShort: LocalizedStringKey = "label.serialNumber.short"

    static let valueUnknownKey = "value.unknown"
    static let valueUnknownDeviceKey = "value.unknownDevice"

    static let bluetoothStateUnknownKey = "bluetooth.state.unknown"
    static let bluetoothStateResettingKey = "bluetooth.state.resetting"
    static let bluetoothStateUnsupportedKey = "bluetooth.state.unsupported"
    static let bluetoothStateUnauthorizedKey = "bluetooth.state.unauthorized"
    static let bluetoothStatePoweredOffKey = "bluetooth.state.poweredOff"
    static let bluetoothStatePoweredOnKey = "bluetooth.state.poweredOn"
}
