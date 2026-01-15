// 定义 BMS 通信协议中的寄存器地址常量。

// - 电池包信息数组：0x0000-0x002D
// - 电池包名称数组：0x002E-0x005F
// - 电池包型号数组：0x0060-0x009B
// - 电池包标识符数组：0x009C-0x00D7


import Foundation

/// BMS 寄存器地址定义
/// 
/// 该枚举定义了电池管理系统中各个寄存器地址的范围和访问方法
/// 
/// ## 主要寄存器组
/// - ``BatteryPackInfo``: 电池包基本信息（地址范围 0x0000-0x002D）
/// - ``BatteryPackName``: 电池包名称（地址范围 0x002E-0x005F）
/// - ``BatteryPackModel``: 电池包型号（地址范围 0x0060-0x009B）
/// - ``BatteryPackIdentifier``: 电池包标识符（地址范围 0x009C-0x00D7）
public enum BMSRegister {

    /// 电池包信息数组（Battery pack information）
    /// 
    /// 地址范围：`0x0000` - `0x002A`
    /// 
    /// 包含电池的基本信息，如：
    /// - 软件版本
    /// - BMS 状态
    /// - 温度和电量
    /// - 电流和电压信息
    /// - 电池容量和保险状态
    /// 
    /// ## 使用示例
    /// ```swift
    /// // 获取指定索引的寄存器地址
    /// let address = BMSRegister.BatteryPackInfo.address(forIndex: 0)  // 0x0000
    /// 
    /// // 获取寄存器范围
    /// let start = BMSRegister.BatteryPackInfo.start  // 0x0000
    /// let end = BMSRegister.BatteryPackInfo.end      // 0x002A
    /// ```
    public struct BatteryPackInfo {
        /// 寄存器范围的起始地址
        public static let start: UInt16 = 0x0000
        
        /// 寄存器范围的结束地址
        public static let end:   UInt16 = 0x002A
        
        /// 寄存器范围内的总数
        public static let count: Int = Int(end - start + 1)

        /// 根据数组索引返回寄存器地址（index 从 0 开始）
        /// 
        /// - Parameter index: 数组索引，从 0 开始
        /// - Returns: 对应索引的寄存器地址
        /// - Throws: 如果索引超出范围会触发 precondition 失败
        public static func address(forIndex index: Int) -> UInt16 {
            precondition(index >= 0 && index < count, "index out of range")
            return start + UInt16(index)
        }
    }

    /// 电池包名称数组（Battery pack name）
    /// 
    /// 地址范围：`0x002E` - `0x005F`
    /// 
    /// 用于存储电池包的名称信息，采用 UTF-8 编码格式
    /// 
    /// - Important: 该区域为读/写区域，支持修改电池包名称
    public struct BatteryPackName {
        /// 寄存器范围的起始地址
        public static let start: UInt16 = 0x002E
        
        /// 寄存器范围的结束地址
        public static let end:   UInt16 = 0x005F
        
        /// 寄存器范围内的总数
        public static let count: Int = Int(end - start + 1)

        /// 根据数组索引返回寄存器地址（index 从 0 开始）
        /// 
        /// - Parameter index: 数组索引，从 0 开始
        /// - Returns: 对应索引的寄存器地址
        /// - Throws: 如果索引超出范围会触发 precondition 失败
        public static func address(forIndex index: Int) -> UInt16 {
            precondition(index >= 0 && index < count, "index out of range")
            return start + UInt16(index)
        }
    }

    /// 电池包型号数组（Battery pack model）
    /// 
    /// 地址范围：`0x0060` - `0x009B`
    /// 
    /// 用于存储电池包的型号信息，采用 UTF-8 编码格式
    /// 
    /// - Important: 该区域为读/写区域，支持修改电池包型号
    public struct BatteryPackModel {
        /// 寄存器范围的起始地址
        public static let start: UInt16 = 0x0060
        
        /// 寄存器范围的结束地址
        public static let end:   UInt16 = 0x009B
        
        /// 寄存器范围内的总数
        public static let count: Int = Int(end - start + 1)

        /// 根据数组索引返回寄存器地址（index 从 0 开始）
        /// 
        /// - Parameter index: 数组索引，从 0 开始
        /// - Returns: 对应索引的寄存器地址
        /// - Throws: 如果索引超出范围会触发 precondition 失败
        public static func address(forIndex index: Int) -> UInt16 {
            precondition(index >= 0 && index < count, "index out of range")
            return start + UInt16(index)
        }
    }

