import Foundation
import Network

/// Aynı anda tek bir PTP işleminin soket üzerinde çalışmasını sağlayan basit async kilit.
actor AsyncLock {
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func lock() async {
        if !locked { locked = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func unlock() {
        if waiters.isEmpty { locked = false } else { waiters.removeFirst().resume() }
    }
}

struct RawPacket: Sendable {
    let type: UInt32
    let payload: Data
}

/// Bir TCP bağlantısı üzerinde "tam N bayt oku" ve "gönder" sağlayan sarmalayıcı.
final class TCPChannel: @unchecked Sendable {
    let connection: NWConnection
    private let queue = DispatchQueue(label: "rejicam.tcp")

    init(host: String, port: UInt16) {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 5
        let params = NWParameters(tls: nil, tcp: tcp)
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: params)
    }

    func open() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            var resumed = false
            connection.stateUpdateHandler = { state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true; cont.resume()
                case .failed(let err):
                    resumed = true; cont.resume(throwing: PTPError.connectionFailed(err.localizedDescription))
                case .waiting(let err):
                    resumed = true; cont.resume(throwing: PTPError.connectionFailed(err.localizedDescription))
                case .cancelled:
                    resumed = true; cont.resume(throwing: PTPError.notConnected)
                default: break
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { err in
                if let err { cont.resume(throwing: PTPError.connectionFailed(err.localizedDescription)) }
                else { cont.resume() }
            })
        }
    }

    func receive(exactly count: Int) async throws -> Data {
        if count == 0 { return Data() }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, isComplete, err in
                if let err { cont.resume(throwing: PTPError.connectionFailed(err.localizedDescription)); return }
                guard let data, data.count == count else {
                    cont.resume(throwing: isComplete ? PTPError.notConnected : PTPError.malformed); return
                }
                cont.resume(returning: data)
            }
        }
    }

    /// Bir PTP/IP paketini (başlık + gövde) okur.
    func receivePacket() async throws -> RawPacket {
        var header = ByteReader(try await receive(exactly: 8))
        let length = try header.u32()
        let type = try header.u32()
        guard length >= 8, length < 64 * 1024 * 1024 else { throw PTPError.malformed }
        let payload = try await receive(exactly: Int(length) - 8)
        return RawPacket(type: type, payload: payload)
    }

    /// Bağlantı kapanana dek (en fazla `limit` bayt) her şeyi okur. HTTP/1.0 yanıtları için.
    func receiveAll(limit: Int = 128 * 1024) async throws -> Data {
        var out = Data()
        while out.count < limit {
            let (chunk, done): (Data?, Bool) = try await withCheckedThrowingContinuation { cont in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, err in
                    if let err { cont.resume(throwing: PTPError.connectionFailed(err.localizedDescription)) }
                    else { cont.resume(returning: (data, isComplete)) }
                }
            }
            if let chunk { out.append(chunk) }
            if done || chunk == nil { break }
        }
        return out
    }

    func close() { connection.cancel() }
}

