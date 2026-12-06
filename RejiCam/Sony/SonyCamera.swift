import SwiftUI

/// Sony kameralar (Camera Remote Command uyumlu, IP bağlantılı tüm gövdeler) – PTP-IP üzerinden Wi-Fi kontrolü.
///
/// Akış:
///  PTP-IP bağlantısı → OpenSession → SDIO_Connect(1) → SDIO_Connect(2)
///  → SDIO_GetExtDeviceInfo(0x012C) (sürüm 0x012C olana dek tekrar) → SDIO_Connect(3)
///  → SDIO_GetAllExtDevicePropInfo ile düzenli durum okuma → GetObject(0xFFFFC002) ile canlı görüntü.
///
/// Kamera ayarı: "Erişim Kimlik Doğrulama" kapalıyken kamera eşleştirme (pairing) ister ve
/// ilk bağlantıda ekranında "Cihazla eşleştirilsin mi?" sorar; OK'e basılınca GUID kaydedilir.
/// (Kimlik doğrulama açıkken bağlantı yalnızca SSH tüneli üzerinden mümkün; o yol sonraki sürümde.)
@MainActor
final class SonyCamera: CameraSource {
    let host: String
    var username: String
    var password: String

    private var client: PTPIPClient?
    private var liveTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var protocolVersion: UInt32 = 0

    override var kindLabel: String { "Sony" }
    override var addressLabel: String { host }
    override var modelName: String { model ?? "Sony" }
    private var model: String?

    init(name: String, host: String, username: String = "", password: String = "") {
        self.host = host
        self.username = username
        self.password = password
        super.init(name: name)
    }

    // MARK: Bağlantı

    /// Eşleştirme bekleniyor mu (kamera bu telefonu henüz tanımıyor)
    @Published var awaitingPairing = false
    private var pairingTask: Task<Void, Never>?

