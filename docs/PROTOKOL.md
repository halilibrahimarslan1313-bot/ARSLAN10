# ESP32 <-> Mobil Uygulama Haberleşme Protokolü

ESP32 Access Point (AP) modunda WebSocket sunucusu başlatır (`ws://192.168.4.1:81`).

## 1. Termal & Telemetri Paketi (ESP32 -> Telefon) [3088 Byte]

| Byte Aralığı | Tip | Açıklama |
| :--- | :--- | :--- |
| `0 - 1` | `uint8[2]` | Paket Başlığı (`0xAA`, `0x55`) |
| `2 - 3` | `uint16` | Dizi / Sıra Numarası (`0 - 65535`) |
| `4 - 7` | `uint32` | Toplam Taranan Panel Sayacı (`0 - 4.29 Milyar`) |
| `8` | `uint8` | Durum Kodu (`0: Normal`, `1: Hotspot Arıza`, `2: ≥2.5cm Tehlike Stop`) |
| `9 - 10` | `uint16` | Maksimum Sıcaklık × 10 (Örn: `784` = `78.4°C`) |
| `11 - 12` | `uint8[2]` | Arızalı Piksel Koordinatı (`X: 0-127`, `Y: 0-23`) |
| `13` | `uint8` | Batarya Yüzdesi (`0 - 100`) |
| `14 - 15` | `uint16` | Ortam Medyan Sıcaklığı × 10 |
| `16 - 3087` | `uint8[3072]` | Birleştirilmiş `128×24` Termal Matris (`Sıcaklık × 2`, `0.5°C` hassasiyet) |

## 2. Kontrol Komutları (Telefon -> ESP32) [Metin / JSON]
- `CMD:START` -> Taramayı ve temizliği başlat
- `CMD:STOP` -> Acil durdurma (Aktif fren)
- `CMD:RESET_DATA` -> Firmware ayarlarını koruyarak sadece SD veri dosyalarını ve sayaçları sıfırla
- `CMD:SYNC:<baslangicPanel>:<bitisPanel>` -> Wi-Fi kopması sonrası eksik panelleri SD karttan çek
