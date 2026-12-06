import SwiftUI

/// Sahne monitörü: tam görüntü, tally, dokunarak netlik, isteğe bağlı histogram ve kılavuz çizgileri.
struct MonitorView: View {
    @ObservedObject var camera: CameraSource
    let letter: String
    var overlay: CGImage?
    var showGrid: Bool
    @State private var focusMarker: CGPoint?
    @State private var focusLocked = false
    @State private var cutFlash = false

    var body: some View {
        GeometryReader { geo in
            let rect = imageRect(in: geo.size)
            ZStack(alignment: .topLeading) {
                Color.black
                if let img = camera.frame {
                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .opacity(cutFlash ? 0.2 : 1)
                } else {
                    StatusPlaceholder(camera: camera).frame(width: geo.size.width, height: geo.size.height)
                }

                if showGrid {
                    Path { p in
                        for i in 1...2 {
                            let x = rect.minX + rect.width * CGFloat(i) / 3, y = rect.minY + rect.height * CGFloat(i) / 3
                            p.move(to: CGPoint(x: x, y: rect.minY)); p.addLine(to: CGPoint(x: x, y: rect.maxY))
                            p.move(to: CGPoint(x: rect.minX, y: y)); p.addLine(to: CGPoint(x: rect.maxX, y: y))
                        }
                    }
                    .stroke(.white.opacity(0.35), lineWidth: 0.5)
                    .allowsHitTesting(false)
                }

                if let p = focusMarker {
                    FocusMark(locked: focusLocked).position(p)
                        .transition(.scale(scale: 1.5).combined(with: .opacity))
                }

                // Tally ve kamera adı
                HStack(spacing: 6) {
                    Text(letter).font(.system(size: 12, weight: .black).width(.condensed).monospacedDigit())
                        .frame(width: 22, height: 20)
                        .background(Theme.red, in: RoundedRectangle(cornerRadius: 3))
                    Text(camera.name.uppercased(with: Locale(identifier: "tr_TR")))
                        .font(.system(size: 12, weight: .heavy).width(.condensed).monospacedDigit())
                        .shadow(color: .black, radius: 2)
                    Spacer()
                    if let start = camera.recordStart { RecBadge(start: start) }
                    Timecode()
                }
                .padding(8)
                .allowsHitTesting(false)

                if let ov = overlay {
                    Image(decorative: ov, scale: 1)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { value in
                guard camera.state == .connected, rect.contains(value.location) else { return }
                let n = CGPoint(x: (value.location.x - rect.minX) / rect.width, y: (value.location.y - rect.minY) / rect.height)
                focusLocked = false
                withAnimation(.easeOut(duration: 0.18)) { focusMarker = value.location }
                Task {
                    await camera.focus(at: n)
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    focusLocked = true
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    withAnimation { focusMarker = nil }
                }
            })
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay(Rectangle().stroke(Theme.red, lineWidth: 2))
        .overlay(alignment: .bottom) { MessageBanner(camera: camera).padding(.bottom, 10) }
        .onChange(of: camera.id) { _, _ in
            cutFlash = true
            withAnimation(.easeOut(duration: 0.16)) { cutFlash = false }
        }
        .accessibilityLabel("Sahne monitörü, netlemek için dokun")
    }

    private func imageRect(in size: CGSize) -> CGRect {
        guard let img = camera.frame, img.size.width > 0, img.size.height > 0 else { return CGRect(origin: .zero, size: size) }
        let s = min(size.width / img.size.width, size.height / img.size.height)
        let w = img.size.width * s, h = img.size.height * s
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}

/// Köşe işaretli netlik karesi
private struct FocusMark: View {
    let locked: Bool
    var body: some View {
        let c = locked ? Theme.green : Theme.amber
        ZStack {
            ForEach(0..<4, id: \.self) { i in
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 14)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: 14, y: 0))
                }
                .stroke(c, lineWidth: 2)
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(Double(i) * 90))
                .offset(x: i == 1 || i == 2 ? 22 : -22, y: i >= 2 ? 22 : -22)
            }
        }
        .frame(width: 60, height: 60)
    }
}

