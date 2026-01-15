import Foundation
import CoreBluetooth
import Combine

/// BMS 读取服务封装：负责构建读取命令（Protocol 层）、与蓝牙数据处理器交互并返回已解析的数据模型。
/// 
/// 该服务提供了多种读取方法，包括：
/// - 读取单个寄存器
/// - 读取连续寄存器范围
/// - 读取完整的电池包信息
/// - 读取电池包名称、型号和标识符
/// 
/// ## 使用示例
/// ```swift
/// // 读取完整电池包信息
/// let pack = try await readService.readBatteryPackInfo()
/// print("电池电压: \(pack.totalVoltageV)V")
/// 
/// // 读取单个寄存器
/// let registerValue = try await readService.readRegister(address: 0x0000)
/// 
/// // 读取电池包名称
/// let name = try await readService.readBatteryPackName()
/// ```
public final class BMSReadService {

     private weak var manager: BluetoothManager?
    private weak var peripheral: CBPeripheral?
    private var readCharacteristic: CBCharacteristic?
    private var writeCharacteristic: CBCharacteristic?
    private let dataHandler: BluetoothDataHandler

    // 顺序生成的流水号（线程安全通过串行队列）
    private var seqCounter: UInt16 = 0
    private let seqQueue = DispatchQueue(label: "com.jbo.bms.seq")

    // 订阅储存
    private var subs = Set<AnyCancellable>()

    /// 初始化读取服务
    /// 
    /// - Parameters:
    ///   - manager: 蓝牙管理器
    ///   - peripheral: 目标外设
    ///   - readCharacteristic: 读特征
    ///   - writeCharacteristic: 写特征
    ///   - dataHandler: 共享的数据处理器
    public init(manager: BluetoothManager, peripheral: CBPeripheral, readCharacteristic: CBCharacteristic, writeCharacteristic: CBCharacteristic, dataHandler: BluetoothDataHandler) {
        self.manager = manager
        self.peripheral = peripheral
        self.readCharacteristic = readCharacteristic
        self.writeCharacteristic = writeCharacteristic
        self.dataHandler = dataHandler
    }

    // 获取下一个流水号
    private func nextSequence() -> UInt16 {
        return seqQueue.sync {
            seqCounter = seqCounter &+ 1
            if seqCounter == 0 { seqCounter = 1 }
            return seqCounter
        }
    }

    // 将 AnyPublisher<Data, Error> 转为 async Data
    private func awaitPublisher(_ pub: AnyPublisher<Data, Error>) async throws -> Data {
        return try await withCheckedThrowingContinuation { cont in
            var cancellable: AnyCancellable?
             var hasResumed = false 
            cancellable = pub.sink(receiveCompletion: { completion in
                switch completion {
                case .finished:
                    break
                case .failure(let err):
                    cont.resume(throwing: err)
                } 
                cancellable?.cancel()
            }, receiveValue: { data in
                cont.resume(returning: data)
                cancellable?.cancel()
            })
        }
    }

    // 发送读取命令并解析应答
    private func sendReadCommand(sequence: UInt16, startAddress: UInt16, count: UInt8, timeout: TimeInterval = 0.5) async throws -> [UInt16] {
        let cmd = ReadCommand.readRegisters(sequence: sequence, startAddress: startAddress, count: count)
        let pub = dataHandler.enqueueCommand(data: cmd, expectedResponseLength: nil, timeout: timeout)
        let responseData = try await awaitPublisher(pub)
        let parsed = try ResponseParser.parse(responseData, expectedSequence: sequence)
        switch parsed {
        case .readSuccess(let rs):
            return rs.registers
        case .readFailure(let f):
            throw ResponseParser.ParseError.statusFailure(code: f.status, reasonHigh: f.reasonHigh, reasonLow: f.reasonLow)
        default:
            throw ResponseParser.ParseError.unknownCommand(0xFF)
        }
    }

    // MARK: - 公共读取方法（async/await）

