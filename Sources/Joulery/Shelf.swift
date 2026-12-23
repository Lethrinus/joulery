import SwiftUI

struct DeviceView: View {
    let device: Device
    let isShown: Bool
    let now: Date
    let isOver: Bool
    let hover: (Bool) -> Void
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                Figure(device: device).frame(height: 84, alignment: .bottom)
                VStack(spacing: 1) {
                    HStack(spacing: 3) {
                        if device.isCharging { Image(systemName: "bolt.fill").font(.system(size: 11)).foregroundStyle(Color.charge) }
                        if device.isLow { Image(systemName: "exclamationmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Color.of(device)) }
                        Text(percent(device.level)).font(.system(size: 19, weight: .semibold)).monospacedDigit()
                    }
                    Text(device.shortName).font(.system(size: 11, weight: isShown ? .semibold : .regular)).lineLimit(1)
                    Text(note).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .opacity(device.isOld(now) ? 0.5 : 1)
            .padding(.horizontal, 8).padding(.vertical, 8)
            .frame(minWidth: 92)
            .background(.primary.opacity(isOver ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover(perform: hover)
        .help(device.asleep?.isEmpty == false ? String(localized: "Dimmed: the last value before the case closed") : String(localized: "\(device.name): show in the menu bar"))
        .accessibilityLabel("\(device.name), \(percent(device.level)), \(note)")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    var note: String {
        if device.isOld(now) { return String(localized: "\(span(Int(now.timeIntervalSince(device.readAt) / 60))) ago") }
        if device.level == 100 && device.kind != .buds { return String(localized: "full") }
        if let minutes = device.minutes { return device.isCharging ? String(localized: "full in \(span(minutes))") : String(localized: "\(span(minutes)) left") }
        let parts = [device.left.map { String(localized: "left \($0)") }, device.right.map { String(localized: "right \($0)") }, device.box.map { String(localized: "case \($0)") }].compactMap { $0 }
        if !parts.isEmpty { return parts.joined(separator: ", ") }
        if device.isCharging { return String(localized: "charging") }
        switch device.link {
        case .cable: return String(localized: "on the cable")
        case .wifi: return "Wi-Fi"
        case .bluetooth: return "Bluetooth"
        case .builtIn: return String(localized: "on battery")
        }
    }
}

struct PhoneInvite: View {
    let trouble: String?
    var body: some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                .overlay { Image(systemName: "cable.connector").font(.system(size: 15)).foregroundStyle(.secondary) }
                .frame(width: 40, height: 82).frame(height: 84, alignment: .bottom)
            Text(trouble ?? String(localized: "Connect your iPhone once with its cable"))
                .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3).frame(width: 96)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.vertical, 8).frame(width: 104)
    }
}

struct Shelf: View {
    @ObservedObject var model: Model
    let menu: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text(model.headline).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 12)
                icon(model.isPinned ? "pin.fill" : "pin", model.isPinned ? String(localized: "Stop keeping on top") : String(localized: "Keep on top")) { model.isPinned.toggle() }
                icon("gearshape", String(localized: "Settings"), action: menu)
            }
            .padding(.leading, 8)
            // Up to four side by side, then a second row.
            let cells = model.devices.count + (model.hasPhone ? 0 : 1)
            let rows = stride(from: 0, to: cells, by: 4).map { $0..<min($0 + 4, cells) }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(rows, id: \.lowerBound) { row in
                    HStack(alignment: .top, spacing: 2) {
                        ForEach(row, id: \.self) { place in
                            let at = model.hasPhone ? place : place - 1
                            if at < 0 { PhoneInvite(trouble: model.phoneTrouble) } else {
                                let device = model.devices[at]
                                DeviceView(device: device, isShown: device.id == model.shown?.id, now: model.now, isOver: model.hovered == device.id,
                                           hover: { model.hovered = $0 ? device.id : nil }) { model.choose(device) }
                            }
                        }
                    }
                    .fixedSize()
                }
            }
            if let note = model.wirelessNote {
                Text(note).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 290, alignment: .leading).padding(.horizontal, 8).padding(.bottom, 4)
            }
            if model.canGoWireless != nil {
                HStack {
                    Text(String(localized: "Show it without the cable too?")).font(.system(size: 11))
                    Spacer(minLength: 12)
                    Button(String(localized: "Show over Wi-Fi")) { model.goWireless() }.controlSize(.small)
                }
                .padding(.horizontal, 8).padding(.bottom, 4)
            }
        }
        .padding(10).padding(.top, 2)
        .frame(minWidth: 250)
        .fixedSize()
        .background { if model.isShot { Color(nsColor: .windowBackgroundColor) } else { Glass() } }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.12)))
    }

    func icon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).frame(width: 24, height: 24).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

struct Glass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
