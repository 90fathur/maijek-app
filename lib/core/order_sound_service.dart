import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Layanan terpusat untuk memutar audio notifikasi resmi Maijek ("pip pip")
/// pada setiap tahap penting pesanan Ride/Car/Send/Titip/Tani dan Food/Mart,
/// serta mencegah pemutaran ganda antara FCM foreground dan HTTP polling.
class OrderSoundService {
  static AudioPlayer? _player;
  static final Map<String, String> _lastMilestoneByOrder = {};
  static final Set<String> _playedMilestones = {};
  static DateTime? _lastSoundAt;

  static AudioPlayer _getPlayer() {
    _player ??= AudioPlayer();
    return _player!;
  }

  /// Konfigurasi audio global agar memutar suara di jalur nada dering / notifikasi.
  static Future<void> initAudioContext() async {
    try {
      await AudioPlayer.global.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: true,
          stayAwake: true,
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.notificationRingtone,
          audioFocus: AndroidAudioFocus.gainTransientExclusive,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.ambient,
          options: {AVAudioSessionOptions.mixWithOthers},
        ),
      ));
    } catch (_) {}
  }

  /// Normalisasi status backend Ride/Car/Send/Titip/Tani menjadi tahap audio yang jelas.
  static String? normalizeRideMilestone(String status) {
    final s = status.toLowerCase().trim();
    switch (s) {
      case 'pending':
        return 'pending';
      case 'accepted':
        return 'accepted'; // 1. Driver terima
      case 'arrived':
        return 'arrived'; // Driver tiba di penjemputan / toko
      case 'in_progress':
      case 'on_trip':
        return 'on_trip'; // 3. Driver swipe jalan / antar
      case 'completed':
        return 'completed'; // 5. Selesai
      default:
        return null;
    }
  }

  /// Normalisasi status backend Food/Mart menjadi tahap audio yang jelas.
  static String? normalizeFoodMilestone(String status) {
    final s = status.toLowerCase().trim();
    switch (s) {
      case 'pending':
        return 'pending';
      case 'accepted_by_merchant':
      case 'processing':
      case 'ready':
        return 'merchant_accepted'; // 1. Merchant menerima / disiapkan
      case 'driver_assigned':
      case 'accepted_by_driver':
      case 'accepted':
        return 'driver_accepted'; // 2. Driver/Kurir menerima / menuju resto
      case 'driver_at_merchant':
        return 'driver_at_merchant'; // Kurir tiba di toko / warung / resto
      case 'delivering':
      case 'in_progress':
        return 'delivering'; // 3. Pesanan diantar
      case 'completed':
      case 'delivered':
        return 'completed'; // 5. Selesai
      default:
        return null;
    }
  }

  /// Tanam status awal sesaat setelah order dibuat agar transisi cepat tetap berbunyi.
  static void seedOrder(String family, String orderId, String status) {
    if (orderId.isEmpty) return;
    final key = '${family}_$orderId';
    final milestone = family == 'food'
        ? normalizeFoodMilestone(status)
        : normalizeRideMilestone(status);
    if (milestone != null) {
      _lastMilestoneByOrder[key] = milestone;
    }
  }

  /// Catat perubahan status hasil HTTP polling dan bunyikan audio jika berpindah ke tahap baru.
  static Future<bool> onOrderStatusObserved({
    required String family,
    required String orderId,
    required String status,
  }) async {
    if (orderId.isEmpty) return false;
    final milestone = family == 'food'
        ? normalizeFoodMilestone(status)
        : normalizeRideMilestone(status);
    if (milestone == null) return false;

    final orderKey = '${family}_$orderId';
    final previous = _lastMilestoneByOrder[orderKey];

    // Saat pertama kali melihat order (misal aplikasi baru dibuka dengan order lama),
    // simpan baseline tanpa bunyi palsu kecuali statusnya masih pending.
    if (previous == null) {
      _lastMilestoneByOrder[orderKey] = milestone;
      return false;
    }

    if (previous == milestone) {
      return false;
    }

    _lastMilestoneByOrder[orderKey] = milestone;
    if (milestone == 'pending') {
      return false;
    }

    final eventKey = '${orderKey}_$milestone';
    if (_playedMilestones.contains(eventKey)) {
      return false;
    }
    _markPlayedKey(eventKey);

    return playPipPipSound();
  }

  /// Tangani notifikasi FCM foreground agar langsung bunyi dan ditandai supaya polling tidak dobel.
  static Future<bool> handleFcmForeground(Map<String, dynamic> data) async {
    final type = (data['type'] ?? '').toString().toLowerCase();
    final orderId = (data['order_id'] ?? '').toString().trim();
    final status = (data['status'] ?? '').toString().trim();

    if (orderId.isNotEmpty && status.isNotEmpty) {
      final bool isFood = type.contains('food') || type.contains('mart');
      final String family = isFood ? 'food' : 'ride';
      final String? milestone = isFood
          ? normalizeFoodMilestone(status)
          : normalizeRideMilestone(status);

      if (milestone != null && milestone != 'pending') {
        final orderKey = '${family}_$orderId';
        final eventKey = '${orderKey}_$milestone';
        _lastMilestoneByOrder[orderKey] = milestone;
        if (_playedMilestones.contains(eventKey)) {
          return false;
        }
        _markPlayedKey(eventKey);
        return playPipPipSound();
      }
    }

    return playPipPipSound();
  }

  static void _markPlayedKey(String eventKey) {
    if (_playedMilestones.length > 250) {
      _playedMilestones.clear();
    }
    _playedMilestones.add(eventKey);
  }

  /// Putar suara notifikasi khas Maijek ("pip pip") dengan perlindungan anti-spam.
  static Future<bool> playPipPipSound({bool force = false}) async {
    final now = DateTime.now();
    if (!force && _lastSoundAt != null && now.difference(_lastSoundAt!).inMilliseconds < 1500) {
      return false;
    }
    _lastSoundAt = now;

    try {
      final player = _getPlayer();
      await player.stop();
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setVolume(1.0);
      await player.play(AssetSource('audio/courier_near.mp3'));
      try {
        HapticFeedback.mediumImpact();
      } catch (_) {}
      return true;
    } catch (e) {
      debugPrint('OrderSoundService error: $e');
      return false;
    }
  }

  static void clearOrder(String family, String orderId) {
    final prefix = '${family}_$orderId';
    _lastMilestoneByOrder.remove(prefix);
    _playedMilestones.removeWhere((k) => k.startsWith('${prefix}_'));
  }
}
