import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import '../core/api_client.dart';
import '../core/order_sound_service.dart';
import '../core/saved_places_helper.dart';
import '../core/payment_pref_helper.dart';
import '../core/last_titip_helper.dart';
import '../widgets/long_distance_warning_dialog.dart';
import 'auth_controller.dart';
import 'home_controller.dart';
import '../views/wallet/insufficient_balance_sheet.dart';
import 'dart:math' show atan2, cos, sin, pi, sqrt, asin;
import 'package:flutter/material.dart';

enum OrderState { idle, selectingPickup, selectingDropoff, calculating, ready }

class OrderController extends GetxController {
  final AuthController _authController = Get.find<AuthController>();

  var currentState = OrderState.idle.obs;
  var pickupLocation = const LatLng(-3.421586, 119.342158).obs;
  var dropoffLocation = const LatLng(0, 0).obs;
  var pickupAddress = ''.obs;
  var dropoffAddress = ''.obs;
  var polylines = <PolylineId, Polyline>{}.obs;
  var markers = <MarkerId, Marker>{}.obs;
  var distanceKm = 0.0.obs;
  var durationText = "".obs;
  var price = 0.obs;
  var isLoading = false.obs;
  var notes = ''.obs;
  var selectedVehicle = 'motor'.obs;
  var paymentMethod = 'cash'.obs; // 'cash' or 'maipay'
  
  // Promo
  var appliedPromo = ''.obs;
  var discount = 0.obs;
  int promoAmount = 0;
  String promoType = 'fixed'; // 'fixed' or 'percentage'

  int get originalPrice => price.value + discount.value;
  bool get hasActivePromo => appliedPromo.value.isNotEmpty && appliedPromo.value != 'Tidak Ada' && promoAmount > 0;

  // Multi-Stop (Titik Singgah - Dinamis dari Admin Settings)
  var multiStopEnabled = true.obs;
  var maxStopsAllowed = 3.obs;
  var stopFeeMotor = 2000.obs;
  var stopFeeMobil = 3000.obs;
  var stops = <Map<String, dynamic>>[].obs;

  // Fitur Khusus Driver Perempuan (Akhwat) - Dinamis dari Admin Settings
  var akhwatFeatureEnabled = false.obs;
  var preferFemaleDriver = false.obs;
  var akhwatAvailableCount = 0.obs;
  var isCheckingAkhwat = false.obs;
  var hasCheckedAkhwat = false.obs;

  bool get isSelectedRideOrCar {
    final st = selectedVehicle.value.toLowerCase();
    return st == 'motor' || st == 'car' || st == 'mobil' || st == 'mai_ride' || st == 'mai_car';
  }

  bool _isCarService(String type) {
    final t = type.toLowerCase();
    return t == 'car' || t == 'mobil' || t == 'car_premium' || t == 'mai_car' || t.contains('mobil');
  }

  int perStopFeeForVehicle(String type) {
    if (!multiStopEnabled.value) return 0;
    return _isCarService(type) ? stopFeeMobil.value : stopFeeMotor.value;
  }

  int totalStopFeeForVehicle(String type) {
    if (!multiStopEnabled.value || stops.isEmpty) return 0;
    return stops.length * perStopFeeForVehicle(type);
  }

  bool get canAddMoreStops => multiStopEnabled.value && stops.length < maxStopsAllowed.value;

  void _syncStopMarkers() {
    markers.removeWhere((key, _) => key.value.startsWith('stop_'));
    for (int i = 0; i < stops.length; i++) {
      final s = stops[i];
      final double lat = double.tryParse((s['lat'] ?? 0).toString()) ?? 0.0;
      final double lng = double.tryParse((s['lng'] ?? 0).toString()) ?? 0.0;
      if (lat == 0.0 || lng == 0.0) continue;
      final id = MarkerId('stop_$i');
      markers[id] = Marker(
        markerId: id,
        position: LatLng(lat, lng),
        infoWindow: InfoWindow(
          title: 'Singgah ${i + 1}',
          snippet: (s['address'] ?? '').toString(),
        ),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
      );
    }
  }

  void addStop(Map<String, dynamic> stopData) {
    if (!canAddMoreStops) return;
    stops.add(Map<String, dynamic>.from(stopData));
    _syncStopMarkers();
    if (dropoffLocation.value.latitude != 0 && dropoffLocation.value.longitude != 0) {
      calculateRoute();
    }
  }

  void updateStop(int index, Map<String, dynamic> stopData) {
    if (index < 0 || index >= stops.length) return;
    stops[index] = Map<String, dynamic>.from(stopData);
    _syncStopMarkers();
    if (dropoffLocation.value.latitude != 0 && dropoffLocation.value.longitude != 0) {
      calculateRoute();
    }
  }

  void removeStop(int index) {
    if (index < 0 || index >= stops.length) return;
    stops.removeAt(index);
    _syncStopMarkers();
    if (dropoffLocation.value.latitude != 0 && dropoffLocation.value.longitude != 0) {
      calculateRoute();
    }
  }

  void clearStops() {
    stops.clear();
    _syncStopMarkers();
  }

  // Pengaturan Cuaca Dinamis & Zona Hujan (Dual Weather Safety)
  var weatherZones = <dynamic>[].obs;
  var rainSurgeEnabled = true.obs;
  var activeRainZoneName = ''.obs;

  // Status Dinamis Gateway QRIS NotivGo
  var qrisActive = true.obs;
  var qrisRideActive = true.obs;
  var qrisSendActive = true.obs;
  var qrisTitipActive = true.obs;
  var qrisMaintenanceMessage = 'Metode pembayaran QRIS sedang dalam pemeliharaan sementara. Silakan gunakan metode Tunai atau Mai-Pay.'.obs;

  bool isQrisAvailableForService(String serviceType) {
    if (!qrisActive.value) return false;
    final st = serviceType.toLowerCase();
    if (st.contains('ride') || st.contains('car') || st.contains('mobil') || st == 'motor') {
      return qrisRideActive.value;
    } else if (st.contains('send') || st.contains('kurir')) {
      return qrisSendActive.value;
    } else if (st.contains('titip') || st.contains('jastip') || st.contains('tani')) {
      return qrisTitipActive.value;
    }
    return qrisActive.value;
  }

  double _calcDist(double lat1, double lon1, double lat2, double lon2) {
    const p = 0.017453292519943295;
    final a = 0.5 - cos((lat2 - lat1) * p) / 2 +
        cos(lat1 * p) * cos(lat2 * p) *
        (1 - cos((lon2 - lon1) * p)) / 2;
    return 12742 * asin(sqrt(a));
  }

  int getRainSurgeForLocation(double lat, double lng, String serviceType) {
    if (!rainSurgeEnabled.value || weatherZones.isEmpty || lat == 0 || lng == 0) return 0;
    for (final z in weatherZones) {
      if (z['is_active'] != 1 && z['is_active'] != true) continue;
      final double cLat = double.tryParse(z['center_lat']?.toString() ?? '') ?? 0;
      final double cLng = double.tryParse(z['center_lng']?.toString() ?? '') ?? 0;
      final double rKm = double.tryParse(z['radius_km']?.toString() ?? '') ?? 8.0;

      final dist = _calcDist(lat, lng, cLat, cLng);
      if (dist <= rKm) {
        final bool isRaining = (z['is_raining'] == 1 || z['is_raining'] == true);
        if (isRaining) {
          activeRainZoneName.value = z['zone_name'] ?? '';
          final bool isCar = serviceType.contains('mobil') || serviceType == 'car' || serviceType == 'car_premium';
          return isCar
              ? (int.tryParse(z['surge_amount_mobil']?.toString() ?? '') ?? 4000)
              : (int.tryParse(z['surge_amount_motor']?.toString() ?? '') ?? 2500);
        }
      }
    }
    activeRainZoneName.value = '';
    return 0;
  }

