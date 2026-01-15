import Foundation
import BatteryManager

extension BMSStatus {
    func localizedDescription(localeIdentifier: String) -> String {
        let maskedFlags: BMSStatus = [.cellDamage]

        let modeKey: String = {
            switch chargeDischargeMode {
            case .charging:
                return "bmsStatus.mode.charging"
            case .discharging:
                return "bmsStatus.mode.discharging"
            case .idle:
                return "bmsStatus.mode.idle"
            case .reserved:
                return "bmsStatus.mode.reserved"
            }
        }()

        let warningKeys: [(BMSStatus, String)] = [
            (.dischargeOverTemp, "bmsStatus.dischargeOverTemp"),
            (.deepOverDischarge, "bmsStatus.deepOverDischarge"),
            (.lowVoltage, "bmsStatus.lowVoltage"),
            (.afeError, "bmsStatus.afeError"),
            (.cellDamage, "bmsStatus.cellDamage"),
            (.constantCurrentCharge, "bmsStatus.constantCurrentCharge"),
            (.constantVoltageCharge, "bmsStatus.constantVoltageCharge"),
            (.tempHighWait, "bmsStatus.tempHighWait"),
            (.chargeCurrentAbnormal, "bmsStatus.chargeCurrentAbnormal"),
            (.chargeEqualization, "bmsStatus.chargeEqualization"),
            (.largeVoltageDifference, "bmsStatus.largeVoltageDifference"),
            (.chargeComplete, "bmsStatus.chargeComplete"),
            (.dischargeOverload, "bmsStatus.dischargeOverload")
        ]

        var warnings: [String] = []
        warnings.reserveCapacity(warningKeys.count)
        for (flag, key) in warningKeys where contains(flag) && !maskedFlags.contains(flag) {
            warnings.append(L10n.string(key, localeIdentifier: localeIdentifier))
        }

        if warnings.isEmpty {
            return L10n.string("bmsStatus.normal", localeIdentifier: localeIdentifier)
        }

        let sep = localeIdentifier.lowercased().hasPrefix("zh") ? "、" : ", "
        let mode = L10n.string(modeKey, localeIdentifier: localeIdentifier)
        return ([mode] + warnings).joined(separator: sep)
    }
}
