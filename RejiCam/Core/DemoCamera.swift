import SwiftUI

/// Gerçek kamera olmadan arayüzü test etmek için sahte kamera.
/// Bir stüdyo sahnesi çizer; beyaz dengesi, pozlama, renk profili, zebra ve işaretler görüntüye yansır.
@MainActor
final class DemoCamera: CameraSource {
    private var task: Task<Void, Never>?
    private var focusPoint = CGPoint(x: 0.5, y: 0.45)
    private var focusFlash: Date = .distantPast
    private let framing: (zoom: CGFloat, x: CGFloat, y: CGFloat, mirror: Bool)
    private let model: String

    override var kindLabel: String { "Demo" }
    override var addressLabel: String { "simülasyon" }
    override var modelName: String { model }

    init(name: String, index: Int) {
        let framings: [(CGFloat, CGFloat, CGFloat, Bool)] = [(1, 0.5, 0.5, false), (2.3, 0.56, 0.4, false), (1.45, 0.42, 0.52, true), (3, 0.5, 0.75, false)]
        framing = framings[index % framings.count]
        model = index % 2 == 1 ? "ILME-FX30" : "ILME-FX3"
        super.init(name: name)

        var p: [UInt16: PropState] = [:]
        for d in SettingsCatalog.allDefs {
            var s = PropState(value: d.demoDefault)
            if !d.demoOptions.isEmpty { s.options = d.demoOptions }
            if let r = d.demoRange { s.range = r; s.step = d.demoStep; s.type = r.lowerBound < 0 ? 0x0003 : 0x0004 }
            if d.kind == .info { s.settable = false }
            p[d.code] = s
        }
        // Kameraya göre biraz farklı başlangıç
        if index == 1 { p[P.pictureProfile]?.value = 11; p[P.whiteBalance]?.value = 0x8012; p[P.colorTemp]?.value = 5200; p[P.battery]?.value = 64 }
        if index == 2 { p[P.creativeLook]?.value = 6; p[P.zebra]?.value = 2; p[P.battery]?.value = 91 }
        props = p
        slots = [
            CardSlot(present: true, usedFraction: index == 2 ? 0.71 : 0.42, capacityGB: index == 2 ? 512 : 256, clips: index == 2 ? 118 : 42, canFormat: true),
            CardSlot(present: index != 2, usedFraction: 0.08, capacityGB: 128, clips: 6, canFormat: index != 2),
        ]
    }

    override func connect() async {
        state = .connecting
        try? await Task.sleep(nanoseconds: 400_000_000)
        state = .connected
        task?.cancel()
        task = Task { [weak self] in
            let start = Date()
            while !Task.isCancelled {
                guard let self else { return }
                self.frame = self.render(t: Date().timeIntervalSince(start))
                try? await Task.sleep(nanoseconds: 66_000_000) // ~15 fps
            }
        }
    }

    override func disconnect() async {
        task?.cancel(); task = nil
        await super.disconnect()
    }

    override func setValue(_ code: UInt16, _ value: UInt64) async {
        props[code]?.value = value
        if code == P.colorTemp { props[P.whiteBalance]?.value = 0x8012 }
        if code == P.creativeLook { props[P.pictureProfile]?.value = 0 }
    }

    override func toggleRecording() async {
        props[P.recState]?.value = isRecording ? 0 : 1
        syncRecordState()
    }

    override func focus(at point: CGPoint) async { focusPoint = point; focusFlash = Date() }
    override func autoFocus() async { focusFlash = Date() }

    override func formatCard(slot: Int, quick: Bool) async throws {
        let i = slot - 1
        guard slots.indices.contains(i) else { return }
        let steps = quick ? 12 : 36
        for s in 0...steps {
            slots[i].formatProgress = Double(s) / Double(steps)
            try await Task.sleep(nanoseconds: 120_000_000)
        }
        slots[i].formatProgress = nil
        slots[i].usedFraction = 0
        slots[i].clips = 0
        lastMessage = "Slot \(slot) formatlandı"
    }

