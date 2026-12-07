<p align="center">
  <img src="docs/logo.png" width="96" alt="RejiCam logosu">
</p>

<h1 align="center">RejiCam</h1>

<p align="center">
  <b>Bağımsız sinemacılar için iPhone'dan çoklu Sony kamera rejisi.</b><br>
  4 kameraya kadar canlı görüntü, uzaktan kayıt, scope'lar ve kameradaki tüm ayarlar — kablosuz, ek donanım yok, ücretsiz.
</p>

<p align="center">
  <img src="docs/screenshots/monitor.png" width="24%" alt="Ana monitör">
  <img src="docs/screenshots/multiview-rec.png" width="24%" alt="Çoklu görünüm ve kayıt">
  <img src="docs/screenshots/falsecolor.png" width="24%" alt="False color">
  <img src="docs/screenshots/color.png" width="24%" alt="Renk ayarları">
</p>

## Neler yapıyor

- **4 kameraya kadar** — FX3, FX30 ve uzaktan çekim destekleyen diğer Sony kameralar aynı iPhone'a Wi-Fi ile bağlanır.
- **Otomatik bulma** — Kamera telefonun erişim noktasına bağlandığında uygulama onu kendisi bulur. IP yazmak yok.
- **Çoklu görünüm** — Tüm kameralar yan yana, aynı anda. Dokun, sahneye al.
- **Uzaktan kayıt** — Her kamerayı ayrı ayrı ya da **Tümü REC** ile hepsini birden başlat/durdur.
- **Galeriye kayıt (MP4)** — İstediğin kameranın görüntüsünü telefona kaydet: A kamerasını, B kamerasını ayrı ayrı. Kayıt bitince doğrudan Fotoğraflar'a düşer.
- **Uygulama ekranı kaydı** — Tüm reji ekranını, iOS ekran kaydını açmadan uygulamanın içinden MP4 olarak galeriye kaydet.
- **Kamera ekle / kaldır** — Kameraya basılı tut ya da + menüsündeki listeden kaldır.
- **Scope'lar** — Waveform, RGB parade, vektörskop ve histogram; iki pane yan yana, DaVinci tarzı.
- **False color & clipping** — Patlayan ve ezilen bölgeleri görüntünün üstünde gör.
- **Görüntü kalitesi yüzdeleri** — Patlama %, ezilme %, gürültü % (Temiz / Hafif kirli / Kirli) ve ortalama IRE; ışık az mı, denoise gerekecek mi, anında öneri.
- **Kameradaki tüm ayarlar** — Pozlama (shutter açısı, Cine EI, ISO), netlik (dokunarak netleme, AF), beyaz denge (Kelvin + ton), Picture Profile (gama, renk modu, knee, black gamma, detail, renk derinliği), kayıt formatı, ses, timecode, monitör yardımcıları, SD kart formatlama.
- **Kamera OSD dili** — Saf siyah, kalın ve dar rakamlar, işlevsel renkler: kırmızı = sahne/kayıt, sarı = seçili, yeşil = sinyal.
- **Demo kamera** — Kamerasız da tüm arayüzü deneyebilirsin.

<p align="center">
  <img src="docs/screenshots/whitebalance.png" width="30%" alt="Beyaz denge">
  <img src="docs/screenshots/settings.png" width="30%" alt="Pozlama ayarları">
</p>

## Kurulum (geliştirici)

1. `RejiCam.xcodeproj` dosyasını Xcode 16 veya üstüyle aç.
2. *Signing & Capabilities* → *Team* kısmında kendi Apple hesabını seç.
3. iPhone'u bağla, ▶︎ ile çalıştır. İlk açılışta **Yerel Ağ** iznine *İzin Ver* de.

Simülatörde uygulama 4 demo kamerayla açılır.

## Kamerayı bağlama

1. iPhone: *Ayarlar → Kişisel Erişim Noktası* aç, **Uyumluluğu Maksimize Et** açık olsun.
2. Kamera: *Ağ → Wi-Fi* ile iPhone'un erişim noktasına bağlan.
3. Kamera: *Ağ → Ağ Seçenekleri → Erişim Kimlik Doğrulama* → **Kapalı**.
4. Kamera: *Ağ → Uzaktan Çekim İşlevi* → **Açık**. Creators' App bağlıysa ayır.
5. İlk bağlantıda kamerada *Eşleştirme* ekranını aç; RejiCam kamerayı bulup eşleşir.

Teknik notlar: [docs/PROTOCOL.md](docs/PROTOCOL.md)

## Yol haritası

- [x] Seçili kameradan telefona kayıt ve galeriye kaydetme (v1.0)
- [ ] CapCut'a tek dokunuşla aktarma
- [ ] Erişim kimlik doğrulaması açık kameralar (SSH)
- [ ] iPad / Mac düzeni

## Not

RejiCam bağımsız bir projedir; Sony ile bağlantılı değildir. Sony, FX3, FX30 ve Alpha, Sony Group Corporation'ın ticari markalarıdır.
Sony'nin geliştirici belgeleri bu depoda yer almaz.

© 2026 Kerem Dere. Tüm hakları saklıdır.
