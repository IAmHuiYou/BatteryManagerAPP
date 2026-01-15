import XCTest
@testable import BatteryManager

final class CRCSpec: XCTestCase {

    /// Reference implementation translated from the C code shown in the protocol document.
    /// This reproduces the exact steps: init 0xFFFF, XOR each input byte, shift 8 times,
    /// and if low bit is set XOR with 0xA001. Returns UInt16 CRC value (not split).
    private func crcCReference(_ bytes: [UInt8]) -> UInt16 {
        var crc_value: UInt16 = 0xFFFF
        for b in bytes {
            crc_value ^= UInt16(b)
            for _ in 0..<8 {
                if (crc_value & 0x0001) != 0 {
                    crc_value = (crc_value >> 1) ^ 0xA001
                } else {
                    crc_value = crc_value >> 1
                }
            }
        }
        return crc_value
    }

    func testCalculateMatchesCReference_onSeveralVectors() {
        // Multiple fixed input vectors taken from common protocol/message shapes.
        let vectors: [[UInt8]] = [
            [],
            [0x00],
            [0x01],
            [0x7E, 0x00, 0x01, 0x03, 0x00, 0x00, 0x00],
            [0x01, 0x03, 0x00, 0x00, 0x00, 0x0A],
            [0x9A, 0x00, 0x02, 0x59, 0x04, 0x01, 0x02, 0x03],
            [0xFF, 0xFF, 0xFF, 0xFF],
        ]

        for v in vectors {
            let expected = crcCReference(v)
            let actual = BMSProtocol.CRC.calculate(v)
            XCTAssertEqual(actual, expected, "CRC mismatch for vector \(v)")
        }
    }

    func testAppendChecksum_andValidate_behaviour() {
        let vectors: [[UInt8]] = [
            [0x01, 0x03, 0x00, 0x00, 0x00, 0x0A],
            [0x7E, 0x00, 0x0A, 0x06, 0x00, 0x01, 0x02],
            [0x9A, 0x01, 0x02, 0x03],
        ]

        for v in vectors {
            var payload = v
            // Append checksum using the protocol helper
            BMSProtocol.CRC.appendChecksum(to: &payload)

            // The message should validate
            XCTAssertTrue(BMSProtocol.CRC.validate(message: payload), "Appended CRC did not validate for \(v)")

            // Last two bytes are low, high
            XCTAssertTrue(payload.count >= 2)
            let low = payload[payload.count - 2]
            let high = payload[payload.count - 1]
            let calc = BMSProtocol.CRC.calculate(Array(payload[0..<(payload.count-2)]))
            XCTAssertEqual(low, UInt8(calc & 0x00FF))
            XCTAssertEqual(high, UInt8((calc >> 8) & 0x00FF))

            // Tamper with CRC and verify validation fails
            var tampered = payload
            tampered[tampered.count - 2] ^= 0xFF
            XCTAssertFalse(BMSProtocol.CRC.validate(message: tampered), "Tampered CRC unexpectedly validated for \(v)")
        }
    }

}
