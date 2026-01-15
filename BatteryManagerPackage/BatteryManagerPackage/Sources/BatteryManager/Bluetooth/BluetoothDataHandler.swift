//
//  BluetoothDataHandler.swift
//  BatteryManager
//
//  安全版本，解决 retain 循环与 signal 6
//

import Foundation
import CoreBluetooth
import Combine

// MARK: - BluetoothDataChannel

protocol BluetoothDataChannel: AnyObject {
    var dataReceivedPublisher: PassthroughSubject<(CBPeripheral, CBCharacteristic, Data), Never> { get }
    func write(_ peripheral: CBPeripheral, data: Data, withResponse: Bool)
}

extension BluetoothManager: BluetoothDataChannel {}

// MARK: - 错误类型 & 内部命令

public enum BluetoothDataHandlerError: Error {
    case peripheralNotReady
    case writeFailed
    case timeout
    case cancelled
}

fileprivate class _Command {
    let id: UUID
    let data: Data
    let expectedLength: Int?
    let timeout: TimeInterval
    // ❌ 移除这行 - 我们不需要 handler 引用
    // weak var handler: BluetoothDataHandler?
    let promise: (Result<Data, Error>) -> Void
    var timer: DispatchSourceTimer?
    var buffer = Data()
    var isCompleted = false

    init(data: Data, expectedLength: Int?, timeout: TimeInterval, promise: @escaping (Result<Data, Error>) -> Void) {
        self.id = UUID()
        self.data = data
        self.expectedLength = expectedLength
        self.timeout = timeout
        self.promise = promise
    }
    
    deinit {
        timer?.cancel()
    }
}

// MARK: - BluetoothDataHandler

public final class BluetoothDataHandler {

    private weak var channel: BluetoothDataChannel?
    private weak var peripheral: CBPeripheral?
    private let readCharacteristic: CBCharacteristic
    private let writeCharacteristic: CBCharacteristic

    private let queue = DispatchQueue(label: "com.jbo.bluetooth.datahandler")
    private var commands: [_Command] = []
    private var currentCommand: _Command? = nil
    private var lastSendDate: Date? = nil
    private let minSendInterval: TimeInterval = 0.010
    private var subs = Set<AnyCancellable>()

    public convenience init(manager: BluetoothManager, peripheral: CBPeripheral, readCharacteristic: CBCharacteristic, writeCharacteristic: CBCharacteristic) {
        self.init(channel: manager, peripheral: peripheral, readCharacteristic: readCharacteristic, writeCharacteristic: writeCharacteristic)
    }

    init(channel: BluetoothDataChannel, peripheral: CBPeripheral, readCharacteristic: CBCharacteristic, writeCharacteristic: CBCharacteristic) {
        self.channel = channel
        self.peripheral = peripheral
        self.readCharacteristic = readCharacteristic
        self.writeCharacteristic = writeCharacteristic

        channel.dataReceivedPublisher
            .receive(on: queue)
            .sink { [weak self, weak peripheral] (p, characteristic, data) in
                guard let self = self,
                      let peripheral = peripheral,
                      p.identifier == peripheral.identifier,
                      characteristic.uuid == self.readCharacteristic.uuid else { 
                    return 
                }
                self.handleIncoming(data: data)
            }
            .store(in: &subs)
    }

    // MARK: - Public API

    public func enqueueCommand(data: Data, expectedResponseLength: Int? = nil, timeout: TimeInterval = 0.5) -> AnyPublisher<Data, Error> {
        let subject = PassthroughSubject<Data, Error>()
        
        queue.async { [weak self] in
            guard let self = self else {
                subject.send(completion: .failure(BluetoothDataHandlerError.cancelled))
                return
            }
            
            weak var weakSubject = subject
            let cmd = _Command(data: data, expectedLength: expectedResponseLength, timeout: timeout) { result in
                DispatchQueue.main.async {
                    guard let subject = weakSubject else { return }
                    switch result {
                    case .success(let data):
                        subject.send(data)
                        subject.send(completion: .finished)
                    case .failure(let error):
                        subject.send(completion: .failure(error))
                    }
                }
            }
            
            self.commands.append(cmd)
            self.processNextIfNeeded()
        }
        
        return subject.eraseToAnyPublisher()
    }

