import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:get/get.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import '../../core/theme.dart';
import '../../core/map_style.dart';
import '../../core/last_titip_helper.dart';
import '../../controllers/auth_controller.dart';
import '../promo/promo_modal.dart';
import '../../controllers/order_controller.dart';
import '../../widgets/quick_destination_chips.dart';
import '../../widgets/default_pickup_note_bar.dart';
import '../../widgets/nearby_driver_status_pill.dart';
import '../../widgets/multi_stop_section.dart';
import '../home/location_search_view.dart';
import '../wallet/topup_view.dart';
import '../wallet/insufficient_balance_sheet.dart';
import 'titip_places_modal.dart';

class TitipView extends StatefulWidget {
  const TitipView({super.key});

  @override
  State<TitipView> createState() => _TitipViewState();
}

class _TitipViewState extends State<TitipView> {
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

  // Step Wizard: 1 = Mau Pesan Apa?, 2 = Beli di Mana?, 3 = Diantar ke Mana?, 4 = Ringkasan & Cari Driver
  int _step = 1;
  bool _isPriceUnknown = false;
  bool _isFreeStoreMode = false;
  bool _isSearchingNearbyStore = false;
  String _activeNearbyChip = '';
  Map<String, dynamic>? _lastTitipPreset;
  final TextEditingController _itemDescController = TextEditingController();
  final TextEditingController _itemPriceController = TextEditingController();
  final TextEditingController _placeDetailController = TextEditingController();
  final TextEditingController _freeStoreHintController = TextEditingController();

  void _syncNotesWithTitipTags() {
    final List<String> tags = [];
    if (_isFreeStoreMode) {
      final hint = _freeStoreHintController.text.trim();
      tags.add(hint.isNotEmpty
          ? '[TOKO BEBAS - CARIKAN TERDEKAT: $hint]'
          : '[TOKO BEBAS - CARIKAN TERDEKAT]');
    }
    if (_isPriceUnknown) {
      tags.add('[Harga belanja dikonfirmasi driver di toko]');
    }
    final userNote = _placeDetailController.text.trim();
    if (userNote.isNotEmpty) {
      tags.add(userNote);
    }
    orderController.notes.value = tags.join('\n');
  }

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    final Map<String, dynamic>? reorder = (args is Map && args['reorder'] is Map)
        ? Map<String, dynamic>.from(args['reorder'])
        : null;
    final Map<String, dynamic>? jastipKuliner = (args is Map && args['jastip_kuliner'] is Map)
        ? Map<String, dynamic>.from(args['jastip_kuliner'])
        : null;

