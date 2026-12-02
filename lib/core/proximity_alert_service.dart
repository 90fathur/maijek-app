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

        final copy = _buildCopy(
          orderId: orderId,
          orderType: orderType,
          phase: phase,
          distanceMeters: distanceMeters,
          driverName: driverName,
          driverPlate: driverPlate,
        );

        // 3. Tampilkan Banner Dialog / Notifikasi Visual di Layar
        _showVisualAlert(title: copy['title']!, body: copy['body']!);

        // 4. Notifikasi lokal bar status jika aplikasi berada di background
        try {
          NotificationService.showLocalAlert(
            title: copy['title']!,
            body: copy['body']!,
            sound: 'courier_near',
            orderId: orderId,
          );
        } catch (_) {}

        // 5. Catat ke Pesan Notifikasi (Kotak Masuk) & update UI reactive
        _recordProximityToInbox(
          orderId: orderId,
          title: copy['title']!,
          body: copy['inboxBody']!,
        );

        return true;
      }
    } catch (e) {
      debugPrint('ProximityAlertService Error: $e');
    }

    return false;
  }

  /// Bangun redaksi kalimat notifikasi jarak dekat sesuai jenis layanan & fase.
  static Map<String, String> _buildCopy({
    required String orderId,
    required String orderType,
    required String phase,
    required double distanceMeters,
    String? driverName,
    String? driverPlate,
  }) {
    final String ot = orderType.toLowerCase().trim();
    final bool isPickup = phase == 'pickup';
    final int distRound = distanceMeters.round();
    final String dName = (driverName != null && driverName.isNotEmpty) ? ' ($driverName)' : '';
    final String dPlate = (driverPlate != null && driverPlate.isNotEmpty) ? ' • $driverPlate' : '';
    final String dPlateInbox = (driverPlate != null && driverPlate.isNotEmpty) ? ' [$driverPlate]' : '';

    final bool isMart = ot.contains('mart');
    final bool isFood = ot.contains('food');
    final bool isTani = ot.contains('tani');
    final bool isTitip = ot.contains('titip');
    final bool isSend = ot.contains('send') || ot.contains('paket');
    final bool isCar = !isFood && !isMart && !isTitip && !isTani && !isSend && (ot.contains('car') || ot.contains('mobil'));

    late String title;
    late String body;
    late String inboxBody;

    if (isFood) {
      if (isPickup) {
        title = '🏪 Kurir Tiba di Dekat Resto / Warung!';
        body = 'Kurir MaiFood$dName sudah berada di sekitar resto/warung (±${distRound}m) untuk mengambil pesanan Anda.$dPlate';
        inboxBody = 'Kurir MaiFood$dName$dPlateInbox pesanan #$orderId sudah tiba di sekitar resto/warung (±${distRound}m) untuk mengambil pesanan.';
      } else {
        title = '🍔 Kurir MaiFood Sudah Dekat!';
        body = 'Kurir Makanan$dName sudah berjarak ±${distRound}m dari lokasi Anda. Silakan bersiap menerima pesanan!$dPlate';
        inboxBody = 'Kurir MaiFood$dName$dPlateInbox pesanan #$orderId sudah berada ±${distRound}m dari lokasi Anda. Silakan bersiap menerima pesanan!';
      }
    } else if (isMart) {
      if (isPickup) {
        title = '🛒 Kurir Tiba di Dekat Toko / Warung!';
        body = 'Kurir MaiMart$dName sudah berada di sekitar toko/warung (±${distRound}m) untuk mengambil belanjaan Anda.$dPlate';
        inboxBody = 'Kurir MaiMart$dName$dPlateInbox pesanan #$orderId sudah tiba di sekitar toko/warung (±${distRound}m).';
      } else {
        title = '🛍️ Kurir Belanjaan Sudah Dekat!';
        body = 'Kurir MaiMart$dName sudah berjarak ±${distRound}m dari lokasi Anda. Silakan bersiap menerima belanjaan!$dPlate';
        inboxBody = 'Kurir MaiMart$dName$dPlateInbox pesanan #$orderId sudah berada ±${distRound}m dari lokasi Anda. Silakan bersiap menerima belanjaan!';
      }
    } else if (isTitip) {
      if (isPickup) {
        title = '🏪 Kurir Mai-Titip Dekat Toko / Warung!';
        body = 'Kurir$dName sudah berada di sekitar toko/warung (±${distRound}m) untuk membelikan pesanan titipan Anda.$dPlate';
        inboxBody = 'Kurir Mai-Titip$dName$dPlateInbox pesanan #$orderId sudah berada di sekitar toko/warung (±${distRound}m) untuk membelikan pesanan Anda.';
      } else {
        title = '🛍️ Kurir Mai-Titip Sudah Dekat!';
        body = 'Kurir Titipan$dName berjarak ±${distRound}m dari lokasi Anda. Silakan bersiap menerima barang titipan!$dPlate';
        inboxBody = 'Kurir Mai-Titip$dName$dPlateInbox pesanan #$orderId sudah berada ±${distRound}m dari lokasi Anda. Silakan bersiap menerima barang titipan!';
      }
    } else if (isTani) {
      if (isPickup) {
        title = '🌾 Kurir MaiTani Dekat Toko Tani!';
        body = 'Kurir MaiTani$dName sudah dekat toko/kios tani (±${distRound}m) untuk membelikan pesanan Anda.$dPlate';
        inboxBody = 'Kurir MaiTani$dName$dPlateInbox pesanan #$orderId sudah dekat toko/kios tani (±${distRound}m).';
      } else {
        title = '🌾 Kurir MaiTani Sudah Dekat!';
        body = 'Kurir MaiTani$dName berjarak ±${distRound}m dari lokasi Anda. Silakan bersiap menerima pesanan!$dPlate';
        inboxBody = 'Kurir MaiTani$dName$dPlateInbox pesanan #$orderId sudah berada ±${distRound}m dari lokasi Anda.';
      }
    } else if (isSend) {
      if (isPickup) {
        title = '📦 Kurir Paket Dekat Titik Jemput!';
        body = 'Kurir MaiSend$dName berjarak ±${distRound}m dari lokasi penjemputan paket Anda.$dPlate';
        inboxBody = 'Kurir MaiSend$dName$dPlateInbox pesanan #$orderId berjarak ±${distRound}m dari lokasi penjemputan paket.';
      } else {
        title = '📦 Kurir Paket Dekat Tujuan!';
        body = 'Kurir MaiSend$dName berjarak ±${distRound}m dari alamat tujuan paket.$dPlate';
        inboxBody = 'Kurir MaiSend$dName$dPlateInbox pesanan #$orderId berjarak ±${distRound}m dari alamat tujuan paket.';
      }
    } else {
      // MaiRide & MaiCar (Pengemudi Penumpang)
      final String driverTitle = isCar ? 'Driver MaiCar' : 'Driver MaiRide';
      final String icon = isCar ? '🚗' : '🛵';
      if (isPickup) {
        title = '$icon $driverTitle Sudah Dekat!';
        body = 'Driver$dName berjarak ±${distRound}m dari titik jemput Anda. Silakan bersiap menemui driver!$dPlate';
        inboxBody = '$driverTitle$dName$dPlateInbox pesanan #$orderId berjarak ±${distRound}m dari titik jemput Anda. Silakan bersiap menemui driver!';
      } else {
        title = '$icon Sebentar Lagi Tiba di Tujuan!';
        body = 'Perjalanan Anda bersama $driverTitle$dName hampir sampai tujuan (±${distRound}m lagi).$dPlate';
        inboxBody = 'Perjalanan $driverTitle$dName$dPlateInbox pesanan #$orderId hampir tiba di tujuan (±${distRound}m lagi).';
      }
    }

    return {
      'title': title,
      'body': body,
      'inboxBody': inboxBody,
    };
  }

  /// Catat notifikasi jarak dekat ke Kotak Masuk (Database & List Notifikasi In-App)
  static void _recordProximityToInbox({
    required String orderId,
    required String title,
    required String body,
  }) async {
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
    required String title,
    required String body,
  }) {
    if (Get.context != null) {
      Get.snackbar(
        title,
        body,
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

