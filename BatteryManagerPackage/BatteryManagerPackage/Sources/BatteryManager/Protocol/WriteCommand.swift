import Foundation

/// BMS 协议的写入命令构建器（参见 4.2.1）
/// 构建 14 字段的写入命令并在末尾附加 CRC（低字节在前，高字节在后）。
///
/// 注意：协议中寄存地址与流水号字段遵循文档指定的顺序；写入的数据按“网络字节序（低字节在前）”写入每个寄存器的低/高字节。
public struct WriteCommand {

    /// 构建写入命令的数据包。
    /// - 参数：
    ///   - sequence: 命令流水号（UInt16），将拆分为高/低字节并按协议位置放置。
    ///   - address: 寄存器起始地址（UInt16），按高/低字节放置（与 Read 命令一致）。
    ///   - values: 要写入的寄存器值数组（每个 UInt16 表示一个寄存器的 16 位值）。
    /// - 返回：包含 CRC 的完整 `Data` 命令包（CRC 低字节在前）。
    public static func build(sequence: UInt16, address: UInt16, values: [UInt16]) -> Data {
        var bytes: [UInt8] = []

        // 字段1：起始字节（APP 发送 0x7E）
        bytes.append(BMSProtocol.StartByte.app.rawValue)

        // 字段2-3：流水号高字节、低字节（按协议字段位置）
        let seqHigh = UInt8((sequence >> 8) & 0xFF)
        let seqLow  = UInt8(sequence & 0xFF)
        bytes.append(seqHigh)
        bytes.append(seqLow)

        // 字段4：写命令（0x06）
        bytes.append(BMSProtocol.CommandCode.write.rawValue)

        // 字段5-6：寄存器地址高字节/低字节（与 ReadCommand 保持一致）
        let addrHigh = UInt8((address >> 8) & 0xFF)
        let addrLow  = UInt8(address & 0xFF)
        bytes.append(addrHigh)
        bytes.append(addrLow)

        // 字段7：保留位，固定为 0x00
        bytes.append(BMSProtocol.FixedValue.reservedZero)

        // 字段8：写入的寄存器数量（values.count 必须在 0...255 范围内）
        let count = UInt8(values.count & 0xFF)
        bytes.append(count)

        // 字段9-...：写入数据的各寄存器高位/低位（协议要求将寄存器值拆为字节）
        // 按网络字节序：低字节在前，高字节在后（每个寄存器）
        for v in values {
            let low = UInt8(v & 0x00FF)
            let high = UInt8((v >> 8) & 0x00FF)
            bytes.append(low)
            bytes.append(high)
        }

        // 最后追加 CRC（低字节先）
        BMSProtocol.CRC.appendChecksum(to: &bytes)

        return Data(bytes)
    }

    // MARK: - 便捷方法

    /// 写入 `BatteryPackInfo` 数组（按索引起始位置和多寄存器值）
    public static func writeBatteryPackInfo(sequence: UInt16, index: Int, values: [UInt16]) -> Data {
        let addr = BMSRegister.BatteryPackInfo.address(forIndex: index)
        return build(sequence: sequence, address: addr, values: values)
    }

    /// 写入 `BatteryPackName` 数组（可以写入若干寄存器以存放字符串）
    public static func writeBatteryPackName(sequence: UInt16, index: Int, values: [UInt16]) -> Data {
        let addr = BMSRegister.BatteryPackName.address(forIndex: index)
        return build(sequence: sequence, address: addr, values: values)
    }

    /// 写入 `BatteryPackModel` 数组
    public static func writeBatteryPackModel(sequence: UInt16, index: Int, values: [UInt16]) -> Data {
        let addr = BMSRegister.BatteryPackModel.address(forIndex: index)
        return build(sequence: sequence, address: addr, values: values)
    }

    /// 写入 `BatteryPackIdentifier` 数组
    public static func writeBatteryPackIdentifier(sequence: UInt16, index: Int, values: [UInt16]) -> Data {
        let addr = BMSRegister.BatteryPackIdentifier.address(forIndex: index)
        return build(sequence: sequence, address: addr, values: values)
    }
}
