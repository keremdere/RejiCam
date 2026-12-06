import Foundation

/// Sony "Camera Control PTP 3" işlem ve kontrol kodları (Camera Remote Command 2.02.00).
/// Ayar (property) kodları SettingsCatalog içindeki `P` sabitlerinde.
enum SonyCodes {
    // İşlemler (Operation)
    static let sdioConnect: UInt16                 = 0x9201 // kimlik el sıkışması (Phase 1/2/3)
    static let sdioGetExtDeviceInfo: UInt16        = 0x9202 // protokol sürümü
    static let sdioSetExtDevicePropValue: UInt16   = 0x9205 // ayar yaz
    static let sdioControlDevice: UInt16           = 0x9207 // kontrol gönder
    static let sdioGetAllExtDevicePropInfo: UInt16 = 0x9209 // tüm ayarları oku

    /// Canlı görüntü nesne tanıtıcısı
    static let liveViewHandle: UInt32 = 0xFFFF_C002
    /// Denenecek protokol sürümleri: PTP 3, sonra PTP 2
    static let initiatorVersions: [UInt32] = [0x012C, 0x00C8]

    // Kontroller (SDIO_ControlDevice)
    static let s1Button: UInt16    = 0xD2C1 // yarım basış (AF): 1 = bırak, 2 = bas
    static let mediaFormat: UInt16 = 0xD2E2 // 0x0001/0x0002 tam, 0x0011/0x0012 hızlı format
    static let remoteTouch: UInt16 = 0xD2E4 // UINT32: üst 16 bit X (0–639), alt 16 bit Y (0–479)

    static let buttonUp: UInt16 = 0x0001
    static let buttonDown: UInt16 = 0x0002

    static func formatValue(slot: Int, quick: Bool) -> UInt16 {
        UInt16((quick ? 0x10 : 0x00) + (slot == 2 ? 2 : 1))
    }
}

/// PTP veri tipleri → bayt boyutu (Sony örnek kodundaki gibi; 128 bit tipler 8 bayt okunur)
enum PTPDataType {
    static func size(of type: UInt16) -> Int? {
        switch type {
        case 0x0001, 0x0002: return 1
        case 0x0003, 0x0004: return 2
        case 0x0005, 0x0006: return 4
        case 0x0007, 0x0008, 0x0009, 0x000A: return 8
        default: return nil
        }
    }
}
