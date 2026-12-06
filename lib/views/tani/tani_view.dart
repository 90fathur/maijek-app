import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:get/get.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import '../../core/theme.dart';
import '../../core/map_style.dart';
import '../../controllers/auth_controller.dart';
import '../promo/promo_modal.dart';
import '../../controllers/order_controller.dart';
import '../../widgets/quick_destination_chips.dart';
import '../../widgets/default_pickup_note_bar.dart';
import '../../widgets/nearby_driver_status_pill.dart';
import '../home/location_search_view.dart';
import '../wallet/topup_view.dart';
import '../wallet/insufficient_balance_sheet.dart';
import '../titip/titip_places_modal.dart';

class TaniView extends StatefulWidget {
  const TaniView({super.key});

  @override
  State<TaniView> createState() => _TaniViewState();
}

class _TaniViewState extends State<TaniView> {
  final AuthController authController = Get.find<AuthController>();
  final OrderController orderController = Get.put(OrderController());
  GoogleMapController? mapController;
  LatLng? _userCurrentLatLng;
  LatLng? _currentMapCenter;
  final ValueNotifier<bool> _isMapDragging = ValueNotifier<bool>(false);
  String _storeNameFromDb = '';
  int _geocodeSeq = 0;
  DateTime? _suppressCameraIdleUntil;
  LatLng? _lockedMapTarget;
  bool _hasReorderData = false;

  // Step Wizard: 1 = Mau Beli Apa?, 2 = Toko Tani Mana?, 3 = Diantar ke Mana?, 4 = Ringkasan & Cari Driver
  int _step = 1;
  final TextEditingController _itemDescController = TextEditingController();
  final TextEditingController _itemPriceController = TextEditingController();
  final TextEditingController _placeDetailController = TextEditingController();

  static const Color primaryGreen = Color(0xFF15803D);
  static const Color darkGreen = Color(0xFF166534);
  static const Color lightGreenBg = Color(0xFFF0FDF4);
  static const Color borderGreen = Color(0xFFBBF7D0);

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    final Map<String, dynamic>? reorder = (args is Map && args['reorder'] is Map)
        ? Map<String, dynamic>.from(args['reorder'])
        : null;

