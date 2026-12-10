import 'dart:convert';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Menyimpan pesanan Mai-Titip terakhir secara lokal untuk fitur 1-Tap "Titip Lagi".
class LastTitipHelper {
  static const String _storageKey = 'last_titip_preset_v1';

  static Future<void> saveFromOrder({
    required String itemDescription,
    required double itemPrice,
    required String pickupAddress,
    required LatLng pickupLocation,
    required String notes,
  }) async {
    final desc = itemDescription.trim();
    if (desc.isEmpty) return;

    final bool isFreeStore = notes.contains('[TOKO BEBAS - CARIKAN TERDEKAT');
    final bool isPriceUnknown = itemPrice <= 0 || notes.contains('[Harga belanja dikonfirmasi driver di toko]');

    String storeHint = '';
    final hintMatch = RegExp(r'\[TOKO BEBAS - CARIKAN TERDEKAT:\s*([^\]]+)\]').firstMatch(notes);
    if (hintMatch != null) {
      storeHint = (hintMatch.group(1) ?? '').trim();
    }

    final payload = {
      'item_description': desc,
      'titip_item_price': isPriceUnknown ? 0.0 : itemPrice,
      'pickup_address': pickupAddress,
      'pickup_lat': pickupLocation.latitude,
      'pickup_lng': pickupLocation.longitude,
      'is_free_store': isFreeStore,
      'store_hint': storeHint,
      'is_price_unknown': isPriceUnknown,
      'saved_at': DateTime.now().toIso8601String(),
    };

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(payload));
    } catch (_) {
      // Abaikan jika penyimpanan lokal gagal
    }
  }

  static Future<Map<String, dynamic>?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final desc = (decoded['item_description'] ?? '').toString().trim();
        if (desc.isEmpty) return null;
        return decoded;
      }
    } catch (_) {
      // Abaikan jika korup
    }
    return null;
  }
}
