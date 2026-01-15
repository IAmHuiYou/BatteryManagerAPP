//
//  BatteryManagerTests.swift
//  BatteryManagerTests
//
//  Created by apple on 2026/1/4.
//

import Testing
@testable import BatteryManager

import XCTest
@testable import BatteryManager

final class RegisterDataParsingTests: XCTestCase {

    func testSoftwareVersionParsing() {
        var rawData: [UInt8] = [0x9A, 0x00, 0x01, 0x03, 0x59, 0x01, 0x01, 0x0C]
        // Append CRC so the parser validates the frame
        var data = Data(rawData)
        BMSProtocol.CRC.appendChecksum(to: &data)

        do {
            let result = try ResponseParser.parse(data)
            if case let .readSuccess(response) = result {
                let version = response.registers[0]
                let month = version & 0x0F
                let year = ((version >> 4) & 0x0F) + 25
                let serial = version >> 8

                XCTAssertEqual(month, 1) // January
                XCTAssertEqual(year, 25) // 2025 (year nibble 0 -> 25)
                XCTAssertEqual(serial, 0x0C) // high byte as serial (0x0C)
            } else {
                XCTFail("Expected readSuccess result")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTemperatureParsing() {
        var rawData: [UInt8] = [0x9A, 0x00, 0x01, 0x03, 0x59, 0x01, 0x38, 0x00]
        var data = Data(rawData)
        BMSProtocol.CRC.appendChecksum(to: &data)

        do {
            let result = try ResponseParser.parse(data)
            if case let .readSuccess(response) = result {
                let temperature = response.registers[0]
                XCTAssertEqual(temperature, 0x0038) // 56 degrees
            } else {
                XCTFail("Expected readSuccess result")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testBatteryLevelParsing() {
        var rawData: [UInt8] = [0x9A, 0x00, 0x01, 0x03, 0x59, 0x01, 0x1E, 0x00]
        var data = Data(rawData)
        BMSProtocol.CRC.appendChecksum(to: &data)

        do {
            let result = try ResponseParser.parse(data)
            if case let .readSuccess(response) = result {
                let batteryLevel = response.registers[0]
                XCTAssertEqual(batteryLevel, 0x001E) // 30%
            } else {
                XCTFail("Expected readSuccess result")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
