import Foundation
import CoreBluetooth
import Combine

/// 蓝牙管理器（封装 CoreBluetooth 功能）
/// - 支持：扫描、连接、断开、状态监听
/// - 通知方式：Combine 发布与委托回调（可选）
public protocol BluetoothManagerDelegate: AnyObject {
    /// 蓝牙状态变化回调
    func bluetoothManager(_ manager: BluetoothManager, didUpdateState state: CBManagerState)
    /// 发现设备回调
    func bluetoothManager(_ manager: BluetoothManager, didDiscover device: BluetoothDevice)
    /// 设备已连接回调
    func bluetoothManager(_ manager: BluetoothManager, didConnect device: BluetoothDevice)
    /// 设备断开回调（包含可能的错误）
    func bluetoothManager(_ manager: BluetoothManager, didDisconnect device: BluetoothDevice, error: Error?)
}

/// 设备信息包装
/// 
/// 该结构体封装了蓝牙设备的相关信息，包括：
/// - 设备唯一标识符
/// - CoreBluetooth 外设对象
/// - 设备名称和信号强度
/// - 可选的序列号信息
/// 
/// ## 使用示例
/// ```swift
/// // 创建设备实例
/// let device = BluetoothDevice(
///     peripheral: cbPeripheral,
///     name: "MyBMS",
///     rssi: -65,
///     sn: "ABC123456789"
/// )
/// 
/// // 访问设备信息
/// print("设备名称: \(device.name ?? "Unknown")")
/// print("信号强度: \(device.rssi ?? 0) dBm")
/// print("序列号: \(device.sn ?? "Not assigned")")
/// ```
public struct BluetoothDevice: Identifiable, Equatable {
    /// 设备唯一标识符，对应 CBPeripheral.identifier
    public let id: UUID
    
    /// CoreBluetooth 外设对象
    public let peripheral: CBPeripheral
    
    /// 设备名称（可能为 nil）
    public var name: String?
    
    /// 信号强度（RSSI），单位：dBm（可能为 nil）
    public var rssi: Int?
    
    /// 可选的序列号（SN），从广播或连接后读取到的 SN 填入
    public var sn: String?

    /// 初始化蓝牙设备包装对象
    /// 
    /// - Parameters:
    ///   - peripheral: CoreBluetooth 外设对象
    ///   - name: 设备名称
    ///   - rssi: 信号强度（RSSI）
    ///   - sn: 设备序列号（可选）
    public init(peripheral: CBPeripheral, name: String?, rssi: Int?, sn: String? = nil) {
        self.id = peripheral.identifier
        self.peripheral = peripheral
        self.name = name
        self.rssi = rssi
        self.sn = sn
    }

    /// 实现 Equatable 协议，基于设备 ID 进行比较
    public static func == (lhs: BluetoothDevice, rhs: BluetoothDevice) -> Bool {
        return lhs.id == rhs.id
    }
}

/// 蓝牙管理器实现
/// 
/// 该类封装了 CoreBluetooth 功能，提供以下能力：
/// - 扫描附近的蓝牙设备
/// - 连接和断开蓝牙设备
/// - 监听蓝牙状态变化
/// - 通过 Combine 框架发布事件
/// 
/// ## 使用示例
/// ```swift
/// // 初始化蓝牙管理器
/// let bluetoothManager = BluetoothManager()
/// 
/// // 监听蓝牙状态变化
/// bluetoothManager.statePublisher
///     .sink { state in
///         print("蓝牙状态: \(state)")
///     }
///     .store(in: &cancellables)
/// 
/// // 扫描设备
/// bluetoothManager.scanForBMSDevices(timeout: 10.0) { devices in
///     print("发现 \(devices.count) 个设备")
/// }
/// ```
public final class BluetoothManager: NSObject, ObservableObject {

    // MARK: - Published / Combine
    /// CoreBluetooth 状态发布
    @Published public private(set) var state: CBManagerState = .unknown
    
