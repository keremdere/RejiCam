import SwiftUI

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case failed(String)

    var label: String {
        switch self {
        case .disconnected: return "Bağlı değil"
        case .connecting: return "Bağlanıyor…"
        case .connected: return "Bağlı"
        case .failed(let m): return m
        }
    }
}

/// Hafıza kartı yuvası
struct CardSlot: Equatable {
    var present: Bool
    var usedFraction: Double?     // demo: doluluk
    var capacityGB: Int?          // demo: kapasite
    var clips: Int?               // demo: klip sayısı
    var remainingSeconds: Int?    // kameradan: kalan kayıt süresi
    var canFormat: Bool
    var formatProgress: Double?
}

/// Bir kamerayı temsil eder. SonyCamera ve DemoCamera bunu genişletir.
/// Ayarlar kod → durum sözlüğünde tutulur; arayüz SettingsCatalog'daki tanımlarla çizilir
/// ve yalnızca kameranın bildirdiği ayarları gösterir.
@MainActor
class CameraSource: ObservableObject, Identifiable {
    let id = UUID()
    @Published var name: String
    @Published var state: ConnectionState = .disconnected
    @Published var frame: UIImage? {
        didSet { if isClipRecording, let cg = frame?.cgImage { clipWriter.append(cg) } }
    }
    @Published var props: [UInt16: PropState] = [:]
    @Published var slots: [CardSlot] = [
        CardSlot(present: false, canFormat: false),
        CardSlot(present: false, canFormat: false),
    ]
    @Published var lastMessage: String?
    @Published var tapToFocusAvailable = true
    /// Kaydın başladığı an (kamera "kaydediyor" bildirdiğinde)
    @Published var recordStart: Date?

    var isRecording: Bool { value(P.recState) == 1 }

    // MARK: Galeriye kayıt (canlı görüntüden MP4)

    /// Bu kameranın canlı görüntüsü telefona kaydediliyor mu
    @Published private(set) var isClipRecording = false
    @Published private(set) var clipStart: Date?
    /// Galeriye kayıtla ilgili kısa bildirim
    @Published var clipMessage: String?
    private let clipWriter = FrameClipWriter()

    /// Canlı görüntüyü telefona kaydetmeyi başlatır / bitirip galeriye ekler
    func toggleClipRecording() async {
        if isClipRecording {
            isClipRecording = false
            clipStart = nil
            guard let url = await clipWriter.finish() else {
                clipMessage = "Kayıt boş kaldı: görüntü gelmiyordu"
                return
            }
            do {
                try await GallerySaver.saveVideo(url)
                clipMessage = "\(name) görüntüsü galeriye kaydedildi"
            } catch {
                clipMessage = error.localizedDescription
            }
        } else {
            guard frame != nil else { clipMessage = "Görüntü yok, önce kamerayı bağla"; return }
            clipWriter.start(prefix: "RejiCam-\(name)")
            isClipRecording = true
            clipStart = Date()
        }
    }

    /// Film kaydını başlatır / durdurur
    func toggleRecording() async {}

    /// Kayıt durumunu zamanlayıcıyla eşitler
    func syncRecordState() {
        if isRecording { if recordStart == nil { recordStart = Date() } }
        else if recordStart != nil { recordStart = nil }
    }

    var kindLabel: String { "Kamera" }
    var addressLabel: String { "" }
    var modelName: String { "" }

    init(name: String) { self.name = name }

    func connect() async {}
    func disconnect() async { state = .disconnected; frame = nil }

    /// Bir ayarı değiştirir (kod ve ham değer)
    func setValue(_ code: UInt16, _ value: UInt64) async {}

    /// x, y: 0...1 aralığında, görüntü üzerindeki nokta
    func focus(at point: CGPoint) async {}
    func autoFocus() async {}
    func formatCard(slot: Int, quick: Bool) async throws {}

    // MARK: Yardımcılar

    func value(_ code: UInt16) -> UInt64? { props[code]?.value }

    func text(_ code: UInt16, _ format: SettingFormat = .label) -> String? {
        guard let p = props[code] else { return nil }
        return SettingText.text(code, p, format: format)
    }

    /// Sahne monitörü altındaki özet bilgiler
    var summaryChips: [String] {
        var out: [String] = []
        let flexible = value(P.movieShootingMode).map { $0 != 0x301 && $0 != 0x302 } ?? true
        if let m = text(P.exposureMode, .exposureMode), let s = text(P.shutter, .shutter) { out.append("\(m) · \(s)") }
        if let f = text(P.fNumber, .fNumber) { out.append(f) }
        if flexible, let iso = text(P.iso, .iso) { out.append(iso) }
        else if let mode = text(P.movieShootingMode) { out.append(mode) }
        if let k = kelvinValue { out.append("\(k)K") }
        if let pp = value(P.pictureProfile), pp != 0 { out.append(text(P.pictureProfile, .pictureProfile) ?? "") }
        else if let look = text(P.creativeLook, .look) { out.append(look) }
        if let fps = text(P.frameRate) { out.append(fps) }
        if let af = text(P.focusMode, .focusMode) { out.append(af) }
        if let b = text(P.battery, .percent) { out.append(b) }
        if value(P.zebra) == 2 { out.append("Zebra") }
        return out
    }

    /// Geçerli beyaz dengesi Kelvin değeri (ön ayarlarda yaklaşık)
    var kelvinValue: Int? {
        guard let wb = value(P.whiteBalance) else { return nil }
        switch wb {
        case 0x8012: return value(P.colorTemp).map { Int($0) }
        case 4: return 5500
        case 0x8011: return 7000
        case 0x8010: return 6000
        case 6: return 3200
        case 0x8001...0x8004, 5: return 4000
        default: return 5600
        }
    }

    func report(_ error: Error) {
        lastMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
