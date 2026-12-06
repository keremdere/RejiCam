import SwiftUI

/// Sahnedeki kameranın tüm ayarları: sekmeler ve gruplanmış satırlar.
/// Yalnızca kameranın bildirdiği ayarlar gösterilir; kamera o an izin vermiyorsa satır soluk görünür.
struct ControlDock: View {
    @ObservedObject var camera: CameraSource
    let manager: CameraManager
    @Binding var tab: ControlTab

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(camera.name).font(.system(size: 17, weight: .bold))
                Text([camera.modelName, camera.addressLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.mute)
                Spacer()
            }
            tabs
            Group {
                if tab == .card {
                    CardSection(camera: camera)
                } else {
                    let groups = visibleGroups
                    if groups.isEmpty {
                        Text(camera.state == .connected ? "Bu kamera bu bölümdeki ayarları bildirmiyor." : "Kamera bağlı değil.")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.mute).padding(.vertical, 8)
                    }
                    ForEach(groups) { g in
                        SettingsGroupView(group: g, camera: camera, manager: manager)
                    }
                }
            }
        }
        .padding(12)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line))
    }

    private var tabs: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(ControlTab.allCases) { t in
                        Button {
                            tab = t
                            withAnimation { proxy.scrollTo(t, anchor: .center) }
                        } label: {
                            Text(t.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(t == tab ? Theme.ink : Theme.mute)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 40)
                                .background(t == tab ? Theme.panel2 : .clear, in: RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.plain)
                        .id(t)
                    }
                }
                .padding(4)
            }
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    /// Kameranın bildirdiği ayarları içeren gruplar
    private var visibleGroups: [SettingGroup] {
        SettingsCatalog.groups(for: tab).compactMap { g in
            let items = g.items.filter { item in
                switch item {
                case .setting(let d): return camera.props[d.code] != nil
                case .meter: return camera is DemoCamera
                case .autoFocusButton, .info: return true
                }
            }
            return items.isEmpty ? nil : SettingGroup(title: g.title, items: items)
        }
    }
}

private struct SettingsGroupView: View {
    let group: SettingGroup
    @ObservedObject var camera: CameraSource
    let manager: CameraManager

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !group.title.isEmpty {
                Text(group.title).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.mute)
                    .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2)
            }
            ForEach(Array(group.items.enumerated()), id: \.element.id) { i, item in
                if i > 0 { Divider().overlay(Theme.line) }
                row(item).padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 52)
            }
        }
        .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line))
    }

    @ViewBuilder private func row(_ item: SettingItem) -> some View {
        switch item {
        case .setting(let d):
            if let state = camera.props[d.code] {
                SettingRow(def: d, state: state, enabled: state.isEditable && camera.state == .connected) { v in
                    Task { await camera.setValue(d.code, v) }
                }
            }
        case .autoFocusButton:
            VStack(alignment: .leading, spacing: 6) {
                Button { Task { await camera.autoFocus() } } label: {
                    Label("Otomatik netle (AF)", systemImage: "viewfinder")
                        .font(.system(size: 16, weight: .heavy))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(.black)
                        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(camera.state != .connected)
                Text(camera.tapToFocusAvailable
                     ? "Sahne monitöründe görüntüye dokununca kamera o noktaya netlenir."
                     : "Kamerada dokunarak netleme kapalı (Dokunmatik İşlem). Dokununca mevcut AF alanında netler.")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.mute)
            }
        case .meter(let code):
            AudioMeter(level: Double(camera.props[code]?.value ?? 0) / 31)
        case .info(let title, let value):
            HStack { Text(title).font(.system(size: 14.5, weight: .semibold)); Spacer(); Text(value(camera)).font(.system(size: 15, weight: .bold).monospacedDigit()) }
        }
    }
}

/// Bir ayarın türüne göre çizilen satır
struct SettingRow: View {
    let def: SettingDef
    let state: PropState
    let enabled: Bool
    let set: (UInt64) -> Void
    @State private var sliderValue: Double = 0
    @State private var editing = false

    var body: some View {
        Group {
            switch def.kind {
            case .stepper: stepper
            case .chips: chips
            case .toggle(let on, let off):
                Toggle(isOn: Binding(get: { state.value == on }, set: { set($0 ? on : off) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(def.title).font(.system(size: 14.5, weight: .semibold))
                        if let s = def.subtitle { Text(s).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.mute) }
                    }
                }
                .tint(Theme.green)
            case .slider: slider
            case .info:
                HStack {
                    Text(def.title).font(.system(size: 14.5, weight: .semibold))
                    Spacer()
                    Text(text(state.value)).font(.system(size: 15, weight: .bold).monospacedDigit())
                }
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }

    private func text(_ v: UInt64) -> String {
        var s = state; s.value = v
        return SettingText.text(def.code, s, format: def.format)
    }

    private var stepper: some View {
        let opts = state.options
        let i = opts.firstIndex(of: state.value)
        return HStack(spacing: 4) {
            Text(def.title).font(.system(size: 14.5, weight: .semibold))
            Spacer(minLength: 8)
            stepButton("minus", disabled: i == nil || i == 0) { if let i, i > 0 { set(opts[i - 1]) } }
            Text(text(state.value))
                .font(.system(size: 15.5, weight: .bold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(minWidth: 92)
            stepButton("plus", disabled: i == nil || i == opts.count - 1) { if let i, i < opts.count - 1 { set(opts[i + 1]) } }
        }
    }

    private func stepButton(_ icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .bold))
                .frame(width: 40, height: 40)
                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.line))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }

