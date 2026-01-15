import XCTest
@testable import BatteryManager

/// 协议异常场景的健壮性测试：
/// - 模拟无应答、CRC 错误、数据长度异常
/// - 验证库不会崩溃
/// - 验证错误能够被正确上报
/// - 验证状态机可继续工作或安全退出
final class ResponseRobustnessTests: XCTestCase {

    /// 简单的模拟传输，用于记录写入并允许测试主动触发响应或不触发（模拟超时）
    final class MockTransport {
        struct WriteRecord { let data: Data; let timestamp: Date }

        private var responseHandlers: [Int: (Data?) -> Void] = [:]
        private var callIndex = 0
        private let lock = DispatchQueue(label: "mock.transport.lock")

        var writes: [WriteRecord] = []

        /// 为指定调用索引注册一个响应处理器（0 起始）。处理器接收到 nil 表示暂不返回数据。
        func setResponse(forCall idx: Int, handler: @escaping (Data?) -> Void) {
            lock.sync { responseHandlers[idx] = handler }
        }

        /// 模拟写入：记录写入并在后台调用已注册的处理器（处理器可选择立刻返回或保留以便 later trigger）
        func write(_ data: Data) {
            let now = Date()
            lock.sync { writes.append(WriteRecord(data: data, timestamp: now)) }

            let myIndex = lock.sync { () -> Int in
                let i = callIndex
                callIndex += 1
                return i
            }

            // 在后台线程触发注册的处理器（若存在），处理器可以选择忽略以模拟超时
            DispatchQueue.global().async { [weak self] in
                guard let self = self else { return }
                if let h = self.lock.sync(execute: { self.responseHandlers[myIndex] }) {
                    h(nil)
                }
            }
        }

        /// 测试用：触发给定调用索引的响应数据
        func triggerResponse(forCall idx: Int, data: Data) {
            lock.sync {
                if let h = responseHandlers[idx] {
                    DispatchQueue.global().async { h(data) }
                }
            }
        }
    }

    /// 测试用的简化读取协调器：实现最小间隔、超时与重试的行为，以便在单元测试中可控模拟异常流程
    final class TestReadCoordinator {
        private let transport: MockTransport
        private let minInterval: TimeInterval = 0.010
        private let timeout: TimeInterval = 0.5
        private var lastSend: Date? = nil
        private let sendLock = DispatchQueue(label: "test.read.coordinator")
        private let maxRetries = 1

        init(transport: MockTransport) {
            self.transport = transport
        }

        private func readCommand(sequence: UInt16, startAddress: UInt16, count: UInt8) -> Data {
            return ReadCommand.readRegisters(sequence: sequence, startAddress: startAddress, count: count)
        }

        /// 发送单次请求并等待响应（支持重试）。响应需由测试通过 `MockTransport.triggerResponse` 主动触发。
        func sendChunk(sequence: UInt16, startAddress: UInt16, count: UInt8) async throws -> [UInt16] {
            var attempt = 0
            while attempt <= maxRetries {
                attempt += 1

                try await enforceMinInterval()

                let cmd = readCommand(sequence: sequence, startAddress: startAddress, count: count)
                let writeIndexBefore = transport.writes.count
                transport.write(cmd)
                let writeIndex = writeIndexBefore

                do {
                    let data = try await waitForResponse(callIndex: writeIndex, timeout: timeout)
                    let parsed = try ResponseParser.parse(data, expectedSequence: sequence)
                    if case let .readSuccess(rs) = parsed {
                        return rs.registers
                    } else if case let .readFailure(f) = parsed {
                        throw ResponseParser.ParseError.statusFailure(code: f.status, reasonHigh: f.reasonHigh, reasonLow: f.reasonLow)
                    } else {
                        throw ResponseParser.ParseError.unknownCommand(0xFF)
                    }
                } catch {
                    // 超时则重试；其他错误向上抛出
                    if (error as? BluetoothDataHandlerError) == .timeout && attempt <= maxRetries {
                        continue
                    }
                    throw error
                }
            }
            throw BluetoothDataHandlerError.timeout
        }

        private func enforceMinInterval() async throws {
            return try await withCheckedThrowingContinuation { cont in
                sendLock.async {
                    let now = Date()
                    var delay: TimeInterval = 0
                    if let last = self.lastSend {
                        let diff = now.timeIntervalSince(last)
                        if diff < self.minInterval { delay = self.minInterval - diff }
                    }
                    if delay > 0 {
                        let d = DispatchTime.now() + delay
                        DispatchQueue.global().asyncAfter(deadline: d) {
                            self.sendLock.async {
                                self.lastSend = Date()
                                cont.resume(returning: ())
                            }
                        }
                    } else {
                        self.lastSend = Date()
                        cont.resume(returning: ())
                    }
                }
            }
        }

        private func waitForResponse(callIndex: Int, timeout: TimeInterval) async throws -> Data {
            return try await withCheckedThrowingContinuation { cont in
                transport.setResponse(forCall: callIndex) { maybeData in
                    if let d = maybeData { cont.resume(returning: d) }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    cont.resume(throwing: BluetoothDataHandlerError.timeout)
                }
            }
        }
    }

    // MARK: - 测试用例

