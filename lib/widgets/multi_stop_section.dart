import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../controllers/order_controller.dart';
import '../core/theme.dart';
import '../views/home/location_search_view.dart';
import '../views/home/map_picker_view.dart';
import 'quick_destination_chips.dart';

/// Widget dinamis untuk menambah, mengubah, dan menghapus Titik Singgah (Multi-Stop)
/// pada layanan Mai-Ride / Mai-Car (`ride`), Mai-Send (`send`), dan Mai-Titip (`titip`).
class MultiStopSection extends StatelessWidget {
  final OrderController orderController;
  final String serviceMode; // 'ride' | 'send' | 'titip'

  const MultiStopSection({
    super.key,
    required this.orderController,
    required this.serviceMode,
  });

  String _formatRp(num amount) {
    final int val = amount.round();
    final str = val.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]}.',
    );
    return 'Rp $str';
  }

  String _buildStopSubtitle(Map<String, dynamic> stop) {
    final List<String> parts = [];
    final recipient = (stop['recipient_name'] ?? '').toString().trim();
    final itemDesc = (stop['item_description'] ?? '').toString().trim();
    final note = (stop['note'] ?? '').toString().trim();
    final double estCost = double.tryParse((stop['estimated_cost'] ?? 0).toString()) ?? 0;

    if (recipient.isNotEmpty) {
      parts.add('Penerima: $recipient');
    }
    if (itemDesc.isNotEmpty) {
      parts.add(itemDesc);
    }
    if (estCost > 0) {
      parts.add('Est. ${_formatRp(estCost)}');
    }
    if (note.isNotEmpty) {
      parts.add(note);
    }
    return parts.join(' • ');
  }

  Future<void> _openEditor(BuildContext context, {int? editIndex}) async {
    final Map<String, dynamic>? existing =
        (editIndex != null && editIndex >= 0 && editIndex < orderController.stops.length)
            ? orderController.stops[editIndex]
            : null;

    await Get.bottomSheet(
      _StopEditorSheet(
        orderController: orderController,
        serviceMode: serviceMode,
        existingStop: existing,
        stopNumber: editIndex != null ? (editIndex + 1) : (orderController.stops.length + 1),
        onSave: (data) {
          if (editIndex != null) {
            orderController.updateStop(editIndex, data);
          } else {
            orderController.addStop(data);
          }
        },
      ),
      isScrollControlled: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!orderController.multiStopEnabled.value) {
        return const SizedBox.shrink();
      }

      final stopsList = orderController.stops;
      final int maxStops = orderController.maxStopsAllowed.value;
      final int perStopFee = orderController.perStopFeeForVehicle(orderController.selectedVehicle.value);
      final int totalStopFee = orderController.totalStopFeeForVehicle(orderController.selectedVehicle.value);
      final bool canAdd = orderController.canAddMoreStops;

      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.amber.shade50.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: stopsList.isNotEmpty ? Colors.amber.shade400 : Colors.amber.shade200,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.alt_route_rounded, size: 16, color: Colors.amber.shade900),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Titik Singgah (${stopsList.length}/$maxStops)',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                      ),
                      Text(
                        stopsList.isEmpty
                            ? 'Opsional • Tambah hingga $maxStops titik (+${_formatRp(perStopFee)}/titik)'
                            : 'Biaya singgah: +${_formatRp(totalStopFee)} (${stopsList.length} titik)',
                        style: TextStyle(fontSize: 11, color: Colors.amber.shade900, fontWeight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (stopsList.isNotEmpty) ...[
              const SizedBox(height: 10),
              ...List.generate(stopsList.length, (i) {
                final stop = stopsList[i];
                final subtitle = _buildStopSubtitle(stop);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.shade200),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.orange.shade600,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${i + 1}',
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (stop['address'] ?? 'Titik Singgah ${i + 1}').toString(),
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (subtitle.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _openEditor(context, editIndex: i),
                        icon: Icon(Icons.edit_outlined, size: 18, color: AppTheme.primaryBlue),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                        tooltip: 'Ubah titik singgah',
                      ),
                      IconButton(
                        onPressed: () => orderController.removeStop(i),
                        icon: Icon(Icons.delete_outline, size: 18, color: Colors.red.shade600),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                        tooltip: 'Hapus titik singgah',
                      ),
                    ],
                  ),
                );
              }),
            ],
            if (canAdd) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _openEditor(context),
                  icon: const Icon(Icons.add_location_alt_outlined, size: 17),
                  label: Text(
                    stopsList.isEmpty ? '+ Tambah Titik Singgah' : '+ Tambah Titik Singgah Lagi',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.amber.shade900,
                    backgroundColor: Colors.white,
                    side: BorderSide(color: Colors.amber.shade400),
                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    });
  }
}