    /// 当前发现的设备列表（有序）
    @Published public private(set) var discoveredDevices: [BluetoothDevice] = []
    
    /// 当前已连接外设（若有）
    @Published public private(set) var connectedPeripheral: CBPeripheral?

    /// Combine 备用 publisher
    /// 设备发现发布者
    public let deviceDiscoveredPublisher = PassthroughSubject<BluetoothDevice, Never>()
    
    /// 蓝牙状态发布者
    public let statePublisher = PassthroughSubject<CBManagerState, Never>()
    
    /// 连接状态发布者
    public let connectionPublisher = PassthroughSubject<(BluetoothDevice, Bool), Never>() // Bool = connected
    
    /// 错误发布者
    public let errorsPublisher = PassthroughSubject<Error, Never>()

    // MARK: - Delegate
    /// 蓝牙管理器代理
    public weak var delegate: BluetoothManagerDelegate?

    // MARK: - CoreBluetooth
    private var central: CBCentralManager!
    private var centralQueue: DispatchQueue

    // 维护一个通过 identifier 索引的设备映射，便于快速查找与去重
    private var peripheralsMap: [UUID: BluetoothDevice] = [:]
    // 扫描操作集合：支持超时与可中止的扫描（每个操作独立收集匹配设备）
    private var scanOperations: [UUID: (found: [UUID: BluetoothDevice], completion: ([BluetoothDevice]) -> Void, timer: DispatchSourceTimer?)] = [:]
    private var notifiedPeripherals = Set<UUID>()
    // MARK: - Init
    /// 初始化蓝牙管理器
    /// 
    /// - Parameters:
    ///   - queueLabel: 用于 CoreBluetooth 回调的队列标签
    ///   - dispatchQueue: 用于 CoreBluetooth 回调的调度队列，如果为 nil 则会创建新的队列
    public init(queueLabel: String = "com.jbo.bluetooth", dispatchQueue: DispatchQueue? = nil) {
        centralQueue = dispatchQueue ?? DispatchQueue(label: queueLabel)
        super.init()
        // 在指定队列上初始化 CBCentralManager
        central = CBCentralManager(delegate: self, queue: centralQueue)
        
        // 订阅特征就绪事件以创建服务
     
    }

    // MARK: - BMS Protocol UUIDs & Characteristics
    /// BMS 服务 UUID
    private let bmsServiceUUID = CBUUID(string: "0000FFF0-0000-1000-8000-00805F9B34FB")
    
    /// 读特征 UUID
    private let readCharacteristicUUID = CBUUID(string: "0000FFF1-0000-1000-8000-00805F9B34FB")
    
    /// 写特征 UUID
    private let writeCharacteristicUUID = CBUUID(string: "0000FFF2-0000-1000-8000-00805F9B34FB")

    // 存储已发现的特征引用（按 peripheral identifier）
    private var readCharacteristics: [UUID: CBCharacteristic] = [:]
    private var writeCharacteristics: [UUID: CBCharacteristic] = [:]
    
    /// 特征就绪发布者，当读写特征都发现时发出通知
    let characteristicsReadyPublisher = PassthroughSubject<CBPeripheral, Never>()
    
    // 初始化时订阅特征就绪事件
    private var cancellables = Set<AnyCancellable>()

    // 自动重连与重试追踪
    private var reconnectAttempts: [UUID: Int] = [:]
    private var reconnectTimers: [UUID: DispatchSourceTimer] = [:]
    private let maxReconnectAttempts = 6

    // 无操作自动休眠定时器（5 分钟）按 peripheral
    private var inactivityTimers: [UUID: DispatchSourceTimer] = [:]
    private let inactivityTimeout: TimeInterval = 5 * 60 // 5 minutes

    // 特征数据发布器（上层可以订阅接收原始特征数据）
    public let dataReceivedPublisher = PassthroughSubject<(CBPeripheral, CBCharacteristic, Data), Never>()

