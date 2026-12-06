import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Menyimpan daftar ID restoran (MaiFood) & toko (MaiMart) favorit pengguna secara lokal.
class FavoriteMerchantsHelper {
  static const String _foodKey = 'favorite_food_merchants_json';
  static const String _martKey = 'favorite_mart_merchants_json';

  static String _keyFor(bool isMart) => isMart ? _martKey : _foodKey;

  static Future<Set<int>> loadIds({required bool isMart}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_keyFor(isMart));
      if (raw == null || raw.isEmpty) return <int>{};
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => int.tryParse(e.toString()) ?? 0)
            .where((id) => id > 0)
            .toSet();
      }
    } catch (_) {}
    return <int>{};
  }

  static Future<Set<int>> toggle({
    required bool isMart,
    required int merchantId,
  }) async {
    final ids = await loadIds(isMart: isMart);
    if (merchantId <= 0) return ids;

    if (ids.contains(merchantId)) {
      ids.remove(merchantId);
    } else {
      ids.add(merchantId);
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyFor(isMart), jsonEncode(ids.toList()));
    } catch (_) {}
    return ids;
  }
}
