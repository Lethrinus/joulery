import AppKit
import SwiftUI
import UserNotifications

@MainActor final class Model: ObservableObject {
    @Published var devices: [Device] = []
    @Published var phoneTrouble: String?
    /// A phone on the cable whose Wi-Fi switch is off: worth one question.
    @Published var canGoWireless: PhoneReader.Attached?
    /// How the switch went, until the cable is out.
    @Published var wirelessNote: String?
    @Published var isPinned = UserDefaults.standard.bool(forKey: "isPinned") { didSet { UserDefaults.standard.set(isPinned, forKey: "isPinned") } }
    @Published var alerts = UserDefaults.standard.bool(forKey: "alerts") { didSet { UserDefaults.standard.set(alerts, forKey: "alerts") } }
    @Published private var chosen = UserDefaults.standard.string(forKey: "chosen") { didSet { UserDefaults.standard.set(chosen, forKey: "chosen") } }
    @Published var now = Date()
    /// The device under the pointer. Not `@State`, which only builds with the full Xcode.
    @Published var hovered: String?
    var isShot = false
    private var isReading = false
    private var warned: [String: Int] = [:]
    private var bluetooth: [Device] = []
    private var bluetoothAt = Date.distantPast

    init(shot: [Device]? = nil) {
        if let shot { devices = shot; isShot = true; return }
        // The last known phone, so its place is not empty until it answers.
        if let data = UserDefaults.standard.data(forKey: "phones"), let phones = try? JSONDecoder().decode([Device].self, from: data) {
            devices = phones.filter { now.timeIntervalSince($0.readAt) < 24 * 3600 }
        }
    }

    var hasPhone: Bool { devices.contains { $0.kind == .phone || $0.kind == .tablet } }

    /// The device in the menu bar: the one the person clicked, else the phone, else this Mac.
    var shown: Device? {
        devices.first { $0.id == chosen } ?? devices.first { $0.kind == .phone } ?? devices.first { $0.kind == .mac } ?? devices.first
    }
    func choose(_ device: Device) { chosen = device.id }

    var headline: String {
        let low = devices.filter { $0.isLow && !$0.isOld(now) }.sorted { $0.level < $1.level }
        if let first = low.first {
            return low.count == 1 ? String(localized: "\(first.shortName) needs a charge")
                : String(localized: "\(low.count) devices need a charge")
        }
        if let one = devices.first(where: { $0.isCharging && $0.level < 100 }) { return String(localized: "\(one.shortName) is charging") }
        return devices.isEmpty ? String(localized: "Looking for devices") : String(localized: "Everything has enough charge")
    }

    func refresh(all: Bool = false) {
        guard !isReading, !isShot else { return }
        isReading = true
        let bluetoothDue = all || Date().timeIntervalSince(bluetoothAt) > 110
        Task.detached(priority: .utility) {
            let mac = Local.mac()
            let accessories = bluetoothDue ? Local.bluetooth() : nil
            let reader = PhoneReader()
            var phones: [Device] = []
            var trouble: String?
            var wireless: PhoneReader.Attached?
            do {
                for phone in try reader.attached() {
                    do {
                        phones.append(try reader.read(phone))
                        if !phone.isWifi, try !reader.isWifiOn(phone) { wireless = phone }
                    } catch { trouble = error.localizedDescription }
                }
            } catch { trouble = error.localizedDescription }
            let (foundPhones, foundTrouble, foundWireless) = (phones, trouble, wireless)
            await MainActor.run { self.take(mac, accessories, foundPhones, foundTrouble, foundWireless) }
        }
    }

    private func take(_ mac: Device?, _ accessories: [Device]?, _ phones: [Device], _ trouble: String?, _ wireless: PhoneReader.Attached?) {
        isReading = false
        now = Date()
        if let accessories { bluetooth = accessories.map(withCase); bluetoothAt = now }
        // A phone out of reach keeps its last value for a day, marked with its age.
        let gone = devices.filter { old in (old.kind == .phone || old.kind == .tablet) && !phones.contains { $0.id == old.id } && now.timeIntervalSince(old.readAt) < 24 * 3600 }
        let allPhones = (phones + gone).sorted { $0.name < $1.name }
        devices = allPhones + [mac].compactMap { $0 } + bluetooth
        phoneTrouble = trouble
        canGoWireless = wireless
        if !phones.contains(where: { $0.link == .cable }) { wirelessNote = nil }
        if let data = try? JSONEncoder().encode(allPhones) { UserDefaults.standard.set(data, forKey: "phones") }
        warn()
    }

    private struct Reading: Codable { let level: Int; let at: Date }

    /// macOS forgets a charging case soon after its lid closes, so its last level stays for a day.
    private func withCase(_ device: Device) -> Device {
        guard device.kind == .buds else { return device }
        let key = "case \(device.id)"
        if let level = device.box {
            UserDefaults.standard.set(try? JSONEncoder().encode(Reading(level: level, at: now)), forKey: key)
            return device
        }
        guard let last = UserDefaults.standard.data(forKey: key).flatMap({ try? JSONDecoder().decode(Reading.self, from: $0) }),
              now.timeIntervalSince(last.at) < 24 * 3600 else { return device }
        var device = device
        device.box = last.level
        device.asleep = (device.asleep ?? []).union([.box])
        return device
    }

    func goWireless() {
        guard let phone = canGoWireless else { return }
        Task.detached {
            let result = Result { try PhoneReader().turnOnWifi(phone) }
            await MainActor.run {
                switch result {
                case .success:
                    self.canGoWireless = nil
                    self.wirelessNote = String(localized: "Done, you can unplug the cable")
                case .failure(let error):
                    self.wirelessNote = String(localized: "Not turned on: \(error.localizedDescription). In Finder, select the phone and tick \"Show this iPhone when on Wi-Fi\".")
                }
            }
        }
    }

    func setAlerts(_ isOn: Bool) {
        guard isOn else { alerts = false; return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { isAllowed, _ in
            Task { @MainActor in self.alerts = isAllowed }
        }
    }

    /// Once at 20 and once at 10, until the device is charged again.
    private func warn() {
        for device in devices where !device.isOld(now) {
            let mark = device.isCritical ? 10 : device.isLow ? 20 : 100
            defer { warned[device.id] = mark }
            guard alerts, mark < warned[device.id] ?? 100 else { continue }
            let note = UNMutableNotificationContent()
            note.title = String(localized: "\(device.shortName) needs a charge")
            note.body = String(localized: "\(percent(device.level)) remaining")
            note.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: device.id, content: note, trigger: nil))
        }
    }
}
