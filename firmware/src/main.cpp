#include <Arduino.h>
#include <Wire.h>
#include <SPI.h>
#include <SD.h>
#include <WiFi.h>
#include <WebSocketsServer.h>
#include <Preferences.h>
#include <Adafruit_MLX90640.h>

// --- PIN TANIMLAMALARI ---
#define I2C_SDA 21
#define I2C_SCL 22
#define SD_CS   5

#define SENSOR_PANEL_PIN   34  // Orta sensör (2 cm panel boşluğu sayacı)
#define SENSOR_DANGER_PIN  35  // Ön sensör (>= 2.5 cm tehlike acil fren)

// BTS7960 Motor Sürücü Pinleri (Örnek Sol/Sağ/Fırça)
#define M1_RPWM 12
#define M1_LPWM 13
#define M2_RPWM 14
#define M2_LPWM 27
#define M_EN    26

// --- SABİTLER ---
#define TCA_ADDR 0x70
#define DANGER_TIME_MS 72      // 34.56 cm/sn hızda 2.5 cm = 72.3 ms
#define PANEL_MIN_MS   40      // 1.5 cm alt sınır
#define PACKET_SIZE    3088

// --- GLOBAL DEĞİŞKENLER ---
Adafruit_MLX90640 mlx;
WebSocketsServer webSocket = WebSocketsServer(81);
Preferences prefs;
File logFile;

uint8_t txPacket[PACKET_SIZE];
float frameBuffer[768];

volatile uint32_t totalPanels = 0;
volatile uint16_t currentRow = 1;
volatile uint8_t systemStatus = 0; // 0: Normal, 1: Hotspot, 2: Tehlike Stop
volatile bool emergencyStop = false;

unsigned long dangerGapStart = 0;
bool inDangerGap = false;

// --- ACİL FRENLEME FONKSİYONU (CORE 1) ---
void triggerEmergencyBrake() {
    emergencyStop = true;
    systemStatus = 2;
    // BTS7960 Aktif Fren (Kısa devre freni)
    analogWrite(M1_RPWM, 0);
    analogWrite(M1_LPWM, 0);
    analogWrite(M2_RPWM, 0);
    analogWrite(M2_LPWM, 0);
    digitalWrite(M_EN, LOW);
}

// --- TCA9548A KANAL SEÇİMİ ---
void selectTCAChannel(uint8_t channel) {
    if (channel > 7) return;
    Wire.beginTransmission(TCA_ADDR);
    Wire.write(1 << channel);
    Wire.endTransmission();
}

// --- SADECE VERİ VE SAYAÇ SIFIRLAMA (FIRMWARE KORUNUR) ---
void resetSurveyDataOnly() {
    if (logFile) logFile.close();
    SD.remove("/TERMAL_DATA.bin");
    
    prefs.begin("cim_ges", false);
    prefs.clear();
    prefs.end();

    totalPanels = 0;
    currentRow = 1;
    systemStatus = 0;
    memset(&txPacket[16], 0, 3072);

    logFile = SD.open("/TERMAL_DATA.bin", FILE_APPEND);
    webSocket.broadcastTXT("STATUS:RESET_OK");
}

// --- CORE 1: GERÇEK ZAMANLI GÜVENLİK VE MOTOR KONTROL GÖREVİ ---
void TaskSafetyControl(void *pvParameters) {
    pinMode(SENSOR_DANGER_PIN, INPUT);
    pinMode(SENSOR_PANEL_PIN, INPUT);
    pinMode(M_EN, OUTPUT);

    for (;;) {
        // Ön tehlike sensörü boşluk okuduğunda (LOW varsayıldı)
        if (digitalRead(SENSOR_DANGER_PIN) == LOW) {
            if (!inDangerGap) {
                inDangerGap = true;
                dangerGapStart = millis();
            } else if ((millis() - dangerGapStart) >= DANGER_TIME_MS) {
                triggerEmergencyBrake();
            }
        } else {
            inDangerGap = false;
        }
        vTaskDelay(pdMS_TO_TICKS(1)); // 1 ms hassasiyet
    }
}

