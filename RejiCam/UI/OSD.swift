import SwiftUI

/// Kamera ekranı (OSD) gibi değer şeridi. Her hücreye dokununca yalnızca o ayarın seçicisi açılır.
struct OSDCellSpec: Identifiable {
    let id: String
    let label: String
    let codes: [UInt16]          // dokununca açılacak ayarlar
    let value: @MainActor (CameraSource) -> String?
}

enum OSDLayout {
    @MainActor static func isCineEI(_ c: CameraSource) -> Bool {
        guard let m = c.value(P.movieShootingMode) else { return false }
        return m == 0x301 || m == 0x302
    }

    static let top: [OSDCellSpec] = [
        OSDCellSpec(id: "mode", label: "Mod", codes: [P.movieShootingMode, P.exposureMode]) { c in
            c.text(P.exposureMode, .exposureMode)
        },
        OSDCellSpec(id: "shutter", label: "Shutter", codes: [P.shutterMode, P.shutter, P.shutterAngle]) { c in
            c.value(P.shutterMode) == 2 ? c.text(P.shutterAngle, .angle) : c.text(P.shutter, .shutter)
        },
        OSDCellSpec(id: "iris", label: "Iris", codes: [P.fNumber]) { c in c.text(P.fNumber, .fNumber) },
        OSDCellSpec(id: "iso", label: "ISO", codes: [P.iso, P.exposureIndex, P.gainBaseISO, P.baseISOSwitchEI, P.ev]) { c in
            if isCineEI(c) {
                if let ei = c.value(P.exposureIndex), ei > 0 { return "\(ei)" }
                return c.value(P.gainBaseISO) == 1 ? "EI H" : "EI L"
            }
            guard let v = c.value(P.iso) else { return nil }
            let n = v & 0x00FF_FFFF
            return n == 0x00FF_FFFF ? "AUTO" : "\(n)"
        },
        OSDCellSpec(id: "wb", label: "WB", codes: [P.whiteBalance, P.colorTemp, P.tint]) { c in
            c.kelvinValue.map { "\($0)K" }
        },
    ]

    static let bottom: [OSDCellSpec] = [
        OSDCellSpec(id: "look", label: "Görüntü", codes: [P.pictureProfile, P.creativeLook, P.gammaAssist]) { c in
            if let pp = c.value(P.pictureProfile), pp != 0 { return pp >= 0x41 ? "LUT\(pp - 0x40)" : "PP\(pp)" }
            return c.text(P.creativeLook, .look)
        },
        OSDCellSpec(id: "fps", label: "FPS", codes: [P.frameRate, P.sqMode, P.sqFrameRate]) { c in c.text(P.frameRate) },
        OSDCellSpec(id: "codec", label: "Codec", codes: [P.fileFormat, P.recordSetting, P.proxy]) { c in
            c.text(P.fileFormat).map { $0.replacingOccurrences(of: "XAVC ", with: "") }
        },
        OSDCellSpec(id: "card", label: "Kart A", codes: []) { c in
            let s = c.slots[0]
            guard s.present else { return "—" }
            if let sec = s.remainingSeconds { return "\(sec / 60)m" }
            if let cap = s.capacityGB, let used = s.usedFraction { return "\(Int((1 - used) * Double(cap) / 1.3))m" }
            return nil
        },
        OSDCellSpec(id: "bat", label: "Pil", codes: []) { c in
            c.text(P.battery, .percent)
        },
    ]
}

struct OSDStrip: View {
    @ObservedObject var camera: CameraSource
    let cells: [OSDCellSpec]
    let onTap: (OSDCellSpec) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.element.id) { i, cell in
                if i > 0 { Rectangle().fill(Theme.line).frame(width: 1) }
                let v = cell.value(camera)
                let tappable = !cell.codes.filter({ camera.props[$0] != nil }).isEmpty
                Button { onTap(cell) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        OSDLabel(text: cell.id == "iso" && OSDLayout.isCineEI(camera) ? "EI" : cell.label)
                        Text(v ?? "—")
                            .font(Theme.value(17))
                            .foregroundStyle(lowBattery(cell) ? Theme.red : Theme.ink)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!tappable)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .panelStyle(radius: 4)
    }

    private func lowBattery(_ c: OSDCellSpec) -> Bool {
        c.id == "bat" && (0..<15).contains(camera.props[P.battery]?.signed ?? 100)
    }
}

/// Tek bir OSD hücresinin ayarları: alttan açılan kısa panel
struct ValuePickerSheet: View {
    @ObservedObject var camera: CameraSource
    let cell: OSDCellSpec
    let openMenu: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                OSDLabel(text: cell.label)
                Text(cell.value(camera) ?? "—").font(Theme.value(28)).foregroundStyle(Theme.amber)
                Spacer()
                Button("Tüm ayarlar") { dismiss(); openMenu() }
                    .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.mute)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(defs, id: \.code) { d in
                        if let state = camera.props[d.code] {
                            SettingRow(def: d, state: state, enabled: state.isEditable && camera.state == .connected) { v in
                                Task { await camera.setValue(d.code, v) }
                            }
                            .padding(.vertical, 8)
                            Divider().overlay(Theme.line)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Theme.panel.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .presentationDetents([.height(320), .medium])
        .presentationBackground(Theme.panel)
        .preferredColorScheme(.dark)
    }

    private var defs: [SettingDef] {
        cell.codes.compactMap { code in SettingsCatalog.allDefs.first { $0.code == code } }
    }
}
