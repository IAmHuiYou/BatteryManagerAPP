import Foundation

/// 电池管理库统一错误类型
/// 
/// 该枚举定义了电池管理库中可能遇到的所有错误类型，包括：
/// - 蓝牙相关错误
/// - 通信相关错误
/// - 数据相关错误
/// - 业务逻辑错误
/// - 底层外设错误
/// 
/// ## 使用示例
/// ```swift
/// do {
///     let pack = try await readService.readBatteryPackInfo()
///     print("电池电压: \(pack.totalVoltageV)V")
/// } catch let error as BatteryManagerError {
///     switch error {
///     case .timeout:
///         print("通信超时，请重试")
///     case .deviceNotConnected:
///         print("设备未连接，请先连接设备")
///     default:
///         print("发生错误: \(error.localizedDescription)")
///     }
/// }
/// ```
public enum BatteryManagerError: Error {
    // 蓝牙相关错误
    /// 蓝牙已关闭错误
    case bluetoothPoweredOff
    
    /// 蓝牙未授权错误
    case bluetoothUnauthorized
    
    /// 蓝牙不可用错误
    case bluetoothUnavailable(reason: String?)
    
    /// 连接失败错误
    case connectionFailed(reason: String?)

    // 通信相关错误
    /// 超时错误
    case timeout
    
    /// CRC 校验不匹配错误
    case crcMismatch
    
    /// 命令执行失败错误
    case commandFailed(code: UInt8, message: String?)

    // 数据相关错误
    /// 数据解析错误
    case parseError(reason: String?)
    
    /// 无效参数错误
    case invalidParameter(reason: String?)

    // 业务错误
    /// 设备未连接错误
    case deviceNotConnected
    
    /// 设备休眠错误
    case deviceSleeping

    // 底层外设错误封装
    /// 外设错误包装
    case peripheralError(Error)
}

extension BatteryManagerError: LocalizedError {
    /// 错误的本地化描述
    public var errorDescription: String? {
        switch self {
        case .bluetoothPoweredOff:
            return "蓝牙尚未开启。请在系统设置中打开蓝牙并重试。"
        case .bluetoothUnauthorized:
            return "应用未被授权使用蓝牙。请在系统隐私设置中授予权限。"
        case .bluetoothUnavailable(let reason):
            if let r = reason { return "蓝牙不可用：\(r)" }
            return "蓝牙不可用。"
        case .connectionFailed(let reason):
            if let r = reason { return "连接失败：\(r)" }
            return "连接失败。"
        case .timeout:
            return "通信超时。请检查设备连接并重试。"
        case .crcMismatch:
            return "通信数据 CRC 校验失败，收到的数据可能已损坏。"
        case .commandFailed(let code, let message):
            if let m = message { return "命令执行失败（code=\(code)）：\(m)" }
            return "命令执行失败（code=\(code)）。"
        case .parseError(let reason):
            if let r = reason { return "数据解析失败：\(r)" }
            return "数据解析失败。"
        case .invalidParameter(let reason):
            if let r = reason { return "无效参数：\(r)" }
            return "无效参数。"
        case .deviceNotConnected:
            return "设备未连接。请先连接设备后重试。"
        case .deviceSleeping:
            return "设备处于休眠状态，无法执行操作。"
        case .peripheralError(let err):
            return "外设错误：\(err.localizedDescription)"
        }
    }

    /// 错误的根本原因描述
    public var failureReason: String? {
        switch self {
        case .bluetoothUnavailable(let reason): return reason
        case .connectionFailed(let reason): return reason
        case .commandFailed(_, let message): return message
        case .parseError(let reason): return reason
        case .invalidParameter(let reason): return reason
        case .peripheralError(let err): return err.localizedDescription
        default: return nil
        }
    }

    /// 错误恢复建议
    public var recoverySuggestion: String? {
        switch self {
        case .bluetoothPoweredOff:
            return "请在 iOS 设置 -> 蓝牙 中开启蓝牙。"
        case .bluetoothUnauthorized:
            return "前往 设置 -> 隐私 与安全 -> 蓝牙，允许应用使用蓝牙。"
        case .timeout:
            return "请检查设备距离与电量，稍后重试。"
        case .crcMismatch:
            return "请重试操作；若问题持续存在，请检查设备固件或通信质量。"
        case .deviceNotConnected:
            return "请先连接设备，然后重试该操作。"
        case .deviceSleeping:
            return "唤醒设备或等待设备恢复后重试。"
        default:
            return nil
        }
    }
}