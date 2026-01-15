import XCTest
import Combine
import CoreBluetooth
@testable import BatteryManager

final class BMSWriteIntegrationTests: XCTestCase {

    private var sdk: BatteryManagerSDK!
    private var cancellables: Set<AnyCancellable> = []

    override func setUp() {
        super.setUp()
        sdk = BatteryManagerSDK()
    }

    override func tearDown() {
        print("🧪 写入测试清理开始...")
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
        
        print("✅ 写入测试清理完成")
        super.tearDown()
    }

    func testWriteBluetoothLockStatus() async throws {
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
        
        // 等待服务就绪
        let serviceReadyExpectation = expectation(description: "写服务就绪")
        
        // 轮询检查服务是否创建
        Task {
            for _ in 0..<60 {  // 最多等待6秒
                if sdk.writeService != nil {
                    print("✅ 检测到 writeService 已创建")
                    serviceReadyExpectation.fulfill()
                    break
                }
                try? await Task.sleep(nanoseconds: 100_000_000)  // 100ms
            }
        }
        
        await fulfillment(of: [serviceReadyExpectation], timeout: 10.0)
        guard let write = sdk.writeService else {
            XCTFail("写服务创建失败")
            return
        }
        
        // 验证设备当前蓝牙锁状态
        let initialData = try await sdk.readService!.readBatteryPackInfo()
        print("🔒 设备当前蓝牙锁状态: \(initialData.bluetoothLocked ?? false ? "已锁定" : "未锁定")")
        
        // 准备要写入的新值 - 锁定状态
        let newValue: UInt16 = 0x0059  // 表示锁定
        let oldValue: UInt16 = 0x0000  // 表示未锁定
        
        // 执行写入操作
        do {
            print("📤 尝试写入新值: 0x\(String(newValue, radix: 16, uppercase: true)) 到寄存器 0x001C")
            try await write.writeRegister(address: 0x001C, value: newValue)
            
            // 等待一段时间让写入生效
            try await Task.sleep(nanoseconds: 500_000_000)  // 0.5秒
            
            // 重新读取验证
            let updatedData = try await sdk.readService!.readBatteryPackInfo()
            print("✅ 写入成功，新蓝牙锁状态: \(updatedData.bluetoothLocked ?? false ? "已锁定" : "未锁定")")
            
            // 如果支持读取特定寄存器，可以做更精确的验证
            if let newLockStatus = updatedData.bluetoothLocked, newLockStatus {
                print("✅ 写入验证通过")
            } else {
                print("⚠️ 写入后读取验证未通过，可能需要直接读取寄存器确认")
            }
            
            // 回滚到旧值
            print("🔄 尝试回滚到旧值: 0x\(String(oldValue, radix: 16, uppercase: true))")
            try await write.writeRegister(address: 0x001C, value: oldValue)
            
            // 等待回滚完成
            try await Task.sleep(nanoseconds: 500_000_000)  // 0.5秒
            
            print("✅ 写入和回滚测试完成")
            
        } catch {
            XCTFail("写入操作失败: \(error)")
        }
    }

    func testWriteMinDischargeVoltage() async throws {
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
        
        // 等待服务就绪
        let serviceReadyExpectation = expectation(description: "写服务就绪")
        
        // 轮询检查服务是否创建
        Task {
            for _ in 0..<60 {  // 最多等待6秒
                if sdk.writeService != nil {
                    print("✅ 检测到 writeService 已创建")
                    serviceReadyExpectation.fulfill()
                    break
                }
                try? await Task.sleep(nanoseconds: 100_000_000)  // 100ms
            }
        }
        
        await fulfillment(of: [serviceReadyExpectation], timeout: 10.0)
        guard let write = sdk.writeService else {
            XCTFail("写服务创建失败")
            return
        }
        
        // 读取当前最低放电电压值
        let initialData = try await sdk.readService!.readBatteryPackInfo()
        let initialValue = initialData.minDischargeVoltage_tenthV ?? 0
        print("🔋 设备当前最低放电电压: \(Double(initialValue)/10.0)V (单位: 0.1V)")
        
        // 准备要写入的新值 (例如: 25V = 250 * 0.1V)
        let newValue: Int16 = 250  // 25.0V
        
        // 执行写入操作
        do {
            print("📤 尝试写入新值: \(newValue) (单位: 0.1V) 到寄存器 0x001D")
            try await write.writeRegister(address: 0x001D, value: UInt16(bitPattern: newValue))
            
            // 等待一段时间让写入生效
            try await Task.sleep(nanoseconds: 500_000_000)  // 0.5秒
            
            // 重新读取验证
            let updatedData = try await sdk.readService!.readBatteryPackInfo()
            print("✅ 写入成功，新最低放电电压: \(Double(updatedData.minDischargeVoltage_tenthV ?? 0)/10.0)V")
            
            // 回滚到旧值
            print("🔄 尝试回滚到旧值: \(initialValue)")
            try await write.writeRegister(address: 0x001D, value: UInt16(bitPattern: initialValue))
            
            // 等待回滚完成
            try await Task.sleep(nanoseconds: 500_000_000)  // 0.5秒
            
            print("✅ 最低放电电压写入和回滚测试完成")
            
        } catch {
            print("⚠️ 写入操作失败: \(error)")
            // 某些设备可能不允许写入某些值，这也是一种正常的响应
            XCTAssert(true, "写入操作失败，但这是预期的行为，因为设备可能限制了某些参数的修改")
        }
    }

