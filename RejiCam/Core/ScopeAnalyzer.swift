import SwiftUI
import CoreGraphics

/// Renk/pozlama ölçekleri (DaVinci benzeri): dalga formu, RGB parade, vektörskop, RGB histogram,
/// ayrıca monitör üstü false color ve patlama/ezilme (clipping) katmanları.
enum ScopeKind: String, CaseIterable, Identifiable {
    case waveform, parade, vectorscope, histogram
    var id: String { rawValue }
    var title: String {
        switch self {
        case .waveform: return "Dalga formu"
        case .parade: return "RGB Parade"
        case .vectorscope: return "Vektörskop"
        case .histogram: return "Histogram"
        }
    }
    var short: String {
        switch self {
        case .waveform: return "WFM"
        case .parade: return "PARADE"
        case .vectorscope: return "VEKTÖR"
        case .histogram: return "HIST"
        }
    }
}

enum MonitorOverlay: String {
    case none, falseColor, clipping
}

struct ScopeFrame {
    var waveform: CGImage?
    var parade: CGImage?
    var vectorscope: CGImage?
    var histR: [Double] = []
    var histG: [Double] = []
    var histB: [Double] = []
    var overlay: CGImage?
    var clipHigh: Double = 0   // patlayan piksel oranı (0–1)
    var clipLow: Double = 0    // ezilen piksel oranı (0–1)
    var meanIRE: Double = 0    // ortalama parlaklık (0–100)
    var noiseSigma: Double = 0 // ölçülen gürültü (0–255 ölçeğinde)
    var noiseRisk: Double = 0  // gürültü / denoise ihtiyacı tahmini (0–1)
    var valid = false

    enum Verdict { case clean, light, noisy }
    var noiseVerdict: Verdict { noiseRisk < 0.33 ? .clean : (noiseRisk < 0.66 ? .light : .noisy) }

    /// Kısa öneri
    var advice: String? {
        guard valid else { return nil }
        if clipHigh > 0.02 { return "Patlama var: pozu kıs (iris, shutter, ND) ya da ISO'yu düşür" }
        if noiseRisk > 0.66 { return "Görüntü kirli: ışık ekle ya da Base ISO'yu yükselt; kurguda denoise gerekecek" }
        if meanIRE < 22 { return "Görüntü koyu: ışık az, sonradan açarsan gürültü artar" }
        if clipLow > 0.08 { return "Gölgeler eziliyor: siyahlarda detay kayboluyor" }
        if noiseRisk > 0.33 { return "Hafif gürültü: kurguda hafif denoise gerekebilir" }
        return nil
    }
}

@MainActor
final class ScopeAnalyzer: ObservableObject {
    @Published private(set) var output = ScopeFrame()
    private var busy = false
    private var last = Date.distantPast

    /// Yeni kareyi işler (en fazla ~8 kez/sn)
    func feed(_ image: UIImage?, scopes: Set<ScopeKind>, overlay: MonitorOverlay, iso: Int?) {
        guard let image, let cg = image.cgImage, !busy, Date().timeIntervalSince(last) > 0.12 else { return }
        busy = true
        last = Date()
        Task.detached(priority: .userInitiated) {
            let out = ScopeMath.analyze(cg, scopes: scopes, overlay: overlay, iso: iso)
            await MainActor.run {
                self.output = out
                self.busy = false
            }
        }
    }
}

enum ScopeMath {
    static let W = 240          // analiz genişliği
    static let WH = 128         // dalga formu yüksekliği
    static let VS = 160         // vektörskop boyutu