  int calculateVehicleGrossPrice(String type) {
    double base = baseFare.value.toDouble();
    double pkm = perKmFare.value.toDouble();
    double bDist = baseDistance.value;

    if (type == 'car') {
      base = rideMobilBaseFare.value.toDouble();
      pkm = rideMobilPerKmFare.value.toDouble();
      bDist = rideMobilBaseDistance.value;
    } else if (type == 'mai_send_motor') {
      base = sendMotorBaseFare.value.toDouble();
      pkm = sendMotorPerKm.value.toDouble();
      bDist = sendMotorBaseDistance.value;
    } else if (type == 'mai_send_mobil') {
      base = sendMobilBaseFare.value.toDouble();
      pkm = sendMobilPerKm.value.toDouble();
      bDist = sendMobilBaseDistance.value;
    } else if (type == 'mai_titip_motor' || type == 'mai_tani_motor') {
      base = titipMotorBaseFare.value.toDouble();
      pkm = titipMotorPerKm.value.toDouble();
      bDist = titipMotorBaseDistance.value;
    } else if (type == 'mai_titip_mobil' || type == 'mai_tani_mobil') {
      base = titipMobilBaseFare.value.toDouble();
      pkm = titipMobilPerKm.value.toDouble();
      bDist = titipMobilBaseDistance.value;
    }

    int gross = 0;
    if (distanceKm.value <= bDist) {
      gross = base.round();
    } else {
      double extra = distanceKm.value - bDist;
      gross = (base + (extra * pkm)).round();
    }

    // Tambahan Insentif Cuaca Hujan jika zona penjemputan sedang aktif hujan
    int surge = getRainSurgeForLocation(pickupLocation.value.latitude, pickupLocation.value.longitude, type);
    int stopFee = totalStopFeeForVehicle(type);
    return gross + surge + stopFee;
  }

  int calculateVehicleDiscount(String type) {
    if (!hasActivePromo) return 0;
    int gross = calculateVehicleGrossPrice(type);
    if (promoType == 'percent' || promoType == 'percentage') {
      return (gross * (promoAmount / 100.0)).round();
    } else {
      return promoAmount > gross ? gross : promoAmount;
    }
  }

  int calculateVehicleFinalPrice(String type) {
    int gross = calculateVehicleGrossPrice(type);
    int disc = calculateVehicleDiscount(type);
    int finalP = gross - disc;
    return finalP < 0 ? 0 : finalP;
  }

  String getVehiclePromoBadge(String type) {
    if (!hasActivePromo) return '';
    if (promoType == 'percent' || promoType == 'percentage') {
      return 'DISKON $promoAmount%';
    } else {
      int disc = calculateVehicleDiscount(type);
      if (disc >= 1000) {
        if (disc % 1000 == 0) {
          return 'HEMAT Rp ${(disc ~/ 1000)}RB';
        } else {
          return 'HEMAT Rp ${(disc / 1000.0).toStringAsFixed(1)}RB';
        }
      }
      return 'HEMAT Rp $disc';
    }
  }

  // Variabel Tarif dari Backend (sementara, kita modifikasi agar mendukung tipe kendaraan)
  var baseFare = 12000.obs;
  var baseDistance = 3.0.obs;
  var perKmFare = 3000.obs;

  // Mai-Ride Mobil Tarif
  var rideMobilBaseFare = 15000.obs;
  var rideMobilBaseDistance = 3.0.obs;
  var rideMobilPerKmFare = 4000.obs;

  var foodBaseFare = 5000.obs;
  var foodPerKmFare = 2000.obs;
  
  // Mai-Send & Mai-Titip Tarif
  var sendMotorBaseFare = 8000.obs;
  var sendMotorBaseDistance = 3.0.obs;
  var sendMotorPerKm = 2000.obs;
  
  var sendMobilBaseFare = 20000.obs;
  var sendMobilBaseDistance = 3.0.obs;
  var sendMobilPerKm = 4000.obs;
  
  var titipMotorBaseFare = 8600.obs;
  var titipMotorBaseDistance = 2.0.obs;
  var titipMotorPerKm = 1500.obs;
  
  var titipMobilBaseFare = 25000.obs;
  var titipMobilBaseDistance = 3.0.obs;
  var titipMobilPerKm = 5000.obs;

  // Mai-Send & Mai-Titip Form Data
  var recipientName = ''.obs;
  var recipientPhone = ''.obs;
  var itemDescription = ''.obs;
  var itemWeight = 'Sedang'.obs;
  var titipItemPrice = 0.0.obs;

  final String googleApiKey = 'AIzaSyBWbn_419MiSm_i__nTTX4HIANLmkXuNw4';
  
  BitmapDescriptor? motorcycleIcon;
  BitmapDescriptor? carIcon;
  Timer? _nearbyTimer;
  var nearbyDrivers = <dynamic>[].obs;
  var hasFetchedNearbyDrivers = false.obs;

  bool get isSelectedVehicleCar =>
      selectedVehicle.value == 'car' ||
      selectedVehicle.value == 'mai_send_mobil' ||
      selectedVehicle.value == 'mai_titip_mobil' ||
      selectedVehicle.value == 'mai_tani_mobil';

  bool _driverMatchesSelectedVehicle(dynamic d) {
    final vType = (d is Map ? (d['vehicle_type'] ?? '') : '').toString().toLowerCase();
    final bool isCar = vType == 'mobil' || vType == 'car' || vType == 'car_premium';
    return isSelectedVehicleCar ? isCar : !isCar;
  }

  int get nearbyMatchingDriversCount =>
      nearbyDrivers.where(_driverMatchesSelectedVehicle).length;

  /// Mendapatkan estimasi durasi cerdas (contoh: "12 mnt" atau "15 mnt")
  String getEstimatedDuration(String vehicleType) {
    if (distanceKm.value <= 0) return '';
    
    int baseMinutes = 0;
    if (durationText.value.isNotEmpty) {
      final match = RegExp(r'(\d+)').firstMatch(durationText.value);
      if (match != null) {
        baseMinutes = int.tryParse(match.group(1) ?? '0') ?? 0;
      }
    }
    
    // Fallback jika Directions API belum mengembalikan durasi:
    if (baseMinutes <= 0) {
      if (vehicleType == 'car' || vehicleType == 'mai_send_mobil' || vehicleType == 'mai_titip_mobil' || vehicleType == 'mai_tani_mobil') {
        baseMinutes = (distanceKm.value * 3.0 + 5).round();
      } else {
        baseMinutes = (distanceKm.value * 2.4 + 3).round();
      }
    } else {
      if (vehicleType != 'car' && vehicleType != 'mai_send_mobil' && vehicleType != 'mai_titip_mobil' && vehicleType != 'mai_tani_mobil') {
        baseMinutes = (baseMinutes * 0.85).round();
      }
    }
    
    if (vehicleType.contains('titip') || vehicleType.contains('tani')) {
      baseMinutes += 12;
    }
    if (stops.isNotEmpty) {
      baseMinutes += stops.length * 5;
    }
    
    if (baseMinutes < 3) baseMinutes = 3;
    return '$baseMinutes mnt';
  }

