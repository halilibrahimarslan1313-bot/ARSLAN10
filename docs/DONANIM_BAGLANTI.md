# Cim Enerji — Donanım ve Pin Bağlantı Şeması

## 1. ESP32-S3 Pin Haritası

| Bileşen | Pin / Hat | ESP32-S3 GPIO | Açıklama |
| :--- | :--- | :--- | :--- |
| **TCA9548A (I2C)** | `SDA` / `SCL` | `GPIO 21` / `GPIO 22` | 400 kHz Fast Mode (4x MLX90640 bağlı) |
| **SD Kart (SPI)** | `CS` / `MOSI` / `MISO` / `SCK` | `5` / `23` / `19` / `18` | `.bin` termal veri kaydı |
| **1. Lazer Sensör (Orta)** | `OUT` | `GPIO 34` | 1.5–2.0 cm panel boşluğu sayacı |
| **2. Lazer Sensör (Ön)** | `OUT` | `GPIO 35` | ≥ 2.5 cm (72 ms) tehlike acil freni |
| **Endüktif Sensör** | `Sinyal (Gerilim Bölücü)` | `GPIO 32` | Alüminyum çerçeve doğrulama (12V -> 3.3V) |
| **BTS7960 Sürücüler** | `RPWM` / `LPWM` / `EN` | `12, 13` / `14, 27` / `26` | 3 sürücü ortak EN hattı ile anlık kilitlenir |
| **LCC Vinç Kumandası** | `İleri / Geri / Sağ / Sol` | `GPIO 36, 39, 15, 16` | `INPUT_PULLUP` (Kuru kontak röle girişi) |

## 2. Kritik Saha Kuralları
- **Termal Kameralar:** Yerden **35 cm** yüksekte, merkezden merkeze **35 cm** aralıkla dizilir (Toplam 141.4 cm tarama).
- **2. Lazer Sensör (Tehlike):** Robotun en ön tekerlek/palet hizasından önce konumlandırılır.
- **LCC Acil Stop (EMS):** Alıcı ana güvenlik rölesi doğrudan BTS7960 `EN` hattını fiziksel olarak keser.
