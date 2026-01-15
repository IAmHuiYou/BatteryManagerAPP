# BatteryManager API 文档

## 概述

BatteryManager 是一个用于与电池管理系统 (BMS) 进行蓝牙通信的 Swift 库。它提供了扫描、连接、读取和写入 BMS 设备的完整功能。

## 模块结构

### 主要模块

- **BatteryManagerSDK**: 主要的 SDK 类，提供与 BMS 通信的核心功能
- **BluetoothManager**: 负责底层蓝牙通信的管理器
- **BMSReadService**: 用于从 BMS 读取数据的服务
- **BMSWriteService**: 用于向 BMS 写入数据的服务
- **BatteryPackData**: 电池包数据模型
- **BMSRegister**: BMS 寄存器地址定义
- **DataConverter**: 数据转换工具
- **BatteryManagerError**: 错误定义

## 核心 API

### BatteryManagerSDK

`BatteryManagerSDK` 是库的主入口点，提供了以下主要功能：

- 扫描和连接 BMS 设备
- 读取电池数据
- 写入配置参数
- 监控电池状态

#### 初始化

```swift
let batteryManager = BatteryManagerSDK()
```

#### 扫描设备

```swift
let scanId = batteryManager.scanForDevices(timeout: 10.0) { devices in
    print("发现 \(devices.count) 个设备")
    // 连接到第一个设备
    if let device = devices.first {
        batteryManager.connect(device)
    }
}
```

#### 读取电池数据

```swift
Task {
    do {
        let pack = try await batteryManager.readService?.readBatteryPackInfo()
        print("电池电压: \(pack?.totalVoltageV ?? 0) V")
    } catch {
        print("读取错误: \(error)")
    }
}
```

### BMSReadService

`BMSReadService` 提供了多种读取方法：

- `readRegister(address:)`: 读取单个寄存器
- `readRegisters(startAddress:count:)`: 读取连续寄存器范围
- `readBatteryPackInfo()`: 读取完整电池包信息
- `readBatteryPackName()`: 读取电池包名称
- `readBatteryPackModel()`: 读取电池包型号
- `readBatteryPackIdentifier()`: 读取电池包标识符

### BMSWriteService

`BMSWriteService` 提供了写入方法：

- `writeRegister(address:value:)`: 写入单个寄存器
- `writeRegisters(startAddress:values:)`: 写入多个寄存器

## 生成文档

### 使用 Xcode 生成文档

1. 打开项目 `BatteryManagerPackage.xcodeproj`
2. 选择菜单 `Product` → `Build Documentation`
3. Xcode 将分析所有公共 API 并生成文档
4. 文档将在文档窗口中显示

### 使用 DocC 生成文档

如果要生成静态 DocC 文档，可以使用以下命令：

```bash
# 构建文档
xcodebuild docbuild -scheme BatteryManager-Package \
    -destination generic/platform=iOS \
    -derivedDataPath /tmp/docbuild \
    OTHER_DOCC_FLAGS="--transform-for-static-hosting --hosting-base-path BatteryManager --output-dir ./docs"

# 文档将生成在当前目录下的 docs 文件夹中
```

## 错误处理

库使用 `BatteryManagerError` 枚举来表示各种错误情况，包括：

- 蓝牙相关错误（`bluetoothPoweredOff`, `bluetoothUnauthorized` 等）
- 通信错误（`timeout`, `crcMismatch` 等）
- 数据错误（`parseError`, `invalidParameter` 等）
- 业务错误（`deviceNotConnected`, `deviceSleeping` 等）

## 数据模型

### BatteryPackData

`BatteryPackData` 结构体包含电池包的完整信息，包括：

- 基本信息（软件版本、BMS 状态、温度、电量等）
- 电流数据（充电电流、放电电流）
- 电压数据（各电芯电压、总电压）
- 配置参数（锁定状态、电压电流限制等）

### BMSStatus

`BMSStatus` 是一个 OptionSet，表示 BMS 的各种状态位，包括：

- `dischargeOverTemp`: 放电过温
- `deepOverDischarge`: 深度过放
- `lowVoltage`: 低电压
- 以及其他状态位

## 使用示例

### 完整的使用流程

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
                
                // 连接到第一个设备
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

## 协议规范

库实现了基于 UART-over-蓝牙的自定义 BMS 通信协议，支持对各种 BMS 寄存器进行读取和写入操作。