  /// Mendapatkan rentang estimasi tiba cerdas (contoh: "10-15 mnt (Tiba ~14:35)")
  String getEstimatedArrivalRange(String vehicleType) {
    if (distanceKm.value <= 0) return '';
    
    int baseMinutes = 0;
    if (durationText.value.isNotEmpty) {
      final match = RegExp(r'(\d+)').firstMatch(durationText.value);
      if (match != null) {
        baseMinutes = int.tryParse(match.group(1) ?? '0') ?? 0;
      }
    }
    
    if (baseMinutes <= 0) {
      if (vehicleType == 'car' || vehicleType == 'mai_send_mobil' || vehicleType == 'mai_titip_mobil' || vehicleType == 'mai_tani_mobil') {
        baseMinutes = (distanceKm.value * 3.0 + 5).round();
      } else {
        baseMinutes = (distanceKm.value * 2.4 + 3).round();
      }
    } else {
      if (vehicleType != 'car' && vehicleType != 'mai_send_mobil' && vehicleType != 'mai_titip_mobil' && vehicleType != 'mai_tani_mobil') {
        baseMinutes = (baseMinutes * 0.85).round();
      }
    }

    int minMinutes = baseMinutes;
    int maxMinutes = (baseMinutes * 1.3).round();

    if (vehicleType.contains('titip') || vehicleType.contains('tani')) {
      minMinutes += 10;
      maxMinutes = minMinutes + 12;
    }
    if (stops.isNotEmpty) {
      minMinutes += stops.length * 5;
      maxMinutes += stops.length * 6;
    }

    if (minMinutes < 3) minMinutes = 3;
    if (maxMinutes <= minMinutes) maxMinutes = minMinutes + 4;

    final now = DateTime.now();
    final arrivalTime = now.add(Duration(minutes: (minMinutes + maxMinutes) ~/ 2));
    final formattedTime = "${arrivalTime.hour.toString().padLeft(2, '0')}:${arrivalTime.minute.toString().padLeft(2, '0')}";

    return "$minMinutes-$maxMinutes mnt (Tiba ~$formattedTime)";
  }

  String get currentEstimatedArrival => getEstimatedArrivalRange(selectedVehicle.value);
  String get currentEstimatedDuration => getEstimatedDuration(selectedVehicle.value);

  @override
  void onInit() {
    super.onInit();
    _loadPreferredPayment();
    _loadMotorcycleIcon();
    _loadCarIcon();
    fetchSettings();
    fetchDynamicPromo();
  }

  Future<void> _loadPreferredPayment() async {
    final pref = await PaymentPrefHelper.load();
    if (pref == 'qris' && !isQrisAvailableForService(selectedVehicle.value)) {
      paymentMethod.value = 'cash';
    } else {
      paymentMethod.value = pref;
    }
  }