    static func analyze(_ cg: CGImage, scopes: Set<ScopeKind>, overlay: MonitorOverlay, iso: Int?) -> ScopeFrame {
        let H = max(54, Int(Double(W) * Double(cg.height) / Double(max(1, cg.width))))
        var px = [UInt8](repeating: 0, count: W * H * 4)
        guard let ctx = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return ScopeFrame()
        }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))

        var out = ScopeFrame()
        let n = W * H
        var wf = scopes.contains(.waveform) ? [UInt32](repeating: 0, count: W * WH) : []
        var pr = scopes.contains(.parade) ? [UInt32](repeating: 0, count: W * WH) : []
        var vs = scopes.contains(.vectorscope) ? [UInt32](repeating: 0, count: VS * VS) : []
        let wantHist = scopes.contains(.histogram)
        var hr = [Double](repeating: 0, count: 64), hg = hr, hb = hr
        var ov = overlay == .none ? [UInt8]() : [UInt8](repeating: 0, count: n * 4)
        var hi = 0, lo = 0
        var lumaSum = 0
        var lumaBuf = [Int16](repeating: 0, count: n)

        for y in 0..<H {
            for x in 0..<W {
                let i = (y * W + x) * 4
                let r = Int(px[i]), g = Int(px[i + 1]), b = Int(px[i + 2])
                let luma = (2126 * r + 7152 * g + 722 * b) / 10000
                let mx = max(r, g, b)
                lumaSum += luma
                lumaBuf[y * W + x] = Int16(luma)
                if mx >= 250 { hi += 1 }
                if mx <= 6 { lo += 1 }
                if !wf.isEmpty { wf[x * WH + luma * (WH - 1) / 255] += 1 }
                if !pr.isEmpty {
                    pr[(x / 3) * WH + r * (WH - 1) / 255] += 1
                    pr[(W / 3 + x / 3) * WH + g * (WH - 1) / 255] += 1
                    pr[(2 * W / 3 + x / 3) * WH + b * (WH - 1) / 255] += 1
                }
                if !vs.isEmpty {
                    let cb = (-1146 * r - 3854 * g + 5000 * b) / 10000   // −127…127
                    let cr = (5000 * r - 4542 * g - 458 * b) / 10000
                    let vx = VS / 2 + cb * (VS / 2 - 4) / 128
                    let vy = VS / 2 - cr * (VS / 2 - 4) / 128
                    if vx >= 0, vx < VS, vy >= 0, vy < VS { vs[vy * VS + vx] += 1 }
                }
                if wantHist { hr[r >> 2] += 1; hg[g >> 2] += 1; hb[b >> 2] += 1 }
                if !ov.isEmpty {
                    let o = i
                    if overlay == .clipping {
                        if mx >= 250 { ov[o] = 255; ov[o + 1] = 30; ov[o + 2] = 30; ov[o + 3] = 230 }
                        else if mx <= 6 { ov[o] = 40; ov[o + 1] = 90; ov[o + 2] = 255; ov[o + 3] = 220 }
                    } else {
                        let c = falseColor(luma * 100 / 255, luma)
                        ov[o] = c.0; ov[o + 1] = c.1; ov[o + 2] = c.2; ov[o + 3] = 255
                    }
                }
            }
        }

        out.clipHigh = Double(hi) / Double(n)
        out.clipLow = Double(lo) / Double(n)
        out.meanIRE = Double(lumaSum) / Double(n) / 255 * 100

        // Gürültü: Immerkær hızlı gürültü tahmini (3×3 Laplace maskesi), kenarlar hariç tutulur
        var acc = 0.0, cnt = 0
        for y in 1..<(H - 1) {
            for x in 1..<(W - 1) {
                let c = y * W + x
                let l = Int(lumaBuf[c])
                let lap = Int(lumaBuf[c - W - 1]) - 2 * Int(lumaBuf[c - W]) + Int(lumaBuf[c - W + 1])
                    - 2 * Int(lumaBuf[c - 1]) + 4 * l - 2 * Int(lumaBuf[c + 1])
                    + Int(lumaBuf[c + W - 1]) - 2 * Int(lumaBuf[c + W]) + Int(lumaBuf[c + W + 1])
                // güçlü kenarları (gerçek detay) sayma
                let gx = abs(Int(lumaBuf[c + 1]) - Int(lumaBuf[c - 1])), gy = abs(Int(lumaBuf[c + W]) - Int(lumaBuf[c - W]))
                if gx + gy < 24 && l > 8 && l < 245 { acc += Double(abs(lap)); cnt += 1 }
            }
        }
        out.noiseSigma = cnt > 0 ? (Double.pi / 2).squareRoot() * acc / (6 * Double(cnt)) : 0
        let measured = min(1, max(0, (out.noiseSigma - 0.9) / 3.5))
        var isoRisk = 0.0
        if let iso, iso > 0 { isoRisk = min(1, max(0, log2(Double(iso) / 1600) / log2(51_200 / 1600))) }
        let darkRisk = out.meanIRE < 30 ? (30 - out.meanIRE) / 30 : 0
        out.noiseRisk = min(1, max(measured, isoRisk * 0.85, measured * 0.6 + darkRisk * 0.5))
        out.valid = true
        if !wf.isEmpty { out.waveform = render(wf, width: W, height: WH, rows: true) { _ in (190, 255, 200) } }
        if !pr.isEmpty {
            out.parade = render(pr, width: W, height: WH, rows: true) { x in
                x < W / 3 ? (255, 70, 70) : (x < 2 * W / 3 ? (70, 255, 110) : (90, 140, 255))
            }
        }
        if !vs.isEmpty { out.vectorscope = render(vs, width: VS, height: VS, rows: false) { _ in (200, 255, 210) } }
        if wantHist {
            let m = max(1, (hr + hg + hb).max() ?? 1)
            out.histR = hr.map { sqrt($0 / m) }; out.histG = hg.map { sqrt($0 / m) }; out.histB = hb.map { sqrt($0 / m) }
        }
        if !ov.isEmpty { out.overlay = image(ov, width: W, height: H) }
        return out
    }

    /// ARRI/DaVinci tarzı false color (IRE yüzdesine göre)
    private static func falseColor(_ ire: Int, _ luma: Int) -> (UInt8, UInt8, UInt8) {
        switch ire {
        case ..<3: return (140, 0, 200)          // ezilmiş siyah: mor
        case 3..<10: return (30, 80, 255)        // çok koyu: mavi
        case 38..<46: return (40, 200, 70)       // %18 gri: yeşil
        case 52..<60: return (255, 120, 170)     // ten (bir stop üstü): pembe
        case 90..<98: return (255, 220, 0)       // patlamaya yakın: sarı
        case 98...: return (255, 30, 30)         // patlamış: kırmızı
        default:
            let v = UInt8(clamping: luma * 3 / 4)
            return (v, v, v)
        }
    }

    /// Yoğunluk dizisini görüntüye çevirir. rows=true: dizi [x * height + bin] (alt = 0)
    private static func render(_ counts: [UInt32], width: Int, height: Int, rows: Bool,
                               color: (Int) -> (Int, Int, Int)) -> CGImage? {
        var buf = [UInt8](repeating: 0, count: width * height * 4)
        let peak = Double(counts.max() ?? 1)
        let k = 255 / log(1 + max(1, peak))
        for x in 0..<width {
            let c = color(x)
            for yb in 0..<height {
                let v = rows ? counts[x * height + yb] : counts[yb * width + x]
                guard v > 0 else { continue }
                let a = min(255, 60 + log(1 + Double(v)) * k)
                let row = rows ? (height - 1 - yb) : yb
                let i = (row * width + x) * 4
                buf[i] = UInt8(c.0); buf[i + 1] = UInt8(c.1); buf[i + 2] = UInt8(c.2); buf[i + 3] = UInt8(a)
            }
        }
        return image(buf, width: width, height: height)
    }

    private static func image(_ rgba: [UInt8], width: Int, height: Int) -> CGImage? {
        let data = Data(rgba) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