    if (reorder != null) {
      _hasReorderData = true;
      orderController.fetchSettings();
      authController.fetchProfile();
      _initReorderTani(reorder);
    } else {
      // Reset state & pastikan kendaraan mai_tani_motor
      orderController.reset();
      orderController.currentState.value = OrderState.idle;
      orderController.selectedVehicle.value = 'mai_tani_motor';
      orderController.fetchSettings(); // Tarik tarif & sistem terbaru dari server
      authController.fetchProfile(); // Refresh saldo

      _itemDescController.text = orderController.itemDescription.value;
      if (orderController.titipItemPrice.value > 0) {
        _itemPriceController.text = orderController.titipItemPrice.value.toInt().toString();
      }
      _placeDetailController.text = orderController.notes.value;
    }
    orderController.startPollingNearbyDrivers();
  }

  Future<void> _initReorderTani(Map<String, dynamic> reorder) async {
    await orderController.applyReorderData(reorder, defaultVehicle: 'mai_tani_motor');
    if (!mounted) return;
    _itemDescController.text = orderController.itemDescription.value;
    if (orderController.titipItemPrice.value > 0) {
      _itemPriceController.text = orderController.titipItemPrice.value.toInt().toString();
    }
    _placeDetailController.text = orderController.notes.value;

    if (orderController.pickupLocation.value.latitude != 0 &&
        orderController.dropoffLocation.value.latitude != 0) {
      orderController.updatePickupMarker();
      orderController.updateDropoffMarker();
      setState(() {
        _step = 4;
      });
      _fitRouteBounds();
    }
  }

  @override
  void dispose() {
    orderController.stopPollingNearbyDrivers();
    _isMapDragging.dispose();
    _itemDescController.dispose();
    _itemPriceController.dispose();
    _placeDetailController.dispose();
    super.dispose();
  }

  Future<void> _getUserLocation() async {
    if (_hasReorderData) return;
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return;
      }
      
      if (permission == LocationPermission.deniedForever) return;

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 8),
      );
      LatLng userLatLng = LatLng(position.latitude, position.longitude);
      _userCurrentLatLng = userLatLng;
      _currentMapCenter ??= userLatLng;
      
      // Sesuai alur MaiTani: Lokasi Tujuan / Pengantaran otomatis difokuskan ke koordinat pemesan
      if (orderController.dropoffLocation.value.latitude == 0) {
        await orderController.setDropoff(userLatLng);
      }
      
      // Geser peta fokus langsung ke koordinat pemesan jika toko belum ditentukan
      if (mounted && orderController.pickupLocation.value.latitude == 0) {
        _moveCameraProgrammatically(userLatLng, zoom: 16);
      }
    } catch (e) {
      debugPrint("Gagal mengambil lokasi GPS: $e");
    }
  }

  void _onMapCreated(GoogleMapController controller) {
    mapController = controller;
    _getUserLocation();
  }

  void _fitRouteBounds() {
    if (orderController.pickupLocation.value.latitude != 0 && orderController.dropoffLocation.value.latitude != 0) {
      LatLngBounds bounds;
      if (orderController.pickupLocation.value.latitude > orderController.dropoffLocation.value.latitude) {
        bounds = LatLngBounds(southwest: orderController.dropoffLocation.value, northeast: orderController.pickupLocation.value);
      } else {
        bounds = LatLngBounds(southwest: orderController.pickupLocation.value, northeast: orderController.dropoffLocation.value);
      }
      mapController?.animateCamera(CameraUpdate.newLatLngBounds(bounds, 80));
    }
  }

  void _moveCameraProgrammatically(LatLng target, {double zoom = 17}) {
    _currentMapCenter = target;
    _lockedMapTarget = target;
    _suppressCameraIdleUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    mapController?.animateCamera(CameraUpdate.newLatLngZoom(target, zoom));
  }

  void _onCameraMove(CameraPosition position) {
    _currentMapCenter = position.target;
    if (!_isMapDragging.value) {
      _isMapDragging.value = true;
    }
  }

  void _onCameraIdle() async {
    if (_isMapDragging.value) {
      _isMapDragging.value = false;
    }
    if (_currentMapCenter == null) return;

    // Hanya sinkronkan koordinat dari pin tengah saat berada di Langkah 2 (Toko) atau Langkah 3 (Tujuan)
    if (_step != 2 && _step != 3) return;

    // Abaikan camera idle yang dipicu animasi programatis dari pilihan modal / pencarian / perpindahan step
    if (_suppressCameraIdleUntil != null && DateTime.now().isBefore(_suppressCameraIdleUntil!)) {
      return;
    }
    if (_lockedMapTarget != null) {
      final distFromLocked = Geolocator.distanceBetween(
        _currentMapCenter!.latitude,
        _currentMapCenter!.longitude,
        _lockedMapTarget!.latitude,
        _lockedMapTarget!.longitude,
      );
      if (distFromLocked < 35.0) {
        return;
      }
      _lockedMapTarget = null;
    }

    final state = orderController.currentState.value;
    if (_step == 2 && state == OrderState.idle) {
      final target = _currentMapCenter!;
      _storeNameFromDb = '';
      orderController.pickupLocation.value = target;
      _reverseGeocodeCenter(isPickup: true, targetPoint: target);
    } else if (_step == 3 && state == OrderState.selectingDropoff) {
      final target = _currentMapCenter!;
      orderController.dropoffLocation.value = target;
      _reverseGeocodeCenter(isPickup: false, targetPoint: target);
    }
  }

  Future<void> _reverseGeocodeCenter({required bool isPickup, LatLng? targetPoint}) async {
    final target = targetPoint ?? _currentMapCenter;
    if (target == null) return;
    final int seq = ++_geocodeSeq;
    try {
      String addr = await orderController.getAddressFromLatLng(target);
      if (mounted && seq == _geocodeSeq) {
        if (isPickup) {
          orderController.pickupLocation.value = target;
          orderController.pickupAddress.value = addr;
        } else {
          orderController.dropoffLocation.value = target;
          orderController.dropoffAddress.value = addr;
        }
      }
    } catch (e) {
      debugPrint('Reverse geocode error: $e');
    }
  }

  void _onMapTap(LatLng location) {
    if ((_step != 2 && _step != 3) || orderController.currentState.value == OrderState.ready) return;
    _lockedMapTarget = null;
    _suppressCameraIdleUntil = null;
    _currentMapCenter = location;
    mapController?.animateCamera(CameraUpdate.newLatLng(location));
  }

  Future<void> _openTaniPlacesModal() async {
    final result = await TitipPlacesModal.show(
      context,
      userLocation: _userCurrentLatLng ?? (orderController.dropoffLocation.value.latitude != 0
          ? orderController.dropoffLocation.value
          : null),
      initialCategory: 'Pertanian',
    );

    if (result != null && result['latLng'] != null) {
      final LatLng loc = result['latLng'];
      if (loc.latitude == 0 && loc.longitude == 0) {
        Get.snackbar(
          'Koordinat Toko Tidak Valid',
          'Lokasi toko ini belum memiliki titik peta yang akurat. Silakan cari atau geser peta secara manual.',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.orange.shade800,
          colorText: Colors.white,
        );
        return;
      }
      final String storeName = result['name'] ?? 'Toko Pertanian';
      final String fullAddr = result['fullAddress'] ?? '$storeName - ${result['address'] ?? ''}';

      _geocodeSeq++;
      _storeNameFromDb = storeName;
      orderController.pickupLocation.value = loc;
      orderController.pickupAddress.value = fullAddr;
      orderController.removePickupMarker();

      orderController.currentState.value = OrderState.idle;
      _moveCameraProgrammatically(loc, zoom: 17);

      Get.snackbar(
        'Toko Pertanian Dipilih',
        'Titik diarahkan ke $storeName. Anda dapat menggeser peta untuk menyesuaikan titiknya.',
        snackPosition: SnackPosition.TOP,
        backgroundColor: darkGreen,
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.all(12),
        borderRadius: 10,
        icon: const Icon(Icons.agriculture_rounded, color: Colors.white),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // 1. Map Layer
          kIsWeb 
          ? Container(
              color: const Color(0xFFE5E9EA),
              child: const Center(child: Text('Peta Google Maps (Hanya tampil di HP asli)')),
            )
          : Obx(() => GoogleMap(
              style: MapStyle.cleanStyle,
              initialCameraPosition: const CameraPosition(
                target: LatLng(-3.421586, 119.342158),
                zoom: 15,
              ),
              myLocationEnabled: true,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              onMapCreated: _onMapCreated,
              onCameraMove: _onCameraMove,
              onCameraIdle: _onCameraIdle,
              onTap: _onMapTap,
              markers: Set<Marker>.of(orderController.markers.values),
              polylines: Set<Polyline>.of(orderController.polylines.values),
            )),

          // 2. Center Marker (Floating Pin for Map Dragging - Muncul di Langkah 2 & 3)
          if (_step == 2 || _step == 3)
            Builder(builder: (context) {
              final bool isPickup = (_step == 2);
              final String title = isPickup
                  ? (_storeNameFromDb.isNotEmpty ? 'Toko: $_storeNameFromDb' : 'Titik Toko Pertanian')
                  : 'Titik Sawah / Kebun / Rumah';
              final Color pinColor = isPickup ? primaryGreen : Colors.red.shade700;
              final IconData pinIcon = isPickup ? Icons.agriculture_rounded : Icons.home_rounded;

              return IgnorePointer(
                ignoring: true,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 36.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Badge Keterangan Titik
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          margin: const EdgeInsets.symmetric(horizontal: 24),
                          decoration: BoxDecoration(
                            color: isPickup ? darkGreen : const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: const [
                              BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3)),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(pinIcon, color: Colors.white, size: 14),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      title,
                                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              ValueListenableBuilder<bool>(
                                valueListenable: _isMapDragging,
                                builder: (context, dragging, _) {
                                  return Text(
                                    dragging
                                        ? 'Lepaskan peta untuk mengunci titik'
                                        : (isPickup ? 'Geser peta ke lokasi toko tani yang pas' : 'Geser peta ke titik sawah/rumah Anda'),
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 10),
                                    textAlign: TextAlign.center,
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        // Pin Icon dengan animasi mengangkat saat peta digeser
                        ValueListenableBuilder<bool>(
                          valueListenable: _isMapDragging,
                          builder: (context, dragging, _) {
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              transform: Matrix4.translationValues(0, dragging ? -12 : 0, 0),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Icon(Icons.location_on, size: 48, color: pinColor),
                                  Positioned(
                                    top: 8,
                                    child: Icon(pinIcon, size: 18, color: Colors.white),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        // Titik bayangan tanah
                        Container(
                          width: 10,
                          height: 5,
                          decoration: const BoxDecoration(
                            color: Colors.black38,
                            borderRadius: BorderRadius.all(Radius.elliptical(10, 5)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),

          // 3. Floating App Bar (Back Button + Nearby Driver Status)
          Positioned(
            top: MediaQuery.of(context).padding.top + 16,
            left: 16,
            right: 16,
            child: Row(
              children: [
                _buildBackButton(),
                const SizedBox(width: 10),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: NearbyDriverStatusPill(orderController: orderController),
                  ),
                ),
              ],
            ),
          ),

          // 4. My Location FAB
          Positioned(
            top: MediaQuery.of(context).padding.top + 80,
            right: 16,
            child: (_step == 2 || _step == 3)
              ? FloatingActionButton(
                  mini: true,
                  backgroundColor: Colors.white,
                  onPressed: () async {
                    await _getUserLocation();
                    if (_userCurrentLatLng != null) {
                      _currentMapCenter = _userCurrentLatLng;
                      mapController?.animateCamera(CameraUpdate.newLatLngZoom(_userCurrentLatLng!, 17));
                    }
                  },
                  child: const Icon(Icons.my_location, color: primaryGreen),
                )
              : const SizedBox.shrink(),
          ),

          // 5. Dynamic Bottom Sheet (Alur Wizard 4 Langkah MaiTani)
          Positioned(
            bottom: 0, left: 0, right: 0,
            child: _step == 1
                ? _buildStep1WhatToBuy()
                : _step == 2
                    ? _buildStep2WhereToBuy()
                    : _step == 3
                        ? _buildStep3WhereToDeliver()
                        : _buildPriceSheet(),
          ),
        ],
      ),
    );
  }

  Widget _buildBackButton() {
    return InkWell(
      onTap: () {
        FocusScope.of(context).unfocus();
        if (_step == 4) {
          orderController.removeDropoffMarker();
          orderController.currentState.value = OrderState.selectingDropoff;
          setState(() {
            _step = 3;
          });
          if (orderController.dropoffLocation.value.latitude != 0) {
            _currentMapCenter = orderController.dropoffLocation.value;
            mapController?.animateCamera(CameraUpdate.newLatLngZoom(orderController.dropoffLocation.value, 17));
          }
        } else if (_step == 3) {
          orderController.removePickupMarker();
          orderController.currentState.value = OrderState.idle;
          setState(() {
            _step = 2;
          });
          if (orderController.pickupLocation.value.latitude != 0) {
            _currentMapCenter = orderController.pickupLocation.value;
            mapController?.animateCamera(CameraUpdate.newLatLngZoom(orderController.pickupLocation.value, 17));
          }
        } else if (_step == 2) {
          setState(() {
            _step = 1;
          });
        } else {
          Get.back();
        }
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10)]),
        child: const Icon(Icons.arrow_back, color: AppTheme.textMain),
      ),
    );
  }

  Widget _buildStepIndicator(int currentStep) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          _buildStepBadge(1, 'Kebutuhan Tani', currentStep >= 1, currentStep == 1),
          Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 4), color: currentStep >= 2 ? primaryGreen : Colors.grey.shade300)),
          _buildStepBadge(2, 'Toko Tani', currentStep >= 2, currentStep == 2),
          Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 4), color: currentStep >= 3 ? primaryGreen : Colors.grey.shade300)),
          _buildStepBadge(3, 'Tujuan Antar', currentStep >= 3, currentStep == 3),
        ],
      ),
    );
  }

  Widget _buildStepBadge(int stepNum, String title, bool isDoneOrCurrent, bool isCurrent) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: isCurrent ? primaryGreen : (isDoneOrCurrent ? darkGreen : Colors.grey.shade300),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: isDoneOrCurrent && !isCurrent
              ? const Icon(Icons.check, size: 14, color: Colors.white)
              : Text(
                  '$stepNum',
                  style: TextStyle(
                    color: isCurrent ? Colors.white : Colors.grey.shade600,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
        const SizedBox(width: 4),
        Text(
          title,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
            color: isCurrent ? primaryGreen : (isDoneOrCurrent ? Colors.black87 : Colors.grey.shade500),
          ),
        ),
      ],
    );
  }

  Widget _buildInspirationChip(String label, String insertText) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        avatar: null,
        label: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: darkGreen)),
        backgroundColor: lightGreenBg,
        side: const BorderSide(color: borderGreen),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onPressed: () {
          if (_itemDescController.text.trim().isEmpty) {
            _itemDescController.text = insertText;
          } else {
            _itemDescController.text = '${_itemDescController.text.trim()}\n• $insertText';
          }
          orderController.itemDescription.value = _itemDescController.text;
        },
      ),
    );
  }

  Widget _buildStep1WhatToBuy() {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 20, offset: Offset(0, -5))],
      ),
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildStepIndicator(1),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: primaryGreen.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.agriculture_rounded, color: primaryGreen, size: 24),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Kebutuhan Pertanian Apa? 🌾',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Pestisida, pupuk, bibit, tangki semprot. Driver siap carikan!',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Quick Inspiration Chips
            const Text(
              'Contoh Kebutuhan Tani Cepat:',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildInspirationChip('🧪 Pestisida', '1 botol Pestisida Roundup / Gramoxone 1L'),
                  _buildInspirationChip('🌾 Pupuk NPK', 'Pupuk NPK Mutiara 16-16-16 (1 karung / eceran)'),
                  _buildInspirationChip('🌱 Benih Padi', '1 kantong Benih Padi Unggul Ciherang'),
                  _buildInspirationChip('🌽 Benih Jagung', '1 bungkus Benih Jagung Hibrida Bisi'),
                  _buildInspirationChip('🧰 Tangki Semprot', '1 unit Tangki Semprot Elektrik Sprayer 16L'),
                  _buildInspirationChip('🍄 Fungisida', '1 bungkus Antracol / Score 250 EC'),
                  _buildInspirationChip('🪴 Pupuk Hayati', '1 botol Pupuk Organik Cair (POC) / EM4'),
                  _buildInspirationChip('🔪 Cangkul / Sabit', '1 buah Sabit Rumput Petani Tajam'),
                  _buildInspirationChip('🥾 Sepatu Boot', '1 pasang Sepatu Boot Petani Panjang'),
                  _buildInspirationChip('💧 Mulsa / Selang', '1 rol Plastik Mulsa Hitam Perak'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            // Textarea Daftar Kebutuhan Tani
            TextField(
              controller: _itemDescController,
              onChanged: (val) => orderController.itemDescription.value = val,
              maxLines: 3,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Daftar Alat / Bahan Pertanian (Wajib)',
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: primaryGreen),
                hintText: 'Contoh:\n1. Pestisida Roundup 1 Liter (1 botol)\n2. Pupuk NPK Mutiara 5 Kg\n3. Mata semprot tangki kuningan',
                hintStyle: const TextStyle(fontSize: 11.5, color: Colors.grey),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: primaryGreen, width: 1.8),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Estimasi Biaya Belanja Tani
            TextField(
              controller: _itemPriceController,
              keyboardType: TextInputType.number,
              onChanged: (val) {
                orderController.titipItemPrice.value = double.tryParse(val.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
              },
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                labelText: 'Estimasi Biaya Belanja / Talangan (Wajib)',
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: primaryGreen),
                prefixText: 'Rp ',
                hintText: 'Contoh: 150000',
                hintStyle: const TextStyle(fontSize: 11.5, color: Colors.grey),
                prefixIcon: const Icon(Icons.account_balance_wallet_outlined, size: 20, color: primaryGreen),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: primaryGreen, width: 1.8),
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Informasi Talangan
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: lightGreenBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderGreen),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: primaryGreen, size: 16),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Driver menalangi pembelian kebutuhan pertanian di toko terlebih dahulu. Pembeli mengganti biaya fisik belanja secara TUNAI ke Driver.',
                      style: TextStyle(color: darkGreen, fontSize: 11, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Tombol Selanjutnya
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  final desc = _itemDescController.text.trim();
                  final priceText = _itemPriceController.text.replaceAll(RegExp(r'[^0-9]'), '');
                  final price = double.tryParse(priceText) ?? 0;

                  if (desc.isEmpty) {
                    Get.snackbar(
                      'Pesanan Belum Diisi',
                      'Silakan tulis alat/bahan pertanian yang ingin dibelikan atau pilih dari contoh cepat.',
                      snackPosition: SnackPosition.TOP,
                      backgroundColor: Colors.orange.shade800,
                      colorText: Colors.white,
                    );
                    return;
                  }
                  if (price <= 0) {
                    Get.snackbar(
                      'Estimasi Biaya Wajib',
                      'Silakan masukkan estimasi harga barang untuk dana talangan Driver.',
                      snackPosition: SnackPosition.TOP,
                      backgroundColor: Colors.orange.shade800,
                      colorText: Colors.white,
                    );
                    return;
                  }

                  orderController.itemDescription.value = desc;
                  orderController.titipItemPrice.value = price;
                  FocusScope.of(context).unfocus();

                  setState(() {
                    _step = 2;
                  });

                  LatLng target = orderController.pickupLocation.value.latitude != 0
                      ? orderController.pickupLocation.value
                      : (_userCurrentLatLng ?? const LatLng(-3.421586, 119.342158));
                  if (orderController.pickupLocation.value.latitude == 0) {
                    orderController.pickupLocation.value = target;
                    _reverseGeocodeCenter(isPickup: true, targetPoint: target);
                  }
                  _moveCameraProgrammatically(target, zoom: 17);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 2,
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Lanjut: Pilih Toko Pertanian ➔', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep2WhereToBuy() {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 20, offset: Offset(0, -5))],
      ),
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildStepIndicator(2),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: primaryGreen.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.storefront_rounded, color: primaryGreen, size: 22),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Toko Pertanian Mana? 🏪',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Geser pin peta atau pilih dari Toko Tani rekomendasi Maijek',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Kartu Lokasi Toko
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.backgroundLight,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderGreen, width: 1.2),
              ),
              child: Row(
                children: [
                  const Icon(Icons.location_on, color: primaryGreen, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _storeNameFromDb.isNotEmpty ? 'Toko Tani: $_storeNameFromDb' : 'Titik Toko Pertanian',
                          style: const TextStyle(fontSize: 11, color: darkGreen, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Obx(() => Text(
                          orderController.pickupAddress.value.isEmpty
                              ? 'Geser peta untuk menentukan titik toko...'
                              : orderController.pickupAddress.value,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        )),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.search, color: primaryGreen, size: 22),
                    tooltip: 'Cari Nama Toko / Alamat',
                    onPressed: () async {
                      var result = await Get.to(() => const LocationSearchView(), arguments: 'pickup');
                      if (result != null && result is Map) {
                        LatLng loc = result['latLng'];
                        if (loc.latitude == 0 && loc.longitude == 0) return;
                        _geocodeSeq++;
                        _storeNameFromDb = '';
                        orderController.pickupLocation.value = loc;
                        orderController.pickupAddress.value = result['address'] ?? 'Toko Pertanian';
                        orderController.removePickupMarker();
                        _moveCameraProgrammatically(loc, zoom: 17);
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // Shortcut Toko Pertanian Populer
            InkWell(
              onTap: _openTaniPlacesModal,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFF0FDF4), Color(0xFFDCFCE7)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF86EFAC)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.agriculture_rounded, color: primaryGreen, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pilih dari Toko Pertanian Rekomendasi Maijek',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: darkGreen),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: darkGreen, size: 18),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            // Tombol Konfirmasi Toko
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  if (orderController.pickupLocation.value.latitude == 0) {
                    if (_currentMapCenter != null) {
                      orderController.pickupLocation.value = _currentMapCenter!;
                      if (orderController.pickupAddress.value.isEmpty) {
                        orderController.pickupAddress.value = await orderController.getAddressFromLatLng(_currentMapCenter!);
                      }
                    } else {
                      Get.snackbar(
                        'Peringatan',
                        'Silakan tentukan titik toko pertanian terlebih dahulu.',
                        snackPosition: SnackPosition.TOP,
                        backgroundColor: Colors.orange.shade800,
                        colorText: Colors.white,
                      );
                      return;
                    }
                  }

                  orderController.updatePickupMarker();
                  orderController.currentState.value = OrderState.selectingDropoff;

                  setState(() {
                    _step = 3;
                  });

                  LatLng targetDropoff = orderController.dropoffLocation.value.latitude != 0
                      ? orderController.dropoffLocation.value
                      : (_userCurrentLatLng ?? orderController.pickupLocation.value);
                  if (orderController.dropoffLocation.value.latitude == 0) {
                    orderController.dropoffLocation.value = targetDropoff;
                    _reverseGeocodeCenter(isPickup: false, targetPoint: targetDropoff);
                  }
                  _moveCameraProgrammatically(targetDropoff, zoom: 17);

                  Get.snackbar(
                    'Toko Pertanian Disimpan',
                    'Sekarang tentukan lokasi pengantaran (sawah, kebun, atau rumah).',
                    snackPosition: SnackPosition.TOP,
                    backgroundColor: darkGreen,
                    colorText: Colors.white,
                    duration: const Duration(seconds: 2),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 2,
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Konfirmasi Toko & Lanjut Titik Antar ➔', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Colors.white)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep3WhereToDeliver() {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 20, offset: Offset(0, -5))],
      ),
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildStepIndicator(3),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.location_on_rounded, color: Colors.red.shade700, size: 22),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Diantar ke Mana? (Sawah / Rumah) 📍',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Tentukan koordinat dan detail patokan sawah atau rumah',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Kartu Lokasi Pengantaran
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.backgroundLight,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.red.shade300, width: 1.2),
              ),
              child: Row(
                children: [
                  Icon(Icons.location_on, color: Colors.red.shade700, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Alamat Pengantaran (Sawah / Rumah)',
                          style: TextStyle(fontSize: 11, color: Colors.red.shade800, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Obx(() => Text(
                          orderController.dropoffAddress.value.isEmpty
                              ? 'Geser peta untuk menentukan titik pengantaran...'
                              : orderController.dropoffAddress.value,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        )),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.search, color: primaryGreen, size: 22),
                    tooltip: 'Cari Alamat / Patokan',
                    onPressed: () async {
                      var result = await Get.to(() => const LocationSearchView(), arguments: 'dropoff');
                      if (result != null && result is Map) {
                        LatLng loc = result['latLng'];
                        if (loc.latitude == 0 && loc.longitude == 0) return;
                        _geocodeSeq++;
                        orderController.dropoffLocation.value = loc;
                        orderController.dropoffAddress.value = result['address'] ?? 'Lokasi Pengantaran';
                        orderController.removeDropoffMarker();
                        _moveCameraProgrammatically(loc, zoom: 17);
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // Shortcut Cepat: Rumah / Kantor / Tujuan Terakhir
            QuickDestinationChips(
              accentColor: primaryGreen,
              fallbackPickerCenter: orderController.dropoffLocation.value.latitude != 0
                  ? orderController.dropoffLocation.value
                  : (_userCurrentLatLng ?? orderController.pickupLocation.value),
              onPlaceSelected: (place) {
                _geocodeSeq++;
                orderController.dropoffLocation.value = place.latLng;
                orderController.dropoffAddress.value = place.address;
                orderController.removeDropoffMarker();
                _moveCameraProgrammatically(place.latLng, zoom: 17);
              },
            ),
            const SizedBox(height: 12),
            // Input Detail Tempat / Patokan Sawah atau Rumah
            TextField(
              controller: _placeDetailController,
              onChanged: (val) => orderController.notes.value = val,
              maxLines: 2,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Detail Patokan Sawah / Pondok / Rumah (Sangat Dianjurkan)',
                labelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.red.shade700),
                hintText: 'Contoh: Sawah blok B dekat gubuk bambu, seberang irigasi, atau rumah depan pos ronda',
                hintStyle: const TextStyle(fontSize: 11.5, color: Colors.grey),
                prefixIcon: Icon(Icons.note_alt_outlined, size: 20, color: Colors.red.shade700),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.red.shade700, width: 1.8),
                ),
              ),
            ),
            DefaultPickupNoteBar(
              controller: _placeDetailController,
              accentColor: primaryGreen,
              autoFillIfEmpty: !_hasReorderData,
              onApplyNote: (val) => orderController.notes.value = val,
            ),
            const SizedBox(height: 16),
            // Tombol Konfirmasi & Cek Ongkir
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () async {
                  FocusScope.of(context).unfocus();
                  if (orderController.dropoffLocation.value.latitude == 0) {
                    if (_currentMapCenter != null) {
                      orderController.dropoffLocation.value = _currentMapCenter!;
                      if (orderController.dropoffAddress.value.isEmpty) {
                        orderController.dropoffAddress.value = await orderController.getAddressFromLatLng(_currentMapCenter!);
                      }
                    } else {
                      Get.snackbar(
                        'Peringatan',
                        'Silakan tentukan alamat pengantaran terlebih dahulu.',
                        snackPosition: SnackPosition.TOP,
                        backgroundColor: Colors.orange.shade800,
                        colorText: Colors.white,
                      );
                      return;
                    }
                  }

                  orderController.notes.value = _placeDetailController.text.trim();
                  orderController.updateDropoffMarker();

                  await orderController.calculateRoute();

                  setState(() {
                    _step = 4;
                  });

                  orderController.currentState.value = OrderState.ready;
                  _fitRouteBounds();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryGreen,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 2,
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_circle_outline, color: Colors.white, size: 20),
                    SizedBox(width: 8),
                    Text('Konfirmasi & Cek Ongkir ➔', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPriceSheet() {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      padding: const EdgeInsets.only(left: 20, right: 20, top: 20, bottom: 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 20, offset: Offset(0, -5))],
      ),
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
          // Route Summary Card with "Ubah Titik"
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.backgroundLight,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Column(
              children: [
                // Pickup Row
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(color: primaryGreen.withValues(alpha: 0.12), shape: BoxShape.circle),
                      child: const Icon(Icons.agriculture_rounded, color: primaryGreen, size: 16),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Toko Pertanian', style: TextStyle(fontSize: 10, color: AppTheme.textMuted, fontWeight: FontWeight.w600)),
                          Obx(() => Text(
                            orderController.pickupAddress.value.isEmpty ? 'Toko Pertanian' : orderController.pickupAddress.value,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )),
                        ],
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        orderController.removePickupMarker();
                        orderController.currentState.value = OrderState.idle;
                        setState(() {
                          _step = 2;
                        });
                        _moveCameraProgrammatically(orderController.pickupLocation.value, zoom: 17);
                      },
                      child: const Text('Ubah Titik', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primaryGreen)),
                    ),
                  ],
                ),
                Divider(height: 12, thickness: 0.8, color: Colors.grey.shade200),
                // Dropoff Row
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(color: Colors.red.shade50, shape: BoxShape.circle),
                      child: Icon(Icons.location_on_rounded, color: Colors.red.shade700, size: 16),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Tujuan Antar (Sawah / Rumah)', style: TextStyle(fontSize: 10, color: AppTheme.textMuted, fontWeight: FontWeight.w600)),
                          Obx(() => Text(
                            orderController.dropoffAddress.value.isEmpty ? 'Lokasi Pengantaran' : orderController.dropoffAddress.value,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )),
                        ],
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        orderController.removeDropoffMarker();
                        orderController.currentState.value = OrderState.selectingDropoff;
                        setState(() {
                          _step = 3;
                        });
                        _moveCameraProgrammatically(orderController.dropoffLocation.value, zoom: 17);
                      },
                      child: const Text('Ubah Titik', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.red)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Ringkasan Kebutuhan Pertanian & Talangan
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: lightGreenBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderGreen),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.agriculture_rounded, size: 18, color: primaryGreen),
                        SizedBox(width: 6),
                        Text(
                          'Kebutuhan Pertanian',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: darkGreen),
                        ),
                      ],
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        setState(() {
                          _step = 1;
                        });
                      },
                      child: const Text('Ubah Pesanan', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: primaryGreen)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Obx(() => Text(
                  orderController.itemDescription.value.isEmpty ? '-' : orderController.itemDescription.value,
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.textMain, height: 1.3),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                )),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Text('Estimasi Talangan: ', style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                    Obx(() {
                      int price = orderController.titipItemPrice.value.toInt();
                      String formattedPrice = 'Rp ${price.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}';
                      return Text(
                        formattedPrice,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: darkGreen),
                      );
                    }),
                    const Text(' (Bayar Tunai)', style: TextStyle(fontSize: 10, color: AppTheme.textMuted)),
                  ],
                ),
                if (orderController.notes.value.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Patokan: ', style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                      Expanded(
                        child: Obx(() => Text(
                          orderController.notes.value,
                          style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: AppTheme.textMain),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        )),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Text('Pilihan Armada MaiTani', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          
          // Vehicle Options List
          SizedBox(
            height: 140,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  Obx(() => _buildVehicleOption('mai_tani_motor', 'MaiTani Motor', Icons.two_wheeler, 'Pestisida, bibit, sparepart kecil')),
                  Obx(() => _buildVehicleOption('mai_tani_mobil', 'MaiTani Pickup / Mobil', Icons.local_shipping_rounded, 'Karung pupuk, tangki semprot besar, pesanan banyak')),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Banner Promo Dinamis & Promo Tersedia
          Obx(() {
            if (orderController.appliedPromo.value.isNotEmpty && orderController.appliedPromo.value != 'Tidak Ada') {
              String displayText = orderController.isDynamicPromoActive.value 
                  ? orderController.dynamicPromoText.value 
                  : '🎉 Promo ${orderController.appliedPromo.value} Diterapkan! (Diskon Ditanggung Maijek)';
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.green.shade300),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.celebration, color: Colors.green, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        displayText,
                        style: TextStyle(color: Colors.green.shade900, fontWeight: FontWeight.bold, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              );
            }
            return GestureDetector(
              onTap: () => Get.bottomSheet(const PromoModal(), isScrollControlled: true),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.local_offer_rounded, color: Colors.orange.shade800, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '🏷️ Ada promo belanja MaiTani! Ketuk untuk pakai voucher.',
                        style: TextStyle(color: Colors.orange.shade900, fontWeight: FontWeight.w600, fontSize: 12),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: Colors.orange.shade800, size: 18),
                  ],
                ),
              ),
            );
          }),

          const SizedBox(height: 4),
          
          // Payment Method and Promo Code
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade300),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                GestureDetector(
                  onTap: () {
                    Get.bottomSheet(
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.vertical(top: Radius.circular(24))
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Pilih Metode Pembayaran', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 24),
                            ListTile(
                              leading: const Icon(Icons.account_balance_wallet, color: Colors.blue),
                              title: const Text('Mai-Pay', style: TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Obx(() {
                                final bal = double.tryParse(authController.userData['balance']?.toString() ?? '0') ?? 0;
                                final formatted = 'Rp. ${bal.toInt().toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}';
                                final orderPrice = orderController.price.value.toDouble();
                                final isShort = bal < orderPrice;
                                return Text(
                                  isShort ? 'Saldo: $formatted (Kurang)' : 'Saldo: $formatted',
                                  style: TextStyle(color: isShort ? Colors.red.shade700 : Colors.grey.shade600, fontSize: 12),
                                );
                              }),
                              trailing: Obx(() {
                                final bal = double.tryParse(authController.userData['balance']?.toString() ?? '0') ?? 0;
                                final orderPrice = orderController.price.value.toDouble();
                                if (bal < orderPrice) {
                                  return ElevatedButton(
                                    onPressed: () {
                                      Get.back();
                                      int recommended = 10000;
                                      double deficit = orderPrice - bal;
                                      if (deficit > 10000) recommended = ((deficit / 10000).ceil()) * 10000;
                                      Get.to(() => TopUpView(initialAmount: recommended));
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: primaryGreen,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
                                      minimumSize: const Size(0, 32),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    child: const Text('+ Top Up', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                  );
                                }
                                return orderController.paymentMethod.value == 'maipay' ? const Icon(Icons.check_circle, color: Colors.green) : const SizedBox();
                              }),
                              onTap: () {
                                final bal = double.tryParse(authController.userData['balance']?.toString() ?? '0') ?? 0;
                                final orderPrice = orderController.price.value.toDouble();
                                if (bal < orderPrice) {
                                  Get.back();
                                  InsufficientBalanceSheet.show(
                                    currentBalance: bal,
                                    requiredAmount: orderPrice,
                                    onPayCash: () {
                                      orderController.paymentMethod.value = 'cash';
                                    },
                                  );
                                  return;
                                }
                                orderController.paymentMethod.value = 'maipay';
                                Get.back();
                              },
                            ),
                            const Divider(),
                            Obx(() {
                              final bool qActive = orderController.isQrisAvailableForService('tani');
                              if (!qActive) {
                                return ListTile(
                                  leading: const Icon(Icons.qr_code_2_rounded, color: Colors.grey),
                                  title: const Text('QRIS Instan (Pemeliharaan)', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
                                  subtitle: Text(orderController.qrisMaintenanceMessage.value, style: const TextStyle(fontSize: 10, color: Colors.red)),
                                  onTap: () {
                                    Get.snackbar('QRIS Sedang Gangguan', orderController.qrisMaintenanceMessage.value, backgroundColor: Colors.deepOrange, colorText: Colors.white);
                                  },
                                );
                              }
                              return ListTile(
                                leading: Icon(Icons.qr_code_2_rounded, color: Colors.indigo.shade700),
                                title: const Text('QRIS Instan', style: TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: const Text('BCA, Mandiri, BRI, BNI, GoPay, OVO, Dana, dll', style: TextStyle(fontSize: 11)),
                                trailing: orderController.paymentMethod.value == 'qris' ? const Icon(Icons.check_circle, color: Colors.green) : const SizedBox(),
                                onTap: () {
                                  orderController.paymentMethod.value = 'qris';
                                  Get.back();
                                },
                              );
                            }),
                            const Divider(),
                            ListTile(
                              leading: Icon(Icons.money, color: Colors.green.shade600),
                              title: const Text('Tunai / QRIS Driver', style: TextStyle(fontWeight: FontWeight.bold)),
                              trailing: Obx(() => orderController.paymentMethod.value == 'cash' ? const Icon(Icons.check_circle, color: Colors.green) : const SizedBox()),
                              onTap: () {
                                orderController.paymentMethod.value = 'cash';
                                Get.back();
                              },
                            ),
                          ],
                        ),
                      )
                    );
                  },
                  child: Obx(() {
                    final pm = orderController.paymentMethod.value;
                    final isCash = pm == 'cash';
                    final isQris = pm == 'qris';
                    final bal = double.tryParse(authController.userData['balance']?.toString() ?? '0') ?? 0;
                    final orderPrice = orderController.price.value.toDouble();
                    final isShort = pm == 'maipay' && bal < orderPrice;

                    return Row(
                      children: [
                        Icon(
                          isQris 
                              ? Icons.qr_code_2_rounded 
                              : (isCash ? Icons.money : Icons.account_balance_wallet), 
                          color: isQris 
                              ? Colors.indigo.shade700 
                              : (isCash ? Colors.green.shade600 : primaryGreen),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isQris ? 'QRIS' : (isCash ? 'Tunai/QRIS Driver' : 'Mai-Pay'), 
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (isShort) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade50,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.orange.shade300),
                            ),
                            child: const Text(
                              'Saldo Kurang',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.deepOrange),
                            ),
                          ),
                        ],
                        const Icon(Icons.keyboard_arrow_down, size: 16),
                      ],
                    );
                  }),
                ),
                GestureDetector(
                  onTap: () {
                    Get.bottomSheet(
                      const PromoModal(),
                      isScrollControlled: true,
                    );
                  },
                  child: Row(
                    children: [
                      Obx(() => Text(
                        orderController.discount.value > 0 ? 'Diskon Aktif' : 'Pakai Promo',
                        style: TextStyle(color: orderController.discount.value > 0 ? Colors.green : primaryGreen, fontWeight: FontWeight.bold),
                      )),
                      const Icon(Icons.chevron_right, color: Colors.grey),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Rincian Promo & Total Bayar
          Obx(() {
            if (orderController.discount.value > 0) {
              final origP = orderController.originalPrice;
              final disc = orderController.discount.value;
              final finalP = orderController.price.value;
              return Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.green.shade50.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Tarif Resmi MaiTani', style: TextStyle(fontSize: 12, color: Colors.black54)),
                        Text('Rp. ${origP.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Icon(Icons.local_offer, size: 13, color: Colors.green.shade800),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  'Diskon Promo (${orderController.appliedPromo.value})', 
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green.shade800),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('- Rp. ${disc.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green.shade800)),
                      ],
                    ),
                    const Divider(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Ongkir Pelanggan', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                        Text('Rp. ${finalP.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: primaryGreen)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '🎉 Anda hemat Rp. ${disc.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}! Selisih diskon disubsidi penuh oleh Maijek.',
                      style: TextStyle(fontSize: 10.5, color: Colors.green.shade900, fontStyle: FontStyle.italic),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              );
            }
            return const SizedBox.shrink();
          }),

          const SizedBox(height: 12),

          Obx(() => SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: orderController.isLoading.value ? null : () {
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
                  return;
                }
                orderController.createOrder();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryGreen,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: orderController.isLoading.value 
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Text('Pesan MaiTani & Cari Driver Terdekat ➔', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
            ),
          ))
        ],
      ),
    ),
  );
}

  Widget _buildVehicleOption(String type, String name, IconData icon, String capacityDesc) {
    bool isSelected = orderController.selectedVehicle.value == type;
    
    String formattedDistance = orderController.distanceKm.value < 1.0 
      ? '${(orderController.distanceKm.value * 1000).toInt()} m' 
      : '${orderController.distanceKm.value.toStringAsFixed(1)} KM';

    int grossPrice = orderController.calculateVehicleGrossPrice(type);
    int discountAmt = orderController.calculateVehicleDiscount(type);
    int finalPrice = orderController.calculateVehicleFinalPrice(type);
    String promoBadge = orderController.getVehiclePromoBadge(type);
    bool hasPromo = orderController.hasActivePromo && discountAmt > 0;

    String estDuration = orderController.getEstimatedDuration(type);

    return GestureDetector(
      onTap: () {
        orderController.selectedVehicle.value = type;
        orderController.calculateRoute();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? primaryGreen.withValues(alpha: 0.06) : Colors.transparent,
          border: Border.all(color: isSelected ? primaryGreen : Colors.grey.shade200, width: isSelected ? 2 : 1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 26, color: isSelected ? primaryGreen : Colors.grey),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          style: TextStyle(fontWeight: isSelected ? FontWeight.bold : FontWeight.w600, fontSize: 14),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (hasPromo && promoBadge.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: Colors.green.shade50,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: Colors.green.shade300, width: 0.8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.local_offer, size: 9, color: Colors.green.shade800),
                              const SizedBox(width: 2),
                              Text(
                                promoBadge,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green.shade900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (estDuration.isNotEmpty) ...[
                        Icon(Icons.schedule, size: 11, color: isSelected ? primaryGreen : Colors.green.shade800),
                        const SizedBox(width: 3),
                        Text(
                          estDuration,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: isSelected ? primaryGreen : Colors.green.shade900,
                          ),
                        ),
                        Text(' • ', style: TextStyle(color: Colors.grey.shade400, fontSize: 10.5)),
                      ],
                      Expanded(
                        child: Text(
                          '$capacityDesc • $formattedDistance',
                          style: TextStyle(fontSize: 11, color: isSelected ? primaryGreen : Colors.grey.shade600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasPromo)
                  Text(
                    'Rp. ${grossPrice.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}',
                    style: TextStyle(
                      fontSize: 11,
                      decoration: TextDecoration.lineThrough,
                      color: Colors.grey.shade500,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                Text(
                  'Rp. ${finalPrice.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14.5,
                    color: hasPromo ? Colors.green.shade700 : (isSelected ? primaryGreen : AppTheme.textMain),
                  ),
                ),
              ],
            )
          ],
        ),
      ),
    );
  }
}
