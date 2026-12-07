import SwiftUI

// MARK: - Bir ayarın kameradaki durumu

/// Kameranın bir ayar için bildirdiği her şey (SDIO_GetAllExtDevicePropInfo'dan).
struct PropState: Equatable {
    var value: UInt64
    var type: UInt16 = 0x0004
    /// Kameranın şu an kabul ettiği değerler (liste biçimli ayarlarda)
    var options: [UInt64] = []
    /// Aralık biçimli ayarlarda min / max / adım
    var range: ClosedRange<Int64>? = nil
    var step: Int64 = 1
    var settable = true
    var enabled = true

    var isEditable: Bool { settable && enabled }

    /// Tipe göre işaretli değer (INT8/16/32)
    var signed: Int64 {
        switch type {
        case 0x0001: return Int64(Int8(truncatingIfNeeded: value))
        case 0x0003: return Int64(Int16(truncatingIfNeeded: value))
        case 0x0005: return Int64(Int32(truncatingIfNeeded: value))
        default: return Int64(bitPattern: value)
        }
    }
}

// MARK: - Ayar tanımı

enum SettingKind: Equatable {
    case stepper              // −  değer  +
    case chips                // seçenek düğmeleri
    case toggle(on: UInt64, off: UInt64)
    case slider               // aralık
    case info                 // yalnızca gösterim
}

enum SettingFormat {
    case label, shutter, fNumber, iso, ev, kelvin, signed, tint, number, seconds, percent, pictureProfile, look, exposureMode, focusMode
    case angle, ei, percent100
}

struct SettingDef: Identifiable {
    let code: UInt16
    let title: String
    let kind: SettingKind
    var format: SettingFormat = .label
    var subtitle: String? = nil
    /// Demo kamerada kullanılacak değerler ve varsayılan
    var demoOptions: [UInt64] = []
    var demoRange: ClosedRange<Int64>? = nil
    var demoStep: Int64 = 1
    var demoDefault: UInt64 = 0
    var id: UInt16 { code }
}

struct SettingGroup: Identifiable {
    let title: String
    let items: [SettingItem]
    var id: String { title + "\(items.count)" }
}

enum SettingItem: Identifiable {
    case setting(SettingDef)
    case autoFocusButton
    case meter(UInt16)       // canlı ses seviyesi (ilgili kanal seviyesi kodu)
    case info(String, @MainActor (CameraSource) -> String)

    var id: String {
        switch self {
        case .setting(let d): return "s\(d.code)"
        case .autoFocusButton: return "af"
        case .meter(let c): return "m\(c)"
        case .info(let t, _): return "i" + t
        }
    }
}

enum ControlTab: String, CaseIterable, Identifiable {
    case exposure, focus, whiteBalance, color, recording, audio, monitor, card, system
    var id: String { rawValue }
    var title: String {
        switch self {
        case .exposure: return "Pozlama"
        case .focus: return "Netlik"
        case .whiteBalance: return "Beyaz dengesi"
        case .color: return "Renk"
        case .recording: return "Kayıt"
        case .audio: return "Ses"
        case .monitor: return "Monitör"
        case .card: return "Kart"
        case .system: return "Sistem"
        }
    }
    var icon: String {
        switch self {
        case .exposure: return "camera.aperture"
        case .focus: return "scope"
        case .whiteBalance: return "thermometer.sun"
        case .color: return "paintpalette"
        case .recording: return "record.circle"
        case .audio: return "waveform"
        case .monitor: return "rectangle.on.rectangle"
        case .card: return "sdcard"
        case .system: return "gearshape"
        }
    }
    var tint: Color {
        switch self {
        case .exposure: return Theme.amber
        case .focus: return Theme.green
        case .whiteBalance: return Theme.blue
        case .color: return Theme.pink
        case .recording: return Theme.red
        case .audio: return Theme.teal
        case .monitor: return Theme.violet
        case .card: return Theme.orange
        case .system: return Theme.label
        }
    }
}

// MARK: - Kod sabitleri (Camera Control PTP 3)

