import Foundation

/// 协议层数据转换工具
/// 
/// 该工具将原始寄存器/字节数据转换为应用层可用的具体类型（温度、电流、电压、字符串、MAC、软件版本等）。
/// 
/// ## 使用示例
/// ```swift
/// // 将字节转换为寄存器
/// let registers = DataConverter.registers(from: [0x38, 0x00])  // [56]
/// 
/// // 解析温度值
/// let temp = DataConverter.temperature(from: 56)  // 56
/// 
/// // 解析电压值
/// let voltage = DataConverter.voltageV(from: 2500)  // 25.0V
/// 
/// // 解析 MAC 地址
/// let mac = DataConverter.macAddress(from: [0x1800, 0x3045, 0x1100])  // "18:45:30:00:01:11"
/// ```
public enum DataConverter {

    // MARK: - 基础字节/寄存器转换

    /// 将两个字节（低字节在前、高字节在后）合并为 UInt16
    /// 
    /// - Parameters:
    ///   - low: 低字节
    ///   - high: 高字节
    /// - Returns: 合并后的 UInt16 值
    /// 
    /// - Note: 该函数遵循协议中低字节在前的字节序
    public static func u16(low: UInt8, high: UInt8) -> UInt16 {
        return UInt16(low) | (UInt16(high) << 8)
    }

    /// 将字节数组按协议字节序拆解为 UInt16 数组
    /// 
    /// - Parameter bytes: 字节数组，每两个字节组成一个寄存器（低字节在前）
    /// - Returns: 解析出的 UInt16 寄存器数组
    /// 
    /// - Note: 每两个字节为一个寄存器，低字节在前
    public static func registers(from bytes: [UInt8]) -> [UInt16] {
        var regs: [UInt16] = []
        var i = 0
        while i + 1 < bytes.count {
            let low = bytes[i]
            let high = bytes[i + 1]
            regs.append(u16(low: low, high: high))
            i += 2
        }
        return regs
    }

    /// 将 Data 按协议字节序拆解为 UInt16 数组
    /// 
    /// - Parameter data: 要解析的 Data 对象
    /// - Returns: 解析出的 UInt16 寄存器数组
    /// 
    /// - Note: 每两个字节为一个寄存器，低字节在前
    public static func registers(from data: Data) -> [UInt16] {
        return registers(from: [UInt8](data))
    }

    // MARK: - 类型解析

    /// 解析温度寄存器（0x0004），直接返回摄氏度整数
    /// 
    /// - Parameter register: 温度寄存器值
    /// - Returns: 解析出的温度值（摄氏度）
    public static func temperature(from register: UInt16) -> Int {
        return Int(register)
    }

    /// 解析电量百分比寄存器（0x0005），返回 0-100 的 UInt8
    /// 
    /// - Parameter register: 电量百分比寄存器值
    /// - Returns: 解析出的电量百分比值（0-100）
    public static func stateOfCharge(from register: UInt16) -> UInt8 {
        return UInt8(register & 0x00FF)
    }

    /// 解析充电/放电电流寄存器，寄存单位为 0.1A，返回 A（Double）
    /// 
    /// - Parameter register: 电流寄存器值
    /// - Returns: 解析出的电流值（安培）
    /// 
    /// - Note: 使用有符号 16 位表示以支持负值（若协议需要）
    public static func currentA(from register: UInt16) -> Double {
        let signed = Int16(bitPattern: register)
        return Double(signed) / 10.0
    }

    /// 解析电芯电压寄存器，寄存单位为 0.01V，返回 V（Double）
    /// 
    /// - Parameter register: 电压寄存器值
    /// - Returns: 解析出的电压值（伏特）
    public static func voltageV(from register: UInt16) -> Double {
        return Double(register) / 100.0
    }

    /// 解析电芯容量（mAh）
    /// 
    /// - Parameter register: 容量寄存器值
    /// - Returns: 解析出的容量值（毫安时）
    public static func capacitymAh(from register: UInt16) -> UInt16 {
        return register
    }

    /// 解析计数类寄存器（循环次数/过载次数/深度过放次数）
    /// 
    /// - Parameter register: 计数寄存器值
    /// - Returns: 解析出的计数值
    public static func count(from register: UInt16) -> UInt16 {
        return register
    }

