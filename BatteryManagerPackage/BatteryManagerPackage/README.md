# BatteryManager

一个用于通过蓝牙通信管理和监控电池组的 Swift 库。该库提供了与电池管理系统 (BMS) 通过标准协议进行读写操作的完整解决方案。

## 功能特性

- **蓝牙集成**: 与 CoreBluetooth 无缝集成，用于连接 BMS 设备
- **协议支持**: 完整实现 BMS 通信协议
- **响应式编程**: 使用 Combine 框架进行响应式数据处理
- **电池监控**: 对电池参数（电压、电流、温度等）进行实时监控
- **配置管理**: 能够配置 BMS 参数，如放电电压、充电电流等
- **安全检查**: 对值进行全面验证，防止危险配置
- **单元测试**: 广泛的单元和集成测试确保可靠运行

## 系统要求

- iOS 13.0+ / macOS 10.15+
- Xcode 11.0+
- Swift 5.0+

## 安装

### Swift Package Manager

将以下依赖项添加到您的 `Package.swift` 文件中：

```swift
dependencies: [
    .package(url: "https://github.com/yourusername/BatteryManager.git", from: "1.0.0")
]
```

然后将产品添加到您的目标中：

```swift
targets: [
    .target(
        name: "YourApp",
        dependencies: ["BatteryManager"]),
]
```

### 手动安装

1. 克隆或下载仓库
2. 将源文件添加到您的 Xcode 项目中
3. 确保文件添加到您的目标中

## 快速入门

以下是一个简单的示例，帮助您开始使用 BatteryManager：

```swift
import BatteryManager
import Combine

class BatteryViewController: UIViewController {
    private var batteryManager: BatteryManagerSDK!
    private var cancellables: Set<AnyCancellable> = []
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        batteryManager = BatteryManagerSDK()
        
        // 监听蓝牙状态变化
        batteryManager.bluetoothManager.statePublisher
            .sink { state in
                print("蓝牙状态: \(state)")
            }
            .store(in: &cancellables)
        
        // 扫描设备
        batteryManager.scanForDevices(timeout: 10.0) { devices in
            for device in devices {
                print("发现设备: \(device.name ?? "未知")")
                
                // 连接到发现的第一个设备
                self.batteryManager.connect(device)
                
                // 监听连接事件
                self.batteryManager.connectionPublisher
                    .sink { device, isConnected in
                        if isConnected {
                            print("已连接到: \(device.name ?? "未知")")
                            
                            // 读取电池包信息
                            Task {
                                do {
                                    let pack = try await self.batteryManager.readService?.readBatteryPackInfo()
                                    
                                    if let pack = pack {
                                        print("电池电压: \(pack.totalVoltageV) V")
                                        print("SoC: \(pack.stateOfCharge)%")
                                        print("温度: \(pack.temperature ?? 0) °C")
                                    }
                                } catch {
                                    print("读取电池数据错误: \(error)")
                                }
                            }
                        }
                    }
                    .store(in: &self.cancellables)
            }
        }
    }
    
    deinit {
        // 清理
        cancellables.removeAll()
        batteryManager = nil
    }
}
```

## 使用方法

### 基本操作

1. **初始化 SDK**

```swift
let batteryManager = BatteryManagerSDK()
```

2. **等待蓝牙就绪**

```swift
// 等待蓝牙开启
if batteryManager.bluetoothManager.state == .poweredOn {
    // 准备扫描/连接
} else {
    // 监听状态变化
    batteryManager.bluetoothManager.statePublisher
        .sink { state in
            if state == .poweredOn {
                // 现在可以扫描/连接
            }
        }
        .store(in: &cancellables)
}
```

3. **扫描设备**

```swift
let scanId = batteryManager.scanForDevices(timeout: 10.0) { devices in
    // 处理发现的设备
    for device in devices {
        print("设备: \(device.name ?? "未知") - RSSI: \(device.rssi ?? 0)")
    }
}

// 如需要取消扫描
batteryManager.cancelScan(scanId)
```

4. **连接设备**

```swift
batteryManager.connect(device)

// 监控连接状态
batteryManager.connectionPublisher
    .sink { device, isConnected in
        if isConnected {
            print("已连接到 \(device.name ?? "未知")")
        } else {
            print("与 \(device.name ?? "未知") 断开连接")
        }
    }
    .store(in: &cancellables)
```

5. **读取电池数据**

