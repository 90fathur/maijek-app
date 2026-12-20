import 'package:get/get.dart';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import '../core/api_client.dart';
import '../core/theme.dart';
import '../core/proximity_alert_service.dart';
import '../core/order_sound_service.dart';
import 'auth_controller.dart';

class HomeController extends GetxController {
  var banners = [].obs;
  var promos = [].obs;
  var flashSaleMenus = [].obs;
  var bestSellerMenus = [].obs;
  var bestSellerFoodMenus = [].obs;
  var bestSellerMartMenus = [].obs;
  var newMerchants = [].obs;
  var latestMenus = [].obs;
  var recommendedNearbyMenus = [].obs;
  var jastipKulinerPlaces = <Map<String, dynamic>>[].obs;
  var jastipKulinerMenus = <Map<String, dynamic>>[].obs;
  var jastipKulinerRadiusKm = 4.0.obs;
  var jastipKulinerEnabled = false.obs;
  var lastUserLat = 0.0.obs;
  var lastUserLng = 0.0.obs;
  var schoolFeatureStatus = 'disabled'.obs;
  var isLoading = false.obs;

  var currentBannerPage = 0.obs;
  PageController bannerPageController = PageController();
  Timer? _bannerTimer;
  Timer? _activeOrderTimer;

  var activeRideOrder = Rxn<dynamic>();
  var activeFoodOrder = Rxn<dynamic>();
  var allActiveOrders = <dynamic>[].obs;

  @override
  void onInit() {
    super.onInit();
    fetchHomeData();
    checkDailyReward();
    startActiveOrderPolling();
  }

  @override
  void onClose() {
    _bannerTimer?.cancel();
    _activeOrderTimer?.cancel();
    bannerPageController.dispose();
    super.onClose();
  }

