import Foundation

/// BMS 通信协议常量（根据协议文档定义）
///
/// 本文件使用枚举组织常量，便于在协议实现处使用类型安全的常量。

public enum BMSProtocol {

    /// 起始字节（Start bytes）
    public enum StartByte: UInt8 {
        /// APP 发送的起始字节
        case app = 0x7E
        /// BMS 应答的起始字节
        case bms = 0x9A
    }

    /// 命令码（Command codes）
    public enum CommandCode: UInt8 {
        /// 读数据命令
        case read = 0x03
        /// 写数据命令
        case write = 0x06
    }

    /// 状态码（Status codes）
    public enum StatusCode: UInt8 {
        /// 操作成功
        case success = 0x59
        /// 操作失败
        case failure = 0x95
    }

    /// 协议中使用的固定字段值和默认常量
    public enum FixedValue {
        /// 第7字段在读/写命令中固定为 0x00（协议规定）
        public static let reservedZero: UInt8 = 0x00

        /// 读请求/应答等协议层常量，长度字段与 CRC 字段位置请参照协议具体格式
        /// 这里预留常量便于统一管理
        public static let readCommandField: UInt8 = 0x03
        public static let writeCommandField: UInt8 = 0x06
        public static let successStatusField: UInt8 = 0x59
        public static let failureStatusField: UInt8 = 0x95
    }

    /// CRC-16 (Modbus/IBM) 工具：初始值 0xFFFF，多项式 0xA001
    public enum CRC {
        public static func calculate(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in bytes {
            crc ^= UInt16(b)
            for _ in 0..<8 {
                if (crc & 0x0001) != 0 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc = crc >> 1
                }
            }
        }
        return crc
        }

        /// 计算 CRC 值，输入为 `Data`。
        public static func calculate(_ data: Data) -> UInt16 {
            return calculate([UInt8](data))
        }

         /// 高字节在前，低字节在后
    public static func appendChecksum(to bytes: inout [UInt8]) {
        let crc = calculate(bytes)
        let high = UInt8((crc >> 8) & 0x00FF)
        let low = UInt8(crc & 0x00FF)
        bytes.append(high)  // 先加高字节
        bytes.append(low)   // 后加低字节
    }
    
    /// 高字节在前，低字节在后
    public static func appendChecksum(to data: inout Data) {
        let crc = calculate(data)
        let high = UInt8((crc >> 8) & 0x00FF)
        let low = UInt8(crc & 0x00FF)
        data.append(high)
        data.append(low)
    }
    
    /// 验证时高字节在前
    public static func validate(message bytes: [UInt8]) -> Bool {
        guard bytes.count >= 2 else { return false }
        let payload = Array(bytes[0..<(bytes.count - 2)])
        let providedHigh = bytes[bytes.count - 2]
        let providedLow = bytes[bytes.count - 1]
        let calc = calculate(payload)
        return UInt8(calc & 0x00FF) == providedLow && 
               UInt8((calc >> 8) & 0x00FF) == providedHigh
    }
        /// 验证包含 CRC 的消息（Data 形式）。
        public static func validate(message data: Data) -> Bool {
            return validate(message: [UInt8](data))
        }
    }
}
