import SwiftUI

/// Kamera ekleme: ağdaki Sony kameraları kendisi bulur; IP ile ekleme yalnızca yedek yol.
struct AddCameraView: View {
    @ObservedObject var manager: CameraManager
    @Environment(\.dismiss) private var dismiss
    @State private var manualHost = ""
    @State private var showManual = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        OSDLabel(text: manager.scanning ? "Ağ taranıyor" : "Ağdaki Sony kameralar")
                        Spacer()
                        if manager.scanning { ProgressView().tint(Theme.ink).scaleEffect(0.8) }
                        else {
                            Button { Task { await manager.scanNow() } } label: { OSDLabel(text: "Yeniden ara", color: Theme.amber) }
                                .buttonStyle(.plain)
                        }
                    }

                    if manager.discovered.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(manager.scanning ? "Aranıyor…" : "Henüz kamera bulunamadı")
                                .font(.system(size: 17, weight: .heavy).width(.condensed).monospacedDigit())
                            if !manager.scanning && manager.lastScanFoundNothing { checklist }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .panelStyle()
                    } else {
                        ForEach(manager.discovered) { d in
                            Button {
                                manager.add(d)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "video.fill").font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.amber)
                                        .frame(width: 40, height: 40).background(Theme.panel2, in: RoundedRectangle(cornerRadius: 4))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(d.displayName).font(.system(size: 17, weight: .heavy).width(.condensed).monospacedDigit())
                                        OSDLabel(text: [d.friendlyName, d.host].filter { !$0.isEmpty }.joined(separator: " · "))
                                    }
                                    Spacer()
                                    OSDLabel(text: "Bağlan", color: .black)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 4))
                                }
                                .padding(12)
                                .panelStyle()
                            }
                            .buttonStyle(.plain)
                            .disabled(!manager.canAdd)
                        }
                    }

                    Text("İlk bağlantıda kamera ekranında eşleştirme sorusu çıkar: kamerada OK'e bas.")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.mute)

                    DisclosureGroup(isExpanded: $showManual) {
                        HStack {
                            TextField("IP adresi", text: $manualHost)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 16, design: .monospaced))
                                .padding(10).panelStyle(radius: 4)
                            Button {
                                manager.addSony(name: "Sony", host: manualHost.trimmingCharacters(in: .whitespaces), username: "", password: "")
                                dismiss()
                            } label: {
                                OSDLabel(text: "Ekle", color: .black).padding(.horizontal, 14).padding(.vertical, 12)
                                    .background(Theme.amber, in: RoundedRectangle(cornerRadius: 4))
                            }
                            .buttonStyle(.plain)
                            .disabled(manualHost.isEmpty)
                        }
                        .padding(.top, 8)
                    } label: {
                        OSDLabel(text: "Gelişmiş: IP ile ekle")
                    }
                    .tint(Theme.mute)
                }
                .padding(16)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Kamera ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } } }
            .task { await manager.scanNow() }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.amber)
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("1", "Kamera: Ağ → Wi-Fi → Wi-Fi Bağlantısı: Açık → Erişim Noktası Ayarları → iPhone'un hotspot'u. (Wi-Fi Direct değil.)")
            row("2", "Ağ → Ağ Seçenekleri → Erişim Kimlik Doğrulama: Kapalı.")
            row("3", "Ağ → Bağl./Uzaktan Çekim → Uzaktan Çekim İşlevi → Uzaktan Çekim: Açık.")
            row("4", "Aynı menüde Eşleştirme'yi seç: kamera bekleme ekranı açar. O ekrandayken burada Yeniden ara'ya bas.")
            row("5", "Creators' App ile bağlıysa kes: kamera aynı anda tek uygulamaya bağlanır.")
            row("6", "iPhone Ayarlar → Gizlilik ve Güvenlik → Yerel Ağ → RejiCam: Açık. Hotspot'ta Uyumluluğu Maksimize Et açık olsun.")
        }
    }

    private func row(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(n).font(.system(size: 12, weight: .black).width(.condensed).monospacedDigit()).foregroundStyle(.black)
                .frame(width: 18, height: 18).background(Theme.amber, in: RoundedRectangle(cornerRadius: 2))
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
        }
    }
}
