import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' show atan2, cos, sin, pi, asin, sqrt;
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../core/api_client.dart';
import '../core/proximity_alert_service.dart';
import '../core/order_sound_service.dart';
import '../views/wallet/qris_payment_sheet.dart';

class OrderTrackingController extends GetxController with GetSingleTickerProviderStateMixin {
  final String orderId;
  OrderTrackingController(this.orderId);

  var status = 'pending'.obs; // pending, accepted, in_progress, completed, cancelled
  var paymentMethod = 'cash'.obs;
  var paymentStatus = 'paid'.obs;
  var qrisRef = ''.obs;
  var qrisPayload = ''.obs;
  var qrisImageBase64 = ''.obs;
  var driverData = Rxn<Map<String, dynamic>>();
  var driverLocation = Rxn<LatLng>();
  
  var markers = <MarkerId, Marker>{}.obs;
  var polylines = <PolylineId, Polyline>{}.obs;
  var isAutoFollow = true.obs;
  var isNavigationPerspective = true.obs; // 3D road perspective ("kayak jalan")
  bool _isProgrammaticCameraMove = false;
  bool _hasFetchedRoute = false;

  GoogleMapController? mapController;
  Timer? _pollingTimer;
  bool _isFetchingOrder = false;
  var isCancelling = false.obs;
  int? _lastDriverId;

  // Koordinat statis tujuan dan jemput
  LatLng? pickupLocation;
  LatLng? dropoffLocation;

  // ETA & Smart Estimation
  var etaMinutes = 0.obs;
  var etaArrivalClock = ''.obs;
  var etaRangeText = ''.obs;
  var etaTitle = ''.obs;
  var etaSubtitle = ''.obs;
  var orderDistance = 0.0.obs;
  var serviceType = ''.obs;
  var isAkhwatOrder = false.obs;
  var pickupAddress = ''.obs;
  var dropoffAddress = ''.obs;
  var orderPrice = 0.0.obs;
  var discountAmount = 0.0.obs;
  var originalFare = 0.0.obs;
  var promoCode = ''.obs;
  var stops = <Map<String, dynamic>>[].obs;
  var stopFee = 0.0.obs;

  // Variabel Khusus Mai-Titip & Jastip
  var itemDescription = ''.obs;
  var titipItemPrice = 0.0.obs;
  var titipTotalCost = 0.0.obs;
  var titipReceiptImgUrl = ''.obs;
  var notes = ''.obs;
  var titipStatusTitle = ''.obs;
  var titipStatusDesc = ''.obs;
  var titipStep = 1.obs; // 1: cari driver, 2: ke toko, 3: belanja di toko, 4: antar ke pemesan, 5: selesai
  var cashToPayDriver = 0.0.obs;
  var titipItemPaidMaipay = false.obs;

  bool get isTitipOrder => serviceType.value.toLowerCase().contains('titip');

