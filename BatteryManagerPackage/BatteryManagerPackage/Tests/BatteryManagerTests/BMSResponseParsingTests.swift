import XCTest
@testable import BatteryManager

/// BMS 应答数据解析逻辑单元测试
/// 测试目标：
/// 1. 覆盖读取成功（0x59）和失败（0x95）两种情况。
/// 2. 验证命令流水号必须与请求一致。
/// 3. 失败时能够解析出失败原因。
/// 4. 不涉及蓝牙，只测试字节帧解析。
final class BMSResponseParsingTests: XCTestCase {

    /// 测试读取成功的应答数据解析
    func testReadSuccessResponseParsing() {
        let rawData: [UInt8] = [
            0x9A, // 起始字节
            0x12, 0x34, // 流水号
            0x03, // 回复指令
            0x59, // 成功状态
            0x02, // 数据长度（寄存器数量：2）
            0x01, 0x00, // 数据 1 (低字节在前 -> 0x0001)
            0x02, 0x00, // 数据 2 (低字节在前 -> 0x0002)
        ]
        // 确保只调用一次 CRC 附加逻辑
        var data = Data(rawData)
        if !BMSProtocol.CRC.validate(message: data) {
            BMSProtocol.CRC.appendChecksum(to: &data)
        }

        print("完整数据帧: \(data.map { String(format: "%02X", $0) }.joined(separator: " "))")

        do {
            let result = try ResponseParser.parse(data)
            if case let .readSuccess(response) = result {
                XCTAssertEqual(response.sequence, 0x1234) // 流水号一致
                XCTAssertEqual(response.status, 0x59) // 成功状态
                XCTAssertEqual(response.dataCount, 2) // 数据长度
                XCTAssertEqual(response.registers, [0x0001, 0x0002]) // 数据内容
            } else {
                XCTFail("期望解析结果为 readSuccess")
            }
        } catch {
            XCTFail("解析过程中出现错误: \(error)")
        }
    }

    /// 测试读取失败的应答数据解析
    func testReadFailureResponseParsing() {
        let rawData: [UInt8] = [
            0x9A, // 起始字节
            0x12, 0x34, // 流水号
            0x03, // 回复指令
            0x95, // 失败状态
            0x00, 0x01, // 失败原因高字节和低字节
        ]
        var data = Data(rawData)
        BMSProtocol.CRC.appendChecksum(to: &data) // 计算并附加正确的 CRC

        do {
            let result = try ResponseParser.parse(data)
            if case let .readFailure(response) = result {
                XCTAssertEqual(response.sequence, 0x1234) // 流水号一致
                XCTAssertEqual(response.status, 0x95) // 失败状态
                XCTAssertEqual(response.reasonHigh, 0x00) // 失败原因高字节
                XCTAssertEqual(response.reasonLow, 0x01) // 失败原因低字节
            } else {
                XCTFail("期望解析结果为 readFailure")
            }
        } catch {
            XCTFail("解析过程中出现错误: \(error)")
        }
    }
}