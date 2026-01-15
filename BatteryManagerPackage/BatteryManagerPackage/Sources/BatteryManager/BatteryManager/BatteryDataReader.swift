import Foundation
import Combine
import CoreBluetooth
// @testable import BatteryManager  // 删除：文件属于 BatteryManager 模块，不需要导入

/// 电池数据读取器
/// 用于读取温度、电压等电池相关数据
public class BatteryDataReader: @unchecked Sendable {  // 使用 @unchecked Sendable 修复 Swift 6 并发模型警告
    
    private let sdk: BatteryManagerSDK
    private var cancellables: Set<AnyCancellable> = []
    
    public init() {
        self.sdk = BatteryManagerSDK()
    }
    
    /// 扫描并连接到BMS设备
    public func scanAndConnect(to deviceNamePrefix: String = "JBo", timeout: TimeInterval = 10.0) async throws -> BluetoothDevice? {
        // 检查蓝牙是否就绪
        if sdk.bluetoothManager.state != .poweredOn {
            print("蓝牙未就绪，当前状态: \(sdk.bluetoothManager.state)")
            return nil
        }
        
        // 使用async/await友好的方式来处理设备发现
        return try await withThrowingTimeout(timeout: timeout + 2.0) { completionCallback in
            let scanId = self.sdk.scanForDevices(timeout: timeout) { devices in
                for device in devices {
                    print("扫描到设备: \(device.name ?? "N/A"), RSSI: \(device.rssi ?? 0), ID: \(device.id)")
                    
                    if device.name?.hasPrefix(deviceNamePrefix) ?? false {
                        // 找到目标设备，取消扫描并返回
                        if let id = scanId {
                            self.sdk.cancelScan(id)
                        }
                        completionCallback(.success(device))
                        return
                    }
                }
            }
            
            // 如果超时，取消扫描
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                if let id = scanId {
                    self.sdk.cancelScan(id)
                }
                completionCallback(.failure(CancellationError()))
            }
        }
    }
    
    /// 读取电池的温度、电压等数据
    public func readBatteryData() async throws -> BatteryPackData {
        guard let readService = sdk.readService else {
            throw NSError(domain: "BatteryManager", code: -1, 
                          userInfo: [NSLocalizedDescriptionKey: "读取服务未就绪"])
        }
        
        print("开始读取电池数据...")
        let pack = try await readService.readBatteryPackInfo()
        
        // 输出读取的数据
        print("=== 电池数据读取结果 ===")
        print("软件版本: \(pack.softwareVersion?.description ?? "N/A")")  // 修复：使用 .description 属性
        print("BMS状态: \(pack.bmsStatus)")
        print("温度: \(pack.temperature ?? -999)°C")
        print("SOC (电量): \(pack.stateOfCharge)%")
        print("充电电流: \(pack.chargeCurrent_tenthA / 10)A")
        print("放电电流: \(pack.dischargeCurrent_tenthA / 10)A")
        
        // 电芯电压
        print("电芯电压:")
        for (index, voltage) in pack.cellVoltages.enumerated() {
            let voltageInV = DataConverter.voltageV(from: voltage)
            print("  电芯\(index + 1): \(voltageInV)V (\(voltage) * 0.01V)")
        }
        
        print("循环次数: \(pack.cycleCount)")
        print("过载次数: \(pack.overloadCount)")
        print("深度过放次数: \(pack.deepDischargeCount)")
        print("电芯容量: \(pack.cellCapacity_mAh)mAh")
        
        // 温度柱信息
        print("温度柱分布:")
        let tempRanges = [
            "15-34°C", "35-54°C", "55-74°C", 
            "75-84°C", "85-94°C", "≥95°C"
        ]
        for (index, count) in pack.temperatureBars.enumerated() {
            print("  \(tempRanges[index]): \(count)")
        }
        
        if let mac = pack.macAddress {
            print("MAC地址: \(mac)")
        }
        
        return pack
    }
    
    /// 专门读取温度数据
    public func readTemperature() async throws -> Int? {
        guard let readService = sdk.readService else {
            throw NSError(domain: "BatteryManager", code: -1, 
                          userInfo: [NSLocalizedDescriptionKey: "读取服务未就绪"])
        }
        
        // 读取单个温度寄存器 (地址 0x0004)
        let temperatureRegister = try await readService.readRegister(address: 0x0004)
        let temperature = DataConverter.temperature(from: temperatureRegister)
        
        print("当前温度: \(temperature)°C")  // 修复：temperature 是 Int 类型，不是可选类型
        return temperature
    }
    
    /// 专门读取所有电芯电压
    public func readCellVoltages() async throws -> [Double] {
        guard let readService = sdk.readService else {
            throw NSError(domain: "BatteryManager", code: -1, 
                          userInfo: [NSLocalizedDescriptionKey: "读取服务未就绪"])
        }
        
        // 电芯电压寄存器范围是 0x0008 到 0x000C (B1-B5)
        var voltages: [Double] = []
        
        for i in 0...4 {
            let address = UInt16(0x0008 + i)  // 0x0008, 0x0009, 0x000A, 0x000B, 0x000C
            let rawVoltage = try await readService.readRegister(address: address)
            let voltageInV = DataConverter.voltageV(from: rawVoltage)
            voltages.append(voltageInV)
            
            print("电芯\(i+1)电压: \(voltageInV)V (原始值: \(rawVoltage))")
        }
        
        return voltages
    }
    
    /// 读取BMS状态
    public func readBMSStatus() async throws -> BMSStatus {
        guard let readService = sdk.readService else {
            throw NSError(domain: "BatteryManager", code: -1, 
                          userInfo: [NSLocalizedDescriptionKey: "读取服务未就绪"])
        }
        
        // 读取BMS状态寄存器 (地址 0x0001)
        let statusRegister = try await readService.readRegister(address: 0x0001)
        let status = DataConverter.bmsStatus(from: statusRegister)
        
        print("BMS状态: \(status)")
        if status.contains(.dischargeOverTemp) {
            print("- 检测到放电过温")
        }
        if status.contains(.deepOverDischarge) {
            print("- 检测到深度过放")
        }
        if status.contains(.lowVoltage) {
            print("- 检测到低电压")
        }
        if status.contains(.afeError) {
            print("- 检测到AFE错误")
        }
        if status.contains(.cellDamage) {
            print("- 检测到电芯损坏")
        }
        if status.contains(.dischargeOverload) {
            print("- 检测到放电过载")
        }
        if status.contains(.chargeComplete) {
            print("- 检测到充电完成")
        }
        
        return status
    }
    
    /// 断开连接
    public func disconnect(_ device: BluetoothDevice) {
        sdk.disconnect(device)
        print("已断开与设备的连接: \(device.name ?? "N/A")")
    }
}