    override func connect() async {
        guard state != .connecting else { return }
        state = .connecting
        let c = PTPIPClient(host: host)
        // Sony akışı: önce keşif (dd.xml + DigitalImagingDesc.xml), sonra PTP-IP
        let desc = await NetworkScanner.describe(host)
        print("[RejiCam] \(host) keşif: \(desc)")
        if let r = desc.range(of: "ad=") {
            let n = desc[r.upperBound...].prefix { $0 != " " }
            if !n.isEmpty, n != "?" { model = String(n) }
        }
        do {
            do {
                try await c.connect(friendlyName: "RejiCam")
            } catch PTPError.connectionFailed(_) {
                throw PTPError.unsupported("Kameraya ulaşılamadı. Uzaktan Çekim açık mı? Erişim Kimlik Doğrulama açıksa kapat (eşleştirme ile bağlanılır).")
            }
            try await check(c.execute(PTPOperation.openSession.rawValue, [1]))
            try await sonyHandshake(c)
            if model == nil { model = await c.responderName }
            client = c
            awaitingPairing = false
            pairingTask?.cancel(); pairingTask = nil
            state = .connected
            lastMessage = nil

            // Ayarların uygulamadan değiştirilebilmesi için "PC Remote önceliği" (destekleyen modellerde)
            try? await setProp(P.positionKey, value: 1, defaultType: 0x0002)

            await refreshSettings()
            startPolling()
            startLiveView()
        } catch PTPError.initFailed(1) {
            // Kamera bu telefonu tanımıyor: eşleştirme gerekli. Kamera eşleştirme ekranına geçene
            // kadar birkaç saniyede bir yeniden dene; ekran açılınca kamera onay sorusunu gösterir.
            await c.disconnect()
            awaitingPairing = true
            state = .failed("Eşleştirme bekleniyor. Kamerada: Ağ → Bağl./Uzaktan Çekim → Uzaktan Çekim İşlevi → Eşleştirme → (Bluetooth sorusunda) 🗑 Wi-Fi yoluyla bağlan. Sonra kamerada OK.")
            schedulePairingRetry()
        } catch {
            print("[RejiCam] \(host) bağlantı hatası: \(error)")
            await c.disconnect()
            lastMessage = nil
            state = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func schedulePairingRetry() {
        guard pairingTask == nil else { return }
        pairingTask = Task { [weak self] in
            for _ in 0..<60 { // ~3 dk
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self, !Task.isCancelled, self.awaitingPairing else { return }
                if self.state != .connecting { await self.connect() }
                if self.state == .connected { return }
            }
            self?.pairingTask = nil
        }
    }

    override func disconnect() async {
        pairingTask?.cancel(); pairingTask = nil
        awaitingPairing = false
        liveTask?.cancel(); liveTask = nil
        pollTask?.cancel(); pollTask = nil
        if let client {
            _ = try? await client.execute(PTPOperation.closeSession.rawValue, timeout: 2)
            await client.disconnect()
        }
        client = nil
        props = [:]
        await super.disconnect()
    }

    /// Sony SDIO el sıkışması. Önce PTP 3 (0x012C) denenir; kamera onaylamazsa PTP 2 (0x00C8).
    /// PTP 3: FX3, FX30, FX2, A1, A9 III, A7 IV/V, A7S III, A7R V, A7C II, A6700, ZV-E1, ZV-E10 II…
    /// PTP 2: A7 III, A7C, A7R IV, A9 II, ZV-E10, RX100 VII… (Sony 2027'ye kadar kaldırabilir)
    private func sonyHandshake(_ c: PTPIPClient) async throws {
        try await check(c.execute(SonyCodes.sdioConnect, [1, 0, 0]))
        try await check(c.execute(SonyCodes.sdioConnect, [2, 0, 0]))

        var agreed: UInt16 = 0
        var lastSeen: UInt16 = 0
        versions: for wanted in SonyCodes.initiatorVersions {
            for _ in 0..<10 {
                let r = try await c.execute(SonyCodes.sdioGetExtDeviceInfo, [wanted])
                if r.isOK, r.data.count >= 2 {
                    var reader = ByteReader(r.data)
                    lastSeen = try reader.u16()
                    if lastSeen == UInt16(wanted) { agreed = lastSeen; break versions }
                    break // kamera başka bir sürüm söyledi: sıradakini dene
                }
                try await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        guard agreed != 0 else {
            throw PTPError.unsupported("Kamera Sony uzaktan kontrol protokolünü onaylamadı (0x\(String(lastSeen, radix: 16))). Kamera yazılımını güncelle; model IP ile kontrolü desteklemiyor olabilir.")
        }
        protocolVersion = UInt32(agreed)

        try await check(c.execute(SonyCodes.sdioConnect, [3, 0, 0]))
    }

    // MARK: Düzenli durum okuma

    /// Referans, olayların her modelde garanti olmadığını söylüyor; durumu düzenli okuyoruz.
    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, self.client != nil else { return }
                await self.refreshSettings()
            }
        }
    }

    /// Genişletilmiş (0xE000–0xEFFF) ayarları da istemek için 2. parametre 1; desteklemeyen modelde 0'a düşer.
    private var extendedProps = true

    func refreshSettings() async {
        guard let client else { return }
        // PTP 3: (yalnızca fark = 0, genişletilmiş = 1); PTP 2 parametre almaz
        let params: [UInt32] = protocolVersion == 0x00C8 ? [] : [0, extendedProps ? 1 : 0]
        var r = try? await client.execute(SonyCodes.sdioGetAllExtDevicePropInfo, params)
        if r?.isOK != true, !params.isEmpty {
            extendedProps = false
            r = try? await client.execute(SonyCodes.sdioGetAllExtDevicePropInfo, [0, 0])
            if r?.isOK != true { r = try? await client.execute(SonyCodes.sdioGetAllExtDevicePropInfo, []) }
        }
        guard let r, r.isOK else { return }
        let parsed = Self.parseProps(r.data)
        guard !parsed.isEmpty else { return }
        if parsed != props { props = parsed }

        tapToFocusAvailable = parsed[P.remoteTouchEnable]?.value == 1
        var newSlots = slots
        for (i, codes) in [(P.slot1Status, P.slot1Remaining, P.formatEnableSlot1), (P.slot2Status, P.slot2Remaining, P.formatEnableSlot2)].enumerated() {
            let status = parsed[codes.0]?.value
            newSlots[i].present = status == 1 || (status == nil && parsed[codes.1] != nil)
            newSlots[i].remainingSeconds = parsed[codes.1].map { Int($0.value) }
            newSlots[i].canFormat = parsed[codes.2]?.value == 1
        }
        if newSlots != slots { slots = newSlots }
        syncRecordState()
    }

    // MARK: Kayıt

    /// Film kaydı: "Movie Rec Button (Toggle)" (0xF001) destekleniyorsa onu, yoksa kayıt tuşuna basıp bırakma (0xD2C8)
    override func toggleRecording() async {
        let code: UInt16 = value(P.recToggleEnable) == 1 ? 0xF001 : 0xD2C8
        do {
            try await control(code, u16: SonyCodes.buttonDown)
            try await Task.sleep(nanoseconds: 120_000_000)
            try await control(code, u16: SonyCodes.buttonUp)
            try await Task.sleep(nanoseconds: 400_000_000)
            await refreshSettings()
        } catch { report(error) }
    }

    // MARK: Canlı görüntü

    private func startLiveView() {
        liveTask?.cancel()
        liveTask = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, let client = self.client else { return }
                // Live View Status 0 ise görüntü istenmemeli
                if let status = self.props[P.liveViewStatus]?.value, status != 1 {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    continue
                }
                do {
                    let r = try await client.execute(PTPOperation.getObject.rawValue, [SonyCodes.liveViewHandle], timeout: 3)
                    if r.isOK, let jpeg = Self.extractJPEG(r.data), let img = UIImage(data: jpeg) {
                        self.frame = img
                        failures = 0
                    } else {
                        _ = try? await client.execute(PTPOperation.getObjectInfo.rawValue, [SonyCodes.liveViewHandle], timeout: 3)
                        try await Task.sleep(nanoseconds: 100_000_000)
                    }
                } catch {
                    failures += 1
                    if failures >= 5 {
                        self.state = .failed("Canlı görüntü kesildi")
                        self.pollTask?.cancel()
                        return
                    }
                    try? await Task.sleep(nanoseconds: 300_000_000)
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
        }
    }

    /// Live view verisi: [görüntü ofseti u32][görüntü boyutu u32] … JPEG (Sony örnek kodu ile aynı)
    nonisolated static func extractJPEG(_ data: Data) -> Data? {
        let d = Data(data)
        if d.count > 8 {
            var r = ByteReader(d)
            if let offset = try? r.u32(), let size = try? r.u32(),
               offset >= 8, Int(offset) + Int(size) <= d.count, size > 2 {
                return d.subdata(in: Int(offset)..<Int(offset + size))
            }
        }
        guard let start = d.range(of: Data([0xFF, 0xD8])),
              let end = d.range(of: Data([0xFF, 0xD9]), options: .backwards), end.upperBound > start.lowerBound
        else { return nil }
        return d.subdata(in: start.lowerBound..<end.upperBound)
    }

    // MARK: Ayar veri kümesini çözme

    /// SDIDevicePropInfo Dataset Array: [adet u64] + her biri:
    /// kod u16, tip u16, getSet u8, isEnabled u8, varsayılan, güncel, formFlag u8, form
    /// (aralık: min/max/adım; liste: n u16 + değerler, ardından ayarlanabilir değerler n2 u16 + değerler)
    nonisolated static func parseProps(_ data: Data) -> [UInt16: PropState] {
        var out: [UInt16: PropState] = [:]
        var r = ByteReader(data)
        guard let count = try? r.u64(), count < 5000 else { return out }

        func readValue(_ type: UInt16) throws -> UInt64 {
            if type == 0xFFFF { let n = Int(try r.u8()); _ = try r.bytes(n * 2); return 0 }
            if type & 0x4000 != 0 {
                let n = Int(try r.u32())
                guard let sz = PTPDataType.size(of: type & 0x0FFF) else { throw PTPError.malformed }
                _ = try r.bytes(n * sz); return 0
            }
            switch PTPDataType.size(of: type) {
            case 1: return UInt64(try r.u8())
            case 2: return UInt64(try r.u16())
            case 4: return UInt64(try r.u32())
            case 8: return try r.u64()
            default: throw PTPError.malformed
            }
        }
        func signed(_ v: UInt64, _ type: UInt16) -> Int64 {
            PropState(value: v, type: type).signed
        }

        do {
            for _ in 0..<count {
                let code = try r.u16()
                let type = try r.u16()
                let getSet = try r.u8()
                let enabled = try r.u8()
                _ = try readValue(type)
                let current = try readValue(type)
                let form = try r.u8()
                var state = PropState(value: current, type: type, settable: getSet == 1, enabled: enabled == 1)
                let isScalar = type != 0xFFFF && type & 0x4000 == 0
                if isScalar && form == 0x01 {
                    let lo = signed(try readValue(type), type), hi = signed(try readValue(type), type), st = signed(try readValue(type), type)
                    if lo <= hi { state.range = lo...hi; state.step = max(1, st) }
                } else if isScalar && form == 0x02 {
                    let n = Int(try r.u16())
                    var first: [UInt64] = []
                    for _ in 0..<n { first.append(try readValue(type)) }
                    let n2 = Int(try r.u16())
                    var second: [UInt64] = []
                    for _ in 0..<n2 { second.append(try readValue(type)) }
                    // 1. liste: şu an ayarlanabilen değerler (Set); boşsa 2. liste (Get/Set)
                    state.options = first.isEmpty ? second : first
                }
                out[code] = state
            }
        } catch { /* kısmi sonuç */ }
        return out
    }

    // MARK: Kontroller

    override func autoFocus() async {
        do {
            try await control(SonyCodes.s1Button, u16: SonyCodes.buttonDown)
            try await Task.sleep(nanoseconds: 700_000_000)
            try await control(SonyCodes.s1Button, u16: SonyCodes.buttonUp)
        } catch { report(error) }
    }

    override func focus(at point: CGPoint) async {
        guard props[P.remoteTouchEnable]?.value == 1 else {
            await autoFocus(); return
        }
        let x = UInt32(max(0, min(1, point.x)) * 639)
        let y = UInt32(max(0, min(1, point.y)) * 479)
        do { try await control(SonyCodes.remoteTouch, u32: (x << 16) | y) }
        catch { report(error) }
    }

    override func setValue(_ code: UInt16, _ value: UInt64) async {
        do {
            do {
                try await setProp(code, value: value, defaultType: props[code]?.type ?? 0x0004)
            } catch PTPError.response(let c) where c != PTPResponse.deviceBusy.rawValue {
                // Bazı ayarlar (ör. enstantane) SDIO_ControlDevice ile değiştirilir
                try await controlRaw(code, value: value, type: props[code]?.type ?? 0x0006)
            }
            props[code]?.value = value
            try? await Task.sleep(nanoseconds: 150_000_000)
            await refreshSettings()
        } catch { report(error) }
    }

    override func formatCard(slot: Int, quick: Bool) async throws {
        let enable = slot == 2 ? P.formatEnableSlot2 : P.formatEnableSlot1
        guard props[enable]?.value == 1 else {
            throw PTPError.unsupported("Slot \(slot) şu an formatlanamıyor (kart yok, kayıt sürüyor ya da kamera meşgul)")
        }
        try await control(SonyCodes.mediaFormat, u16: SonyCodes.formatValue(slot: slot, quick: quick))

        // İlerlemeyi izle: değer (üst 16 bit / alt 16 bit) oranı; 0 = geçersiz/bitti
        var started = false
        for i in 0..<600 { // en fazla ~5 dk
            try await Task.sleep(nanoseconds: 500_000_000)
            await refreshSettings()
            let raw = props[P.formatProgress]?.value ?? 0
            let num = (raw >> 16) & 0xFFFF, den = raw & 0xFFFF
            if raw != 0, den > 0 {
                started = true
                slots[slot - 1].formatProgress = min(1, Double(num) / Double(den))
            } else if started {
                break // ilerleme sıfırlandı: bitti
            } else if i >= 10, props[enable]?.value == 1 {
                break // hızlı format ilerleme göstermeden bitmiş olabilir
            }
        }
        slots[slot - 1].formatProgress = nil
        lastMessage = "Slot \(slot) formatlandı"
    }

    // MARK: Düşük seviye

    private func setProp(_ code: UInt16, value: UInt64, defaultType: UInt16) async throws {
        guard let client else { throw PTPError.notConnected }
        let type = props[code]?.type ?? defaultType
        var w = ByteWriter()
        switch PTPDataType.size(of: type) ?? 2 {
        case 1: w.u8(UInt8(truncatingIfNeeded: value))
        case 2: w.u16(UInt16(truncatingIfNeeded: value))
        case 4: w.u32(UInt32(truncatingIfNeeded: value))
        default: w.u64(value)
        }
        try check(await client.execute(SonyCodes.sdioSetExtDevicePropValue, [UInt32(code)], dataOut: w.data))
    }

    private func control(_ code: UInt16, u16 value: UInt16) async throws {
        guard let client else { throw PTPError.notConnected }
        var w = ByteWriter(); w.u16(value)
        try check(await client.execute(SonyCodes.sdioControlDevice, [UInt32(code)], dataOut: w.data))
    }

    private func control(_ code: UInt16, u32 value: UInt32) async throws {
        guard let client else { throw PTPError.notConnected }
        var w = ByteWriter(); w.u32(value)
        try check(await client.execute(SonyCodes.sdioControlDevice, [UInt32(code)], dataOut: w.data))
    }

    private func controlRaw(_ code: UInt16, value: UInt64, type: UInt16) async throws {
        guard let client else { throw PTPError.notConnected }
        var w = ByteWriter()
        switch PTPDataType.size(of: type) ?? 4 {
        case 1: w.u8(UInt8(truncatingIfNeeded: value))
        case 2: w.u16(UInt16(truncatingIfNeeded: value))
        case 4: w.u32(UInt32(truncatingIfNeeded: value))
        default: w.u64(value)
        }
        try check(await client.execute(SonyCodes.sdioControlDevice, [UInt32(code)], dataOut: w.data))
    }

    @discardableResult
    private func check(_ r: PTPResult) throws -> PTPResult {
        guard r.isOK || r.code == PTPResponse.sessionAlreadyOpen.rawValue else { throw PTPError.response(r.code) }
        return r
    }
}
