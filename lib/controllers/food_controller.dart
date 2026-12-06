import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import '../core/api_client.dart';
import '../core/favorite_merchants_helper.dart';
import '../core/order_sound_service.dart';
import '../core/payment_pref_helper.dart';
import '../core/saved_places_helper.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import '../core/utils.dart';
import 'auth_controller.dart';
import 'home_controller.dart';
import '../views/wallet/insufficient_balance_sheet.dart';
import '../widgets/long_distance_warning_dialog.dart';

class FoodController extends GetxController {
  var isLoading = false.obs;
  var merchants = [].obs;
  var favoriteMerchantIds = <int>{}.obs;
  var showFavoritesOnly = false.obs;
  
  var paymentMethod = 'cash'.obs;
  
  var merchantDetail = {}.obs;
  var merchantMenus = [].obs;
  
  // Cart state
  var cart = [].obs;
  var currentMerchantId = ''.obs;
  var currentMerchantName = ''.obs;

  // Delivery state
  var deliveryAddress = ''.obs;
  var deliveryAddressDetail = ''.obs;
  var deliveryLat = 0.0.obs;
  var deliveryLng = 0.0.obs;
  var deliveryDistance = 0.0.obs;

  // Search state
  var searchQuery = ''.obs;
  var searchCategory = 'Semua'.obs;
  var searchMenus = <dynamic>[].obs;
  var searchMerchants = <dynamic>[].obs;
  var isSearching = false.obs;

  Future<void> searchFood({String? query, String? category}) async {
    if (query != null) searchQuery.value = query;
    if (category != null) searchCategory.value = category;

    String q = searchQuery.value.trim();
    String cat = searchCategory.value.trim();

    if (q.isEmpty && (cat.isEmpty || cat == 'Semua')) {
      searchMenus.clear();
      searchMerchants.clear();
      return;
    }

    isSearching.value = true;
    try {
      String queryParam = '?q=${Uri.encodeComponent(q)}&category=${Uri.encodeComponent(cat)}';
      try {
        Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
        queryParam += '&lat=${position.latitude}&lng=${position.longitude}';
      } catch (_) {}

      final response = await ApiClient.get('/user/food/search$queryParam');
      if (response.statusCode == 200) {
        var res = json.decode(response.body);
        if (res['data'] != null) {
          searchMenus.value = res['data']['menus'] ?? [];
          searchMerchants.value = res['data']['merchants'] ?? [];
        }
      }
    } catch (e) {
      // Error handling
    } finally {
      isSearching.value = false;
    }
  }

  void clearSearch() {
    searchQuery.value = '';
    searchCategory.value = 'Semua';
    searchMenus.clear();
    searchMerchants.clear();
  }

  @override
  void onInit() {
    super.onInit();
    _loadPreferredPayment();
    loadFavorites();
    fetchSettings();
    fetchMerchants();
  }

  Future<void> loadFavorites() async {
    final ids = await FavoriteMerchantsHelper.loadIds(isMart: false);
    favoriteMerchantIds.assignAll(ids);
  }

  bool isMerchantFavorite(dynamic rawId) {
    final id = int.tryParse(rawId?.toString() ?? '') ?? 0;
    return id > 0 && favoriteMerchantIds.contains(id);
  }