class _StopEditorSheet extends StatefulWidget {
  final OrderController orderController;
  final String serviceMode;
  final Map<String, dynamic>? existingStop;
  final int stopNumber;
  final ValueChanged<Map<String, dynamic>> onSave;

  const _StopEditorSheet({
    required this.orderController,
    required this.serviceMode,
    required this.existingStop,
    required this.stopNumber,
    required this.onSave,
  });

  @override
  State<_StopEditorSheet> createState() => _StopEditorSheetState();
}

class _StopEditorSheetState extends State<_StopEditorSheet> {
  LatLng? _selectedLatLng;
  String _selectedAddress = '';

  late final TextEditingController _noteCtrl;
  late final TextEditingController _recipientNameCtrl;
  late final TextEditingController _recipientPhoneCtrl;
  late final TextEditingController _itemDescCtrl;
  late final TextEditingController _estCostCtrl;

  @override
  void initState() {
    super.initState();
    final e = widget.existingStop;
    if (e != null) {
      final lat = double.tryParse((e['lat'] ?? 0).toString()) ?? 0.0;
      final lng = double.tryParse((e['lng'] ?? 0).toString()) ?? 0.0;
      if (lat != 0.0 && lng != 0.0) {
        _selectedLatLng = LatLng(lat, lng);
      }
      _selectedAddress = (e['address'] ?? '').toString();
    }
    _noteCtrl = TextEditingController(text: (e?['note'] ?? '').toString());
    _recipientNameCtrl = TextEditingController(text: (e?['recipient_name'] ?? '').toString());
    _recipientPhoneCtrl = TextEditingController(text: (e?['recipient_phone'] ?? '').toString());
    _itemDescCtrl = TextEditingController(text: (e?['item_description'] ?? '').toString());
    final double rawEst = double.tryParse((e?['estimated_cost'] ?? 0).toString()) ?? 0.0;
    _estCostCtrl = TextEditingController(text: rawEst > 0 ? rawEst.toInt().toString() : '');
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _recipientNameCtrl.dispose();
    _recipientPhoneCtrl.dispose();
    _itemDescCtrl.dispose();
    _estCostCtrl.dispose();
    super.dispose();
  }

  LatLng get _fallbackCenter {
    if (_selectedLatLng != null) return _selectedLatLng!;
    final p = widget.orderController.pickupLocation.value;
    if (p.latitude != 0 && p.longitude != 0) return p;
    return const LatLng(-3.421586, 119.342158);
  }

  Future<void> _pickViaSearch() async {
    final res = await Get.to(() => const LocationSearchView(), arguments: 'stop');
    if (res != null && res is Map && res['latLng'] is LatLng) {
      setState(() {
        _selectedLatLng = res['latLng'] as LatLng;
        _selectedAddress = (res['address'] ?? 'Titik Singgah').toString();
      });
    }
  }

  Future<void> _pickViaMap() async {
    final res = await Get.to(
      () => MapPickerView(
        initialPosition: _fallbackCenter,
        title: 'Pilih Lokasi Singgah ${widget.stopNumber}',
      ),
    );
    if (res != null && res is Map && res['latLng'] is LatLng) {
      setState(() {
        _selectedLatLng = res['latLng'] as LatLng;
        _selectedAddress = (res['address'] ?? 'Titik Singgah').toString();
      });
    }
  }