    private var chips: some View {
        let opts = state.options.isEmpty ? [state.value] : state.options
        let long = opts.count > 4 || opts.contains { text($0).count > 12 }
        return VStack(alignment: .leading, spacing: 6) {
            if long { Text(def.title).font(.system(size: 14.5, weight: .semibold)) }
            if let sub = def.subtitle { Text(sub).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.mute) }
            HStack(spacing: 8) {
                if !long { Text(def.title).font(.system(size: 14.5, weight: .semibold)); Spacer(minLength: 8) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(opts, id: \.self) { v in
                            ChipButton(title: text(v), selected: v == state.value, compact: !long) { set(v) }
                        }
                    }
                }
                .fixedSize(horizontal: !long, vertical: false)
            }
        }
    }

    private var slider: some View {
        let r = state.range ?? 0...100
        let current = Double(state.range == nil ? Int64(bitPattern: state.value) : state.signed)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(def.title).font(.system(size: 14.5, weight: .semibold))
                Spacer()
                Text(sliderText(editing ? sliderValue : current))
                    .font(.system(size: def.format == .kelvin ? 22 : 15.5, weight: .heavy).monospacedDigit())
            }
            ZStack {
                if def.format == .kelvin {
                    Capsule().fill(Theme.kelvinGradient).frame(height: 8)
                }
                Slider(value: Binding(get: { editing ? sliderValue : current }, set: { sliderValue = $0 }),
                       in: Double(r.lowerBound)...Double(max(r.upperBound, r.lowerBound + 1)),
                       step: Double(max(1, state.step)), onEditingChanged: { isEditing in
                    if isEditing { sliderValue = current; editing = true }
                    else {
                        editing = false
                        set(UInt64(bitPattern: Int64(sliderValue.rounded())))
                    }
                })
                .tint(def.format == .kelvin ? .clear : Theme.ink)
            }
        }
    }

    private func sliderText(_ v: Double) -> String {
        var s = state
        s.value = UInt64(bitPattern: Int64(v.rounded()))
        s.type = 0x0005 // işaretli göster
        return SettingText.text(def.code, s, format: def.format)
    }
}

/// Demo kamerada ses seviyesi göstergesi
private struct AudioMeter: View {
    let level: Double
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let a = max(0, min(1, level * (0.55 + 0.35 * abs(sin(t * 3.1))) + Double.random(in: 0...0.08)))
            let n = Int(a * 24)
            HStack(spacing: 2) {
                ForEach(0..<24, id: \.self) { k in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(k < n ? (k > 20 ? Theme.red : k > 16 ? Theme.amber : Theme.green) : Color(hex: 0x2C2C33))
                        .frame(height: 10)
                }
            }
        }
    }
}

/// Hafıza kartları ve formatlama
private struct CardSection: View {
    @ObservedObject var camera: CameraSource
    @State private var quick = true
    @State private var confirmSlot: Int?

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(0..<camera.slots.count, id: \.self) { i in slotCard(i) }
            }
            Toggle(isOn: $quick) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hızlı format").font(.system(size: 14.5, weight: .semibold))
                    Text("Kapalıysa tam format yapılır (daha uzun sürer).").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.mute)
                }
            }
            .tint(Theme.green)
            .padding(.horizontal, 4)
        }
        .confirmationDialog("Slot \(confirmSlot ?? 1) formatlansın mı?",
                            isPresented: Binding(get: { confirmSlot != nil }, set: { if !$0 { confirmSlot = nil } }),
                            titleVisibility: .visible) {
            Button("Formatla – tüm kayıtlar silinir", role: .destructive) {
                guard let slot = confirmSlot else { return }
                Task {
                    do { try await camera.formatCard(slot: slot, quick: quick) } catch { camera.report(error) }
                }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("\(camera.name) kamerasındaki Slot \(confirmSlot ?? 1) kartında bulunan her şey kalıcı olarak silinecek. \(quick ? "Hızlı" : "Tam") format yapılacak.")
        }
    }

    @ViewBuilder private func slotCard(_ i: Int) -> some View {
        let s = camera.slots[i]
        VStack(alignment: .leading, spacing: 8) {
            Text("Slot \(i + 1)").font(.system(size: 15, weight: .bold))
            if !s.present {
                Text("Kart takılı değil").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.mute)
                Spacer(minLength: 0)
            } else {
                if let p = s.formatProgress {
                    Text("Formatlanıyor… %\(Int(p * 100))").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(Theme.mute)
                    ProgressView(value: p).tint(Theme.amber)
                } else {
                    if let cap = s.capacityGB, let used = s.usedFraction {
                        Text("\(Int(used * Double(cap))) / \(cap) GB · \(s.clips ?? 0) klip").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(Theme.mute)
                        ProgressView(value: used).tint(Theme.ink)
                    }
                    if let sec = s.remainingSeconds {
                        Text("Kalan kayıt süresi: \(sec / 3600) sa \(sec / 60 % 60) dk").font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(Theme.mute)
                    }
                }
                Button { confirmSlot = i + 1 } label: {
                    Text("Formatla").font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(Color(hex: 0xFF6B62))
                        .background(Theme.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.red.opacity(0.33)))
                }
                .buttonStyle(.plain)
                .disabled(!s.canFormat || s.formatProgress != nil || camera.state != .connected)
                .opacity(s.canFormat ? 1 : 0.4)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.line))
    }
}
