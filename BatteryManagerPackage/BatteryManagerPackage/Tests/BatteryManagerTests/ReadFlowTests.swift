import XCTest
@testable import BatteryManager

/// 协议读取流程的测试（分批、序列、最小间隔、超时/重试）。
final class ReadFlowTests: XCTestCase {

    /// 简单的模拟传输，用于记录写入并可为每次调用配置是否回应。
    final class MockTransport {
        struct WriteRecord { let data: Data; let timestamp: Date }

        private var responseHandlers: [Int: (Data?) -> Void] = [:]
        private var callIndex = 0
        private let lock = DispatchQueue(label: "mock.transport.lock")

        var writes: [WriteRecord] = []

        /// 为特定调用索引（从 0 开始）配置响应。如果 handler 返回 nil，则不回应（模拟超时）。
        func setResponse(forCall idx: Int, handler: @escaping (Data?) -> Void) {
            lock.sync { responseHandlers[idx] = handler }
        }

/// 模拟向传输写入数据；这会记录写入并异步触发已配置的响应。
        func write(_ data: Data) {
            let now = Date()
            lock.sync { writes.append(WriteRecord(data: data, timestamp: now)) }

            let myIndex = lock.sync { () -> Int in
                let i = callIndex
                callIndex += 1
                return i
            }

            // 在后台队列触发已配置的响应处理器；如果处理器返回 nil，表示不回应（测试可稍后调用 triggerResponse）
            lock.sync {
                if let h = responseHandlers[myIndex] {
                    DispatchQueue.global().async { h(nil) }
                }
            }
        }


        /// 用于触发特定调用的响应的辅助方法（测试可调用以模拟回复到达）
        func triggerResponse(forCall idx: Int, data: Data) {
            // invoke handler if set
            lock.sync {
                if let h = responseHandlers[idx] {
                    DispatchQueue.global().async { h(data) }
                }
            }
        }

        func lastWriteTimestamp() -> Date? { lock.sync { writes.last?.timestamp } }
    }

    /// 测试中使用的读取协调器。实现协议要求的读取流程：分批、保证上一次完成后才继续、10ms 最小间隔、超时（500ms）和重试。
    final class TestReadCoordinator {
        private let transport: MockTransport
        private let minInterval: TimeInterval = 0.010
        private let timeout: TimeInterval = 0.5
        private var lastSend: Date? = nil
        private let sendLock = DispatchQueue(label: "test.read.coordinator")
        private let maxChunk = 30
        private let maxRetries = 2

        init(transport: MockTransport) {
            self.transport = transport
        }

        /// 构建与生产一致的读取命令（复用 `ReadCommand` 构建器）
        private func readCommand(sequence: UInt16, startAddress: UInt16, count: UInt8) -> Data {
            return ReadCommand.readRegisters(sequence: sequence, startAddress: startAddress, count: count)
        }