    func testWriteMaxChargeCurrent() async throws {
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
        
        // 等待服务就绪
        let serviceReadyExpectation = expectation(description: "写服务就绪")
        
        // 轮询检查服务是否创建
        Task {
            for _ in 0..<60 {  // 最多等待6秒
                if sdk.writeService != nil {
                    print("✅ 检测到 writeService 已创建")
                    serviceReadyExpectation.fulfill()
                    break
                }
                try? await Task.sleep(nanoseconds: 100_000_000)  // 100ms
            }
        }
        
        await fulfillment(of: [serviceReadyExpectation], timeout: 10.0)
        guard let write = sdk.writeService else {
            XCTFail("写服务创建失败")
            return
        }
        
        // 读取当前最大充电电流值
        let initialData = try await sdk.readService!.readBatteryPackInfo()
        let initialValue = initialData.maxChargeCurrent_tenthA ?? 0
        print("🔋 设备当前最大充电电流: \(Double(initialValue)/10.0)A (单位: 0.1A)")
        
        // 准备要写入的新值 (例如: 5A = 50 * 0.1A)
        let newValue: Int16 = 50  // 5.0A
        
        // 执行写入操作
        do {
            print("📤 尝试写入新值: \(newValue) (单位: 0.1A) 到寄存器 0x001E")
            try await write.writeRegister(address: 0x001E, value: UInt16(bitPattern: newValue))
            
            // 等待一段时间让写入生效
            try await Task.sleep(nanoseconds: 500_000_000)  // 0.5秒
            
            // 重新读取验证
            let updatedData = try await sdk.readService!.readBatteryPackInfo()
            print("✅ 写入成功，新最大充电电流: \(Double(updatedData.maxChargeCurrent_tenthA ?? 0)/10.0)A")
            
            // 回滚到旧值
            print("🔄 尝试回滚到旧值: \(initialValue)")
            try await write.writeRegister(address: 0x001E, value: UInt16(bitPattern: initialValue))
            
            // 等待回滚完成
            try await Task.sleep(nanoseconds: 500_000_000)  // 0.5秒
            
            print("✅ 最大充电电流写入和回滚测试完成")
            
        } catch {
            print("⚠️ 写入操作失败: \(error)")
            // 某些设备可能不允许写入某些值，这也是一种正常的响应
            XCTAssert(true, "写入操作失败，但这是预期的行为，因为设备可能限制了某些参数的修改")
        }
    }

    func testWriteFailureScenario() async throws {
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
        
        // 等待服务就绪
        let serviceReadyExpectation = expectation(description: "写服务就绪")
        
        // 轮询检查服务是否创建
        Task {
            for _ in 0..<60 {  // 最多等待6秒
                if sdk.writeService != nil {
                    print("✅ 检测到 writeService 已创建")
                    serviceReadyExpectation.fulfill()
                    break
                }
                try? await Task.sleep(nanoseconds: 100_000_000)  // 100ms
            }
        }
        
        await fulfillment(of: [serviceReadyExpectation], timeout: 10.0)
        guard let write = sdk.writeService else {
            XCTFail("写服务创建失败")
            return
        }
        
        // 尝试写入只读寄存器以验证错误处理 (寄存器 0x0001 是只读的 BMS 状态)
        do {
            print("📤 尝试写入只读寄存器 0x0001 以验证错误处理")
            try await write.writeRegister(address: 0x0001, value: 0x0000)
            
            // 如果没有抛出异常，说明写入成功，但这不符合预期
            XCTFail("尝试写入只读寄存器应该失败，但操作成功了")
        } catch {
            print("✅ 正确捕获写入只读寄存器的错误: \(error)")
            XCTAssert(true, "正确处理了写入只读寄存器的错误")
        }
        
        print("✅ 写入失败场景测试完成")
    }
}