    /// 解析保险状态寄存器（0x0011），返回低字节为放电保险，高字节为充电保险
    /// 
    /// - Parameter register: 保险状态寄存器值
    /// - Returns: 包含放电保险和充电保险状态的元组
    public static func fuseStatus(from register: UInt16) -> (discharge: UInt8, charge: UInt8) {
        let low = UInt8(register & 0x00FF)
        let high = UInt8((register >> 8) & 0x00FF)
        return (discharge: low, charge: high)
    }

    /// 解析温度柱数组（每个寄存器表示一个柱的计数）
    /// 
    /// - Parameter registers: 温度柱寄存器数组
    /// - Returns: 解析出的温度柱值数组
    public static func temperatureBars(from registers: [UInt16]) -> [UInt16] {
        return registers
    }

    // MARK: - 字符串 / MAC 解析

    /// 将寄存器数组解析为 UTF-8 字符串
    /// 
    /// 每个寄存器为 2 字节（低字节在前），按顺序拼接后以 UTF-8 解码，尾部的 0 字节将被去除
    /// 
    /// - Parameter registers: 要解析的寄存器数组
    /// - Returns: 解析出的字符串，如果解码失败则返回 nil
    public static func string(from registers: [UInt16]) -> String? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(registers.count * 2)
        for r in registers {
            let low = UInt8(r & 0x00FF)
            let high = UInt8((r >> 8) & 0x00FF)
            bytes.append(low)
            bytes.append(high)
        }
        // 移除尾部的 0 填充
        while let last = bytes.last, last == 0x00 {
            bytes.removeLast()
        }
        return String(bytes: bytes, encoding: .utf8)
    }

    /// 解析 MAC 地址，寄存为 3 个寄存器（0x0019-0x001B），每个寄存器两个字节（低在前）
    /// 
    /// - Parameter registers: 包含 MAC 地址的寄存器数组（至少 3 个元素）
    /// - Returns: 格式化的 MAC 地址字符串，如 "18:45:30:00:01:11"，如果寄存器不足则返回 nil
    public static func macAddress(from registers: [UInt16]) -> String? {
        guard registers.count >= 3 else { return nil }
        var parts: [String] = []
        for i in 0..<3 {
            let r = registers[i]
            let low = UInt8(r & 0x00FF)
            let high = UInt8((r >> 8) & 0x00FF)
            parts.append(String(format: "%02X", low))
            parts.append(String(format: "%02X", high))
        }
        return parts.joined(separator: ":")
    }

    // MARK: - 软件版本解析

    /// 解析软件版本寄存器（0x0000）
    /// 
    /// - Parameter register: 软件版本寄存器值
    /// - Returns: 解析出的 ``BatteryPackData/SoftwareVersion`` 对象
    /// 
    /// - Note:
    ///   - 低字节：Bit3-Bit0 为月份（1~12），Bit7-Bit4 为年份偏移（0x0 - 0xF），年份 = 2000 + (偏移 + 25)
    ///   - 高字节：程序流水号（0x00 - 0xFF）
    public static func softwareVersion(from register: UInt16) -> BatteryPackData.SoftwareVersion {
        let low = UInt8(register & 0x00FF)
        let high = UInt8((register >> 8) & 0x00FF)
        let month = low & 0x0F
        let yearNibble = (low >> 4) & 0x0F
        let year = UInt16(2000 + UInt16(yearNibble) + 25)
        let serial = high
        return BatteryPackData.SoftwareVersion(month: month, year: year, serial: serial)
    }

    // MARK: - BMS 状态解析

    /// 将寄存器值解析为 `BMSStatus` OptionSet（寄存器 0x0001）
    /// 
    /// - Parameter register: BMS 状态寄存器值
    /// - Returns: 解析出的 BMSStatus 对象
    public static func bmsStatus(from register: UInt16) -> BMSStatus {
        let low = UInt8(register & 0x00FF)
        let high = UInt8((register >> 8) & 0x00FF)
        return BMSStatus(lowByte: low, highByte: high)
    }
}