    /// 电池包标识符数组（Battery pack identifier）
    /// 
    /// 地址范围：`0x009C` - `0x00D7`
    /// 
    /// 用于存储电池包的标识符信息，采用 UTF-8 编码格式
    /// 
    /// - Important: 该区域为读/写区域，支持修改电池包标识符
    public struct BatteryPackIdentifier {
        /// 寄存器范围的起始地址
        public static let start: UInt16 = 0x009C
        
        /// 寄存器范围的结束地址
        public static let end:   UInt16 = 0x00D7
        
        /// 寄存器范围内的总数
        public static let count: Int = Int(end - start + 1)

        /// 根据数组索引返回寄存器地址（index 从 0 开始）
        /// 
        /// - Parameter index: 数组索引，从 0 开始
        /// - Returns: 对应索引的寄存器地址
        /// - Throws: 如果索引超出范围会触发 precondition 失败
        public static func address(forIndex index: Int) -> UInt16 {
            precondition(index >= 0 && index < count, "index out of range")
            return start + UInt16(index)
        }
    }

    /// 返回一个寄存器是否属于上述任一分区（便于运行时检测）
    /// 
    /// - Parameter addr: 要检查的寄存器地址
    /// - Returns: 寄存器所属分区的名称，可能的值包括：
    ///   - "BatteryPackInfo": 电池包信息数组
    ///   - "BatteryPackName": 电池包名称数组
    ///   - "BatteryPackModel": 电池包型号数组
    ///   - "BatteryPackIdentifier": 电池包标识符数组
    ///   - "Unknown": 未知分区
    public static func section(forAddress addr: UInt16) -> String {
        switch addr {
        case BatteryPackInfo.start...BatteryPackInfo.end:
            return "BatteryPackInfo"
        case BatteryPackName.start...BatteryPackName.end:
            return "BatteryPackName"
        case BatteryPackModel.start...BatteryPackModel.end:
            return "BatteryPackModel"
        case BatteryPackIdentifier.start...BatteryPackIdentifier.end:
            return "BatteryPackIdentifier"
        default:
            return "Unknown"
        }
    }
}

