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
  int _aktifSekme = 0;
  GesProje? _proje;
  WebSocketChannel? _channel;
  bool _bagli = false;

  int _seciliMasa = 1;
  int _seciliSira = 1;
  int _aktifPanelIndex = 0;
  int _yon = 1;
  int _toplamTaranan = 0;
  int _sonGelenPanelSayaci = 0;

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

  void _robotVerisiniIsle(ThermalPacket pkt) {
    if (_proje == null) return;
    setState(() {
      _sonPaket = pkt;

      if (pkt.totalPanels > _sonGelenPanelSayaci) {
        _sonGelenPanelSayaci = pkt.totalPanels;
        _toplamTaranan++;
        _aktifPanelIndex += _yon;
      }

      final masa = _proje!.masalar.firstWhere((m) => m.masaNo == _seciliMasa);
      final sira = masa.siralar.firstWhere((s) => s.siraNo == _seciliSira);

      if (_aktifPanelIndex >= 0 && _aktifPanelIndex < sira.paneller.length) {
        final panel = sira.paneller[_aktifPanelIndex];
        if (pkt.status == 1) {
          panel.durum = PanelStatus.ariza;
          panel.olculenMaxSicaklik = pkt.maxTemp;
          panel.termalMatris = pkt.thermalMatrix;
          panel.hotspotX = pkt.hotspotX;
          panel.hotspotY = pkt.hotspotY;
        } else if (panel.durum != PanelStatus.ariza) {
          panel.durum = PanelStatus.saglam;
          panel.olculenMaxSicaklik = pkt.maxTemp;
        }
      }
    });
  }

  void _gunlukVerileriSifirlaOnay() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Günlük Verileri Sıfırla"),
        content: const Text("Tüm taranan panel kayıtları ve robot sayacı sıfırlanacak. Onaylıyor musunuz?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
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

  void _pdfTarihSorVeOlustur() {
    final tarihCtrl = TextEditingController(text: "29.12.2026");
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Gün Sonu PDF Raporu"),
        content: TextField(
          controller: tarihCtrl,
          decoration: const InputDecoration(labelText: "Rapor Tarihini Giriniz (Örn: 29.12.2026)"),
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

  Widget _buildHaritaSekmesi() {
    return Column(
      children: [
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
                    onPressed: () => setState(() => _aktifPanelIndex = (_aktifPanelIndex - 1).clamp(0, 999)),
                  ),
                  IconButton(
                    tooltip: "Konum +1",
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => setState(() => _aktifPanelIndex++),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Text(
          "İpucu: Başlangıç paneline 2 sn basılı tutup sağa/sola kaydırarak robot yönünü seçin.",
          style: TextStyle(fontSize: 11, color: Colors.black54),
        ),
                Expanded(
          child: _proje == null
              ? const Center(child: CircularProgressIndicator())
              : InteractiveViewer(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: _proje!.masalar.map((masa) => Container(
                          margin: const EdgeInsets.all(10),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: Colors.grey.shade100, border: Border.all(color: Colors.blueGrey, width: 2)),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text("${masa.masaNo}. Masa (${masa.siralar.length} Sıralı)", style: const TextStyle(fontWeight: FontWeight.bold)),
                            ...masa.siralar.map((sira) => Row(children: [
                              SizedBox(width: 55, child: Text("${sira.siraNo}. Sıra:")),
                              ...sira.paneller.asMap().entries.map((e) {
                                int idx = e.key; PanelItem p = e.value;
                                bool burada = (_seciliMasa == masa.masaNo && _seciliSira == sira.siraNo && _aktifPanelIndex == idx);
                                Color renk = p.durum == PanelStatus.ariza ? Colors.red : (p.durum == PanelStatus.saglam ? Colors.green : Colors.grey.shade300);
                                return GestureDetector(
                                  onTap: () => _panelDetayGoster(p),
                                  onLongPressMoveUpdate: (d) { if (d.offsetFromOrigin.dx.abs() > 15) setState(() { _seciliMasa = masa.masaNo; _seciliSira = sira.siraNo; _aktifPanelIndex = idx; _yon = d.offsetFromOrigin.dx > 0 ? 1 : -1; }); },
                                  child: Container(width: 28, height: 42, margin: const EdgeInsets.all(2), decoration: BoxDecoration(color: renk, border: Border.all(color: burada ? Colors.amber.shade800 : Colors.black54, width: burada ? 3 : 1)),
                                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Text("${p.panelNo}", style: const TextStyle(fontSize: 10)), if (burada) Icon(_yon == 1 ? Icons.arrow_forward : Icons.arrow_back, size: 12)])),
                                );
                              }),
                            ])),
                          ]),
                        )).toList(),
                      ),
                    ),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: _gunlukVerileriSifirlaOnay, child: const Text("Günlük Verileri Sıfırla", style: TextStyle(color: Colors.red)))),
            const SizedBox(width: 8),
            Expanded(child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade800, foregroundColor: Colors.white), onPressed: _pdfTarihSorVeOlustur, child: const Text("Gün Sonu PDF Oluştur"))),
          ]),
        ),
      ],
    );
  }

  Widget _buildKontrolSekmesi() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        const Text("Canlı Termal Akış (128x24)", style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Container(width: double.infinity, height: 140, decoration: BoxDecoration(border: Border.all()), child: _sonPaket != null ? CustomPaint(painter: ThermalImagePainter(_sonPaket!.thermalMatrix)) : const Center(child: Text("Termal veri bekleniyor..."))),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white), onPressed: () => _channel?.sink.add("CMD:START"), child: const Text("BAŞLAT")),
          ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), onPressed: () => _channel?.sink.add("CMD:STOP"), child: const Text("ACİL DUR")),
        ]),
      ]),
    );
  }

  Widget _buildBaglantiSekmesi() {
    return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(_bagli ? Icons.wifi : Icons.wifi_off, size: 64, color: _bagli ? Colors.green : Colors.red),
      Text(_bagli ? "Robota Bağlı (192.168.4.1)" : "Bağlantı Yok"),
      const SizedBox(height: 16),
      ElevatedButton(onPressed: _robotaBaglan, child: const Text("CIM_ENERJI_ROBOT Ağına Bağlan")),
    ]));
  }
}

class ThermalImagePainter extends CustomPainter {
  final List<double> matrix;
  ThermalImagePainter(this.matrix);
  @override
  void paint(Canvas canvas, Size size) {
    if (matrix.length < 3072) return;
    double minT = matrix.reduce((a, b) => a < b ? a : b);
    double maxT = matrix.reduce((a, b) => a > b ? a : b);
    if (maxT - minT < 1.0) maxT = minT + 1.0;
    double cellW = size.width / 128.0, cellH = size.height / 24.0;
    final paint = Paint();
    for (int y = 0; y < 24; y++) {
      for (int x = 0; x < 128; x++) {
        paint.color = ThermalPacket.tempToColor(matrix[y * 128 + x], minT, maxT);
        canvas.drawRect(Rect.fromLTWH(x * cellW, y * cellH, cellW + 0.5, cellH + 0.5), paint);
      }
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
