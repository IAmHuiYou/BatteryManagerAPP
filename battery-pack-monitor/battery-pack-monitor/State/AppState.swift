import Foundation
import SwiftUI
import Combine
import CoreBluetooth
import BatteryManager

@MainActor
final class AppState: ObservableObject {

    private static let logDateFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    enum Language: String, CaseIterable, Identifiable {
        case zhHans = "简体中文"
        case en = "English"
        case ru = "Русский"

        var id: String { rawValue }

        var localeIdentifier: String {
            switch self {
            case .zhHans:
                return "zh-Hans"
            case .en:
                return "en"
            case .ru:
                return "ru"
            }
        }
    }

    @Published var path: [AppRoute] = []

    @Published var discoveredPacks: [BatteryPack] = []
    @Published var isScanning: Bool = false
    @Published var isConnecting: Bool = false

    @Published var bluetoothState: CBManagerState = .unknown
    @Published var isConnected: Bool = false
    @Published var batteryData: BatteryPackData?
    @Published var lastAlertMessage: String?
    @Published var lastErrorMessage: String?

    @Published var isRefreshing: Bool = false

    struct CurrentSample: Identifiable, Equatable {
        let id: UUID
        let time: Date
        let currentA: Double

        init(time: Date = Date(), currentA: Double) {
            self.id = UUID()
            self.time = time
            self.currentA = currentA
        }
    }

    @Published var currentHistory: [CurrentSample] = []

    @Published var configDraft: BatteryConfigDraft = .init()
    @Published var isConfigBusy: Bool = false

    @Published var history: [BatteryPack] = []

    @Published var selectedLanguage: Language = .zhHans

    @Published var connectedPack: BatteryPack?

    // Pack settings (UI-only)
    @Published var packNameOverride: String = ""

    private let sdk: BatteryManagerSDK
    private var scanId: UUID?
    private var devicesById: [UUID: BluetoothDevice] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var monitorCancellables = Set<AnyCancellable>()
    private var refreshIndicatorTask: Task<Void, Never>?
    private var refreshToken = UUID()

    private let maxCurrentSamples = 180

    init(sdk: BatteryManagerSDK = .shared) {
        self.sdk = sdk

        bluetoothState = sdk.bluetoothManager.state

        sdk.bluetoothManager.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard let self else { return }
                self.bluetoothState = state
                if state == .poweredOn {
                    // 避免蓝牙刚启动时留下“未开启”的陈旧提示
                    self.lastErrorMessage = nil
                }
            }
            .store(in: &cancellables)

        sdk.bluetoothManager.$discoveredDevices
            .receive(on: DispatchQueue.main)
            .sink { [weak self] devices in
                self?.updateDiscoveredDevices(devices)
            }
            .store(in: &cancellables)