    /// 读取单个寄存器
    /// 
    /// - Parameter address: 要读取的寄存器地址
    /// - Returns: 读取到的寄存器值
    /// - Throws: 如果读取失败则抛出错误
    public func readRegister(address: UInt16) async throws -> UInt16 {
        let seq = nextSequence()
        let regs = try await sendReadCommand(sequence: seq, startAddress: address, count: 1)
        guard let v = regs.first else { throw ResponseParser.ParseError.malformedData }
        return v
    }

    /// 读取连续寄存器范围（count <= 250）
    /// 
    /// - Parameters:
    ///   - startAddress: 起始寄存器地址
    ///   - count: 要读取的寄存器数量
    /// - Returns: 读取到的寄存器值数组
    /// - Throws: 如果读取失败则抛出错误
    public func readRegisters(startAddress: UInt16, count: Int) async throws -> [UInt16] {
        // 分块读取，避免一次请求过长
        var remaining = count
        var currentAddr = startAddress
        var out: [UInt16] = []
        let maxChunk = 30 // 每次最多读 30 个寄存器
        while remaining > 0 {
            let chunk = min(remaining, maxChunk)
            let seq = nextSequence()
            let regs = try await sendReadCommand(sequence: seq, startAddress: currentAddr, count: UInt8(chunk))
            out.append(contentsOf: regs)
            remaining -= chunk
            currentAddr = currentAddr &+ UInt16(chunk)
        }
        return out
    }

    /// 读取完整电池包信息（0x0000 - 0x002D）
    /// 
    /// - Returns: 解析后的 ``BatteryPackData`` 对象，包含所有电池包相关信息
    /// - Throws: 如果读取或解析失败则抛出错误
    /// 
    /// - Note: 该方法会读取电池包信息数组中的所有寄存器，并将它们解析为结构化的 ``BatteryPackData`` 对象
    public func readBatteryPackInfo() async throws -> BatteryPackData {
        let start = BMSRegister.BatteryPackInfo.start
        let count = BMSRegister.BatteryPackInfo.count
        let regs = try await readRegisters(startAddress: start, count: count)
        

        // 以 regs[0] 对应 0x0000
        func r(_ addr: Int) -> UInt16 {
            guard addr >= 0 && addr < regs.count else { return 0 }
            return regs[addr]
        }

        var pack = BatteryPackData(
            softwareVersion: nil,
            bmsStatus: BMSStatus(rawValue: 0),
            temperature: nil,
            stateOfCharge: 0,
            chargeCurrent_tenthA: 0,
            dischargeCurrent_tenthA: 0,
            cellVoltages: [],
            cycleCount: 0,
            overloadCount: 0,
            deepDischargeCount: 0,
            cellCapacity_mAh: 0,
            dischargeFuseStatus: 0,
            chargeFuseStatus: 0,
            temperatureBars: [],
            productionYearOffset: nil,
            productionMonth: nil,
            macAddress: nil,
            bluetoothLocked: nil,
            minDischargeVoltage_tenthV: nil,
            maxChargeCurrent_tenthA: nil,
            maxDischargeCurrent_tenthA: nil,
            maxDischargeTemperature: nil,
            maxChargeTemperature: nil,
            snHigh: nil,
            snLow: nil,
            currentEventRecords: nil,
            name: nil,
            model: nil,
            identifier: nil)

        // 软件版本 0x0000
        pack.softwareVersion = DataConverter.softwareVersion(from: r(0))
        // BMS 状态 0x0001
        pack.bmsStatus = DataConverter.bmsStatus(from: r(1))
        // 温度 0x0004
        pack.temperature = DataConverter.temperature(from: r(4))
        // SOC 0x0005
        pack.stateOfCharge = DataConverter.stateOfCharge(from: r(5))
        // 电流 0x0006 (charge) 0x0007 (discharge)
        pack.chargeCurrent_tenthA = Int16(bitPattern: r(6))
        pack.dischargeCurrent_tenthA = Int16(bitPattern: r(7))
        // 电芯电压 0x0008 - 0x000C
        var cellVs: [UInt16] = []
        for i in 0...4 {
            cellVs.append(r(8 + i))
        }
        pack.cellVoltages = cellVs
        // 计数类
        pack.cycleCount = r(13)
        pack.overloadCount = r(14)
        pack.deepDischargeCount = r(15)
        // 容量与保险
        pack.cellCapacity_mAh = DataConverter.capacitymAh(from: r(16))
        let fuse = DataConverter.fuseStatus(from: r(17))
        pack.dischargeFuseStatus = fuse.discharge
        pack.chargeFuseStatus = fuse.charge
        // 温度柱 0x0012 - 0x0017 -> indices 18..23
        var tbars: [UInt16] = []
        for i in 18...23 {
            tbars.append(r(i))
        }
        pack.temperatureBars = tbars
        // 生产与 MAC
        // 0x0018 low/high -> production info
        let prod = r(24)
        pack.productionYearOffset = UInt8(prod & 0x00FF)
        pack.productionMonth = UInt8((prod >> 8) & 0x00FF)
        // MAC 0x0019-0x001B indices 25..27
        let macRegs = [r(25), r(26), r(27)]
        pack.macAddress = DataConverter.macAddress(from: macRegs)
        // 参数设置示例
        pack.bluetoothLocked = (r(28) & 0x0001) != 0
        pack.minDischargeVoltage_tenthV = Int16(bitPattern: r(29))
        pack.maxChargeCurrent_tenthA = Int16(bitPattern: r(30))
        pack.maxDischargeCurrent_tenthA = Int16(bitPattern: r(31))
        pack.maxDischargeTemperature = Int16(bitPattern: r(32))
        pack.maxChargeTemperature = Int16(bitPattern: r(33))
        // SN 高低寄存器 0x0023 (35), 0x0024 (36)
        pack.snHigh = r(35)
        pack.snLow = r(36)
        // current event records 0x0025 - 0x002A indices 37..42
        var events: [UInt16] = []
        for i in 37...42 {
            events.append(r(i))
        }
        pack.currentEventRecords = events

        return pack
    }

