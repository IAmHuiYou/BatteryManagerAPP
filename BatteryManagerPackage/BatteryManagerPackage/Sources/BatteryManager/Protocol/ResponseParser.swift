import Foundation

/// BMS 应答解析器
/// 支持：
/// - 读成功应答（含可变长度数据）
/// - 读失败应答（状态 0x95 + 错误码）
/// - 写成功应答（状态 0x59）
/// - 写失败应答（状态 0x95 + 错误码）
///
/// 实现细节遵循协议文档：起始字节 0x9A，CRC 为消息末尾两字节（低字节在前）。
public enum ResponseParser {

    /// 解析错误
    public enum ParseError: Error, CustomStringConvertible {
        case tooShort
        case invalidStartByte(UInt8)
        case crcMismatch
        case unknownCommand(UInt8)
        case invalidLength
        case sequenceMismatch(expected: UInt16, got: UInt16)
        case statusFailure(code: UInt8, reasonHigh: UInt8?, reasonLow: UInt8?)
        case malformedData

        public var description: String {
            switch self {
            case .tooShort: return "消息太短，无法解析"
            case .invalidStartByte(let b): return "起始字节错误：\(String(format: "0x%02X", b))"
            case .crcMismatch: return "CRC 校验失败"
            case .unknownCommand(let c): return "未知命令码：\(String(format: "0x%02X", c))"
            case .invalidLength: return "消息长度与长度字段不匹配"
            case .sequenceMismatch(let e, let g): return "流水号不匹配，期望 \(e)，实际 \(g)"
            case .statusFailure(let code, let hi, let lo): return "失败状态：\(String(format: "0x%02X", code)), 原因高字节：\(String(describing: hi)), 低字节：\(String(describing: lo))"
            case .malformedData: return "数据格式错误"
            }
        }
    }

    /// 统一的解析结果
    public enum Result {
        case readSuccess(ReadSuccess)
        case readFailure(FailureResponse)
        case writeSuccess(WriteSuccess)
        case writeFailure(FailureResponse)
    }

    /// 读成功结构体
    public struct ReadSuccess {
        public let sequence: UInt16
        public let status: UInt8 // 应该是 0x59
        /// 返回的寄存器数量（文档称为组数）
        public let dataCount: UInt8
        /// 寄存器数组，每个元素为 UInt16（寄存器值），寄存器字节序按协议为低字节在前、高字节在后。
        public let registers: [UInt16]
    }

    /// 写成功结构体
    public struct WriteSuccess {
        public let sequence: UInt16
        public let status: UInt8 // 应该是 0x59
    }

    /// 通用失败结构体
    public struct FailureResponse {
        public let sequence: UInt16
        public let status: UInt8 // 0x95
        public let reasonHigh: UInt8
        public let reasonLow: UInt8
    }

    // MARK: - 解析入口

