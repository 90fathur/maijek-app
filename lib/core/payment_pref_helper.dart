import 'package:shared_preferences/shared_preferences.dart';

class PaymentPrefHelper {
  static const String _prefKey = 'preferred_payment_method';
  static const List<String> _validMethods = [
    'cash',
    'maipay',
    'qris',
    'split_delivery_maipay',
  ];

  static Future<String> load({bool allowSplit = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = (prefs.getString(_prefKey) ?? '').trim().toLowerCase();
      if (!_validMethods.contains(saved)) return 'cash';
      if (saved == 'split_delivery_maipay' && !allowSplit) return 'maipay';
      return saved;
    } catch (_) {
      return 'cash';
    }
  }

  static Future<void> save(String method) async {
    final normalized = method.trim().toLowerCase();
    if (!_validMethods.contains(normalized)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, normalized);
    } catch (_) {}
  }
}
