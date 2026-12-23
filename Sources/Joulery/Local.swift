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
        return parse(data).map { $0.with(accessories()) }
    }

    /// Which accessory, or which part of one, is charging. macOS keeps this beside the Mac's own
    /// battery, behind a call it exports but does not document; without it only the levels show.
    static func accessories() -> [[String: Any]] {
        typealias ByType = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOPSCopyPowerSourcesByType"),
              let blob = unsafeBitCast(symbol, to: ByType.self)(4)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        return list.compactMap { IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any] }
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

extension Device {
    /// Adds what the power sources know: they only list parts that are awake.
    func with(_ sources: [[String: Any]]) -> Device {
        // The case has a name of its own, "… Case"; the group ties it to its earbuds.
        guard let group = sources.first(where: { $0["Name"] as? String == name })?["Group Identifier"] as? String else {
            var device = self
            if let own = sources.first(where: { $0["Name"] as? String == name }) { device.isCharging = own["Is Charging"] as? Bool ?? false }
            return device
        }
        var device = self
        var (awake, filling) = (Set<Part>(), Set<Part>())
        for source in sources where source["Group Identifier"] as? String == group {
            let isFilling = source["Is Charging"] as? Bool ?? false
            guard let part = (source["Part Identifier"] as? String).flatMap(Part.init) else {
                // One entry for both earbuds, or a device in one piece.
                if left != nil || right != nil { awake.formUnion([.left, .right]); if isFilling { filling.formUnion([.left, .right]) } } else { device.isCharging = isFilling }
                continue
            }
            awake.insert(part)
            if isFilling { filling.insert(part) }
            guard let level = source["Current Capacity"] as? Int else { continue }
            switch part {
            case .left: device.left = level
            case .right: device.right = level
            case .box: device.box = level
            }
        }
        guard device.kind == .buds else { return device }
        device.charging = filling
        device.asleep = Set([Part.left, .right, .box].filter { device.level(of: $0) != nil && !awake.contains($0) })
        // The number that counts is the lowest one in an ear; with none there, the lowest.
        let buds = [Part.left, .right].filter { device.level(of: $0) != nil }
        let worn = buds.filter { awake.contains($0) && !filling.contains($0) }
        device.level = (worn.isEmpty ? buds : worn).compactMap { device.level(of: $0) }.min() ?? level
        device.isCharging = worn.isEmpty && !filling.isDisjoint(with: buds)
        return device
    }
}
