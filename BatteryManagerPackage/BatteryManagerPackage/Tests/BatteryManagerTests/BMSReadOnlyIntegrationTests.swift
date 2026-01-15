import XCTest
import Combine
import CoreBluetooth
@testable import BatteryManager

final class BMSReadOnlyIntegrationTests: XCTestCase {

    private var sdk: BatteryManagerSDK!
    private var cancellables: Set<AnyCancellable> = []

    override func setUp() {
        super.setUp()
        sdk = BatteryManagerSDK()
    }

    override func tearDown() {
       print("🧪 测试清理开始...")
    // 清理所有订阅
    cancellables.removeAll()
    
    // ✅ 确保断开连接
    if let device = sdk.discoveredDevices.first(where: { $0.peripheral.state == .connected }) {
        sdk.disconnect(device)
    }
    
    // 释放 SDK
    sdk = nil
    
    // ✅ 等待一下确保异步清理完成
    Thread.sleep(forTimeInterval: 0.5)
    
    print("✅ 测试清理完成")
    super.tearDown()
    }

    func testReadOnlyRegistersFromRealDevice() async throws {
        // 等待蓝牙状态为 .poweredOn
        let stateExpectation = expectation(description: "蓝牙状态更新")
        
        if sdk.bluetoothManager.state == .poweredOn {
            stateExpectation.fulfill()
        } else {
            sdk.bluetoothManager.statePublisher
                .sink { [weak self] state in
                    guard let self = self else { return }
                    print("蓝牙状态: \(state)")
                    if state == .poweredOn {
                        stateExpectation.fulfill()
                    }
                }
                .store(in: &cancellables)
        }
        
        await fulfillment(of: [stateExpectation], timeout: 10.0)
        guard sdk.bluetoothManager.state == .poweredOn else {
            throw XCTSkip("蓝牙未就绪，跳过测试")
        }
        
        // 获取设备标识
        let env = ProcessInfo.processInfo.environment
        let nameFilter = env["BMS_REAL_DEVICE_NAME"]
        let prefix = env["BMS_REAL_DEVICE_PREFIX"] ?? "JBo"
        try XCTSkipUnless(nameFilter != nil || !prefix.isEmpty, "未配置真实设备标识，跳过连通性测试")
        
        // 扫描设备
        let foundExpectation = expectation(description: "发现目标设备")
        var targetDevice: BluetoothDevice?
        var hasFulfilled = false
        
        let scanId = sdk.scanForDevices(timeout: 12.0) { [weak self] devices in
            guard let self = self else { return }
            for d in devices {
                print("扫描到设备:", d.name ?? "<nil>", "RSSI:", d.rssi ?? 0, "id:", d.id)
                let matchesFilter = nameFilter.map { d.name == $0 } ?? (d.name?.hasPrefix(prefix) ?? false)
                
                if matchesFilter {
                    targetDevice = d
                    if !hasFulfilled {
                        hasFulfilled = true
                        foundExpectation.fulfill()
                    }
                }
            }
        }
        await fulfillment(of: [foundExpectation], timeout: 15.0)
        if let id = scanId { sdk.cancelScan(id) }
        guard let device = targetDevice else { throw XCTSkip("未找到匹配设备") }
        
        // 连接设备
        let connectExpectation = expectation(description: "设备已连接")
        var connectionSuccess = false
        
        sdk.connectionPublisher
            .sink { [weak self] (dev, connected) in
                guard let self = self else { return }
                print("设备连接状态: \(dev.name ?? "N/A"), 连接状态: \(connected)")
                if dev.id == device.id, connected {
                    connectionSuccess = true
                    connectExpectation.fulfill()
                }
            }
            .store(in: &cancellables)
        
        sdk.connect(device)
    await fulfillment(of: [connectExpectation], timeout: 20.0)
    XCTAssertTrue(connectionSuccess, "设备连接失败")
    
    // ✅ 直接等待服务创建完成,而不是等待特征就绪
    let serviceReadyExpectation = expectation(description: "读服务就绪")
    
    // 轮询检查服务是否创建
    Task {
        for _ in 0..<60 {  // 最多等待6秒
            if sdk.readService != nil {
                print("✅ 检测到 readService 已创建")
                serviceReadyExpectation.fulfill()
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)  // 100ms
        }
    }
    
    await fulfillment(of: [serviceReadyExpectation], timeout: 10.0)
    guard let read = sdk.readService else {
        XCTFail("读服务创建失败")
        return
    }
        
        // 读取只读寄存器 BatteryPackInfo
        let pack = try await read.readBatteryPackInfo()
        
        // 📊 详细数据输出
        print("\n" + String(repeating: "=", count: 60))
        print("📊 电池包详细数据输出")
        print(String(repeating: "=", count: 60))
        
        print("\n🔋 基本信息:")
        if let version = pack.softwareVersion {
            print("  软件版本: \(version.description)")
        } else {
            print("  软件版本: N/A")
        }
        print("  BMS 状态: \(pack.bmsStatus)")
        print("  电池类型: N/A")
        
        print("\n🌡️ 温度数据:")
        print("  原始值: \(pack.temperature ?? 0)")
        print("  范围检查: -40~120°C")
        
        print("\n⚡ 电流数据:")
        print("  充电电流 (mA): \(pack.chargeCurrent_tenthA)")
        print("  放电电流 (mA): \(pack.dischargeCurrent_tenthA)")
        
        print("\n🔌 电压数据:")
        print("  原始电芯电压数组长度: \(pack.cellVoltages.count)")
        print("  原始值 (0.01V单位): \(pack.cellVoltages)")
        
        let voltagesV = pack.cellVoltages.map { DataConverter.voltageV(from: $0) }
        print("  转换后电芯电压 (V):")
        for (i, v) in voltagesV.enumerated() {
            print("    电芯\(i+1): \(String(format: "%.3f", v))V (原始值: \(pack.cellVoltages[i]))")
        }
        
        let totalV = voltagesV.reduce(0, +)
        print("  总电压: \(String(format: "%.3f", totalV))V")
        
        print("\n📍 其他信息:")
        print("  SOC: \(pack.stateOfCharge)%")
        if let mac = pack.macAddress {
            print("  MAC 地址: \(mac)")
        }
        
        print(String(repeating: "=", count: 60) + "\n")
        
        // 数据校验
        print("🔍 数据校验:")
        
        // SOC 检查
        let socOk = (0...100).contains(pack.stateOfCharge)
        print("  ✓ SOC 应在 0~100: \(socOk ? "✅" : "❌") (实际: \(pack.stateOfCharge))")
        XCTAssert(socOk, "SOC 应在 0~100")
        
        // 温度检查
        if let temp = pack.temperature {
            let tempOk = (-40...120).contains(temp)
            print("  ✓ 温度应在 -40~120°C: \(tempOk ? "✅" : "❌") (实际: \(temp)°C)")
            XCTAssert(tempOk, "温度应在可接受范围内")
        } else {
            print("  ⚠️ 温度为空")
        }
        
        // 电压检查
        XCTAssertFalse(voltagesV.isEmpty, "应至少有一个电芯电压")
        var voltageCheckPass = true
        for (i, v) in voltagesV.enumerated() {
            let inRange = (0.0...5.0).contains(v)
            print("  ✓ 电芯\(i+1) 应在 0~5V: \(inRange ? "✅" : "❌") (实际: \(String(format: "%.3f", v))V)")
            if !inRange {
                voltageCheckPass = false
            }
            XCTAssert(inRange, "单体电压应在 0~5V")
        }
        
        // MAC 地址检查
        if let mac = pack.macAddress {
            let parts = mac.split(separator: ":")
            let macOk = parts.count == 6
            print("  ✓ MAC 地址格式: \(macOk ? "✅" : "❌") (分段数: \(parts.count))")
            XCTAssertEqual(parts.count, 6, "MAC 应为 6 字节")
        }
        
        // 写服务检查 - 只读测试不应创建写服务
        let writeServiceNil = sdk.writeService == nil
        print("  ✓ 写服务应为 nil: \(writeServiceNil ? "✅" : "❌")")
        XCTAssertNil(sdk.writeService, "集成测试仅验证只读，不应创建写服务")
        
        // 软件版本检查
        let versionOk = pack.softwareVersion != nil
        print("  ✓ 软件版本应存在: \(versionOk ? "✅" : "❌")")
        XCTAssertNotNil(pack.softwareVersion, "应能解析软件版本")
        
        print("\n✅ 所有检查完成！\n")
    }
}
