import SwiftUI

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { look in
            let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let charge = Color(light: 0x0A9A3C, dark: 0x2FCB62)
    static let low = Color(light: 0xE07B00, dark: 0xFFA02E)
    static let critical = Color(light: 0xD93036, dark: 0xFF5A5C)

    static func of(_ device: Device) -> Color {
        device.isCharging ? .charge : device.isCritical ? .critical : device.isLow ? .low : .primary.opacity(0.82)
    }
}

/// The surface of the charge: level, and a slow swell while charging.
struct Liquid: Shape {
    var level: Double
    var phase: Double
    var swell: Double
    func path(in box: CGRect) -> Path {
        let top = box.maxY - box.height * level
        var path = Path()
        path.move(to: CGPoint(x: box.minX, y: box.maxY))
        for x in stride(from: 0, through: box.width, by: 1.5) {
            let turn = Double(x / max(box.width, 1)) * 2 * Double.pi
            path.addLine(to: CGPoint(x: box.minX + x, y: top + CGFloat(sin(turn + phase) * swell)))
        }
        path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
        path.closeSubpath()
        return path
    }
}

/// A part of a device that fills with its charge.
struct Tank<Body: Shape>: View {
    let shape: Body
    let level: Int
    let color: Color
    let isCharging: Bool
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        ZStack {
            shape.fill(.primary.opacity(0.09))
            TimelineView(.animation(minimumInterval: 1 / 20, paused: !isCharging || isStill)) { time in
                Liquid(level: Double(level) / 100, phase: time.date.timeIntervalSinceReferenceDate * 2, swell: isCharging && level < 97 ? 1.6 : 0).fill(color)
            }
            .clipShape(shape)
        }
    }
}

struct Bud: Shape {
    let isLeft: Bool
    func path(in box: CGRect) -> Path {
        let head = Path(ellipseIn: CGRect(x: box.minX, y: box.minY, width: box.width, height: box.width * 0.95))
        let stem = box.width * 0.42
        return head.union(Path(roundedRect: CGRect(x: isLeft ? box.maxX - stem - 1 : box.minX + 1, y: box.minY + box.width * 0.35, width: stem, height: box.height - box.width * 0.35), cornerRadius: stem / 2))
    }
}

/// The device's own outline, filled as far as it is charged. All stand on one line.
struct Figure: View {
    let device: Device
    private var color: Color { .of(device) }
    private let line = Color.primary.opacity(0.75)

    var body: some View {
        switch device.kind {
        case .phone: screen(40, 82, radius: 11, inner: 7).overlay(alignment: .top) { Capsule().fill(line).frame(width: 11, height: 3).padding(.top, 7) }
        case .tablet: screen(62, 82, radius: 8, inner: 4.5)
        case .mac:
            VStack(spacing: 2) {
                screen(94, 62, radius: 7, inner: 4)
                UnevenRoundedRectangle(topLeadingRadius: 1, bottomLeadingRadius: 5, bottomTrailingRadius: 5, topTrailingRadius: 1).fill(line).frame(width: 112, height: 5)
            }
        case .buds:
            HStack(alignment: .bottom, spacing: 7) {
                part(.left, Bud(isLeft: true), 28, 58)
                part(.right, Bud(isLeft: false), 28, 58)
                if device.box != nil {
                    part(.box, RoundedRectangle(cornerRadius: 15, style: .continuous), 56, 44)
                        // Where the lid opens.
                        .overlay(alignment: .bottom) { line.frame(width: 56, height: 1.75).padding(.bottom, 28).opacity(isAsleep(.box) ? 0.45 : 1) }
                        .padding(.leading, 3)
                }
            }
        case .headphones: symbol("headphones", 54)
        case .keyboard: screen(92, 30, radius: 6, inner: 3)
        case .mouse: screen(40, 64, radius: 20, inner: 16, corners: .circular)
        case .trackpad: screen(74, 52, radius: 7, inner: 4)
        case .other: symbol("dot.radiowaves.left.and.right", 40)
        }
    }

    private func screen(_ width: Double, _ height: Double, radius: Double, inner: Double, corners: RoundedCornerStyle = .continuous) -> some View {
        Tank(shape: RoundedRectangle(cornerRadius: inner, style: corners), level: device.level, color: color, isCharging: device.isCharging)
            .padding(4)
            .overlay(RoundedRectangle(cornerRadius: radius, style: corners).strokeBorder(line, lineWidth: 2))
            .frame(width: width, height: height)
    }

    private func isAsleep(_ part: Device.Part) -> Bool { device.level(of: part) == nil || device.asleep?.contains(part) == true }

    private func part(_ part: Device.Part, _ shape: some Shape, _ width: Double, _ height: Double) -> some View {
        let one = device.only(part)
        return VStack(spacing: 4) {
            if one.isCharging { Image(systemName: "bolt.fill").font(.system(size: 10)).foregroundStyle(Color.charge) }
            Tank(shape: shape, level: one.level, color: .of(one), isCharging: one.isCharging)
                .padding(3)
                .overlay(shape.stroke(line, lineWidth: 1.75))
                .frame(width: width, height: height)
        }
        .opacity(isAsleep(part) ? 0.45 : 1)
    }

    private func symbol(_ name: String, _ size: Double) -> some View {
        let image = Image(systemName: name).font(.system(size: size, weight: .regular))
        return image.foregroundStyle(.primary.opacity(0.15)).overlay(alignment: .bottom) {
            GeometryReader { box in Rectangle().fill(color).frame(height: box.size.height * Double(device.level) / 100).frame(maxHeight: .infinity, alignment: .bottom) }.mask(image)
        }
    }
}
