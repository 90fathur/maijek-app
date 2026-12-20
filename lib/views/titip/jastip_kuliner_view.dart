import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/api_client.dart';
import '../../core/utils.dart';
import '../../core/theme.dart';

class JastipKulinerDetailView extends StatefulWidget {
  final int placeId;
  final Map<String, dynamic>? initialPlace;
  final double? userLat;
  final double? userLng;
  final int? initialMenuId;

  const JastipKulinerDetailView({
    super.key,
    required this.placeId,
    this.initialPlace,
    this.userLat,
    this.userLng,
    this.initialMenuId,
  });

  @override
  State<JastipKulinerDetailView> createState() => _JastipKulinerDetailViewState();
}

class _JastipKulinerDetailViewState extends State<JastipKulinerDetailView> {
  bool _isLoading = true;
  String _errorMsg = '';
  Map<String, dynamic> _place = {};
  List<Map<String, dynamic>> _menus = [];
  final Map<int, int> _qtyMap = {};
  final TextEditingController _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.initialPlace != null) {
      _place = Map<String, dynamic>.from(widget.initialPlace!);
    }
    if (widget.initialMenuId != null && widget.initialMenuId! > 0) {
      _qtyMap[widget.initialMenuId!] = 1;
    }
    _fetchMenus();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _fetchMenus() async {
    setState(() {
      _isLoading = true;
      _errorMsg = '';
    });

    try {
      String query = '';
      if (widget.userLat != null && widget.userLng != null && widget.userLat != 0 && widget.userLng != 0) {
        query = '?lat=${widget.userLat}&lng=${widget.userLng}';
      }
      final res = await ApiClient.get('/user/titip/places/${widget.placeId}/menus$query');
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        final data = body['data'];
        if (data is Map) {
          if (data['place'] is Map) {
            _place = Map<String, dynamic>.from(data['place']);
          }
          if (data['menus'] is List) {
            _menus = (data['menus'] as List)
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList();
          }
        }
      } else {
        _errorMsg = 'Daftar menu belum bisa dimuat saat ini.';
      }
    } catch (_) {
      _errorMsg = 'Koneksi bermasalah saat memuat menu warung.';
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  int get _totalItems {
    int total = 0;
    for (final q in _qtyMap.values) {
      total += q;
    }
    return total;
  }

  int get _estimatedTotal {
    int sum = 0;
    for (final m in _menus) {
      final id = int.tryParse((m['id'] ?? 0).toString()) ?? 0;
      final qty = _qtyMap[id] ?? 0;
      if (qty <= 0) continue;
      final pType = (m['price_type'] ?? 'estimate').toString();
      if (pType == 'unknown') continue;
      final price = int.tryParse((m['price'] ?? 0).toString()) ?? 0;
      if (price > 0) sum += price * qty;
    }
    return sum;
  }

  bool get _hasUnknownPriceSelected {
    for (final m in _menus) {
      final id = int.tryParse((m['id'] ?? 0).toString()) ?? 0;
      if ((_qtyMap[id] ?? 0) <= 0) continue;
      final pType = (m['price_type'] ?? 'estimate').toString();
      final price = int.tryParse((m['price'] ?? 0).toString()) ?? 0;
      if (pType == 'unknown' || price <= 0) return true;
    }
    return false;
  }

  void _updateQty(int menuId, int delta) {
    final next = (_qtyMap[menuId] ?? 0) + delta;
    setState(() {
      if (next <= 0) {
        _qtyMap.remove(menuId);
      } else {
        _qtyMap[menuId] = next;
      }
    });
  }

  void _proceedToTitipCheckout() {
    final lines = <String>[];
    for (final m in _menus) {
      final id = int.tryParse((m['id'] ?? 0).toString()) ?? 0;
      final qty = _qtyMap[id] ?? 0;
      if (qty <= 0) continue;
      final name = (m['name'] ?? 'Menu').toString();
      final pType = (m['price_type'] ?? 'estimate').toString();
      final price = int.tryParse((m['price'] ?? 0).toString()) ?? 0;
      if (pType == 'unknown' || price <= 0) {
        lines.add('${qty}x $name (Harga belum diketahui)');
      } else if (pType == 'fixed') {
        lines.add('${qty}x $name (${Formatter.currency(price * qty)})');
      } else {
        lines.add('${qty}x $name (Est. ${Formatter.currency(price * qty)})');
      }
    }

    final extraNote = _noteController.text.trim();
    if (lines.isEmpty && extraNote.isEmpty) {
      Get.snackbar(
        'Pesanan Belum Dipilih',
        'Pilih minimal 1 menu atau tuliskan pesanan manual Anda.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.orange.shade800,
        colorText: Colors.white,
        margin: const EdgeInsets.all(14),
      );
      return;
    }

    if (extraNote.isNotEmpty) {
      lines.add('Catatan: $extraNote');
    }

    final placeName = (_place['name'] ?? 'Warung Jastip Kuliner').toString();
    final openWarning = (_place['open_warning'] ?? '').toString().trim();
    final contactPhone = (_place['contact_phone'] ?? '').toString().trim();
    final noteParts = <String>['Jastip Kuliner: $placeName'];
    if (contactPhone.isNotEmpty) {
      noteParts.add('HP Warung: $contactPhone');
    }
    if (openWarning.isNotEmpty) {
      noteParts.add('Mohon cek warung masih buka sebelum beli');
    }

    Get.toNamed('/titip', arguments: {
      'jastip_kuliner': {
        'place_id': widget.placeId,
        'place_name': placeName,
        'contact_phone': contactPhone,
        'pickup_address': '$placeName — ${(_place['address'] ?? '').toString()}',
        'pickup_lat': double.tryParse((_place['latitude'] ?? 0).toString()) ?? 0.0,
        'pickup_lng': double.tryParse((_place['longitude'] ?? 0).toString()) ?? 0.0,
        'item_description': lines.join('\n'),
        'titip_item_price': _estimatedTotal.toDouble(),
        'has_unknown_price': _hasUnknownPriceSelected || _estimatedTotal <= 0,
        'open_warning': openWarning,
        'notes': noteParts.join(' • '),
      },
    });
  }

  @override
  Widget build(BuildContext context) {
    final String placeName = (_place['name'] ?? 'Jastip Kuliner').toString();
    final String photoUrl = (_place['photo_url'] ?? '').toString();
    final String address = (_place['address'] ?? '-').toString();
    final String openTime = (_place['open_time'] ?? '08:00').toString();
    final String closeTime = (_place['close_time'] ?? '22:00').toString();
    final bool isLikelyOpen = _place['is_likely_open'] != false;
    final String openWarning = (_place['open_warning'] ?? '').toString();
    final double? distKm = _place['distance_km'] != null
        ? double.tryParse(_place['distance_km'].toString())
        : null;

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: Text(
          placeName,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: Colors.white,
        foregroundColor: AppTheme.textMain,
        elevation: 0.5,
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                // Header Warung
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: photoUrl.isNotEmpty
                            ? Image.network(
                                photoUrl,
                                width: 72,
                                height: 72,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => _buildStorePlaceholder(),
                              )
                            : _buildStorePlaceholder(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFEDD5),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'Jastip Kuliner • COD',
                                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFC2410C)),
                                  ),
                                ),
                                if (distKm != null && distKm < 900)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.blue.shade50,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '${distKm.toStringAsFixed(1)} KM',
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.blue.shade800),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              placeName,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              address,
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 5),
                            Row(
                              children: [
                                Icon(Icons.schedule_rounded, size: 13, color: isLikelyOpen ? Colors.green.shade700 : Colors.orange.shade800),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    '$openTime–$closeTime WITA • ${isLikelyOpen ? "Kemungkinan Buka" : "Kemungkinan Tutup"}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isLikelyOpen ? Colors.green.shade800 : Colors.orange.shade900,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Peringatan Jam Buka (NON-BLOCKING)
                if (!isLikelyOpen || openWarning.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFCD34D)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: Color(0xFFB45309), size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            openWarning.isNotEmpty
                                ? openWarning
                                : 'Warung ini kemungkinan sedang tutup. Anda tetap bisa memesan, pastikan melalui driver sebelum dibeli.',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF92400E), height: 1.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                const Text(
                  'Daftar Menu (Dibelikan Langsung oleh Driver)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                ),
                const SizedBox(height: 4),
                Text(
                  'Harga bersifat estimasi / mengikuti struk asli saat driver membeli di lokasi.',
                  style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 10),

                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 36),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_errorMsg.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(_errorMsg, style: TextStyle(color: Colors.red.shade800, fontSize: 12.5)),
                  )
                else if (_menus.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: const Text(
                      'Belum ada daftar menu tetap di warung ini. Anda tetap bisa menulis pesanan yang diinginkan pada kolom catatan di bawah.',
                      style: TextStyle(fontSize: 12.5, color: Colors.black54),
                    ),
                  )
                else
                  ..._menus.map(_buildMenuTile),

                const SizedBox(height: 16),
                const Text(
                  'Catatan / Pesanan Tambahan Manual',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _noteController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: 'Contoh: Tanpa bawang, sambal pisah, atau tulis menu lain di luar daftar...',
                    hintStyle: const TextStyle(fontSize: 12),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.all(12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey.shade300),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Sticky Bottom Checkout Bar
          Container(
            padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 12, offset: Offset(0, -3))],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _totalItems > 0 ? '$_totalItems menu dipilih' : 'Belum pilih menu',
                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _estimatedTotal > 0
                            ? 'Est. ${Formatter.currency(_estimatedTotal)}${_hasUnknownPriceSelected ? ' +' : ''}'
                            : (_hasUnknownPriceSelected ? 'Menunggu struk' : 'Tulis manual / pilih menu'),
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Color(0xFFC2410C)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: _proceedToTitipCheckout,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text(
                    'Lanjut (COD)',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStorePlaceholder() {
    return Container(
      width: 72,
      height: 72,
      color: const Color(0xFFFFEDD5),
      child: const Icon(Icons.restaurant_rounded, color: Color(0xFFEA580C), size: 32),
    );
  }

  Widget _buildMenuTile(Map<String, dynamic> m) {
    final int id = int.tryParse((m['id'] ?? 0).toString()) ?? 0;
    final int qty = _qtyMap[id] ?? 0;
    final String name = (m['name'] ?? '').toString();
    final String desc = (m['description'] ?? '').toString();
    final String photoUrl = (m['photo_url'] ?? '').toString();
    final String priceType = (m['price_type'] ?? 'estimate').toString();
    final String priceLabel = (m['price_label'] ?? 'Harga belum diketahui').toString();

    final Color badgeBg = priceType == 'fixed'
        ? const Color(0xFFDCFCE7)
        : (priceType == 'estimate' ? const Color(0xFFFEF3C7) : Colors.grey.shade100);
    final Color badgeFg = priceType == 'fixed'
        ? const Color(0xFF166534)
        : (priceType == 'estimate' ? const Color(0xFF92400E) : Colors.grey.shade700);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: qty > 0 ? const Color(0xFFFB923C) : Colors.grey.shade200, width: qty > 0 ? 1.4 : 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: photoUrl.isNotEmpty
                ? Image.network(
                    photoUrl,
                    width: 58,
                    height: 58,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => _buildMenuPlaceholder(),
                  )
                : _buildMenuPlaceholder(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    desc,
                    style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    priceLabel,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: badgeFg),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (qty <= 0)
            OutlinedButton(
              onPressed: () => _updateQty(id, 1),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFEA580C),
                side: const BorderSide(color: Color(0xFFEA580C)),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: Size.zero,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Tambah', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
            )
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => _updateQty(id, -1),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.remove, size: 16),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text('$qty', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                ),
                InkWell(
                  onTap: () => _updateQty(id, 1),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: const Color(0xFFEA580C),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.add, size: 16, color: Colors.white),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildMenuPlaceholder() {
    return Container(
      width: 58,
      height: 58,
      color: const Color(0xFFFFF7ED),
      child: const Icon(Icons.fastfood_rounded, color: Color(0xFFEA580C), size: 24),
    );
  }
}