```swift
Task {
    do {
        let pack = try await batteryManager.readService?.readBatteryPackInfo()
        
        if let pack = pack {
            print("软件版本: \(pack.softwareVersion?.description ?? "N/A")")
            print("BMS 状态: \(pack.bmsStatus)")
            print("SoC: \(pack.stateOfCharge)%")
            print("温度: \(pack.temperature ?? 0)°C")
            print("充电电流: \(pack.chargeCurrentA) A")
            print("放电电流: \(pack.dischargeCurrentA) A")
            print("总电压: \(pack.totalVoltageV) V")
            print("MAC 地址: \(pack.macAddress ?? "N/A")")
        }
    } catch {
        print("读取电池数据错误: \(error)")
    }
}
```

6. **写入配置值**

```swift
Task {
    do {
        // 写入最小放电电压 (25.0V = 250 in 0.1V 单位)
        try await batteryManager.writeService?.writeRegister(address: 0x001D, value: 250)
        print("最小放电电压更新成功")
    } catch {
        print("更新最小放电电压失败: \(error)")
    }
}
```

### 可用寄存器

根据 BMS 协议，以下寄存器可用于读取/写入：

| 地址 | 名称 | 访问 | 描述 |
|------|------|------|------|
| 0x0000 | 软件版本 | R | 固件版本信息 |
| 0x0001 | BMS 状态 | R | 操作状态标志 |
| 0x0004 | 温度 | R | 当前温度 (°C) |
| 0x0005 | 电量状态 | R | 电池充电百分比 (0-100%) |
| 0x0006 | 充电电流 | R | 充电电流 (0.1A 单位) |
| 0x0007 | 放电电流 | R | 放电电流 (0.1A 单位) |
| 0x0008-0x000C | 电芯电压 | R | 各个电芯电压 (0.01V 单位) |
| 0x0010 | 电芯容量 | R | 电池容量 (mAh) |
| 0x001C | 蓝牙锁定状态 | R/W | 蓝牙锁定状态 (0x0059 = 已锁定) |
| 0x001D | 最小放电电压 | R/W | 最小放电电压 (0.1V 单位) |
| 0x001E | 最大充电电流 | R/W | 最大充电电流 (0.1A 单位) |
| 0x001F | 最大放电电流 | R/W | 最大放电电流 (0.1A 单位) |
| 0x0020 | 最大放电温度 | R/W | 最大放电温度 (°C) |
| 0x0021 | 最大充电温度 | R/W | 最大充电温度 (°C) |

## 协议规范

该库实现了基于 UART-over-蓝牙的自定义 BMS 通信协议。该协议支持对各种 BMS 寄存器进行读取和写入操作。

### 读命令格式
```
[开始][ID 高][ID 低][命令][地址 高][地址 低][0x00][长度][CRC15][CRC7]
  0x7E
```

其中:
- 开始: 固定值 0x7E
- ID: 用于跟踪响应的命令 ID
- 命令: 命令类型 (0x03 表示读取)
- 地址: 要读取的寄存器地址
- 长度: 要读取的寄存器数量
- CRC: 错误检查码

### 写命令格式
```
[开始][ID 高][ID 低][命令][地址 高][地址 低][0x00][计数][数据 高][数据 低][CRC15][CRC7]
  0x7E
```

其中:
- 开始: 固定值 0x7E
- ID: 用于跟踪响应的命令 ID
- 命令: 命令类型 (0x06 表示写入)
- 地址: 要写入的寄存器地址
- 计数: 要写入的寄存器数量
- 数据: 要写入寄存器的值
- CRC: 错误检查码

### 响应格式
```
[开始][ID 高][ID 低][回复命令][状态][长度][数据...][CRC15][CRC7]
  0x9A
```

其中:
- 开始: 固定值 0x9A
- 状态: 0x59 表示成功, 0x95 表示失败
- 长度: 响应数据长度
- 数据: 实际读取的寄存器值

## 测试

运行测试:

1. 在 Xcode 中打开项目
2. 按 `Cmd+U` 运行所有测试，或
3. 选择特定测试类运行个别测试

该库包含:
- 核心逻辑的单元测试
- 服务的模拟测试
- 真实硬件通信的集成测试

## 贡献

1. Fork 仓库
2. 创建功能分支 (`git checkout -b feature/awesome-feature`)
3. 提交更改 (`git commit -m 'Add awesome feature'`)
4. 推送到分支 (`git push origin feature/awesome-feature`)
5. 创建拉取请求 (Pull Request)

## 许可证

该项目根据 MIT 许可证授权 - 详情请参阅 LICENSE 文件。

## 支持

如果您遇到任何问题，请在该仓库的 Issues 部分提交错误报告。如需额外支持，请联系维护人员。