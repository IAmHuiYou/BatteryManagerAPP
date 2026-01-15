import Foundation
import Combine
import CoreBluetooth

/// 电池告警类型
public enum BatteryAlert: Equatable {
    case overTemperature(current: Int)
    case deepOverDischarge
    case lowVoltage
    case afeError
    case cellDamage
    case chargeComplete
    case dischargeOverload
    case custom(String)
}

/// 电池监控服务
/// - 功能：定时读取电池状态、检测异常、发布状态与告警、监控连接并尝试重连
public final class BatteryMonitorService: ObservableObject {

    @Published public private(set) var batteryData: BatteryPackData?
    @Published public private(set) var isConnected: Bool = false

    /// 告警发布器
    public let alerts = PassthroughSubject<BatteryAlert, Never>()
    /// 电量变化发布器（0-100）
    public let socPublisher = PassthroughSubject<UInt8, Never>()
    /// 连接状态发布器
    public let connectionPublisher = PassthroughSubject<Bool, Never>()

    private let manager: BluetoothManager
    private let device: BluetoothDevice
    private let readService: BMSReadService
    private let writeService: BMSWriteService?

    private var pollInterval: TimeInterval
    private var pollTask: Task<Void, Never>? = nil
    private var cancellables = Set<AnyCancellable>()

    // 自动重连策略
    private var reconnectAttempts = 0
    private let maxReconnectAttempts = 6

    // 上一次 SOC，用于差值检测
    private var lastSOC: UInt8? = nil

    public init(manager: BluetoothManager, device: BluetoothDevice, readService: BMSReadService, writeService: BMSWriteService? = nil, pollInterval: TimeInterval = 5.0) {
        self.manager = manager
        self.device = device
        self.readService = readService
        self.writeService = writeService
        self.pollInterval = pollInterval

        // 订阅连接与错误事件
        manager.connectionPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] (dev, connected) in
                guard let self = self else { return }
                if dev.id == self.device.id {
                    self.isConnected = connected
                    self.connectionPublisher.send(connected)
                    if connected {
                        self.reconnectAttempts = 0
                    } else {
                        self.scheduleReconnect()
                    }
                }
            }
            .store(in: &cancellables)

        manager.statePublisher
            .receive(on: DispatchQueue.main)
            .sink { _ in }
            .store(in: &cancellables)
    }

    // MARK: - 控制方法
    public func startMonitoring() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            await self?.pollLoop()
        }
    }

    public func stopMonitoring() {
        pollTask?.cancel()
        pollTask = nil
    }

    public func setPollInterval(_ interval: TimeInterval) {
        pollInterval = interval
        // 如果正在运行，重启循环以应用新间隔
        if pollTask != nil {
            stopMonitoring()
            startMonitoring()
        }
    }

    // MARK: - Poll loop
    private func pollLoop() async {
        while !Task.isCancelled {
            // 只有在设备连接时才读取
            if isConnected {
                do {
                    let pack = try await readService.readBatteryPackInfo()
                    await MainActor.run {
                        self.handleNewBatteryPack(pack)
                    }
                } catch {
                    // 发布错误作为自定义告警
                    await MainActor.run {
                        self.alerts.send(.custom("读取失败: \(error)"))
                    }
                }
            }
            // sleep
            try? await Task.sleep(nanoseconds: UInt64(pollInterval * 1_000_000_000))
        }
    }

    // 处理新的电池数据，检测异常并发布
    private func handleNewBatteryPack(_ pack: BatteryPackData) {
        let previous = batteryData
        batteryData = pack

        // SOC 变化通知
        let soc = pack.stateOfCharge
        if lastSOC == nil || lastSOC != soc {
            lastSOC = soc
            socPublisher.send(soc)
        }

        // 状态位检查
        let status = pack.bmsStatus
        if status.contains(.dischargeOverTemp) {
            alerts.send(.overTemperature(current: pack.temperature ?? -999))
        }
        if status.contains(.deepOverDischarge) {
            alerts.send(.deepOverDischarge)
        }
        if status.contains(.lowVoltage) {
            alerts.send(.lowVoltage)
        }
        if status.contains(.afeError) {
            alerts.send(.afeError)
        }
        if status.contains(.cellDamage) {
            alerts.send(.cellDamage)
        }
        if status.contains(.dischargeOverload) {
            alerts.send(.dischargeOverload)
        }
        if status.contains(.chargeComplete) {
            alerts.send(.chargeComplete)
        }

        // 检测 SOC 急剧下降（阈值 10%）
        if let prev = previous?.stateOfCharge {
            if prev >= 10 {
                let diff = Int(prev) - Int(soc)
                if diff >= 10 {
                    alerts.send(.custom("SOC 急降 \(diff)%"))
                }
            }
        }
    }

    // MARK: - Reconnect
    private func scheduleReconnect() {
        guard reconnectAttempts < maxReconnectAttempts else { return }
        reconnectAttempts += 1
        let delay = min(pow(2.0, Double(reconnectAttempts)), 60.0)
        Task.detached { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self = self else { return }
            // 尝试通过 manager 用 device 的 peripheral 发起连接
            self.manager.connect(self.device)
        }
    }

    // MARK: - Utility
    public func forceReconnect() {
        reconnectAttempts = 0
        manager.connect(device)
    }

    deinit {
        stopMonitoring()
        cancellables.forEach { $0.cancel() }
    }
}
