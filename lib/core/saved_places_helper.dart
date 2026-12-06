import 'dart:convert';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SavedPlace {
  final String label;
  final String address;
  final LatLng latLng;
  final bool isHome;
  final bool isWork;
  final String note;

  const SavedPlace({
    required this.label,
    required this.address,
    required this.latLng,
    this.isHome = false,
    this.isWork = false,
    this.note = '',
  });

  String get shortLabel {
    if (label.isNotEmpty) return label;
    final clean = address.split(',').first.trim();
    if (clean.length <= 24) return clean.isEmpty ? 'Tujuan Terakhir' : clean;
    return '${clean.substring(0, 22)}…';
  }
}

class SavedPlacesSnapshot {
  final SavedPlace? home;
  final SavedPlace? work;
  final List<SavedPlace> recent;
  final String defaultPickupNote;

  const SavedPlacesSnapshot({
    this.home,
    this.work,
    this.recent = const [],
    this.defaultPickupNote = '',
  });
}

class SavedPlacesHelper {
  static const String _homeLatKey = 'saved_home_lat';
  static const String _homeLngKey = 'saved_home_lng';
  static const String _homeAddrKey = 'saved_home_address';
  static const String _homeNoteKey = 'saved_home_note';
  static const String _workLatKey = 'saved_work_lat';
  static const String _workLngKey = 'saved_work_lng';
  static const String _workAddrKey = 'saved_work_address';
  static const String _workNoteKey = 'saved_work_note';
  static const String _recentKey = 'recent_destinations_json';
  static const String _defaultNoteKey = 'saved_default_pickup_note';
  static const int _maxRecent = 4;

  static Future<String> loadDefaultPickupNote() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString(_defaultNoteKey) ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  static Future<void> saveDefaultPickupNote(String note) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final clean = note.trim();
      if (clean.isEmpty) {
        await prefs.remove(_defaultNoteKey);
      } else {
        await prefs.setString(_defaultNoteKey, clean);
      }
    } catch (_) {}
  }

  static Future<SavedPlacesSnapshot> loadAll() async {
    final prefs = await SharedPreferences.getInstance();

    SavedPlace? home = _readNamedPlace(
      prefs,
      latKey: _homeLatKey,
      lngKey: _homeLngKey,
      addrKey: _homeAddrKey,
      noteKey: _homeNoteKey,
      label: 'Rumah',
      isHome: true,
    );
    SavedPlace? work = _readNamedPlace(
      prefs,
      latKey: _workLatKey,
      lngKey: _workLngKey,
      addrKey: _workAddrKey,
      noteKey: _workNoteKey,
      label: 'Kantor',
      isWork: true,
    );

    final List<SavedPlace> recent = [];
    final rawJson = prefs.getString(_recentKey);
    if (rawJson != null && rawJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is List) {
          for (final entry in decoded) {
            if (entry is! Map) continue;
            final double? lat = double.tryParse(entry['lat']?.toString() ?? '');
            final double? lng = double.tryParse(entry['lng']?.toString() ?? '');
            final String addr = (entry['address'] ?? '').toString().trim();
            if (lat == null || lng == null || (lat == 0 && lng == 0) || addr.isEmpty) continue;

            // Hindari duplikat jika titik sama dengan Rumah / Kantor
            if (_isNearPlace(home, lat, lng) || _isNearPlace(work, lat, lng)) continue;

            recent.add(SavedPlace(
              label: addr.split(',').first.trim(),
              address: addr,
              latLng: LatLng(lat, lng),
            ));
          }
        }
      } catch (_) {}
    }

    final defaultNote = (prefs.getString(_defaultNoteKey) ?? '').trim();
    return SavedPlacesSnapshot(
      home: home,
      work: work,
      recent: recent,
      defaultPickupNote: defaultNote,
    );
  }

  static SavedPlace? _readNamedPlace(
    SharedPreferences prefs, {
    required String latKey,
    required String lngKey,
    required String addrKey,
    required String noteKey,
    required String label,
    bool isHome = false,
    bool isWork = false,
  }) {
    final lat = double.tryParse(prefs.getString(latKey) ?? '');
    final lng = double.tryParse(prefs.getString(lngKey) ?? '');
    final addr = (prefs.getString(addrKey) ?? '').trim();
    final note = (prefs.getString(noteKey) ?? '').trim();
    if (lat == null || lng == null || (lat == 0 && lng == 0)) return null;
    return SavedPlace(
      label: label,
      address: addr.isEmpty ? label : addr,
      latLng: LatLng(lat, lng),
      isHome: isHome,
      isWork: isWork,
      note: note,
    );
  }

  static bool _isNearPlace(SavedPlace? place, double lat, double lng) {
    if (place == null) return false;
    return Geolocator.distanceBetween(
          place.latLng.latitude,
          place.latLng.longitude,
          lat,
          lng,
        ) <
        80.0;
  }

  static Future<void> saveNamedPlace({
    required bool isHome,
    required LatLng latLng,
    required String address,
    String? note,
  }) async {
    if (latLng.latitude == 0 && latLng.longitude == 0) return;
    final prefs = await SharedPreferences.getInstance();
    final cleanAddr = address.trim().isEmpty ? (isHome ? 'Rumah' : 'Kantor') : address.trim();
    if (isHome) {
      await prefs.setString(_homeLatKey, latLng.latitude.toString());
      await prefs.setString(_homeLngKey, latLng.longitude.toString());
      await prefs.setString(_homeAddrKey, cleanAddr);
      if (note != null) {
        await prefs.setString(_homeNoteKey, note.trim());
      }
    } else {
      await prefs.setString(_workLatKey, latLng.latitude.toString());
      await prefs.setString(_workLngKey, latLng.longitude.toString());
      await prefs.setString(_workAddrKey, cleanAddr);
      if (note != null) {
        await prefs.setString(_workNoteKey, note.trim());
      }
    }
  }

  static Future<void> recordRecentDestination(LatLng latLng, String address) async {
    final cleanAddr = address.trim();
    if ((latLng.latitude == 0 && latLng.longitude == 0) ||
        cleanAddr.isEmpty ||
        cleanAddr == 'Lokasi Tujuan' ||
        cleanAddr == 'Titik di Peta yang Dipilih') {
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final List<Map<String, dynamic>> list = [];
    final rawJson = prefs.getString(_recentKey);
    if (rawJson != null && rawJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              list.add(Map<String, dynamic>.from(item));
            }
          }
        }
      } catch (_) {}
    }

    // Hapus entri lama yang berdekatan (< 80m) atau alamat identik agar tetap teratas & tidak dobel
    list.removeWhere((item) {
      final double? lat = double.tryParse(item['lat']?.toString() ?? '');
      final double? lng = double.tryParse(item['lng']?.toString() ?? '');
      final String existingAddr = (item['address'] ?? '').toString().trim().toLowerCase();
      if (existingAddr == cleanAddr.toLowerCase()) return true;
      if (lat != null && lng != null) {
        return Geolocator.distanceBetween(lat, lng, latLng.latitude, latLng.longitude) < 80.0;
      }
      return false;
    });

    list.insert(0, {
      'address': cleanAddr,
      'lat': latLng.latitude,
      'lng': latLng.longitude,
    });

    if (list.length > _maxRecent) {
      list.removeRange(_maxRecent, list.length);
    }

    await prefs.setString(_recentKey, jsonEncode(list));
  }
}