/// Akan zaman kodu (25 fps)
struct Timecode: View {
    @State private var start = Date()
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 25)) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            Text(String(format: "%02d:%02d:%02d:%02d", Int(t) / 3600, Int(t) / 60 % 60, Int(t) % 60, Int(t * 25) % 25))
                .font(.system(size: 12, weight: .bold).width(.condensed).monospacedDigit())
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
        }
    }
}

/// Parlaklık histogramı (canlı görüntüden, saniyede birkaç kez)
struct HistogramView: View {
    let image: UIImage
    @State private var bins: [Double] = Array(repeating: 0, count: 64)
    @State private var last = Date.distantPast

    var body: some View {
        Canvas { ctx, size in
            let w = size.width / CGFloat(bins.count)
            var p = Path()
            p.move(to: CGPoint(x: 0, y: size.height))
            for (i, b) in bins.enumerated() {
                p.addLine(to: CGPoint(x: CGFloat(i) * w, y: size.height * (1 - b)))
            }
            p.addLine(to: CGPoint(x: size.width, y: size.height))
            ctx.fill(p, with: .color(.white.opacity(0.75)))
        }
        .padding(4)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 3))
        .onChange(of: image) { _, img in
            guard Date().timeIntervalSince(last) > 0.25 else { return }
            last = Date()
            Task.detached(priority: .utility) {
                let b = Self.compute(img)
                await MainActor.run { bins = b }
            }
        }
    }

    nonisolated static func compute(_ img: UIImage) -> [Double] {
        guard let cg = img.cgImage else { return Array(repeating: 0, count: 64) }
        let w = 96, h = 54
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return Array(repeating: 0, count: 64)
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var hist = [Double](repeating: 0, count: 64)
        for i in stride(from: 0, to: px.count, by: 4) {
            let y = 0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])
            hist[min(63, Int(y / 4))] += 1
        }
        let m = max(1, hist.max() ?? 1)
        return hist.map { sqrt($0 / m) }
    }
}

/// Kaynak kutusu: numaralı, tally çerçeveli
struct SourceTile: View {
    @ObservedObject var camera: CameraSource
    let letter: String
    let isProgram: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Color.black
                    if let img = camera.frame {
                        Image(uiImage: img).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        StatusPlaceholder(camera: camera, compact: true)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipped()
                HStack(spacing: 5) {
                    Text(letter).font(.system(size: 11, weight: .black).width(.condensed).monospacedDigit())
                        .foregroundStyle(isProgram ? .white : Theme.ink)
                        .frame(width: 18, height: 16)
                        .background(isProgram ? Theme.red : Theme.panel2, in: RoundedRectangle(cornerRadius: 2))
                    Text(camera.name.uppercased(with: Locale(identifier: "tr_TR")))
                        .font(.system(size: 10.5, weight: .heavy).width(.condensed).monospacedDigit()).lineLimit(1)
                    Spacer(minLength: 2)
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                }
                .padding(.horizontal, 6).padding(.vertical, 5)
                .background(Theme.panel)
            }
            .overlay(Rectangle().stroke(isProgram ? Theme.red : Theme.line, lineWidth: isProgram ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(camera.name) kamerasını sahneye al")
    }

    private var statusColor: Color {
        switch camera.state {
        case .connected: return Theme.green
        case .connecting: return Theme.amber
        case .disconnected: return Theme.mute
        case .failed: return Theme.red
        }
    }
}

/// Görüntü yokken bağlantı durumu
struct StatusPlaceholder: View {
    @ObservedObject var camera: CameraSource
    var compact = false

