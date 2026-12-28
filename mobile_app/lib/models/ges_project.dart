import 'dart:convert';

enum PanelStatus {
  bekliyor, // Gri (Henüz taranmadı)
  saglam,   // Yeşil (Taranmış, hotspot yok)
  ariza,    // Kırmızı (Hotspot tespit edildi)
}

class PanelItem {
  final int masaNo;
  final int siraNo;
  final int panelNo;
  PanelStatus durum;
  double? olculenMaxSicaklik;
  List<double>? termalMatris; // 128x24 termal görüntü verisi
  int? hotspotX;
  int? hotspotY;

  PanelItem({
    required this.masaNo,
    required this.siraNo,
    required this.panelNo,
    this.durum = PanelStatus.bekliyor,
    this.olculenMaxSicaklik,
    this.termalMatris,
    this.hotspotX,
    this.hotspotY,
  });

  String get konumMetni => "$masaNo. Masanın $siraNo. Sırasının $panelNo. Paneli";
}

class GesSira {
  final int siraNo;
  final List<PanelItem> paneller;
  GesSira({required this.siraNo, required this.paneller});
}

class GesMasa {
  final int masaNo;
  final List<GesSira> siralar;
  GesMasa({required this.masaNo, required this.siralar});
}

class GesProje {
  final String projeAdi;
  final List<GesMasa> masalar;

  GesProje({required this.projeAdi, required this.masalar});

  factory GesProje.fromJsonString(String jsonStr) {
    final data = json.decode(jsonStr);
    List<GesMasa> masaListesi = [];

    for (var m in data['masalar']) {
      int mNo = m['masaNo'];
      List<GesSira> siraListesi = [];

      for (var s in m['siralar']) {
        int sNo = s['siraNo'];
        int pSayisi = s['panelSayisi'];
        List<PanelItem> panelListesi = List.generate(
          pSayisi,
          (i) => PanelItem(masaNo: mNo, siraNo: sNo, panelNo: i + 1),
        );
        siraListesi.add(GesSira(siraNo: sNo, paneller: panelListesi));
      }
      masaListesi.add(GesMasa(masaNo: mNo, siralar: siraListesi));
    }

    return GesProje(
      projeAdi: data['projeAdi'] ?? "Cim Enerji GES Sahası",
      masalar: masaListesi,
    );
  }
}