    /// 场景：无应答（超时）后应正确上报错误，且之后一次正常读仍能继续工作
    func testNoResponseTimeoutThenContinueWorks() async throws {
        let transport = MockTransport()
        let coord = TestReadCoordinator(transport: transport)

        // 启动一次读取但不触发响应 -> 期望超时错误
        let task = Task.detached { () -> [UInt16] in
            return try await coord.sendChunk(sequence: 1, startAddress: 0x0000, count: 1)
        }

        // 等待首次写入记录
        while transport.writes.count < 1 { try await Task.sleep(nanoseconds: 10_000_000) }

        // 等待超过超时，任务应该失败
        do {
            _ = try await task.value
            XCTFail("应当触发超时错误")
        } catch {
            // 期望超时错误
            XCTAssertTrue(error is BluetoothDataHandlerError || (error as? BluetoothDataHandlerError) == .timeout)
        }

        // 之后再读一次并触发正常响应，验证状态机仍可继续工作
        let seq2: UInt16 = 2
        var frameBytes: [UInt8] = [0x9A, UInt8((seq2>>8)&0xFF), UInt8(seq2&0xFF), 0x03, 0x59, 0x01, 0x55, 0x66]
        var frame = Data(frameBytes); BMSProtocol.CRC.appendChecksum(to: &frame)

        // 启动第二次读取
        let task2 = Task.detached { () -> [UInt16] in
            return try await coord.sendChunk(sequence: seq2, startAddress: 0x0001, count: 1)
        }

        // 等待写入并触发响应（对应第二次写的索引为 transport.writes.count - 1）
        while transport.writes.count < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        let secondIndex = transport.writes.count - 1
        transport.triggerResponse(forCall: secondIndex, data: frame)

        let regs = try await task2.value
        XCTAssertEqual(regs, [0x6655]) // 低字节在前
    }

    /// 场景：收到 CRC 错误的帧，应上报 CRC 校验失败且不会崩溃，后续请求仍能成功
    func testCRCErrorReportedAndRecovery() async throws {
        let transport = MockTransport()
        let coord = TestReadCoordinator(transport: transport)

        let seq: UInt16 = 1
        var goodFrameBytes: [UInt8] = [0x9A, UInt8((seq>>8)&0xFF), UInt8(seq&0xFF), 0x03, 0x59, 0x01, 0x11, 0x22]
        var goodFrame = Data(goodFrameBytes); BMSProtocol.CRC.appendChecksum(to: &goodFrame)

        // 构造一个 CRC 错误的帧：复制好帧但篡改最后一字节使 CRC 校验失败
        var badFrame = goodFrame
        // 灰度修改一字节使 CRC 失效
        if badFrame.count > 0 { badFrame[badFrame.count - 1] = badFrame[badFrame.count - 1] ^ 0xFF }

        // 启动读取并在写入后立即触发带错误 CRC 的帧
        let task = Task.detached { () -> [UInt16] in
            return try await coord.sendChunk(sequence: seq, startAddress: 0x0000, count: 1)
        }

        while transport.writes.count < 1 { try await Task.sleep(nanoseconds: 10_000_000) }
        transport.triggerResponse(forCall: 0, data: badFrame)

        do {
            _ = try await task.value
            XCTFail("应当因 CRC 错误抛出")
        } catch {
            // 期望为解析层抛出的 crcMismatch 错误
            let desc = String(describing: error)
            XCTAssertTrue(desc.contains("CRC 校验失败") || desc.lowercased().contains("crc"))
        }

        // 后续一次正常读仍能成功
        let seq2: UInt16 = 2
        var frame2Bytes: [UInt8] = [0x9A, UInt8((seq2>>8)&0xFF), UInt8(seq2&0xFF), 0x03, 0x59, 0x01, 0x33, 0x44]
        var frame2 = Data(frame2Bytes); BMSProtocol.CRC.appendChecksum(to: &frame2)

        let task2 = Task.detached { () -> [UInt16] in
            return try await coord.sendChunk(sequence: seq2, startAddress: 0x0001, count: 1)
        }
        while transport.writes.count < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        transport.triggerResponse(forCall: 1, data: frame2)
        let regs = try await task2.value
        XCTAssertEqual(regs, [0x4433])
    }

    /// 场景：数据长度字段异常（长度与实际数据不匹配）应上报 invalidLength，且后续请求能继续
    func testInvalidLengthReportedAndContinue() async throws {
        let transport = MockTransport()
        let coord = TestReadCoordinator(transport: transport)

        let seq: UInt16 = 1
        // 构造一个帧：声明 dataCount = 2，但只提供 1 个寄存器字节对 -> 长度异常
        var frameBytes: [UInt8] = [0x9A, UInt8((seq>>8)&0xFF), UInt8(seq&0xFF), 0x03, 0x59, 0x02, 0x11, 0x22]
        var frame = Data(frameBytes); BMSProtocol.CRC.appendChecksum(to: &frame)

        let task = Task.detached { () -> [UInt16] in
            return try await coord.sendChunk(sequence: seq, startAddress: 0x0000, count: 2)
        }

        while transport.writes.count < 1 { try await Task.sleep(nanoseconds: 10_000_000) }
        transport.triggerResponse(forCall: 0, data: frame)

        do {
            _ = try await task.value
            XCTFail("应当因长度字段不匹配抛出 invalidLength")
        } catch {
            let desc = String(describing: error)
            XCTAssertTrue(desc.contains("长度") || desc.lowercased().contains("invalidlength"))
        }

        // 后续一次正常读仍能成功
        let seq2: UInt16 = 2
        var f2: [UInt8] = [0x9A, UInt8((seq2>>8)&0xFF), UInt8(seq2&0xFF), 0x03, 0x59, 0x01, 0x77, 0x88]
        var frame2 = Data(f2); BMSProtocol.CRC.appendChecksum(to: &frame2)
        let t2 = Task.detached { () -> [UInt16] in
            return try await coord.sendChunk(sequence: seq2, startAddress: 0x0001, count: 1)
        }
        while transport.writes.count < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        transport.triggerResponse(forCall: 1, data: frame2)
        let regs = try await t2.value
        XCTAssertEqual(regs, [0x8877])
    }
}