  Future<void> toggleMerchantFavorite(dynamic rawId, {String? merchantName}) async {
    final id = int.tryParse(rawId?.toString() ?? '') ?? 0;
    if (id <= 0) return;
    final wasFav = favoriteMerchantIds.contains(id);
    final updated = await FavoriteMerchantsHelper.toggle(isMart: false, merchantId: id);
    favoriteMerchantIds.assignAll(updated);
    if (merchantName != null && merchantName.isNotEmpty) {
      Get.snackbar(
        wasFav ? 'Dihapus dari Favorit' : 'Disimpan ke Favorit ❤️',
        wasFav ? '$merchantName dihapus dari daftar favorit.' : '$merchantName ditambahkan ke daftar favorit.',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 2),
        backgroundColor: wasFav ? Colors.grey.shade800 : Colors.pink.shade600,
        colorText: Colors.white,
      );
    }
  }

  List<dynamic> get displayedMerchants {
    if (!showFavoritesOnly.value) return merchants;
    return merchants.where((m) => isMerchantFavorite(m['id'])).toList();
  }

  Future<void> _loadPreferredPayment() async {
    final pref = await PaymentPrefHelper.load(allowSplit: true);
    if (pref == 'qris' && !isQrisActive.value) {
      paymentMethod.value = 'cash';
    } else {
      paymentMethod.value = pref;
    }
  }

  var foodBaseFare = 5000.obs;
  var foodPerKmFare = 2000.obs;
  var foodBaseDistance = 3.0.obs;

  var foodCarBaseFare = 12000.obs;
  var foodCarPerKmFare = 4000.obs;
  var foodCarBaseDistance = 3.0.obs;

  var foodServiceFee = 0.obs;
  var isQrisActive = true.obs;
  var qrisMaintenanceMessage = 'Metode pembayaran QRIS sedang dalam pemeliharaan sementara. Silakan gunakan metode Tunai atau Mai-Pay.'.obs;

  var selectedVehicleType = 'motor'.obs; // 'motor' or 'mobil'

  int calculateDeliveryFee(String vehicleType) {
    double distance = deliveryDistance.value;
    if (vehicleType == 'mobil') {
      if (distance <= foodCarBaseDistance.value) {
        return foodCarBaseFare.value;
      } else {
        double extraDistance = distance - foodCarBaseDistance.value;
        return foodCarBaseFare.value + (extraDistance * foodCarPerKmFare.value).ceil();
      }
    } else {
      if (distance <= foodBaseDistance.value) {
        return foodBaseFare.value;
      } else {
        double extraDistance = distance - foodBaseDistance.value;
        return foodBaseFare.value + (extraDistance * foodPerKmFare.value).ceil();
      }
    }
  }

  int get currentDeliveryFee => calculateDeliveryFee(selectedVehicleType.value);

  Future<void> fetchSettings() async {
    try {
      final response = await ApiClient.get('/settings');
      if (response.statusCode == 200) {
        var body = json.decode(response.body);
        if (body['data'] != null) {
          foodBaseFare.value = body['data']['food_base_fare'] ?? 5000;
          foodPerKmFare.value = body['data']['food_per_km_fare'] ?? 2000;
          foodBaseDistance.value = (body['data']['food_base_fare_distance'] ?? 3.0).toDouble();

          foodCarBaseFare.value = body['data']['food_car_base_fare'] ?? 12000;
          foodCarPerKmFare.value = body['data']['food_car_per_km_fare'] ?? 4000;
          foodCarBaseDistance.value = (body['data']['food_car_base_distance'] ?? 3.0).toDouble();

          foodServiceFee.value = int.tryParse(body['data']['food_service_fee']?.toString() ?? '0') ?? 0;

          if (body['data']['qris_food_active'] != null || body['data']['qris_active'] != null) {
            isQrisActive.value = (body['data']['qris_food_active'] ?? body['data']['qris_active']).toString() == '1' ||
                (body['data']['qris_food_active'] ?? body['data']['qris_active']) == true;
          }
          if (body['data']['qris_maintenance_message'] != null && body['data']['qris_maintenance_message'].toString().isNotEmpty) {
            qrisMaintenanceMessage.value = body['data']['qris_maintenance_message'].toString();
          }

          if (paymentMethod.value == 'qris' && !isQrisActive.value) {
            paymentMethod.value = 'cash';
          }
        }
      }
    } catch (e) {
      print('Gagal memuat pengaturan food: $e');
    }
  }

  var bestSellerMenus = [].obs;
  var newMenus = [].obs;

  Future<void> fetchNewMenus() async {
    try {
      final res = await ApiClient.get('/user/food/latest-menus?limit=15');
      if (res.statusCode == 200) {
        final data = (json.decode(res.body)['data'] ?? []) as List;
        newMenus.value = data;
      }
    } catch (_) {}
  }

  Future<void> fetchMerchants() async {
    isLoading.value = true;
    try {
      // Set default delivery address if empty (fallback to user's location)
      if (deliveryAddress.value.isEmpty) {
        deliveryAddress.value = "Pilih Lokasi Pengantaran...";
      }
      
      String query = '';
      try {
        Position? position = await Geolocator.getLastKnownPosition();
        position ??= await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 4),
        );
        query = '?lat=${position.latitude}&lng=${position.longitude}';
      } catch (e) {
        print('Location not available for sorting: $e');
      }

      final response = await ApiClient.get('/user/food/merchants$query');
      if (response.statusCode == 200) {
        var data = json.decode(response.body);
        merchants.value = data['data'];
      }

      // Ambil Menu Terlaris untuk tampilan MaiFood (Khusus kuliner restoran)
      try {
        final bsRes = await ApiClient.get('/user/home/best-sellers?type=food');
        if (bsRes.statusCode == 200) {
          final data = (json.decode(bsRes.body)['data'] ?? []) as List;
          bestSellerMenus.value = data.where((m) => (m['merchant_type'] ?? 'food') != 'mart').toList();
        }
      } catch (_) {}

      // Ambil Menu Baru Terupload untuk tampilan MaiFood (prioritaskan resto terdekat)
      try {
        final newQuery = query.isNotEmpty ? '$query&limit=15' : '?limit=15';
        final newRes = await ApiClient.get('/user/food/latest-menus$newQuery');
        if (newRes.statusCode == 200) {
          final data = (json.decode(newRes.body)['data'] ?? []) as List;
          newMenus.value = data;
        }
      } catch (_) {}
    } catch (e) {
      Get.snackbar('Error', 'Gagal memuat daftar restoran');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> fetchMerchantDetail(int merchantId) async {
    currentMerchantId.value = merchantId.toString();
    isLoading.value = true;
    try {
      final response = await ApiClient.get('/user/food/merchant/$merchantId');
      if (response.statusCode == 200) {
        var data = json.decode(response.body);
        if (data['data'] != null) {
          merchantDetail.value = Map<String, dynamic>.from(data['data']);
          merchantMenus.value = data['data']['menus'] ?? [];
        }
      } else {
        Get.snackbar('Perhatian', 'Restoran tidak ditemukan atau sedang offline',
            snackPosition: SnackPosition.BOTTOM, duration: const Duration(seconds: 3));
      }
    } catch (e) {
      Get.snackbar('Koneksi Gagal', 'Gagal memuat detail restoran. Silakan coba lagi.',
          snackPosition: SnackPosition.BOTTOM, duration: const Duration(seconds: 3));
    } finally {
      isLoading.value = false;
    }
  }

  int getMenuCartQuantity(dynamic menuId) {
    if (menuId == null) return 0;
    String idStr = menuId.toString();
    for (var item in cart) {
      if (item['menu_id'].toString() == idStr) {
        return (item['quantity'] as int?) ?? 0;
      }
    }
    return 0;
  }

  void addToCart(Map menu, int quantity, String notes) {
    String mId = (merchantDetail['id'] ?? menu['merchant_id'] ?? '').toString();
    String mName = (merchantDetail['name'] ?? menu['merchant_name'] ?? 'Restoran').toString();
    if (cart.isNotEmpty && currentMerchantId.value.isNotEmpty && currentMerchantId.value != mId) {
      Get.defaultDialog(
        title: 'Ganti Restoran?',
        titleStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        middleText: 'Keranjang Anda berisi pesanan dari restoran lain. Hapus dan ganti dengan pesanan dari $mName?',
        textConfirm: 'Ya, Ganti',
        textCancel: 'Batal',
        confirmTextColor: Colors.white,
        buttonColor: Colors.deepOrange,
        onConfirm: () {
          cart.clear();
          currentMerchantId.value = mId;
          currentMerchantName.value = mName;
          _addItemToCart(menu, quantity, notes);
          Get.back();
        }
      );
    } else {
      currentMerchantId.value = mId;
      currentMerchantName.value = mName;
      _addItemToCart(menu, quantity, notes);
    }
  }

  void addToCartFromSearch(Map menu, {int quantity = 1, String notes = '', VoidCallback? onSuccess}) {
    String mId = (menu['merchant_id'] ?? merchantDetail['id'] ?? '').toString();
    String mName = (menu['merchant_name'] ?? merchantDetail['name'] ?? 'Restoran').toString();

    if (cart.isNotEmpty && currentMerchantId.value.isNotEmpty && currentMerchantId.value != mId) {
      Get.defaultDialog(
        title: 'Ganti Restoran?',
        titleStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        middleText: 'Keranjangmu saat ini berisi pesanan dari ${currentMerchantName.value.isNotEmpty ? currentMerchantName.value : 'toko lain'}. Hapus dan buat pesanan baru dari $mName?',
        textConfirm: 'Ya, Ganti',
        textCancel: 'Batal',
        confirmTextColor: Colors.white,
        buttonColor: Colors.deepOrange,
        onConfirm: () {
          cart.clear();
          currentMerchantId.value = mId;
          currentMerchantName.value = mName;
          if (mId.isNotEmpty) fetchMerchantDetail(int.parse(mId));
          _addItemToCart(menu, quantity, notes);
          Get.back();
          onSuccess?.call();
        }
      );
    } else {
      currentMerchantId.value = mId;
      currentMerchantName.value = mName;
      if (mId.isNotEmpty && (merchantDetail.isEmpty || merchantDetail['id'].toString() != mId)) {
        fetchMerchantDetail(int.parse(mId));
      }
      _addItemToCart(menu, quantity, notes);
      onSuccess?.call();
    }
  }

  void updateCartQuantityByMenuId(dynamic menuId, int delta) {
    if (menuId == null) return;
    String idStr = menuId.toString();
    int idx = cart.indexWhere((item) => item['menu_id'].toString() == idStr);
    if (idx >= 0) {
      var item = Map<String, dynamic>.from(cart[idx]);
      int newQty = (item['quantity'] as int) + delta;
      if (newQty <= 0) {
        cart.removeAt(idx);
        if (cart.isEmpty) {
          currentMerchantId.value = '';
          currentMerchantName.value = '';
        }
      } else {
        item['quantity'] = newQty;
        cart[idx] = item;
      }
    }
  }

  void setCartItemQuantity(dynamic menuId, int quantity, {String? notes}) {
    if (menuId == null) return;
    String idStr = menuId.toString();
    int idx = cart.indexWhere((item) => item['menu_id'].toString() == idStr);
    if (idx >= 0) {
      if (quantity <= 0) {
        cart.removeAt(idx);
        if (cart.isEmpty) {
          currentMerchantId.value = '';
          currentMerchantName.value = '';
        }
      } else {
        var item = Map<String, dynamic>.from(cart[idx]);
        item['quantity'] = quantity;
        if (notes != null) item['notes'] = notes;
        cart[idx] = item;
      }
    }
  }

  void removeCartItemByMenuId(dynamic menuId) {
    if (menuId == null) return;
    String idStr = menuId.toString();
    int idx = cart.indexWhere((item) => item['menu_id'].toString() == idStr);
    if (idx >= 0) {
      cart.removeAt(idx);
      if (cart.isEmpty) {
        currentMerchantId.value = '';
        currentMerchantName.value = '';
      }
    }
  }

  int get totalCartQuantity {
    int total = 0;
    for (var item in cart) {
      total += (item['quantity'] as int?) ?? 0;
    }
    return total;
  }

  var appliedPromo = Rxn<Map<String, dynamic>>();

  void applyPromo(Map<String, dynamic> promo) {
    appliedPromo.value = promo;
    Get.snackbar(
      '🎉 Promo Berhasil Digunakan!',
      'Hemat hingga ${Formatter.currency(discountAmount)} untuk pesanan ini',
      backgroundColor: Colors.green.shade700,
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      duration: const Duration(seconds: 3),
      icon: const Icon(Icons.check_circle, color: Colors.white),
    );
  }

  void removePromo() {
    appliedPromo.value = null;
    Get.snackbar('Promo Dibatalkan', 'Voucher potongan harga telah dilepas');
  }

  int get discountAmount {
    if (appliedPromo.value == null) return 0;
    var p = appliedPromo.value!;
    String code = (p['code'] ?? '').toString().toUpperCase();
    if (code == 'MAIPERTAMA') {
      return (cartTotal * 0.5).round().clamp(0, 15000);
    } else if (code == 'GRATISONGKIR') {
      return currentDeliveryFee.clamp(0, 8000);
    } else if (code == 'HEMAT30') {
      return (cartTotal * 0.3).round().clamp(0, 12000);
    } else if (p['discount_type'] == 'percent') {
      int pct = int.tryParse(p['discount_amount'].toString()) ?? 10;
      return (cartTotal * (pct / 100)).round();
    } else {
      return int.tryParse(p['discount_amount'].toString()) ?? 0;
    }
  }

  int get finalTotal {
    int total = (cartTotal + currentDeliveryFee + foodServiceFee.value) - discountAmount;
    return total < 0 ? 0 : total;
  }

  Future<bool> reorderFromHistory(Map<String, dynamic> order) async {
    final int merchantId = int.tryParse((order['merchant_id'] ?? 0).toString()) ?? 0;
    if (merchantId <= 0) {
      Get.snackbar(
        'Tidak Dapat Memesan Ulang',
        'Data restoran untuk pesanan ini tidak tersedia.',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.orange.shade800,
        colorText: Colors.white,
      );
      return false;
    }

    await fetchMerchantDetail(merchantId);
    if (merchantDetail.isEmpty) {
      return false;
    }

    final String mIdStr = merchantId.toString();
    if (cart.isNotEmpty && currentMerchantId.value.isNotEmpty && currentMerchantId.value != mIdStr) {
      bool confirmed = false;
      await Get.defaultDialog(
        title: 'Ganti Keranjang Restoran?',
        titleStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        middleText: 'Keranjang Anda berisi pesanan dari restoran lain. Ganti dengan pesanan ulang dari ${merchantDetail['name'] ?? 'restoran ini'}?',
        textConfirm: 'Ya, Ganti',
        textCancel: 'Batal',
        confirmTextColor: Colors.white,
        buttonColor: Colors.deepOrange,
        onConfirm: () {
          confirmed = true;
          Get.back();
        },
      );
      if (!confirmed) return false;
    }

    cart.clear();
    currentMerchantId.value = mIdStr;
    currentMerchantName.value = (merchantDetail['name'] ?? order['merchant_name'] ?? 'Restoran').toString();

    final List<dynamic> oldItems = (order['items'] is List) ? List<dynamic>.from(order['items']) : [];
    int addedCount = 0;
    final List<String> unavailableItems = [];

    for (final rawOld in oldItems) {
      if (rawOld is! Map) continue;
      final String oldMenuId = (rawOld['menu_id'] ?? '').toString();
      final String oldName = (rawOld['menu_name'] ?? rawOld['name'] ?? '').toString().trim();
      final int qty = (int.tryParse((rawOld['quantity'] ?? rawOld['qty'] ?? '1').toString()) ?? 1).clamp(1, 99);
      final String itemNotes = (rawOld['notes'] ?? '').toString();

      Map? matched;
      for (final m in merchantMenus) {
        if (m is Map && oldMenuId.isNotEmpty && m['id'].toString() == oldMenuId) {
          matched = m;
          break;
        }
      }
      if (matched == null && oldName.isNotEmpty) {
        for (final m in merchantMenus) {
          if (m is Map && (m['name'] ?? '').toString().trim().toLowerCase() == oldName.toLowerCase()) {
            matched = m;
            break;
          }
        }
      }

      if (matched != null) {
        final avail = matched['is_available'];
        final bool isAvail = avail == null || avail == 1 || avail == '1' || avail == true;
        if (isAvail) {
          final double baseP = double.tryParse((matched['price'] ?? 0).toString()) ?? 0.0;
          final double discP = double.tryParse((matched['discount_price'] ?? 0).toString()) ?? 0.0;
          final double activePrice = discP > 0 ? discP : baseP;
          final int existingIdx = cart.indexWhere((c) => c['menu_id'].toString() == matched!['id'].toString());
          if (existingIdx >= 0) {
            final updated = Map<String, dynamic>.from(cart[existingIdx]);
            updated['quantity'] = (updated['quantity'] as int) + qty;
            cart[existingIdx] = updated;
          } else {
            cart.add({
              'menu_id': matched['id'],
              'name': matched['name'],
              'price': activePrice,
              'original_price': baseP,
              'quantity': qty,
              'notes': itemNotes,
              'photo': matched['photo'],
            });
          }
          addedCount++;
          continue;
        }
      }
      if (oldName.isNotEmpty) unavailableItems.add(oldName);
    }

    final double dLat = double.tryParse((order['delivery_lat'] ?? 0).toString()) ?? 0.0;
    final double dLng = double.tryParse((order['delivery_lng'] ?? 0).toString()) ?? 0.0;
    final String dAddr = (order['dropoff_address'] ?? '').toString();
    if (dLat != 0.0 && dLng != 0.0 && dAddr.isNotEmpty) {
      setDeliveryLocation(dAddr, dLat, dLng);
      deliveryAddressDetail.value = (order['delivery_address_detail'] ?? '').toString();
    }

    if (addedCount > 0) {
      final extra = unavailableItems.isNotEmpty ? ' (${unavailableItems.length} menu tidak tersedia)' : '';
      Get.snackbar(
        '🛒 Siap Dipesan Ulang',
        '$addedCount menu ditambahkan ke keranjang$extra. Cek keranjang untuk lanjut checkout.',
        backgroundColor: Colors.green.shade800,
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.all(12),
        borderRadius: 12,
      );
    } else {
      Get.snackbar(
        'Menu Sebelumnya Tidak Tersedia',
        'Menu dari pesanan lama sedang kosong/tidak aktif. Silakan pilih menu lain di restoran ini.',
        backgroundColor: Colors.orange.shade800,
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.all(12),
        borderRadius: 12,
      );
    }
    return true;
  }

  void _addItemToCart(Map menu, int quantity, String notes) {
    double activePrice = (menu['discount_price'] != null && double.tryParse(menu['discount_price'].toString()) != null && double.parse(menu['discount_price'].toString()) > 0)
        ? double.parse(menu['discount_price'].toString())
        : double.parse(menu['price'].toString());

    // Check if already in cart
    int index = cart.indexWhere((item) => item['menu_id'].toString() == menu['id'].toString());
    if (index >= 0) {
      var item = Map<String, dynamic>.from(cart[index]);
      item['quantity'] += quantity;
      item['price'] = activePrice;
      if (notes.isNotEmpty) item['notes'] = notes;
      cart[index] = item;
    } else {
      cart.add({
        'menu_id': menu['id'],
        'name': menu['name'],
        'price': activePrice,
        'original_price': double.parse(menu['price'].toString()),
        'quantity': quantity,
        'notes': notes,
        'photo': menu['photo'],
      });
    }
    Get.snackbar(
      '🛒 Keranjang',
      '${menu['name']} ditambahkan ke keranjang!',
      backgroundColor: Colors.green.shade800,
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      duration: const Duration(seconds: 2),
      margin: const EdgeInsets.all(12),
      borderRadius: 12,
    );
  }
  
  void removeFromCart(int index) {
    cart.removeAt(index);
    if (cart.isEmpty) currentMerchantId.value = '';
  }

  void setDeliveryLocation(String address, double lat, double lng) {
    deliveryAddress.value = address;
    deliveryLat.value = lat;
    deliveryLng.value = lng;
    
    // Calculate distance to merchant if we have merchant coords
    if (merchantDetail.isNotEmpty && merchantDetail['latitude'] != null) {
      double mLat = double.parse(merchantDetail['latitude'].toString());
      double mLng = double.parse(merchantDetail['longitude'].toString());
      
      // Calculate direct distance dengan faktor belokan jalan raya
      double distMeters = Geolocator.distanceBetween(lat, lng, mLat, mLng);
      deliveryDistance.value = (distMeters * 1.2) / 1000.0;
      if (deliveryDistance.value < 0.1) deliveryDistance.value = 0.1;
      
      // Sinkronkan rute jalan raya riil via Google Directions
      _calculateRealRoadDistanceAsync(mLat, mLng, lat, lng);
    }
  }

  Future<void> _calculateRealRoadDistanceAsync(double origLat, double origLng, double destLat, double destLng) async {
    try {
      const apiKey = 'AIzaSyBWbn_419MiSm_i__nTTX4HIANLmkXuNw4';
      final url = 'https://maps.googleapis.com/maps/api/directions/json?origin=$origLat,$origLng&destination=$destLat,$destLng&mode=driving&key=$apiKey';
      final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['routes'] != null && (data['routes'] as List).isNotEmpty) {
          final legs = data['routes'][0]['legs'];
          if (legs != null && (legs as List).isNotEmpty && legs[0]['distance'] != null) {
            double meters = (legs[0]['distance']['value'] as num).toDouble();
            double km = (meters / 1000.0);
            if (km > 0.1) {
              deliveryDistance.value = double.parse(km.toStringAsFixed(1));
            }
          }
        }
      }
    } catch (_) {}
  }

  int get cartTotal {
    int total = 0;
    for (var item in cart) {
      total += double.parse(item['price'].toString()).toInt() * (item['quantity'] as int);
    }
    return total;
  }

  Future<bool> checkoutOrder(String address, double lat, double lng, double distance, String paymentMethod) async {
    final authController = Get.find<AuthController>();
    // Intercept jika user belum login
    if (!authController.isLogged.value) {
      Get.toNamed('/login');
      Get.snackbar(
        'Perlu Masuk',
        'Silakan masuk atau daftar terlebih dahulu untuk melanjutkan pesanan',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.black87,
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
      );
      return false;
    }

    // Cek saldo jika menggunakan Mai-Pay (Penuh atau Split Ongkir)
    if (paymentMethod == 'maipay') {
      final authController = Get.find<AuthController>();
      double currentBalance = double.tryParse(authController.userData['balance']?.toString() ?? '0') ?? 0;
      double totalAmount = finalTotal.toDouble();
      if (currentBalance < totalAmount) {
        InsufficientBalanceSheet.show(
          currentBalance: currentBalance,
          requiredAmount: totalAmount,
          onPayCash: () {
            this.paymentMethod.value = 'cash';
            checkoutOrder(address, lat, lng, distance, 'cash');
          },
        );
        return false;
      }
    } else if (paymentMethod == 'split_delivery_maipay') {
      final authController = Get.find<AuthController>();
      double currentBalance = double.tryParse(authController.userData['balance']?.toString() ?? '0') ?? 0;
      double deliveryAmount = calculateDeliveryFee(selectedVehicleType.value).toDouble();
      if (currentBalance < deliveryAmount) {
        InsufficientBalanceSheet.show(
          currentBalance: currentBalance,
          requiredAmount: deliveryAmount,
          onPayCash: () {
            this.paymentMethod.value = 'cash';
            checkoutOrder(address, lat, lng, distance, 'cash');
          },
        );
        return false;
      }
    }

    if (paymentMethod == 'qris' && !isQrisActive.value) {
      Get.snackbar(
        'QRIS Sedang Gangguan',
        qrisMaintenanceMessage.value,
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.deepOrange,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
      );
      return false;
    }

    if (distance > 25.0) {
      final confirmed = await confirmLongDistanceOrder(
        distanceKm: distance,
        originAddress: (merchantDetail['name'] ?? currentMerchantName.value).toString(),
        destinationAddress: address,
        estimatedFee: calculateDeliveryFee(selectedVehicleType.value),
      );
      if (!confirmed) return false;
    }

    isLoading.value = true;
    try {
      final int currentFee = calculateDeliveryFee(selectedVehicleType.value);
      final response = await ApiClient.post('/user/food/order', {
        'merchant_id': currentMerchantId.value,
        'delivery_address': address,
        'delivery_lat': lat.toString(),
        'delivery_lng': lng.toString(),
        'distance': distance.toString(),
        'delivery_fee': currentFee.toString(),
        'client_delivery_fee': currentFee.toString(),
        'payment_method': paymentMethod,
        'vehicle_type': selectedVehicleType.value,
        'promo_code': appliedPromo.value?['code'] ?? '',
        'items': json.encode(cart),
      });

      if (response.statusCode == 201 || response.statusCode == 200) {
        await PaymentPrefHelper.save(paymentMethod);
        await SavedPlacesHelper.recordRecentDestination(LatLng(lat, lng), address);
        cart.clear();
        currentMerchantId.value = '';
        appliedPromo.value = null;
        var data = json.decode(response.body);
        final createdId = data['data']?['order_id'];
        if (createdId != null) {
          OrderSoundService.seedOrder('food', createdId.toString(), 'pending');
        }
        if (Get.isRegistered<HomeController>()) {
          Get.find<HomeController>().checkActiveOrder();
        }
        Get.offNamedUntil(
          '/food/tracking',
          (route) => route.isFirst,
          arguments: {
            'order_id': data['data']?['order_id'],
            'qris': data['data']?['qris'],
            'payment_method': data['data']?['payment_method'] ?? paymentMethod,
            'payment_status': data['data']?['payment_status'] ?? (paymentMethod == 'qris' ? 'unpaid' : 'paid'),
          },
        );
        return true;
      } else {
        String msg = 'Gagal membuat pesanan (Kode: ${response.statusCode})';
        try {
          var err = json.decode(response.body);
          if (err is Map && err['message'] != null) {
            msg = err['message'];
          }
        } catch (_) {}

        if (msg.toLowerCase().contains('saldo') && msg.toLowerCase().contains('mencukupi')) {
          final authController = Get.find<AuthController>();
          double currentBalance = double.tryParse(authController.userData['balance']?.toString() ?? '0') ?? 0;
          double requiredAmt = (paymentMethod == 'split_delivery_maipay')
              ? calculateDeliveryFee(selectedVehicleType.value).toDouble()
              : finalTotal.toDouble();
          InsufficientBalanceSheet.show(
            currentBalance: currentBalance,
            requiredAmount: requiredAmt,
            onPayCash: () {
              this.paymentMethod.value = 'cash';
              checkoutOrder(address, lat, lng, distance, 'cash');
            },
          );
        } else {
          Get.snackbar('Error', msg);
        }
        return false;
      }
    } catch (e) {
      debugPrint("Checkout error: $e");
      Get.snackbar('Error Jaringan', 'Terjadi kesalahan: $e');
      return false;
    } finally {
      isLoading.value = false;
    }
  }
}
