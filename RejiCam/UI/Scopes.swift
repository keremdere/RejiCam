import SwiftUI

/// Kareleri ölçek hesaplayıcıya besleyen görünmez görünüm (sahnedeki kamera değiştikçe yenilenir)
struct ScopeFeeder: View {
    @ObservedObject var camera: CameraSource
    let analyzer: ScopeAnalyzer
    let scopes: Set<ScopeKind>
    let overlay: MonitorOverlay

    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: camera.frame) { _, img in
                let iso = camera.value(P.iso).map { Int($0 & 0x00FF_FFFF) }.flatMap { $0 == 0x00FF_FFFF ? nil : $0 }
                analyzer.feed(img, scopes: scopes, overlay: overlay, iso: iso)
            }
    }
}

/// DaVinci benzeri iki bölmeli ölçek paneli
struct ScopesPanel: View {
    @ObservedObject var analyzer: ScopeAnalyzer
    @Binding var left: ScopeKind
    @Binding var right: ScopeKind
    var height: CGFloat = 132

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                pane($left)
                pane($right)
            }
        }
    }

    private func pane(_ kind: Binding<ScopeKind>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Menu {
                ForEach(ScopeKind.allCases) { k in
                    Button { kind.wrappedValue = k } label: {
                        if k == kind.wrappedValue { Label(k.title, systemImage: "checkmark") } else { Text(k.title) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    OSDLabel(text: kind.wrappedValue.short, color: Theme.ink)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .heavy)).foregroundStyle(Theme.mute)
                    Spacer()
                }
                .padding(.horizontal, 6).padding(.vertical, 4)
            }
            ZStack {
                Color.black
                scope(kind.wrappedValue)
            }
            .frame(height: height)
            .clipped()
        }
        .panelStyle(radius: 4)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func scope(_ k: ScopeKind) -> some View {
        let o = analyzer.output
        switch k {
        case .waveform:
            ZStack { Graticule(); if let i = o.waveform { Image(decorative: i, scale: 1).resizable() } }
        case .parade:
            ZStack {
                Graticule(columns: 3)
                if let i = o.parade { Image(decorative: i, scale: 1).resizable() }
            }
        case .vectorscope:
            ZStack {
                VectorGraticule()
                if let i = o.vectorscope { Image(decorative: i, scale: 1).resizable().aspectRatio(1, contentMode: .fit) }
            }
        case .histogram:
            Canvas { ctx, size in
                for (bins, color) in [(o.histR, Color.red), (o.histG, Color.green), (o.histB, Color.blue)] where !bins.isEmpty {
                    var p = Path()
                    let w = size.width / CGFloat(bins.count)
                    p.move(to: CGPoint(x: 0, y: size.height))
                    for (i, b) in bins.enumerated() { p.addLine(to: CGPoint(x: CGFloat(i) * w, y: size.height * (1 - b))) }
                    p.addLine(to: CGPoint(x: size.width, y: size.height))
                    ctx.blendMode = .plusLighter
                    ctx.fill(p, with: .color(color.opacity(0.55)))
                }
            }
            .background(Graticule(lines: false))
        }
    }

    private func stat(_ name: String, _ v: Double, warn: Double, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(v > warn ? color : Theme.line).frame(width: 7, height: 7)
            OSDLabel(text: name)
            Text(String(format: "%%%.1f", v * 100)).font(Theme.value(12))
                .foregroundStyle(v > warn ? color : Theme.ink)
        }
    }
}

