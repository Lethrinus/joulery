import Foundation
import IOKit.ps
import SystemConfiguration

enum Local {
    /// This Mac's own battery; nil on a desktop Mac.
    static func mac() -> Device? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let about = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  about[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, let now = about[kIOPSCurrentCapacityKey] as? Int else { continue }
            let full = about[kIOPSMaxCapacityKey] as? Int ?? 100
            let isCharging = about[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = about[isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return Device(id: "mac", name: SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac", kind: .mac, level: now * 100 / max(full, 1),
                          isCharging: isCharging, minutes: minutes.flatMap { $0 > 0 ? $0 : nil }, link: .builtIn)
        }
        return nil
    }

    /// Connected Bluetooth devices, as System Information lists them: needs no Bluetooth permission.
    static func bluetooth() -> [Device] {
        let task = Process()
        let out = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPBluetoothDataType", "-json"]
        task.standardOutput = out
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return parse(data)
    }

    static func parse(_ data: Data) -> [Device] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let parts = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        return parts.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }.flatMap { $0 }.compactMap { name, value in
            guard let about = value as? [String: Any] else { return nil }
            // "%16" on a Turkish Mac, "16%" on an English one.
            func level(_ key: String) -> Int? { (about["device_batteryLevel\(key)"] as? String).flatMap { Int($0.filter(\.isNumber)) } }
            let (left, right, main) = (level("Left"), level("Right"), level("Main"))
            guard let lowest = [left, right].compactMap({ $0 }).min() ?? main else { return nil }
            let kind: Device.Kind = switch about["device_minorType"] as? String {
            case _ where left != nil || right != nil: .buds
            case "Headphones", "Headset": .headphones
            case "Keyboard": .keyboard
            case "Mouse": .mouse
            case "Trackpad": .trackpad
            default: .other
            }
            return Device(id: about["device_address"] as? String ?? name, name: name, kind: kind, level: lowest, left: left, right: right, box: level("Case"), link: .bluetooth)
        }
    }
}