  List<String> get parsedShoppingItems {
    final desc = itemDescription.value.trim();
    if (desc.isEmpty) return [];
    return desc
        .split(RegExp(r'\r?\n|;'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  // Animasi & Rotasi Variabel
  AnimationController? _animController;
  Animation<double>? _latTween;
  Animation<double>? _lngTween;
  LatLng? _oldDriverLocation;
  double _currentBearing = 0.0;
  BitmapDescriptor? _vehicleIcon;
  BitmapDescriptor? _carMarkerIcon;
  BitmapDescriptor? _motorcycleMarkerIcon;

  @override
  void onInit() {
    super.onInit();
    if (Get.arguments != null && Get.arguments is Map) {
      final args = Get.arguments as Map;
      if (args['payment_method'] != null) paymentMethod.value = args['payment_method'].toString();
      if (args['payment_status'] != null) paymentStatus.value = args['payment_status'].toString();
      if (args['qris'] != null && args['qris'] is Map) {
        final q = args['qris'] as Map;
        qrisRef.value = (q['order_ref'] ?? '').toString();
        qrisPayload.value = (q['qris_payload'] ?? '').toString();
        qrisImageBase64.value = (q['qris_image_base64'] ?? '').toString();
      }
    }
    _loadMarkerIcons();
    _createVehicleIcon();
    _setupAnimation();
    _startTracking();
  }

  Future<void> _loadMarkerIcons() async {
    try {
      _carMarkerIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(devicePixelRatio: 2.5),
        'assets/images/car_marker.png',
      );
    } catch (e) {
      debugPrint('Error loading car marker icon in tracking: $e');
    }
    try {
      _motorcycleMarkerIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(devicePixelRatio: 2.5),
        'assets/images/motorcycle_marker.png',
      );
    } catch (e) {
      debugPrint('Error loading motorcycle marker icon in tracking: $e');
    }
  }

  Future<void> _createVehicleIcon() async {
    final ui.PictureRecorder pictureRecorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(pictureRecorder);
    const double size = 80;
    
    // Lingkaran dasar
    final Paint paint = Paint()..color = Colors.blue.shade700;
    canvas.drawCircle(const Offset(size/2, size/2), size/2, paint);
    
    // Border putih
    final Paint borderPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(const Offset(size/2, size/2), size/2 - 2, borderPaint);

    // Panah petunjuk arah (depan kendaraan) menghadap ke atas (0 derajat)
    final Paint arrowPaint = Paint()..color = Colors.white;
    final Path arrowPath = Path();
    arrowPath.moveTo(size/2, 10); // Ujung panah atas
    arrowPath.lineTo(size/2 - 15, size/2 + 5); 
    arrowPath.lineTo(size/2 + 15, size/2 + 5); 
    arrowPath.close();
    canvas.drawPath(arrowPath, arrowPaint);

    final ui.Image image = await pictureRecorder.endRecording().toImage(size.toInt(), size.toInt());
    final ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData != null) {
      _vehicleIcon = BitmapDescriptor.fromBytes(byteData.buffer.asUint8List());
    }
  }

  void _setupAnimation() {
    _animController = AnimationController(vsync: this, duration: const Duration(seconds: 2));
    _animController!.addListener(() {
      if (_latTween != null && _lngTween != null) {
        final animatedLatLng = LatLng(_latTween!.value, _lngTween!.value);
        _setMarker(animatedLatLng, _currentBearing);
      }
    });
  }

