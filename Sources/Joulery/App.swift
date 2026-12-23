import AppKit
import Combine
import ServiceManagement
import SwiftUI

final class Host<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = Model()
    var item: NSStatusItem!
    var panel: NSPanel!
    var watching = Set<AnyCancellable>()
    var timer: Timer?
    var outside: Any?

    func applicationDidFinishLaunching(_ note: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "joulery"
        item.button?.target = self
        item.button?.action = #selector(pressed)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let host = Host(rootView: Shelf(model: model) { [weak self] in self?.menu() })
        host.sizingOptions = [.intrinsicContentSize]
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = .statusBar
        panel.delegate = self

        model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.changed() }.store(in: &watching)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { if let self, !self.model.isPinned { self.panel.orderOut(nil) } }
        }
        timer = .scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.model.refresh() } }
        // A cable going in or out shows at once.
        Thread.detachNewThread { [model] in PhoneReader().watch {
            // The second time because a phone says it is charging only a few seconds later.
            for wait in [1.0, 6.0] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { model.refresh() } }
        } }
        changed()
        model.refresh(all: true)
        if model.isPinned { show() }
    }

    func changed() {
        let device = model.shown
        item.button?.image = device.map(glyph)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        item.button?.title = device.map { " " + percent($0.level) } ?? ""
        item.button?.setAccessibilityLabel(device.map { "\($0.name), \(percent($0.level))" } ?? "Joulery")
        if item.button?.image == nil { item.button?.image = NSImage(systemSymbolName: "battery.50percent", accessibilityDescription: "Joulery") }
        fit()
    }

    /// The chosen device, small, filled to its level; coloured only when it wants attention.
    func glyph(_ device: Device) -> NSImage {
        let size: NSSize = switch device.kind {
        case .phone: .init(width: 10, height: 16)
        case .tablet: .init(width: 13, height: 16)
        case .buds, .headphones, .mouse: .init(width: 11, height: 15)
        default: .init(width: 20, height: 13)
        }
        let tint: NSColor? = device.isCharging ? NSColor(.charge) : device.isCritical ? NSColor(.critical) : device.isLow ? NSColor(.low) : nil
        let image = NSImage(size: size, flipped: false) { box in
            (tint ?? .black).set()
            let edge = NSBezierPath(roundedRect: box.insetBy(dx: 0.6, dy: 0.6), xRadius: 3, yRadius: 3)
            edge.lineWidth = 1.2
            edge.stroke()
            let inside = box.insetBy(dx: 2.2, dy: 2.2)
            NSBezierPath(roundedRect: NSRect(x: inside.minX, y: inside.minY, width: inside.width, height: max(1, inside.height * Double(device.level) / 100)), xRadius: 1, yRadius: 1).fill()
            return true
        }
        image.isTemplate = tint == nil
        return image
    }

    func fit() {
        guard panel.isVisible, let size = panel.contentView?.intrinsicContentSize, size.width > 0, size != panel.frame.size else { return }
        let old = panel.frame
        place(NSPoint(x: old.midX - size.width / 2, y: old.maxY - size.height), size)
    }

    func place(_ point: NSPoint, _ size: NSSize) {
        let screen = (item.button?.window?.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(point.x, screen.minX + 8), screen.maxX - size.width - 8)
        let y = min(max(point.y, screen.minY + 8), screen.maxY - size.height)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }

    func show() {
        guard let host = panel.contentView, let button = item.button?.window?.frame else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.intrinsicContentSize
        let saved = model.isPinned ? UserDefaults.standard.array(forKey: "place") as? [Double] : nil
        place(NSPoint(x: saved?.first ?? button.midX - size.width / 2, y: (saved?.last ?? button.minY - 6) - size.height), size)
        panel.orderFrontRegardless()
        model.refresh(all: true)
    }

    func windowDidMove(_ note: Notification) {
        if model.isPinned { UserDefaults.standard.set([panel.frame.minX, panel.frame.maxY], forKey: "place") }
    }

    @objc func pressed() {
        if NSApp.currentEvent?.type == .rightMouseUp { menu() } else if panel.isVisible { panel.orderOut(nil) } else { show() }
    }

    func menu() {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ isOn: Bool = false) {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            row.target = self
            row.state = isOn ? .on : .off
        }
        add(String(localized: "Tell me when a battery is low"), #selector(toggleAlerts), model.alerts)
        // A Homebrew copy moves with every version, which a login item does not survive; there it is `brew services`.
        if !Bundle.main.bundleURL.resolvingSymlinksInPath().path.contains("/Cellar/") {
            add(String(localized: "Start at login"), #selector(toggleLogin), SMAppService.mainApp.status == .enabled)
        }
        add(String(localized: "Refresh now"), #selector(refreshNow))
        menu.addItem(.separator())
        add(String(localized: "Quit Joulery"), #selector(quit))
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc func toggleAlerts() { model.setAlerts(!model.alerts) }
    @objc func refreshNow() { model.refresh(all: true) }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
}

/// `--shot out.png --data devices.json [--light]`: draws the window to a file.
@MainActor func shoot(_ args: [String]) throws {
    func value(_ name: String) -> String { args[args.firstIndex(of: name)! + 1] }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .secondsSince1970
    let host = NSHostingView(rootView: Shelf(model: Model(shot: try decoder.decode([Device].self, from: Data(contentsOf: URL(fileURLWithPath: value("--data")))))) {})
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: args.contains("--light") ? .aqua : .darkAqua)
    window.backgroundColor = .clear
    window.contentView = host
    window.setContentSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    let size = host.bounds.size
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    host.cacheDisplay(in: host.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: value("--shot")))
}

/// `--icon out.png`: the app's icon, the phone figure with its charge.
@MainActor func drawIcon(to path: String) throws {
    let art = ZStack {
        RoundedRectangle(cornerRadius: 186, style: .continuous).fill(Color(light: 0x0E3B26, dark: 0x0E3B26))
        ZStack {
            Liquid(level: 0.62, phase: 0.6, swell: 16).fill(Color(light: 0x35D76C, dark: 0x35D76C)).clipShape(RoundedRectangle(cornerRadius: 52, style: .continuous)).padding(34)
            RoundedRectangle(cornerRadius: 86, style: .continuous).strokeBorder(.white, lineWidth: 18)
            Capsule().fill(.white).frame(width: 84, height: 22).frame(maxHeight: .infinity, alignment: .top).padding(.top, 58)
        }
        .frame(width: 310, height: 600)
    }
    .frame(width: 824, height: 824).padding(100)
    let renderer = ImageRenderer(content: art)
    guard let image = renderer.cgImage else { return }
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