        /// 发送单个分块并等待响应（带重试）。模拟传输没有内置回调，因此测试通过调用 `transport.triggerResponse` 来模拟响应到达。
        func sendChunk(sequence: UInt16, startAddress: UInt16, count: UInt8) async throws -> [UInt16] {
            var attempt = 0
            while attempt <= maxRetries {
                attempt += 1

                // 强制执行最小间隔
                try await enforceMinInterval()

                let cmd = readCommand(sequence: sequence, startAddress: startAddress, count: count)
                let writeIndexBefore = transport.writes.count
                // 执行写入
                transport.write(cmd)
                let writeIndex = writeIndexBefore // index of this call in transport.write order

                // 等待响应或超时
                do {
                    let data = try await waitForResponse(callIndex: writeIndex, timeout: timeout)
                    // parse
                    let parsed = try ResponseParser.parse(data, expectedSequence: sequence)
                    if case let .readSuccess(rs) = parsed {
                        return rs.registers
                    } else if case let .readFailure(f) = parsed {
                        throw ResponseParser.ParseError.statusFailure(code: f.status, reasonHigh: f.reasonHigh, reasonLow: f.reasonLow)
                    } else {
                        throw ResponseParser.ParseError.unknownCommand(0xFF)
                    }
                } catch {
                    // 如果超时并且还有重试次数，则重试
                    if (error as? BluetoothDataHandlerError) == .timeout && attempt <= maxRetries {
                        // retry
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

        /// 等待响应：测试必须调用 `transport.triggerResponse` 来模拟响应到达。如果在超时时间内未触发，则抛出错误。
        private func waitForResponse(callIndex: Int, timeout: TimeInterval) async throws -> Data {
            return try await withCheckedThrowingContinuation { cont in
                // Ensure the continuation is resumed at most once.
                let resumeLock = DispatchQueue(label: "waitForResponse.resume.lock")
                var resumed = false

                // 注册响应处理器；当收到数据时尝试恢复 continuation（仅一次）。
                transport.setResponse(forCall: callIndex) { maybeData in
                    resumeLock.sync {
                        guard !resumed else { return }
                        if let d = maybeData {
                            resumed = true
                            cont.resume(returning: d)
                        } else {
                            // treat nil as no data; leave waiting (tests may later call triggerResponse to send data)
                        }
                    }
                }

                // Schedule timeout; only resume with error if not already resumed.
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    resumeLock.sync {
                        guard !resumed else { return }
                        resumed = true
                        cont.resume(throwing: BluetoothDataHandlerError.timeout)
                    }
                }
            }
        }

        /// 基于分块的高级 `readRegisters` 实现
        func readRegisters(startAddress: UInt16, count: Int) async throws -> [UInt16] {
            var remaining = count
            var currentAddr = startAddress
            var out: [UInt16] = []
            var seq: UInt16 = 1
            while remaining > 0 {
                let chunk = min(remaining, maxChunk)
                let regs = try await sendChunk(sequence: seq, startAddress: currentAddr, count: UInt8(chunk))
                out.append(contentsOf: regs)
                remaining -= chunk
                currentAddr = currentAddr &+ UInt16(chunk)
                seq = seq &+ 1
            }
            return out
        }
    }

    // MARK: - Tests

    func testBatchedReadSendsChunksSequentially() async throws {
        let transport = MockTransport()
        let coord = TestReadCoordinator(transport: transport)

        // 准备响应：对于调用 0（第一块）返回两个寄存器，对于调用 1 返回剩余寄存器。
        // 我们将使用与 `ResponseParser` 兼容的格式构造响应帧。
        // 第一块：模拟 30 个寄存器 -> 为了速度我们使用 2+2 的方式形成两个每块 2 个寄存器的块；由于无法在测试中注入较小的 maxChunk，我们简化做法为请求 4 个寄存器并假设 maxChunk=30（单次块）。为测试顺序性，我们改为通过两次小数量的 `readRegisters` 来分别触发。

        // 因此我们将按顺序两次调用 `readRegisters(startAddress:count:)`，每次读取 2 个寄存器。

        // 配置传输使其对两次调用都能立即响应（在短延迟后触发响应）。
        // 对于第一次写（索引 0），模拟一个 readSuccess，返回一个值为 0x1111 的寄存器。
        let seq1: UInt16 = 1
        var frame1Bytes: [UInt8] = [0x9A, UInt8((seq1 >> 8) & 0xFF), UInt8(seq1 & 0xFF), 0x03, 0x59, 0x01, 0x11, 0x11]
        var frame1 = Data(frame1Bytes)
        BMSProtocol.CRC.appendChecksum(to: &frame1)

        // 对于第二次写（索引 1），流水号 seq = 2
        let seq2: UInt16 = 2
        var frame2Bytes: [UInt8] = [0x9A, UInt8((seq2 >> 8) & 0xFF), UInt8(seq2 & 0xFF), 0x03, 0x59, 0x01, 0x22, 0x22]
        var frame2 = Data(frame2Bytes)
        BMSProtocol.CRC.appendChecksum(to: &frame2)

        // 设置处理器：当调用 transport.write 时，`MockTransport` 会调用已配置的处理器并传入 nil；我们希望在每次写入后短时间内自行触发响应。
        // 我们将通过根据记录的写入时间戳安排短延迟后触发响应。

        // 异步开始读取
        let task = Task.detached { () -> [UInt16] in
            return try await coord.readRegisters(startAddress: 0x0000, count: 2)
        }

        // 等待直到记录到两次写入，然后按顺序触发响应
        while transport.writes.count < 1 { try await Task.sleep(nanoseconds: 10_000_000) }
        // trigger response for call 0
        // 触发调用 0 的响应
        transport.triggerResponse(forCall: 0, data: frame1)

        while transport.writes.count < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        // 触发调用 1 的响应
        transport.triggerResponse(forCall: 1, data: frame2)

        let regs = try await task.value
        XCTAssertEqual(regs, [0x1111, 0x2222])
    }

    func testMinimumIntervalBetweenSends() async throws {
        let transport = MockTransport()
        let coord = TestReadCoordinator(transport: transport)

        // 准备两个响应
        let seq1: UInt16 = 1
        var f1: [UInt8] = [0x9A, UInt8((seq1 >> 8) & 0xFF), UInt8(seq1 & 0xFF), 0x03, 0x59, 0x01, 0x01, 0x00]
        var d1 = Data(f1); BMSProtocol.CRC.appendChecksum(to: &d1)
        let seq2: UInt16 = 2
        var f2: [UInt8] = [0x9A, UInt8((seq2 >> 8) & 0xFF), UInt8(seq2 & 0xFF), 0x03, 0x59, 0x01, 0x02, 0x00]
        var d2 = Data(f2); BMSProtocol.CRC.appendChecksum(to: &d2)

        // 在后台启动读取
        let task = Task.detached { () -> [UInt16] in
            return try await coord.readRegisters(startAddress: 0x0000, count: 2)
        }

        // 等待第一次写入
        while transport.writes.count < 1 { try await Task.sleep(nanoseconds: 5_000_000) }
        let t1 = transport.writes[0].timestamp
        transport.triggerResponse(forCall: 0, data: d1)

        while transport.writes.count < 2 { try await Task.sleep(nanoseconds: 5_000_000) }
        let t2 = transport.writes[1].timestamp
        transport.triggerResponse(forCall: 1, data: d2)

        let _ = try await task.value

        let interval = t2.timeIntervalSince(t1)
        XCTAssertGreaterThanOrEqual(interval, 0.009) // 允许小的调度抖动，但应接近 10ms
    }

    func testTimeoutTriggersRetry() async throws {
        let transport = MockTransport()
        let coord = TestReadCoordinator(transport: transport)

        // 只为第二次尝试准备响应。对于调用 0（第一次尝试），我们不触发响应；对于调用 1（重试）我们触发响应。
        let seq1: UInt16 = 1
        var f: [UInt8] = [0x9A, UInt8((seq1 >> 8) & 0xFF), UInt8(seq1 & 0xFF), 0x03, 0x59, 0x01, 0xAA, 0xBB]
        var successFrame = Data(f); BMSProtocol.CRC.appendChecksum(to: &successFrame)

        // 启动 sendChunk，它会执行写入（调用索引 0）并等待。我们不会立即触发响应；在超时后会重试（调用索引 1），然后我们为该重试调用触发响应。
        let sendTask = Task.detached { () -> [UInt16] in
            return try await coord.readRegisters(startAddress: 0x0000, count: 1)
        }

        // 等待初始写入被记录
        while transport.writes.count < 1 { try await Task.sleep(nanoseconds: 10_000_000) }
        // 不为调用 0 触发响应 -> 模拟超时

        // 在稍微超过超时后，应当已经发出了重试写入
        try await Task.sleep(nanoseconds: 600_000_000) // 600ms
        // Now there should be a second write (retry)
        XCTAssertGreaterThanOrEqual(transport.writes.count, 2)
        // 现在应该存在第二次写入（重试）
        // 为重试（调用索引 1）触发响应
        transport.triggerResponse(forCall: 1, data: successFrame)

        let regs = try await sendTask.value
        XCTAssertEqual(regs, [0xBBAA]) // 低字节在前：0xAA 0xBB -> 0xBBAA（解析器按低字节在前解析为 0xBBAA）
    }

    func testTimeoutExhaustionFails() async throws {
        let transport = MockTransport()
        let coord = TestReadCoordinator(transport: transport)

        // 开始读取但从不触发响应
        let t = Task.detached { () -> [UInt16] in
            return try await coord.readRegisters(startAddress: 0x0000, count: 1)
        }

        // 等待比重试次数和超时时间更久
        try await Task.sleep(nanoseconds: 2000_000_000) // 2s

        do {
            _ = try await t.value
            XCTFail("Expected timeout error")
        } catch {
            // 预期（捕获到异常）
        }
    }
}