  void _startBannerAutoScroll() {
    _bannerTimer?.cancel();
    if (banners.length <= 1) return;

    _bannerTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (!bannerPageController.hasClients) return;
      int nextPage = currentBannerPage.value + 1;
      if (nextPage >= banners.length) {
        nextPage = 0;
      }
      bannerPageController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeInOutCubic,
      );
      currentBannerPage.value = nextPage;
    });
  }

  Future<void> fetchHomeData() async {
    isLoading.value = true;
    try {
      // 1. Ambil Banner dari CMS Admin Panel (/admin/banners)
      final bannerRes = await ApiClient.get('/user/home/banners');
      if (bannerRes.statusCode == 200) {
        banners.value = json.decode(bannerRes.body)['data'] ?? [];
      } else {
        banners.clear();
      }

      _startBannerAutoScroll();

      // 2. Ambil Kupon Promo dari Admin Panel (/admin/promos)
      final promoRes = await ApiClient.get('/user/home/promos');
      if (promoRes.statusCode == 200) {
        promos.value = json.decode(promoRes.body)['data'] ?? [];
      } else {
        promos.clear();
      }

      // 3. Ambil Menu Flash Sale / Diskon yang diatur oleh Mitra/Resto
      try {
        final fsRes = await ApiClient.get('/user/home/flash-sales');
        if (fsRes.statusCode == 200) {
          flashSaleMenus.value = json.decode(fsRes.body)['data'] ?? [];
        } else {
          flashSaleMenus.clear();
        }
      } catch (e) {
        flashSaleMenus.clear();
      }

      // 4. Ambil Menu & Produk Paling Laris (Terpisah antara Food dan Mart)
      try {
        final results = await Future.wait([
          ApiClient.get('/user/home/best-sellers?type=food'),
          ApiClient.get('/user/home/best-sellers?type=mart'),
        ]);

        final foodRes = results[0];
        final martRes = results[1];

        if (foodRes.statusCode == 200) {
          final foodData = json.decode(foodRes.body)['data'] ?? [];
          bestSellerFoodMenus.value = (foodData as List)
              .where((m) => (m['merchant_type'] ?? 'food') != 'mart')
              .toList();
        } else {
          bestSellerFoodMenus.clear();
        }

        if (martRes.statusCode == 200) {
          final martData = json.decode(martRes.body)['data'] ?? [];
          bestSellerMartMenus.value = (martData as List)
              .where((m) => (m['merchant_type'] ?? '') == 'mart' || (m['unit'] != null && m['unit'] != ''))
              .toList();
        } else {
          bestSellerMartMenus.clear();
        }

        // Backward compatibility jika ada widget yang membaca bestSellerMenus
        bestSellerMenus.value = [...bestSellerFoodMenus, ...bestSellerMartMenus];
      } catch (e) {
        // Fallback bila ada kendala koneksi spesifik
        try {
          final bsRes = await ApiClient.get('/user/home/best-sellers');
          if (bsRes.statusCode == 200) {
            final allItems = (json.decode(bsRes.body)['data'] ?? []) as List;
            bestSellerMenus.value = allItems;
            bestSellerFoodMenus.value = allItems.where((m) => (m['merchant_type'] ?? 'food') != 'mart').toList();
            bestSellerMartMenus.value = allItems.where((m) => (m['merchant_type'] ?? '') == 'mart').toList();
          } else {
            bestSellerFoodMenus.clear();
            bestSellerMartMenus.clear();
            bestSellerMenus.clear();
          }
        } catch (_) {
          bestSellerFoodMenus.clear();
          bestSellerMartMenus.clear();
          bestSellerMenus.clear();
        }
      }

      // 5. Ambil Menu Baru Terupload
      try {
        final lmRes = await ApiClient.get('/user/food/latest-menus?limit=10');
        if (lmRes.statusCode == 200) {
          latestMenus.value = json.decode(lmRes.body)['data'] ?? [];
        } else {
          latestMenus.clear();
        }
      } catch (e) {
        latestMenus.clear();
      }

      // 6. Ambil Mitra/Merchant yang Baru Bergabung
      try {
        final nmRes = await ApiClient.get('/user/home/new-merchants?limit=10');
        if (nmRes.statusCode == 200) {
          newMerchants.value = json.decode(nmRes.body)['data'] ?? [];
        } else {
          newMerchants.clear();
        }
      } catch (e) {
        newMerchants.clear();
      }

      // 7. Ambil Menu Rekomendasi Terdekat dari GPS Pelanggan
      double? gpsLat;
      double? gpsLng;
      try {
        String query = '';
        try {
          Position? position = await Geolocator.getLastKnownPosition();
          position ??= await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.medium,
            timeLimit: const Duration(seconds: 4),
          );
          gpsLat = position.latitude;
          gpsLng = position.longitude;
          lastUserLat.value = gpsLat;
          lastUserLng.value = gpsLng;
          query = '?lat=$gpsLat&lng=$gpsLng&limit=12';
        } catch (_) {}

        final recRes = await ApiClient.get('/user/home/recommended-nearby$query');
        if (recRes.statusCode == 200) {
          recommendedNearbyMenus.value = json.decode(recRes.body)['data'] ?? [];
        } else {
          recommendedNearbyMenus.clear();
        }
      } catch (e) {
        recommendedNearbyMenus.clear();
      }

      // 7b. Ambil Menu Jastip Kuliner Langsung (dalam radius kunci Admin)
      try {
        String jkQuery = '';
        if (gpsLat != null && gpsLng != null && gpsLat != 0 && gpsLng != 0) {
          jkQuery = '?lat=$gpsLat&lng=$gpsLng';
        }
        final jkMenuRes = await ApiClient.get('/user/titip/kuliner-menus$jkQuery');
        if (jkMenuRes.statusCode == 200) {
          final jkBody = json.decode(jkMenuRes.body);
          if (jkBody['meta'] is Map) {
            jastipKulinerEnabled.value = jkBody['meta']['enabled'] == true;
            jastipKulinerRadiusKm.value = double.tryParse((jkBody['meta']['radius_km'] ?? 4.0).toString()) ?? 4.0;
          }
          final rawList = jkBody['data'];
          if (rawList is List) {
            jastipKulinerMenus.value = rawList
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          } else {
            jastipKulinerMenus.clear();
          }
        } else {
          // Fallback aman bila endpoint baru belum di-deploy di server
          final fallbackRes = await ApiClient.get('/user/titip/places?kuliner_only=1${jkQuery.isNotEmpty ? '&${jkQuery.substring(1)}' : ''}');
          if (fallbackRes.statusCode == 200) {
            final fBody = json.decode(fallbackRes.body);
            if (fBody['meta'] is Map) {
              jastipKulinerEnabled.value = fBody['meta']['enabled'] == true;
              jastipKulinerRadiusKm.value = double.tryParse((fBody['meta']['radius_km'] ?? 4.0).toString()) ?? 4.0;
            }
            final fList = fBody['data'];
            if (fList is List) {
              jastipKulinerMenus.value = fList
                  .whereType<Map>()
                  .where((e) => e['is_jastip_kuliner'] == true)
                  .map((e) => {
                        'id': 0,
                        'name': e['name'],
                        'price': 0,
                        'price_type': 'unknown',
                        'price_label': 'Order manual',
                        'photo_url': e['photo_url'] ?? '',
                        'is_manual_place': true,
                        'place_id': e['id'],
                        'place_name': e['name'],
                        'place_address': e['address'] ?? '',
                        'contact_phone': e['contact_phone'] ?? '',
                        'latitude': e['latitude'] ?? 0,
                        'longitude': e['longitude'] ?? 0,
                        'distance_km': e['distance_km'],
                        'open_time': e['open_time'] ?? '08:00',
                        'close_time': e['close_time'] ?? '22:00',
                        'is_likely_open': e['is_likely_open'] ?? true,
                        'open_warning': e['open_warning'] ?? '',
                      })
                  .toList();
            } else {
              jastipKulinerMenus.clear();
            }
          } else {
            jastipKulinerMenus.clear();
          }
        }
      } catch (_) {
        jastipKulinerMenus.clear();
      }

      // 8. Cek Status Layanan Mai School (Antar Jemput Anak)
      try {
        final schoolRes = await ApiClient.get('/user/school/status');
        if (schoolRes.statusCode == 200) {
          final data = json.decode(schoolRes.body)['data'];
          schoolFeatureStatus.value = data['feature_status'] ?? 'disabled';
        }
      } catch (_) {}
    } catch (e) {
      // Handle error
    } finally {
      isLoading.value = false;
    }
    
    // Cek pesanan aktif di background setelah data home dimuat
    checkActiveOrder();
  }

  void startActiveOrderPolling() {
    _activeOrderTimer?.cancel();
    checkActiveOrder();
    _activeOrderTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      checkActiveOrder();
    });
  }

  Future<void> checkActiveOrder() async {
    // Jangan lakukan pengecekan pesanan aktif jika user tidak dalam kondisi logged in
    if (Get.isRegistered<AuthController>() && !Get.find<AuthController>().isLogged.value) {
      _activeOrderTimer?.cancel();
      allActiveOrders.clear();
      activeRideOrder.value = null;
      activeFoodOrder.value = null;
      return;
    }
    try {
      final results = await Future.wait([
        ApiClient.get('/user/orders/active?all=1'),
        ApiClient.get('/user/food/active?all=1'),
      ]);

      final rideRes = results[0];
      final foodRes = results[1];
      List<dynamic> combinedList = [];

      // 1. Cek Pesanan Ride / Mobil / Send / Titip
      if (rideRes.statusCode == 200) {
        var body = jsonDecode(rideRes.body);
        if (body['data'] is List) {
          for (var item in body['data']) {
            item['order_family'] = 'ride';
            combinedList.add(item);
          }
          activeRideOrder.value = (body['data'] as List).isNotEmpty ? body['data'][0] : null;
        } else if (body['data'] != null) {
          body['data']['order_family'] = 'ride';
          combinedList.add(body['data']);
          activeRideOrder.value = body['data'];
        } else {
          activeRideOrder.value = null;
        }
      } else if (rideRes.statusCode == 404) {
        activeRideOrder.value = null;
      }

      // 2. Cek Pesanan Food (Makanan)
      if (foodRes.statusCode == 200) {
        var body = jsonDecode(foodRes.body);
        if (body['data'] is List) {
          for (var item in body['data']) {
            item['order_family'] = 'food';
            combinedList.add(item);
          }
          activeFoodOrder.value = (body['data'] as List).isNotEmpty ? body['data'][0] : null;
        } else if (body['data'] != null) {
          body['data']['order_family'] = 'food';
          combinedList.add(body['data']);
          activeFoodOrder.value = body['data'];
        } else {
          activeFoodOrder.value = null;
        }
      } else if (foodRes.statusCode == 404) {
        activeFoodOrder.value = null;
      }

      allActiveOrders.value = combinedList;
      for (final item in combinedList) {
        if (item is Map) {
          OrderSoundService.onOrderStatusObserved(
            family: (item['order_family'] ?? 'ride').toString(),
            orderId: (item['id'] ?? '').toString(),
            status: (item['status'] ?? '').toString(),
          );
        }
      }
      _checkProximityAlertsForActiveOrders();
    } catch (e) {
      // Sinyal tersendat/timeout: Jangan reset state, pertahankan kartu agar tidak hilang tiba-tiba
      debugPrint('checkActiveOrder network glitch: $e');
    }
  }

  /// Pengecekan Peringatan Suara Jarak Dekat Kurir (<= 100 Meter)
  void _checkProximityAlertsForActiveOrders() {
    // 1. Cek Pesanan Food / Mart (dekat toko/warung saat menjemput & dekat rumah pelanggan saat mengantar)
    final fo = activeFoodOrder.value;
    if (fo != null) {
      final String st = (fo['status'] ?? '').toString().toLowerCase();
      final dLat = double.tryParse(fo['driver_lat']?.toString() ?? '');
      final dLng = double.tryParse(fo['driver_lng']?.toString() ?? '');
      if (dLat != null && dLng != null) {
        if (['accepted', 'driver_assigned'].contains(st)) {
          final mLat = double.tryParse(fo['merchant_lat']?.toString() ?? '');
          final mLng = double.tryParse(fo['merchant_lng']?.toString() ?? '');
          if (mLat != null && mLng != null) {
            ProximityAlertService.checkAndTriggerProximityAlert(
              orderId: fo['id'].toString(),
              orderType: (fo['order_type'] ?? 'food').toString(),
              driverLat: dLat,
              driverLng: dLng,
              targetLat: mLat,
              targetLng: mLng,
              phase: 'pickup',
              driverName: fo['driver_name'],
              driverPlate: fo['driver_vehicle_plate'] ?? fo['vehicle_plate'],
            );
          }
        } else if (['delivering', 'in_progress'].contains(st)) {
          final tLat = double.tryParse(fo['delivery_lat']?.toString() ?? '');
          final tLng = double.tryParse(fo['delivery_lng']?.toString() ?? '');
          if (tLat != null && tLng != null) {
            ProximityAlertService.checkAndTriggerProximityAlert(
              orderId: fo['id'].toString(),
              orderType: (fo['order_type'] ?? 'food').toString(),
              driverLat: dLat,
              driverLng: dLng,
              targetLat: tLat,
              targetLng: tLng,
              phase: 'dropoff',
              driverName: fo['driver_name'],
              driverPlate: fo['driver_vehicle_plate'] ?? fo['vehicle_plate'],
            );
          }
        }
      }
    }

    // 2. Cek Pesanan Ride / Delivery / Titip
    final ro = activeRideOrder.value;
    if (ro != null) {
      final String st = (ro['status'] ?? '').toString().toLowerCase();
      double? targetLat;
      double? targetLng;
      if (st == 'accepted') {
        targetLat = double.tryParse(ro['pickup_lat']?.toString() ?? '');
        targetLng = double.tryParse(ro['pickup_lng']?.toString() ?? '');
      } else if (['in_progress', 'on_trip'].contains(st)) {
        targetLat = double.tryParse(ro['dropoff_lat']?.toString() ?? '');
        targetLng = double.tryParse(ro['dropoff_lng']?.toString() ?? '');
      }

      final dLat = double.tryParse(ro['driver_lat']?.toString() ?? '');
      final dLng = double.tryParse(ro['driver_lng']?.toString() ?? '');

      if (targetLat != null && targetLng != null && dLat != null && dLng != null) {
        ProximityAlertService.checkAndTriggerProximityAlert(
          orderId: ro['id'].toString(),
          orderType: (ro['service_type'] ?? 'ride').toString(),
          driverLat: dLat,
          driverLng: dLng,
          targetLat: targetLat,
          targetLng: targetLng,
          phase: st == 'accepted' ? 'pickup' : 'dropoff',
          driverName: ro['driver_name'],
          driverPlate: ro['vehicle_plate'],
        );
      }
    }
  }

  Future<void> checkDailyReward({bool isManual = false}) async {
    if (Get.isRegistered<AuthController>() && !Get.find<AuthController>().isLogged.value) {
      if (isManual) {
        Get.toNamed('/login');
        Get.snackbar(
          'Perlu Masuk',
          'Silakan masuk atau daftar terlebih dahulu untuk mengklaim koin',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.black87,
          colorText: Colors.white,
          margin: const EdgeInsets.all(16),
        );
      }
      return;
    }
    // Jangan periksa daily reward jika user adalah tamu (belum login)
    if (Get.isRegistered<AuthController>() && !Get.find<AuthController>().isLogged.value) {
      if (isManual) {
        Get.toNamed('/login');
      }
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final todayStr = DateTime.now().toIso8601String().substring(0, 10);
      final lastPromptedDate = prefs.getString('daily_reward_prompted_date');

      // Jika auto-check saat buka aplikasi dan sudah pernah dicek/dimunculkan hari ini, jangan ganggu pengguna
      if (!isManual && lastPromptedDate == todayStr) {
        return;
      }

      final response = await ApiClient.get('/user/daily-reward');
      if (response.statusCode == 200) {
        var body = jsonDecode(response.body);

        // Hanya tampilkan popup hadiah jika benar-benar berhasil mengklaim koin baru hari ini
        if (body['status'] == 200 || body['koin_added'] != null) {
          await prefs.setString('daily_reward_prompted_date', todayStr);
          Get.defaultDialog(
            title: '🎉 Hadiah Harian! 🎉',
            middleText: body['message'] ?? 'Selamat! Anda mendapatkan 10 koin gratis hari ini!',
            confirm: ElevatedButton(
              onPressed: () => Get.back(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryNavy,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Klaim Koin'),
            ),
            barrierDismissible: false,
          );
          final authController = Get.find<AuthController>();
          authController.fetchProfile();
        } else {
          // Sudah pernah klaim hari ini
          await prefs.setString('daily_reward_prompted_date', todayStr);
          if (isManual) {
            Get.snackbar(
              'Info Koin Harian',
              body['message'] ?? 'Anda sudah mengklaim hadiah harian hari ini. Kembali lagi besok ya!',
              snackPosition: SnackPosition.TOP,
              backgroundColor: Colors.amber.shade800,
              colorText: Colors.white,
              duration: const Duration(seconds: 3),
            );
          }
        }
      } else {
        // Status code != 200 (misal 400 'Sudah klaim hari ini')
        await prefs.setString('daily_reward_prompted_date', todayStr);
        if (isManual) {
          try {
            var body = jsonDecode(response.body);
            Get.snackbar(
              'Info Koin Harian',
              body['message'] ?? 'Anda sudah mengklaim hadiah harian hari ini. Kembali lagi besok ya!',
              snackPosition: SnackPosition.TOP,
              backgroundColor: Colors.amber.shade800,
              colorText: Colors.white,
              duration: const Duration(seconds: 3),
            );
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('Gagal cek hadiah harian: $e');
    }
  }
}
