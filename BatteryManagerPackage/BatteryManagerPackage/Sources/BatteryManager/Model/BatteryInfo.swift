import Foundation

/// 广播信息解析
/// 该结构用于解析 BMS 广播数据中的常见字段：蓝牙名称（例如 `JBo_...`）以及产品 SN（14 位数字，存放在广播数据的第 5-11 个字节）。
public struct BatteryBroadcastInfo: Codable {
    /// 蓝牙名称（如果能解析到）
    public let bluetoothName: String?
    /// 压缩形式的 SN（14 位数字），如: "18453000541125"
    public let compressedSN: String?

    /// 便捷字段：格式化后的完整 SN（例如 "SN1845300054-1125"）
    public var fullSN: String? {
        guard let s = compressedSN else { return nil }
        return BatteryBroadcastInfo.formatFullSN(compressed: s)
    }

    public init(bluetoothName: String?, compressedSN: String?) {
        self.bluetoothName = bluetoothName
        self.compressedSN = compressedSN
    }

    /// 从广播字节数组解析 `BatteryBroadcastInfo`。
    /// SN 存放在字节索引 5-11（包含），蓝牙名称通常位于字节索引 14-21（包含）。
    public static func parse(from data: [UInt8]) -> BatteryBroadcastInfo {
        var name: String? = nil
        var sn: String? = nil

        if data.count > 21 {
            let nameSlice = data[14...21]
            name = String(bytes: Array(nameSlice), encoding: .utf8)?.trimmingCharacters(in: .controlCharacters)
        } else if data.count > 14 {
            // 若长度不足 22，但仍包含一部分名称，尝试解析剩余字节
            let start = min(14, data.count)
            let end = data.count - 1
            if end >= start {
                let nameSlice = data[start...end]
                name = String(bytes: Array(nameSlice), encoding: .utf8)?.trimmingCharacters(in: .controlCharacters)
            }
        }

        if data.count > 11 {
            let snSlice = data[5...11]
            sn = parseSN(from: Array(snSlice))
        }

        return BatteryBroadcastInfo(bluetoothName: name, compressedSN: sn)
    }

    /// 解析 SN（7 字节）为 14 位数字字符串。
    ///
    /// 广播字段采用网络字节序（大端序），每个字节按高半字节优先（hi-first）的 BCD 存放两位数字。
    /// 因此每字节先取高 4 位，再取低 4 位，依次拼接得到 14 位数字字符串。
    internal static func parseSN(from bytes: [UInt8]) -> String? {
        guard bytes.count == 7 else { return nil }

        // 大端 BCD（每字节高半字节先）：先 hi 再 lo
        var digits = ""
        for b in bytes {
            let hi = Int((b >> 4) & 0x0F)
            let lo = Int(b & 0x0F)
            digits += String(hi)
            digits += String(lo)
        }
        if digits.count >= 14 {
            let candidate = String(digits.prefix(14))
            if candidate.range(of: "^[0-9]{14}$", options: .regularExpression) != nil {
                return candidate
            }
        }

        // 其它回退策略保留注释（若解析失败可参考）
        // ASCII 回退示例： if let ascii = String(bytes: bytes, encoding: .utf8) { ... }
        // 十六进制回退示例： let hex = bytes.map { String(format: "%02X", $0) }.joined()

        return nil
    }

    /// 将压缩的 14 位 SN 转换为完整格式，例如：
    /// - 输入: "18453000541125" -> 输出: "SN1845300054-1125"
    /// 规则：在第 10 位后插入短横，并在前面加上 "SN" 前缀。
    public static func formatFullSN(compressed: String) -> String? {
        let s = compressed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count == 14, s.range(of: "^[0-9]{14}$", options: .regularExpression) != nil else { return nil }
        let prefix = s.prefix(10)
        let suffix = s.suffix(4)
        return "SN\(prefix)-\(suffix)"
    }
}