    // MARK: - Services
#if DEBUG
    // 在调试模式下公开服务以供测试
    var readService: BMSReadService?  // internal access
    var writeService: BMSWriteService?
    var monitorService: BatteryMonitorService?
    var configService: BatteryConfigService?
#else
    private var readService: BMSReadService?
    private var writeService: BMSWriteService?
    private var monitorService: BatteryMonitorService?
    private var configService: BatteryConfigService?
#endif
    private var dataHandler: BluetoothDataHandler?

    private func tryCreateServices(device: BluetoothDevice) {
        guard let peripheral = device.peripheral as CBPeripheral? else { return }

        // 已创建就不重复创建
        if readService != nil && writeService != nil {
            return
        }

        // 确保在主线程中访问UI和共享状态
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            guard
                let readChar = self.readCharacteristic(for: peripheral),
                let writeChar = self.writeCharacteristic(for: peripheral)
            else {
                print("⚠️ 特征未就绪，无法创建服务")
                return
            }

            let handler = BluetoothDataHandler(
                manager: self,
                peripheral: peripheral,
                readCharacteristic: readChar,
                writeCharacteristic: writeChar
            )

            self.dataHandler = handler
            self.readService = BMSReadService(
                manager: self,
                peripheral: peripheral,
                readCharacteristic: readChar,
                writeCharacteristic: writeChar,
                dataHandler: handler
            )
            self.writeService = BMSWriteService(
                manager: self,
                peripheral: peripheral,
                readCharacteristic: readChar,
                writeCharacteristic: writeChar,
                dataHandler: handler
            )

            self.monitorService = BatteryMonitorService(
                manager: self,
                device: device,
                readService: self.readService!,
                writeService: self.writeService!,
                pollInterval: 5.0
            )

            self.configService = BatteryConfigService(
                readService: self.readService!,
                writeService: self.writeService!
            )
        }
    }
    
    // MARK: - Characteristic Accessors
    /// 获取指定外设的读特征
    /// 
    /// - Parameter peripheral: 目标外设
    /// - Returns: 读特征，如果未发现则返回 nil
    public func readCharacteristic(for peripheral: CBPeripheral) -> CBCharacteristic? {
        return readCharacteristics[peripheral.identifier]
    }
    
    /// 获取指定外设的写特征
    /// 
    /// - Parameter peripheral: 目标外设
    /// - Returns: 写特征，如果未发现则返回 nil
    public func writeCharacteristic(for peripheral: CBPeripheral) -> CBCharacteristic? {
        return writeCharacteristics[peripheral.identifier]
    }

    // MARK: - 扫描 / 连接 / 断开

    /// 开始扫描（可传入服务 UUID 列表或为 nil 扫描所有）
    /// 
    /// - Parameters:
    ///   - serviceUUIDs: 要扫描的服务 UUID 数组，如果为 nil 则扫描所有设备
    ///   - allowDuplicates: 是否允许重复发现同一设备
    public func startScan(for serviceUUIDs: [CBUUID]? = nil, allowDuplicates: Bool = false) {
        guard central.state == .poweredOn else { return }
        let options: [String: Any] = [CBCentralManagerScanOptionAllowDuplicatesKey: allowDuplicates]
        central.scanForPeripherals(withServices: serviceUUIDs, options: options)
    }

    /// 扫描 BMS 设备
    /// 
    /// - Parameters:
    ///   - timeout: 扫描超时时间（秒）
    ///   - serviceUUIDs: 要扫描的服务 UUID 数组，如果为 nil 则扫描所有设备
    ///   - allowDuplicates: 是否允许重复发现同一设备
    ///   - completion: 扫描完成时的回调，参数为发现的设备列表
    /// - Returns: 扫描操作的唯一标识符，可用于取消扫描
    @discardableResult
    public func scanForBMSDevices(
        timeout: TimeInterval,
        serviceUUIDs: [CBUUID]?,
        allowDuplicates: Bool = false,
        completion: @escaping ([BluetoothDevice]) -> Void
    ) -> UUID? {
        guard central.state == .poweredOn else {
            DispatchQueue.main.async { completion([]) }
            return nil
        }

        let id = UUID()
        let options: [String: Any] = [CBCentralManagerScanOptionAllowDuplicatesKey: allowDuplicates]
        central.scanForPeripherals(withServices: serviceUUIDs, options: options)

        // 创建超时计时器，可在 cancelScan 中取消
        let timer = DispatchSource.makeTimerSource(queue: centralQueue)
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.central.stopScan()
            guard let entry = self.scanOperations[id] else { return }
            entry.timer?.cancel()
            self.scanOperations.removeValue(forKey: id)
            let devices = Array(entry.found.values)
            DispatchQueue.main.async { entry.completion(devices) }
        }
        scanOperations[id] = (found: [:], completion: completion, timer: timer)
        timer.resume()
        return id
    }

    /// 取消指定的扫描操作
    /// 
    /// - Parameter scanId: 要取消的扫描操作的标识符
    public func cancelScan(_ id: UUID) {
        guard let entry = scanOperations[id] else { return }
        entry.timer?.cancel()
        central.stopScan()
        scanOperations.removeValue(forKey: id)
        let devices = Array(entry.found.values)
        DispatchQueue.main.async { entry.completion(devices) }
    }

    /// 停止扫描
    public func stopScan() {
        central.stopScan()
    }

    /// 连接到指定的蓝牙设备
    /// 
    /// - Parameter device: 要连接的蓝牙设备
    public func connect(_ device: BluetoothDevice) {
        device.peripheral.delegate = self  // 先设置delegate
        central.connect(device.peripheral, options: nil)
    }

    /// 断开与指定蓝牙设备的连接
    /// 
    /// - Parameter device: 要断开连接的蓝牙设备
    public func disconnect(_ device: BluetoothDevice) {
        central.cancelPeripheralConnection(device.peripheral)
    }

    /// 根据 identifier 查找并连接
    /// 
    /// - Parameter identifier: 要连接的设备的唯一标识符
    public func connect(by identifier: UUID) {
        if let device = peripheralsMap[identifier] {
            connect(device)
        }
    }

    // MARK: - 辅助方法
    private func publishDiscovered(_ peripheral: CBPeripheral, name: String?, rssi: Int?, sn: String? = nil) {
        let device = BluetoothDevice(peripheral: peripheral, name: name, rssi: rssi, sn: sn)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.peripheralsMap[device.id] = device
            // 更新设备数组（若已存在则替换）
            if let idx = self.discoveredDevices.firstIndex(where: { $0.id == device.id }) {
                self.discoveredDevices[idx] = device
            } else {
                self.discoveredDevices.append(device)
            }
            self.deviceDiscoveredPublisher.send(device)
            self.delegate?.bluetoothManager(self, didDiscover: device)
        }
    }

    private func publishState(_ state: CBManagerState) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.state = state
            self.statePublisher.send(state)
            self.delegate?.bluetoothManager(self, didUpdateState: state)
        }
    }

    private func publishConnect(_ peripheral: CBPeripheral, connected: Bool, error: Error?) {
        let device = BluetoothDevice(peripheral: peripheral, name: peripheral.name, rssi: nil)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if connected {
                self.connectedPeripheral = peripheral
                self.connectionPublisher.send((device, true))
                self.delegate?.bluetoothManager(self, didConnect: device)
            } else {
                if self.connectedPeripheral?.identifier == peripheral.identifier {
                    self.connectedPeripheral = nil
                }
                self.connectionPublisher.send((device, false))
                self.delegate?.bluetoothManager(self, didDisconnect: device, error: error)
            }
        }
    }

    // MARK: - Inactivity timer helpers
    private func startInactivityTimer(for peripheral: CBPeripheral) {
        cancelInactivityTimer(for: peripheral)
        let timer = DispatchSource.makeTimerSource(queue: centralQueue)
        timer.schedule(deadline: .now() + inactivityTimeout)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            // 超时无操作，断开连接并清理
            self.central.cancelPeripheralConnection(peripheral)
            self.cancelInactivityTimer(for: peripheral)
        }
        inactivityTimers[peripheral.identifier] = timer
        timer.resume()
    }

    private func resetInactivityTimer(for peripheral: CBPeripheral) {
        // 重新启动计时器
        cancelInactivityTimer(for: peripheral)
        startInactivityTimer(for: peripheral)
    }

    private func cancelInactivityTimer(for peripheral: CBPeripheral) {
        if let t = inactivityTimers[peripheral.identifier] {
            t.cancel()
            inactivityTimers.removeValue(forKey: peripheral.identifier)
        }
    }

    // MARK: - Reconnect helpers
    private func scheduleReconnect(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        var attempts = reconnectAttempts[id] ?? 0
        guard attempts < maxReconnectAttempts else { return }
        attempts += 1
        reconnectAttempts[id] = attempts

        // 指数退避（秒），上限 60s
        let delay = min(pow(2.0, Double(attempts)), 60.0)
        let timer = DispatchSource.makeTimerSource(queue: centralQueue)
        timer.schedule(deadline: .now() + delay)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            timer.cancel()
            self.reconnectTimers.removeValue(forKey: id)
            // 再次尝试连接（若 peripheral 对象无效，使用 retrievePeripherals 重新获取）
            if let known = self.peripheralsMap[id]?.peripheral {
                self.central.connect(known, options: nil)
            } else {
                // 尝试从中央恢复外设引用
                let peripherals = self.central.retrievePeripherals(withIdentifiers: [id])
                if let p = peripherals.first {
                    self.central.connect(p, options: nil)
                }
            }
        }
        reconnectTimers[id] = timer
        timer.resume()
    }

    // MARK: - Write helper
    /// 写入数据到已发现的写特征
    /// 
    /// - Parameters:
    ///   - peripheral: 目标外设
    ///   - data: 要写入的数据
    ///   - withResponse: 是否要求响应
    public func write(_ peripheral: CBPeripheral, data: Data, withResponse: Bool = true) {
    print("📤 [write] 准备发送数据: \(data.hexString)")
    print("   目标设备: \(peripheral.name ?? "unknown")")
    
    guard let w = writeCharacteristics[peripheral.identifier] else {
        print("❌ [write] 写特征不存在! peripheral: \(peripheral.identifier)")
        return
    }
    
    print("   使用写特征: \(w.uuid)")
    print("   特征属性: \(w.properties)")
    
    // ✅ 自动检测并选择正确的写入类型
    var actualType: CBCharacteristicWriteType
    
    if withResponse && w.properties.contains(.write) {
        // 用户要求响应,且特征支持
        actualType = .withResponse
        print("   写入类型: withResponse ✅")
    } else if w.properties.contains(.writeWithoutResponse) {
        // 降级到无响应写入
        actualType = .withoutResponse
        print("   写入类型: withoutResponse ✅")
        if withResponse {
            print("   ℹ️ 特征不支持带响应写入,自动降级为无响应写入")
        }
    } else if w.properties.contains(.write) {
        // 只支持带响应写入
        actualType = .withResponse
        print("   写入类型: withResponse ✅ (强制)")
    } else {
        print("❌ [write] 错误: 特征不支持任何写入类型!")
        return
    }
    
    peripheral.writeValue(data, for: w, type: actualType)
     print("📮 [write] writeValue 已调用 [\(String(format: "%.3f", Date().timeIntervalSince1970))]")
    
    resetInactivityTimer(for: peripheral)
}

   
}

