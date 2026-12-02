import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:geolocator/geolocator.dart';
import 'notification_service.dart';
import 'order_sound_service.dart';
import 'api_client.dart';
import '../controllers/notification_controller.dart';

/// Layanan Peringatan Jarak Dekat Kurir (Proximity Alert Service)
/// Membunyikan nada dering notifikasi khusus saat kurir berada dalam radius <= 100 meter
/// dari lokasi penjemputan/toko atau lokasi pengantaran pelanggan.
class ProximityAlertService {
  static final Set<String> _alertedOrders = {};
  static const double proximityThresholdMeters = 100.0;

  /// Inisialisasi Audio Player
  static void init() {}

  /// Evaluasi posisi kurir terhadap titik target (pickup / dropoff).
  /// Jika jarak <= 100 meter dan belum pernah dibunyikan pada fase ini, bunyikan alarm notifikasi!
  static Future<bool> checkAndTriggerProximityAlert({
    required String orderId,
    required String orderType,
    required double driverLat,
    required double driverLng,
    required double targetLat,
    required double targetLng,
    String phase = 'dropoff',
    String? driverName,
    String? driverPlate,
  }) async {
    // Abaikan jika koordinat tidak valid (0, 0)
    if (driverLat == 0 || driverLng == 0 || targetLat == 0 || targetLng == 0) {
      return false;
    }

    // Pisahkan kunci berdasarkan fase ('pickup' vs 'dropoff') agar Ride/Car/Titip bisa bunyi
    // baik saat driver mendekati titik jemput/toko maupun saat mendekati tujuan pelanggan!
    final alertKey = '${orderType}_${orderId}_$phase';
    if (_alertedOrders.contains(alertKey)) {
      return false;
    }

    try {
      final double distanceMeters = Geolocator.distanceBetween(
        driverLat,
        driverLng,
        targetLat,
        targetLng,
      );

      debugPrint(
        'ProximityAlert: Order #$orderId ($orderType/$phase) Distance to target: ${distanceMeters.toStringAsFixed(1)}m (Threshold: ${proximityThresholdMeters}m)',
      );

      if (distanceMeters <= proximityThresholdMeters) {
        // Tandai fase pesanan ini sudah dibunyikan
        _alertedOrders.add(alertKey);

        // 1. Putar Nada Dering Suara Notifikasi Khusus ("pip pip")
        await playProximitySound();

        // 2. Berikan getaran haptic
        try {
          HapticFeedback.vibrate();
        } catch (_) {}

        // 3. Tampilkan Banner Dialog / Notifikasi Visual di Layar
        _showVisualAlert(
          orderType: orderType,
          phase: phase,
          distanceMeters: distanceMeters,
          driverName: driverName,
          driverPlate: driverPlate,
        );

        // 4. Notifikasi lokal bar status jika aplikasi berada di background
        final bool isPickup = phase == 'pickup';
        try {
          NotificationService.showLocalAlert(
            title: isPickup ? '🛵 Driver Sudah Dekat Titik Jemput!' : '🛵 Kurir Sudah Dekat Tujuan!',
            body: isPickup
                ? 'Driver berjarak ~${distanceMeters.round()} meter dari lokasi penjemputan/toko.'
                : 'Kurir berjarak ~${distanceMeters.round()} meter dari lokasi Anda. Silakan bersiap menyambut kurir!',
            sound: 'courier_near',
            orderId: orderId,
          );
        } catch (_) {}

        // 5. Catat ke Pesan Notifikasi (Kotak Masuk) & update UI reactive
        _recordProximityToInbox(
          orderId: orderId,
          orderType: orderType,
          phase: phase,
          distanceMeters: distanceMeters,
          driverName: driverName,
          driverPlate: driverPlate,
        );

        return true;
      }
    } catch (e) {
      debugPrint('ProximityAlertService Error: $e');
    }

    return false;
  }

