import Foundation
import Security

/// Reads an iPhone's or iPad's battery the way Finder does: through the Mac's own `usbmuxd`,
/// which carries both the cable and Wi-Fi, and the phone's `lockdownd`.
///
/// The Mac keeps a pairing record from the moment the person tapped Trust. Its key opens the
/// encrypted session; it is held in memory for one read and never written or sent anywhere.
struct PhoneReader {
    var socketPath = "/var/run/usbmuxd"

    struct Trouble: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    struct Attached { let number: Int; let serial: String; let isWifi: Bool }

    /// Every phone in reach. One that is on the cable and on Wi-Fi counts once, as on the cable,
    /// unless `everyLink` asks for both.
    func attached(everyLink: Bool = false) throws -> [Attached] {
        let answer = try Mux(socketPath).ask(["MessageType": "ListDevices"])
        let all = (answer["DeviceList"] as? [[String: Any]] ?? []).compactMap { entry -> Attached? in
            guard let about = entry["Properties"] as? [String: Any], let number = entry["DeviceID"] as? Int,
                  let serial = about["SerialNumber"] as? String else { return nil }
            return Attached(number: number, serial: serial, isWifi: about["ConnectionType"] as? String == "Network")
        }
        if everyLink { return all }
        return Dictionary(grouping: all, by: \.serial).values.compactMap { $0.first { !$0.isWifi } ?? $0.first }
    }

    func read(_ phone: Attached) throws -> Device {
        try session(phone) { lockdown in
            let battery = try lockdown.value(domain: "com.apple.mobile.battery") as? [String: Any] ?? [:]
            guard let level = battery["BatteryCurrentCapacity"] as? Int else { throw Trouble(String(localized: "The phone did not report its battery")) }
            let name = try lockdown.value(key: "DeviceName") as? String ?? "iPhone"
            let family = try lockdown.value(key: "DeviceClass") as? String ?? "iPhone"
            return Device(id: phone.serial, name: name, kind: family == "iPad" ? .tablet : .phone, level: min(max(level, 0), 100),
                          isCharging: battery["BatteryIsCharging"] as? Bool ?? false, link: phone.isWifi ? .wifi : .cable)
        }
    }

    /// The same switch as Finder's "Show this iPhone when on Wi-Fi".
    func isWifiOn(_ phone: Attached) throws -> Bool {
        try session(phone) { try $0.value(domain: "com.apple.mobile.wireless_lockdown", key: "EnableWifiConnections") as? Bool ?? false }
    }

    func turnOnWifi(_ phone: Attached) throws {
        try session(phone) { try $0.set(true, domain: "com.apple.mobile.wireless_lockdown", key: "EnableWifiConnections") }
        guard try isWifiOn(phone) else { throw Trouble(String(localized: "The phone did not keep the setting")) }
    }

    private func session<T>(_ phone: Attached, _ work: (Lockdown) throws -> T) throws -> T {
        let found = try Mux(socketPath).ask(["MessageType": "ReadPairRecord", "PairRecordID": phone.serial])
        guard let data = found["PairRecordData"] as? Data, let record = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw Trouble(String(localized: "Trust this Mac on the phone first"))
        }
        let line = try Mux(socketPath)
        // The port travels in network byte order.
        let opened = try line.ask(["MessageType": "Connect", "DeviceID": phone.number, "PortNumber": Int(UInt16(62078).bigEndian)])
        guard opened["Number"] as? Int == 0 else { throw Trouble(String(localized: "Could not reach the phone")) }
        let lockdown = Lockdown(line.wire)
        try lockdown.start(record)
        defer { lockdown.stop() }
        return try work(lockdown)
    }

    /// Calls `changed` whenever a phone comes or goes; blocks its thread.
    func watch(_ changed: @escaping () -> Void) {
        while true {
            if let mux = try? Mux(socketPath, timeout: 0), (try? mux.ask(["MessageType": "Listen"])) != nil {
                while (try? mux.next()) != nil { changed() }
            }
            sleep(10)
        }
    }
}