    /// 读取电池包名称（0x002E - 0x005F）
    /// 
    /// - Returns: 读取到的电池包名称，如果读取失败或解析失败则返回 nil
    /// - Throws: 如果读取过程失败则抛出错误
    public func readBatteryPackName() async throws -> String? {
        let start = BMSRegister.BatteryPackName.start
        let count = BMSRegister.BatteryPackName.count
        let regs = try await readRegisters(startAddress: start, count: count)
        let str = DataConverter.string(from: regs)
        return str
    }

    /// 读取电池包型号（0x0060 - 0x009B）
    /// 
    /// - Returns: 读取到的电池包型号，如果读取失败或解析失败则返回 nil
    /// - Throws: 如果读取过程失败则抛出错误
    public func readBatteryPackModel() async throws -> String? {
        let start = BMSRegister.BatteryPackModel.start
        let count = BMSRegister.BatteryPackModel.count
        let regs = try await readRegisters(startAddress: start, count: count)
        return DataConverter.string(from: regs)
    }

    /// 读取电池包标识符（0x009C - 0x00D7）
    /// 
    /// - Returns: 读取到的电池包标识符，如果读取失败或解析失败则返回 nil
    /// - Throws: 如果读取过程失败则抛出错误
    public func readBatteryPackIdentifier() async throws -> String? {
        let start = BMSRegister.BatteryPackIdentifier.start
        let count = BMSRegister.BatteryPackIdentifier.count
        let regs = try await readRegisters(startAddress: start, count: count)
        return DataConverter.string(from: regs)
    }
}

// MARK: - BMS 写入服务
/// 封装写入操作：单寄存器写入、批量写入、配置参数写入与名称写入
/// 
/// 该服务提供了向 BMS 写入数据的功能，包括：
/// - 写入单个寄存器
/// - 写入多个寄存器
/// 
/// ## 使用示例
/// ```swift
/// // 写入单个寄存器
/// try await writeService.writeRegister(address: 0x001C, value: 0x0059)
/// 
/// // 写入多个寄存器
/// try await writeService.writeRegisters(startAddress: 0x002E, values: [0x1234, 0x5678])
/// ```
public final class BMSWriteService {