// MARK: - BMS 状态（寄存器 0x0001）
/// BMSStatus 使用 `OptionSet` 表示寄存器 `0x0001` 的位标志。
///
/// 该寄存器为 16 位：低字节（bits 0-7）和高字节（bits 8-15）。
/// 低字节包含诸如放电过温、深度过放等报警/状态位；高字节包含充电阶段、均衡、充电完成等状态位。
/// 
/// ## 使用示例
/// ```swift
/// let status = BMSStatus(rawValue: 0x0001)
/// if status.contains(.dischargeOverTemp) {
///     print("检测到放电过温")
/// }
/// 
/// // 组合多个状态
/// let combinedStatus = BMSStatus.dischargeOverTemp.union(.deepOverDischarge)
/// ```
public struct BMSStatus: OptionSet, Codable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    // 低字节状态（bits 0-7）
    /// 放电过温（Low byte bit 0）
    public static let dischargeOverTemp      = BMSStatus(rawValue: 1 << 0)
    /// 深度过放（Low byte bit 1）
    public static let deepOverDischarge      = BMSStatus(rawValue: 1 << 1)
    /// 低电压（Low byte bit 2）
    public static let lowVoltage             = BMSStatus(rawValue: 1 << 2)
    /// 模拟前端异常（AFE error）（Low byte bit 3）
    public static let afeError               = BMSStatus(rawValue: 1 << 3)
    /// 电芯损坏（Cell damage）（Low byte bit 4）
    public static let cellDamage             = BMSStatus(rawValue: 1 << 4)
    /// 充放电状态（Charge/discharge state, e.g., charging/discharging）（Low byte bit 5）
    public static let chargeDischargeState  = BMSStatus(rawValue: 1 << 5)
    // bits 6-7 保留/未定义，可根据协议补充

    // 高字节状态（bits 8-15）
    /// 恒流充电（High byte bit 0 -> overall bit 8）
    public static let constantCurrentCharge     = BMSStatus(rawValue: 1 << 8)
    /// 恒压充电（High byte bit 1 -> overall bit 9）
    public static let constantVoltageCharge     = BMSStatus(rawValue: 1 << 9)
    /// 温度过高等待（Temperature high wait）（High byte bit 2 -> overall bit 10）
    public static let tempHighWait               = BMSStatus(rawValue: 1 << 10)
    /// 充电电流异常（Charge current abnormal）（High byte bit 3 -> overall bit 11）
    public static let chargeCurrentAbnormal     = BMSStatus(rawValue: 1 << 11)
    /// 充电均衡（Charge equalization / balancing）（High byte bit 4 -> overall bit 12）
    public static let chargeEqualization         = BMSStatus(rawValue: 1 << 12)
    /// 电池压差大（Large battery voltage difference）（High byte bit 5 -> overall bit 13）
    public static let largeVoltageDifference     = BMSStatus(rawValue: 1 << 13)
    /// 充电完成（Charge complete）（High byte bit 6 -> overall bit 14）
    public static let chargeComplete             = BMSStatus(rawValue: 1 << 14)
    /// 放电过载（Discharge overload）（High byte bit 7 -> overall bit 15）
    public static let dischargeOverload          = BMSStatus(rawValue: 1 << 15)

    // 便捷构造与访问
    /// 通过两个字节构造（低字节 first）
    public init(lowByte: UInt8, highByte: UInt8) {
        let value = UInt16(lowByte) | (UInt16(highByte) << 8)
        self.init(rawValue: value)
    }

    /// 返回低字节（0-255）
    public var lowByte: UInt8 {
        return UInt8(rawValue & 0x00FF)
    }

    /// 返回高字节（0-255）
    public var highByte: UInt8 {
        return UInt8((rawValue >> 8) & 0x00FF)
    }

    /// 是否包含任意低字节错误位（示例快捷方法，根据需要扩展）
    public var hasLowByteError: Bool {
        let mask: UInt16 = (BMSStatus.dischargeOverTemp.rawValue |
                           BMSStatus.deepOverDischarge.rawValue |
                           BMSStatus.lowVoltage.rawValue |
                           BMSStatus.afeError.rawValue |
                           BMSStatus.cellDamage.rawValue)
        return (rawValue & mask) != 0
    }

    /// 可读描述（仅用于调试）
    public var description: String {
        var parts: [String] = []
        if contains(.dischargeOverTemp)     { parts.append("放电过温") }
        if contains(.deepOverDischarge)     { parts.append("深度过放") }
        if contains(.lowVoltage)            { parts.append("低电压") }
        if contains(.afeError)              { parts.append("AFE异常") }
        if contains(.cellDamage)            { parts.append("电芯损坏") }
        if contains(.chargeDischargeState)  { parts.append("充放电状态") }
        if contains(.constantCurrentCharge){ parts.append("恒流充电") }
        if contains(.constantVoltageCharge){ parts.append("恒压充电") }
        if contains(.tempHighWait)          { parts.append("温度过高等待") }
        if contains(.chargeCurrentAbnormal){ parts.append("充电电流异常") }
        if contains(.chargeEqualization)    { parts.append("充电均衡") }
        if contains(.largeVoltageDifference){ parts.append("电池压差大") }
        if contains(.chargeComplete)        { parts.append("充电完成") }
        if contains(.dischargeOverload)     { parts.append("放电过载") }
        if parts.isEmpty { return "无状态位" }
        return parts.joined(separator: ", ")
    }

    // MARK: - Codable编码和解码（其他格式->BMSstatus）
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(UInt16.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

// MARK: - BatteryPackData
/// 电池包数据模型，包含从 BMS 读取到的所有主要字段
/// 
/// 该结构体表示从电池管理系统(BMS)读取到的完整电池包信息，包括：
/// - 基本信息（软件版本、BMS状态、温度、电量等）
/// - 电流数据（充电电流、放电电流）
/// - 电压数据（各电芯电压、总电压）
/// - 配置参数（锁定状态、电压电流限制等）
/// 
/// ## 使用示例
/// ```swift
/// // 读取电池包信息
/// let pack = try await readService.readBatteryPackInfo()
/// 
/// // 访问基本信息
/// print("软件版本: \(pack.softwareVersion?.description ?? "N/A")")
/// print("BMS 状态: \(pack.bmsStatus)")
/// print("电量: \(pack.stateOfCharge)%")
/// 
/// // 访问计算属性（单位换算）
/// print("充电电流: \(pack.chargeCurrentA)A")
/// print("总电压: \(pack.totalVoltageV)V")
/// ```
public struct BatteryPackData: Codable {

    /// 软件版本信息（寄存地址 0x0000）
    /// 
    /// 包含固件版本信息：
    /// - 月份
    /// - 年份
    /// - 程序流水号
    public struct SoftwareVersion: Codable, CustomStringConvertible {
        /// 月份（1-12）
        public let month: UInt8
        
        /// 实际年份（如 2025）
        public let year: UInt16
        
        /// 程序流水号低字节
        public let serial: UInt8
        
        /// 软件版本的描述文本
        public var description: String {
            return "\(year)年\(month)月, 流水号: \(String(format: "%02X", serial))"
        }
    }

    // 基本信息
    /// 软件版本信息
    public var softwareVersion: SoftwareVersion?
    
    /// BMS 状态
    public var bmsStatus: BMSStatus
    
    /// 温度（寄存 0x0004），单位：℃
    public var temperature: Int?
    
    /// 电量百分比（寄存 0x0005），0-100
    public var stateOfCharge: UInt8

    // 电流（单位寄存为 0.1A）
    /// 充电电流，单位：0.1A（寄存 0x0006）
    public var chargeCurrent_tenthA: Int16
    
    /// 放电电流，单位：0.1A（寄存 0x0007）
    public var dischargeCurrent_tenthA: Int16

    // 电芯电压（单位寄存为 0.01V），目前为 5 个电芯
    /// 电芯电压数组，单位：0.01V（寄存 0x0008-0x000C）
    public var cellVoltages: [UInt16] // length typically 5, registers 0x0008-0x000C

    // 计数类
    /// 循环次数（寄存 0x000D）
    public var cycleCount: UInt16
    
    /// 过载次数（寄存 0x000E）
    public var overloadCount: UInt16
    
    /// 深度过放次数（寄存 0x000F）
    public var deepDischargeCount: UInt16

    // 容量与保险
    /// 电芯容量，单位：mAh（寄存 0x0010）
    public var cellCapacity_mAh: UInt16
    
    /// 放电保险低字节（0x0011 低字节）
    public var dischargeFuseStatus: UInt8
    
    /// 充电保险高字节（0x0011 高字节）
    public var chargeFuseStatus: UInt8

    // 温度柱（寄存 0x0012 - 0x0017）
    /// 每个温度柱的计数或值（分别对应协议中定义的温度区间）
    public var temperatureBars: [UInt16]

    // 生产、MAC 与标识
    /// 生产年份偏移（寄存 0x0018 低字节）
    public var productionYearOffset: UInt8? // 寄存 0x0018 低字节（协议中为年代偏移）
    
    /// 生产月份（寄存 0x0018 高字节）
    public var productionMonth: UInt8?      // 寄存 0x0018 高字节
    
    /// MAC 地址（由寄存 0x0019-0x001B 组成）
    public var macAddress: String?

    // 参数设置（可读写寄存器）
    /// 蓝牙锁定状态（寄存 0x001C）
    public var bluetoothLocked: Bool?               // 0x001C
    
    /// 最低放电电压，单位：0.1V（寄存 0x001D）
    public var minDischargeVoltage_tenthV: Int16?  // 0x001D 单位 0.1V
    
    /// 最大充电电流，单位：0.1A（寄存 0x001E）
    public var maxChargeCurrent_tenthA: Int16?     // 0x001E 单位 0.1A
    
    /// 最大放电电流，单位：0.1A（寄存 0x001F）
    public var maxDischargeCurrent_tenthA: Int16?  // 0x001F 单位 0.1A
    
    /// 最大放电温度，单位：℃（寄存 0x0020）
    public var maxDischargeTemperature: Int16?     // 0x0020 单位 ℃
    
    /// 最大充电温度，单位：℃（寄存 0x0021）
    public var maxChargeTemperature: Int16?        // 0x0021 单位 ℃

    // SN 与运行记录（部分寄存器 0x0023-0x002A）
    /// SN 号高字节（寄存 0x0023）
    public var snHigh: UInt16?
    
    /// SN 号低字节（寄存 0x0024）
    public var snLow: UInt16?
    
    /// 电流事件记录（寄存 0x0025-0x002A）
    public var currentEventRecords: [UInt16]?

    // 名称/型号/标识符（分别存储于独立数组区间，可能通过读取数组解析成字符串）
    /// 电池包名称
    public var name: String?
    
    /// 电池包型号
    public var model: String?
    
    /// 电池包标识符
    public var identifier: String?

    // MARK: - 方便的计算属性（单位换算）
    /// 充电电流（A），由 ``chargeCurrent_tenthA`` 计算而来，单位换算为 A
    public var chargeCurrentA: Double { Double(chargeCurrent_tenthA) / 10.0 }
    
    /// 放电电流（A），由 ``dischargeCurrent_tenthA`` 计算而来，单位换算为 A
    public var dischargeCurrentA: Double { Double(dischargeCurrent_tenthA) / 10.0 }
    
    /// 单体电芯电压（V）数组，由 ``cellVoltages`` 计算而来，单位换算为 V
    public var cellVoltagesV: [Double] { cellVoltages.map { Double($0) / 100.0 } }
    
    /// 电池包总电压（V），由 ``cellVoltagesV`` 计算而来
    public var totalVoltageV: Double { cellVoltagesV.reduce(0, +) }

    // 默认成员构造器由编译器合成，用于解码/编码
}