// 辅助函数：带超时的异步操作
extension BatteryDataReader {
    private func withThrowingTimeout<T>(timeout: TimeInterval, operation: @escaping (@escaping (Result<T, Error>) -> Void) -> Void) async throws -> T {
        return try await withCheckedThrowingContinuation { continuation in
            var completed = false
            let lock = NSLock()
            
            // 设置超时
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                lock.lock()
                let wasCompleted = completed
                completed = true
                lock.unlock()
                
                if !wasCompleted {
                    continuation.resume(throwing: CancellationError())
                }
            }
            
            operation { result in
                lock.lock()
                let wasCompleted = completed
                completed = true
                lock.unlock()
                
                if !wasCompleted {
                    switch result {
                    case .success(let value):
                        continuation.resume(returning: value)
                    case .failure(let error):
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }
}

// 使用示例
public func exampleReadBatteryData() async throws {
    let reader = BatteryDataReader()
    
    // 扫描并连接到设备
    guard let device = try await reader.scanAndConnect() else {
        print("无法连接到设备")
        return
    }
    
    defer {
        reader.disconnect(device)
    }
    
    do {
        // 读取完整电池数据
        _ = try await reader.readBatteryData()
        
        print("\n--- 单独读取温度 ---")
        _ = try await reader.readTemperature()
        
        print("\n--- 单独读取电芯电压 ---")
        _ = try await reader.readCellVoltages()
        
        print("\n--- 读取BMS状态 ---")
        _ = try await reader.readBMSStatus()
        
    } catch {
        print("读取数据时发生错误: \(error)")
    }
}