  Future<void> _loadMotorcycleIcon() async {
    try {
      motorcycleIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(devicePixelRatio: 2.5),
        'assets/images/motorcycle_marker.png',
      );
    } catch(e) {
      debugPrint('Error loading motorcycle icon: $e');
    }
  }

  Future<void> _loadCarIcon() async {
    try {
      carIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(devicePixelRatio: 2.5),
        'assets/images/car_marker.png',
      );
    } catch(e) {
      debugPrint('Error loading car icon: $e');
    }
  }

  void startPollingNearbyDrivers() {
    _nearbyTimer?.cancel();
    fetchNearbyDrivers();
    _nearbyTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      // Hanya polling jika sedang milih pickup/awal
      if (currentState.value == OrderState.calculating || currentState.value == OrderState.ready) return;
      fetchNearbyDrivers();
    });
  }

  void stopPollingNearbyDrivers() {
    _nearbyTimer?.cancel();
    markers.removeWhere((key, value) => key.value.startsWith('driver_'));
  }

  Future<void> fetchNearbyDrivers() async {
    try {
      final double lat = pickupLocation.value.latitude != 0
          ? pickupLocation.value.latitude
          : dropoffLocation.value.latitude;
      final double lng = pickupLocation.value.longitude != 0
          ? pickupLocation.value.longitude
          : dropoffLocation.value.longitude;
      if (lat == 0 || lng == 0) return;

      final vTypeParam = isSelectedVehicleCar ? 'mobil' : 'motor';

      final res = await ApiClient.get('/user/drivers/nearby?lat=$lat&lng=$lng&vehicle_type=$vTypeParam');
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        nearbyDrivers.value = body['data'] ?? [];
        hasFetchedNearbyDrivers.value = true;
        _updateDriverMarkers();
        if (akhwatFeatureEnabled.value && isSelectedRideOrCar) {
          checkAkhwatDriverAvailability();
        }
      }
    } catch(e) {
      debugPrint("Gagal load nearby drivers: $e");
    }
  }

  void setPreferFemaleDriver(bool enabled) {
    if (!akhwatFeatureEnabled.value) {
      preferFemaleDriver.value = false;
      return;
    }
    preferFemaleDriver.value = enabled;
    if (enabled) {
      checkAkhwatDriverAvailability();
    }
  }

  Future<void> checkAkhwatDriverAvailability() async {
    if (!akhwatFeatureEnabled.value) {
      akhwatAvailableCount.value = 0;
      hasCheckedAkhwat.value = false;
      return;
    }
    final double lat = pickupLocation.value.latitude != 0
        ? pickupLocation.value.latitude
        : dropoffLocation.value.latitude;
    final double lng = pickupLocation.value.longitude != 0
        ? pickupLocation.value.longitude
        : dropoffLocation.value.longitude;
    if (lat == 0 || lng == 0) return;

    isCheckingAkhwat.value = true;
    try {
      final vTypeParam = isSelectedVehicleCar ? 'mobil' : 'motor';
      final res = await ApiClient.get('/user/drivers/akhwat-available?lat=$lat&lng=$lng&vehicle_type=$vTypeParam');
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        final data = body['data'];
        if (data is Map) {
          final enabled = data['enabled'] == true || data['enabled']?.toString() == '1';
          akhwatFeatureEnabled.value = enabled;
          if (!enabled) {
            preferFemaleDriver.value = false;
            akhwatAvailableCount.value = 0;
          } else {
            akhwatAvailableCount.value = int.tryParse((data['available_count'] ?? 0).toString()) ?? 0;
          }
          hasCheckedAkhwat.value = true;
        }
      }
    } catch (e) {
      debugPrint("Gagal cek driver Akhwat: $e");
    } finally {
      isCheckingAkhwat.value = false;
    }
  }

  void _updateDriverMarkers() {
    var newMarkers = <MarkerId, Marker>{};
    
    // Pertahankan marker non-driver (pickup / dropoff)
    markers.forEach((key, value) {
      if (!key.value.startsWith('driver_')) {
        newMarkers[key] = value;
      }
    });

    for (var d in nearbyDrivers) {
      final markerId = MarkerId('driver_${d['id']}');
      final lat = double.tryParse(d['latitude'].toString()) ?? 0.0;
      final lng = double.tryParse(d['longitude'].toString()) ?? 0.0;
      
      if (lat != 0.0 && lng != 0.0) {
        if (!_driverMatchesSelectedVehicle(d)) continue;
        final vType = (d['vehicle_type'] ?? '').toString().toLowerCase();
        final bool isCar = vType == 'mobil' || vType == 'car' || vType == 'car_premium';

        final newPosition = LatLng(lat, lng);
        double rotation = 0.0;
        
        // Cek posisi sebelumnya untuk hitung rotasi
        if (markers.containsKey(markerId)) {
          final oldPosition = markers[markerId]!.position;
          rotation = _calculateBearing(oldPosition, newPosition);
          
          // Jika posisinya sama persis, gunakan rotasi sebelumnya agar tidak reset
          if (oldPosition.latitude == newPosition.latitude && oldPosition.longitude == newPosition.longitude) {
            rotation = markers[markerId]!.rotation;
          }
        }

        final BitmapDescriptor iconToUse = isCar
            ? (carIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure))
            : (motorcycleIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange));

        newMarkers[markerId] = Marker(
          markerId: markerId,
          position: newPosition,
          rotation: rotation,
          flat: true,
          icon: iconToUse,
          infoWindow: InfoWindow(title: d['name']),
          anchor: const Offset(0.5, 0.5), // Center icon
        );
      }
    }
    
    markers.value = newMarkers;
  }

  double _calculateBearing(LatLng start, LatLng end) {
    var lat1 = start.latitude * pi / 180;
    var lng1 = start.longitude * pi / 180;
    var lat2 = end.latitude * pi / 180;
    var lng2 = end.longitude * pi / 180;

    var dLng = lng2 - lng1;

    var y = sin(dLng) * cos(lat2);
    var x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng);
    var brng = atan2(y, x);

    brng = brng * 180 / pi;
    brng = (brng + 360) % 360;
    return brng;
  }

  Future<void> checkActiveOrder() async {
    if (!_authController.isLogged.value) return;
    try {
      final response = await ApiClient.get('/user/orders/active');
      if (response.statusCode == 200) {
        var body = jsonDecode(response.body);
        if (body['data'] != null) {
          // Ada pesanan aktif, arahkan ke layar pelacakan
          String orderId = body['data']['id'].toString();
          Get.toNamed('/order-tracking', arguments: {'order_id': orderId});
          return;
        }
      }

      final foodResponse = await ApiClient.get('/user/food/active');
      if (foodResponse.statusCode == 200) {
        var data = jsonDecode(foodResponse.body);
        if (data['data'] != null) {
          Get.toNamed('/food/tracking', arguments: {'order_id': data['data']['id'].toString()});
        }
      }
    } catch (e) {
      debugPrint('Error checking active orders: $e');
    }
  }

  Future<void> fetchSettings() async {
    try {
      final response = await ApiClient.get('/settings');
      if (response.statusCode == 200) {
        var body = jsonDecode(response.body);
        if (body['data'] != null) {
          baseFare.value = body['data']['base_fare'] ?? 12000;
          baseDistance.value = (body['data']['base_fare_distance'] ?? 3.0).toDouble();
          perKmFare.value = body['data']['per_km_fare'] ?? 3000;
          
          rideMobilBaseFare.value = body['data']['ride_mobil_base_fare'] ?? 15000;
          rideMobilBaseDistance.value = (body['data']['ride_mobil_base_fare_distance'] ?? 3.0).toDouble();
          rideMobilPerKmFare.value = body['data']['ride_mobil_per_km_fare'] ?? 4000;
          foodBaseFare.value = body['data']['food_base_fare'] ?? 5000;
          foodPerKmFare.value = body['data']['food_per_km_fare'] ?? 2000;
          
          sendMotorBaseFare.value = int.tryParse(body['data']['send_motor_base_fare'].toString()) ?? 8000;
          sendMotorBaseDistance.value = (body['data']['send_motor_base_distance'] ?? 3.0).toDouble();
          sendMotorPerKm.value = int.tryParse(body['data']['send_motor_per_km'].toString()) ?? 2000;
          
          sendMobilBaseFare.value = int.tryParse(body['data']['send_mobil_base_fare'].toString()) ?? 20000;
          sendMobilBaseDistance.value = (body['data']['send_mobil_base_distance'] ?? 3.0).toDouble();
          sendMobilPerKm.value = int.tryParse(body['data']['send_mobil_per_km'].toString()) ?? 4000;
          
          titipMotorBaseFare.value = int.tryParse(body['data']['titip_motor_base_fare'].toString()) ?? 8600;
          titipMotorBaseDistance.value = (body['data']['titip_motor_base_distance'] ?? 2.0).toDouble();
          titipMotorPerKm.value = int.tryParse(body['data']['titip_motor_per_km'].toString()) ?? 1500;
          
          titipMobilBaseFare.value = int.tryParse(body['data']['titip_mobil_base_fare'].toString()) ?? 25000;
          titipMobilBaseDistance.value = (body['data']['titip_mobil_base_distance'] ?? 3.0).toDouble();
          titipMobilPerKm.value = int.tryParse(body['data']['titip_mobil_per_km'].toString()) ?? 5000;

          if (body['data']['rain_surge_enabled'] != null) {
            rainSurgeEnabled.value = (body['data']['rain_surge_enabled'] == true || body['data']['rain_surge_enabled'].toString() == '1');
          }
          if (body['data']['weather_zones'] != null && body['data']['weather_zones'] is List) {
            weatherZones.value = body['data']['weather_zones'];
          }

          if (body['data']['qris_active'] != null) {
            qrisActive.value = (body['data']['qris_active'].toString() == '1' || body['data']['qris_active'] == true);
          }
          if (body['data']['qris_ride_active'] != null) {
            qrisRideActive.value = (body['data']['qris_ride_active'].toString() == '1' || body['data']['qris_ride_active'] == true);
          }
          if (body['data']['qris_send_active'] != null) {
            qrisSendActive.value = (body['data']['qris_send_active'].toString() == '1' || body['data']['qris_send_active'] == true);
          }
          if (body['data']['qris_titip_active'] != null) {
            qrisTitipActive.value = (body['data']['qris_titip_active'].toString() == '1' || body['data']['qris_titip_active'] == true);
          }
          if (body['data']['qris_maintenance_message'] != null && body['data']['qris_maintenance_message'].toString().isNotEmpty) {
            qrisMaintenanceMessage.value = body['data']['qris_maintenance_message'].toString();
          }
          if (body['data']['multi_stop_enabled'] != null) {
            multiStopEnabled.value = (body['data']['multi_stop_enabled'].toString() == '1' || body['data']['multi_stop_enabled'] == true);
          }
          if (body['data']['multi_stop_max_stops'] != null) {
            final int parsedMax = int.tryParse(body['data']['multi_stop_max_stops'].toString()) ?? 3;
            maxStopsAllowed.value = parsedMax < 1 ? 1 : (parsedMax > 5 ? 5 : parsedMax);
          }
          if (body['data']['multi_stop_fee_motor'] != null) {
            stopFeeMotor.value = int.tryParse(body['data']['multi_stop_fee_motor'].toString()) ?? 2000;
          }
          if (body['data']['multi_stop_fee_mobil'] != null) {
            stopFeeMobil.value = int.tryParse(body['data']['multi_stop_fee_mobil'].toString()) ?? 3000;
          }
          if (body['data']['akhwat_feature_enabled'] != null) {
            akhwatFeatureEnabled.value =
                body['data']['akhwat_feature_enabled'].toString() == '1' ||
                body['data']['akhwat_feature_enabled'] == true;
            if (!akhwatFeatureEnabled.value) {
              preferFemaleDriver.value = false;
              akhwatAvailableCount.value = 0;
              hasCheckedAkhwat.value = false;
            }
          }

          if (paymentMethod.value == 'qris' && !isQrisAvailableForService(selectedVehicle.value)) {
            paymentMethod.value = 'cash';
          }
        }
      }
    } catch (e) {
      debugPrint('Gagal memuat pengaturan tarif: $e');
    }
  }

  var isDynamicPromoActive = false.obs;
  var dynamicPromoText = ''.obs;

  Future<void> fetchDynamicPromo() async {
    try {
      final response = await ApiClient.get('/user/promos/dynamic');
      if (response.statusCode == 200) {
        var body = jsonDecode(response.body);
        if (body['data'] != null && body['data']['active'] == true) {
          isDynamicPromoActive.value = true;
          
          promoType = body['data']['type'];
          promoAmount = int.tryParse(body['data']['amount'].toString()) ?? 0;
          appliedPromo.value = (body['data']['code'] ?? 'Promo Otomatis').toString();
          
          String diskonText = promoType == 'percent' 
              ? '$promoAmount%' 
              : 'Rp ${promoAmount.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}';
          dynamicPromoText.value = '🎉 Promo ${appliedPromo.value} Diterapkan: Diskon $diskonText (Ditanggung Maijek)';
          
          // Recalculate route to apply discount if locations are set
          if (pickupLocation.value.latitude != 0 && dropoffLocation.value.latitude != 0) {
            calculateRoute();
          }
        } else {
          isDynamicPromoActive.value = false;
        }
      }
    } catch (e) {
      debugPrint('Error fetching dynamic promo: $e');
    }
  }

  void applyPromoDiscount() {
    if (appliedPromo.value == 'Tidak Ada') return;
    
    // Recalculate everything, which will automatically apply promo rules in calculateRoute()
    if (pickupLocation.value.latitude != 0 && dropoffLocation.value.latitude != 0) {
      calculateRoute();
    }
  }

  void removePromo() {
    appliedPromo.value = 'Tidak Ada';
    promoAmount = 0;
    promoType = 'fixed';
    discount.value = 0;
    
    if (pickupLocation.value.latitude != 0 && dropoffLocation.value.latitude != 0) {
      calculateRoute();
    }
  }

  Future<void> setPickup(LatLng loc) async {
    pickupLocation.value = loc;
    pickupAddress.value = 'Mencari alamat...';
    _updateMarker('pickup', loc, 'Penjemputan', BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue));
    
    String address = await _getAddressFromLatLng(loc);
    pickupAddress.value = address;
  }

  Future<void> setDropoff(LatLng loc) async {
    dropoffLocation.value = loc;
    dropoffAddress.value = 'Mencari alamat...';
    _updateMarker('dropoff', loc, 'Tujuan', BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed));
    
    String address = await _getAddressFromLatLng(loc);
    dropoffAddress.value = address;
  }

  Future<String> getAddressFromLatLng(LatLng loc) => _getAddressFromLatLng(loc);

  /// Mencari toko/tempat terdekat secara otomatis dari database tempat populer Maijek
  /// lalu Google Places Nearby Search sebagai cadangan (radius maksimal 8 KM).
  Future<Map<String, dynamic>?> findNearestStoreForCategory({
    required LatLng anchor,
    required String keyword,
    List<String> dbCategoryHints = const [],
  }) async {
    Map<String, dynamic>? bestDb;
    double bestDbDistKm = 9999.0;

    // 1. Cek database tempat populer Maijek (/user/titip/places)
    try {
      final res = await ApiClient.get('/user/titip/places').timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded['status'] == 200 && decoded['data'] is List) {
          final lowerKw = keyword.toLowerCase();
          final lowerHints = dbCategoryHints.map((e) => e.toLowerCase()).toList();
          for (final raw in (decoded['data'] as List)) {
            if (raw is! Map) continue;
            final double lat = double.tryParse((raw['latitude'] ?? 0).toString()) ?? 0.0;
            final double lng = double.tryParse((raw['longitude'] ?? 0).toString()) ?? 0.0;
            if (lat == 0.0 || lng == 0.0) continue;

            final name = (raw['name'] ?? '').toString();
            final cat = (raw['category'] ?? '').toString();
            final desc = (raw['description'] ?? '').toString();
            final haystack = '$name $cat $desc'.toLowerCase();

            bool matches = haystack.contains(lowerKw);
            if (!matches && lowerHints.isNotEmpty) {
              matches = lowerHints.any((h) => h.isNotEmpty && haystack.contains(h));
            }
            if (!matches) continue;

            final double distKm = _calcDist(anchor.latitude, anchor.longitude, lat, lng);
            if (distKm <= 8.0 && distKm < bestDbDistKm) {
              bestDbDistKm = distKm;
              bestDb = {
                'source': 'db',
                'name': name.isEmpty ? 'Toko Terdekat' : name,
                'address': (raw['address'] ?? '').toString(),
                'latLng': LatLng(lat, lng),
                'distanceKm': distKm,
              };
            }
          }
        }
      }
    } catch (e) {
      debugPrint('DB nearest titip place check skipped: $e');
    }

    // Jika sudah ketemu yang sangat dekat (<= 2.5 km) di database terkurasi, langsung pakai
    if (bestDb != null && bestDbDistKm <= 2.5) {
      return bestDb;
    }

    // 2. Cadangan: Google Places Nearby Search (rankby=distance)
    Map<String, dynamic>? bestGoogle;
    double bestGoogleDistKm = 9999.0;
    try {
      final uri = Uri.parse(
        'https://maps.googleapis.com/maps/api/place/nearbysearch/json'
        '?location=${anchor.latitude},${anchor.longitude}'
        '&rankby=distance'
        '&keyword=${Uri.encodeComponent(keyword)}'
        '&key=$googleApiKey',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data['status'] == 'OK' && data['results'] is List && (data['results'] as List).isNotEmpty) {
          final first = data['results'][0];
          final loc = first['geometry']?['location'];
          final double? gLat = (loc?['lat'] as num?)?.toDouble();
          final double? gLng = (loc?['lng'] as num?)?.toDouble();
          if (gLat != null && gLng != null) {
            final double distKm = _calcDist(anchor.latitude, anchor.longitude, gLat, gLng);
            if (distKm <= 8.0) {
              bestGoogleDistKm = distKm;
              bestGoogle = {
                'source': 'google',
                'name': (first['name'] ?? 'Toko Terdekat').toString(),
                'address': (first['vicinity'] ?? first['formatted_address'] ?? '').toString(),
                'latLng': LatLng(gLat, gLng),
                'distanceKm': distKm,
              };
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Google Nearby Search skipped: $e');
    }

    if (bestDb != null && (bestGoogle == null || bestDbDistKm <= bestGoogleDistKm)) {
      return bestDb;
    }
    return bestGoogle ?? bestDb;
  }

  void updatePickupMarker() {
    if (pickupLocation.value.latitude != 0) {
      _updateMarker('pickup', pickupLocation.value, 'Toko Belanja', BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueCyan));
    }
  }

  void removePickupMarker() {
    markers.remove(const MarkerId('pickup'));
  }

  void updateDropoffMarker() {
    if (dropoffLocation.value.latitude != 0) {
      _updateMarker('dropoff', dropoffLocation.value, 'Alamat Pengantaran', BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed));
    }
  }

  void removeDropoffMarker() {
    markers.remove(const MarkerId('dropoff'));
  }

  Future<String> _getAddressFromLatLng(LatLng loc) async {
    try {
      String url = 'https://maps.googleapis.com/maps/api/geocode/json?latlng=${loc.latitude},${loc.longitude}&key=$googleApiKey';
      var response = await http.get(Uri.parse(url));
      var data = jsonDecode(response.body);

      if (data['status'] == 'OK' && data['results'].isNotEmpty) {
        return data['results'][0]['formatted_address'];
      }
    } catch (e) {
      debugPrint('Geocoding Error: $e');
    }
    return 'Titik di Peta yang Dipilih';
  }

  // --- PLACES API FOR SEARCHING ---
  Future<List<dynamic>> searchPlaces(String query, {LatLng? currentLocation}) async {
    if (query.isEmpty) return [];
    try {
      String locationParam = '';
      if (currentLocation != null) {
        // Bias pencarian radius 50km dari lokasi saat ini
        locationParam = '&location=${currentLocation.latitude},${currentLocation.longitude}&radius=50000';
      }
      String url = 'https://maps.googleapis.com/maps/api/place/autocomplete/json?input=$query&key=$googleApiKey&components=country:id$locationParam';
      var response = await http.get(Uri.parse(url));
      var data = jsonDecode(response.body);

      if (data['status'] == 'OK') {
        return data['predictions'];
      } else {
        debugPrint('Places API Error: ${data['error_message']} - Status: ${data['status']}');
      }
    } catch (e) {
      debugPrint('Places Search Exception: $e');
    }
    return [];
  }

  Future<LatLng?> getPlaceDetails(String placeId) async {
    try {
      String url = 'https://maps.googleapis.com/maps/api/place/details/json?place_id=$placeId&key=$googleApiKey';
      var response = await http.get(Uri.parse(url));
      var data = jsonDecode(response.body);

      if (data['status'] == 'OK') {
        var loc = data['result']['geometry']['location'];
        return LatLng(loc['lat'], loc['lng']);
      }
    } catch (e) {
      debugPrint('Place Details Error: $e');
    }
    return null;
  }

  void _updateMarker(String id, LatLng loc, String title, BitmapDescriptor icon) {
    markers[MarkerId(id)] = Marker(
      markerId: MarkerId(id),
      position: loc,
      infoWindow: InfoWindow(title: '$title (Tahan & geser untuk sesuaikan)'),
      icon: icon,
      draggable: true,
      onDragEnd: (newLoc) async {
        if (id == 'pickup') {
          pickupLocation.value = newLoc;
          pickupAddress.value = await _getAddressFromLatLng(newLoc);
          if (dropoffLocation.value.latitude != 0) {
            calculateRoute();
          }
        } else if (id == 'dropoff') {
          dropoffLocation.value = newLoc;
          dropoffAddress.value = await _getAddressFromLatLng(newLoc);
          calculateRoute();
        }
      },
    );
  }

  Future<void> calculateRoute() async {
    currentState.value = OrderState.calculating;
    _syncStopMarkers();
    
    try {
      final activeStops = stops.where((s) {
        final double lat = double.tryParse((s['lat'] ?? 0).toString()) ?? 0.0;
        final double lng = double.tryParse((s['lng'] ?? 0).toString()) ?? 0.0;
        return lat != 0.0 && lng != 0.0;
      }).toList();

      String waypointsParam = '';
      if (activeStops.isNotEmpty) {
        waypointsParam = '&waypoints=' + activeStops.map((s) => '${s['lat']},${s['lng']}').join('|');
      }

      String url = 'https://maps.googleapis.com/maps/api/directions/json?origin=${pickupLocation.value.latitude},${pickupLocation.value.longitude}&destination=${dropoffLocation.value.latitude},${dropoffLocation.value.longitude}$waypointsParam&key=$googleApiKey';
      var response = await http.get(Uri.parse(url));
      var data = jsonDecode(response.body);

      if (data['status'] == 'OK') {
        String encodedPolyline = data['routes'][0]['overview_polyline']['points'];
        final List<dynamic> legs = (data['routes'][0]['legs'] as List<dynamic>? ?? []);
        int distanceMeters = 0;
        int totalDurationSec = 0;
        for (final leg in legs) {
          distanceMeters += (leg['distance']?['value'] as num?)?.toInt() ?? 0;
          totalDurationSec += (leg['duration']?['value'] as num?)?.toInt() ?? 0;
        }
        String durationStr = totalDurationSec > 0
            ? '${(totalDurationSec / 60).ceil()} mins'
            : (legs.isNotEmpty ? (legs[0]['duration']?['text'] ?? '').toString() : '');
        
        // Terjemahkan "mins" ke "mnt" agar lebih Indonesia
        durationText.value = durationStr.replaceAll('mins', 'mnt').replaceAll('min', 'mnt').replaceAll('hours', 'jam').replaceAll('hour', 'jam');

        List<LatLng> polylineCoordinates = _decodePolyline(encodedPolyline);

        _addPolyLine(polylineCoordinates);
        
        distanceKm.value = distanceMeters / 1000.0;
        if (distanceKm.value < 0.1) distanceKm.value = 0.1; 
        
        // --- LOGIKA TARIF DINAMIS BERDASARKAN KENDARAAN ---
        double baseCost = baseFare.value.toDouble();
        double kmCost = perKmFare.value.toDouble();
        double usedBaseDistance = baseDistance.value;

        if (selectedVehicle.value == 'car') {
           baseCost = rideMobilBaseFare.value.toDouble();
           kmCost = rideMobilPerKmFare.value.toDouble();
           usedBaseDistance = rideMobilBaseDistance.value;
        } else if (selectedVehicle.value == 'mai_send_motor') {
           baseCost = sendMotorBaseFare.value.toDouble();
           kmCost = sendMotorPerKm.value.toDouble();
           usedBaseDistance = sendMotorBaseDistance.value;
        } else if (selectedVehicle.value == 'mai_send_mobil') {
           baseCost = sendMobilBaseFare.value.toDouble();
           kmCost = sendMobilPerKm.value.toDouble();
           usedBaseDistance = sendMobilBaseDistance.value;
        } else if (selectedVehicle.value == 'mai_titip_motor' || selectedVehicle.value == 'mai_tani_motor') {
           baseCost = titipMotorBaseFare.value.toDouble();
           kmCost = titipMotorPerKm.value.toDouble();
           usedBaseDistance = titipMotorBaseDistance.value;
        } else if (selectedVehicle.value == 'mai_titip_mobil' || selectedVehicle.value == 'mai_tani_mobil') {
           baseCost = titipMobilBaseFare.value.toDouble();
           kmCost = titipMobilPerKm.value.toDouble();
           usedBaseDistance = titipMobilBaseDistance.value;
        }

        if (distanceKm.value <= usedBaseDistance) {
          price.value = baseCost.round();
        } else {
          double extraDistance = distanceKm.value - usedBaseDistance;
          double extraCost = extraDistance * kmCost;
          price.value = (baseCost + extraCost).round();
        }

        // Tambahan Insentif Cuaca Hujan jika zona penjemputan sedang aktif hujan
        int rainSurge = getRainSurgeForLocation(pickupLocation.value.latitude, pickupLocation.value.longitude, selectedVehicle.value);
        price.value += rainSurge + totalStopFeeForVehicle(selectedVehicle.value);

        // Apply discount if any
        if (appliedPromo.value.isNotEmpty && appliedPromo.value != 'Tidak Ada' && promoAmount > 0) {
          if (promoType == 'percent' || promoType == 'percentage') {
            discount.value = (price.value * (promoAmount / 100.0)).round();
          } else {
            discount.value = promoAmount;
          }
        } else {
          discount.value = 0;
        }

        if (discount.value > 0) {
          price.value -= discount.value;
          if (price.value < 0) price.value = 0;
        }

        currentState.value = OrderState.ready;
      } else {
        Get.snackbar('Error Rute', data['error_message'] ?? 'Tidak dapat menemukan rute jalan.');
        currentState.value = OrderState.selectingDropoff;
      }
    } catch (e) {
      Get.snackbar('Error', 'Gagal memanggil API rute Google.');
      currentState.value = OrderState.selectingDropoff;
    }
  }

  void _addPolyLine(List<LatLng> polylineCoordinates) {
    PolylineId id = const PolylineId("poly");
    Polyline polyline = Polyline(
      polylineId: id,
      color: Colors.blue,
      points: polylineCoordinates,
      width: 5,
    );
    polylines[id] = polyline;
  }

  Future<void> createOrder({bool skipDistanceWarning = false}) async {
    // Cegah double submit jika pesanan sedang diproses
    if (isLoading.value) return;

    // Intercept jika user belum login
    if (!_authController.isLogged.value) {
      Get.toNamed('/login');
      Get.snackbar(
        'Perlu Masuk',
        'Silakan masuk atau daftar terlebih dahulu untuk melanjutkan pesanan',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.black87,
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
      );
      return;
    }

    // Proteksi jika QRIS sedang dinonaktifkan / gangguan
    if (paymentMethod.value == 'qris' && !isQrisAvailableForService(selectedVehicle.value)) {
      Get.snackbar(
        'QRIS Sedang Gangguan',
        qrisMaintenanceMessage.value,
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.deepOrange,
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 4),
      );
      return;
    }

    // Cek saldo jika menggunakan Mai-Pay
    if (paymentMethod.value == 'maipay') {
      double currentBalance = double.tryParse(_authController.userData['balance']?.toString() ?? '0') ?? 0;
      double orderPrice = price.value.toDouble();
      if (currentBalance < orderPrice) {
        InsufficientBalanceSheet.show(
          currentBalance: currentBalance,
          requiredAmount: orderPrice,
          onPayCash: () {
            paymentMethod.value = 'cash';
            createOrder(skipDistanceWarning: skipDistanceWarning);
          },
        );
        return;
      }
    }

    // Validasi Khusus Layanan Mai-Titip & MaiTani
    if (selectedVehicle.value.contains('titip') || selectedVehicle.value.contains('tani')) {
      final isTani = selectedVehicle.value.contains('tani');
      if (itemDescription.value.trim().isEmpty) {
        Get.snackbar(
          isTani ? 'Daftar Kebutuhan Pertanian Belum Diisi 🌾' : 'Daftar Belanja Belum Diisi 🛍️',
          isTani ? 'Harap tuliskan kebutuhan pertanian yang ingin Anda beli.' : 'Harap tuliskan daftar barang yang ingin Anda titip beli.',
          backgroundColor: Colors.red.shade700,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(16),
        );
        return;
      }
      if (titipItemPrice.value <= 0) {
        Get.snackbar(
          'Perkiraan Harga Belanja Kosong 💵',
          'Harap masukkan estimasi biaya belanja agar driver dapat menyiapkan dana talangan.',
          backgroundColor: Colors.red.shade700,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(16),
        );
        return;
      }
    }

    if (akhwatFeatureEnabled.value && isSelectedRideOrCar && preferFemaleDriver.value) {
      if (!hasCheckedAkhwat.value) {
        await checkAkhwatDriverAvailability();
      }
      if (hasCheckedAkhwat.value && akhwatAvailableCount.value <= 0) {
        Get.snackbar(
          'Driver Akhwat Tidak Tersedia 🧕',
          'Belum ada driver perempuan yang online di sekitar Anda. Matikan opsi Khusus Akhwat atau coba lagi nanti.',
          backgroundColor: Colors.orange.shade800,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(16),
        );
        return;
      }
    }

    if (!skipDistanceWarning && distanceKm.value > 25.0) {
      final confirmed = await confirmLongDistanceOrder(
        distanceKm: distanceKm.value,
        originAddress: pickupAddress.value,
        destinationAddress: dropoffAddress.value,
        estimatedFee: price.value,
      );
      if (!confirmed) return;
    }

    isLoading.value = true;
    try {
      final rawResponse = await ApiClient.post('/user/orders/create', {
        'user_id': _authController.userData['id'] ?? 1,
        'pickup_address': pickupAddress.value.isEmpty ? 'Lokasi Jemput' : pickupAddress.value,
        'pickup_lat': pickupLocation.value.latitude,
        'pickup_lng': pickupLocation.value.longitude,
        'dropoff_address': dropoffAddress.value.isEmpty ? 'Lokasi Tujuan' : dropoffAddress.value,
        'dropoff_lat': dropoffLocation.value.latitude,
        'dropoff_lng': dropoffLocation.value.longitude,
        'service_type': selectedVehicle.value,
        'driver_gender_pref': (akhwatFeatureEnabled.value && isSelectedRideOrCar && preferFemaleDriver.value) ? 'female' : 'any',
        'notes': notes.value,
        'distance': distanceKm.value,
        'price': price.value,
        'payment_method': paymentMethod.value,
        'promo_code': appliedPromo.value == 'Tidak Ada' ? '' : appliedPromo.value,
        'recipient_name': recipientName.value,
        'recipient_phone': recipientPhone.value,
        'item_description': itemDescription.value,
        'item_weight': itemWeight.value,
        'titip_item_price': titipItemPrice.value,
        'stops': stops.toList(),
        'estimated_time': currentEstimatedArrival,
        'estimated_duration': currentEstimatedDuration,
      });

      final response = jsonDecode(rawResponse.body);

      if (rawResponse.statusCode == 201 || response['status'] == 201 || response['status'] == 200) {
        var orderId = response['data']['order_id'];
        var qris = response['data']?['qris'];
        if (orderId != null) {
          OrderSoundService.seedOrder('ride', orderId.toString(), 'pending');
        }
        await SavedPlacesHelper.recordRecentDestination(dropoffLocation.value, dropoffAddress.value);
        await PaymentPrefHelper.save(paymentMethod.value);
        if (selectedVehicle.value.contains('titip') && !selectedVehicle.value.contains('tani')) {
          await LastTitipHelper.saveFromOrder(
            itemDescription: itemDescription.value,
            itemPrice: titipItemPrice.value,
            pickupAddress: pickupAddress.value,
            pickupLocation: pickupLocation.value,
            notes: notes.value,
          );
        }
        // Sinkronkan daftar pesanan aktif di HomeController
        if (Get.isRegistered<HomeController>()) {
          Get.find<HomeController>().checkActiveOrder();
        }
        Get.toNamed('/order-tracking', arguments: {
          'order_id': orderId,
          'qris': qris,
          'payment_method': paymentMethod.value,
          'payment_status': response['data']?['payment_status'] ?? (paymentMethod.value == 'qris' ? 'unpaid' : 'paid'),
        });
      } else if (response['message']?.contains('Saldo Mai-Pay tidak mencukupi') == true) {
        double currentBalance = double.tryParse(_authController.userData['balance']?.toString() ?? '0') ?? 0;
        InsufficientBalanceSheet.show(
          currentBalance: currentBalance,
          requiredAmount: price.value.toDouble(),
          onPayCash: () {
            paymentMethod.value = 'cash';
            createOrder(skipDistanceWarning: skipDistanceWarning);
          },
        );
      } else if (response['message']?.contains('aktif') == true) {
        // Tampilkan pesan batasan pesanan aktif dari server jika ada
        Get.snackbar('Pesanan Aktif', response['message'] ?? 'Anda memiliki pesanan yang masih berjalan.', backgroundColor: Colors.orange.shade800, colorText: Colors.white);
      } else {
        Get.snackbar('Gagal', response['message'] ?? 'Gagal membuat pesanan', backgroundColor: Colors.red, colorText: Colors.white);
      }
    } catch (e) {
      Get.snackbar('Error', 'Terjadi kesalahan sistem');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> swapLocations() async {
    final oldPickupLoc = pickupLocation.value;
    final oldPickupAddr = pickupAddress.value;
    final oldDropoffLoc = dropoffLocation.value;
    final oldDropoffAddr = dropoffAddress.value;

    pickupLocation.value = oldDropoffLoc;
    pickupAddress.value = oldDropoffAddr;
    dropoffLocation.value = oldPickupLoc;
    dropoffAddress.value = oldPickupAddr;

    markers.remove(const MarkerId('pickup'));
    markers.remove(const MarkerId('dropoff'));

    if (pickupLocation.value.latitude != 0) {
      _updateMarker(
        'pickup',
        pickupLocation.value,
        'Penjemputan',
        BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
      );
    }
    if (dropoffLocation.value.latitude != 0) {
      _updateMarker(
        'dropoff',
        dropoffLocation.value,
        'Tujuan',
        BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
      );
    }

    if (pickupLocation.value.latitude != 0 && dropoffLocation.value.latitude != 0) {
      await calculateRoute();
    } else {
      polylines.clear();
      distanceKm.value = 0.0;
      price.value = 0;
    }
  }

  Future<void> applyReorderData(Map<String, dynamic> order, {required String defaultVehicle}) async {
    reset();
    final double pLat = double.tryParse((order['pickup_lat'] ?? 0).toString()) ?? 0.0;
    final double pLng = double.tryParse((order['pickup_lng'] ?? 0).toString()) ?? 0.0;
    final double dLat = double.tryParse((order['dropoff_lat'] ?? 0).toString()) ?? 0.0;
    final double dLng = double.tryParse((order['dropoff_lng'] ?? 0).toString()) ?? 0.0;

    String st = (order['service_type'] ?? defaultVehicle).toString().trim();
    if (st == 'mobil' || st == 'car_premium' || st == 'mai_car') st = 'car';
    if (st == 'mai_ride') st = 'motor';
    if (st.isEmpty) st = defaultVehicle;
    selectedVehicle.value = st;
    final pref = (order['driver_gender_pref'] ?? 'any').toString().trim().toLowerCase();
    preferFemaleDriver.value = akhwatFeatureEnabled.value && isSelectedRideOrCar && pref == 'female';

    notes.value = (order['notes'] ?? '').toString();
    recipientName.value = (order['recipient_name'] ?? '').toString();
    recipientPhone.value = (order['recipient_phone'] ?? '').toString();
    itemDescription.value = (order['item_description'] ?? '').toString();
    final w = (order['item_weight'] ?? '').toString();
    if (w.isNotEmpty) itemWeight.value = w;
    titipItemPrice.value = double.tryParse((order['titip_item_price'] ?? 0).toString()) ?? 0.0;

    if (pLat != 0.0 && pLng != 0.0) {
      final pLoc = LatLng(pLat, pLng);
      pickupLocation.value = pLoc;
      pickupAddress.value = (order['pickup_address'] ?? 'Lokasi Penjemputan').toString();
      _updateMarker('pickup', pLoc, 'Penjemputan', BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue));
    }
    if (dLat != 0.0 && dLng != 0.0) {
      final dLoc = LatLng(dLat, dLng);
      dropoffLocation.value = dLoc;
      dropoffAddress.value = (order['dropoff_address'] ?? 'Lokasi Tujuan').toString();
      _updateMarker('dropoff', dLoc, 'Tujuan', BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed));
    }

    stops.clear();
    if (order['stops'] is List) {
      for (final rawStop in (order['stops'] as List)) {
        if (rawStop is Map) {
          final sLat = double.tryParse((rawStop['lat'] ?? 0).toString()) ?? 0.0;
          final sLng = double.tryParse((rawStop['lng'] ?? 0).toString()) ?? 0.0;
          if (sLat != 0.0 && sLng != 0.0) {
            stops.add({
              'address': (rawStop['address'] ?? '').toString(),
              'lat': sLat,
              'lng': sLng,
              'note': (rawStop['note'] ?? '').toString(),
              'recipient_name': (rawStop['recipient_name'] ?? '').toString(),
              'recipient_phone': (rawStop['recipient_phone'] ?? '').toString(),
              'item_description': (rawStop['item_description'] ?? '').toString(),
              'estimated_cost': double.tryParse((rawStop['estimated_cost'] ?? 0).toString()) ?? 0.0,
            });
          }
        }
      }
    }
    _syncStopMarkers();

    if (pLat != 0.0 && pLng != 0.0 && dLat != 0.0 && dLng != 0.0) {
      await calculateRoute();
    } else if (pLat != 0.0 && pLng != 0.0) {
      currentState.value = OrderState.selectingDropoff;
    }
  }

  void reset() {
    currentState.value = OrderState.idle;
    polylines.clear();
    markers.clear();
    pickupLocation.value = const LatLng(0, 0);
    dropoffLocation.value = const LatLng(0, 0);
    pickupAddress.value = '';
    dropoffAddress.value = '';
    appliedPromo.value = '';
    discount.value = 0;
    stops.clear();
    hasFetchedNearbyDrivers.value = false;
    preferFemaleDriver.value = false;
    akhwatAvailableCount.value = 0;
    hasCheckedAkhwat.value = false;
  }

  List<LatLng> _decodePolyline(String polyline) {
    List<LatLng> points = [];
    int index = 0, len = polyline.length;
    int lat = 0, lng = 0;

    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = polyline.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = polyline.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }
}