    // ✅ cancelAll 应该是同步的,不要用 queue.async
    public func cancelAll() {
        // 注意:这个方法可能在 deinit 的 queue.sync 中被调用
        // 所以这里不能再用 queue.async,否则会死锁
        if let cur = currentCommand {
            cur.timer?.cancel()
            cur.promise(.failure(BluetoothDataHandlerError.cancelled))
            cur.isCompleted = true
            currentCommand = nil
        }
        for c in commands {
            c.promise(.failure(BluetoothDataHandlerError.cancelled))
            c.isCompleted = true
        }
        commands.removeAll()
    }

    // ✅ 只有一个 deinit,在 cancelAll() 之后
    deinit {
        print("🗑️ BluetoothDataHandler deinit - subs count: \(subs.count)")
        print("🗑️ Current command: \(currentCommand != nil)")
        print("🗑️ Pending commands: \(commands.count)")
        
        queue.sync {
            cancelAll()
        }
        subs.removeAll()
    }

    // MARK: - Internal processing

    private func processNextIfNeeded() {
        guard currentCommand == nil, !commands.isEmpty else { return }
        let next = commands.removeFirst()
        currentCommand = next

        let now = Date()
        var delay: TimeInterval = 0
        if let last = lastSendDate {
            let diff = now.timeIntervalSince(last)
            if diff < minSendInterval { delay = minSendInterval - diff }
        }

        if delay > 0 {
            queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.performSend(command: next)
            }
        } else {
            performSend(command: next)
        }
    }

    private func performSend(command: _Command) {
         guard let channel = channel, let peripheral = peripheral else {
        print("❌ [performSend] channel 或 peripheral 为 nil")
        command.timer?.cancel()
        if !command.isCompleted {
            command.isCompleted = true
            command.promise(.failure(BluetoothDataHandlerError.peripheralNotReady))
        }
        finishCurrentCommand()
        return
    }

    print("📤 [performSend] 发送数据: \(command.data.hexString), 期望长度: \(command.expectedLength ?? -1)")
    lastSendDate = Date()
    channel.write(peripheral, data: command.data, withResponse: true)

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + command.timeout)
        
        let commandId = command.id
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            guard let cmd = self.currentCommand, cmd.id == commandId, !cmd.isCompleted else {
                return
            }
            
            cmd.isCompleted = true
            cmd.promise(.failure(BluetoothDataHandlerError.timeout))
            cmd.timer = nil
            self.currentCommand = nil
            self.processNextIfNeeded()
        }
        
        command.timer = timer
        timer.resume()
    }

    public func handleIncoming(data: Data) {
    guard let cmd = currentCommand else {
        print("⚠️ [handleIncoming] 收到数据但没有当前命令")
        return
    }
    
    let hexString = data.map { String(format: "%02X", $0) }.joined(separator: " ")
    print("📥 [handleIncoming] 收到数据: \(hexString), buffer当前: \(cmd.buffer.count) bytes")
    
    // ✅ 累积数据到缓冲区
    cmd.buffer.append(data)
    print("📊 [handleIncoming] buffer累计: \(cmd.buffer.count) bytes")
    
    // ✅ 尝试解析完整的响应包
    // BMS 正确格式: [0x9A] [流水号高] [流水号低] [命令] [状态] [数据...] [CRC低] [CRC高]
    
    while cmd.buffer.count >= 7 {  // 最小完整包长度
        // ✅ 查找起始字节 0x9A
        guard let startIndex = cmd.buffer.firstIndex(of: 0x9A) else {
            print("⚠️ [handleIncoming] 未找到起始字节 0x9A,清空缓冲区")
            cmd.buffer.removeAll()
            break
        }
        
        // 如果起始字节不在开头,丢弃之前的数据
        if startIndex > 0 {
            print("⚠️ [handleIncoming] 起始字节不在开头,丢弃前 \(startIndex) 字节")
            cmd.buffer.removeFirst(startIndex)
        }
        
        // 现在 buffer[0] 应该是 0x9A
        guard cmd.buffer.count >= 7 else {
            print("⏳ [handleIncoming] 数据不足7字节,等待...")
            break
        }
        
        let startByte = cmd.buffer[0]  // 应该是 0x9A
        let seqHigh = cmd.buffer[1]
        let seqLow = cmd.buffer[2]
        let cmdByte = cmd.buffer[3]
        let status = cmd.buffer[4]
        
        print("   起始字节: 0x\(String(format: "%02X", startByte))")
        print("   流水号: 0x\(String(format: "%02X%02X", seqHigh, seqLow))")
        print("   命令: 0x\(String(format: "%02X", cmdByte))")
        print("   状态: 0x\(String(format: "%02X", status))")
        
        // 验证起始字节
        guard startByte == 0x9A else {
            print("❌ [handleIncoming] 起始字节错误,丢弃1字节")
            cmd.buffer.removeFirst()
            continue
        }
        
        // 验证命令码和状态码
        guard (cmdByte == 0x03 || cmdByte == 0x06) && (status == 0x59 || status == 0x95) else {
            print("⚠️ [handleIncoming] 命令或状态码无效,丢弃1字节")
            print("   cmdByte=0x\(String(format: "%02X", cmdByte)) (期望 0x03/0x06)")
            print("   status=0x\(String(format: "%02X", status)) (期望 0x59/0x95)")
            cmd.buffer.removeFirst()
            continue
        }
        
        // 根据命令类型计算期望的长度
        var expectedLength: Int?
        
        if cmdByte == 0x03 && status == 0x59 {
            // 读成功: 0x9A + 流水号(2) + 命令(1) + 状态(1) + 数据组数(1) + 数据(N*2) + CRC(2)
            if cmd.buffer.count >= 6 {
                let dataCount = cmd.buffer[5]
                expectedLength = 1 + 2 + 1 + 1 + 1 + Int(dataCount) * 2 + 2
                print("📏 [handleIncoming] 期望长度: \(expectedLength!) bytes (数据组数: \(dataCount))")
            }
        } else if cmdByte == 0x03 && status == 0x95 {
            // 读失败: 0x9A + 流水号(2) + 命令(1) + 状态(1) + 原因(2) + CRC(2) = 9
            expectedLength = 9
            print("📏 [handleIncoming] 期望长度: 9 bytes (读失败)")
        } else if cmdByte == 0x06 && status == 0x59 {
            // 写成功: 0x9A + 流水号(2) + 命令(1) + 状态(1) + 保留(2) + CRC(2) = 9
            expectedLength = 9
            print("📏 [handleIncoming] 期望长度: 9 bytes (写成功)")
        } else if cmdByte == 0x06 && status == 0x95 {
            // 写失败: 0x9A + 流水号(2) + 命令(1) + 状态(1) + 原因(2) + CRC(2) = 9
            expectedLength = 9
            print("📏 [handleIncoming] 期望长度: 9 bytes (写失败)")
        }
        
        // 检查是否收集到足够的数据
        if let expected = expectedLength {
            if cmd.buffer.count >= expected {
                // ✅ 数据完整,提取并解析
                let packet = cmd.buffer.prefix(expected)
                cmd.buffer.removeFirst(expected)
                
                print("✅ [handleIncoming] 提取完整数据包: \(expected) bytes")
                print("   数据: \(packet.map { String(format: "%02X", $0) }.joined(separator: " "))")
                
                // 完成命令
                completeCommand(successData: Data(packet))
                
                // 如果还有剩余数据,继续处理
                if !cmd.buffer.isEmpty {
                    print("📦 [handleIncoming] 缓冲区还有 \(cmd.buffer.count) bytes,继续处理...")
                }
            } else {
                // 数据不完整,等待更多数据
                print("⏳ [handleIncoming] 数据不完整,已有 \(cmd.buffer.count)/\(expected) bytes,等待...")
                break
            }
        } else {
            // 无法确定长度,等待更多数据
            print("⏳ [handleIncoming] 无法确定数据长度,等待...")
            break
        }
    }
    
    // 如果缓冲区太大,可能出错了
    if cmd.buffer.count > 200 {
        print("⚠️ [handleIncoming] 缓冲区过大(\(cmd.buffer.count) bytes),清空")
        cmd.buffer.removeAll()
    }
}

    private func completeCommand(successData: Data) {
        guard let cmd = currentCommand, !cmd.isCompleted else { return }
        cmd.timer?.cancel()
        cmd.timer = nil
        cmd.isCompleted = true
        cmd.promise(.success(successData))
        finishCurrentCommand()
    }

    private func finishCurrentCommand() {
        currentCommand = nil
        processNextIfNeeded()
    }
}
extension Data {
    var hexString: String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
