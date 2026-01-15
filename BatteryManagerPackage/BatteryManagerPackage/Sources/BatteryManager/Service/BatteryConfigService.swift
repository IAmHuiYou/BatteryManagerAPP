import Foundation
import Combine
import CoreBluetooth

/// 电池配置结构体
public struct BatteryConfig: Codable, Equatable {
    public var bluetoothLocked: Bool
    /// 最低放电电压（单位：0.1V） 例如 26 表示 2.6V
    public var minDischargeVoltage_tenthV: Int16
    /// 最大充电电流（单位：0.1A） 例如 20 表示 2.0A
    public var maxChargeCurrent_tenthA: Int16
    /// 最大放电电流（单位：0.1A） 例如 300 表示 30.0A
    public var maxDischargeCurrent_tenthA: Int16
    /// 最高放电温度（摄氏度）
    public var maxDischargeTemperature: Int16
    /// 最高充电温度（摄氏度）
    public var maxChargeTemperature: Int16

    public init(bluetoothLocked: Bool, minDischargeVoltage_tenthV: Int16, maxChargeCurrent_tenthA: Int16, maxDischargeCurrent_tenthA: Int16, maxDischargeTemperature: Int16, maxChargeTemperature: Int16) {
        self.bluetoothLocked = bluetoothLocked
        self.minDischargeVoltage_tenthV = minDischargeVoltage_tenthV
        self.maxChargeCurrent_tenthA = maxChargeCurrent_tenthA
        self.maxDischargeCurrent_tenthA = maxDischargeCurrent_tenthA
        self.maxDischargeTemperature = maxDischargeTemperature
        self.maxChargeTemperature = maxChargeTemperature
    }
}

/// 管理电池配置读写的服务
public final class BatteryConfigService {

    public enum ConfigError: Error {
        case invalidParameter(String)
        case writeNotSupported
    }

    private let readService: BMSReadService
    private let writeService: BMSWriteService

    @Published public private(set) var currentConfig: BatteryConfig?
    public let configPublisher = PassthroughSubject<BatteryConfig, Never>()

    public init(readService: BMSReadService, writeService: BMSWriteService) {
        self.readService = readService
        self.writeService = writeService
    }

    // MARK: - 读取所有配置参数
    public func readAllParameters() async throws -> BatteryConfig {
        // 寄存器地址映射：
        // 0x001C -> bluetoothLocked (low byte bit0)
        // 0x001D -> minDischargeVoltage_tenthV
        // 0x001E -> maxChargeCurrent_tenthA
        // 0x001F -> maxDischargeCurrent_tenthA
        // 0x0020 -> maxDischargeTemperature
        // 0x0021 -> maxChargeTemperature
        let reg001C = try await readService.readRegister(address: 0x001C)
        let reg001D = try await readService.readRegister(address: 0x001D)
        let reg001E = try await readService.readRegister(address: 0x001E)
        let reg001F = try await readService.readRegister(address: 0x001F)
        let reg0020 = try await readService.readRegister(address: 0x0020)
        let reg0021 = try await readService.readRegister(address: 0x0021)

        let bluetoothLocked = (UInt8(reg001C & 0x00FF) & 0x01) != 0
        let config = BatteryConfig(
            bluetoothLocked: bluetoothLocked,
            minDischargeVoltage_tenthV: Int16(bitPattern: reg001D),
            maxChargeCurrent_tenthA: Int16(bitPattern: reg001E),
            maxDischargeCurrent_tenthA: Int16(bitPattern: reg001F),
            maxDischargeTemperature: Int16(bitPattern: reg0020),
            maxChargeTemperature: Int16(bitPattern: reg0021)
        )
        currentConfig = config
        configPublisher.send(config)
        return config
    }

    // MARK: - 参数验证（与项目约定的范围）
    public func validate(_ config: BatteryConfig) throws {
        // 最低放电电压：2.6 - 3.3 V -> 26 - 33 (0.1V 单位)
        guard config.minDischargeVoltage_tenthV >= 26 && config.minDischargeVoltage_tenthV <= 33 else {
            throw ConfigError.invalidParameter("minDischargeVoltage_tenthV out of range (2.6..3.3 V)")
        }
        // 最大充电电流：2.0 - 6.0 A -> 20 - 60 (0.1A 单位)
        guard config.maxChargeCurrent_tenthA >= 20 && config.maxChargeCurrent_tenthA <= 60 else {
            throw ConfigError.invalidParameter("maxChargeCurrent_tenthA out of range (2.0..6.0 A)")
        }
        // 最大放电电流：30.0 - 60.0 A -> 300 - 600 (0.1A 单位)
        guard config.maxDischargeCurrent_tenthA >= 300 && config.maxDischargeCurrent_tenthA <= 600 else {
            throw ConfigError.invalidParameter("maxDischargeCurrent_tenthA out of range (30.0..60.0 A)")
        }
        // 最高放电温度：60 - 70 ℃
        guard config.maxDischargeTemperature >= 60 && config.maxDischargeTemperature <= 70 else {
            throw ConfigError.invalidParameter("maxDischargeTemperature out of range (60..70 ℃)")
        }
        // 最高充电温度：40 - 58 ℃
        guard config.maxChargeTemperature >= 40 && config.maxChargeTemperature <= 58 else {
            throw ConfigError.invalidParameter("maxChargeTemperature out of range (40..58 ℃)")
        }
    }

    // MARK: - 更新配置参数
    public func updateParameters(_ config: BatteryConfig) async throws {
        try validate(config)

        // 写入 bluetoothLocked 需要读-改-写（BMSWriteService 提供了 helper）
        try await writeService.writeParameters(bluetoothLocked: config.bluetoothLocked,
                                              minDischargeVoltage_tenthV: config.minDischargeVoltage_tenthV,
                                              maxChargeCurrent_tenthA: config.maxChargeCurrent_tenthA,
                                              maxDischargeCurrent_tenthA: config.maxDischargeCurrent_tenthA,
                                              maxDischargeTemperature: config.maxDischargeTemperature,
                                              maxChargeTemperature: config.maxChargeTemperature)

        // 更新本地缓存并发布
        currentConfig = config
        configPublisher.send(config)
    }

    // MARK: - 蓝牙锁管理（0x001C）
    public func readBluetoothLock() async throws -> Bool {
        let reg = try await readService.readRegister(address: 0x001C)
        return (UInt8(reg & 0x00FF) & 0x01) != 0
    }

    public func setBluetoothLock(_ locked: Bool) async throws {
        // 使用 writeParameters 以保证读-改-写行为一致
        var cfg = try await readAllParameters()
        cfg.bluetoothLocked = locked
        try await updateParameters(cfg)
    }
}