// --- CORE 0: TERMAL KAMERA, SD KAYIT VE WI-FI GÖREVİ ---
void TaskThermalAndComms(void *pvParameters) {
    for (;;) {
        webSocket.loop();

        float maxTemp = -50.0;
        uint8_t maxX = 0, maxY = 0;
        double sumTemp = 0;

        // 4 Kamerayı sırayla oku (128x24 birleşik matris)
        for (uint8_t cam = 0; cam < 4; cam++) {
            selectTCAChannel(cam);
            if (mlx.getFrame(frameBuffer) == 0) {
                for (int y = 0; y < 24; y++) {
                    for (int x = 0; x < 32; x++) {
                        float t = frameBuffer[y * 32 + x];
                        sumTemp += t;
                        int globalX = (cam * 32) + x;
                        
                        if (t > maxTemp) {
                            maxTemp = t;
                            maxX = globalX;
                            maxY = y;
                        }
                        // 0.5°C hassasiyetle 1 Byte sıkıştırma
                        uint8_t qTemp = (uint8_t)constrain(t * 2.0, 0, 255);
                        txPacket[16 + (y * 128) + globalX] = qTemp;
                    }
                }
            }
        }

        float avgTemp = sumTemp / 3072.0;
        if (!emergencyStop) {
            systemStatus = ((maxTemp - avgTemp) >= 10.0) ? 1 : 0; // Delta-T >= 10°C Hotspot
        }

        // Paket Başlığı ve Telemetri Doldurma
        txPacket[0] = 0xAA;
        txPacket[1] = 0x55;
        memcpy(&txPacket[2], (void*)&currentRow, 2);
        memcpy(&txPacket[4], (void*)&totalPanels, 4);
        txPacket[8] = systemStatus;
        uint16_t maxT10 = (uint16_t)(maxTemp * 10);
        memcpy(&txPacket[9], &maxT10, 2);
        txPacket[11] = maxX;
        txPacket[12] = maxY;

        // SD Karta Binary Kayıt ve WebSocket Yayını
        if (logFile) {
            logFile.write(txPacket, PACKET_SIZE);
            logFile.flush();
        }
        webSocket.broadcastBIN(txPacket, PACKET_SIZE);

        vTaskDelay(pdMS_TO_TICKS(50));
    }
}

void onWebSocketEvent(uint8_t num, WStype_t type, uint8_t *payload, size_t length) {
    if (type == WStype_TEXT) {
        String cmd = String((char*)payload);
        if (cmd == "CMD:RESET_DATA") resetSurveyDataOnly();
        if (cmd == "CMD:START") { emergencyStop = false; digitalWrite(M_EN, HIGH); }
        if (cmd == "CMD:STOP") triggerEmergencyBrake();
    }
}

void setup() {
    Serial.begin(115200);
    Wire.begin(I2C_SDA, I2C_SCL);
    Wire.setClock(400000); // TCA9548A maks 400 kHz

    // Kalıcı sayaçları geri yükle
    prefs.begin("cim_ges", true);
    totalPanels = prefs.getUInt("panels", 0);
    currentRow = prefs.getUShort("row", 1);
    prefs.end();

    // 4 Kamerayı başlat
    for (uint8_t i = 0; i < 4; i++) {
        selectTCAChannel(i);
        mlx.begin(MLX90640_I2CADDR_DEFAULT, &Wire);
        mlx.setMode(MLX90640_CHESS);
        mlx.setResolution(MLX90640_ADC_18BIT);
        mlx.setRefreshRate(MLX90640_8_HZ);
    }

    if (SD.begin(SD_CS)) {
        logFile = SD.open("/TERMAL_DATA.bin", FILE_APPEND);
    }

    WiFi.softAP("CIM_ENERJI_ROBOT", "12345678");
    webSocket.begin();
    webSocket.onEvent(onWebSocketEvent);

    // Çift Çekirdek Görev Ataması
    xTaskCreatePinnedToCore(TaskSafetyControl, "SafetyCore", 4096, NULL, 2, NULL, 1);
    xTaskCreatePinnedToCore(TaskThermalAndComms, "ThermalCore", 8192, NULL, 1, NULL, 0);
}

void loop() {
    vTaskDelete(NULL);
}