// MARK: - CBCentralManagerDelegate
extension BluetoothManager: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        publishState(central.state)
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        // 广播中的本地名称可能存放在 advertisementData[CBAdvertisementDataLocalNameKey]
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name
        // 尝试从 Manufacturer Data 或 Service Data 中解析压缩 SN（协议示例中为字节数组）
        var parsedSN: String? = nil
        var parsedNameFromData: String? = nil
        if let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
            let bytes = [UInt8](mfg)
            let info = BatteryBroadcastInfo.parse(from: bytes)
            parsedSN = info.compressedSN ?? info.fullSN
            parsedNameFromData = info.bluetoothName
        } else if let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data], let first = serviceData.first {
            let bytes = [UInt8](first.value)
            let info = BatteryBroadcastInfo.parse(from: bytes)
            parsedSN = info.compressedSN ?? info.fullSN
            parsedNameFromData = info.bluetoothName
        }

        // 设备名优先取广播字段解析到的名称，其次使用 advertisementData 中的本地名称或 peripheral.name
        let candidateName = parsedNameFromData ?? name

        // 只收集以 "JBo" 开头的设备（兼容 "JBo_"）
        let isBMSDevice = candidateName?.hasPrefix("JBo") ?? false
        if isBMSDevice {
            // 仅当匹配时发布设备并把设备加入到所有活跃的扫描操作集合中
            publishDiscovered(peripheral, name: candidateName, rssi: RSSI.intValue, sn: parsedSN)

            let deviceId = peripheral.identifier
            // 把设备加入到每个扫描操作的结果集合
            for (opId, var entry) in scanOperations {
                entry.found[deviceId] = peripheralsMap[deviceId]
                scanOperations[opId] = entry
            }
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        // peripheral.delegate = self  // 已在connect方法中设置
        publishConnect(peripheral, connected: true, error: nil)
        // 发现指定 BMS 服务并查询特征
        print("🔎 开始发现服务...")
        //peripheral.discoverServices([bmsServiceUUID])  // 先尝试发现指定服务
        peripheral.discoverServices(nil) 
        // 连接成功：清理重连状态并启动 inactivity 计时器
        reconnectAttempts[peripheral.identifier] = 0
        if let t = reconnectTimers[peripheral.identifier] {
            t.cancel()
            reconnectTimers.removeValue(forKey: peripheral.identifier)
        }
        startInactivityTimer(for: peripheral)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        publishConnect(peripheral, connected: false, error: error)
        if let e = error { errorsPublisher.send(e) }
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        publishConnect(peripheral, connected: false, error: error)
        if let e = error { errorsPublisher.send(e) }

        // ✅ 清除通知标记
    notifiedPeripherals.remove(peripheral.identifier)
    
    // ✅ 清除特征引用
    readCharacteristics.removeValue(forKey: peripheral.identifier)
    writeCharacteristics.removeValue(forKey: peripheral.identifier)

        // 取消 inactivity 计时器
        cancelInactivityTimer(for: peripheral)

        // 若为异常断开（含 error）则尝试自动重连（参照 1.4 节异常流程③）
        if error != nil {
            scheduleReconnect(peripheral)
        }
    }
}

