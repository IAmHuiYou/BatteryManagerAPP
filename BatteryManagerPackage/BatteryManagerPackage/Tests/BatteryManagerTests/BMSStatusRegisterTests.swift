import XCTest
@testable import BatteryManager

/// BMS 状态寄存器单元测试
/// 测试目标：
/// 1. 覆盖低字节和高字节的所有 bit 位含义。
/// 2. 测试单一状态位和多状态位组合情况。
/// 3. 校验解析后的状态对象是否符合协议描述。
final class BMSStatusRegisterTests: XCTestCase {

    /// 测试低字节的单一状态位
    func testLowByteSingleBits() {
        var rawData: [UInt8] = [0x9A, 0x00, 0x01, 0x03, 0x59, 0x01, 0x01, 0x00] // 示例数据
        BMSProtocol.CRC.appendChecksum(to: &rawData)
        let data = Data(rawData)

        do {
            let result = try ResponseParser.parse(data)
            if case let .readSuccess(response) = result {
                let status = response.registers[0]
                XCTAssertEqual(status & 0x01, 0x01) // 放电过温发生
                XCTAssertEqual(status & 0x02, 0x00) // 电池电压未过深度过放
            } else {
                XCTFail("期望解析结果为 readSuccess")
            }
        } catch {
            XCTFail("解析过程中出现错误: \(error)")
        }
    }

    /// 测试高字节的单一状态位
    func testHighByteSingleBits() {
        var rawData: [UInt8] = [0x9A, 0x00, 0x01, 0x03, 0x59, 0x01, 0x00, 0x01] // 示例数据
        BMSProtocol.CRC.appendChecksum(to: &rawData)
        let data = Data(rawData)

        do {
            let result = try ResponseParser.parse(data)
            if case let .readSuccess(response) = result {
                let status = response.registers[0]
                XCTAssertEqual((status >> 8) & 0x01, 0x01) // 恒流充电状态
                XCTAssertEqual((status >> 8) & 0x02, 0x00) // 未处于恒压充电状态
            } else {
                XCTFail("期望解析结果为 readSuccess")
            }
        } catch {
            XCTFail("解析过程中出现错误: \(error)")
        }
    }

    /// 测试多状态位组合
    func testCombinedStatusBits() {
        var rawData: [UInt8] = [0x9A, 0x00, 0x01, 0x03, 0x59, 0x01, 0x83, 0x03] // 示例数据
        BMSProtocol.CRC.appendChecksum(to: &rawData)
        let data = Data(rawData)

        do {
            let result = try ResponseParser.parse(data)
            if case let .readSuccess(response) = result {
                let status = response.registers[0]
                XCTAssertEqual(status & 0x01, 0x01) // 放电过温发生
                XCTAssertEqual(status & 0x80, 0x80) // 无充无放
                XCTAssertEqual((status >> 8) & 0x01, 0x01) // 恒流充电状态
                XCTAssertEqual((status >> 8) & 0x02, 0x02) // 恒压充电状态
            } else {
                XCTFail("期望解析结果为 readSuccess")
            }
        } catch {
            XCTFail("解析过程中出现错误: \(error)")
        }
    }
}