  void _save() {
    if (_selectedLatLng == null || _selectedAddress.trim().isEmpty) {
      Get.snackbar(
        'Lokasi Belum Dipilih',
        'Silakan pilih lokasi titik singgah terlebih dahulu.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.orange.shade800,
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
      );
      return;
    }

    final estCost = double.tryParse(_estCostCtrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0.0;

    widget.onSave({
      'address': _selectedAddress.trim(),
      'lat': _selectedLatLng!.latitude,
      'lng': _selectedLatLng!.longitude,
      'note': _noteCtrl.text.trim(),
      'recipient_name': _recipientNameCtrl.text.trim(),
      'recipient_phone': _recipientPhoneCtrl.text.trim(),
      'item_description': _itemDescCtrl.text.trim(),
      'estimated_cost': estCost,
    });
    Get.back();
  }

  @override
  Widget build(BuildContext context) {
    final bool isSend = widget.serviceMode == 'send';
    final bool isTitip = widget.serviceMode == 'titip';

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: Colors.orange.shade600, shape: BoxShape.circle),
                  child: Text(
                    '${widget.stopNumber}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.existingStop != null
                        ? 'Ubah Titik Singgah ${widget.stopNumber}'
                        : 'Tambah Titik Singgah ${widget.stopNumber}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  onPressed: () => Get.back(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Pilih Lokasi (Search / Peta)
            GestureDetector(
              onTap: _pickViaSearch,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _selectedLatLng != null ? Colors.orange.shade400 : Colors.grey.shade300,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.place_rounded,
                      color: _selectedLatLng != null ? Colors.orange.shade700 : Colors.grey,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _selectedAddress.isNotEmpty
                            ? _selectedAddress
                            : 'Cari nama tempat / jalan untuk titik singgah...',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: _selectedAddress.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                          color: _selectedAddress.isNotEmpty ? AppTheme.textMain : Colors.grey.shade600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Cari',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _pickViaMap,
                icon: const Icon(Icons.map_outlined, size: 16),
                label: const Text('Pilih Langsung di Peta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),

            QuickDestinationChips(
              fallbackPickerCenter: _fallbackCenter,
              padding: const EdgeInsets.only(bottom: 10),
              onPlaceSelected: (place) {
                setState(() {
                  _selectedLatLng = place.latLng;
                  _selectedAddress = place.address;
                });
              },
            ),

            if (isSend) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _recipientNameCtrl,
                decoration: InputDecoration(
                  labelText: 'Nama Penerima di Titik Ini (Opsional)',
                  isDense: true,
                  prefixIcon: const Icon(Icons.person_outline, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _recipientPhoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: 'No. HP Penerima di Titik Ini (Opsional)',
                  isDense: true,
                  prefixIcon: const Icon(Icons.phone_outlined, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _itemDescCtrl,
                decoration: InputDecoration(
                  labelText: 'Barang yang diturunkan / diambil (Opsional)',
                  isDense: true,
                  prefixIcon: const Icon(Icons.inventory_2_outlined, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],

            if (isTitip) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _itemDescCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Daftar Belanjaan di Toko/Titik Ini',
                  hintText: 'Contoh: Beli es batu 2 bungkus & kecap manis',
                  isDense: true,
                  prefixIcon: const Icon(Icons.shopping_bag_outlined, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _estCostCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Estimasi Harga Belanja di Titik Ini (Rp)',
                  hintText: 'Contoh: 25000 (Opsional)',
                  isDense: true,
                  prefixIcon: const Icon(Icons.payments_outlined, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],

            const SizedBox(height: 8),
            TextField(
              controller: _noteCtrl,
              decoration: InputDecoration(
                labelText: 'Catatan Singgah (Opsional)',
                hintText: isTitip
                    ? 'Contoh: Beli yang ukuran sedang'
                    : (isSend ? 'Contoh: Titip di satpam' : 'Contoh: Singgah sebentar di Alfamart'),
                isDense: true,
                prefixIcon: const Icon(Icons.note_alt_outlined, size: 18),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),

            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade700,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Simpan Titik Singgah', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
