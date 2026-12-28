import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:file_picker/file_picker.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'models/ges_project.dart';
import 'models/thermal_packet.dart';
import 'services/pdf_report_service.dart';

void main() => runApp(const CimEnerjiApp());

class CimEnerjiApp extends StatelessWidget {
  const CimEnerjiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cim Enerji GES',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(primarySwatch: Colors.green, useMaterial3: true),
      home: const AnaEkran(),
    );
  }
}

class AnaEkran extends StatefulWidget {
  const AnaEkran({super.key});

  @override
  State<AnaEkran> createState() => _AnaEkranState();
}

class _AnaEkranState extends State<AnaEkran> {
  int _aktifSekme = 0; // 0: Harita, 1: Kontrol, 2: Bağlantı
  GesProje? _proje;
  WebSocketChannel? _channel;
  bool _bagli = false;

  // Robot Başlangıç ve Hareket Konumu
  int _seciliMasa = 1;
  int _seciliSira = 1;
  int _aktifPanelIndex = 0; // 0 tabanlı indeks
  int _yon = 1; // 1: Sağa doğru (+1), -1: Sola doğru (-1)
  int _toplamTaranan = 0;
  int _sonGelenPanelSayaci = 0;

  // Anlık Termal Görüntü
  ThermalPacket? _sonPaket;

  @override
  void initState() {
    super.initState();
    _ornekProjeyiYukle();
  }

  Future<void> _ornekProjeyiYukle() async {
    final jsonStr = await rootBundle.loadString('sample_data/ornek_ges_sahasi.json');
    setState(() {
      _proje = GesProje.fromJsonString(jsonStr);
    });
  }

  // Telefondan/Tabletten Proje Dosyası Yükle
  Future<void> _dosyaYukle() async {
    FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (result != null && result.files.single.path != null) {
      final file = File(result.files.single.path!);
      final content = await file.readAsString();
      setState(() {
        _proje = GesProje.fromJsonString(content);
        _seciliMasa = 1;
        _seciliSira = 1;
        _aktifPanelIndex = 0;
      });
    }
  }

  // ESP32 WebSocket Bağlantısı
  void _robotaBaglan() {
    try {
      _channel = WebSocketChannel.connect(Uri.parse('ws://192.168.4.1:81'));
      setState(() => _bagli = true);

      _channel!.stream.listen((data) {
        if (data is Uint8List) {
          final pkt = ThermalPacket.fromBytes(data);
          if (pkt != null) {
            _robotVerisiniIsle(pkt);
          }
        }
      }, onDone: () => setState(() => _bagli = false), onError: (_) => setState(() => _bagli = false));
    } catch (_) {
      setState(() => _bagli = false);
    }
  }

  // ESP32'den Gelen Sensör ve Termal Veriyi Haritaya İşleme
  void _robotVerisiniIsle(ThermalPacket pkt) {
    if (_proje == null) return;
    setState(() {
      _sonPaket = pkt;

      // 1. Lazer Sensör yeni panel saydığında imleci seçilen yönde ilerlet
      if (pkt.totalPanels > _sonGelenPanelSayaci) {
        _sonGelenPanelSayaci = pkt.totalPanels;
        _toplamTaranan++;
        _aktifPanelIndex += _yon;
      }

      // Aktif sıradaki paneli bul ve durumunu güncelle
      final masa = _proje!.masalar.firstWhere((m) => m.masaNo == _seciliMasa);
      final sira = masa.siralar.firstWhere((s) => s.siraNo == _seciliSira);

      if (_aktifPanelIndex >= 0 && _aktifPanelIndex < sira.paneller.length) {
        final panel = sira.paneller[_aktifPanelIndex];
        if (pkt.status == 1) {
          // Hotspot algılandı -> Sadece bu panel Kırmızı olur
          panel.durum = PanelStatus.ariza;
          panel.olculenMaxSicaklik = pkt.maxTemp;
          panel.termalMatris = pkt.thermalMatrix;
          panel.hotspotX = pkt.hotspotX;
          panel.hotspotY = pkt.hotspotY;
        } else if (panel.durum != PanelStatus.ariza) {
          // Hotspot yoksa -> Yeşil olur
          panel.durum = PanelStatus.saglam;
          panel.olculenMaxSicaklik = pkt.maxTemp;
        }
      }
    });
  }

