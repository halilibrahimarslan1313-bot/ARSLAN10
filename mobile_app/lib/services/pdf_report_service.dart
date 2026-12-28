import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/ges_project.dart';

class PdfReportService {
  static Future<void> gunSonuPdfOlustur({
    required String sahaAdi,
    required String elleGirilenTarih,
    required int toplamTarananPanel,
    required List<PanelItem> bozukPaneller,
  }) async {
    final pdf = pw.Document();

    // Türkçe karakterler (ş, ğ, ü, ö, ç, İ) için TTF font yüklemesi
    final fontRegular = pw.Font.ttf(await rootBundle.load("assets/fonts/Roboto-Regular.ttf"));
    final fontBold = pw.Font.ttf(await rootBundle.load("assets/fonts/Roboto-Bold.ttf"));

    final theme = pw.ThemeData.withFont(base: fontRegular, bold: fontBold);

    // 1. SAYFA: ÖZET VE BOZUK PANEL KONUM LİSTESİ
    pdf.addPage(
      pw.MultiPage(
        theme: theme,
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) => [
          pw.Header(
            level: 0,
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text("CİM ENERJİ — TERMAL ANALİZ RAPORU",
                    style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
                pw.Text("Tarih: $elleGirilenTarih", style: const pw.TextStyle(fontSize: 12)),
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Text("Saha Adı: $sahaAdi", style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey200,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text("• Toplam Taranan Panel Sayısı: $toplamTarananPanel Adet", style: const pw.TextStyle(fontSize: 13)),
                pw.SizedBox(height: 4),
                pw.Text("• Panellerdeki Toplam Hasarlı (Hotspot): ${bozukPaneller.length} Adet Tespit Edildi",
                    style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.red800)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Text("TESPİT EDİLEN BOZUK PANELLERİN KONUM LİSTESİ:",
              style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          ...bozukPaneller.asMap().entries.map((entry) {
            int idx = entry.key + 1;
            PanelItem p = entry.value;
            return pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 3),
              child: pw.Text(
                "$idx) ${p.konumMetni}  —  [Ölçülen Maks. Sıcaklık: ${p.olculenMaxSicaklik?.toStringAsFixed(1)} °C]",
                style: const pw.TextStyle(fontSize: 11),
              ),
            );
          }),
        ],
      ),
    );

    // 2. VE SONRAKİ SAYFALAR: HER BOZUK PANELİN DETAY KARTI VE ISI HARİTASI MATRİSİ
    if (bozukPaneller.isNotEmpty) {
      pdf.addPage(
        pw.MultiPage(
          theme: theme,
          pageFormat: PdfPageFormat.a4,
          build: (pw.Context context) => [
            pw.Header(level: 1, child: pw.Text("ARIZALI PANEL TERMAL DETAYLARI")),
            ...bozukPaneller.map((p) => pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 14),
                  padding: const pw.EdgeInsets.all(10),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.red400, width: 1.5),
                    borderRadius: pw.BorderRadius.circular(6),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(p.konumMetni,
                          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.red900)),
                      pw.SizedBox(height: 4),
                      pw.Text("Ölçülen Pik Sıcaklık: ${p.olculenMaxSicaklik?.toStringAsFixed(1)} °C | Hotspot Koordinatı: X=${p.hotspotX}, Y=${p.hotspotY}"),
                      pw.SizedBox(height: 6),
                      // 128x24 Termal Matrisin Vektörel Isı Haritası Çizimi
                      if (p.termalMatris != null && p.termalMatris!.length == 3072)
                        _buildVectorThermalGrid(p.termalMatris!),
                    ],
                  ),
                )),
          ],
        ),
      );
    }

    await Printing.layoutPdf(onLayout: (PdfPageFormat format) async => pdf.save());
  }

  /// Termal matrisi PDF içine net vektörel ısı haritası olarak çizer
  static pw.Widget _buildVectorThermalGrid(List<double> matrix) {
    double minT = matrix.reduce((a, b) => a < b ? a : b);
    double maxT = matrix.reduce((a, b) => a > b ? a : b);
    if (maxT - minT < 1.0) maxT = minT + 1.0;

    return pw.Column(
      children: List.generate(24, (y) {
        return pw.Row(
          children: List.generate(64, (x2) {
            // PDF hızı için yatayda 2'şerli örnekleme (64x24 yüksek netlik)
            double t = matrix[y * 128 + (x2 * 2)];
            double ratio = ((t - minT) / (maxT - minT)).clamp(0.0, 1.0);
            PdfColor c = ratio > 0.75
                ? PdfColors.red
                : (ratio > 0.45 ? PdfColors.orange : (ratio > 0.25 ? PdfColors.green : PdfColors.blue));
            return pw.Container(width: 5.5, height: 3.2, color: c);
          }),
        );
      }),
    );
  }
}