enum P {
    static let movieShootingMode: UInt16 = 0xE000
    static let exposureMode: UInt16 = 0x500E
    static let shutter: UInt16 = 0xD20D
    static let fNumber: UInt16 = 0x5007
    static let iso: UInt16 = 0xD21E
    static let gainBaseISO: UInt16 = 0xD020
    static let ev: UInt16 = 0x5010
    static let isoAutoMin: UInt16 = 0xD1B6
    static let isoAutoMax: UInt16 = 0xD1B7
    static let metering: UInt16 = 0x500B
    static let focusMode: UInt16 = 0x500A
    static let focusArea: UInt16 = 0xD22C
    static let touchOperation: UInt16 = 0xD047
    static let subjectRecognitionAF: UInt16 = 0xD060
    static let eyeSelect: UInt16 = 0xD159
    static let afTransitionSpeed: UInt16 = 0xD061
    static let afSubjectShift: UInt16 = 0xD062
    static let breathing: UInt16 = 0xD1A5
    static let whiteBalance: UInt16 = 0x5005
    static let colorTemp: UInt16 = 0xD20F
    static let tint: UInt16 = 0xD00D
    static let pictureProfile: UInt16 = 0xD23F
    static let ppGamma: UInt16 = 0xD0E1
    static let ppColorMode: UInt16 = 0xD0E9
    static let ppSaturation: UInt16 = 0xD0EA
    static let ppBlackLevel: UInt16 = 0xD0E0
    static let gammaAssist: UInt16 = 0xD1FE
    static let creativeLook: UInt16 = 0xD0FA
    static let lookContrast: UInt16 = 0xD0FB
    static let lookSaturation: UInt16 = 0xD0FF
    static let lookSharpness: UInt16 = 0xD100
    static let fileFormat: UInt16 = 0xD241
    static let frameRate: UInt16 = 0xD286
    static let recordSetting: UInt16 = 0xD242
    static let proxy: UInt16 = 0xD109
    static let sqMode: UInt16 = 0xD051
    static let sqFrameRate: UInt16 = 0xD052
    static let simulRec: UInt16 = 0xD050
    static let tcRun: UInt16 = 0xD0D6
    static let audioRecording: UInt16 = 0xD0D2
    static let ch1Input: UInt16 = 0xE051
    static let ch2Input: UInt16 = 0xE052
    static let ch1LevelControl: UInt16 = 0xE048
    static let ch2LevelControl: UInt16 = 0xE049
    static let ch1Level: UInt16 = 0xE04C
    static let ch2Level: UInt16 = 0xE04D
    static let windNoise: UInt16 = 0xD171
    static let steadyShot: UInt16 = 0xD0DA
    static let zebra: UInt16 = 0xE11D
    static let zebraLevel: UInt16 = 0xE11E
    static let peaking: UInt16 = 0xE11A
    static let peakingLevel: UInt16 = 0xE11B
    static let peakingColor: UInt16 = 0xE11C
    static let centerMarker: UInt16 = 0xE124
    static let aspectMarker: UInt16 = 0xE125
    static let safetyZone: UInt16 = 0xE126
    static let redTally: UInt16 = 0xE0D2
    static let battery: UInt16 = 0xD218
    static let recState: UInt16 = 0xD21D
    static let slot1Status: UInt16 = 0xD248
    static let slot2Status: UInt16 = 0xD256
    static let slot1Remaining: UInt16 = 0xD24A
    static let slot2Remaining: UInt16 = 0xD258
    static let liveViewStatus: UInt16 = 0xD221
    static let positionKey: UInt16 = 0xD25A
    static let formatEnableSlot1: UInt16 = 0xD279
    static let formatEnableSlot2: UInt16 = 0xD27A
    static let formatProgress: UInt16 = 0xD27B
    static let remoteTouchEnable: UInt16 = 0xD284
    // Ek ayarlar
    static let shutterMode: UInt16 = 0xD010
    static let shutterAngle: UInt16 = 0xD00E
    static let exposureIndex: UInt16 = 0xD022
    static let baseISOSwitchEI: UInt16 = 0xD0CB
    static let isoAutoMinShutterMode: UInt16 = 0xD14D
    static let ppBlackGammaRange: UInt16 = 0xD0E2
    static let ppBlackGammaLevel: UInt16 = 0xD0E3
    static let ppKneeMode: UInt16 = 0xD0E4
    static let ppKneePoint: UInt16 = 0xD0E7
    static let ppKneeSlope: UInt16 = 0xD0E8
    static let ppColorDepthR: UInt16 = 0xD0EC
    static let ppColorDepthG: UInt16 = 0xD0ED
    static let ppColorDepthB: UInt16 = 0xD0EE
    static let ppColorDepthC: UInt16 = 0xD0EF
    static let ppColorDepthM: UInt16 = 0xD0F0
    static let ppColorDepthY: UInt16 = 0xD0F1
    static let ppDetail: UInt16 = 0xD0F2
    static let tcFormat: UInt16 = 0xD0D5
    static let tcMake: UInt16 = 0xD0D7
    static let audioLevelDisplay: UInt16 = 0xD172
    static let faceEyeFrame: UInt16 = 0xD1B8
    static let subjectRecognitionInAF: UInt16 = 0xD157
    static let framingStabilizer: UInt16 = 0xD1A9
    static let recToggleEnable: UInt16 = 0xE061
}