    // MARK: Sahne çizimi

    private var exposureStops: CGFloat {
        if let m = value(P.movieShootingMode), m == 0x301 || m == 0x302 { return 0 } // Cine EI: sabit taban ISO
        let ev = CGFloat(Int16(truncatingIfNeeded: value(P.ev) ?? 0)) / 1000
        let iso = CGFloat(value(P.iso) ?? 800)
        let f = CGFloat(value(P.fNumber) ?? 280) / 100
        let den = CGFloat((value(P.shutter) ?? 0x10032) & 0xFFFF)
        let s = ev + log2(iso / 800) + 2 * log2(2.8 / f) - log2(max(1, den) / 50)
        return max(-3, min(3, s))
    }

    private func render(t: Double) -> UIImage {
        let size = CGSize(width: 640, height: 360)
        let kelvin = CGFloat(kelvinValue ?? 5600)
        let pp = value(P.pictureProfile) ?? 0
        let isLog = (7...9).contains(pp) && value(P.gammaAssist) != 2
        let look = value(P.creativeLook) ?? 1
        let isBW = pp == 0 && (look == 9 || look == 10)
        let stops = exposureStops
        let tint = CGFloat(props[P.tint]?.signed ?? 0)

        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let W = size.width, H = size.height, u = W / 1000

            cg.saveGState()
            cg.translateBy(x: W / 2, y: H / 2)
            cg.scaleBy(x: framing.zoom * (framing.mirror ? -1 : 1), y: framing.zoom)
            cg.translateBy(x: -framing.x * W, y: -framing.y * H)

            func fill(_ c: UIColor, _ r: CGRect) { cg.setFillColor(c.cgColor); cg.fill(r) }
            func ellipse(_ c: UIColor, _ r: CGRect) { cg.setFillColor(c.cgColor); cg.fillEllipse(in: r) }

            // Duvar
            let wall = CGGradient(colorsSpace: nil, colors: [UIColor(red: 0.11, green: 0.23, blue: 0.27, alpha: 1).cgColor, UIColor(red: 0.06, green: 0.13, blue: 0.16, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
            cg.drawLinearGradient(wall, start: .zero, end: CGPoint(x: 0, y: H), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            // Pencere
            fill(UIColor(red: 0.96, green: 0.85, blue: 0.66, alpha: 1), CGRect(x: 90 * u, y: 60 * u, width: 230 * u, height: 250 * u))
            fill(UIColor(red: 0.06, green: 0.13, blue: 0.16, alpha: 1), CGRect(x: 200 * u, y: 60 * u, width: 8 * u, height: 250 * u))
            fill(UIColor(red: 0.06, green: 0.13, blue: 0.16, alpha: 1), CGRect(x: 90 * u, y: 180 * u, width: 230 * u, height: 8 * u))
            // Bitki
            for i in 0..<7 {
                cg.saveGState()
                cg.translateBy(x: CGFloat(70 + i * 9) * u, y: CGFloat(330 - i * 22) * u)
                cg.rotate(by: CGFloat(i - 3) * 0.32)
                ellipse(UIColor(red: 0.18, green: 0.35, blue: 0.23, alpha: 1), CGRect(x: -26 * u, y: -70 * u, width: 52 * u, height: 140 * u))
                cg.restoreGState()
            }
            fill(UIColor(red: 0.29, green: 0.21, blue: 0.15, alpha: 1), CGRect(x: 48 * u, y: 360 * u, width: 52 * u, height: 70 * u))
            // Lamba
            ellipse(UIColor(red: 1, green: 0.84, blue: 0.59, alpha: 0.25), CGRect(x: 640 * u, y: -50 * u, width: 320 * u, height: 320 * u))
            ellipse(UIColor(red: 0.91, green: 0.71, blue: 0.44, alpha: 1), CGRect(x: 774 * u, y: 84 * u, width: 52 * u, height: 52 * u))
            // Kişi
            let sway = CGFloat(sin(t * 0.7)) * 7 * u, br = CGFloat(sin(t * 1.6)) * 2 * u, px = 560 * u + sway
            let body = UIBezierPath()
            body.move(to: CGPoint(x: px - 120 * u, y: 560 * u))
            body.addQuadCurve(to: CGPoint(x: px, y: 320 * u + br), controlPoint: CGPoint(x: px - 115 * u, y: 330 * u + br))
            body.addQuadCurve(to: CGPoint(x: px + 120 * u, y: 560 * u), controlPoint: CGPoint(x: px + 115 * u, y: 330 * u + br))
            cg.setFillColor(UIColor(red: 0.75, green: 0.22, blue: 0.17, alpha: 1).cgColor); body.fill()
            fill(UIColor(red: 0.85, green: 0.63, blue: 0.48, alpha: 1), CGRect(x: px - 20 * u, y: 280 * u + br, width: 40 * u, height: 50 * u))
            let hy = 235 * u + br
            ellipse(UIColor(red: 0.85, green: 0.63, blue: 0.48, alpha: 1), CGRect(x: px - 62 * u, y: hy - 74 * u, width: 124 * u, height: 148 * u))
            ellipse(UIColor(red: 0.73, green: 0.5, blue: 0.36, alpha: 1), CGRect(x: px + 4 * u, y: hy - 50 * u, width: 52 * u, height: 116 * u))
            ellipse(UIColor(red: 0.14, green: 0.09, blue: 0.06, alpha: 1), CGRect(x: px - 66 * u, y: hy - 78 * u, width: 132 * u, height: 70 * u))
            let blink: CGFloat = t.truncatingRemainder(dividingBy: 4) < 0.12 ? 2 : 10
            ellipse(.black, CGRect(x: px - 28 * u, y: hy - blink / 2 * u, width: 12 * u, height: blink * u))
            ellipse(.black, CGRect(x: px + 14 * u, y: hy - blink / 2 * u, width: 12 * u, height: blink * u))
            // Masa ve mikrofon
            fill(UIColor(red: 0.42, green: 0.29, blue: 0.2, alpha: 1), CGRect(x: -W, y: 470 * u, width: W * 3, height: H))
            fill(UIColor(red: 0.54, green: 0.39, blue: 0.27, alpha: 1), CGRect(x: -W, y: 470 * u, width: W * 3, height: 5 * u))
            fill(.black, CGRect(x: px - 70 * u, y: 400 * u, width: 12 * u, height: 72 * u))
            ellipse(.black, CGRect(x: px - 86 * u, y: 362 * u, width: 44 * u, height: 60 * u))
            fill(UIColor(white: 0.87, alpha: 1), CGRect(x: 680 * u, y: 440 * u, width: 120 * u, height: 32 * u))
            let windowRect = CGRect(x: 90 * u, y: 60 * u, width: 230 * u, height: 250 * u)
            let zebraPath = UIBezierPath(rect: windowRect)
            cg.restoreGState()

            let full = CGRect(origin: .zero, size: size)
            // Beyaz dengesi: ayar sahne ışığından (5600K) düşükse görüntü maviye, yüksekse turuncuya kayar
            let d = max(-1, min(1, (5600 - kelvin) / 2600))
            if abs(d) > 0.03 {
                cg.setBlendMode(.softLight)
                cg.setFillColor((d > 0 ? UIColor(red: 0.24, green: 0.47, blue: 1, alpha: abs(d) * 0.75) : UIColor(red: 1, green: 0.55, blue: 0.16, alpha: abs(d) * 0.75)).cgColor)
                cg.fill(full)
            }
            if tint != 0 {
                cg.setBlendMode(.softLight)
                cg.setFillColor((tint < 0 ? UIColor(red: 0.16, green: 0.78, blue: 0.31, alpha: min(0.5, -tint / 120)) : UIColor(red: 0.86, green: 0.16, blue: 0.78, alpha: min(0.5, tint / 120))).cgColor)
                cg.fill(full)
            }
            if isLog {
                cg.setBlendMode(.saturation); cg.setFillColor(UIColor(white: 0.5, alpha: 0.55).cgColor); cg.fill(full)
                cg.setBlendMode(.normal); cg.setFillColor(UIColor(red: 0.47, green: 0.49, blue: 0.5, alpha: 0.32).cgColor); cg.fill(full)
            } else if pp == 11 {
                cg.setBlendMode(.softLight); cg.setFillColor(UIColor(red: 1, green: 0.67, blue: 0.47, alpha: 0.28).cgColor); cg.fill(full)
            } else if isBW {
                cg.setBlendMode(.saturation); cg.setFillColor(UIColor(white: 0.5, alpha: 1).cgColor); cg.fill(full)
                if look == 10 { cg.setBlendMode(.color); cg.setFillColor(UIColor(red: 0.59, green: 0.39, blue: 0.2, alpha: 0.55).cgColor); cg.fill(full) }
            } else if pp == 0 && look == 6 {
                cg.setBlendMode(.softLight); cg.setFillColor(UIColor(red: 0.16, green: 0.55, blue: 0.59, alpha: 0.35).cgColor); cg.fill(full)
            }
            if stops > 0.05 {
                cg.setBlendMode(.screen); cg.setFillColor(UIColor(white: 1, alpha: min(0.6, stops * 0.13)).cgColor); cg.fill(full)
            } else if stops < -0.05 {
                cg.setBlendMode(.normal); cg.setFillColor(UIColor(white: 0, alpha: min(0.8, -stops * 0.2)).cgColor); cg.fill(full)
            }
            cg.setBlendMode(.normal)

            // Zebra: penceredeki parlak alanda çizgiler
            if value(P.zebra) == 2 && stops > -0.3 {
                cg.saveGState()
                cg.translateBy(x: W / 2, y: H / 2)
                cg.scaleBy(x: framing.zoom * (framing.mirror ? -1 : 1), y: framing.zoom)
                cg.translateBy(x: -framing.x * W, y: -framing.y * H)
                zebraPath.addClip()
                cg.setStrokeColor(UIColor(white: 1, alpha: 0.75).cgColor)
                cg.setLineWidth(3 / framing.zoom)
                var x: CGFloat = -H
                while x < W { cg.move(to: CGPoint(x: x, y: H)); cg.addLine(to: CGPoint(x: x + H, y: 0)); x += 14 / framing.zoom }
                cg.strokePath()
                cg.restoreGState()
            }
            // İşaretler
            if value(P.centerMarker) == 2 {
                cg.setStrokeColor(UIColor(white: 1, alpha: 0.8).cgColor); cg.setLineWidth(2)
                cg.move(to: CGPoint(x: W / 2 - 16, y: H / 2)); cg.addLine(to: CGPoint(x: W / 2 + 16, y: H / 2))
                cg.move(to: CGPoint(x: W / 2, y: H / 2 - 16)); cg.addLine(to: CGPoint(x: W / 2, y: H / 2 + 16)); cg.strokePath()
            }
            if let a = value(P.aspectMarker), a != 1 {
                cg.setStrokeColor(UIColor(white: 1, alpha: 0.6).cgColor); cg.setLineWidth(1.5)
                let bh = (H - W / 2.39) / 2
                cg.stroke(CGRect(x: 0, y: bh, width: W, height: H - bh * 2))
            }
            // Netlik göstergesi
            if Date().timeIntervalSince(focusFlash) < 1.0 {
                let fp = CGPoint(x: focusPoint.x * W, y: focusPoint.y * H)
                cg.setStrokeColor(UIColor.systemGreen.cgColor); cg.setLineWidth(3)
                cg.stroke(CGRect(x: fp.x - 30, y: fp.y - 30, width: 60, height: 60))
            }
        }
    }
}
