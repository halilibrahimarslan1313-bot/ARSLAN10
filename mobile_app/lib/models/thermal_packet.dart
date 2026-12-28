import 'dart:typed_data';
import 'package:flutter/material.dart';

class ThermalPacket {
  final int rowNumber;
  final int totalPanels;
  final int status; // 0: Normal, 1: Hotspot, 2: Tehlike Stop
  final double maxTemp;
  final int hotspotX;
  final int hotspotY;
  final List<double> thermalMatrix; // 128 x 24 = 3072 piksel

  ThermalPacket({
    required this.rowNumber,
    required this.totalPanels,
    required this.status,
    required this.maxTemp,
    required this.hotspotX,
    required this.hotspotY,
    required this.thermalMatrix,
  });

  static ThermalPacket? fromBytes(Uint8List bytes) {
    if (bytes.length < 3088) return null;
    if (bytes[0] != 0xAA || bytes[1] != 0x55) return null;

    final byteData = ByteData.sublistView(bytes);
    final row = byteData.getUint16(2, Endian.little);
    final panels = byteData.getUint32(4, Endian.little);
    final status = bytes[8];
    final maxT = byteData.getUint16(9, Endian.little) / 10.0;
    final hx = bytes[11];
    final hy = bytes[12];

    final matrix = List<double>.generate(
      3072,
      (i) => bytes[16 + i] / 2.0, // 0.5°C hassasiyet geri dönüşümü
    );

    return ThermalPacket(
      rowNumber: row,
      totalPanels: panels,
      status: status,
      maxTemp: maxT,
      hotspotX: hx,
      hotspotY: hy,
      thermalMatrix: matrix,
    );
  }

  /// Sıcaklık değerini Ironbow/Jet termal renk haritasına çevirir
  static Color tempToColor(double temp, double minTemp, double maxTemp) {
    double ratio = ((temp - minTemp) / (maxTemp - minTemp)).clamp(0.0, 1.0);
    if (ratio < 0.25) {
      return Color.lerp(Colors.indigo, Colors.cyan, ratio / 0.25)!;
    } else if (ratio < 0.5) {
      return Color.lerp(Colors.cyan, Colors.green, (ratio - 0.25) / 0.25)!;
    } else if (ratio < 0.75) {
      return Color.lerp(Colors.green, Colors.yellow, (ratio - 0.5) / 0.25)!;
    } else {
      return Color.lerp(Colors.orange, Colors.red.shade900, (ratio - 0.75) / 0.25)!;
    }
  }
}