    var body: some View {
        VStack(spacing: 8) {
            switch camera.state {
            case .connecting, .connected:
                ProgressView().tint(Theme.ink)
                if !compact { OSDLabel(text: camera.state == .connecting ? "Bağlanıyor" : "Görüntü bekleniyor") }
            case .failed, .disconnected:
                Image(systemName: "wifi.slash").font(compact ? .body : .title2)
                if !compact {
                    Text(camera.state.label).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.center).frame(maxWidth: 320)
                    Button { Task { await camera.connect() } } label: {
                        OSDLabel(text: "Yeniden bağlan", color: .black)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Theme.amber, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(Theme.mute)
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Kameradan gelen kısa mesaj
struct MessageBanner: View {
    @ObservedObject var camera: CameraSource
    var body: some View {
        if let msg = camera.lastMessage {
            Text(msg)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.amber, in: RoundedRectangle(cornerRadius: 4))
                .padding(.horizontal, 12)
                .onTapGesture { camera.lastMessage = nil }
                .task(id: msg) {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if camera.lastMessage == msg { camera.lastMessage = nil }
                }
        }
    }
}

/// Kayıt göstergesi: yanıp sönen kırmızı nokta + süre
struct RecBadge: View {
    let start: Date
    var compact = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let t = Int(ctx.date.timeIntervalSince(start))
            let on = Int(ctx.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
            HStack(spacing: 4) {
                Circle().fill(on ? Color.white : Color.white.opacity(0.35)).frame(width: 7, height: 7)
                Text(compact ? "REC" : String(format: "REC %02d:%02d:%02d", t / 3600, t / 60 % 60, t % 60))
                    .font(.system(size: compact ? 10 : 12, weight: .black).width(.condensed).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Theme.red, in: RoundedRectangle(cornerRadius: 3))
        }
    }
}

/// Çoklu görünüm hücresi: büyük görüntü, tally, kayıt ve kısa OSD satırı
struct MultiCell: View {
    @ObservedObject var camera: CameraSource
    let letter: String
    let isActive: Bool
    var overlay: CGImage?
    let onSelect: () -> Void
    let onRecord: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.black
                if let img = camera.frame {
                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if isActive, let ov = overlay {
                        Image(decorative: ov, scale: 1).resizable().interpolation(.none)
                            .aspectRatio(img.size.width / max(1, img.size.height), contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    StatusPlaceholder(camera: camera, compact: true)
                }
                HStack(spacing: 5) {
                    Text(letter).font(.system(size: 11, weight: .black).width(.condensed).monospacedDigit())
                        .frame(width: 20, height: 18)
                        .background(isActive ? Theme.red : Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
                    Text(camera.name.uppercased(with: Locale(identifier: "tr_TR")))
                        .font(.system(size: 11, weight: .heavy).width(.condensed).monospacedDigit()).lineLimit(1)
                        .shadow(color: .black, radius: 2)
                    Spacer(minLength: 2)
                    if let start = camera.recordStart { RecBadge(start: start, compact: true) }
                }
                .padding(6)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelect)

            HStack(spacing: 8) {
                ForEach(osd, id: \.self) { t in
                    Text(t).font(.system(size: 11, weight: .bold).width(.condensed).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 2)
                Button(action: onRecord) {
                    Circle()
                        .fill(camera.isRecording ? Theme.red : Color.clear)
                        .overlay(Circle().stroke(Theme.red, lineWidth: 2))
                        .frame(width: 18, height: 18)
                        .padding(4)
                }
                .buttonStyle(.plain)
                .disabled(camera.state != .connected)
                .accessibilityLabel(camera.isRecording ? "Kaydı durdur" : "Kayda başla")
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Theme.panel)
        }
        .overlay(Rectangle().stroke(isActive ? Theme.red : Theme.line, lineWidth: isActive ? 2 : 1))
    }

    private var osd: [String] {
        var o: [String] = []
        if camera.value(P.shutterMode) == 2, let a = camera.text(P.shutterAngle, .angle) { o.append(a) }
        else if let s = camera.text(P.shutter, .shutter) { o.append(s) }
        if let f = camera.text(P.fNumber, .fNumber) { o.append(f) }
        if let iso = camera.value(P.iso) { let n = iso & 0x00FF_FFFF; o.append(n == 0x00FF_FFFF ? "ISO A" : "ISO \(n)") }
        if let k = camera.kelvinValue { o.append("\(k)K") }
        if let b = camera.text(P.battery, .percent) { o.append(b) }
        return o
    }
}
