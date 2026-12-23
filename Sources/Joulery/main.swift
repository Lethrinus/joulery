import AppKit

let args = CommandLine.arguments
if args.contains("--shot") {
    _ = NSApplication.shared
    try MainActor.assumeIsolated { try shoot(args) }
} else if args.contains("--list") {
    // For bug reports: every device as one line, without names or serial numbers.
    for device in [Local.mac()].compactMap({ $0 }) + Local.bluetooth() {
        let parts = [Device.Part.left, .right, .box].compactMap { part in
            device.level(of: part).map { "\(part) \($0)" + (device.charging?.contains(part) == true ? " charging" : "") + (device.asleep?.contains(part) == true ? " asleep" : "") }
        }
        print(device.kind, device.link, percent(device.level), device.isCharging ? "charging" : "not charging", parts.joined(separator: ", "))
    }
    do {
        let reader = PhoneReader()
        let phones = try reader.attached(everyLink: true)
        if phones.isEmpty { print("no phone in reach") }
        for phone in phones {
            do {
                let device = try reader.read(phone)
                print(device.kind, device.link, percent(device.level), device.isCharging ? "charging" : "not charging")
            } catch { print("phone", phone.isWifi ? "wifi" : "cable", error.localizedDescription) }
        }
    } catch { print("usbmuxd:", error.localizedDescription) }
} else if args.contains("--icon") {
    try MainActor.assumeIsolated { try drawIcon(to: args.last!) }
} else {
    let delegate = MainActor.assumeIsolated { App() }
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
