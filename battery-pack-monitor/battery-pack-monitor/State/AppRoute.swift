import Foundation

enum AppRoute: Hashable {
    case myBatteryPacks
    case history
    case systemSettings
    case batteryMain(BatteryPack)
}