  void _startTracking() {
    _fetchOrderData(); // Fetch immediately
    _pollingTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      _fetchOrderData();
    });
  }

  /// Pemicu refresh instan saat notifikasi FCM status driver diterima masuk di foreground.
  Future<void> refreshOrderNow() => _fetchOrderData();

  Future<void> _fetchOrderData() async {
    if (_isFetchingOrder) return;
    _isFetchingOrder = true;
    try {
      final response = await ApiClient.get('/user/orders/track/$orderId?t=${DateTime.now().millisecondsSinceEpoch}');
      if (response.statusCode == 200) {
        var body = jsonDecode(response.body);
        var order = body['data'];
        
        status.value = order['status'];
        OrderSoundService.onOrderStatusObserved(
          family: 'ride',
          orderId: orderId,
          status: (order['status'] ?? '').toString(),
        );
        paymentMethod.value = order['payment_method'] ?? 'cash';
        paymentStatus.value = order['payment_status'] ?? (paymentMethod.value == 'qris' ? 'unpaid' : 'paid');
        if (order['qris_ref'] != null) qrisRef.value = order['qris_ref'].toString();
        if (order['qris_payload'] != null) qrisPayload.value = order['qris_payload'].toString();
        if (order['qris_image_base64'] != null) qrisImageBase64.value = order['qris_image_base64'].toString();
        serviceType.value = order['service_type'] ?? '';
        isAkhwatOrder.value = (order['driver_gender_pref']?.toString().toLowerCase() == 'female');
        pickupAddress.value = order['pickup_address'] ?? '';
        dropoffAddress.value = order['dropoff_address'] ?? '';
        orderPrice.value = double.tryParse(order['price']?.toString() ?? '0') ?? 0;
        discountAmount.value = double.tryParse(order['discount_amount']?.toString() ?? '0') ?? 0;
        originalFare.value = orderPrice.value + discountAmount.value;
        promoCode.value = order['promo_code']?.toString() ?? '';

        if (order['stops'] is List) {
          final parsedStops = <Map<String, dynamic>>[];
          for (final rawStop in (order['stops'] as List)) {
            if (rawStop is Map) {
              parsedStops.add(Map<String, dynamic>.from(rawStop));
            }
          }
          stops.assignAll(parsedStops);
        } else {
          stops.clear();
        }
        stopFee.value = double.tryParse(order['stop_fee']?.toString() ?? '0') ?? 0;
        
        // Simpan data khusus Mai-Titip
        itemDescription.value = order['item_description']?.toString() ?? '';
        titipItemPrice.value = double.tryParse(order['titip_item_price']?.toString() ?? '0') ?? 0;
        titipTotalCost.value = double.tryParse(order['titip_total_cost']?.toString() ?? '') ?? 0;
        titipReceiptImgUrl.value = order['titip_receipt_img_url']?.toString() ?? 
            (order['titip_receipt_img'] != null && order['titip_receipt_img'].toString().isNotEmpty
                ? ApiClient.getImageUrl(order['titip_receipt_img'].toString())
                : '');
        notes.value = order['notes']?.toString() ?? '';
        titipStatusTitle.value = order['titip_status_title']?.toString() ?? '';
        titipStatusDesc.value = order['titip_status_desc']?.toString() ?? '';
        titipStep.value = int.tryParse(order['titip_step']?.toString() ?? '1') ?? 1;

        double shoppingCost = titipTotalCost.value > 0 ? titipTotalCost.value : titipItemPrice.value;
        titipItemPaidMaipay.value = order['titip_item_paid_maipay'] == true ||
            order['titip_item_paid_maipay'] == 1 ||
            order['titip_item_paid_maipay']?.toString() == '1';
        cashToPayDriver.value = double.tryParse(order['cash_to_pay_driver']?.toString() ?? '') ??
            (titipItemPaidMaipay.value ? 0.0 : ((paymentMethod.value == 'cash' ? orderPrice.value : 0) + shoppingCost));

        // Simpan titik jemput / antar dari response
        if (order['pickup_lat'] != null) {
          pickupLocation = LatLng(double.parse(order['pickup_lat'].toString()), double.parse(order['pickup_lng'].toString()));
          dropoffLocation = LatLng(double.parse(order['dropoff_lat'].toString()), double.parse(order['dropoff_lng'].toString()));
          _updateStaticMarkers();
          if (!_hasFetchedRoute) {
            _fetchRoutePolyline();
          }
        }

        if (order['driver_id'] != null) {
          final int? newDriverId = int.tryParse(order['driver_id'].toString());
          if (_lastDriverId != null && newDriverId != null && _lastDriverId != newDriverId) {
            _oldDriverLocation = null;
            markers.remove(const MarkerId('driver'));
            Get.snackbar(
              'Driver Pengganti Ditemukan 🔄',
              'Pesanan Anda sekarang diteruskan oleh ${order['driver_name'] ?? 'driver pengganti'}.',
              backgroundColor: Colors.green.shade700,
              colorText: Colors.white,
              duration: const Duration(seconds: 4),
            );
          }
          _lastDriverId = newDriverId;

          driverData.value = {
            'order_id': order['id'],
            'name': order['driver_name'],
            'vehicle_plate': order['vehicle_plate'],
            'vehicle_brand': order['driver_vehicle_brand'] ?? (order['service_type'] == 'ride_car' ? 'Toyota Avanza' : ''),
            'vehicle_capacity': order['driver_vehicle_capacity'] ?? (order['service_type'] == 'ride_car' ? 4 : 1),
            'vehicle_type': order['driver_vehicle_type'] ?? order['vehicle_type'],
            'phone': order['driver_phone'],
            'driver_photo': order['driver_photo'],
            'driver_rating': order['driver_rating'],
            'unread_count': order['unread_count'],
            'driver_qris_image': order['driver_qris_image'],
            'driver_qris_image_url': order['driver_qris_image_url'],
            'driver_qris_merchant_name': order['driver_qris_merchant_name'],
            'driver_qris_is_active': order['driver_qris_is_active'],
            'service_type': order['service_type'],
            'price': orderPrice.value,
            'titip_total_cost': titipTotalCost.value,
            'titip_item_price': titipItemPrice.value,
            'payment_method': paymentMethod.value,
          };
          
          if (order['driver_lat'] != null && order['driver_lng'] != null) {
            driverLocation.value = LatLng(
              double.parse(order['driver_lat'].toString()),
              double.parse(order['driver_lng'].toString())
            );
            _updateDriverMarker();

            // Pengecekan Peringatan Suara Jarak Dekat Kurir (<= 100 Meter)
            LatLng? targetPoint;
            if (status.value == 'accepted' && pickupLocation != null) {
              targetPoint = pickupLocation;
            } else if (['in_progress', 'on_trip'].contains(status.value) && dropoffLocation != null) {
              targetPoint = dropoffLocation;
            }

            if (targetPoint != null) {
              ProximityAlertService.checkAndTriggerProximityAlert(
                orderId: orderId,
                orderType: (order['service_type'] ?? 'ride').toString(),
                driverLat: driverLocation.value!.latitude,
                driverLng: driverLocation.value!.longitude,
                targetLat: targetPoint.latitude,
                targetLng: targetPoint.longitude,
                phase: status.value == 'accepted' ? 'pickup' : 'dropoff',
                driverName: driverData.value?['name'],
                driverPlate: driverData.value?['vehicle_plate'],
              );
            }
          }
        } else {
          final bool hadDriverBefore = driverData.value != null || _lastDriverId != null;
          _lastDriverId = null;
          driverData.value = null;
          driverLocation.value = null;
          _oldDriverLocation = null;
          markers.remove(const MarkerId('driver'));
          if (hadDriverBefore && status.value == 'pending') {
            Get.snackbar(
              'Mencari Driver Pengganti 🔄',
              'Driver sebelumnya mengalami kendala. Sistem sedang mencarikan driver lain untuk Anda.',
              backgroundColor: Colors.orange.shade800,
              colorText: Colors.white,
              duration: const Duration(seconds: 4),
            );
          }
        }
        
        _calculateETA(order);

        // Navigasi jika selesai
        if (status.value == 'completed') {
          _pollingTimer?.cancel();
          Get.offNamed('/rating', arguments: driverData.value);
        } else if (status.value == 'cancelled') {
          _pollingTimer?.cancel();
          Get.snackbar('Dibatalkan', 'Pesanan ini telah dibatalkan');
          Get.offAllNamed('/home');
        }
      }
    } catch (e) {
      debugPrint('Error tracking order: $e');
    } finally {
      _isFetchingOrder = false;
    }
  }

  static const String _googleApiKey = 'AIzaSyBWbn_419MiSm_i__nTTX4HIANLmkXuNw4';

  Future<void> _fetchRoutePolyline() async {
    if (pickupLocation == null || dropoffLocation == null) return;
    try {
      final wpList = stops
          .map((s) {
            final lat = double.tryParse((s['lat'] ?? 0).toString()) ?? 0.0;
            final lng = double.tryParse((s['lng'] ?? 0).toString()) ?? 0.0;
            return (lat != 0.0 && lng != 0.0) ? '$lat,$lng' : '';
          })
          .where((e) => e.isNotEmpty)
          .toList();
      final wpParam = wpList.isNotEmpty ? '&waypoints=${wpList.join('|')}' : '';
      final url = 'https://maps.googleapis.com/maps/api/directions/json?origin=${pickupLocation!.latitude},${pickupLocation!.longitude}&destination=${dropoffLocation!.latitude},${dropoffLocation!.longitude}$wpParam&key=$_googleApiKey';
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['status'] == 'OK' && data['routes'] != null && (data['routes'] as List).isNotEmpty) {
          final String encodedPolyline = data['routes'][0]['overview_polyline']['points'];
          final List<LatLng> polylineCoordinates = _decodePolyline(encodedPolyline);
          _setRoutePolylines(polylineCoordinates);
          _hasFetchedRoute = true;
        }
      }
    } catch (e) {
      debugPrint('Error fetching directions polyline in tracking: $e');
    }
  }

  void _setRoutePolylines(List<LatLng> coords) {
    if (coords.isEmpty) return;

    // Dual-layer polyline untuk tampilan rute jalan modern & jelas
    polylines[const PolylineId('route_bg')] = Polyline(
      polylineId: const PolylineId('route_bg'),
      points: coords,
      color: const Color(0xFF1E3A8A),
      width: 7,
      jointType: JointType.round,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
    );

    polylines[const PolylineId('route_fg')] = Polyline(
      polylineId: const PolylineId('route_fg'),
      points: coords,
      color: const Color(0xFF2563EB),
      width: 5,
      jointType: JointType.round,
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
    );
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

  void _updateStaticMarkers() {
    final bool isTitip = serviceType.value.toLowerCase().contains('titip');
    final bool isSend = serviceType.value.toLowerCase().contains('send');

    if (pickupLocation != null) {
      String pTitle = isTitip ? '🏪 Toko / Lokasi Belanja' : (isSend ? '📦 Lokasi Paket' : 'Titik Jemput');
      markers[const MarkerId('pickup')] = Marker(
        markerId: const MarkerId('pickup'),
        position: pickupLocation!,
        icon: BitmapDescriptor.defaultMarkerWithHue(isTitip ? BitmapDescriptor.hueCyan : BitmapDescriptor.hueBlue),
        infoWindow: InfoWindow(title: pTitle, snippet: pickupAddress.value),
      );
    }
    if (dropoffLocation != null) {
      String dTitle = isTitip ? '🏠 Alamat Antar Belanja' : (isSend ? '📍 Penerima Paket' : 'Titik Tujuan');
      markers[const MarkerId('dropoff')] = Marker(
        markerId: const MarkerId('dropoff'),
        position: dropoffLocation!,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        infoWindow: InfoWindow(title: dTitle, snippet: dropoffAddress.value),
      );
    }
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
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        infoWindow: InfoWindow(
          title: 'Singgah ${i + 1}',
          snippet: (s['address'] ?? '').toString(),
        ),
      );
    }
  }

  void _updateDriverMarker() {
    if (driverLocation.value == null) return;
    
    final newLocation = driverLocation.value!;
    
    if (_oldDriverLocation == null) {
      _oldDriverLocation = newLocation;
      _setMarker(newLocation, _currentBearing);
      if (isAutoFollow.value) {
        _animateCameraToDriver(newLocation, isInitial: true);
      }
      return;
    }

    if (_oldDriverLocation!.latitude == newLocation.latitude && _oldDriverLocation!.longitude == newLocation.longitude) {
      return;
    }

    _currentBearing = _calculateBearing(_oldDriverLocation!, newLocation);
    
    _latTween = Tween<double>(begin: _oldDriverLocation!.latitude, end: newLocation.latitude).animate(_animController!);
    _lngTween = Tween<double>(begin: _oldDriverLocation!.longitude, end: newLocation.longitude).animate(_animController!);
    
    _animController!.reset();
    _animController!.forward();

    _oldDriverLocation = newLocation;

    if (isAutoFollow.value) {
      _animateCameraToDriver(newLocation);
    }
  }

  void _animateCameraToDriver(LatLng target, {bool isInitial = false}) {
    if (mapController == null) return;
    
    _isProgrammaticCameraMove = true;
    
    final bool isTripInProgress = status.value == 'in_progress';
    // Di status in_progress (membawa penumpang), jika mode navigasi aktif, gunakan tilt 48° dan rotasikan bearing searah arah jalan driver
    final double targetZoom = isTripInProgress ? 17.5 : (isInitial ? 16.2 : 16.8);
    final double targetTilt = (isTripInProgress && isNavigationPerspective.value) ? 48.0 : 0.0;
    final double targetBearing = (isTripInProgress && isNavigationPerspective.value && _currentBearing != 0.0)
        ? _currentBearing
        : 0.0;

    mapController!.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: target,
          zoom: targetZoom,
          tilt: targetTilt,
          bearing: targetBearing,
        ),
      ),
    ).then((_) {
      Future.delayed(const Duration(milliseconds: 350), () {
        _isProgrammaticCameraMove = false;
      });
    }).catchError((_) {
      _isProgrammaticCameraMove = false;
    });
  }

  void onUserDragMap() {
    if (!_isProgrammaticCameraMove) {
      isAutoFollow.value = false;
    }
  }

  void focusOnDriver({bool enable3d = true}) {
    isAutoFollow.value = true;
    if (enable3d && status.value == 'in_progress') {
      isNavigationPerspective.value = true;
    }
    if (driverLocation.value != null) {
      _animateCameraToDriver(driverLocation.value!);
    } else if (pickupLocation != null) {
      mapController?.animateCamera(CameraUpdate.newLatLngZoom(pickupLocation!, 16.5));
    }
  }

  void togglePerspective() {
    isNavigationPerspective.value = !isNavigationPerspective.value;
    focusOnDriver(enable3d: isNavigationPerspective.value);
  }

  void showOverview() {
    if (mapController == null) return;
    _isProgrammaticCameraMove = true;
    isAutoFollow.value = false;

    List<LatLng> points = [];
    if (driverLocation.value != null) points.add(driverLocation.value!);
    if (pickupLocation != null) points.add(pickupLocation!);
    for (final s in stops) {
      final double lat = double.tryParse((s['lat'] ?? 0).toString()) ?? 0.0;
      final double lng = double.tryParse((s['lng'] ?? 0).toString()) ?? 0.0;
      if (lat != 0.0 && lng != 0.0) points.add(LatLng(lat, lng));
    }
    if (dropoffLocation != null) points.add(dropoffLocation!);

    if (points.isEmpty) return;

    if (points.length == 1) {
      mapController!.animateCamera(CameraUpdate.newLatLngZoom(points.first, 15)).then((_) {
        Future.delayed(const Duration(milliseconds: 400), () => _isProgrammaticCameraMove = false);
      });
      return;
    }

    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;

    for (var p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }

    final bounds = LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );

    mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 70),
    ).then((_) {
      Future.delayed(const Duration(milliseconds: 400), () => _isProgrammaticCameraMove = false);
    }).catchError((_) {
      _isProgrammaticCameraMove = false;
    });
  }

  void _setMarker(LatLng pos, double rotation) {
    final vType = (driverData.value?['vehicle_type'] ?? serviceType.value).toString().toLowerCase();
    final bool isCar = vType.contains('car') || vType.contains('mobil');

    final BitmapDescriptor iconToUse = isCar
        ? (_carMarkerIcon ?? _vehicleIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure))
        : (_motorcycleMarkerIcon ?? _vehicleIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange));

    final String driverTitle = isCar ? 'Driver MaiCar' : 'Driver MaiRide';

    markers[const MarkerId('driver')] = Marker(
      markerId: const MarkerId('driver'),
      position: pos,
      rotation: rotation,
      flat: true,
      anchor: const Offset(0.5, 0.5),
      icon: iconToUse,
      infoWindow: InfoWindow(title: driverData.value?['name'] ?? driverTitle),
    );
  }

  double _calculateBearing(LatLng start, LatLng end) {
    final double startLat = start.latitude * pi / 180;
    final double startLng = start.longitude * pi / 180;
    final double endLat = end.latitude * pi / 180;
    final double endLng = end.longitude * pi / 180;

    final double dLng = endLng - startLng;

    final double y = sin(dLng) * cos(endLat);
    final double x = cos(startLat) * sin(endLat) - sin(startLat) * cos(endLat) * cos(dLng);
    
    final double bearing = atan2(y, x);
    return (bearing * 180 / pi + 360) % 360;
  }

  void setMapController(GoogleMapController controller) {
    mapController = controller;
    if (driverLocation.value != null) {
      _animateCameraToDriver(driverLocation.value!, isInitial: true);
    } else if (pickupLocation != null) {
      mapController?.animateCamera(CameraUpdate.newLatLngZoom(pickupLocation!, 16));
    }
  }

  Future<void> cancelOrder(String reason) async {
    if (isCancelling.value) return;
    isCancelling.value = true;
    try {
      final response = await ApiClient.post('/user/orders/cancel', {
        'order_id': orderId,
        'reason': reason
      });
      if (response.statusCode == 200) {
        _pollingTimer?.cancel();
        Get.offAllNamed('/home');
        Get.snackbar('Dibatalkan', 'Pesanan berhasil dibatalkan', backgroundColor: Colors.orange, colorText: Colors.white);
      } else {
        var body = jsonDecode(response.body);
        Get.snackbar('Gagal', body['message'] ?? 'Gagal membatalkan pesanan', backgroundColor: Colors.red, colorText: Colors.white);
        // Segera sinkronkan status terbaru (mis. driver baru saja menerima order di server)
        await _fetchOrderData();
      }
    } catch (e) {
      debugPrint('Cancel error: $e');
    } finally {
      isCancelling.value = false;
    }
  }

  void _calculateETA(dynamic order) {
    String st = status.value;
    String vType = (order['service_type'] ?? 'motor').toString().toLowerCase();
    bool isCar = vType.contains('car') || vType.contains('mobil');
    bool isTitip = vType.contains('titip');

    double dist = double.tryParse(order['distance']?.toString() ?? '0') ?? 0.0;
    if (dist <= 0 && pickupLocation != null && dropoffLocation != null) {
      dist = _haversineDistance(pickupLocation!, dropoffLocation!);
    }
    if (dist <= 0) dist = 2.0;
    orderDistance.value = dist;
    serviceType.value = vType;

    if (st == 'pending') {
      int baseMinutes = isCar ? (dist * 3.0 + 5).round() : (dist * 2.4 + 3).round();
      if (isTitip) baseMinutes += 12;
      if (baseMinutes < 3) baseMinutes = 3;

      int minMin = baseMinutes;
      int maxMin = (baseMinutes * 1.3).round();
      if (maxMin <= minMin) maxMin = minMin + 4;

      etaMinutes.value = baseMinutes;
      etaRangeText.value = '$minMin-$maxMin mnt';
      DateTime arrival = DateTime.now().add(Duration(minutes: (minMin + maxMin) ~/ 2));
      etaArrivalClock.value = 'Tiba ~${arrival.hour.toString().padLeft(2, '0')}:${arrival.minute.toString().padLeft(2, '0')}';
      etaTitle.value = isTitip
          ? 'Mencari Driver Mai-Titip...'
          : (isCar ? 'Mencari Driver MaiCar...' : 'Mencari Driver MaiRide...');
      etaSubtitle.value = isTitip
          ? 'Jangan keluar dulu, butuh waktu 1-2 menit mencari driver.'
          : 'Jangan keluar dulu, butuh waktu 1-2 menit mencari driver.';
      titipStep.value = 1;
    } else if (st == 'accepted') {
      int pickupMin = 4;
      if (driverLocation.value != null && pickupLocation != null) {
        double dKm = _haversineDistance(driverLocation.value!, pickupLocation!);
        pickupMin = isCar ? (dKm / 0.4).ceil() : (dKm / 0.5).ceil();
      }
      if (pickupMin < 2) pickupMin = 2;
      if (pickupMin > 45) pickupMin = 45;

      etaMinutes.value = pickupMin;
      etaRangeText.value = '~$pickupMin mnt';
      DateTime arrival = DateTime.now().add(Duration(minutes: pickupMin));
      etaArrivalClock.value = 'Tiba ~${arrival.hour.toString().padLeft(2, '0')}:${arrival.minute.toString().padLeft(2, '0')}';
      etaTitle.value = isTitip
          ? 'Driver Menuju Lokasi Belanja 🏪'
          : (isCar ? 'Driver MaiCar Menuju Lokasi Anda' : 'Driver MaiRide Menuju Lokasi Anda');
      etaSubtitle.value = isTitip
          ? 'Driver sedang menuju toko untuk membelikan barang Anda (~$pickupMin mnt)'
          : 'Estimasi tiba di titik jemput: ~$pickupMin mnt (${etaArrivalClock.value})';
      titipStep.value = 2;
    } else if (st == 'arrived') {
      etaMinutes.value = 0;
      etaRangeText.value = 'Sedang Belanja';
      etaArrivalClock.value = 'Di Toko';
      etaTitle.value = isTitip
          ? 'Driver Sedang Berbelanja di Toko 🛍️'
          : 'Driver Telah Tiba di Titik Jemput';
      etaSubtitle.value = isTitip
          ? 'Driver sedang menyiapkan dan membayar belanjaan Anda di kasir.'
          : 'Driver sudah sampai dan sedang menunggu Anda.';
      titipStep.value = 3;
    } else if (st == 'in_progress') {
      int tripMin = isCar ? (dist * 3.0 + 5).round() : (dist * 2.4 + 3).round();
      if (driverLocation.value != null && dropoffLocation != null) {
        double dKm = _haversineDistance(driverLocation.value!, dropoffLocation!);
        tripMin = isCar ? (dKm / 0.45).ceil() : (dKm / 0.5).ceil();
      }
      if (tripMin < 2) tripMin = 2;
      if (tripMin > 60) tripMin = 60;

      etaMinutes.value = tripMin;
      etaRangeText.value = '~$tripMin mnt';
      DateTime arrival = DateTime.now().add(Duration(minutes: tripMin));
      etaArrivalClock.value = 'Tiba ~${arrival.hour.toString().padLeft(2, '0')}:${arrival.minute.toString().padLeft(2, '0')}';
      etaTitle.value = isTitip
          ? 'Belanja Selesai! Driver Mengantar ke Anda 🛵'
          : (isCar ? 'Dalam Perjalanan MaiCar Menuju Tujuan' : 'Dalam Perjalanan MaiRide Menuju Tujuan');
      etaSubtitle.value = isTitip
          ? 'Driver dalam perjalanan mengantarkan belanjaan ke lokasi Anda (~$tripMin mnt)'
          : 'Estimasi sampai tujuan: ~$tripMin mnt (${etaArrivalClock.value})';
      titipStep.value = 4;
    } else {
      etaMinutes.value = 0;
      etaArrivalClock.value = '';
      etaRangeText.value = '';
      etaTitle.value = '';
      etaSubtitle.value = '';
      titipStep.value = 5;
    }
  }

  double _haversineDistance(LatLng p1, LatLng p2) {
    const double r = 6371;
    final double dLat = (p2.latitude - p1.latitude) * pi / 180;
    final double dLng = (p2.longitude - p1.longitude) * pi / 180;
    final double a = sin(dLat / 2) * sin(dLat / 2) +
        cos(p1.latitude * pi / 180) * cos(p2.latitude * pi / 180) *
        sin(dLng / 2) * sin(dLng / 2);
    final double c = 2 * asin(sqrt(a));
    return r * c;
  }

  void showQrisModal(BuildContext context) {
    QrisPaymentSheet.show(
      context: context,
      orderRef: qrisRef.value.isNotEmpty ? qrisRef.value : 'ORD-MJ-$orderId',
      amount: orderPrice.value,
      qrisPayload: qrisPayload.value.isNotEmpty ? qrisPayload.value : null,
      qrisImageBase64: qrisImageBase64.value.isNotEmpty ? qrisImageBase64.value.replaceFirst('data:image/png;base64,', '') : null,
      checkEndpoint: '/user/orders/checkQrisStatus/$orderId',
      onSuccess: () {
        paymentStatus.value = 'paid';
        _fetchOrderData();
      },
    );
  }

  @override
  void onClose() {
    _pollingTimer?.cancel();
    _animController?.dispose();
    super.onClose();
  }
}
