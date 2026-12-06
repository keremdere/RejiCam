import Foundation

/// PTP/IP paket tipleri (ISO 15740 / CIPA DC-005). Port: 15740
enum PTPIPPacketType: UInt32 {
    case initCommandRequest = 0x01
    case initCommandAck     = 0x02
    case initEventRequest   = 0x03
    case initEventAck       = 0x04
    case initFail           = 0x05
    case operationRequest   = 0x06
    case operationResponse  = 0x07
    case event              = 0x08
    case startData          = 0x09
    case data               = 0x0A
    case cancel             = 0x0B
    case endData            = 0x0C
    case probeRequest       = 0x0D
    case probeResponse      = 0x0E
}

/// Standart PTP işlem kodları
enum PTPOperation: UInt16 {
    case getDeviceInfo = 0x1001
    case openSession   = 0x1002
    case closeSession  = 0x1003
    case getObjectInfo = 0x1008
    case getObject     = 0x1009
}

/// Standart PTP yanıt kodları
enum PTPResponse: UInt16 {
    case ok               = 0x2001
    case generalError     = 0x2002
    case sessionNotOpen   = 0x2003
    case operationNotSupported = 0x2005
    case accessDenied     = 0x200F
    case deviceBusy       = 0x2019
    case sessionAlreadyOpen = 0x201E
}

/// Little-endian ikili veri yazıcı
struct ByteWriter {
    private(set) var data = Data()

    mutating func u8(_ v: UInt8)   { data.append(v) }
    mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func u64(_ v: UInt64) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func bytes(_ d: Data) { data.append(d) }

    /// PTP/IP "friendly name": UTF-16LE, sıfır ile biten
    mutating func utf16z(_ s: String) {
        for unit in s.utf16 { u16(unit) }
        u16(0)
    }
}

/// Little-endian ikili veri okuyucu
struct ByteReader {
    let data: Data
    private(set) var offset: Int = 0

    init(_ data: Data) { self.data = Data(data) } // indeksleri 0'dan başlat

    var remaining: Int { data.count - offset }

    mutating func u8() throws -> UInt8 {
        guard remaining >= 1 else { throw PTPError.malformed }
        defer { offset += 1 }
        return data[offset]
    }
    mutating func u16() throws -> UInt16 {
        guard remaining >= 2 else { throw PTPError.malformed }
        defer { offset += 2 }
        return UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }
    mutating func u32() throws -> UInt32 {
        guard remaining >= 4 else { throw PTPError.malformed }
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(data[offset + i]) << (8 * i) }
        offset += 4
        return v
    }
    mutating func u64() throws -> UInt64 {
        guard remaining >= 8 else { throw PTPError.malformed }
        var v: UInt64 = 0
        for i in 0..<8 { v |= UInt64(data[offset + i]) << (8 * i) }
        offset += 8
        return v
    }
    mutating func bytes(_ n: Int) throws -> Data {
        guard remaining >= n else { throw PTPError.malformed }
        defer { offset += n }
        return data.subdata(in: offset..<(offset + n))
    }
    mutating func rest() -> Data {
        defer { offset = data.count }
        return data.subdata(in: offset..<data.count)
    }
}

enum PTPError: LocalizedError {
    case malformed
    case connectionFailed(String)
    case initFailed(UInt32)
    case response(UInt16)
    case timeout
    case notConnected
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .malformed: return "Kameradan bozuk veri geldi"
        case .connectionFailed(let m): return "Bağlantı hatası: \(m)"
        case .initFailed(let r): return "Kamera bağlantıyı reddetti (kod 0x\(String(r, radix: 16))). Kamerada 'Uzaktan Çekim' açık mı?"
        case .response(let c):
            if c == PTPResponse.accessDenied.rawValue { return "Erişim reddedildi: kullanıcı adı/şifreyi kontrol et" }
            if c == PTPResponse.deviceBusy.rawValue { return "Kamera meşgul" }
            return "Kamera hata döndü: 0x\(String(c, radix: 16, uppercase: true))"
        case .timeout: return "Kamera yanıt vermedi (zaman aşımı)"
        case .notConnected: return "Kamera bağlı değil"
        case .unsupported(let m): return m
        }
    }
}

/// Kameradan dönen bir işlemin sonucu
struct PTPResult: Sendable {
    let code: UInt16
    let params: [UInt32]
    let data: Data

    var isOK: Bool { code == PTPResponse.ok.rawValue }
}
