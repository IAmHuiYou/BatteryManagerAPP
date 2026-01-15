import Foundation

/// 电池计算工具：提供剩余寿命、过载百分比、总电压与单位转换等方法。
public enum BatteryCalculations {

    /// 根据充电次数计算剩余寿命百分比。
    /// 规则：
    ///  - 0 <= n <= 250: 100%
    ///  - 250 < n <= 500: 75%
    ///  - 500 < n <= 750: 50%
    ///  - 750 < n <= 1000: 25%
    ///  - n > 1000: 0%
    public static func remainingLifePercent(chargeCount: UInt32) -> Int {
        switch chargeCount {
        case 0...250: return 100
        case 251...500: return 75
        case 501...750: return 50
        case 751...1000: return 25
        default: return 0
        }
    }

    /// 计算过载百分比（过载次数 ÷ 充电次数），返回 0...1 的 Double。
    /// 若 `chargeCount` 为 0，则返回 `nil`（无法计算）。
    public static func overloadFraction(overloadCount: UInt32, chargeCount: UInt32) -> Double? {
        guard chargeCount > 0 else { return nil }
        return Double(overloadCount) / Double(chargeCount)
    }

    /// 将过载比例转换为百分比（0-100），若无法计算则返回 nil。
    public static func overloadPercent(overloadCount: UInt32, chargeCount: UInt32) -> Double? {
        guard let frac = overloadFraction(overloadCount: overloadCount, chargeCount: chargeCount) else { return nil }
        return frac * 100.0
    }

    /// 计算总电压（V），接收电芯电压数组，数组元素单位为 0.01V（协议中定义）。
    public static func totalVoltageV(fromCellVoltages centiVolts: [UInt16]) -> Double {
        return centiVolts.reduce(0.0) { $0 + Double($1) / 100.0 }
    }

    /// 单位转换：0.1A -> A
    public static func tenthsAToA(_ tenthsA: Int) -> Double {
        return Double(tenthsA) / 10.0
    }

    /// 单位转换：A -> 0.1A
    public static func aToTenthsA(_ a: Double) -> Int {
        return Int(round(a * 10.0))
    }

    /// 单位转换：0.01V -> V
    public static func centiVToV(_ centiV: UInt16) -> Double {
        return Double(centiV) / 100.0
    }

    /// 单位转换：V -> 0.01V
    public static func vToCentiV(_ v: Double) -> UInt16 {
        return UInt16(max(0, min(Double(UInt16.max), round(v * 100.0))))
    }

    /// 将电芯电压数组（0.01V 单位）转换为 V 的数组
    public static func cellVoltagesV(fromCentiV centiVolts: [UInt16]) -> [Double] {
        return centiVolts.map { centiVToV($0) }
    }
}

// MARK: - BatteryPackData 便捷扩展
import Foundation

extension BatteryPackData {

    /// 基于 `cycleCount` 计算剩余寿命百分比
    public var remainingLifePercent: Int {
        return BatteryCalculations.remainingLifePercent(chargeCount: UInt32(cycleCount))
    }

    /// 基于 `overloadCount` 与 `cycleCount` 计算过载百分比（0-100），若无法计算返回 nil
    public var overloadPercent: Double? {
        return BatteryCalculations.overloadPercent(overloadCount: UInt32(overloadCount), chargeCount: UInt32(cycleCount))
    }

    /// 基于 `cellVoltages` 计算总电压（V）
    public var computedTotalVoltageV: Double {
        return BatteryCalculations.totalVoltageV(fromCellVoltages: cellVoltages)
    }

    /// 单位转换便捷属性（与已有属性保持一致）
    public var computedChargeCurrentA: Double { BatteryCalculations.tenthsAToA(Int(chargeCurrent_tenthA)) }
    public var computedDischargeCurrentA: Double { BatteryCalculations.tenthsAToA(Int(dischargeCurrent_tenthA)) }
    public var computedCellVoltagesV: [Double] { BatteryCalculations.cellVoltagesV(fromCentiV: cellVoltages) }
}