// MARK: - CBPeripheralDelegate
extension BluetoothManager: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        print("🔍 didDiscoverServices 被调用 - 外设: \(peripheral.name ?? "unknown")")
        if let e = error { 
            print("❌ 发现服务出错: \(e)")
            errorsPublisher.send(e); return 
        }

        print("📋 发现的服务数量: \(peripheral.services?.count ?? 0)")
        peripheral.services?.forEach { service in
            print("  - 服务UUID: \(service.uuid)")
        }
        
        guard let services = peripheral.services else { return }
        for s in services {
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    // 在 BluetoothManager.swift 的 CBPeripheralDelegate 扩展中
    // 修复：保持在 centralQueue 上执行，避免线程切换导致的崩溃
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        print("🔍 didDiscoverCharacteristics 被调用 - 服务: \(service.uuid)")
        if let e = error { 
            print("❌ 发现特征出错: \(e)")
            errorsPublisher.send(e)
            return 
        }

        print("📋 发现的特征数量: \(service.characteristics?.count ?? 0)")
        guard let characteristics = service.characteristics else { return }
        
        for c in characteristics {
            print("  - 特征UUID: \(c.uuid), 属性: \(c.properties)")
            
            if c.uuid == readCharacteristicUUID {
                readCharacteristics[peripheral.identifier] = c
                peripheral.setNotifyValue(true, for: c)
                print("✅ 读特征已发现并启用通知")
            } else if c.uuid == writeCharacteristicUUID {
                writeCharacteristics[peripheral.identifier] = c
                print("✅ 写特征已发现")
            }
        }
        
        // ✅ 检查是否都已就绪
        let hasRead = readCharacteristics[peripheral.identifier] != nil
        let hasWrite = writeCharacteristics[peripheral.identifier] != nil
        
        if hasRead && hasWrite {
            // ✅ 使用内存 Set 而不是 UserDefaults
            if !notifiedPeripherals.contains(peripheral.identifier) {
                print("✅ 读写特征都已就绪(首次)，通知上层创建服务")
                notifiedPeripherals.insert(peripheral.identifier)
                
                DispatchQueue.main.async { [weak self] in
                    self?.characteristicsReadyPublisher.send(peripheral)
                }
            } else {
                print("ℹ️ 特征已就绪但已通知过,跳过")
            }
        } else {
            print("⏳ 等待更多特征... (读:\(hasRead), 写:\(hasWrite))")
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
    if let error = error {
        print("❌ [didUpdateValue] 错误: \(error)")
        return
    }
    
    guard let data = characteristic.value else {
        print("⚠️ [didUpdateValue] 特征值为空")
        return
    }
    
    let timestamp = Date().timeIntervalSince1970
    print("📡 [didUpdateValue] [\(String(format: "%.3f", timestamp))]")
    print("   收到数据: \(data.hexString)")
    print("   来源特征: \(characteristic.uuid)")
    print("   数据长度: \(data.count) bytes")
    print("   通知状态: \(characteristic.isNotifying ? "已启用" : "未启用")")
    
    // ✅ 分析数据内容
    if data.count >= 3 {
        let byte0 = data[0]
        let byte1 = data[1]
        let byte2 = data[2]
        
        print("   数据分析:")
        print("     [0]: 0x\(String(format: "%02X", byte0)) (期望 0x9A)")
        print("     [1]: 0x\(String(format: "%02X", byte1)) (可能是流水号高位或命令码)")
        print("     [2]: 0x\(String(format: "%02X", byte2)) (可能是流水号低位或状态码)")
        
        // 检查是否像一个有效的BMS响应
        if byte1 == 0x03 && byte2 == 0x59 {
            print("   ⚠️ 看起来像是缺少起始字节的读成功响应!")
        } else if byte0 == 0x9A {
            print("   ✅ 起始字节正确")
        } else {
            print("   ❓ 数据格式未知,可能不是BMS协议响应")
        }
    }
    
    // 发送到 dataReceivedPublisher
    dataReceivedPublisher.send((peripheral, characteristic, data))
}
    
    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error {
            print("❌ [didUpdateNotificationState] 特征 \(characteristic.uuid) 通知启用失败: \(error)")
            return
        }
        
        print("🔔 [didUpdateNotificationState] 特征 \(characteristic.uuid) 通知状态: \(characteristic.isNotifying ? "已启用✅" : "未启用❌")")
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error {
            print("❌ [didWriteValue] 写入失败: \(error)")
            return
        }
        print("✅ [didWriteValue] 数据已写入特征: \(characteristic.uuid)")
    }
}