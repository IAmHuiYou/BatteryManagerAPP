import Foundation

/// BMS 协议的读取命令构建器（参见 4.1.1）
/// 构建 11 字段的读取命令并在末尾附加 CRC（低字节在前，高字节在后）。
public struct ReadCommand {
    /// 构建读取命令的数据包。
    /// - 参数：
    ///   - sequence: 命令流水号（UInt16），将拆分为高/低字节。
    ///   - address: 寄存器地址（UInt16），使用高/低字节表示。
    ///   - length: 要读取的寄存器数量（UInt8）。
    /// - 返回：包含 CRC 的完整 `Data` 命令包（低字节在前）。
    public static func build(sequence: UInt16, address: UInt16, length: UInt8) -> Data {
        var bytes: [UInt8] = []
        // 字段1：起始字节（APP 发送 0x7E）
        bytes.append(BMSProtocol.StartByte.app.rawValue)

        // 字段2-3：流水号高字节、低字节
        let seqHigh = UInt8((sequence >> 8) & 0xFF)
        let seqLow  = UInt8(sequence & 0xFF)
        bytes.append(seqHigh)
        bytes.append(seqLow)

        // 字段4：命令码（读 = 0x03）
        bytes.append(BMSProtocol.CommandCode.read.rawValue)

        // 字段5-6：寄存器地址高字节/低字节
        let addrHigh = UInt8((address >> 8) & 0xFF)
        let addrLow  = UInt8(address & 0xFF)
        bytes.append(addrHigh)
        bytes.append(addrLow)

        // 字段7：保留位，固定为 0x00
        bytes.append(BMSProtocol.FixedValue.reservedZero)

        // 字段8：要读取的寄存器数量
        bytes.append(length)

        // 字段9-10：CRC（低字节先，加在末尾）——使用协议中的 CRC 工具追加
        BMSProtocol.CRC.appendChecksum(to: &bytes)

        return Data(bytes)
    }

    // MARK: - Convenience helpers for common register areas

    /// 为 `BatteryPackInfo` 数组构建读取命令（按索引和长度）。
    /// - 参数：
    ///   - sequence: 命令流水号
    ///   - index: `BatteryPackInfo` 数组内的起始索引（从 0 开始）
    ///   - length: 要读取的寄存器数量
    /// - 返回：命令数据 `Data`
    public static func readBatteryPackInfo(sequence: UInt16, index: Int, length: UInt8) -> Data {
        let addr = BMSRegister.BatteryPackInfo.address(forIndex: index)
        return build(sequence: sequence, address: addr, length: length)
    }

    /// 为 `BatteryPackName` 数组构建读取命令（按索引和长度）。
    public static func readBatteryPackName(sequence: UInt16, index: Int, length: UInt8) -> Data {
        let addr = BMSRegister.BatteryPackName.address(forIndex: index)
        return build(sequence: sequence, address: addr, length: length)
    }

    /// 为 `BatteryPackModel` 数组构建读取命令（按索引和长度）。
    public static func readBatteryPackModel(sequence: UInt16, index: Int, length: UInt8) -> Data {
        let addr = BMSRegister.BatteryPackModel.address(forIndex: index)
        return build(sequence: sequence, address: addr, length: length)
    }

    /// 为 `BatteryPackIdentifier` 数组构建读取命令（按索引和长度）。
    public static func readBatteryPackIdentifier(sequence: UInt16, index: Int, length: UInt8) -> Data {
        let addr = BMSRegister.BatteryPackIdentifier.address(forIndex: index)
        return build(sequence: sequence, address: addr, length: length)
    }

    /// 通用辅助：根据起始寄存器地址和寄存器数量构建读取命令
    public static func readRegisters(sequence: UInt16, startAddress: UInt16, count: UInt8) -> Data {
        return build(sequence: sequence, address: startAddress, length: count)
    }
}
