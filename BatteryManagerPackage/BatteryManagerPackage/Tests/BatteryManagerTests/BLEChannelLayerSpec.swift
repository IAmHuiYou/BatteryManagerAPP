import XCTest
import Combine
import CoreBluetooth
@testable import BatteryManager

/// BLE 通道层（BluetoothDataHandler）端到端测试
/// 场景覆盖协议文档要求：
/// 1) 以 Mock/虚拟外设模拟 FFF3/FFF4 特征读写；
/// 2) 校验写入字节能原样送达通道，供上层协议消费；
/// 3) 模拟通知分片触发缓冲与协议解析流程；
/// 4) 确认通道仅负责字节转发，与协议逻辑解耦。
final class BLEChannelLayerSpec: XCTestCase {

    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables.removeAll()
        super.tearDown()
    }

    /// 构造可读写+通知的特征（UUID 来自协议文档）
    private func makeCharacteristic(uuid: String) -> CBMutableCharacteristic {
        CBMutableCharacteristic(type: CBUUID(string: uuid),
                                properties: [.read, .write, .notify],
                                value: nil,
                                permissions: [.readable, .writeable])
    }

    /// [用例] 写入的数据必须完整送达底层通道
    func testWriteBytesDeliveredToChannel() {
        let channel = DummyBLEChannel()
        let peripheral = makeMockPeripheral()
        let readChar = makeCharacteristic(uuid: "0000FFF3-0000-1000-8000-00805F9B34FB")
        let writeChar = makeCharacteristic(uuid: "0000FFF4-0000-1000-8000-00805F9B34FB")
        let handler = BluetoothDataHandler(channel: channel,
                                           peripheral: peripheral,
                                           readCharacteristic: readChar,
                                           writeCharacteristic: writeChar)

        let payload = Data([0x7E, 0x10, 0x20, 0x30])
        let writeCalled = expectation(description: "写入已到达通道")
        let completed = expectation(description: "命令完成返回响应")

        channel.onWrite = { p, d, withRsp in
            XCTAssertEqual(p.identifier, peripheral.identifier)
            XCTAssertEqual(d, payload)
            XCTAssertTrue(withRsp)
            writeCalled.fulfill()
        }

        handler.enqueueCommand(data: payload, expectedResponseLength: 2, timeout: 0.3)
            .sink { completion in
                if case .failure(let error) = completion {
                    XCTFail("不应失败：\(error)")
                }
            } receiveValue: { data in
                XCTAssertEqual(data, Data([0xAA, 0xBB]))
                completed.fulfill()
            }
            .store(in: &cancellables)

        // 通知模拟：协议层将读取回来的数据再交给通道
        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: Data([0xAA]))
        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: Data([0xBB]))

        wait(for: [writeCalled, completed], timeout: 1.0)
    }

    /// [用例] 通知分片 -> 缓冲 -> 交由协议解析
    func testNotificationChunkingAndParsing() {
        let channel = DummyBLEChannel()
        let peripheral = makeMockPeripheral()
        let readChar = makeCharacteristic(uuid: "0000FFF3-0000-1000-8000-00805F9B34FB")
        let writeChar = makeCharacteristic(uuid: "0000FFF4-0000-1000-8000-00805F9B34FB")
        let handler = BluetoothDataHandler(channel: channel,
                                           peripheral: peripheral,
                                           readCharacteristic: readChar,
                                           writeCharacteristic: writeChar)

        // 构造符合协议的读成功应答帧，按文档字段填充
        let rsp: [UInt8] = [
            0x9A,       // 起始
            0x00, 0x02, // 序列号
            0x03,       // 命令：读
            0x59,       // 状态：成功
            0x01,       // 数据个数
            0x34, 0x12  // 数据（小端寄存器值）
        ]
        var frame = Data(rsp)
        BMSProtocol.CRC.appendChecksum(to: &frame)

        let finished = expectation(description: "收到完整帧并解析成功")

        handler.enqueueCommand(data: Data([0x01, 0x02]), expectedResponseLength: frame.count)
            .sink { completion in
                if case .failure(let error) = completion {
                    XCTFail("不应失败：\(error)")
                }
            } receiveValue: { data in
                XCTAssertEqual(data, frame) // 通道缓冲后的结果
                // 交由协议解析，确保流程被触发
                do {
                    let parsed = try ResponseParser.parse(data, expectedSequence: 0x0002)
                    if case let .readSuccess(result) = parsed {
                        XCTAssertEqual(result.registers, [0x1234])
                    } else {
                        XCTFail("解析结果应为 readSuccess")
                    }
                } catch {
                    XCTFail("解析失败：\(error)")
                }
                finished.fulfill()
            }
            .store(in: &cancellables)

        // 分片模拟（符合协议的通知分两包送达）
        let first = Data(frame.prefix(5))
        let second = Data(frame.suffix(from: 5))
        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: first)
        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: second)

        wait(for: [finished], timeout: 1.0)
    }

    /// [用例] 通道层只传输字节流，协议错误不应影响通道
    func testChannelIsDecoupledFromProtocol() {
        let channel = DummyBLEChannel()
        let peripheral = makeMockPeripheral()
        let readChar = makeCharacteristic(uuid: "0000FFF3-0000-1000-8000-00805F9B34FB")
        let writeChar = makeCharacteristic(uuid: "0000FFF4-0000-1000-8000-00805F9B34FB")
        let handler = BluetoothDataHandler(channel: channel,
                                           peripheral: peripheral,
                                           readCharacteristic: readChar,
                                           writeCharacteristic: writeChar)

        // 非法帧：无法通过协议 CRC 校验
        let malformed = Data([0x00, 0xFF, 0x10, 0x20])
        let finished = expectation(description: "返回原始数据，协议错误由上层决定")

        handler.enqueueCommand(data: Data([0xEE]), expectedResponseLength: malformed.count)
            .sink { completion in
                if case .failure(let error) = completion {
                    XCTFail("不应失败：\(error)")
                }
            } receiveValue: { data in
                XCTAssertEqual(data, malformed)
                do {
                    _ = try ResponseParser.parse(data)
                    XCTFail("应当抛出协议解析错误")
                } catch {
                    // 预期失败，BLE 通道保持解耦
                }
                finished.fulfill()
            }
            .store(in: &cancellables)

        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: malformed)

        wait(for: [finished], timeout: 1.0)
    }
}