/// A connected socket that reads and writes whole pieces.
final class Wire {
    let file: Int32
    init(path: String, timeout: Int) throws {
        file = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let room = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < room else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        var wait = timeval(tv_sec: timeout, tv_usec: 0)
        var yes: Int32 = 1
        setsockopt(file, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(file, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(file, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard result == 0 else { close(file); throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    }
    deinit { close(file) }

    func send(_ data: Data) throws {
        var sent = 0
        try data.withUnsafeBytes { bytes in
            while sent < data.count {
                let count = write(file, bytes.baseAddress! + sent, data.count - sent)
                guard count > 0 else { throw POSIXError(.EPIPE) }
                sent += count
            }
        }
    }

    func receive(_ count: Int) throws -> Data {
        guard count >= 0, count < 16 << 20 else { throw POSIXError(.EMSGSIZE) }
        var data = Data(count: count)
        var got = 0
        try data.withUnsafeMutableBytes { bytes in
            while got < count {
                let more = Darwin.read(file, bytes.baseAddress! + got, count - got)
                guard more > 0 else { throw POSIXError(more == 0 ? .ECONNRESET : .ETIMEDOUT) }
                got += more
            }
        }
        return data
    }
}

/// `usbmuxd`'s own protocol: a 16-byte little-endian header, then a property list.
final class Mux {
    let wire: Wire
    init(_ path: String, timeout: Int = 6) throws { wire = try Wire(path: path, timeout: timeout) }

    func ask(_ message: [String: Any]) throws -> [String: Any] {
        let full = message.merging(["ClientVersionString": "joulery", "ProgName": "Joulery", "kLibUSBMuxVersion": 3]) { mine, _ in mine }
        let body = try PropertyListSerialization.data(fromPropertyList: full, format: .xml, options: 0)
        var packet = Data()
        for number in [UInt32(16 + body.count), 1, 8, 1] { withUnsafeBytes(of: number.littleEndian) { packet.append(contentsOf: $0) } }
        try wire.send(packet + body)
        return try next()
    }

    func next() throws -> [String: Any] {
        let head = try wire.receive(16)
        let size = head.prefix(4).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        return try PropertyListSerialization.propertyList(from: wire.receive(size - 16), format: nil) as? [String: Any] ?? [:]
    }
}

/// The phone's settings service: a 4-byte big-endian length, then a property list, inside TLS.
final class Lockdown {
    private let wire: Wire
    private var tls: SSLContext?
    private var id: String?
    init(_ wire: Wire) { self.wire = wire }

    func start(_ record: [String: Any]) throws {
        guard let host = record["HostID"] as? String, let bus = record["SystemBUID"] as? String else { throw PhoneReader.Trouble("pairing record") }
        let answer = try ask(["Request": "StartSession", "HostID": host, "SystemBUID": bus])
        if let refused = answer["Error"] as? String {
            throw PhoneReader.Trouble(refused == "InvalidHostID" ? String(localized: "Trust this Mac on the phone first")
                : refused == "PasswordProtected" ? String(localized: "Unlock the phone once") : refused)
        }
        id = answer["SessionID"] as? String
        if answer["EnableSessionSSL"] as? Bool == true { try secure(record) }
    }

    func stop() {
        if let id { _ = try? ask(["Request": "StopSession", "SessionID": id]) }
        if let tls { SSLClose(tls) }
        tls = nil
    }

    func value(domain: String? = nil, key: String? = nil) throws -> Any? {
        var message: [String: Any] = ["Request": "GetValue"]
        message["Domain"] = domain
        message["Key"] = key
        return try ask(message)["Value"]
    }

    func set(_ value: Any, domain: String, key: String) throws {
        let answer = try ask(["Request": "SetValue", "Domain": domain, "Key": key, "Value": value])
        if let refused = answer["Error"] as? String { throw PhoneReader.Trouble(refused) }
    }

    private func ask(_ message: [String: Any]) throws -> [String: Any] {
        let body = try PropertyListSerialization.data(fromPropertyList: message.merging(["Label": "Joulery"]) { mine, _ in mine }, format: .xml, options: 0)
        try send(withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body)
        let size = try receive(4).reduce(0) { $0 << 8 | Int($1) }
        return try PropertyListSerialization.propertyList(from: receive(size), format: nil) as? [String: Any] ?? [:]
    }

    private func send(_ data: Data) throws {
        guard let tls else { return try wire.send(data) }
        var sent = 0
        try data.withUnsafeBytes { bytes in
            while sent < data.count {
                var count = 0
                try check(SSLWrite(tls, bytes.baseAddress! + sent, data.count - sent, &count))
                sent += count
            }
        }
    }

    private func receive(_ size: Int) throws -> Data {
        guard let tls else { return try wire.receive(size) }
        guard size >= 0, size < 16 << 20 else { throw POSIXError(.EMSGSIZE) }
        var data = Data(count: size)
        var got = 0
        try data.withUnsafeMutableBytes { bytes in
            while got < size {
                var count = 0
                let status = SSLRead(tls, bytes.baseAddress! + got, size - got, &count)
                got += count
                if got < size { try check(status) }
            }
        }
        return data
    }

    private func check(_ status: OSStatus) throws {
        if status != errSecSuccess { throw PhoneReader.Trouble(String(localized: "No secure connection to the phone (\(status))")) }
    }

    /// Upgrades the open socket: this Mac shows its pairing certificate, and the phone must
    /// answer with the certificate it had when the two were paired.
    private func secure(_ record: [String: Any]) throws {
        guard let context = SSLCreateContext(nil, .clientSide, .streamType),
              let phone = (record["DeviceCertificate"] as? Data).flatMap(Lockdown.certificate) else { throw PhoneReader.Trouble("TLS") }
        let me = try Lockdown.identity(record)
        try check(SSLSetIOFuncs(context, { connection, data, length in
            let file = connection.assumingMemoryBound(to: Int32.self).pointee
            var got = 0
            while got < length.pointee {
                let more = Darwin.read(file, data + got, length.pointee - got)
                if more <= 0 { length.pointee = got; return more == 0 ? errSSLClosedGraceful : errSSLClosedAbort }
                got += more
            }
            return errSecSuccess
        }, { connection, data, length in
            let file = connection.assumingMemoryBound(to: Int32.self).pointee
            var sent = 0
            while sent < length.pointee {
                let more = Darwin.write(file, data + sent, length.pointee - sent)
                if more <= 0 { length.pointee = sent; return errSSLClosedAbort }
                sent += more
            }
            return errSecSuccess
        }))
        file.pointee = wire.file
        try check(SSLSetConnection(context, file))
        try check(SSLSetCertificate(context, [me] as CFArray))
        try check(SSLSetSessionOption(context, .breakOnServerAuth, true))
        var status = SSLHandshake(context)
        guard status == errSSLPeerAuthCompleted else { return try check(status == errSecSuccess ? errSSLPeerBadCert : status) }
        var trust: SecTrust?
        try check(SSLCopyPeerTrust(context, &trust))
        guard let shown = trust.flatMap({ SecTrustCopyCertificateChain($0) as? [SecCertificate] })?.first,
              SecCertificateCopyData(shown) as Data == SecCertificateCopyData(phone) as Data else {
            throw PhoneReader.Trouble(String(localized: "The phone's identity did not match"))
        }
        status = SSLHandshake(context)
        try check(status)
        tls = context
    }
    private let file = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    deinit { file.deallocate() }

    static func certificate(_ pem: Data) -> SecCertificate? {
        let lines = String(decoding: pem, as: UTF8.self).split(whereSeparator: \.isNewline)
        guard let from = lines.firstIndex(where: { $0.contains("BEGIN CERTIFICATE") }), let to = lines.firstIndex(where: { $0.contains("END CERTIFICATE") }), from < to,
              let der = Data(base64Encoded: lines[(from + 1)..<to].joined()) else { return nil }
        return SecCertificateCreateWithData(nil, der as CFData)
    }

    /// Joins the record's certificate and key in memory. The public ways to do this all write
    /// the key into a keychain first; this call is the one that does not.
    static func identity(_ record: [String: Any]) throws -> SecIdentity {
        typealias Create = @convention(c) (CFAllocator?, SecCertificate, SecKey) -> Unmanaged<SecIdentity>?
        var format = SecExternalFormat.formatUnknown
        var type = SecExternalItemType.itemTypePrivateKey
        var items: CFArray?
        guard let pem = record["HostPrivateKey"] as? Data, let certificate = (record["HostCertificate"] as? Data).flatMap(certificate),
              SecItemImport(pem as CFData, nil, &format, &type, [], nil, nil, &items) == errSecSuccess,
              let first = (items as? [AnyObject])?.first, CFGetTypeID(first) == SecKeyGetTypeID(),
              let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecIdentityCreate"),
              let identity = unsafeBitCast(symbol, to: Create.self)(nil, certificate, first as! SecKey) else {
            throw PhoneReader.Trouble(String(localized: "Could not read the pairing record"))
        }
        return identity.takeRetainedValue()
    }
}