// MARK: - Katalog

enum SettingsCatalog {

    private static func frac(_ d: UInt64) -> UInt64 { (1 << 16) | d }
    private static let onOff = SettingKind.toggle(on: 2, off: 1)
    private static func labels(_ code: UInt16, where f: (String) -> Bool = { _ in true }) -> [UInt64] {
        (SonyLabels.table[code] ?? [:]).filter { f($0.value) }.keys.sorted()
    }

    static let shutterDemo: [UInt64] = [24, 25, 30, 40, 48, 50, 60, 80, 100, 125, 250, 500, 1000, 2000].map(frac)
    static let fDemo: [UInt64] = [140, 180, 200, 220, 250, 280, 320, 350, 400, 450, 560, 630, 800, 1100, 1600]
    static let isoDemo: [UInt64] = [100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 25600, 51200, 102400]
    static let evDemo: [UInt64] = (-9...9).map { UInt64(bitPattern: Int64(Int16(($0 * 1000) / 3))) & 0xFFFF }

    static let fpsDemo: [UInt64] = labels(P.frameRate) { ["24p", "25p", "30p", "50p", "60p", "100p", "120p"].contains($0) }

    static func groups(for tab: ControlTab) -> [SettingGroup] {
        switch tab {
        case .exposure: return [
            SettingGroup(title: "Çekim modu", items: [
                .setting(.init(code: P.movieShootingMode, title: "Mod", kind: .chips, subtitle: "Cine EI modları Log (S-Log3) çeker", demoOptions: [0x401, 0x101, 0x201, 0x501, 0x301, 0x302], demoDefault: 0x401)),
                .setting(.init(code: P.exposureMode, title: "Pozlama modu", kind: .chips, format: .exposureMode, demoOptions: [0x78054, 0x78050, 0x78051, 0x78052, 0x78053], demoDefault: 0x78053)),
            ]),
            SettingGroup(title: "Pozlama", items: [
                .setting(.init(code: P.shutterMode, title: "Shutter modu", kind: .chips, demoOptions: [1, 2], demoDefault: 1)),
                .setting(.init(code: P.shutter, title: "Enstantane", kind: .stepper, format: .shutter, demoOptions: shutterDemo, demoDefault: frac(50))),
                .setting(.init(code: P.shutterAngle, title: "Shutter açısı", kind: .stepper, format: .angle, demoOptions: [45_000, 90_000, 144_000, 172_800, 180_000, 216_000, 270_000, 360_000], demoDefault: 180_000)),
                .setting(.init(code: P.fNumber, title: "Diyafram", kind: .stepper, format: .fNumber, demoOptions: fDemo, demoDefault: 280)),
                .setting(.init(code: P.iso, title: "ISO", kind: .stepper, format: .iso, demoOptions: isoDemo, demoDefault: 800)),
                .setting(.init(code: P.gainBaseISO, title: "Base ISO", kind: .chips, demoOptions: [2, 1], demoDefault: 2)),
                .setting(.init(code: P.exposureIndex, title: "Exposure Index (Cine EI)", kind: .stepper, format: .ei, demoOptions: [200, 400, 640, 800, 1000, 1600, 2500, 3200, 5000, 12800], demoDefault: 800)),
                .setting(.init(code: P.baseISOSwitchEI, title: "Base ISO geçiş EI", kind: .stepper, format: .ei, demoOptions: [1600, 2500, 3200, 5000], demoDefault: 2500)),
                .setting(.init(code: P.ev, title: "Pozlama telafisi", kind: .stepper, format: .ev, demoOptions: evDemo, demoDefault: 0)),
            ]),
            SettingGroup(title: "ISO Auto ve ölçüm", items: [
                .setting(.init(code: P.isoAutoMin, title: "ISO Auto alt sınır", kind: .stepper, format: .iso, demoOptions: isoDemo, demoDefault: 100)),
                .setting(.init(code: P.isoAutoMax, title: "ISO Auto üst sınır", kind: .stepper, format: .iso, demoOptions: isoDemo, demoDefault: 12800)),
                .setting(.init(code: P.metering, title: "Ölçüm modu", kind: .chips, demoOptions: [0x8001, 2, 4, 1, 0x8011], demoDefault: 0x8001)),
                .setting(.init(code: P.isoAutoMinShutterMode, title: "ISO Auto min. shutter", kind: .chips, demoOptions: [1, 2], demoDefault: 1)),
            ]),
        ]
        case .focus: return [
            SettingGroup(title: "", items: [
                .autoFocusButton,
                .setting(.init(code: P.focusMode, title: "Netleme modu", kind: .chips, format: .focusMode, demoOptions: [2, 0x8004, 0x8006, 1], demoDefault: 0x8004)),
                .setting(.init(code: P.focusArea, title: "Netleme alanı", kind: .chips, demoOptions: [1, 2, 3, 0x105, 0x104, 0x201], demoDefault: 1)),
                .setting(.init(code: P.touchOperation, title: "Dokunmatik işlem", kind: .chips, demoOptions: [1, 2], demoDefault: 2)),
            ]),
            SettingGroup(title: "Özne tanıma", items: [
                .setting(.init(code: P.subjectRecognitionAF, title: "Özne tanıma AF", kind: .chips, demoOptions: [1, 2, 3], demoDefault: 3)),
                .setting(.init(code: P.eyeSelect, title: "Sağ/sol göz", kind: .chips, demoOptions: [1, 2, 3], demoDefault: 1)),
                .setting(.init(code: P.subjectRecognitionInAF, title: "AF'de özne tanıma", kind: onOff, demoDefault: 2)),
                .setting(.init(code: P.faceEyeFrame, title: "Yüz/göz çerçevesi göster", kind: onOff, demoDefault: 2)),
            ]),
            SettingGroup(title: "AF hassasiyeti", items: [
                .setting(.init(code: P.afTransitionSpeed, title: "AF geçiş hızı", kind: .slider, format: .number, demoRange: 1...7, demoDefault: 5)),
                .setting(.init(code: P.afSubjectShift, title: "Özne geçiş hassasiyeti", kind: .slider, format: .number, demoRange: 1...5, demoDefault: 3)),
                .setting(.init(code: P.breathing, title: "Nefes alma telafisi", kind: onOff, subtitle: "Netleme değişirken görüş açısı sabit kalır", demoDefault: 2)),
            ]),
        ]
        case .whiteBalance: return [
            SettingGroup(title: "", items: [
                .setting(.init(code: P.whiteBalance, title: "Ön ayar", kind: .chips, demoOptions: [2, 4, 0x8011, 0x8010, 6, 0x8002, 0x8012, 0x8020], demoDefault: 2)),
                .setting(.init(code: P.colorTemp, title: "Renk sıcaklığı", kind: .slider, format: .kelvin, demoRange: 2500...9900, demoStep: 100, demoDefault: 5600)),
                .setting(.init(code: P.tint, title: "Ton (yeşil / macenta)", kind: .slider, format: .tint, demoRange: -99...99, demoDefault: 0)),
            ]),
        ]
        case .color: return [
            SettingGroup(title: "Picture Profile", items: [
                .setting(.init(code: P.pictureProfile, title: "Profil", kind: .chips, format: .pictureProfile, demoOptions: (0...11).map { UInt64($0) }, demoDefault: 0)),
                .setting(.init(code: P.ppGamma, title: "Gama", kind: .chips, demoOptions: labels(P.ppGamma), demoDefault: 1)),
                .setting(.init(code: P.ppColorMode, title: "Renk modu", kind: .chips, demoOptions: labels(P.ppColorMode), demoDefault: 1)),
                .setting(.init(code: P.ppSaturation, title: "Doygunluk", kind: .slider, format: .signed, demoRange: -32...32, demoDefault: 0)),
                .setting(.init(code: P.ppBlackLevel, title: "Siyah seviyesi", kind: .slider, format: .signed, demoRange: -15...15, demoDefault: 0)),
                .setting(.init(code: P.ppBlackGammaRange, title: "Black gamma aralığı", kind: .chips, demoOptions: [1, 2, 3], demoDefault: 2)),
                .setting(.init(code: P.ppBlackGammaLevel, title: "Black gamma seviyesi", kind: .slider, format: .signed, demoRange: -7...7, demoDefault: 0)),
                .setting(.init(code: P.ppKneeMode, title: "Knee", kind: .chips, demoOptions: [1, 2], demoDefault: 1)),
                .setting(.init(code: P.ppKneePoint, title: "Knee noktası", kind: .stepper, format: .percent100, demoOptions: [7500, 8000, 8500, 9000, 9500, 9750, 10000, 10500], demoDefault: 9500)),
                .setting(.init(code: P.ppKneeSlope, title: "Knee eğimi", kind: .slider, format: .signed, demoRange: -5...5, demoDefault: 0)),
                .setting(.init(code: P.ppDetail, title: "Detay (keskinlik)", kind: .slider, format: .signed, demoRange: -7...7, demoDefault: 0)),
                .setting(.init(code: P.gammaAssist, title: "Gama görüntü yardımı", kind: onOff, subtitle: "Log görüntüyü monitörde normal gösterir", demoDefault: 1)),
            ]),
            SettingGroup(title: "Renk derinliği", items: [
                .setting(.init(code: P.ppColorDepthR, title: "Kırmızı", kind: .slider, format: .signed, demoRange: -7...7, demoDefault: 0)),
                .setting(.init(code: P.ppColorDepthG, title: "Yeşil", kind: .slider, format: .signed, demoRange: -7...7, demoDefault: 0)),
                .setting(.init(code: P.ppColorDepthB, title: "Mavi", kind: .slider, format: .signed, demoRange: -7...7, demoDefault: 0)),
                .setting(.init(code: P.ppColorDepthC, title: "Camgöbeği", kind: .slider, format: .signed, demoRange: -7...7, demoDefault: 0)),
                .setting(.init(code: P.ppColorDepthM, title: "Macenta", kind: .slider, format: .signed, demoRange: -7...7, demoDefault: 0)),
                .setting(.init(code: P.ppColorDepthY, title: "Sarı", kind: .slider, format: .signed, demoRange: -7...7, demoDefault: 0)),
            ]),
            SettingGroup(title: "Creative Look", items: [
                .setting(.init(code: P.creativeLook, title: "Stil", kind: .chips, format: .look, demoOptions: (1...12).map { UInt64($0) }, demoDefault: 1)),
                .setting(.init(code: P.lookContrast, title: "Kontrast", kind: .slider, format: .signed, demoRange: -9...9, demoDefault: 0)),
                .setting(.init(code: P.lookSaturation, title: "Doygunluk", kind: .slider, format: .signed, demoRange: -9...9, demoDefault: 0)),
                .setting(.init(code: P.lookSharpness, title: "Keskinlik", kind: .slider, format: .signed, demoRange: 0...9, demoDefault: 3)),
            ]),
        ]
        case .recording: return [
            SettingGroup(title: "Dosya", items: [
                .setting(.init(code: P.fileFormat, title: "Dosya biçimi", kind: .chips, demoOptions: labels(P.fileFormat) { $0.contains("XAVC") }, demoDefault: labels(P.fileFormat) { $0.contains("XAVC") }.first ?? 0)),
                .setting(.init(code: P.frameRate, title: "Kare hızı", kind: .chips, demoOptions: fpsDemo, demoDefault: fpsDemo.first ?? 0)),
                .setting(.init(code: P.recordSetting, title: "Kayıt ayarı", kind: .stepper, demoOptions: labels(P.recordSetting) { $0.contains("XAVC") }, demoDefault: labels(P.recordSetting) { $0.contains("XAVC") }.first ?? 0)),
                .setting(.init(code: P.proxy, title: "Proxy kayıt", kind: .chips, demoOptions: [1, 2, 3], demoDefault: 1)),
            ]),
            SettingGroup(title: "Ağır / hızlı çekim", items: [
                .setting(.init(code: P.sqMode, title: "S&Q Motion", kind: onOff, demoDefault: 1)),
                .setting(.init(code: P.sqFrameRate, title: "S&Q kare hızı", kind: .stepper, format: .number, demoOptions: [1, 2, 4, 8, 15, 30, 60, 120, 240], demoDefault: 120)),
            ]),
            SettingGroup(title: "Kart ve zaman kodu", items: [
                .setting(.init(code: P.simulRec, title: "İki karta eş zamanlı kayıt", kind: onOff, demoDefault: 1)),
                .setting(.init(code: P.tcRun, title: "Zaman kodu çalışması", kind: .chips, demoOptions: [1, 2], demoDefault: 1)),
                .setting(.init(code: P.tcFormat, title: "Zaman kodu biçimi", kind: .chips, demoOptions: [1, 2], demoDefault: 2)),
                .setting(.init(code: P.tcMake, title: "Zaman kodu oluşturma", kind: .chips, demoOptions: [1, 2], demoDefault: 1)),
            ]),
        ]
        case .audio: return [
            SettingGroup(title: "", items: [
                .setting(.init(code: P.audioRecording, title: "Ses kaydı", kind: .toggle(on: 1, off: 0), demoDefault: 1)),
                .setting(.init(code: P.windNoise, title: "Rüzgâr gürültüsü azaltma", kind: .chips, demoOptions: [1, 2, 3], demoDefault: 3)),
                .setting(.init(code: P.audioLevelDisplay, title: "Kamerada ses seviyesi göster", kind: onOff, demoDefault: 2)),
            ]),
            SettingGroup(title: "CH1", items: [
                .setting(.init(code: P.ch1Input, title: "Giriş", kind: .chips, demoOptions: [4, 2, 3], demoDefault: 4)),
                .setting(.init(code: P.ch1LevelControl, title: "Seviye kontrolü", kind: .chips, demoOptions: [1, 2], demoDefault: 2)),
                .setting(.init(code: P.ch1Level, title: "Kayıt seviyesi", kind: .slider, format: .number, demoRange: 0...31, demoDefault: 22)),
                .meter(P.ch1Level),
            ]),
            SettingGroup(title: "CH2", items: [
                .setting(.init(code: P.ch2Input, title: "Giriş", kind: .chips, demoOptions: [4, 2, 3], demoDefault: 4)),
                .setting(.init(code: P.ch2LevelControl, title: "Seviye kontrolü", kind: .chips, demoOptions: [1, 2], demoDefault: 2)),
                .setting(.init(code: P.ch2Level, title: "Kayıt seviyesi", kind: .slider, format: .number, demoRange: 0...31, demoDefault: 22)),
                .meter(P.ch2Level),
            ]),
        ]
        case .monitor: return [
            SettingGroup(title: "Sabitleme", items: [
                .setting(.init(code: P.steadyShot, title: "SteadyShot", kind: .chips, demoOptions: [3, 2, 1], demoDefault: 3)),
                .setting(.init(code: P.framingStabilizer, title: "Kadraj sabitleyici", kind: .chips, demoOptions: [1, 2, 3], demoDefault: 1)),
            ]),
            SettingGroup(title: "Pozlama yardımı", items: [
                .setting(.init(code: P.zebra, title: "Zebra", kind: onOff, demoDefault: 1)),
                .setting(.init(code: P.zebraLevel, title: "Zebra seviyesi", kind: .chips, demoOptions: labels(P.zebraLevel), demoDefault: 95)),
                .setting(.init(code: P.peaking, title: "Kontur (peaking)", kind: onOff, demoDefault: 1)),
                .setting(.init(code: P.peakingLevel, title: "Kontur seviyesi", kind: .chips, demoOptions: [1, 2, 3], demoDefault: 2)),
                .setting(.init(code: P.peakingColor, title: "Kontur rengi", kind: .chips, demoOptions: [1, 4, 3, 2], demoDefault: 4)),
            ]),
            SettingGroup(title: "İşaretler", items: [
                .setting(.init(code: P.centerMarker, title: "Merkez işareti", kind: onOff, demoDefault: 1)),
                .setting(.init(code: P.aspectMarker, title: "Oran işareti", kind: .chips, demoOptions: labels(P.aspectMarker), demoDefault: 1)),
            ]),
        ]
        case .card: return []
        case .system: return [
            SettingGroup(title: "Durum", items: [
                .info("Model") { $0.modelName },
                .info("IP adresi") { $0.addressLabel },
                .setting(.init(code: P.battery, title: "Pil", kind: .info, format: .percent, demoDefault: 82)),
                .setting(.init(code: P.recState, title: "Kayıt durumu", kind: .info, demoDefault: 0)),
            ]),
            SettingGroup(title: "Donanım", items: [
                .setting(.init(code: P.redTally, title: "Kırmızı tally lambası", kind: onOff, demoDefault: 2)),
            ]),
        ]
        }
    }

