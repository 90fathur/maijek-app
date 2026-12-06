import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../core/utils.dart';

/// Dialog konfirmasi saat jarak pengiriman melebihi 25 KM untuk mencegah salah titik antar kota.
Future<bool> confirmLongDistanceOrder({
  required double distanceKm,
  required String originAddress,
  required String destinationAddress,
  required int estimatedFee,
}) async {
  final result = await Get.dialog<bool>(
    AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.amber.shade100,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.warning_amber_rounded, color: Colors.amber.shade900, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Konfirmasi Jarak Jauh',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Terdeteksi ${distanceKm.toStringAsFixed(1)} KM',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.deepOrange.shade700),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Dari:', style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontWeight: FontWeight.w600)),
                  Text(
                    originAddress.isEmpty ? 'Titik Penjemputan' : originAddress,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Text('Ke:', style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontWeight: FontWeight.w600)),
                  Text(
                    destinationAddress.isEmpty ? 'Titik Tujuan' : destinationAddress,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text('Perkiraan Ongkir', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        Formatter.currency(estimatedFee),
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: Colors.deepOrange.shade700),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Jarak rute melebihi 25 KM. Pastikan kedua titik di peta sudah benar dan tidak salah pilih kota/wilayah.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700, height: 1.35),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Get.back(result: false),
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          child: const Text('Periksa Titik'),
        ),
        ElevatedButton(
          onPressed: () => Get.back(result: true),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.deepOrange,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            elevation: 0,
          ),
          child: const Text('Ya, Sudah Benar', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
    barrierDismissible: false,
  );
  return result == true;
}
