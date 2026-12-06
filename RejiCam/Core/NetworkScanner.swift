import Foundation

/// Ağda bulunan bir Sony kamera
struct DiscoveredCamera: Identifiable, Hashable {
    let host: String
    var friendlyName: String      // ör. "ILME-FX30"
    var model: String?
    var verified: Bool            // Sony tanıtım dosyası (dd.xml) okundu mu
    var id: String { host }

    var displayName: String {
        let n = SonyModels.marketingName(friendlyName) ?? SonyModels.marketingName(model ?? "")
        return n ?? (friendlyName.isEmpty ? "Sony kamera" : friendlyName)
    }
}

/// Sony'nin önerdiği keşif: kamera UPnP ile kendini tanıtır ve http://<ip>:80/dd.xml yayınlar
/// (UPnP aygıt tanımı). iOS'ta çok noktaya yayın (SSDP) özel izin
/// istediği için bunun yerine yerel ağdaki adresler taranır: önce dd.xml, olmazsa PTP-IP portu 15740.
enum NetworkScanner {

    /// Taranacak adresler: iPhone hotspot ağı (172.20.10.0/28) + telefonun bağlı olduğu Wi-Fi /24 ağı
    static func candidateHosts() -> [String] {
        var hosts = (2...14).map { "172.20.10.\($0)" }
        for ip in localIPv4s() where !ip.hasPrefix("172.20.10.") {
            let p = ip.split(separator: ".")
            guard p.count == 4 else { continue }
            let prefix = p[0...2].joined(separator: ".")
            hosts += (1...254).map { "\(prefix).\($0)" }.filter { $0 != ip }
        }
        // Sony'nin Wi-Fi Direct varsayılan adresi
        hosts.append("192.168.122.1")
        var seen = Set<String>()
        return hosts.filter { seen.insert($0).inserted }
    }

    static func scan() async -> [DiscoveredCamera] {
        let hosts = candidateHosts()
        let t0 = Date()
        print("[RejiCam] tarama başladı: arayüzler=\(localIPv4s()) adres=\(hosts.count)")
        var found: [DiscoveredCamera] = []
        for start in stride(from: 0, to: hosts.count, by: 64) {
            let chunk = Array(hosts[start..<min(start + 64, hosts.count)])
            await withTaskGroup(of: DiscoveredCamera?.self) { group in
                for h in chunk { group.addTask { await probe(h) } }
                for await r in group { if let r { found.append(r) } }
            }
        }
        print("[RejiCam] tarama bitti: \(String(format: "%.1f", Date().timeIntervalSince(t0)))s bulunan=\(found.map { "\($0.host) \($0.friendlyName) dd=\($0.verified)" })")
        return found.sorted { $0.host.compare($1.host, options: .numeric) == .orderedAscending }
    }

    /// Bir adresi dener: Sony dd.xml veya açık PTP-IP portu
    static func probe(_ host: String) async -> DiscoveredCamera? {
        // Önce PTP-IP portu (hızlı); kapalıysa bu adres kamera değildir
        guard await isOpen(host, port: 15740, timeout: 0.7) else { return nil }
        for port in ddPorts {
            if let xml = await httpGet(host: host, port: port, path: "/dd.xml"),
               xml.contains("DigitalImaging") || xml.contains("SonyImagingDevice") || xml.lowercased().contains("sony") {
                let name = tag("friendlyName", in: xml) ?? ""
                print("[RejiCam] \(host): dd.xml port \(port) ad=\(name)")
                return DiscoveredCamera(host: host, friendlyName: name, model: tag("modelName", in: xml), verified: true)
            }
        }
        return DiscoveredCamera(host: host, friendlyName: "", model: nil, verified: false)
    }

    /// Sony kameraların dd.xml yayınladığı bilinen portlar
    static let ddPorts: [UInt16] = [64321, 80, 61000, 8080]

