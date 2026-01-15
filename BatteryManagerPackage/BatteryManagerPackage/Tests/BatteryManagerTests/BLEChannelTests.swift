import XCTest
import Combine
import CoreBluetooth
@testable import BatteryManager

/// BLE 通道层（BluetoothDataHandler）行为测试
/// 重点验证：
/// 1. 使用虚拟通道与 Mock 外设模拟 BLE 特征读写。
/// 2. 写入的数据能原样到达通道，供协议层消费。
/// 3. 模拟通知数据分片并触发协议解析。
/// 4. 通道只传递字节流，不内嵌协议逻辑，保持解耦。
final class BLEChannelTests: XCTestCase {

    private var cancellables: Set<AnyCancellable> = []

    override func tearDown() {
        cancellables.removeAll()
        super.tearDown()
    }

    /// 构造一个简易的可读写特征
    private func makeCharacteristic(uuid: String) -> CBMutableCharacteristic {
        CBMutableCharacteristic(type: CBUUID(string: uuid),
                                properties: [.read, .write, .notify],
                                value: nil,
                                permissions: [.readable, .writeable])
    }

    /// 写入路径应把数据完整交给底层通道
    func testWriteDataDeliveredToChannel() {
        let channel = MockBluetoothChannel()
        let peripheral = makeMockPeripheral()
        let readChar = makeCharacteristic(uuid: "0000FFF3-0000-1000-8000-00805F9B34FB")
        let writeChar = makeCharacteristic(uuid: "0000FFF4-0000-1000-8000-00805F9B34FB")
        let handler = BluetoothDataHandler(channel: channel, peripheral: peripheral, readCharacteristic: readChar, writeCharacteristic: writeChar)

        let payload = Data([0x7E, 0x01, 0x02, 0x03])

        let writeExpectation = expectation(description: "写入被通道捕获")
        let completionExpectation = expectation(description: "命令完成返回数据")

        channel.onWrite = { p, data, response in
            XCTAssertEqual(p.identifier, peripheral.identifier)
            XCTAssertEqual(data, payload)
            XCTAssertTrue(response)
            writeExpectation.fulfill()
        }

        handler.enqueueCommand(data: payload, expectedResponseLength: 2, timeout: 0.2)
            .sink { completion in
                if case .failure(let error) = completion {
                    XCTFail("不应失败: \(error)")
                }
            } receiveValue: { data in
                XCTAssertEqual(data, Data([0xAA, 0xBB]))
                completionExpectation.fulfill()
            }
            .store(in: &cancellables)

        // 推送简易通知以结束命令
        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: Data([0xAA]))
        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: Data([0xBB]))

        wait(for: [writeExpectation, completionExpectation], timeout: 1.0)
    }

    /// 模拟通知分片，验证缓冲+解析流程
    func testNotificationFlowTriggersParsing() {
        let channel = MockBluetoothChannel()
        let peripheral = makeMockPeripheral()
        let readChar = makeCharacteristic(uuid: "0000FFF3-0000-1000-8000-00805F9B34FB")
        let writeChar = makeCharacteristic(uuid: "0000FFF4-0000-1000-8000-00805F9B34FB")
        let handler = BluetoothDataHandler(channel: channel, peripheral: peripheral, readCharacteristic: readChar, writeCharacteristic: writeChar)

        // 构造一帧符合协议的读成功应答，并分成两片通知
        let responseBytes: [UInt8] = [
            0x9A, // 起始
            0x00, 0x01, // 流水号
            0x03, // 命令：读
            0x59, // 状态：成功
            0x01, // 数据个数
            0x34, 0x12 // 数据（低字节在前）
        ]
        var response = Data(responseBytes)
        BMSProtocol.CRC.appendChecksum(to: &response)

        let finished = expectation(description: "收到完整通知并解析")

        handler.enqueueCommand(data: Data([0x7E, 0x00]), expectedResponseLength: response.count)
            .sink { completion in
                if case .failure(let error) = completion {
                    XCTFail("不应失败: \(error)")
                }
            } receiveValue: { data in
                XCTAssertEqual(data, response) // 缓冲后的结果
                // 通知到协议层解析
                do {
                    let parsed = try ResponseParser.parse(data, expectedSequence: 0x0001)
                    if case let .readSuccess(rsp) = parsed {
                        XCTAssertEqual(rsp.registers, [0x1234])
                    } else {
                        XCTFail("解析结果应为 readSuccess")
                    }
                } catch {
                    XCTFail("解析失败：\(error)")
                }
                finished.fulfill()
            }
            .store(in: &cancellables)

        // 模拟分片通知
        let chunk1 = Data(response.prefix(4))
        let chunk2 = Data(response.suffix(from: 4))
        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: chunk1)
        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: chunk2)

        wait(for: [finished], timeout: 1.0)
    }

    /// 通道与协议解耦：即便协议校验失败，也只传递原始数据
    func testBLEAndProtocolAreDecoupled() {
        let channel = MockBluetoothChannel()
        let peripheral = makeMockPeripheral()
        let readChar = makeCharacteristic(uuid: "0000FFF3-0000-1000-8000-00805F9B34FB")
        let writeChar = makeCharacteristic(uuid: "0000FFF4-0000-1000-8000-00805F9B34FB")
        let handler = BluetoothDataHandler(channel: channel, peripheral: peripheral, readCharacteristic: readChar, writeCharacteristic: writeChar)

        let malformed = Data([0x01, 0x02, 0x03, 0x04]) // 非协议帧
        let finished = expectation(description: "返回原始数据供上层自行处理")

        handler.enqueueCommand(data: Data([0xEE]), expectedResponseLength: malformed.count)
            .sink { completion in
                if case .failure(let error) = completion {
                    XCTFail("不应失败: \(error)")
                }
            } receiveValue: { data in
                XCTAssertEqual(data, malformed) // BLE 仅传输
                // 协议解析由上层决定，错误不影响 BLE 通道
                do {
                    _ = try ResponseParser.parse(data)
                    XCTFail("应当抛出协议解析错误")
                } catch {
                    // 期望失败，保持解耦
                }
                finished.fulfill()
            }
            .store(in: &cancellables)

        channel.pushNotification(peripheral: peripheral, characteristic: readChar, data: malformed)

        wait(for: [finished], timeout: 1.0)
    }
}

// MARK: - 测试专用 Mock

/// 模拟蓝牙通道，捕获写入并主动推送通知数据
private final class MockBluetoothChannel: BluetoothDataChannel {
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

/// 构造一个虚拟外设句柄：通过 ObjC 运行时满足 `identifier` 选择器，
/// 避免直接实例化 CBPeripheral（其 init 已禁用）。仅用于单元测试。
private func makeMockPeripheral(id: UUID = UUID()) -> CBPeripheral {
    // 持有 Box，避免因 unsafeBitCast 导致的释放不匹配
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
    // 通过 unsafeBitCast 将拥有同名 selector 的对象视作 CBPeripheral
    return unsafeBitCast(box, to: CBPeripheral.self)
}