// MARK: - 测试专用虚拟实现

/// 虚拟 BLE 通道：捕获写入并向 handler 推送通知
private final class DummyBLEChannel: BluetoothDataChannel {
    let dataReceivedPublisher = PassthroughSubject<(CBPeripheral, CBCharacteristic, Data), Never>()
    var writes: [(CBPeripheral, Data, Bool)] = []
    var onWrite: ((CBPeripheral, Data, Bool) -> Void)?

    func write(_ peripheral: CBPeripheral, data: Data, withResponse: Bool) {
        writes.append((peripheral, data, withResponse))
        onWrite?(peripheral, data, withResponse)
    }

    func pushNotification(peripheral: CBPeripheral, characteristic: CBCharacteristic, data: Data) {
        dataReceivedPublisher.send((peripheral, characteristic, data))
    }
}

/// 构造虚拟外设句柄（仅实现 identifier），避免直接实例化 CBPeripheral
/// 注意：仅用于单元测试，不可用于生产环境。
private func makeMockPeripheral(id: UUID = UUID()) -> CBPeripheral {
    struct Holder {
        static var retained: [AnyObject] = []
    }
    final class Box: NSObject {
        @objc let identifier: UUID
        init(id: UUID) {
            self.identifier = id
            super.init()
        }
    }
    let box: AnyObject = Box(id: id)
    Holder.retained.append(box)
    return unsafeBitCast(box, to: CBPeripheral.self)
}