/// Dalga formu ızgarası: 0–25–50–75–100 IRE
private struct Graticule: View {
    var columns = 1
    var lines = true
    var body: some View {
        Canvas { ctx, size in
            for i in 0...4 {
                let y = size.height * CGFloat(i) / 4
                var p = Path(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(p, with: .color(.white.opacity(i == 0 ? 0.35 : 0.14)), lineWidth: i == 0 ? 1 : 0.5)
                if lines && i < 4 {
                    ctx.draw(Text("\(100 - i * 25)").font(.system(size: 8, design: .monospaced)).foregroundStyle(.white.opacity(0.45)),
                             at: CGPoint(x: 9, y: y + 6))
                }
            }
            if columns > 1 {
                for c in 1..<columns {
                    let x = size.width * CGFloat(c) / CGFloat(columns)
                    var p = Path(); p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(p, with: .color(.white.opacity(0.2)), lineWidth: 0.5)
                }
            }
        }
    }
}

/// Vektörskop ızgarası: daire, renk hedefleri ve ten çizgisi
private struct VectorGraticule: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height), c = CGPoint(x: size.width / 2, y: size.height / 2), r = s / 2 - 4
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.2)), lineWidth: 0.5)
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r / 2, y: c.y - r / 2, width: r, height: r)), with: .color(.white.opacity(0.1)), lineWidth: 0.5)
            // Ten tonu çizgisi (~123°)
            let a = 123.0 * .pi / 180
            var skin = Path(); skin.move(to: c); skin.addLine(to: CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y - r * CGFloat(sin(a))))
            ctx.stroke(skin, with: .color(Color(hex: 0xFFB070).opacity(0.5)), lineWidth: 0.8)
            // Renk hedefleri (%75 renk çubukları için yaklaşık Cb/Cr)
            let targets: [(String, Double, Double)] = [("R", -0.17, 0.5), ("Yl", -0.5, 0.04), ("G", -0.33, -0.42), ("Cy", 0.17, -0.5), ("B", 0.5, -0.04), ("Mg", 0.33, 0.42)]
            for (n, cb, cr) in targets {
                let p = CGPoint(x: c.x + CGFloat(cb) * r * 0.75 * 2, y: c.y - CGFloat(cr) * r * 0.75 * 2)
                ctx.stroke(Path(CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(.white.opacity(0.35)), lineWidth: 0.6)
                ctx.draw(Text(n).font(.system(size: 7, design: .monospaced)).foregroundStyle(.white.opacity(0.4)), at: CGPoint(x: p.x + 9, y: p.y))
            }
        }
    }
}

/// Görüntü kalitesi satırı: patlama, ezilme, gürültü riski ve öneri (yüzdelerle)
struct QualityBar: View {
    @ObservedObject var analyzer: ScopeAnalyzer

    var body: some View {
        let o = analyzer.output
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                meter("Patlama", o.clipHigh, scale: 0.05, warn: 0.005, bad: 0.02)
                meter("Ezilme", o.clipLow, scale: 0.2, warn: 0.02, bad: 0.08)
                meter("Gürültü", o.noiseRisk, scale: 1, warn: 0.33, bad: 0.66, note: noiseNote(o))
                VStack(alignment: .leading, spacing: 2) {
                    OSDLabel(text: "Ort. IRE")
                    Text(o.valid ? String(format: "%.0f", o.meanIRE) : "—").font(Theme.value(15))
                        .foregroundStyle(o.meanIRE < 22 ? Theme.amber : Theme.ink)
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
                .frame(minWidth: 62, alignment: .leading)
                .panelStyle(radius: 4)
            }
            if let a = o.advice {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.amber)
                    Text(a).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ink)
                }
            }
        }
    }

    private func noiseNote(_ o: ScopeFrame) -> String {
        guard o.valid else { return "" }
        switch o.noiseVerdict {
        case .clean: return "Temiz"
        case .light: return "Hafif kirli"
        case .noisy: return "Kirli"
        }
    }

    private func meter(_ title: String, _ v: Double, scale: Double, warn: Double, bad: Double, note: String = "") -> some View {
        let color = v >= bad ? Theme.red : (v >= warn ? Theme.amber : Theme.green)
        return VStack(alignment: .leading, spacing: 3) {
            OSDLabel(text: title)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(analyzer.output.valid ? String(format: "%%%.1f", v * 100) : "—")
                    .font(Theme.value(15)).foregroundStyle(analyzer.output.valid ? color : Theme.mute)
                if !note.isEmpty {
                    Text(note).font(.system(size: 9, weight: .heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    Capsule().fill(color).frame(width: g.size.width * min(1, v / scale))
                }
            }
            .frame(height: 3)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelStyle(radius: 4)
    }
}