    /// Sony'nin keşif adımı: dd.xml → DigitalImagingDesc.xml. PTP-IP bağlantısından önce yapılır.
    /// Dönen metin teşhis içindir (PTP sürümü, eşleştirme gerekliliği, SSH).
    static func describe(_ host: String) async -> String {
        for port in ddPorts {
            guard let dd = await httpGet(host: host, port: port, path: "/dd.xml", timeout: 2) else { continue }
            let name = tag("friendlyName", in: dd) ?? "?"
            let scpd = tag("SCPDURL", in: dd) ?? "/DigitalImagingDesc.xml"
            var info = "dd.xml:\(port) ad=\(name)"
            if let desc = await httpGet(host: host, port: port, path: scpd, timeout: 2) {
                for t in ["X_ModelName", "X_ServerType", "X_ServerVersion", "X_PTP_Versions", "X_PTP_PairingNecessity", "X_PTP_RemoteControlSupport", "X_SSH_Support"] {
                    info += " \(t)=\(tag(t, in: desc) ?? "-")"
                }
            } else {
                info += " (açıklama dosyası okunamadı: \(scpd))"
            }
            return info
        }
        return "dd.xml bulunamadı (portlar \(ddPorts))"
    }

    private static func tag(_ name: String, in xml: String) -> String? {
        guard let a = xml.range(of: "<\(name)>"), let b = xml.range(of: "</\(name)>", range: a.upperBound..<xml.endIndex) else { return nil }
        let v = xml[a.upperBound..<b.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : String(v)
    }

    /// Basit HTTP/1.0 GET (URLSession yerine ham TCP: yerel ağ için ATS istisnası gerekmez)
    static func httpGet(host: String, port: UInt16 = 80, path: String, timeout: Double = 1.2) async -> String? {
        let ch = TCPChannel(host: host, port: port)
        defer { ch.close() }
        do {
            return try await withTimeout(timeout + 1.5, onTimeout: { ch.close() }) {
                try await withTimeout(timeout, onTimeout: { ch.close() }) { try await ch.open() }
                let req = "GET \(path) HTTP/1.0\r\nHost: \(host)\r\nConnection: close\r\n\r\n"
                try await ch.send(Data(req.utf8))
                let data = try await ch.receiveAll(limit: 64 * 1024)
                guard let s = String(data: data, encoding: .utf8), s.hasPrefix("HTTP/1") , s.contains(" 200 ") else { return nil }
                return s
            }
        } catch { return nil }
    }

    static func isOpen(_ host: String, port: UInt16, timeout: Double) async -> Bool {
        let ch = TCPChannel(host: host, port: port)
        defer { ch.close() }
        do {
            try await withTimeout(timeout, onTimeout: { ch.close() }) { try await ch.open() }
            return true
        } catch { return false }
    }

    /// Wi-Fi (en0) ve hotspot (bridge*) arayüzlerinin IPv4 adresleri
    static func localIPv4s() -> [String] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var out: [String] = []
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            guard let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ifa.ifa_name)
            guard name == "en0" || name.hasPrefix("bridge") else { continue }
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
                out.append(String(cString: buf))
            }
        }
        return out
    }
}

/// Sony model kodu → bilinen ad
enum SonyModels {
    private static let names: [String: String] = [
        "ILME-FX3": "FX3", "ILME-FX3A": "FX3", "ILME-FX30": "FX30", "ILME-FX2": "FX2", "ILME-FX6": "FX6", "ILME-FR7": "FR7",
        "ILCE-1": "α1", "ILCE-1M2": "α1 II", "ILCE-9M2": "α9 II", "ILCE-9M3": "α9 III",
        "ILCE-7M3": "α7 III", "ILCE-7M4": "α7 IV", "ILCE-7M5": "α7 V", "ILCE-7SM3": "α7S III",
        "ILCE-7RM4": "α7R IV", "ILCE-7RM4A": "α7R IV", "ILCE-7RM5": "α7R V", "ILCE-7RM6": "α7R VI",
        "ILCE-7C": "α7C", "ILCE-7CM2": "α7C II", "ILCE-7CR": "α7CR", "ILCE-6700": "α6700",
        "ZV-E1": "ZV-E1", "ZV-E10": "ZV-E10", "ZV-E10M2": "ZV-E10 II", "DSC-RX1RM3": "RX1R III", "ILX-LR1": "LR1",
    ]
    static func marketingName(_ code: String) -> String? {
        let c = code.uppercased().trimmingCharacters(in: .whitespaces)
        if let n = names[c] { return n }
        return names.first { c.hasPrefix($0.key) && c.count <= $0.key.count + 2 }?.value
    }
}
