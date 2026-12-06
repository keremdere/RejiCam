import SwiftUI

/// Sinema monitörü dili: saf siyah, kamera OSD'si gibi dar ve okunaklı rakamlar,
/// yalnızca işlevsel renkler (kırmızı = sahne/tally, sarı = seçili/netlik, yeşil = sinyal var).
enum Theme {
    static let bg = Color.black
    static let panel = Color(hex: 0x0C0C0E)
    static let panel2 = Color(hex: 0x151518)
    static let line = Color(hex: 0x232327)
    static let ink = Color(hex: 0xF6F3EC)      // sıcak, kağıt beyazı
    static let mute = Color(hex: 0x9C988F)     // daha okunaklı sıcak gri
    static let label = Color(hex: 0xC9B98F)    // OSD etiketleri: soluk pirinç
    static let red = Color(hex: 0xFF3B30)
    static let amber = Color(hex: 0xFFC21A)
    static let green = Color(hex: 0x34E07A)

    static let kelvinGradient = LinearGradient(colors: [Color(hex: 0xFF9A3C), Color(hex: 0xFFF3E0), Color(hex: 0xCFE3FF), Color(hex: 0x4C8DFF)],
                                               startPoint: .leading, endPoint: .trailing)

    /// OSD değerleri (ISO, shutter…)
    static func value(_ size: CGFloat = 17) -> Font {
        .system(size: size * 1.08, weight: .heavy).width(.condensed).monospacedDigit()
    }
    /// OSD etiketleri (küçük, büyük harf)
    static let labelFont = Font.system(size: 10, weight: .heavy).width(.expanded)
    static let body = Font.system(size: 14, weight: .medium)
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    /// İnce çerçeveli koyu yüzey
    func panelStyle(radius: CGFloat = 6) -> some View {
        background(Theme.panel, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Theme.line, lineWidth: 1))
    }
}

/// OSD etiketi: küçük, aralıklı, büyük harf
struct OSDLabel: View {
    let text: String
    var color: Color = Theme.label
    var body: some View {
        Text(text.uppercased(with: Locale(identifier: "tr_TR")))
            .font(Theme.labelFont)
            .tracking(0.6)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// Seçenek düğmesi (ayar listeleri)
struct ChipButton: View {
    let title: String
    let selected: Bool
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? 13 : 14, weight: .bold).width(.condensed).monospacedDigit())
                .lineLimit(1)
                .padding(.horizontal, compact ? 10 : 12)
                .frame(minHeight: compact ? 34 : 40)
                .foregroundStyle(selected ? Color.black : Theme.ink)
                .background(selected ? Theme.amber : Theme.panel2, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? Theme.amber : Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Araç düğmesi: simge + küçük etiket, açıkken sarı
struct ToolButton: View {
    let icon: String
    let label: String
    var active = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                OSDLabel(text: label, color: active ? .black : Theme.mute)
            }
            .frame(minWidth: 52, minHeight: 48)
            .padding(.horizontal, 4)
            .foregroundStyle(active ? Color.black : Theme.ink)
            .background(active ? Theme.amber : Theme.panel, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? Theme.amber : Theme.line))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}

/// RejiCam işareti: "RC" ve sağ üstte kırmızı kayıt noktası
struct LogoMark: View {
    var size: CGFloat = 26
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Text("RC")
                .font(.system(size: size * 0.62, weight: .black))
                .tracking(-size * 0.02)
                .foregroundStyle(Theme.ink)
                .frame(width: size, height: size, alignment: .bottomLeading)
            Circle().fill(Theme.red)
                .frame(width: size * 0.3, height: size * 0.3)
                .offset(x: size * 0.08, y: -size * 0.02)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
