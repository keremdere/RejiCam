# RejiCam — Sony kamera bağlantı notları

Bu belge RejiCam ekibinin kendi notlarıdır. Uygulamanın Sony kameralarla nasıl konuştuğunu,
kodu okuyacak biri için kısaca anlatır. Sony'nin resmi belgelerinin kopyası değildir;
ayrıntılı ve güncel tanımlar için Sony'nin geliştirici sitesindeki "Camera Remote Command"
belgelerine bakın (sözleşmeyi kabul edip kendiniz indirmeniz gerekir). Sony belgeleri bu depoda
bulunmaz ve depoya eklenmemelidir.

## Genel akış

1. **Kamerayı bul** — Telefonun bulunduğu ağ (çoğunlukla iPhone kişisel erişim noktası,
   `172.20.10.0/28`) taranır. Her adreste önce TCP 15740 portuna bakılır; açıksa kameranın
   UPnP aygıt tanımı (`dd.xml`, çoğunlukla 64321 portunda) okunup model adı alınır.
   Kod: `Core/NetworkScanner.swift`.
2. **Bağlan** — PTP-IP oturumu açılır: biri komut, biri olay için iki TCP bağlantısı.
   Kamera ilk bağlantıda eşleştirme ister; kullanıcı kamerada eşleştirme ekranını açana kadar
   uygulama birkaç saniyede bir yeniden dener. Kod: `PTPIP/PTPIPClient.swift`.
3. **Sony el sıkışması** — Oturum açıldıktan sonra Sony'ye özel bir bağlantı sırası çalışır
   ve protokol sürümü karşılıklı belirlenir (yeni sürüm olmazsa eskisine düşülür).
   Kod: `Sony/SonyCamera.swift` → `sonyHandshake`.
4. **Ayarları oku** — Uygulama saniyede bir kameranın tüm ayarlarını tek seferde ister.
   Her ayar için kod, veri tipi, değiştirilebilir mi, şu anki değer ve izin verilen
   değerler (liste ya da en az/en çok/adım) gelir. Kod: `SonyCamera.parseProps`.
5. **Canlı görüntü** — Kamera canlı görüntü hazır dediğinde özel bir nesne numarasından
   JPEG kare alınır; karenin başında JPEG'in nerede başladığını ve boyunu söyleyen küçük
   bir başlık vardır.
6. **Kontrol** — İki tür komut vardır: bir ayarın değerini yazmak (ISO, beyaz ayar…)
   ve bir "düğmeye basmak" (kayıt, netleme, dokunarak netleme, kart formatlama).
   Düğme komutları bas → bırak şeklinde iki adımda gönderilir.

## Uygulamadaki karşılıkları

| Konu | Nerede |
|---|---|
| Ayar kodları, gruplar, ekrandaki adlar | `Core/SettingsCatalog.swift` |
| Değer → okunur metin tabloları | `Sony/SonyLabels.swift` |
| Komut kodları, veri tipi boyutları | `Sony/SonyCodes.swift` |
| Kayıt başlat/durdur, netleme, format | `Sony/SonyCamera.swift` |
| Demo kamera (kamerasız deneme) | `Core/DemoCamera.swift` |

## Bilinen sınırlar

- Kamerada "Erişim Doğrulama" (Access Authen.) açıksa bağlantı SSH tüneli ister; bu henüz
  desteklenmiyor. Kurulum ekranı kullanıcıdan bu ayarı kapatmasını ister.
- Kamera aynı anda Creators' App'e bağlıysa RejiCam bağlanamaz.
- Gürültü yüzdesi canlı görüntü JPEG'inden tahmindir; asıl kayıttaki gürültüden farklı olabilir.

## Kamera tarafı kurulum (kullanıcı için)

Ağ → Uzaktan Çekim İşlevi açık · Erişim Doğrulama kapalı · Telefonun erişim noktasına bağlan
(iPhone'da "Uyumluluğu Maksimize Et" açık) · İlk bağlantıda Eşleştirme ekranını aç.