  // Günlük Verileri Sıfırla (Onayla / Reddet Penceresi)
  void _gunlukVerileriSifirlaOnay() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Günlük Verileri Sıfırla"),
        content: const Text("Tüm taranan panel kayıtları ve robot sayacı sıfırlanacak. Onaylıyor musunuz?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx), // Reddet -> Devam et
            child: const Text("Reddet", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              _channel?.sink.add("CMD:RESET_DATA");
              setState(() {
                _toplamTaranan = 0;
                _sonGelenPanelSayaci = 0;
                if (_proje != null) {
                  for (var m in _proje!.masalar) {
                    for (var s in m.siralar) {
                      for (var p in s.paneller) {
                        p.durum = PanelStatus.bekliyor;
                        p.olculenMaxSicaklik = null;
                        p.termalMatris = null;
                      }
                    }
                  }
                }
              });
              Navigator.pop(ctx);
            },
            child: const Text("Onayla", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // Gün Sonu PDF Tarih Giriş Penceresi
  void _pdfTarihSorVeOlustur() {
    final tarihCtrl = TextEditingController(text: "28.12.2026");
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Gün Sonu PDF Raporu"),
        content: TextField(
          controller: tarihCtrl,
          decoration: const InputDecoration(labelText: "Rapor Tarihini Giriniz (Örn: 28.12.2026)"),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("İptal")),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              List<PanelItem> bozuklar = [];
              if (_proje != null) {
                for (var m in _proje!.masalar) {
                  for (var s in m.siralar) {
                    bozuklar.addAll(s.paneller.where((p) => p.durum == PanelStatus.ariza));
                  }
                }
              }
              PdfReportService.gunSonuPdfOlustur(
                sahaAdi: _proje?.projeAdi ?? "Cim Enerji Sahası",
                elleGirilenTarih: tarihCtrl.text,
                toplamTarananPanel: _toplamTaranan,
                bozukPaneller: bozuklar,
              );
            },
            child: const Text("PDF Oluştur"),
          ),
        ],
      ),
    );
  }

  // Tıklanan Arızalı Panelin Termal Fotoğrafını ve Sıcaklığını Göster
  void _panelDetayGoster(PanelItem panel) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(panel.konumMetni, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Durum: ${panel.durum == PanelStatus.ariza ? 'HOTSPOT ARIZA' : 'Normal'}\n"
              "Ölçülen Sıcaklık: ${panel.olculenMaxSicaklik?.toStringAsFixed(1) ?? '-'} °C",
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            if (panel.termalMatris != null)
              SizedBox(
                width: 256,
                height: 96,
                child: CustomPaint(painter: ThermalImagePainter(panel.termalMatris!)),
              )
            else
              const Text("Bu panel için kayıtlı termal görüntü yok.", style: TextStyle(color: Colors.grey)),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Kapat"))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Cim Enerji", style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.green.shade800,
        foregroundColor: Colors.white,
        actions: [
          TextButton(
            onPressed: () => setState(() => _aktifSekme = 0),
            child: Text("Harita", style: TextStyle(color: _aktifSekme == 0 ? Colors.amber : Colors.white)),
          ),
          TextButton(
            onPressed: () => setState(() => _aktifSekme = 1),
            child: Text("Kontrol", style: TextStyle(color: _aktifSekme == 1 ? Colors.amber : Colors.white)),
          ),
          TextButton(
            onPressed: () => setState(() => _aktifSekme = 2),
            child: Text("Bağlantı", style: TextStyle(color: _aktifSekme == 2 ? Colors.amber : Colors.white)),
          ),
        ],
      ),
      body: _aktifSekme == 0
          ? _buildHaritaSekmesi()
          : (_aktifSekme == 1 ? _buildKontrolSekmesi() : _buildBaglantiSekmesi()),
    );
  }

  // --- SEKME 1: HARİTA EKRANI ---
  Widget _buildHaritaSekmesi() {
    return Column(
      children: [
        // Üst Bar: Dosya Yükle & Toplam Taranan & Konum Düzelt
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              ElevatedButton.icon(
                onPressed: _dosyaYukle,
                icon: const Icon(Icons.upload_file),
                label: const Text("Dosya Yükle"),
              ),
              Text("Taranan: $_toplamTaranan", style: const TextStyle(fontWeight: FontWeight.bold)),
              Row(
                children: [
                  IconButton(
                    tooltip: "Konum -1",
                    icon: const Icon(Icons.remove_circle_outline),
