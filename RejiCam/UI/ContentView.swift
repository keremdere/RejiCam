import SwiftUI

struct ContentView: View {
    @StateObject private var manager = CameraManager()
    @State private var showAdd = false
    @State private var showMenu = false
    @State private var menuTab: ControlTab = .exposure
    @State private var pickerCell: OSDCellSpec?
    @State private var showScopes = true
    @State private var scopeLeft: ScopeKind = .waveform
    @State private var scopeRight: ScopeKind = .vectorscope
    @State private var overlayMode: MonitorOverlay = .none
    @State private var showGrid = false
    @State private var multiView = false
    @StateObject private var analyzer = ScopeAnalyzer()
    @Environment(\.scenePhase) private var scenePhase

    private let letters = ["A", "B", "C", "D"]

    var body: some View {
        GeometryReader { geo in
            Group {
                if geo.size.width > geo.size.height && geo.size.width >= 600 {
                    landscape(geo.size)
                } else {
                    portrait
                }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .preferredColorScheme(.dark)
        .statusBarHidden(false)
        .task {
            #if targetEnvironment(simulator)
            // Simülatörde gerçek kamera olmadığı için 4 demo kamerayla açılır (tanıtım görüntüleri için)
            for _ in manager.cameras.count..<4 { manager.addDemo() }
            #endif
            manager.connectAll()
            manager.startDiscovery()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { manager.startDiscovery() } else { manager.stopDiscovery() }
        }
        .sheet(isPresented: $showAdd) { AddCameraView(manager: manager) }
        .sheet(item: $pickerCell) { cell in
            if let cam = manager.program {
                ValuePickerSheet(camera: cam, cell: cell) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showMenu = true }
                }
            }
        }
        .sheet(isPresented: $showMenu) {
            if let cam = manager.program {
                ScrollView {
                    ControlDock(camera: cam, manager: manager, tab: $menuTab).padding(12)
                }
                .background(Theme.bg.ignoresSafeArea())
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.bg)
                .preferredColorScheme(.dark)
            }
        }
    }

    // MARK: Dikey (telefon)

    private var portrait: some View {
        ScrollView {
            VStack(spacing: 8) {
                topBar
                discoveryBanner
                if let cam = manager.program {
                    OSDStrip(camera: cam, cells: OSDLayout.top) { pickerCell = $0 }
                    if isMulti { multiGrid(columns: manager.cameras.count <= 2 ? 1 : 2) }
                    else { MonitorView(camera: cam, letter: letter(of: cam), overlay: overlayImage, showGrid: showGrid) }
                    OSDStrip(camera: cam, cells: OSDLayout.bottom) { pickerCell = $0 }
                    QualityBar(analyzer: analyzer)
                    if showScopes {
                        ScopesPanel(analyzer: analyzer, left: $scopeLeft, right: $scopeRight, height: 120)
                    }
                    ScopeFeeder(camera: cam, analyzer: analyzer, scopes: activeScopes, overlay: overlayMode)
                } else {
                    emptyState
                }
                if !isMulti {
                    HStack(spacing: 6) {
                        ForEach(0..<CameraManager.maxCameras, id: \.self) { i in sourceSlot(i) }
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) { tools }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 16)
        }
    }

    // MARK: Yatay (telefon yan çevrilmiş / iPad)

    private func landscape(_ size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 6) {
                topBar
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(0..<CameraManager.maxCameras, id: \.self) { i in sourceSlot(i) }
                    }
                }
            }
            .frame(width: min(200, size.width * 0.2))

            VStack(spacing: 6) {
                discoveryBanner
                if let cam = manager.program {
                    OSDStrip(camera: cam, cells: OSDLayout.top) { pickerCell = $0 }
                    Group {
                        if isMulti { multiGrid(columns: 2) }
                        else { MonitorView(camera: cam, letter: letter(of: cam), overlay: overlayImage, showGrid: showGrid) }
                    }
                    .frame(maxHeight: .infinity)
                    OSDStrip(camera: cam, cells: OSDLayout.bottom) { pickerCell = $0 }
                    QualityBar(analyzer: analyzer)
                    if showScopes {
                        ScopesPanel(analyzer: analyzer, left: $scopeLeft, right: $scopeRight, height: 96)
                    }
                    ScopeFeeder(camera: cam, analyzer: analyzer, scopes: activeScopes, overlay: overlayMode)
                } else {
                    emptyState.frame(maxHeight: .infinity)
                }
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 6) { tools }
            }
            .frame(width: 64)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: Parçalar

    private var topBar: some View {
        HStack(spacing: 8) {
            LogoMark(size: 28)
            Text("REJICAM").font(.system(size: 13, weight: .black).width(.condensed).monospacedDigit()).tracking(1)
            OSDLabel(text: "\(connectedCount)/\(manager.cameras.count) bağlı")
            Spacer(minLength: 4)
            if manager.cameras.count >= 2 {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                Button { recordAll() } label: {
                    HStack(spacing: 5) {
                        Circle().fill(anyRecording ? Color.white : Theme.red).frame(width: 8, height: 8)
                        OSDLabel(text: anyRecording ? "Tümü dur" : "Tümü REC", color: anyRecording ? .white : Theme.ink)
                    }
                    .padding(.horizontal, 10).frame(height: 34)
                    .background(anyRecording ? Theme.red : Theme.panel, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(anyRecording ? Theme.red : Theme.line))
                }
                .buttonStyle(.plain)
                }
            }
            Button { Task { await manager.scanNow() } } label: {
                Group {
                    if manager.scanning { ProgressView().tint(Theme.ink).scaleEffect(0.7) }
                    else { Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 14, weight: .bold)) }
                }
                .frame(width: 34, height: 34)
                .panelStyle()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Kamera ara")
            Menu {
                Button("Sony kamera ekle", systemImage: "camera") { showAdd = true }
                Button("Demo kamera ekle", systemImage: "play.rectangle") { manager.addDemo() }
            } label: {
                Image(systemName: "plus").font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 34)
                    .panelStyle()
            }
            .disabled(!manager.canAdd)
            .accessibilityLabel("Kamera ekle")
        }
        .frame(height: 44)
    }

    @ViewBuilder private var discoveryBanner: some View {
        if manager.canAdd, let d = manager.discovered.first {
            HStack(spacing: 10) {
                Circle().fill(Theme.green).frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.displayName).font(.system(size: 14, weight: .heavy).width(.condensed).monospacedDigit())
                    OSDLabel(text: "Ağda bulundu · \(d.host)")
                }
                Spacer()
                Button { manager.add(d) } label: {
                    OSDLabel(text: "Bağlan", color: .black)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .panelStyle()
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder private func sourceSlot(_ i: Int) -> some View {
        if i < manager.cameras.count {
            let cam = manager.cameras[i]
            SourceTile(camera: cam, letter: letters[i], isProgram: cam.id == manager.program?.id) {
                withAnimation(.easeOut(duration: 0.12)) { manager.select(cam) }
            }
        } else {
            Button { showAdd = true } label: {
                VStack(spacing: 0) {
                    Rectangle().fill(Color.clear).aspectRatio(16 / 9, contentMode: .fit)
                        .overlay(Image(systemName: "plus").foregroundStyle(Theme.mute))
                    HStack {
                        OSDLabel(text: letters[i])
                        Spacer()
                        OSDLabel(text: "Boş")
                    }
                    .padding(.horizontal, 6).padding(.vertical, 5)
                }
                .overlay(Rectangle().stroke(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [4])))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var tools: some View {
        if let cam = manager.program {
            ToolItems(camera: cam, multiEnabled: manager.cameras.count >= 2, isMulti: isMulti,
                      showScopes: $showScopes, overlayMode: $overlayMode, showGrid: $showGrid,
                      toggleMulti: { multiView.toggle() }, openMenu: { showMenu = true })
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            OSDLabel(text: "Sinyal yok")
            Text("Kamera bekleniyor").font(.system(size: 20, weight: .heavy).width(.condensed).monospacedDigit())
            Text(manager.scanning ? "Ağda Sony kamera aranıyor…" : "Kamerayı iPhone'un hotspot'una bağla ve Uzaktan Çekim'i aç. Uygulama kamerayı kendisi bulur.")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.mute).multilineTextAlignment(.center).frame(maxWidth: 340)
            HStack(spacing: 8) {
                Button { showAdd = true } label: {
                    OSDLabel(text: "Kamera ekle", color: .black).padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 4))
                }.buttonStyle(.plain)
                Button { manager.addDemo() } label: {
                    OSDLabel(text: "Demo kamera", color: Theme.ink).padding(.horizontal, 14).padding(.vertical, 10).panelStyle(radius: 4)
                }.buttonStyle(.plain)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay(Rectangle().stroke(Theme.line))
    }

    private var isMulti: Bool { multiView && manager.cameras.count >= 2 }
    private var anyRecording: Bool { manager.cameras.contains { $0.isRecording } }

    /// Bağlı tüm kameralarda kaydı aynı anda başlatır ya da durdurur
    private func recordAll() {
        let stop = anyRecording
        for cam in manager.cameras where cam.state == .connected && cam.isRecording == stop {
            Task { await cam.toggleRecording() }
        }
    }

    private func multiGrid(columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
            ForEach(Array(manager.cameras.enumerated()), id: \.element.id) { i, c in
                MultiCell(camera: c, letter: letters[i], isActive: c.id == manager.program?.id,
                          overlay: overlayImage,
                          onSelect: { manager.select(c) },
                          onRecord: { Task { await c.toggleRecording() } })
            }
        }
    }

    private var activeScopes: Set<ScopeKind> { showScopes ? [scopeLeft, scopeRight] : [] }
    private var overlayImage: CGImage? { overlayMode == .none ? nil : analyzer.output.overlay }

    private var connectedCount: Int { manager.cameras.filter { $0.state == .connected }.count }

    private func letter(of cam: CameraSource) -> String {
        letters[min(3, manager.cameras.firstIndex { $0.id == cam.id } ?? 0)]
    }

    private func toggle(_ code: UInt16) {
        guard let cam = manager.program else { return }
        let on = cam.value(code) == 2
        Task { await cam.setValue(code, on ? 1 : 2) }
    }
}

/// Araç düğmeleri: sahnedeki kamerayı izler (kayıt durumu, zebra… anında güncellenir)
private struct ToolItems: View {
    @ObservedObject var camera: CameraSource
    let multiEnabled: Bool
    let isMulti: Bool
    @Binding var showScopes: Bool
    @Binding var overlayMode: MonitorOverlay
    @Binding var showGrid: Bool
    let toggleMulti: () -> Void
    let openMenu: () -> Void

    var body: some View {
        let connected = camera.state == .connected
        ToolButton(icon: camera.isRecording ? "stop.fill" : "record.circle", label: camera.isRecording ? "Dur" : "REC",
                   active: camera.isRecording, enabled: connected) { Task { await camera.toggleRecording() } }
        ToolButton(icon: "square.grid.2x2", label: "Çoklu", active: isMulti, enabled: multiEnabled, action: toggleMulti)
        ToolButton(icon: "scope", label: "AF", enabled: connected) { Task { await camera.autoFocus() } }
        ToolButton(icon: "waveform", label: "Scope", active: showScopes) { showScopes.toggle() }
        ToolButton(icon: "paintpalette", label: "False", active: overlayMode == .falseColor) {
            overlayMode = overlayMode == .falseColor ? .none : .falseColor
        }
        ToolButton(icon: "exclamationmark.triangle", label: "Clip", active: overlayMode == .clipping) {
            overlayMode = overlayMode == .clipping ? .none : .clipping
        }
        ToolButton(icon: "line.diagonal", label: "Zebra", active: camera.value(P.zebra) == 2,
                   enabled: connected && camera.props[P.zebra] != nil) { toggle(P.zebra) }
        ToolButton(icon: "waveform.path.ecg", label: "Kontur", active: camera.value(P.peaking) == 2,
                   enabled: connected && camera.props[P.peaking] != nil) { toggle(P.peaking) }
        ToolButton(icon: "squareshape.split.3x3", label: "Izgara", active: showGrid) { showGrid.toggle() }
        ToolButton(icon: "slider.horizontal.3", label: "Menü", action: openMenu)
    }

    private func toggle(_ code: UInt16) {
        let on = camera.value(code) == 2
        Task { await camera.setValue(code, on ? 1 : 2) }
    }
}
