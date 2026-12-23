import Foundation

struct Device: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case mac, phone, tablet, buds, headphones, keyboard, mouse, trackpad, other }
    enum Part: String, Codable { case left = "Left", right = "Right", box = "Case" }
    enum Link: String, Codable { case builtIn, bluetooth, cable, wifi }

    var id: String
    var name: String
    var kind: Kind
    var level: Int
    var left: Int?
    var right: Int?
    var box: Int?
    /// Of earbuds: the parts that charge now, and those macOS last heard of a while ago, as it
    /// does once they lie in a closed case.
    var charging: Set<Part>?
    var asleep: Set<Part>?
    var isCharging = false
    var minutes: Int?
    var link: Link
    var readAt = Date()

    /// The name without its owner: "Ada's AirPods Pro" is "AirPods Pro" on a small label.
    var shortName: String {
        let known = ["MacBook Pro", "MacBook Air", "AirPods Pro", "AirPods Max", "AirPods", "Magic Keyboard", "Magic Mouse", "Magic Trackpad", "MacBook"]
        return known.first { name.localizedCaseInsensitiveContains($0) } ?? name
    }

    func level(of part: Part) -> Int? {
        switch part {
        case .left: left
        case .right: right
        case .box: box
        }
    }

    /// One part as a device of its own, to draw it.
    func only(_ part: Part) -> Device {
        Device(id: id, name: name, kind: kind, level: level(of: part) ?? 0, isCharging: charging?.contains(part) ?? false, link: link)
    }

    var isLow: Bool { !isCharging && level <= 20 }
    var isCritical: Bool { !isCharging && level <= 10 }
    func isOld(_ now: Date) -> Bool { now.timeIntervalSince(readAt) > 15 * 60 }
}

/// English, or a language in `Resources`: the Mac's own, or the one chosen for Joulery in System Settings.
let appLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

/// "64%" in English, "%64" in Turkish.
func percent(_ level: Int) -> String { level.formatted(.percent.locale(appLocale)) }

func span(_ minutes: Int) -> String {
    let (hours, rest) = (minutes / 60, minutes % 60)
    if hours == 0 { return String(localized: "\(rest) min") }
    return rest == 0 ? String(localized: "\(hours) h") : String(localized: "\(hours) h \(rest) min")
}
