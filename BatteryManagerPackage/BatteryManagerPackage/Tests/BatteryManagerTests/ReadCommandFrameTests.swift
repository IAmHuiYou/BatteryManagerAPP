import XCTest
@testable import BatteryManager

/// 读取命令帧构造逻辑单元测试
/// 测试目标：
/// 1. 校验每个字段的位置和取值是否符合协议。
/// 2. 验证寄存器地址高低字节拆分。
/// 3. 验证读取长度字段。
/// 4. 对整个字节数组做精确匹配断言。
final class ReadCommandFrameTests: XCTestCase {

    /// 测试读取命令帧的字段构造
    func testReadCommandFrameConstruction() {
        // 示例输入
        let sequence: UInt16 = 0x1234
        let registerAddress: UInt16 = 0x5678
        let length: UInt8 = 0x0A

        // 构造读取命令帧
        let frame = ReadCommand.readRegisters(sequence: sequence, startAddress: registerAddress, count: length)

        // 校验字段位置和取值
        XCTAssertEqual(frame[0], 0x7E) // 起始字节
        XCTAssertEqual(frame[1], 0x12) // 流水号高字节
        XCTAssertEqual(frame[2], 0x34) // 流水号低字节
        XCTAssertEqual(frame[3], 0x03) // 读数据指令
        XCTAssertEqual(frame[4], 0x56) // 寄存器地址高字节
        XCTAssertEqual(frame[5], 0x78) // 寄存器地址低字节
        XCTAssertEqual(frame[6], 0x00) // 固定字段
        XCTAssertEqual(frame[7], 0x0A) // 读取长度字段

        // 验证 CRC 校验值
        let expectedCRC = BMSProtocol.CRC.calculate(Array(frame[0..<8]))
        let expectedLow = UInt8(expectedCRC & 0x00FF)
        let expectedHigh = UInt8((expectedCRC >> 8) & 0x00FF)
        XCTAssertEqual(frame[8], expectedLow) // CRC 低字节
        XCTAssertEqual(frame[9], expectedHigh) // CRC 高字节

        // 对整个字节数组做精确匹配断言
        let expectedFrame: [UInt8] = [
            0x7E, // 起始字节
            0x12, 0x34, // 流水号
            0x03, // 读数据指令
            0x56, 0x78, // 寄存器地址
            0x00, // 固定字段
            0x0A, // 读取长度
            expectedLow, expectedHigh // CRC 校验
        ]
        XCTAssertEqual([UInt8](frame), expectedFrame) // 转换 frame 为 [UInt8] 进行比较
    }

    static var allTests = [
        ("testReadCommandFrameConstruction", testReadCommandFrameConstruction)
    ]
}