    /// Tüm sekmelerdeki ayar tanımları
    static let allDefs: [SettingDef] = ControlTab.allCases.flatMap { groups(for: $0) }.flatMap { $0.items }.compactMap { item -> SettingDef? in
        if case .setting(let d) = item { return d } else { return nil }
    }
}

// MARK: - Değerleri metne çevirme

enum SettingText {
    /// Sık geçen Sony etiketlerinin Türkçesi
    private static let tr: [String: String] = [
        "Off": "Kapalı", "OFF": "Kapalı", "On": "Açık", "ON": "Açık", "Auto": "Otomatik", "AUTO": "Otomatik",
        "Low": "Düşük", "Mid": "Orta", "High": "Yüksek", "High level": "Yüksek", "Low level": "Düşük",
        "Manual": "Manuel", "Standard": "Standart", "Active": "Aktif", "Hybrid": "Hibrit",
        "Right Eye": "Sağ göz", "Left Eye": "Sol göz", "Wide": "Geniş", "Zone": "Bölge", "Center": "Merkez",
        "Internal MIC": "Dahili mikrofon", "White": "Beyaz", "Blue": "Mavi", "Yellow": "Sarı", "Red": "Kırmızı",
        "Average": "Ortalama", "Center-weighted-average": "Merkez ağırlıklı", "Only AF": "Yalnızca AF", "Priority AF": "Öncelikli AF",
        "AWB": "AWB", "Daylight": "Gün ışığı", "Shade": "Gölge", "Cloudy": "Bulutlu", "Tungsten (Incandescent)": "Tungsten",
        "C.Temp.": "Kelvin", "Custom 1": "Özel 1", "Fluor.: Cool White (0)": "Floresan",
        "Not Recording": "Kayıt yok", "Recording": "Kaydediyor", "Recording Failed": "Kayıt hatası", "Waiting Record": "Kayıt bekleniyor",
        "FlexibleISO": "Flexible ISO", "CineEI": "Cine EI", "CineEI Quick": "Cine EI Quick", "Invalid": "Kapalı",
        "Custom": "Normal", "SDR": "SDR", "HDR": "HDR (HLG)",
        "Speed": "Hız", "Angle": "Açı", "Middle": "Orta", "Narrow": "Dar", "Preset": "Ön ayar", "Regenerate": "Yeniden üret",
        "ON:Manual": "Açık: Manuel", "ON:Center": "Açık: Merkez",
        "Expand Flexible Spot": "Genişletilmiş spot", "Flexible Spot": "Esnek spot", "Lock on AF Wide": "Takip: geniş",
    ]