    /// 写入操作相关的错误类型
    public enum WriteError: Error {
        /// 无效参数错误
        case invalidParameter(String)
        
        /// 外设未就绪错误
        case peripheralNotReady
        
        /// 写入失败错误
        case writeFailed(ResponseParser.ParseError)
    }

    private weak var manager: BluetoothManager?
    private weak var peripheral: CBPeripheral?
    private var readCharacteristic: CBCharacteristic?
    private var writeCharacteristic: CBCharacteristic?
    private let dataHandler: BluetoothDataHandler

    private var seqCounter: UInt16 = 0
    private let seqQueue = DispatchQueue(label: "com.jbo.bms.write.seq")

    /// 初始化写入服务
    /// 
    /// - Parameters:
    ///   - manager: 蓝牙管理器
    ///   - peripheral: 目标外设
    ///   - readCharacteristic: 读特征
    ///   - writeCharacteristic: 写特征
    ///   - dataHandler: 共享的数据处理器
    public init(manager: BluetoothManager, peripheral: CBPeripheral, readCharacteristic: CBCharacteristic, writeCharacteristic: CBCharacteristic, dataHandler: BluetoothDataHandler) {
        self.manager = manager
        self.peripheral = peripheral
        self.readCharacteristic = readCharacteristic
        self.writeCharacteristic = writeCharacteristic
        self.dataHandler = dataHandler
    }

    private func nextSequence() -> UInt16 {
        return seqQueue.sync {
            seqCounter = seqCounter &+ 1
            if seqCounter == 0 { seqCounter = 1 }
            return seqCounter
        }
    }

    // 将 AnyPublisher<Data, Error> 转为 async Data
    private func awaitPublisher(_ pub: AnyPublisher<Data, Error>) async throws -> Data {
        return try await withCheckedThrowingContinuation { cont in
            var cancellable: AnyCancellable?
            cancellable = pub.sink(receiveCompletion: { completion in
                switch completion {
                case .finished:
                    break
                case .failure(let err):
                    cont.resume(throwing: err)
                }
                cancellable?.cancel()
            }, receiveValue: { data in
                cont.resume(returning: data)
                cancellable?.cancel()
            })
        }
    }

    // 发送写命令并等待写应答（预期长度 9 字节）
    private func sendWriteCommand(sequence: UInt16, startAddress: UInt16, values: [UInt16], timeout: TimeInterval = 0.5) async throws -> Void {
        let cmd = WriteCommand.build(sequence: sequence, address: startAddress, values: values)
        let pub = dataHandler.enqueueCommand(data: cmd, expectedResponseLength: 9, timeout: timeout)
        let responseData = try await awaitPublisher(pub)
        let parsed = try ResponseParser.parse(responseData, expectedSequence: sequence)
        switch parsed {
        case .writeSuccess(_):
            return
        case .writeFailure(let f):
            throw WriteError.writeFailed(ResponseParser.ParseError.statusFailure(code: f.status, reasonHigh: f.reasonHigh, reasonLow: f.reasonLow))
        default:
            throw WriteError.writeFailed(ResponseParser.ParseError.unknownCommand(0xFF))
        }
    }

    // MARK: - 公共写入方法

    /// 写入单个寄存器
    /// 
    /// - Parameters:
    ///   - address: 要写入的寄存器地址
    ///   - value: 要写入的寄存器值
    /// - Throws: 如果写入失败则抛出错误
    public func writeRegister(address: UInt16, value: UInt16) async throws {
        let seq = nextSequence()
        try await sendWriteCommand(sequence: seq, startAddress: address, values: [value])
    }

    /// 写入多个寄存器
    /// 
    /// - Parameters:
    ///   - startAddress: 起始寄存器地址
    ///   - values: 要写入的寄存器值数组
    /// - Throws: 如果写入失败则抛出错误
    public func writeRegisters(startAddress: UInt16, values: [UInt16]) async throws {
        let seq = nextSequence()
        try await sendWriteCommand(sequence: seq, startAddress: startAddress, values: values)
    }
}