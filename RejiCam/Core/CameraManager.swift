import SwiftUI

/// En fazla 4 kamerayı yönetir ve seçili sahneyi (program) tutar.
@MainActor
final class CameraManager: ObservableObject {
    static let maxCameras = 4

    @Published private(set) var cameras: [CameraSource] = []
    /// Büyük ekranda gösterilen (seçili sahne) kamera
    @Published var programID: UUID?

    /// Ağda bulunan ama henüz eklenmemiş Sony kameralar
    @Published private(set) var discovered: [DiscoveredCamera] = []
    @Published private(set) var scanning = false
    @Published private(set) var lastScanFoundNothing = false

    private let store = SavedCameraStore()
    private var discoveryTask: Task<Void, Never>?

    var program: CameraSource? { cameras.first { $0.id == programID } ?? cameras.first }
    var canAdd: Bool { cameras.count < Self.maxCameras }

    init() {
        for saved in store.load() {
            cameras.append(SonyCamera(name: saved.name, host: saved.host, username: saved.username, password: saved.password))
        }
    }

    func addSony(name: String, host: String, username: String, password: String) {
        guard canAdd else { return }
        let cam = SonyCamera(name: name, host: host, username: username, password: password)
        cameras.append(cam)
        persist()
        if programID == nil { programID = cam.id }
        Task { await cam.connect() }
    }

    func add(_ d: DiscoveredCamera) {
        addSony(name: d.displayName, host: d.host, username: "", password: "")
        discovered.removeAll { $0.host == d.host }
    }

    // MARK: Otomatik keşif

    /// Arka planda düzenli olarak ağı tarar (uygulama ekrandayken)
    func startDiscovery() {
        guard discoveryTask == nil else { return }
        discoveryTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.scanNow()
                try? await Task.sleep(nanoseconds: 8_000_000_000)
            }
        }
    }

    func stopDiscovery() { discoveryTask?.cancel(); discoveryTask = nil }

    func scanNow() async {
        guard !scanning else { return }
        scanning = true
        let found = await NetworkScanner.scan()
        scanning = false
        let known = Set(cameras.compactMap { ($0 as? SonyCamera)?.host })
        discovered = found.filter { !known.contains($0.host) }
        lastScanFoundNothing = found.isEmpty
        // Kayıtlı ama bağlı olmayan kamera yeniden görünürse bağlan
        for cam in cameras.compactMap({ $0 as? SonyCamera }) where found.contains(where: { $0.host == cam.host }) {
            if case .failed = cam.state { Task { await cam.connect() } }
            if cam.state == .disconnected { Task { await cam.connect() } }
        }
    }

    func addDemo() {
        guard canAdd else { return }
        let n = cameras.count + 1
        let names = ["A Kamera", "B Kamera", "C Kamera", "D Kamera"]
        let cam = DemoCamera(name: names[(n - 1) % 4], index: n - 1)
        cameras.append(cam)
        if programID == nil { programID = cam.id }
        Task { await cam.connect() }
    }

    func remove(_ cam: CameraSource) {
        Task { await cam.disconnect() }
        cameras.removeAll { $0.id == cam.id }
        if programID == cam.id { programID = cameras.first?.id }
        persist()
    }

    func connectAll() {
        for cam in cameras where cam.state != .connected { Task { await cam.connect() } }
    }

    func select(_ cam: CameraSource) { programID = cam.id }

    private func persist() {
        store.save(cameras.compactMap { $0 as? SonyCamera }.map {
            SavedCamera(name: $0.name, host: $0.host, username: $0.username, password: $0.password)
        })
    }
}

struct SavedCamera: Codable {
    var name: String
    var host: String
    var username: String
    var password: String
}

/// Kayıtlı kameralar. Not: şifreler şimdilik UserDefaults'ta; yayın sürümünde Keychain'e taşınmalı.
struct SavedCameraStore {
    private let key = "rejicam.cameras"
    func load() -> [SavedCamera] {
        guard let d = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SavedCamera].self, from: d)) ?? []
    }
    func save(_ list: [SavedCamera]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
    }
}