        sdk.connectionPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] (device, connected) in
                guard let self else { return }
                if connected {
                    self.isConnected = true
                } else if self.connectedPack?.id == device.id {
                    self.handleDisconnected()
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Draft
    struct BatteryConfigDraft: Equatable {
        var bluetoothLocked: Bool = false
        var minDischargeVoltageV: Double = 2.6
        var maxChargeCurrentA: Double = 2.0
        var maxDischargeCurrentA: Double = 30.0
        var maxDischargeTemperatureC: Double = 60
        var maxChargeTemperatureC: Double = 40

        init() {}

        init(from config: BatteryConfig) {
            bluetoothLocked = config.bluetoothLocked
            minDischargeVoltageV = Double(config.minDischargeVoltage_tenthV) / 10.0
            maxChargeCurrentA = Double(config.maxChargeCurrent_tenthA) / 10.0
            maxDischargeCurrentA = Double(config.maxDischargeCurrent_tenthA) / 10.0
            maxDischargeTemperatureC = Double(config.maxDischargeTemperature)
            maxChargeTemperatureC = Double(config.maxChargeTemperature)
        }

        func toConfig() -> BatteryConfig {
            BatteryConfig(
                bluetoothLocked: bluetoothLocked,
                minDischargeVoltage_tenthV: Int16((minDischargeVoltageV * 10).rounded()),
                maxChargeCurrent_tenthA: Int16((maxChargeCurrentA * 10).rounded()),
                maxDischargeCurrent_tenthA: Int16((maxDischargeCurrentA * 10).rounded()),
                maxDischargeTemperature: Int16(maxDischargeTemperatureC.rounded()),
                maxChargeTemperature: Int16(maxChargeTemperatureC.rounded())
            )
        }
    }

    func startScan() {
        guard !isScanning else { return }
        lastErrorMessage = nil
        guard bluetoothState == .poweredOn else {
            lastErrorMessage = bluetoothNotReadyMessage(for: bluetoothState)
            return
        }

        isScanning = true
        discoveredPacks.removeAll()
        devicesById.removeAll()

        scanId = sdk.scanForDevices(timeout: 10.0) { [weak self] devices in
            Task { @MainActor in
                guard let self else { return }
                self.isScanning = false
                self.updateDiscoveredDevices(devices)
            }
        }
    }

    func stopScan() {
        if let scanId {
            sdk.cancelScan(scanId)
            self.scanId = nil
        }
        isScanning = false
    }

    func connect(to pack: BatteryPack) async {
        lastErrorMessage = nil
        lastAlertMessage = nil
        isConnecting = true
        defer { isConnecting = false }

        currentHistory.removeAll()

        guard bluetoothState == .poweredOn else {
            lastErrorMessage = bluetoothNotReadyMessage(for: bluetoothState)
            return
        }
        guard let device = devicesById[pack.id] else {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.string(L10n.msgDeviceNotNearbyKey, localeIdentifier: localeId)
            return
        }

        sdk.connect(device)

        let ready = await waitForServicesReady(deviceId: device.id, timeout: 8.0)
        guard ready, let readService = sdk.readService else {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.string(L10n.msgConnectTimeoutOrNotReadyKey, localeIdentifier: localeId)
            return
        }

        // 读取基础信息（名称/型号/标识符）并更新 UI
        var updatedPack = pack
        do {
            let name = try await readService.readBatteryPackName()
            if let name, !name.isEmpty {
                updatedPack.displayName = name
                if packNameOverride.isEmpty { packNameOverride = name }
            } else if packNameOverride.isEmpty {
                packNameOverride = pack.displayName
            }
        } catch {
            if packNameOverride.isEmpty { packNameOverride = pack.displayName }
        }
        do {
            let model = try await readService.readBatteryPackModel()
            if let model, !model.isEmpty { updatedPack.model = model }
        } catch {}
        do {
            let identifier = try await readService.readBatteryPackIdentifier()
            if let identifier, !identifier.isEmpty { updatedPack.identifier = identifier }
        } catch {}

        // 首次读取一次数据（即使没开监控，也能立即展示）
        do {
            let data = try await readService.readBatteryPackInfo()
            batteryData = data
            logBatteryData(data, source: "连接后首次读取")
            recordCurrentSampleIfNeeded(from: data)
        } catch {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.format(L10n.errReadBatteryDataFailedKey, localeIdentifier: localeId, String(describing: error))
        }

        connectedPack = updatedPack
        updatedPack.lastConnectedAt = Date()
        history.removeAll { $0.id == updatedPack.id }
        history.insert(updatedPack, at: 0)

        // 订阅监控（用于监控页实时刷新）
        attachMonitorIfAvailable()

        path.append(.batteryMain(updatedPack))
    }

    func connectFromHistory(_ pack: BatteryPack) {
        // 历史记录中的设备可能不在附近；这里走同一条连接逻辑
        Task { await connect(to: pack) }
    }

    func deleteHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
    }

    func disconnect() {
        if let pack = connectedPack, let device = devicesById[pack.id] {
            sdk.disconnect(device)
        }
        handleDisconnected()
    }

    // MARK: - Config
    func readConfigFromDevice() async {
        lastErrorMessage = nil
        guard let service = sdk.configService else {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.string(L10n.msgConfigServiceNotReadyKey, localeIdentifier: localeId)
            return
        }
        isConfigBusy = true
        defer { isConfigBusy = false }
        do {
            let cfg = try await service.readAllParameters()
            configDraft = .init(from: cfg)
        } catch {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.format(L10n.errReadConfigFailedKey, localeIdentifier: localeId, String(describing: error))
        }
    }

    func writeConfigToDevice() async {
        lastErrorMessage = nil
        guard let service = sdk.configService else {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.string(L10n.msgConfigServiceNotReadyKey, localeIdentifier: localeId)
            return
        }
        isConfigBusy = true
        defer { isConfigBusy = false }
        do {
            try await service.updateParameters(configDraft.toConfig())
        } catch {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.format(L10n.errWriteConfigFailedKey, localeIdentifier: localeId, String(describing: error))
        }
    }

    func refreshBatteryData() async {
        lastErrorMessage = nil
        guard let readService = sdk.readService else {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.string(L10n.msgReadServiceNotReadyKey, localeIdentifier: localeId)
            return
        }
        let token = beginRefreshing()
        defer { endRefreshing(token: token) }
        do {
            let data = try await readService.readBatteryPackInfo()
            batteryData = data
            logBatteryData(data, source: "手动刷新")
            recordCurrentSampleIfNeeded(from: data)
        } catch {
            let localeId = selectedLanguage.localeIdentifier
            lastErrorMessage = L10n.format(L10n.errReadBatteryDataFailedKey, localeIdentifier: localeId, String(describing: error))
        }
    }

    // MARK: - Private
    private func updateDiscoveredDevices(_ devices: [BluetoothDevice]) {
        for d in devices {
            devicesById[d.id] = d
        }

        let packs = devicesById.values
            .sorted { ($0.rssi ?? -999) > ($1.rssi ?? -999) }
            .map { device -> BatteryPack in
                BatteryPack(
                    id: device.id,
                    displayName: device.name ?? BatteryPack.defaultDisplayName,
                    model: BatteryPack.defaultModel,
                    identifier: BatteryPack.defaultIdentifier,
                    serialNumber: device.sn ?? BatteryPack.defaultSerialNumber
                )
            }

        discoveredPacks = packs
    }

    private func waitForServicesReady(deviceId: UUID, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if sdk.bluetoothManager.connectedPeripheral?.identifier == deviceId,
               sdk.readService != nil,
               sdk.writeService != nil {
                return true
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return false
    }

    private func attachMonitorIfAvailable() {
        monitorCancellables.removeAll()
        guard let monitor = sdk.monitorService else { return }

        monitor.$batteryData
            .receive(on: DispatchQueue.main)
            .sink { [weak self] data in
                guard let self else { return }
                self.batteryData = data
                self.logBatteryData(data, source: "监控推送")
                if data != nil {
                    self.recordCurrentSampleIfNeeded(from: data)
                    // 自动刷新：短暂显示“刷新中”
                    let token = self.beginRefreshing()
                    self.endRefreshing(token: token, after: 0.7)
                }
            }
            .store(in: &monitorCancellables)

        monitor.alerts
            .receive(on: DispatchQueue.main)
            .sink { [weak self] alert in
                self?.lastAlertMessage = String(describing: alert)
            }
            .store(in: &monitorCancellables)

        monitor.startMonitoring()
    }

    private func beginRefreshing() -> UUID {
        refreshIndicatorTask?.cancel()
        let token = UUID()
        refreshToken = token
        isRefreshing = true
        return token
    }

    private func endRefreshing(token: UUID, after delaySeconds: TimeInterval = 0) {
        refreshIndicatorTask?.cancel()
        refreshIndicatorTask = Task { [weak self] in
            if delaySeconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            }
            await MainActor.run {
                guard let self else { return }
                guard self.refreshToken == token else { return }
                self.isRefreshing = false
            }
        }
    }

    private func handleDisconnected() {
        isConnected = false
        batteryData = nil
        lastAlertMessage = nil
        monitorCancellables.removeAll()
        connectedPack = nil
        currentHistory.removeAll()
    }

    private func recordCurrentSampleIfNeeded(from data: BatteryPackData?) {
        guard let data else { return }
        let signedCurrentA: Double
        switch data.bmsStatus.chargeDischargeMode {
        case .charging:
            signedCurrentA = data.chargeCurrentA
        case .discharging:
            signedCurrentA = -data.dischargeCurrentA
        case .idle, .reserved:
            signedCurrentA = 0
        }
        currentHistory.append(.init(currentA: signedCurrentA))
        if currentHistory.count > maxCurrentSamples {
            currentHistory.removeFirst(currentHistory.count - maxCurrentSamples)
        }
    }

    private func bluetoothNotReadyMessage(for state: CBManagerState) -> String {
        let localeId = selectedLanguage.localeIdentifier
        switch state {
        case .poweredOff:
            return L10n.string(L10n.msgBluetoothPoweredOffKey, localeIdentifier: localeId)
        case .unauthorized:
            return L10n.string(L10n.msgBluetoothUnauthorizedKey, localeIdentifier: localeId)
        case .unsupported:
            return L10n.string(L10n.msgBluetoothUnsupportedKey, localeIdentifier: localeId)
        case .resetting, .unknown:
            return L10n.string(L10n.msgBluetoothInitializingKey, localeIdentifier: localeId)
        case .poweredOn:
            return ""
        @unknown default:
            return L10n.string(L10n.msgBluetoothAbnormalKey, localeIdentifier: localeId)
        }
    }

    private func logBatteryData(_ data: BatteryPackData?, source: String) {
        let ts = Self.logDateFormatter.string(from: Date())
        let packTitle = connectedPack?.displayName ?? "(未连接)"
        print("\n【电池数据日志】\(ts)｜来源：\(source)｜设备：\(packTitle)")

        guard let data else {
            print("  数据：nil")
            return
        }

        func opt<T>(_ v: T?) -> String { v.map { String(describing: $0) } ?? "nil" }
        func optBool(_ v: Bool?) -> String {
            guard let v else { return "nil" }
            return v ? "是" : "否"
        }
        func hex16(_ v: UInt16?) -> String {
            guard let v else { return "nil" }
            return String(format: "0x%04X", v)
        }
        func hex8(_ v: UInt8?) -> String {
            guard let v else { return "nil" }
            return String(format: "0x%02X", v)
        }
        func dec32FromSN(_ hi: UInt16?, _ lo: UInt16?) -> String {
            guard let hi, let lo else { return "nil" }
            let combined = (UInt32(hi) << 16) | UInt32(lo)
            return "\(combined)（\(String(format: "0x%08X", combined))）"
        }
        func fmtRegs(_ regs: [UInt16]?) -> String {
            guard let regs else { return "nil" }
            if regs.isEmpty { return "[]" }
            return "[" + regs.map { String(format: "0x%04X", $0) }.joined(separator: ", ") + "]"
        }

        // 基本信息
        print("  软件版本：\(data.softwareVersion?.description ?? "nil")")
        print("  BMS状态：\(data.bmsStatus.description)")
        print("  充放电模式：\(String(describing: data.bmsStatus.chargeDischargeMode))")
        print("  温度：\(opt(data.temperature)) ℃")
        print("  SOC：\(data.stateOfCharge)%")

        // 电压/电流
        print("  总电压：\(String(format: "%.2f", data.totalVoltageV)) V")
        print("  充电电流：\(String(format: "%.1f", data.chargeCurrentA)) A（原始：\(data.chargeCurrent_tenthA) *0.1A）")
        print("  放电电流：\(String(format: "%.1f", data.dischargeCurrentA)) A（原始：\(data.dischargeCurrent_tenthA) *0.1A）")

        if data.cellVoltages.isEmpty {
            print("  电芯电压：[]")
        } else {
            let cells = zip(data.cellVoltages.enumerated(), data.cellVoltagesV)
                .map { (pair, v) in
                    let (idx, raw) = pair
                    return "B\(idx + 1)=\(String(format: "%.3f", v))V(\(raw))"
                }
                .joined(separator: "，")
            print("  电芯电压：\(cells)")
        }

        // 计数/容量
        print("  循环次数：\(data.cycleCount)")
        print("  过载次数：\(data.overloadCount)")
        print("  深度过放次数：\(data.deepDischargeCount)")
        print("  电芯容量：\(data.cellCapacity_mAh) mAh")

        // 保险/温度柱
        print("  充放电保险：放电=\(hex8(data.dischargeFuseStatus))，充电=\(hex8(data.chargeFuseStatus))")
        print("  温度柱：\(data.temperatureBars.isEmpty ? "[]" : "[" + data.temperatureBars.map { String($0) }.joined(separator: ", ") + "]")")

        // 生产/MAC
        print("  生产日期(原始)：年代偏移=\(opt(data.productionYearOffset))，月份=\(opt(data.productionMonth))")
        print("  MAC：\(data.macAddress ?? "nil")")

        // 参数
        print("  蓝牙锁：\(optBool(data.bluetoothLocked))")
        print("  最低放电电压：\(opt(data.minDischargeVoltage_tenthV)) (0.1V)")
        print("  最大充电电流：\(opt(data.maxChargeCurrent_tenthA)) (0.1A)")
        print("  最大放电电流：\(opt(data.maxDischargeCurrent_tenthA)) (0.1A)")
        print("  最高放电温度：\(opt(data.maxDischargeTemperature)) ℃")
        print("  最高充电温度：\(opt(data.maxChargeTemperature)) ℃")

        // SN / 事件记录
        print("  SN寄存器：高=\(hex16(data.snHigh))，低=\(hex16(data.snLow))，组合=\(dec32FromSN(data.snHigh, data.snLow))")
        print("  电流事件记录(0x0025-0x002A)：\(fmtRegs(data.currentEventRecords))")

        // 名称/型号/标识符（寄存器数组解析）
        print("  名称：\(data.name ?? "nil")")
        print("  型号：\(data.model ?? "nil")")
        print("  标识符：\(data.identifier ?? "nil")")
    }
}
