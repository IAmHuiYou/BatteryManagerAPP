//
//  BatteryManager.swift
//  BatteryManager
//
//  包含 BatteryManagerSDK 类
//

import Foundation
import CoreBluetooth
import Combine

/// 电池管理 SDK，用于与 BMS (Battery Management System) 设备进行蓝牙通信
/// 
/// 该类提供以下功能：
/// - 扫描和连接 BMS 设备
/// - 读取电池数据（电压、电流、温度等）
/// - 写入配置参数（充电电流、放电电压等）
/// - 监控电池状态
/// 
/// 使用示例：
/// ```
/// let batteryManager = BatteryManagerSDK()
/// 
/// // 扫描设备
/// batteryManager.scanForDevices(timeout: 10.0) { devices in
///     // 连接到第一个发现的设备
///     if let device = devices.first {
///         batteryManager.connect(device)
///     }
/// }
/// 
/// // 读取电池数据
/// Task {
///     do {
///         let pack = try await batteryManager.readService?.readBatteryPackInfo()
///         print("电池电压: \(pack?.totalVoltageV ?? 0) V")
///     } catch {
///         print("读取错误: \(error)")
///     }
/// }
/// ```
public final class BatteryManagerSDK {

    /// 全局共享实例
    public static let shared = BatteryManagerSDK()
    
    /// 蓝牙管理器，负责底层蓝牙通信
    public let bluetoothManager: BluetoothManager
    
    /// 数据处理器，处理蓝牙数据传输
    public private(set) var dataHandler: BluetoothDataHandler?
    
    /// 读服务，用于从 BMS 读取数据
    public private(set) var readService: BMSReadService?
    
    /// 写服务，用于向 BMS 写入配置
    public private(set) var writeService: BMSWriteService?
    
    /// 监控服务，持续监控电池状态
    public private(set) var monitorService: BatteryMonitorService?
    
    /// 配置服务，处理电池配置
    public private(set) var configService: BatteryConfigService?

    /// 发现设备发布者，发布新发现的蓝牙设备
    public let discoveredDevicePublisher: AnyPublisher<BluetoothDevice, Never>
    
    /// 连接状态发布者，发布设备连接状态变化
    public let connectionPublisher: AnyPublisher<(BluetoothDevice, Bool), Never>
    
    /// 数据接收发布者，发布从蓝牙设备接收到的数据
    public let dataReceivedPublisher: PassthroughSubject<(CBPeripheral, CBCharacteristic, Data), Never>

    private var cancellables = Set<AnyCancellable>()

    /// 初始化电池管理 SDK
    /// 
    /// - Note: 初始化后会自动设置蓝牙管理器的回调，以创建相应的服务
    public init() {
        self.bluetoothManager = BluetoothManager()
        self.discoveredDevicePublisher = bluetoothManager.deviceDiscoveredPublisher.eraseToAnyPublisher()
        self.connectionPublisher = bluetoothManager.connectionPublisher.eraseToAnyPublisher()
        self.dataReceivedPublisher = bluetoothManager.dataReceivedPublisher

        // ✅ 关键：使用 weak self
        bluetoothManager.characteristicsReadyPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] peripheral in
                guard let self = self else { return }
                guard let device = self.bluetoothManager.discoveredDevices.first(where: { $0.peripheral == peripheral }) else { 
                    return 
                }
                self.tryCreateServices(device: device)
            }
            .store(in: &cancellables)
        
        // 监听断开连接，清理服务
        bluetoothManager.connectionPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] (device, connected) in
                guard let self = self else { return }
                if !connected {
                    print("🔌 设备断开，清理服务")
                    self.cleanupServices()
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - 私有方法

    /// 清理所有服务，释放资源
    private func cleanupServices() {
        print("🧹 开始清理服务...")
        self.monitorService?.stopMonitoring()
        self.monitorService = nil
        self.configService = nil
        self.readService = nil
        self.writeService = nil
        self.dataHandler = nil  // ✅ 最后释放 dataHandler
        print("✅ 服务清理完成")
    }

    /// 尝试为指定设备创建服务
    /// 
    /// - Parameter device: 要创建服务的蓝牙设备
    private func tryCreateServices(device: BluetoothDevice) {
        let peripheral = device.peripheral
        
        // ✅ 先清理旧服务
        if readService != nil || writeService != nil {
            print("⚠️ 检测到旧服务，先清理")
            cleanupServices()
        }

        guard
            let readChar = bluetoothManager.readCharacteristic(for: peripheral),
            let writeChar = bluetoothManager.writeCharacteristic(for: peripheral)
        else {
            print("⚠️ 特征未就绪，无法创建服务")
            return
        }

        print("🔧 开始创建服务...")
        print("🔧 将要使用的特征:")
        print("   - 读特征: \(readChar.uuid)")
        print("   - 写特征: \(writeChar.uuid)")
        
        let handler = BluetoothDataHandler(
            manager: bluetoothManager,
            peripheral: peripheral,
            readCharacteristic: readChar,
            writeCharacteristic: writeChar
        )

        self.dataHandler = handler
        
        self.readService = BMSReadService(
            manager: bluetoothManager,
            peripheral: peripheral,
            readCharacteristic: readChar,
            writeCharacteristic: writeChar,
            dataHandler: handler
        )
        
        self.writeService = BMSWriteService(
            manager: bluetoothManager,
            peripheral: peripheral,
            readCharacteristic: readChar,
            writeCharacteristic: writeChar,
            dataHandler: handler
        )

        self.monitorService = BatteryMonitorService(
            manager: bluetoothManager,
            device: device,
            readService: self.readService!,
            writeService: self.writeService!,
            pollInterval: 5.0
        )

        self.configService = BatteryConfigService(
            readService: self.readService!,
            writeService: self.writeService!
        )
        
        print("✅ 服务创建完成")
    }

  

    // MARK: - Scanning & Connection

    /// 扫描附近的 BMS 设备
    /// 
    /// - Parameters:
    ///   - timeout: 扫描超时时间（秒），默认为 8 秒
    ///   - completion: 扫描完成后的回调，返回发现的设备列表
    /// - Returns: 扫描操作的唯一标识符，可用于取消扫描
    /// 
    /// - Example:
    /// ```
    /// let scanId = batteryManager.scanForDevices(timeout: 10.0) { devices in
    ///     print("发现 \(devices.count) 个设备")
    ///     for device in devices {
    ///         print("- \(device.name ?? "Unknown"): \(device.rssi ?? 0) dBm")
    ///     }
    /// }
    /// ```
    @discardableResult
    public func scanForDevices(timeout: TimeInterval = 8.0, completion: @escaping ([BluetoothDevice]) -> Void) -> UUID? {
        return bluetoothManager.scanForBMSDevices(timeout: timeout, serviceUUIDs: nil, allowDuplicates: false, completion: completion)
    }

    /// 取消正在进行的扫描
    /// 
    /// - Parameter id: 要取消的扫描操作的标识符
    public func cancelScan(_ id: UUID) { bluetoothManager.cancelScan(id) }
    
    /// 连接到指定的蓝牙设备
    /// 
    /// - Parameter device: 要连接的蓝牙设备
    public func connect(_ device: BluetoothDevice) { bluetoothManager.connect(device) }
    
    /// 断开与指定设备的连接
    /// 
    /// - Parameter device: 要断开连接的蓝牙设备
    public func disconnect(_ device: BluetoothDevice) { bluetoothManager.disconnect(device) }

    /// 获取已发现的设备列表
    public var discoveredDevices: [BluetoothDevice] { bluetoothManager.discoveredDevices }

    deinit { cancellables.forEach { $0.cancel() } }
}