import XCTest
@testable import Joulery

final class ReadingTests: XCTestCase {
    var folder: URL!
    var phone: Process?

    override func setUpWithError() throws {
        // A socket's path must be short, so not the long per-user temporary folder.
        folder = URL(fileURLWithPath: "/tmp/joulery-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        phone?.terminate()
        try? FileManager.default.removeItem(at: folder)
    }

    func start(_ extra: String...) throws -> PhoneReader {
        for name in ["host", "device", "stranger"] {
            let make = Process()
            make.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
            make.arguments = ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=\(name)", "-keyout", "\(folder.path)/\(name).key", "-out", "\(folder.path)/\(name).pem"]
            make.standardError = FileHandle.nullDevice
            try make.run()
            make.waitUntilExit()
        }
        let task = Process()
        let out = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        task.arguments = ["python3", Bundle.module.path(forResource: "fake-phone", ofType: "py")!, "\(folder.path)/s", folder.path] + extra
        task.standardOutput = out
        try task.run()
        phone = task
        XCTAssertEqual(String(decoding: out.fileHandleForReading.availableData, as: UTF8.self), "ready\n")
        return PhoneReader(socketPath: "\(folder.path)/s")
    }

    func testReadsAPhoneOverAnEncryptedSession() throws {
        let reader = try start()
        let found = try reader.attached()
        XCTAssertEqual(found.count, 1)
        XCTAssertFalse(found[0].isWifi, "the cable wins over Wi-Fi")
        let device = try reader.read(found[0])
        XCTAssertEqual(device.name, "Test iPhone")
        XCTAssertEqual(device.level, 64)
        XCTAssertEqual(device.kind, .phone)
        XCTAssertTrue(device.isCharging)
        XCTAssertFalse(try reader.isWifiOn(found[0]))
        try reader.turnOnWifi(found[0])
        XCTAssertTrue(try reader.isWifiOn(found[0]))
    }

    func testRefusesAPhoneWithAnotherIdentity() throws {
        let reader = try start("stranger")
        XCTAssertThrowsError(try reader.read(reader.attached()[0]))
    }

    func testSaysSoWhenThePhoneIgnoresTheWifiSwitch() throws {
        let reader = try start("stubborn")
        XCTAssertThrowsError(try reader.turnOnWifi(reader.attached()[0]))
    }

    /// One earbud in the ear, the other in its charging case.
    func testKnowsWhichPartOfTheAirPodsCharges() {
        let buds = Device(id: "A", name: "Ada's AirPods Pro", kind: .buds, level: 9, left: 66, right: 9, link: .bluetooth)
        func source(_ part: String, _ level: Int, _ isCharging: Bool) -> [String: Any] {
            ["Name": "Ada's AirPods Pro" + (part == "Case" ? " Case" : ""), "Group Identifier": "G", "Part Identifier": part, "Current Capacity": level, "Is Charging": isCharging]
        }
        let open = buds.with([source("Case", 44, true), source("Left", 5, true), source("Right", 9, false)])
        XCTAssertEqual(open.charging, [.left, .box])
        XCTAssertEqual(open.box, 44)
        XCTAssertEqual(open.level, 9, "the one in the ear counts, not the emptier one that charges")
        XCTAssertTrue(open.isLow)
        XCTAssertEqual(open.asleep, [])

        let closed = buds.with([source("Right", 8, false)])
        XCTAssertEqual(closed.asleep, [.left])
        XCTAssertEqual(closed.right, 8)
        XCTAssertEqual(closed.left, 66)

        let both = buds.with([source("Left", 5, true), source("Right", 9, true)])
        XCTAssertTrue(both.isCharging)
        XCTAssertFalse(both.isLow)
        XCTAssertEqual(buds.with([]), buds, "nothing known, nothing changed")
    }

    func testReadsBluetoothInBothPercentStyles() {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"Ada's AirPods Pro":{"device_address":"A","device_batteryLevelLeft":"%16","device_batteryLevelRight":"%18","device_minorType":"Headphones"}},{"Magic Mouse":{"device_address":"B","device_batteryLevelMain":"81%","device_minorType":"Mouse"}},{"Speaker":{"device_address":"C"}}],"device_not_connected":[{"Old":{"device_batteryLevelMain":"5%"}}]}]}"#
        let found = Local.parse(Data(json.utf8))
        XCTAssertEqual(found.map(\.kind), [.buds, .mouse])
        XCTAssertEqual(found.map(\.level), [16, 81])
        XCTAssertEqual(found[0].shortName, "AirPods Pro")
        XCTAssertTrue(found[0].isLow)
    }
}