  /// Catat notifikasi kurir dekat ke Kotak Masuk (Database & List Notifikasi In-App)
  static void _recordProximityToInbox({
    required String orderId,
    required String orderType,
    required String phase,
    required double distanceMeters,
    String? driverName,
    String? driverPlate,
  }) async {
    final bool isPickup = phase == 'pickup';
    final title = isPickup ? '🛵 Driver Sudah Dekat Jemput!' : '🛵 Kurir Sudah Dekat!';
    final dName = (driverName != null && driverName.isNotEmpty) ? ' ($driverName)' : '';
    final dPlate = (driverPlate != null && driverPlate.isNotEmpty) ? ' [$driverPlate]' : '';
    final body = isPickup
        ? 'Driver$dName$dPlate pesanan #$orderId sudah berada di radius ~${distanceMeters.round()}m dari lokasi penjemputan/toko.'
        : 'Kurir$dName$dPlate pesanan #$orderId sudah berada di radius ~${distanceMeters.round()}m dari lokasi Anda. Silakan bersiap menyambut kurir!';

    // 1. Simpan ke database backend
    try {
      await ApiClient.post('/user/notifications/proximity', {
        'order_id': orderId,
        'title': title,
        'message': body,
      });
    } catch (e) {
      debugPrint('Error logging proximity notification to server: $e');
    }

    // 2. Perbarui list notifikasi in-app langsung jika controller aktif
    try {
      if (Get.isRegistered<NotificationController>()) {
        Get.find<NotificationController>().addOrUpdateOrderNotification(
          orderId: orderId,
          title: title,
          message: body,
          type: 'order_proximity',
        );
      }
    } catch (_) {}
  }

  /// Memutar file audio notifikasi khusus ("pip pip")
  static Future<void> playProximitySound() async {
    await OrderSoundService.playPipPipSound(force: true);
  }

  /// Tampilkan notifikasi banner visual di bagian atas layar
  static void _showVisualAlert({
    required String orderType,
    required String phase,
    required double distanceMeters,
    String? driverName,
    String? driverPlate,
  }) {
    final bool isPickup = phase == 'pickup';
    String roleLabel = 'Kurir Makanan';
    if (orderType.contains('ride') || orderType.contains('car') || orderType == 'motor' || orderType == 'mobil') {
      roleLabel = isPickup ? 'Driver Penjemput' : 'Driver';
    } else if (orderType.contains('mart')) {
      roleLabel = 'Kurir Belanjaan';
    } else if (orderType.contains('titip') || orderType.contains('tani')) {
      roleLabel = isPickup ? 'Driver Titip (di Toko)' : 'Kurir Titip';
    } else if (orderType.contains('send')) {
      roleLabel = 'Kurir Paket';
    }

    final dName = (driverName != null && driverName.isNotEmpty) ? ' ($driverName)' : '';
    final dPlate = (driverPlate != null && driverPlate.isNotEmpty) ? ' • $driverPlate' : '';
    final String headline = isPickup
        ? (orderType.contains('titip') || orderType.contains('tani')
            ? '🛍️ $roleLabel Dekat Lokasi Belanja!'
            : '🛵 $roleLabel Sudah Dekat!')
        : '🛵 $roleLabel Sudah Dekat Tujuan!';

    if (Get.context != null) {
      Get.snackbar(
        headline,
        isPickup
            ? '$roleLabel$dName berjarak ±${distanceMeters.round()} meter dari lokasi penjemputan.$dPlate'
            : '$roleLabel$dName berjarak ±${distanceMeters.round()} meter dari lokasi Anda. Silakan bersiap menyambut kedatangan kurir!$dPlate',
        snackPosition: SnackPosition.TOP,
        backgroundColor: const Color(0xFF0E1B38),
        colorText: Colors.white,
        icon: Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.all(8),
          decoration: const BoxDecoration(
            color: Color(0xFFFDB813),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.near_me, color: Color(0xFF0E1B38), size: 24),
        ),
        duration: const Duration(seconds: 6),
        margin: const EdgeInsets.all(12),
        borderRadius: 14,
        isDismissible: true,
        boxShadows: [
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      );
    }
  }

  /// Reset penanda order jika selesai/batal
  static void resetOrder(String orderId) {
    _alertedOrders.removeWhere((key) => key.contains('_${orderId}_') || key.endsWith('_$orderId'));
  }

  /// Bersihkan seluruh cache alarm
  static void clear() {
    _alertedOrders.clear();
  }
}