    static func text(_ code: UInt16, _ state: PropState, format: SettingFormat) -> String {
        let v = state.value
        switch format {
        case .shutter:
            if v == 0 { return "BULB" }
            if v == 0xFFFF_FFFF { return "--" }
            let num = (v >> 16) & 0xFFFF, den = v & 0xFFFF
            if num == 1 { return "1/\(den)" }
            return den == 0 ? "--" : String(format: "%.1f\"", Double(num) / Double(den))
        case .fNumber:
            if v == 0xFFFD { return "Kapalı" }
            if v >= 0xFFFE { return "--" }
            let f = Double(v) / 100
            return "F" + (f.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(f)) : String(format: "%.1f", f))
        case .iso:
            let n = v & 0x00FF_FFFF
            return n == 0x00FF_FFFF ? "ISO AUTO" : "ISO \(n)"
        case .ev:
            let e = Double(Int16(truncatingIfNeeded: v)) / 1000
            return (e > 0 ? "+" : e < 0 ? "−" : "±") + String(format: "%.1f EV", abs(e))
        case .kelvin: return "\(v) K"
        case .signed:
            let s = state.signed
            return s > 0 ? "+\(s)" : "\(s)"
        case .tint:
            let s = state.signed
            return s == 0 ? "0" : (s < 0 ? "G\(-s)" : "M\(s)")
        case .number: return "\(state.signed)"
        case .seconds: return "\(v / 60) dk"
        case .percent:
            let s = state.signed
            return s < 0 ? "--" : "%\(s)"
        case .pictureProfile:
            if v == 0 { return "Kapalı" }
            if v >= 0x41 { return "PP LUT \(v - 0x40)" }
            return ["PP1", "PP2", "PP3", "PP4", "PP5", "PP6", "PP7 S-Log3", "PP8 S-Log3", "PP9 S-Log3", "PP10 HLG", "PP11 S-Cinetone"][max(0, min(10, Int(v) - 1))]
        case .look:
            let l = SonyLabels.table[code]?[v] ?? "#\(v)"
            return l.components(separatedBy: "(").first ?? l
        case .exposureMode:
            switch v {
            case 0x78050, 0x10002: return "P"
            case 0x78051, 0x20003: return "A"
            case 0x78052, 0x30004: return "S"
            case 0x78053, 0x1: return "M"
            case 0x78054, 0x48000: return "AUTO"
            case 0x48001: return "AUTO+"
            case 0x98059: return "S&Q P"
            case 0x9805A: return "S&Q A"
            case 0x9805B: return "S&Q S"
            case 0x9805C: return "S&Q M"
            case 0x9805D: return "S&Q AUTO"
            case 0x78090: return "F"
            default: return label(code, v)
            }
        case .focusMode:
            switch v {
            case 1: return "MF"
            case 2: return "AF-S"
            case 0x8004: return "AF-C"
            case 0x8005: return "AF-A"
            case 0x8006: return "DMF"
            default: return label(code, v)
            }
        case .angle: return v == 0 ? "--" : String(format: "%g°", Double(v) / 1000)
        case .ei: return "\(v) EI"
        case .percent100: return v == 0 ? "--" : String(format: "%%%.1f", Double(v) / 100)
        case .label: return label(code, v)
        }
    }

    static func label(_ code: UInt16, _ v: UInt64) -> String {
        guard let l = SonyLabels.table[code]?[v] else { return "\(v)" }
        return tr[l] ?? l
    }
}