/// PTP/IP istemcisi: bir komut ve bir olay (event) kanalı açar.
actor PTPIPClient {
    let host: String
    let port: UInt16
    private var command: TCPChannel?
    private var eventChannel: TCPChannel?
    private var transactionID: UInt32 = 0
    private let lock = AsyncLock()
    private var eventTask: Task<Void, Never>?
    /// Kameranın kendini tanıttığı ad (ör. ILME-FX3)
    private(set) var responderName: String?

    /// Kameradan gelen olaylar (ör. ayar değişti). (kod, parametreler)
    nonisolated let events: AsyncStream<(UInt16, [UInt32])>
    private let eventContinuation: AsyncStream<(UInt16, [UInt32])>.Continuation

    init(host: String, port: UInt16 = 15740) {
        self.host = host
        self.port = port
        var c: AsyncStream<(UInt16, [UInt32])>.Continuation!
        self.events = AsyncStream { c = $0 }
        self.eventContinuation = c
    }

    /// Kalıcı GUID: kamera bu cihazı tanısın diye her seferinde aynı gönderilir.
    private static var hostGUID: Data {
        let key = "rejicam.ptpip.guid"
        if let s = UserDefaults.standard.string(forKey: key), let u = UUID(uuidString: s) {
            return withUnsafeBytes(of: u.uuid) { Data($0) }
        }
        let u = UUID()
        UserDefaults.standard.set(u.uuidString, forKey: key)
        return withUnsafeBytes(of: u.uuid) { Data($0) }
    }

    func connect(friendlyName: String = "RejiCam") async throws {
        // 1) Komut kanalı
        let cmd = TCPChannel(host: host, port: port)
        try await cmd.open()

        var w = ByteWriter()
        w.bytes(Self.hostGUID)
        w.utf16z(friendlyName)
        w.u32(0x0001_0000) // protokol sürümü 1.0
        try await cmd.send(Self.packet(.initCommandRequest, w.data))
        print("[RejiCam] InitCommandRequest gönderildi (\(w.data.count) bayt, ad=\(friendlyName))")

        // Eşleştirmede kamera, kullanıcı OK'e basana kadar yanıt vermez: uzun bekle
        let ack = try await withTimeout(60, onTimeout: { cmd.close() }) { try await cmd.receivePacket() }
        if ack.type == PTPIPPacketType.initFail.rawValue {
            print("[RejiCam] InitFail payload: \(ack.payload.map { String(format: "%02x", $0) }.joined())")
            var r = ByteReader(ack.payload)
            throw PTPError.initFailed((try? r.u32()) ?? 0)
        }
        guard ack.type == PTPIPPacketType.initCommandAck.rawValue else { throw PTPError.malformed }
        var r = ByteReader(ack.payload)
        let connectionNumber = try r.u32()
        if (try? r.bytes(16)) != nil {
            var units: [UInt16] = []
            while let u = try? r.u16(), u != 0 { units.append(u) }
            responderName = String(utf16CodeUnits: units, count: units.count)
        }

        // 2) Olay kanalı
        let evt = TCPChannel(host: host, port: port)
        try await evt.open()
        var we = ByteWriter()
        we.u32(connectionNumber)
        try await evt.send(Self.packet(.initEventRequest, we.data))
        let eack = try await withTimeout(10, onTimeout: { evt.close() }) { try await evt.receivePacket() }
        guard eack.type == PTPIPPacketType.initEventAck.rawValue else {
            throw PTPError.connectionFailed("Olay kanalı açılamadı")
        }

        command = cmd
        eventChannel = evt
        startEventLoop(evt)
    }

    func disconnect() {
        eventTask?.cancel()
        command?.close()
        eventChannel?.close()
        command = nil
        eventChannel = nil
        eventContinuation.finish()
    }

    private func startEventLoop(_ evt: TCPChannel) {
        let cont = eventContinuation
        eventTask = Task.detached {
            while !Task.isCancelled {
                guard let p = try? await evt.receivePacket() else { break }
                guard p.type == PTPIPPacketType.event.rawValue else { continue }
                var r = ByteReader(p.payload)
                guard let code = try? r.u16(), (try? r.u32()) != nil else { continue }
                var params: [UInt32] = []
                while r.remaining >= 4, let v = try? r.u32() { params.append(v) }
                cont.yield((code, params))
            }
        }
    }

    /// Bir PTP işlemini çalıştırır. `dataOut` verilirse kameraya veri gönderilir.
    func execute(_ op: UInt16, _ params: [UInt32] = [], dataOut: Data? = nil, timeout: Double = 10) async throws -> PTPResult {
        guard let cmd = command else { throw PTPError.notConnected }
        await lock.lock()
        defer { Task { await lock.unlock() } }

        transactionID &+= 1
        let tid = transactionID

        var w = ByteWriter()
        w.u32(dataOut == nil ? 1 : 2) // 1: veri yok / kameradan veri, 2: kameraya veri
        w.u16(op)
        w.u32(tid)
        for p in params.prefix(5) { w.u32(p) }
        try await cmd.send(Self.packet(.operationRequest, w.data))

        if let dataOut {
            var s = ByteWriter(); s.u32(tid); s.u64(UInt64(dataOut.count))
            try await cmd.send(Self.packet(.startData, s.data))
            var e = ByteWriter(); e.u32(tid); e.bytes(dataOut)
            try await cmd.send(Self.packet(.endData, e.data))
        }

        return try await withTimeout(timeout, onTimeout: { cmd.close() }) {
            var incoming = Data()
            while true {
                let p = try await cmd.receivePacket()
                var r = ByteReader(p.payload)
                switch PTPIPPacketType(rawValue: p.type) {
                case .startData:
                    _ = try r.u32()
                    let total = try r.u64()
                    incoming.reserveCapacity(Int(min(total, 32 * 1024 * 1024)))
                case .data, .endData:
                    _ = try r.u32()
                    incoming.append(r.rest())
                case .operationResponse:
                    let code = try r.u16()
                    _ = try r.u32()
                    var out: [UInt32] = []
                    while r.remaining >= 4 { out.append(try r.u32()) }
                    return PTPResult(code: code, params: out, data: incoming)
                default:
                    continue
                }
            }
        }
    }

    // MARK: - Yardımcılar

    static func packet(_ type: PTPIPPacketType, _ payload: Data) -> Data {
        var w = ByteWriter()
        w.u32(UInt32(8 + payload.count))
        w.u32(type.rawValue)
        w.bytes(payload)
        return w.data
    }
}

/// Bir async işlemi süre sınırıyla çalıştırır.
/// Süre dolarsa `onTimeout` çağrılır (bekleyen soketi kapatmak için), sonra `.timeout` fırlatılır.
func withTimeout<T: Sendable>(_ seconds: Double,
                              onTimeout: @escaping @Sendable () -> Void = {},
                              _ body: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await body() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            onTimeout()
            throw PTPError.timeout
        }
        let result = try await group.next()!
        group.cancelAll()
        return result
    }
}