    /// 解析 BMS 应答。
    /// - Parameters:
    ///   - data: 收到的原始数据（包含 CRC）
    ///   - expectedSequence: 可选的期望流水号，用于校验流水号一致性
    /// - 返回: 解析结果或抛出 `ParseError`。
    // ResponseParser.swift - 最终修复版

public static func parse(_ data: Data, expectedSequence: UInt16? = nil) throws -> Result {
    let bytes = [UInt8](data)
    
    print("============================================================")
    print("📦 [Parser] 开始解析:")
    print("   原始数据: \(bytes.map { String(format: "%02X", $0) }.joined(separator: " "))")
    print("   数据长度: \(bytes.count) bytes")
    
    // ✅ 标准BMS格式: [0x9A] [流水号高] [流水号低] [命令] [状态] [数据...] [CRC低] [CRC高]
    guard bytes.count >= 7 else {
        throw ParseError.tooShort 
    }
    
    let startByte = bytes[0]
    guard startByte == 0x9A else {
        throw ParseError.invalidStartByte(startByte)
    }
    
    let seqHigh = bytes[1]
    let seqLow = bytes[2]
    let seq = UInt16(seqHigh) << 8 | UInt16(seqLow)
    
    let cmd = bytes[3]
    let status = bytes[4]
    
    print("   起始字节: 0x\(String(format: "%02X", startByte))")
    print("   流水号: 0x\(String(format: "%04X", seq))")
    print("   命令码: 0x\(String(format: "%02X", cmd))")
    print("   状态码: 0x\(String(format: "%02X", status))")
    
    // 验证流水号
    if let expected = expectedSequence, seq != expected {
        print("⚠️ 流水号不匹配! 期望: 0x\(String(format: "%04X", expected)), 实际: 0x\(String(format: "%04X", seq))")
    }
    
    // 解析数据
    switch cmd {
    case 0x03:  // 读命令
        if status == 0x59 {  // 成功
            guard bytes.count >= 6 else { throw ParseError.invalidLength }
            
            let dataCount = bytes[5]
            print("   数据组数: \(dataCount)")
            
            // 检查完整性
            let expectedLen = 6 + Int(dataCount) * 2 + 2  // 前6字节 + 数据 + CRC
            guard bytes.count >= expectedLen else {
                print("❌ 数据长度不足! 期望 \(expectedLen), 实际 \(bytes.count)")
                throw ParseError.invalidLength
            }
            
            // 验证CRC
           let payload = Array(bytes[0..<(bytes.count - 2)])
            let providedCRCLow = bytes[bytes.count - 1]   // 倒数第1个字节是低字节
            let providedCRCHigh = bytes[bytes.count - 2]  // 倒数第2字节是高字节

            let calc = BMSProtocol.CRC.calculate(payload)
            let calcLow = UInt8(calc & 0xFF)              // 计算出的低字节
            let calcHigh = UInt8((calc >> 8) & 0xFF)      // 计算出的高字节

            
         if calcLow != providedCRCLow || calcHigh != providedCRCHigh {
            print("❌ CRC校验失败!")
            throw ParseError.crcMismatch
        }

            print("✅ CRC校验通过")
            
            // 解析寄存器
            var registers: [UInt16] = []
            var offset = 6
            
            for i in 0..<Int(dataCount) {
               let high = bytes[offset]      // 第一个字节是高字节
                let low = bytes[offset + 1]   // 第二个字节是低字节
                let value = (UInt16(high) << 8) | UInt16(low)
                registers.append(value)
                print("   寄存器[\(i)]: 0x\(String(format: "%04X", value)) = \(value)")
                offset += 2
            }
            
            print("✅ 解析成功 - 读取 \(registers.count) 个寄存器")
            print("============================================================")
            
            return .readSuccess(ReadSuccess(
                sequence: seq,
                status: status,
                dataCount: UInt8(registers.count),
                registers: registers
            ))
            
        } else if status == 0x95 {  // 失败
            guard bytes.count >= 9 else { throw ParseError.invalidLength }
            let reasonHigh = bytes[5]
            let reasonLow = bytes[6]
            
            print("❌ 读取失败 - 原因: 0x\(String(format: "%02X%02X", reasonHigh, reasonLow))")
            print("============================================================")
            
            return .readFailure(FailureResponse(
                sequence: seq,
                status: status,
                reasonHigh: reasonHigh,
                reasonLow: reasonLow
            ))
        }
        
    case 0x06:  // 写命令
        if status == 0x59 {
            print("✅ 写入成功")
            print("============================================================")
            return .writeSuccess(WriteSuccess(sequence: seq, status: status))
        } else if status == 0x95 {
            guard bytes.count >= 9 else { throw ParseError.invalidLength }
            let reasonHigh = bytes[5]
            let reasonLow = bytes[6]
            
            print("❌ 写入失败 - 原因: 0x\(String(format: "%02X%02X", reasonHigh, reasonLow))")
            print("============================================================")
            
            return .writeFailure(FailureResponse(
                sequence: seq,
                status: status,
                reasonHigh: reasonHigh,
                reasonLow: reasonLow
            ))
        }
        
    default:
        throw ParseError.unknownCommand(cmd)
    }
    
    throw ParseError.malformedData
}}

// 为Data类型扩展详细hex显示功能
extension Data {
    var detailedHex: String {
        let bytes = [UInt8](self)
        return bytes.enumerated().map { i, byte in
            "[\(i)]=0x\(String(format: "%02X", byte))"
        }.joined(separator: " ")
    }
}