    if (reorder != null) {
      _hasReorderData = true;
      orderController.fetchSettings();
      authController.fetchProfile();
      _initReorderTitip(reorder);
    } else if (jastipKuliner != null) {
      orderController.reset();
      orderController.currentState.value = OrderState.idle;
      orderController.selectedVehicle.value = 'mai_titip_motor';
      orderController.paymentMethod.value = 'cash';
      orderController.fetchSettings();
      authController.fetchProfile();
      _applyJastipKulinerPreset(jastipKuliner);
    } else {
      // Reset state & pastikan kendaraan jastip motor
      orderController.reset();
      orderController.currentState.value = OrderState.idle;
      orderController.selectedVehicle.value = 'mai_titip_motor';
      orderController.fetchSettings(); // Tarik tarif jastip & sistem terbaru dari server
      authController.fetchProfile(); // Refresh saldo

      _itemDescController.text = orderController.itemDescription.value;
      if (orderController.titipItemPrice.value > 0) {
        _itemPriceController.text = orderController.titipItemPrice.value.toInt().toString();
      }
      _placeDetailController.text = orderController.notes.value;
      _loadLastTitipPreset();
    }
    orderController.startPollingNearbyDrivers();
  }

  Future<void> _loadLastTitipPreset() async {
    final preset = await LastTitipHelper.load();
    if (!mounted || preset == null) return;
    setState(() {
      _lastTitipPreset = preset;
    });
  }

  void _applyLastTitipPreset(Map<String, dynamic> preset) {
    final desc = (preset['item_description'] ?? '').toString().trim();
    final double itemPrice = double.tryParse((preset['titip_item_price'] ?? 0).toString()) ?? 0.0;
    final bool isPriceUnknown = preset['is_price_unknown'] == true || itemPrice <= 0;
    final bool isFreeStore = preset['is_free_store'] == true;
    final String storeHint = (preset['store_hint'] ?? '').toString();
    final double pLat = double.tryParse((preset['pickup_lat'] ?? 0).toString()) ?? 0.0;
    final double pLng = double.tryParse((preset['pickup_lng'] ?? 0).toString()) ?? 0.0;
    final String pAddr = (preset['pickup_address'] ?? '').toString();

    setState(() {
      _itemDescController.text = desc;
      _isPriceUnknown = isPriceUnknown;
      if (isPriceUnknown) {
        _itemPriceController.clear();
      } else {
        _itemPriceController.text = itemPrice.toInt().toString();
      }
      _isFreeStoreMode = isFreeStore;
      _freeStoreHintController.text = storeHint;
      _activeNearbyChip = '';
      if (isFreeStore) {
        _storeNameFromDb = 'Pilihan Driver Terdekat';
      } else if (pAddr.isNotEmpty) {
        _storeNameFromDb = pAddr.split(' — ').first;
      }
    });

    orderController.itemDescription.value = desc;
    orderController.titipItemPrice.value = isPriceUnknown ? 0.0 : itemPrice;

    if (pLat != 0.0 && pLng != 0.0) {
      final loc = LatLng(pLat, pLng);
      orderController.pickupLocation.value = loc;
      orderController.pickupAddress.value = pAddr;
      orderController.removePickupMarker();
    }

    _syncNotesWithTitipTags();
    Get.snackbar(
      'Titipan Terakhir Diterapkan',
      'Barang & toko dari pesanan terakhir sudah diisi. Ketuk Lanjut atau edit bila perlu.',
      snackPosition: SnackPosition.TOP,
      backgroundColor: const Color(0xFF7E22CE),
      colorText: Colors.white,
      duration: const Duration(seconds: 2),
      margin: const EdgeInsets.all(12),
    );
  }

  void _applyJastipKulinerPreset(Map<String, dynamic> jk) {
    final String desc = (jk['item_description'] ?? '').toString().trim();
    final double itemPrice = double.tryParse((jk['titip_item_price'] ?? 0).toString()) ?? 0.0;
    final bool hasUnknownPrice = jk['has_unknown_price'] == true || itemPrice <= 0;
    final String placeName = (jk['place_name'] ?? 'Warung Jastip Kuliner').toString();
    final String pAddr = (jk['pickup_address'] ?? placeName).toString();
    final double pLat = double.tryParse((jk['pickup_lat'] ?? 0).toString()) ?? 0.0;
    final double pLng = double.tryParse((jk['pickup_lng'] ?? 0).toString()) ?? 0.0;
    final String notesText = (jk['notes'] ?? '').toString();
    final String openWarning = (jk['open_warning'] ?? '').toString().trim();

    _itemDescController.text = desc;
    _isPriceUnknown = hasUnknownPrice;
    if (hasUnknownPrice && itemPrice <= 0) {
      _itemPriceController.clear();
    } else {
      _itemPriceController.text = itemPrice.toInt().toString();
    }
    _placeDetailController.text = notesText;
    _storeNameFromDb = placeName;
    _isFreeStoreMode = false;

    orderController.itemDescription.value = desc;
    orderController.titipItemPrice.value = hasUnknownPrice && itemPrice <= 0 ? 0.0 : itemPrice;
    orderController.notes.value = notesText;
    orderController.paymentMethod.value = 'cash';

    if (pLat != 0.0 && pLng != 0.0) {
      orderController.pickupLocation.value = LatLng(pLat, pLng);
      orderController.pickupAddress.value = pAddr;
      orderController.updatePickupMarker();
    }

    // Lompat langsung ke pemilihan titik antar (titik warung sudah terisi & tetap bisa diubah manual)
    _step = 3;
    orderController.currentState.value = OrderState.selectingDropoff;

    if (openWarning.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Get.snackbar(
          'Perhatian Jam Buka Warung',
          openWarning,
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.orange.shade800,
          colorText: Colors.white,
          duration: const Duration(seconds: 4),
          margin: const EdgeInsets.all(12),
        );
      });
    }
  }

  Future<void> _initReorderTitip(Map<String, dynamic> reorder) async {
    await orderController.applyReorderData(reorder, defaultVehicle: 'mai_titip_motor');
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
    _freeStoreHintController.dispose();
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
      
      // Sesuai alur Mai-Titip: Lokasi Tujuan / Pengantaran otomatis difokuskan ke koordinat pemesan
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
      final p = orderController.pickupLocation.value;
      final d = orderController.dropoffLocation.value;
      if ((p.latitude - d.latitude).abs() < 0.0001 && (p.longitude - d.longitude).abs() < 0.0001) {
        mapController?.animateCamera(CameraUpdate.newLatLngZoom(p, 16));
        return;
      }
      LatLngBounds bounds;
      if (p.latitude > d.latitude) {
        bounds = LatLngBounds(southwest: d, northeast: p);
      } else {
        bounds = LatLngBounds(southwest: p, northeast: d);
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
      // Geser manual oleh pengguna -> reset nama toko lama agar koordinat & teks alamat selalu sejalan
      _storeNameFromDb = '';
      _isFreeStoreMode = false;
      _activeNearbyChip = '';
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
    // Ketuk peta secara manual -> bebaskan kunci animasi agar titik & alamat ikut diperbarui
    _lockedMapTarget = null;
    _suppressCameraIdleUntil = null;
    _currentMapCenter = location;
    mapController?.animateCamera(CameraUpdate.newLatLng(location));
  }

  Future<void> _openTitipPlacesModal() async {
    final result = await TitipPlacesModal.show(
      context,
      userLocation: _userCurrentLatLng ?? (orderController.dropoffLocation.value.latitude != 0
          ? orderController.dropoffLocation.value
          : null),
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
      final String storeName = result['name'] ?? 'Toko Pilihan';
      final String fullAddr = result['fullAddress'] ?? '$storeName - ${result['address'] ?? ''}';

      _geocodeSeq++;
      _storeNameFromDb = storeName;
      _isFreeStoreMode = false;
      _activeNearbyChip = '';
      orderController.pickupLocation.value = loc;
      orderController.pickupAddress.value = fullAddr;
      orderController.removePickupMarker(); // Hapus marker statis agar pin tengah leluasa digeser

      // Tetap di mode idle agar pengguna bisa melihat titik dan menggeser peta di halaman ini
      orderController.currentState.value = OrderState.idle;
      _moveCameraProgrammatically(loc, zoom: 17);

      Get.snackbar(
        'Lokasi Toko Dipilih',
        'Titik diarahkan ke $storeName. Anda dapat menggeser peta untuk menyesuaikan titiknya.',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.teal.shade800,
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.all(12),
        borderRadius: 10,
        icon: const Icon(Icons.touch_app_rounded, color: Colors.white),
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
              myLocationButtonEnabled: false, // Disabled to use custom FAB
              zoomControlsEnabled: false,
              onMapCreated: _onMapCreated,
              onCameraMove: _onCameraMove,
              onCameraIdle: _onCameraIdle,
              onTap: _onMapTap,
              markers: Set<Marker>.of(orderController.markers.values),
              polylines: Set<Polyline>.of(orderController.polylines.values),
            )),

          // 2. Center Marker (Floating Pin for Map Dragging - Hanya muncul di Langkah 2 & 3)
          if (_step == 2 || _step == 3)
            Builder(builder: (context) {
              final bool isPickup = (_step == 2);
              final String title = isPickup
                  ? (_storeNameFromDb.isNotEmpty ? 'Toko: $_storeNameFromDb' : 'Titik Toko / Belanja')
                  : 'Titik Rumah / Pengantaran';
              final Color pinColor = isPickup ? Colors.teal.shade700 : Colors.red.shade700;
              final IconData pinIcon = isPickup ? Icons.storefront_rounded : Icons.home_rounded;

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
                            color: isPickup ? Colors.teal.shade900 : const Color(0xFF1E293B),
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
                                        : (isPickup ? 'Geser peta ke lokasi toko yang pas' : 'Geser peta ke titik rumah Anda'),
                                    style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 10),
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
                  child: const Icon(Icons.my_location, color: AppTheme.primaryBlue),
                )
              : const SizedBox.shrink(),
          ),

          // 5. Dynamic Bottom Sheet (Alur Wizard 4 Langkah)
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
          // Dari checkout kembali ke penentuan titik antar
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
          // Dari titik antar kembali ke penentuan titik toko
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
          // Dari titik toko kembali ke form belanjaan (Langkah 1)
          setState(() {
            _step = 1;
          });
        } else {
          Get.back(); // Kembali ke Dashboard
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
          _buildStepBadge(1, 'Belanjaan', currentStep >= 1, currentStep == 1),
          Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 4), color: currentStep >= 2 ? const Color(0xFF7E22CE) : Colors.grey.shade300)),
          _buildStepBadge(2, 'Toko', currentStep >= 2, currentStep == 2),
          Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 4), color: currentStep >= 3 ? const Color(0xFF7E22CE) : Colors.grey.shade300)),
          _buildStepBadge(3, 'Diantar', currentStep >= 3, currentStep == 3),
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
            color: isCurrent ? const Color(0xFF7E22CE) : (isDoneOrCurrent ? Colors.green.shade600 : Colors.grey.shade300),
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
            color: isCurrent ? const Color(0xFF7E22CE) : (isDoneOrCurrent ? Colors.black87 : Colors.grey.shade500),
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
        label: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF7E22CE))),
        backgroundColor: const Color(0xFFF3E8FF),
        side: const BorderSide(color: Color(0xFFE9D5FF)),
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
                    color: const Color(0xFF7E22CE).withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.shopping_bag_outlined, color: Color(0xFF7E22CE), size: 22),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mau Dibelikan apa hari ini? 🛍️',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Tulis barang belanjaan, Driver Maijek siap belikan!',
                        style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_lastTitipPreset != null && _itemDescController.text.trim().isEmpty) ...[
              _buildLastTitipRepeatBanner(_lastTitipPreset!),
              const SizedBox(height: 12),
            ],
            // Quick Inspiration Chips
            const Text(
              'Contoh Cepat Belanja:',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildInspirationChip('🍱 Nasi Palekko', '1 porsi Nasi Palekko Bebek'),
                  _buildInspirationChip('🍛 Nasi Padang', '1 bungkus Nasi Padang Rendang'),
                  _buildInspirationChip('💊 Apotek / Obat', '1 strip Panadol Flu & Batuk'),
                  _buildInspirationChip('🛒 Belanja Pasar', '1 ikat bayam, 1/2 kg tomat segar'),
                  _buildInspirationChip('☕ Kopi / Minuman', '1 cup Kopi Susu Aren dingin'),
                  _buildInspirationChip('🏪 Minimarket', '1 sabun mandi, 1 pasta gigi'),
                  _buildInspirationChip('💧 Galon / Gas', '1 Galon Aqua isi ulang'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            // Textarea Daftar Belanjaan
            TextField(
              controller: _itemDescController,
              onChanged: (val) => orderController.itemDescription.value = val,
              maxLines: 3,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Daftar Barang Belanjaan (Wajib)',
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF7E22CE)),
                hintText: 'Contoh:\n1. Nasi Palekko Bebek 1 porsi pedas\n2. Es Teh Manis 1 bungkus',
                hintStyle: const TextStyle(fontSize: 11.5, color: Colors.grey),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF7E22CE), width: 1.8),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Estimasi Biaya Belanja
            TextField(
              controller: _itemPriceController,
              keyboardType: TextInputType.number,
              onChanged: (val) {
                final parsed = double.tryParse(val.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
                orderController.titipItemPrice.value = parsed;
                if (parsed > 0 && _isPriceUnknown) {
                  setState(() => _isPriceUnknown = false);
                }
              },
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                labelText: _isPriceUnknown
                    ? 'Estimasi Harga: Belum Tahu (Info Driver)'
                    : 'Perkiraan Harga Barang (Opsional / Pilih Cepat)',
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF7E22CE)),
                prefixText: _isPriceUnknown ? null : 'Rp ',
                hintText: _isPriceUnknown ? 'Driver konfirmasi harga di toko via chat' : 'Contoh: 35000',
                hintStyle: const TextStyle(fontSize: 11.5, color: Colors.grey),
                prefixIcon: const Icon(Icons.account_balance_wallet_outlined, size: 20, color: Color(0xFF7E22CE)),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF7E22CE), width: 1.8),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Chip Nominal Cepat & Opsi Belum Tahu Harga
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildPriceQuickChip('Rp 20rb', 20000),
                  _buildPriceQuickChip('Rp 50rb', 50000),
                  _buildPriceQuickChip('Rp 100rb', 100000),
                  _buildUnknownPriceChip(),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // Informasi Pembayaran Ramah
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF3E8FF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE9D5FF)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: Color(0xFF7E22CE), size: 16),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Driver bayarin dulu di toko (atau info harga di chat). Anda ganti sesuai foto nota/barang secara Tunai atau QRIS saat tiba.',
                      style: TextStyle(color: Color(0xFF581C87), fontSize: 11, fontWeight: FontWeight.w500),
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
                      'Silakan tulis barang yang ingin dibelikan atau pilih dari contoh cepat.',
                      snackPosition: SnackPosition.TOP,
                      backgroundColor: Colors.orange.shade800,
                      colorText: Colors.white,
                    );
                    return;
                  }
                  if (!_isPriceUnknown && price <= 0) {
                    Get.snackbar(
                      'Perkiraan Harga Belum Dipilih',
                      'Pilih nominal cepat atau ketuk "Belum Tahu (Info Driver)" agar bisa lanjut.',
                      snackPosition: SnackPosition.TOP,
                      backgroundColor: Colors.orange.shade800,
                      colorText: Colors.white,
                    );
                    return;
                  }

                  orderController.itemDescription.value = desc;
                  orderController.titipItemPrice.value = _isPriceUnknown ? 0 : price;
                  _syncNotesWithTitipTags();
                  FocusScope.of(context).unfocus();

                  setState(() {
                    _step = 2;
                  });

                  // Geser fokus peta ke toko bila sudah ada, atau GPS user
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
                  backgroundColor: const Color(0xFF7E22CE),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 2,
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Lanjut: Pilih Tempat Beli ➔', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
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
                  color: Colors.teal.shade50,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.storefront_rounded, color: Colors.teal.shade700, size: 22),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Beli di Mana? 🏪',
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Geser pin di peta atau pilih dari tempat populer',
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
              border: Border.all(color: Colors.teal.shade300, width: 1.2),
            ),
            child: Row(
              children: [
                Icon(Icons.location_on, color: Colors.teal.shade700, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _storeNameFromDb.isNotEmpty ? 'Toko: $_storeNameFromDb' : 'Titik Tempat Belanja',
                        style: TextStyle(fontSize: 11, color: Colors.teal.shade800, fontWeight: FontWeight.bold),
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
                  icon: const Icon(Icons.search, color: AppTheme.primaryBlue, size: 22),
                  tooltip: 'Cari Nama Toko / Alamat',
                  onPressed: () async {
                    var result = await Get.to(() => const LocationSearchView(), arguments: 'pickup');
                    if (result != null && result is Map) {
                      LatLng loc = result['latLng'];
                      if (loc.latitude == 0 && loc.longitude == 0) return;
                      _geocodeSeq++;
                      _storeNameFromDb = '';
                      _isFreeStoreMode = false;
                      orderController.pickupLocation.value = loc;
                      orderController.pickupAddress.value = result['address'] ?? 'Toko Pilihan';
                      orderController.removePickupMarker();
                      _moveCameraProgrammatically(loc, zoom: 17);
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Tahap 2: Shortcut Cari Otomatis Toko Terdekat (Database Maijek + Google Places Nearby)
          Row(
            children: [
              const Flexible(
                child: Text(
                  'Carikan Terdekat 1-Tap:',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.textMuted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_isSearchingNearbyStore) ...[
                const SizedBox(width: 8),
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF7E22CE)),
                ),
                const SizedBox(width: 4),
                const Text('Mencari...', style: TextStyle(fontSize: 11, color: Color(0xFF7E22CE))),
              ],
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _buildNearbyCategoryChip('💊 Apotek', 'apotek', ['apotek', 'obat']),
                _buildNearbyCategoryChip('🏪 Minimarket', 'alfamart indomaret minimarket', ['toko', 'minimarket', 'sembako']),
                _buildNearbyCategoryChip('💧 Galon/Gas', 'depot air galon gas', ['galon', 'gas', 'air']),
                _buildNearbyCategoryChip('🥬 Pasar', 'pasar tradisional', ['pasar']),
                _buildNearbyCategoryChip('🍱 Warung', 'warung rumah makan', ['kuliner', 'warung']),
                _buildNearbyCategoryChip('🛠️ Bangunan', 'toko bangunan', ['bangunan', 'material']),
                _buildNearbyCategoryChip('📄 Fotokopi', 'fotokopi atk', ['atk', 'fotocopy']),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Shortcut Tempat Populer
          InkWell(
            onTap: _openTitipPlacesModal,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.stars_rounded, color: Color(0xFFD97706), size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Pilih dari Tempat Populer (Pasar, Apotek, Toko dll)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: Color(0xFFB45309), size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Opsi Untuk Yang Tidak Tahu Lokasinya: Driver Carikan Toko Terdekat
          InkWell(
            onTap: () => _activateFreeStoreMode(),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _isFreeStoreMode ? const Color(0xFFF3E8FF) : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isFreeStoreMode ? const Color(0xFF7E22CE) : Colors.grey.shade300,
                  width: _isFreeStoreMode ? 1.5 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _isFreeStoreMode ? Icons.check_circle_rounded : Icons.explore_outlined,
                    color: _isFreeStoreMode ? const Color(0xFF7E22CE) : Colors.teal.shade700,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isFreeStoreMode
                              ? 'Mode Aktif: Driver Carikan Toko Terdekat'
                              : 'Tidak Tahu Lokasinya? (Driver Carikan Terdekat)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _isFreeStoreMode ? const Color(0xFF581C87) : AppTheme.textMain,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Cocok untuk galon, obat, atau warung sekitar Anda (ongkir tarif dasar).',
                          style: TextStyle(fontSize: 10.5, color: Colors.grey.shade700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_isFreeStoreMode) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _freeStoreHintController,
              onChanged: (_) => _syncNotesWithTitipTags(),
              style: const TextStyle(fontSize: 12.5),
              decoration: InputDecoration(
                labelText: 'Patokan / Nama Toko Jika Tahu (Opsional)',
                hintText: 'Contoh: Warung dekat jembatan / Apotek alun-alun',
                hintStyle: const TextStyle(fontSize: 11),
                isDense: true,
                prefixIcon: const Icon(Icons.edit_location_alt_outlined, size: 18, color: Color(0xFF7E22CE)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFCD34D)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 15, color: Color(0xFFB45309)),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Ongkir awal adalah tarif dasar. Untuk pembayaran COD, ongkir final otomatis menyesuaikan jarak toko asli & bila driver menerima dari jarak > 2 KM.',
                      style: TextStyle(fontSize: 11, color: Color(0xFF92400E), height: 1.3),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          // Tombol Konfirmasi Toko & Fast Checkout (jika GPS pengantaran sudah siap)
          Obx(() {
            final bool hasDropoff = orderController.dropoffLocation.value.latitude != 0 &&
                orderController.dropoffLocation.value.longitude != 0;
            return Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => _confirmStoreAndNext(skipToPrice: hasDropoff),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal.shade700,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 2,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        hasDropoff ? 'Antar ke Lokasi Saya & Cek Ongkir ➔' : 'Konfirmasi Toko & Lanjut Titik Antar ➔',
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                  ),
                ),
                if (hasDropoff) ...[
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: () => _confirmStoreAndNext(skipToPrice: false),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text(
                      'Atau Ubah Alamat Pengantaran Lain',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                    ),
                  ),
                ],
              ],
            );
          }),
        ],
      ),
    ),
  );
}

  Widget _buildLastTitipRepeatBanner(Map<String, dynamic> preset) {
    final desc = (preset['item_description'] ?? '').toString();
    final double est = double.tryParse((preset['titip_item_price'] ?? 0).toString()) ?? 0.0;
    final bool isUnknown = preset['is_price_unknown'] == true || est <= 0;
    final String estLabel = isUnknown
        ? 'Harga konfirmasi driver'
        : 'Est. Rp ${est.toInt().toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFFAF5FF), Color(0xFFF3E8FF)]),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD8B4FE)),
      ),
      child: Row(
        children: [
          const Icon(Icons.history_rounded, color: Color(0xFF7E22CE), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Titip Barang Terakhir?',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF581C87)),
                ),
                Text(
                  '$desc • $estLabel',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textMain),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () => _applyLastTitipPreset(preset),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF7E22CE),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              minimumSize: const Size(0, 32),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Pakai', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceQuickChip(String label, double amount) {
    final bool selected = !_isPriceUnknown && orderController.titipItemPrice.value.toInt() == amount.toInt();
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : const Color(0xFF7E22CE),
          ),
        ),
        selected: selected,
        selectedColor: const Color(0xFF7E22CE),
        backgroundColor: const Color(0xFFF3E8FF),
        side: const BorderSide(color: Color(0xFFE9D5FF)),
        onSelected: (_) {
          setState(() {
            _isPriceUnknown = false;
            _itemPriceController.text = amount.toInt().toString();
          });
          orderController.titipItemPrice.value = amount;
          _syncNotesWithTitipTags();
        },
      ),
    );
  }

  Widget _buildUnknownPriceChip() {
    return ChoiceChip(
      label: Text(
        'Belum Tahu (Info Driver)',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: _isPriceUnknown ? Colors.white : Colors.orange.shade900,
        ),
      ),
      selected: _isPriceUnknown,
      selectedColor: Colors.orange.shade700,
      backgroundColor: Colors.orange.shade50,
      side: BorderSide(color: Colors.orange.shade300),
      onSelected: (_) {
        setState(() {
          _isPriceUnknown = true;
          _itemPriceController.clear();
        });
        orderController.titipItemPrice.value = 0;
        _syncNotesWithTitipTags();
      },
    );
  }

  Widget _buildNearbyCategoryChip(String label, String keyword, List<String> dbHints) {
    final bool isSelected = _activeNearbyChip == label;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ActionChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: isSelected ? Colors.white : Colors.teal.shade900,
          ),
        ),
        backgroundColor: isSelected ? Colors.teal.shade700 : Colors.teal.shade50,
        side: BorderSide(color: isSelected ? Colors.teal.shade700 : Colors.teal.shade200),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onPressed: _isSearchingNearbyStore
            ? null
            : () => _handleQuickNearbyCategoryTap(label: label, keyword: keyword, dbHints: dbHints),
      ),
    );
  }

  Future<void> _handleQuickNearbyCategoryTap({
    required String label,
    required String keyword,
    required List<String> dbHints,
  }) async {
    final LatLng anchor = _userCurrentLatLng ??
        (orderController.dropoffLocation.value.latitude != 0
            ? orderController.dropoffLocation.value
            : (_currentMapCenter ?? const LatLng(-3.421586, 119.342158)));

    setState(() {
      _isSearchingNearbyStore = true;
      _activeNearbyChip = label;
    });

    final result = await orderController.findNearestStoreForCategory(
      anchor: anchor,
      keyword: keyword,
      dbCategoryHints: dbHints,
    );

    if (!mounted) return;
    setState(() {
      _isSearchingNearbyStore = false;
    });

    if (result != null && result['latLng'] is LatLng) {
      final LatLng loc = result['latLng'] as LatLng;
      final String name = (result['name'] ?? 'Toko Terdekat').toString();
      final String addr = (result['address'] ?? '').toString();
      final double distKm = (result['distanceKm'] as num?)?.toDouble() ?? 0.0;
      final String distLabel = distKm < 1.0 ? '${(distKm * 1000).round()} m' : '${distKm.toStringAsFixed(1)} km';

      _geocodeSeq++;
      setState(() {
        _isFreeStoreMode = false;
        _storeNameFromDb = name;
      });
      orderController.pickupLocation.value = loc;
      orderController.pickupAddress.value = addr.isNotEmpty ? '$name — $addr' : name;
      orderController.removePickupMarker();
      orderController.currentState.value = OrderState.idle;
      _moveCameraProgrammatically(loc, zoom: 17);
      _syncNotesWithTitipTags();

      Get.snackbar(
        'Ditemukan Terdekat ($distLabel)',
        '$name dipilih sebagai tempat belanja. Geser pin bila perlu menyesuaikan.',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.teal.shade800,
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.all(12),
      );
    } else {
      final cleanLabel = label.replaceAll(RegExp(r'[^\w\s/]'), '').trim();
      _activateFreeStoreMode(hintLabel: 'Carikan $cleanLabel terdekat yang buka');
      Get.snackbar(
        'Dialihkan ke Pilihan Driver',
        'Lokasi $cleanLabel belum terdata di peta. Driver akan carikan yang terdekat & buka.',
        snackPosition: SnackPosition.TOP,
        backgroundColor: const Color(0xFF7E22CE),
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
        margin: const EdgeInsets.all(12),
      );
    }
  }

  void _activateFreeStoreMode({String? hintLabel}) {
    final LatLng fallbackAnchor = _userCurrentLatLng ??
        (orderController.dropoffLocation.value.latitude != 0
            ? orderController.dropoffLocation.value
            : (_currentMapCenter ?? const LatLng(-3.421586, 119.342158)));

    setState(() {
      _isFreeStoreMode = true;
      _storeNameFromDb = 'Pilihan Driver Terdekat';
      if (hintLabel != null && hintLabel.trim().isNotEmpty) {
        _freeStoreHintController.text = hintLabel.trim();
      } else {
        _activeNearbyChip = '';
      }
    });
    _geocodeSeq++;
    orderController.pickupLocation.value = fallbackAnchor;
    orderController.pickupAddress.value = 'Bebas — Driver Carikan Toko Terdekat';
    orderController.removePickupMarker();
    orderController.currentState.value = OrderState.idle;
    _moveCameraProgrammatically(fallbackAnchor, zoom: 16);
    _syncNotesWithTitipTags();
  }

  Future<void> _confirmStoreAndNext({required bool skipToPrice}) async {
    if (orderController.pickupLocation.value.latitude == 0) {
      if (_currentMapCenter != null) {
        orderController.pickupLocation.value = _currentMapCenter!;
        if (orderController.pickupAddress.value.isEmpty) {
          orderController.pickupAddress.value = await orderController.getAddressFromLatLng(_currentMapCenter!);
        }
      } else {
        Get.snackbar(
          'Peringatan',
          'Silakan tentukan titik toko belanja atau pilih mode Bebas Terdekat.',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.orange.shade800,
          colorText: Colors.white,
        );
        return;
      }
    }

    _syncNotesWithTitipTags();
    orderController.updatePickupMarker();

    if (skipToPrice && orderController.dropoffLocation.value.latitude != 0) {
      if (orderController.dropoffAddress.value.isEmpty) {
        orderController.dropoffAddress.value = await orderController.getAddressFromLatLng(orderController.dropoffLocation.value);
      }
      orderController.updateDropoffMarker();
      await orderController.calculateRoute();
      if (!mounted) return;
      setState(() {
        _step = 4;
      });
      orderController.currentState.value = OrderState.ready;
      _fitRouteBounds();
      return;
    }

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
      'Titik Toko Disimpan',
      'Sekarang tentukan titik pengantaran (rumah Anda).',
      snackPosition: SnackPosition.TOP,
      backgroundColor: Colors.teal.shade800,
      colorText: Colors.white,
      duration: const Duration(seconds: 2),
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
                  child: Icon(Icons.home_rounded, color: Colors.red.shade700, size: 22),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Diantar ke Mana? 🏠',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Pastikan titik koordinat dan patokan rumah sesuai',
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
                          'Alamat Pengantaran Belanja',
                          style: TextStyle(fontSize: 11, color: Colors.red.shade800, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Obx(() => Text(
                          orderController.dropoffAddress.value.isEmpty
                              ? 'Geser peta untuk menentukan titik rumah...'
                              : orderController.dropoffAddress.value,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        )),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.search, color: AppTheme.primaryBlue, size: 22),
                    tooltip: 'Cari Alamat Rumah',
                    onPressed: () async {
                      var result = await Get.to(() => const LocationSearchView(), arguments: 'dropoff');
                      if (result != null && result is Map) {
                        LatLng loc = result['latLng'];
                        if (loc.latitude == 0 && loc.longitude == 0) return;
                        _geocodeSeq++;
                        orderController.dropoffLocation.value = loc;
                        orderController.dropoffAddress.value = result['address'] ?? 'Alamat Rumah';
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
              accentColor: Colors.red.shade700,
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
            // Input Detail Tempat / Patokan Rumah
            TextField(
              controller: _placeDetailController,
              onChanged: (_) => _syncNotesWithTitipTags(),
              maxLines: 2,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Detail Tempat / Patokan Rumah (Opsional)',
                labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.red),
                hintText: 'Contoh: Pagar hitam depan pos ronda, cat hijau',
                hintStyle: const TextStyle(fontSize: 11.5, color: Colors.grey),
                prefixIcon: const Icon(Icons.note_alt_outlined, size: 20, color: Colors.red),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.red, width: 1.8),
                ),
              ),
            ),
            DefaultPickupNoteBar(
              controller: _placeDetailController,
              accentColor: Colors.red.shade700,
              autoFillIfEmpty: !_hasReorderData,
              onApplyNote: (_) => _syncNotesWithTitipTags(),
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
                        'Silakan tentukan alamat pengantaran belanja terlebih dahulu.',
                        snackPosition: SnackPosition.TOP,
                        backgroundColor: Colors.orange.shade800,
                        colorText: Colors.white,
                      );
                      return;
                    }
                  }

                  _syncNotesWithTitipTags();
                  orderController.updateDropoffMarker();

                  await orderController.calculateRoute();

                  setState(() {
                    _step = 4;
                  });

                  orderController.currentState.value = OrderState.ready;
                  _fitRouteBounds();
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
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
                      decoration: BoxDecoration(color: Colors.teal.shade50, shape: BoxShape.circle),
                      child: Icon(Icons.storefront_rounded, color: Colors.teal.shade700, size: 16),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Toko Belanja', style: TextStyle(fontSize: 10, color: AppTheme.textMuted, fontWeight: FontWeight.w600)),
                          Obx(() => Text(
                            orderController.pickupAddress.value.isEmpty ? 'Toko Pilihan' : orderController.pickupAddress.value,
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
                      child: const Text('Ubah Titik', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.teal)),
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
                      child: Icon(Icons.home_rounded, color: Colors.red.shade700, size: 16),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Alamat Pengantaran', style: TextStyle(fontSize: 10, color: AppTheme.textMuted, fontWeight: FontWeight.w600)),
                          Obx(() => Text(
                            orderController.dropoffAddress.value.isEmpty ? 'Alamat Rumah' : orderController.dropoffAddress.value,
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
          MultiStopSection(
            orderController: orderController,
            serviceMode: 'titip',
          ),
          // Ringkasan Belanjaan & Talangan
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.teal.shade50.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.teal.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.shopping_bag_outlined, size: 18, color: Colors.teal.shade800),
                        const SizedBox(width: 6),
                        Text(
                          'Barang Belanjaan',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal.shade900),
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
                      child: const Text('Ubah Pesanan', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.teal)),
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
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Estimasi Talangan: ', style: TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                    Expanded(
                      child: Obx(() {
                        int price = orderController.titipItemPrice.value.toInt();
                        if (price <= 0) {
                          return const Text(
                            'Konfirmasi Driver di Toko',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF7E22CE)),
                          );
                        }
                        String formattedPrice = 'Rp ${price.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}';
                        return Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: formattedPrice,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.teal.shade900),
                              ),
                              const TextSpan(
                                text: ' (Tunai / QRIS Driver)',
                                style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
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
          const Text('Pilihan Kendaraan Mai-Titip', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          
          // Vehicle Options List
          SizedBox(
            height: 140,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  Obx(() => _buildVehicleOption('mai_titip_motor', 'Mai-Titip Motor', Icons.two_wheeler, 'Belanjaan ringan / tas motor')),
                  Obx(() => _buildVehicleOption('mai_titip_mobil', 'Mai-Titip Mobil', Icons.directions_car, 'Belanjaan banyak / kardus / mobil')),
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
                        '🏷️ Ada promo belanja Mai-Titip! Ketuk untuk pakai voucher.',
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
                                      backgroundColor: AppTheme.primaryBlue,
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
                              final bool qActive = orderController.isQrisAvailableForService('titip');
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
                              : (isCash ? Colors.green.shade600 : Colors.blue),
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
                        style: TextStyle(color: orderController.discount.value > 0 ? Colors.green : AppTheme.primaryBlue, fontWeight: FontWeight.bold),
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
                  color: Colors.green.shade50.withOpacity(0.7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Tarif Resmi Belanja/Titip', style: TextStyle(fontSize: 12, color: Colors.black54)),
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
                        Text('Rp. ${finalP.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue)),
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
                _syncNotesWithTitipTags();
                orderController.createOrder();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: orderController.isLoading.value 
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Text('Pesan Sekarang & Cari Driver Terdekat ➔', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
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
        orderController.calculateRoute(); // Recalculate price
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryBlue.withOpacity(0.05) : Colors.transparent,
          border: Border.all(color: isSelected ? AppTheme.primaryBlue : Colors.grey.shade200, width: isSelected ? 2 : 1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 26, color: isSelected ? AppTheme.primaryBlue : Colors.grey),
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
                        Icon(Icons.schedule, size: 11, color: isSelected ? AppTheme.primaryBlue : Colors.purple.shade800),
                        const SizedBox(width: 3),
                        Text(
                          estDuration,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: isSelected ? AppTheme.primaryBlue : Colors.purple.shade900,
                          ),
                        ),
                        Text(' • ', style: TextStyle(color: Colors.grey.shade400, fontSize: 10.5)),
                      ],
                      Expanded(
                        child: Text(
                          '$capacityDesc • $formattedDistance',
                          style: TextStyle(fontSize: 11, color: isSelected ? AppTheme.primaryBlue.withOpacity(0.85) : Colors.grey.shade600),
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
                    color: hasPromo ? Colors.green.shade700 : (isSelected ? AppTheme.primaryBlue : AppTheme.textMain),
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
