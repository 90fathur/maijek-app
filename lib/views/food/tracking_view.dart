import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../controllers/food_tracking_controller.dart';
import '../../controllers/home_controller.dart';
import '../../core/theme.dart';
import '../../core/map_style.dart';
import '../orders/chat_view.dart';
import '../../core/api_client.dart';
import '../../core/contact_helper.dart';
import '../../core/utils.dart';
import 'merchants_view.dart';
import '../wallet/qris_payment_sheet.dart';

class FoodTrackingView extends StatefulWidget {
  const FoodTrackingView({super.key});

  @override
  State<FoodTrackingView> createState() => _FoodTrackingViewState();
}

class _FoodTrackingViewState extends State<FoodTrackingView> with SingleTickerProviderStateMixin {
  late FoodTrackingController trackingController;
  late AnimationController _radarController;
  bool _isCardCollapsed = false;
  bool _hasAutoShownQris = false;

  void _openQrisSheet(BuildContext context, dynamic order) {
    double totalPrice = double.tryParse(order['total_price']?.toString() ?? '0') ?? 0;
    QrisPaymentSheet.show(
      context: context,
      orderRef: (order['qris_ref'] != null && order['qris_ref'].toString().isNotEmpty)
          ? order['qris_ref'].toString()
          : 'ORD-MJ-${order['id']}',
      amount: totalPrice,
      qrisPayload: order['qris_payload']?.toString(),
      qrisImageBase64: (order['qris_image_base64'] ?? '').toString().replaceFirst('data:image/png;base64,', ''),
      checkEndpoint: '/user/food/checkQrisStatus/${order['id']}',
      onSuccess: () {
        Get.find<FoodTrackingController>().fetchOrderStatus();
      },
    );
  }

  void _backToHome() {
    var order = trackingController.orderData;
    bool isMart = (order['order_type'] ?? '').toString().toLowerCase() == 'mart' || (order['service_type'] ?? '').toString().toLowerCase() == 'mart';
    String status = (order['status'] ?? 'pending').toString().toLowerCase();

    if (status == 'pending') {
      Get.dialog(
        AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Color(0xFFFEF3C7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.hourglass_top_rounded, color: Color(0xFFD97706), size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isMart ? 'Menunggu Toko' : 'Menunggu Resto',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: Text(
            isMart
                ? 'Jangan keluar dulu ya! Mungkin butuh waktu 1-2 menit hingga pihak toko memeriksa stok & mengonfirmasi pesanan Anda. Jika Anda kembali ke Beranda, pesanan tetap berjalan di latar belakang.'
                : 'Jangan keluar dulu ya! Mungkin butuh waktu 1-2 menit hingga kasir resto memeriksa & mengonfirmasi pesanan Anda. Jika Anda kembali ke Beranda, pesanan tetap berjalan di latar belakang.',
            style: const TextStyle(fontSize: 13.5, color: Colors.black87, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Get.back();
                if (Get.isRegistered<HomeController>()) {
                  Get.find<HomeController>().checkActiveOrder();
                }
                Get.offAllNamed('/home');
              },
              child: const Text('Ke Beranda', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w600)),
            ),
            ElevatedButton(
              onPressed: () => Get.back(),
              style: ElevatedButton.styleFrom(
                backgroundColor: isMart ? const Color(0xFF059669) : Colors.orange.shade800,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Tetap Tunggu'),
            ),
          ],
        ),
      );
      return;
    }

    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().checkActiveOrder();
    }
    Get.offAllNamed('/home');
  }

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<FoodTrackingController>()) {
      Get.delete<FoodTrackingController>(force: true);
    }
    trackingController = Get.put(FoodTrackingController());
    _radarController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat();

    // Auto-open QRIS modal jika pesanan QRIS belum dibayar
    ever<Map<dynamic, dynamic>>(trackingController.orderData, (order) {
      if (!_hasAutoShownQris && mounted && order.isNotEmpty) {
        bool isQris = (order['payment_method'] ?? '').toString().toLowerCase() == 'qris';
        bool isPaid = (order['payment_status'] ?? '').toString().toLowerCase() == 'paid';
        if (isQris && !isPaid) {
          _hasAutoShownQris = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _openQrisSheet(context, order);
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _radarController.dispose();
    if (Get.isRegistered<FoodTrackingController>()) {
      Get.delete<FoodTrackingController>(force: true);
    }
    super.dispose();
  }

  Widget _buildRadarCircle(double size, double opacity) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppTheme.primaryBlue.withOpacity(opacity),
      ),
    );
  }

  String _getStatusTitle(String status, [bool isMart = false]) {
    switch (status) {
      case 'pending': return isMart ? 'Menunggu Konfirmasi Toko' : 'Menunggu Konfirmasi Resto';
      case 'accepted_by_merchant': return isMart ? 'Toko Menerima Pesanan' : 'Restoran Menerima Pesanan';
      case 'processing': return isMart ? 'Sedang Disiapkan Toko' : 'Restoran Sedang Memasak';
      case 'ready': return isMart ? 'Pesanan Siap Diambil' : 'Makanan Siap Diambil';
      case 'accepted': return isMart ? 'Driver Menuju Toko' : 'Driver Menuju Restoran';
      case 'driver_assigned': return isMart ? 'Driver Menuju Toko' : 'Driver Menuju Restoran';
      case 'driver_at_merchant': return isMart ? 'Kurir Tiba di Toko / Warung' : 'Kurir Tiba di Resto / Warung';
      case 'delivering': return 'Driver Mengantar Pesanan';
      case 'in_progress': return 'Driver Mengantar Pesanan';
      case 'delivered': return 'Pesanan Selesai';
      case 'completed': return 'Pesanan Selesai';
      case 'cancelled': return isMart ? 'Pesanan Ditolak Toko' : 'Pesanan Ditolak Restoran';
      default: return 'Memproses...';
    }
  }

  String _getStatusSubtitle(String status, [bool isMart = false, String? cancelReason]) {
    switch (status) {
      case 'pending':
        return isMart ? 'Pesanan telah terkirim ke toko, menunggu konfirmasi' : 'Pesanan telah terkirim ke resto, menunggu konfirmasi';
      case 'accepted_by_merchant':
        return isMart ? 'Toko telah menerima & mengonfirmasi pesanan Anda' : 'Restoran telah menerima & mengonfirmasi pesanan Anda';
      case 'processing':
        return isMart ? 'Toko sedang menyiapkan barang belanjaan Anda' : 'Restoran sedang menyiapkan & memasak pesanan Anda';
      case 'ready':
        return isMart ? 'Belanjaan siap diambil oleh Driver' : 'Makanan siap diambil oleh Driver';
      case 'accepted':
      case 'driver_assigned':
        return isMart ? 'Driver telah menerima dan menuju toko' : 'Driver telah menerima dan menuju restoran';
      case 'driver_at_merchant':
        return isMart ? 'Kurir sudah tiba di toko/warung dan mengambil belanjaan Anda' : 'Kurir sudah tiba di resto/warung menunggu & mengambil pesanan Anda';
      case 'delivering':
      case 'in_progress':
        return 'Driver sedang mengantar pesanan ke lokasi Anda';
      case 'delivered':
      case 'completed':
        return isMart ? 'Pesanan telah sampai. Terima kasih telah berbelanja!' : 'Pesanan telah sampai. Selamat menikmati!';
      case 'cancelled':
        if (cancelReason != null && cancelReason.trim().isNotEmpty) {
          return 'Alasan: $cancelReason';
        }
        return isMart ? 'Toko tidak dapat memproses pesanan ini' : 'Restoran tidak dapat memproses pesanan ini';
      default:
        return 'Sedang diproses...';
    }
  }

  Widget _buildCancellationCard(dynamic order, bool isMart) {
    String reason = (order['cancel_reason'] != null && order['cancel_reason'].toString().trim().isNotEmpty)
        ? order['cancel_reason'].toString().trim()
        : (isMart ? 'Stok produk habis / toko sedang tutup' : 'Stok menu habis / restoran sedang tutup');
    bool isMaiPay = (order['payment_method'] ?? '').toString().toLowerCase() == 'maipay';

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFECACA), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.red.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Color(0xFFDC2626),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.error_outline, color: Colors.white, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isMart ? 'Alasan Penolakan dari Toko' : 'Alasan Penolakan dari Restoran',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: Color(0xFF991B1B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.remove_shopping_cart_outlined, size: 18, color: Color(0xFFDC2626)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    reason,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                isMaiPay ? Icons.check_circle : Icons.info_outline,
                size: 15,
                color: isMaiPay ? Colors.green.shade700 : Colors.grey.shade700,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isMaiPay
                      ? 'Saldo Mai-Pay telah dikembalikan otomatis ke dompet Anda.'
                      : 'Pembayaran tunai dibatalkan. Anda tidak perlu membayar kurir.',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: isMaiPay ? Colors.green.shade800 : Colors.grey.shade800,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSmartEtaCard(String status, [bool isMart = false]) {
    if (['completed', 'delivered', 'cancelled'].contains(status)) {
      return const SizedBox.shrink();
    }

    return Obx(() {
      int eta = trackingController.etaMinutes.value;
      String clock = trackingController.etaArrivalClock.value;
      String range = trackingController.etaRangeText.value;
      int prepMin = trackingController.prepEstimatedMinutes.value;
      int tripMin = trackingController.deliveryEstimatedMinutes.value;

      int activeStep = 1;
      if (status == 'processing') activeStep = 2;
      if (['ready', 'accepted', 'driver_assigned', 'driver_at_merchant'].contains(status)) activeStep = 3;
      if (['delivering', 'in_progress'].contains(status)) activeStep = 4;

      return Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.orange.shade50, Colors.amber.shade50],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.orange.shade200, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.orange.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          children: [
            // Header: Icon di kiri + Judul & Estimasi Tiba di kanan (Responsif tanpa batas lebar)
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade700,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.timer_outlined, color: Colors.white, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Estimasi Pesanan Tiba',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: AppTheme.textMuted),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          clock.isNotEmpty ? '$clock • $range' : (eta > 0 ? '~$eta mnt' : 'Memuat estimasi...'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.orange.shade900,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: activeStep <= 2 ? Colors.orange.shade300 : Colors.grey.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(isMart ? Icons.inventory_2_outlined : Icons.soup_kitchen_outlined, size: 15, color: activeStep <= 2 ? Colors.orange.shade700 : Colors.grey.shade600),
                        const SizedBox(width: 4),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              activeStep >= 3 
                                  ? (isMart ? 'Siap: Selesai' : 'Masak: Selesai') 
                                  : (isMart ? 'Siap: ~$prepMin mnt' : 'Masak: ~$prepMin mnt'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: activeStep <= 2 ? Colors.orange.shade900 : Colors.grey.shade700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(Icons.arrow_forward, size: 12, color: Colors.orange.shade300),
                ),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: activeStep >= 3 ? AppTheme.primaryBlue.withValues(alpha: 0.5) : Colors.grey.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.two_wheeler, size: 15, color: activeStep >= 3 ? AppTheme.primaryBlue : Colors.grey.shade600),
                        const SizedBox(width: 4),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Antar: ~$tripMin mnt',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: activeStep >= 3 ? AppTheme.primaryNavy : Colors.grey.shade700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _buildStepDot(label: 'Diterima', stepNumber: 1, currentStep: activeStep),
                _buildStepConnector(isPassed: activeStep >= 2),
                _buildStepDot(label: isMart ? 'Disiapkan' : 'Dimasak', stepNumber: 2, currentStep: activeStep),
                _buildStepConnector(isPassed: activeStep >= 3),
                _buildStepDot(label: 'Driver', stepNumber: 3, currentStep: activeStep),
                _buildStepConnector(isPassed: activeStep >= 4),
                _buildStepDot(label: 'Diantar', stepNumber: 4, currentStep: activeStep),
              ],
            ),
          ],
        ),
      );
    });
  }

  Widget _buildStepDot({required String label, required int stepNumber, required int currentStep}) {
    bool isCompleted = currentStep > stepNumber;
    bool isActive = currentStep == stepNumber;

    Color bg = isCompleted ? Colors.green : (isActive ? Colors.orange.shade700 : Colors.grey.shade300);
    Color textColor = isActive ? Colors.orange.shade900 : (isCompleted ? Colors.green.shade800 : Colors.grey.shade600);

    return Expanded(
      child: Column(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: isCompleted
                  ? const Icon(Icons.check, size: 12, color: Colors.white)
                  : (isActive
                      ? const SizedBox(width: 6, height: 6, child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle)))
                      : null),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(fontSize: 9, fontWeight: isActive ? FontWeight.bold : FontWeight.w500, color: textColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildStepConnector({required bool isPassed}) {
    return Container(
      width: 14,
      height: 2,
      margin: const EdgeInsets.only(bottom: 14),
      color: isPassed ? Colors.green : Colors.grey.shade300,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _backToHome();
      },
      child: Scaffold(
        backgroundColor: AppTheme.backgroundLight,
        body: Stack(
          children: [
            // Map / Radar Area (Full screen)
            Obx(() {
              var order = trackingController.orderData;
              bool isCancelled = order['status'] == 'cancelled';
              bool isMart = (order['order_type'] ?? '').toString().toLowerCase() == 'mart' || (order['service_type'] ?? '').toString().toLowerCase() == 'mart';

              if (isCancelled) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFFCA5A5), width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.red.withOpacity(0.12),
                              blurRadius: 20,
                              spreadRadius: 4,
                            ),
                          ],
                        ),
                        child: const Icon(Icons.close_rounded, color: Color(0xFFDC2626), size: 52),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        isMart ? 'Pesanan Toko Ditolak' : 'Pesanan Restoran Ditolak',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF991B1B)),
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 36),
                        child: Text(
                          order['cancel_reason'] != null && order['cancel_reason'].toString().isNotEmpty
                              ? 'Alasan: ${order['cancel_reason']}'
                              : 'Toko/restoran tidak dapat memproses pesanan Anda saat ini.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: Colors.grey.shade700, fontWeight: FontWeight.w500),
                        ),
                      ),
                      const SizedBox(height: 140),
                    ],
                  ),
                );
              }

              bool isPending = order.isEmpty || ['pending', 'accepted_by_merchant', 'processing', 'ready'].contains(order['status']);
              
              if (isPending && trackingController.driverLocation.value == null) {
                return Center(
                  child: AnimatedBuilder(
                    animation: _radarController,
                    builder: (_, child) {
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          _buildRadarCircle(300, 0.1),
                          _buildRadarCircle(220, 0.2),
                          _buildRadarCircle(140, 0.3),
                          Container(
                            width: 80, height: 80,
                            decoration: const BoxDecoration(
                              color: Colors.orange,
                              shape: BoxShape.circle,
                              boxShadow: [BoxShadow(color: Colors.orangeAccent, blurRadius: 20, spreadRadius: 5)],
                            ),
                            child: Icon(isMart ? Icons.store : Icons.restaurant, color: Colors.white, size: 40),
                          ),
                        ],
                      );
                    },
                  ),
                );
              } else {
                return GoogleMap(
                  style: MapStyle.cleanStyle,
                  initialCameraPosition: const CameraPosition(
                    target: LatLng(-6.200000, 106.816666),
                    zoom: 15,
                  ),
                  zoomControlsEnabled: false,
                  myLocationEnabled: true,
                  markers: Set<Marker>.of(trackingController.markers.values),
                  onMapCreated: (controller) => trackingController.setMapController(controller),
                );
              }
            }),
            
            // Header (Floating Top)
            Positioned(
              top: MediaQuery.of(context).padding.top + 16,
              left: 16, right: 16,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.85),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.white.withOpacity(0.5), width: 1.5),
                      boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10, offset: const Offset(0, 4))],
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back, color: AppTheme.primaryBlue),
                          onPressed: _backToHome,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('MaiFood Status', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue))),
                        IconButton(
                          icon: const Icon(Icons.share_rounded, color: AppTheme.primaryBlue),
                          tooltip: 'Bagikan Status Pesanan',
                          onPressed: () => _shareFoodOrder(context),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Top Floating QRIS Alert Banner jika belum lunas
            Obx(() {
              var order = trackingController.orderData;
              if (order.isEmpty) return const SizedBox.shrink();
              bool isQris = (order['payment_method'] ?? '').toString().toLowerCase() == 'qris';
              bool isPaid = (order['payment_status'] ?? '').toString().toLowerCase() == 'paid';
              if (!isQris || isPaid) return const SizedBox.shrink();

              double totalPrice = double.tryParse(order['total_price']?.toString() ?? '0') ?? 0;

              return Positioned(
                top: MediaQuery.of(context).padding.top + 80,
                left: 16,
                right: 16,
                child: Material(
                  elevation: 6,
                  borderRadius: BorderRadius.circular(16),
                  color: const Color(0xFFFFFBEB),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _openQrisSheet(context, order),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFFCD34D), width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.amber.withOpacity(0.12),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0E1B38),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.qr_code_2_rounded, color: Color(0xFFFDB813), size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text(
                                      'Menunggu Pembayaran',
                                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF92400E)),
                                    ),
                                    const Spacer(),
                                    Text(
                                      Formatter.currency(totalPrice),
                                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFFB45309)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'Ketuk untuk buka kode QR & bayar sekarang',
                                  style: TextStyle(fontSize: 11, color: Colors.black87),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: () => _openQrisSheet(context, order),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0E1B38),
                              foregroundColor: const Color(0xFFFDB813),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            child: const Text('Bayar QR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          
          // Tombol Pusatkan Peta (Recenter Camera)
          Positioned(
            bottom: _isCardCollapsed ? 102 : (MediaQuery.of(context).size.height * 0.60 + 36).clamp(160.0, MediaQuery.of(context).size.height * 0.70),
            right: 20,
            child: FloatingActionButton.small(
              heroTag: 'mapFocusBtn',
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.primaryBlue,
              elevation: 4,
              tooltip: 'Pusatkan Peta & Driver',
              onPressed: () {
                trackingController.fitMapCamera();
              },
              child: const Icon(Icons.my_location, size: 20),
            ),
          ),

          // Info Area (Floating Bottom - Collapsible / Minimizable)
          Positioned(
            bottom: 24, left: 16, right: 16,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeInOut,
                  padding: EdgeInsets.symmetric(
                    horizontal: _isCardCollapsed ? 16 : 20,
                    vertical: _isCardCollapsed ? 12 : 16,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.92),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white.withOpacity(0.6), width: 1.5),
                    boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 20, offset: Offset(0, 5))],
                  ),
                  child: Obx(() {
                    if (trackingController.orderData.isEmpty) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    
                    var order = trackingController.orderData;
                    bool isMart = (order['order_type'] ?? '').toString().toLowerCase() == 'mart' || (order['service_type'] ?? '').toString().toLowerCase() == 'mart';
                    String status = order['status'] ?? 'pending';
                    bool isCancelled = status == 'cancelled';
                    String cancelReason = (order['cancel_reason'] != null && order['cancel_reason'].toString().trim().isNotEmpty)
                        ? order['cancel_reason'].toString()
                        : '';
                    String titleText = _getStatusTitle(status, isMart);
                    String subtitleText = _getStatusSubtitle(status, isMart, cancelReason);

                    if (_isCardCollapsed) {
                      return _buildCollapsedCard(order, isMart, isCancelled, titleText, subtitleText);
                    } else {
                      return _buildExpandedCard(order, isMart, isCancelled, titleText, subtitleText, context);
                    }
                  }),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

  // 🔹 Tampilan Mini / Collapsed: Peta tampil penuh (85%+), info utama ringkas di bawah
  Widget _buildCollapsedCard(dynamic order, bool isMart, bool isCancelled, String titleText, String subtitleText) {
    String clock = trackingController.etaArrivalClock.value;
    String range = trackingController.etaRangeText.value;
    String etaSummary = clock.isNotEmpty ? '$clock • $range' : subtitleText;

    final bool isQris = (order['payment_method'] ?? '').toString().toLowerCase() == 'qris';
    final bool isPaid = (order['payment_status'] ?? '').toString().toLowerCase() == 'paid';
    final bool isUnpaidQris = isQris && !isPaid;

    if (isUnpaidQris && !isCancelled) {
      titleText = 'Menunggu Pembayaran QRIS';
      subtitleText = 'Ketuk untuk scan kode QR & bayar sekarang';
    }

    final vType = (order['vehicle_type'] ?? 'motor').toString().toLowerCase();
    final bool isCar = vType.contains('car') || vType.contains('mobil');
    final Color vehicleBrandColor = isUnpaidQris ? const Color(0xFFD97706) : (isCar ? const Color(0xFF0066CC) : AppTheme.primaryNavy);
    final IconData vehicleIcon = isCancelled
        ? Icons.cancel_outlined
        : (isUnpaidQris ? Icons.qr_code_2_rounded : (isMart ? Icons.shopping_basket : (isCar ? Icons.directions_car_rounded : Icons.two_wheeler_rounded)));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _isCardCollapsed = false),
      onVerticalDragEnd: (details) {
        if (details.primaryVelocity! < -100) {
          setState(() => _isCardCollapsed = false);
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag Handle Bar (Pill)
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.grey.shade400,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: isCancelled ? Colors.red.withOpacity(0.12) : vehicleBrandColor.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  vehicleIcon,
                  color: isCancelled ? const Color(0xFFDC2626) : vehicleBrandColor,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            titleText,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: isCancelled ? const Color(0xFF991B1B) : AppTheme.textMain,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (clock.isNotEmpty && !isCancelled) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryNavy.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppTheme.primaryNavy.withOpacity(0.2)),
                            ),
                            child: Text(
                              clock,
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppTheme.primaryNavy),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      etaSummary,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isCancelled ? FontWeight.w600 : FontWeight.w500,
                        color: isCancelled ? const Color(0xFFDC2626) : AppTheme.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              // Quick Chat Driver
              if (order['driver_phone'] != null && order['driver_phone'].toString().isNotEmpty) ...[
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(Icons.chat_bubble_outline, color: Colors.green, size: 20),
                  tooltip: 'Chat Driver',
                  onPressed: () {
                    Get.to(() => ChatView(
                      orderId: order['id'].toString(),
                      driverName: order['driver_name'] ?? 'Driver',
                      driverPhoto: order['driver_photo'],
                      isFood: true,
                      driverPhone: order['driver_phone'],
                    ));
                  },
                ),
              ],
              if (isUnpaidQris && !isCancelled) ...[
                ElevatedButton.icon(
                  onPressed: () => _openQrisSheet(context, order),
                  icon: const Icon(Icons.qr_code_scanner, size: 13),
                  label: const Text('Bayar QR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0E1B38),
                    foregroundColor: const Color(0xFFFDB813),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              // Expand Button
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Buka',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                    ),
                    SizedBox(width: 2),
                    Icon(Icons.keyboard_arrow_up, size: 18, color: AppTheme.primaryBlue),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 🔹 Tampilan Lengkap / Expanded: Detail resto, driver, timeline, dan tombol tindakan
  Widget _buildExpandedCard(dynamic order, bool isMart, bool isCancelled, String titleText, String subtitleText, BuildContext context) {
    final bool isQris = (order['payment_method'] ?? '').toString().toLowerCase() == 'qris';
    final bool isPaid = (order['payment_status'] ?? '').toString().toLowerCase() == 'paid';
    final bool isUnpaidQris = isQris && !isPaid;

    if (isUnpaidQris && !isCancelled) {
      titleText = 'Menunggu Pembayaran QRIS';
      subtitleText = 'Ketuk untuk scan kode QR & bayar sekarang';
    }

    final vType = (order['vehicle_type'] ?? 'motor').toString().toLowerCase();
    final bool isCar = vType.contains('car') || vType.contains('mobil');
    final Color vehicleBrandColor = isUnpaidQris ? const Color(0xFFD97706) : (isCar ? const Color(0xFF0066CC) : AppTheme.primaryNavy);
    final IconData vehicleIcon = isCancelled
        ? Icons.cancel_outlined
        : (isUnpaidQris ? Icons.qr_code_2_rounded : (isMart ? Icons.shopping_basket : (isCar ? Icons.directions_car_rounded : Icons.two_wheeler_rounded)));

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragEnd: (details) {
        if (details.primaryVelocity! > 160) {
          setState(() => _isCardCollapsed = true);
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle pill & minimize button
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _isCardCollapsed = true),
            child: Container(
              padding: const EdgeInsets.only(bottom: 10),
              color: Colors.transparent,
              child: Row(
                children: [
                  const SizedBox(width: 80),
                  Expanded(
                    child: Center(
                      child: Container(
                        width: 44,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade400,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Lihat Peta',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey.shade700),
                        ),
                        const SizedBox(width: 2),
                        Icon(Icons.keyboard_arrow_down, size: 16, color: Colors.grey.shade700),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.58,
            ),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Status & ETA Header
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isCancelled ? Colors.red.withOpacity(0.1) : vehicleBrandColor.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          vehicleIcon,
                          color: isCancelled ? const Color(0xFFDC2626) : vehicleBrandColor,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              titleText,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: isCancelled ? const Color(0xFF991B1B) : AppTheme.textMain,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitleText,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isCancelled ? FontWeight.w600 : FontWeight.normal,
                                color: isCancelled ? const Color(0xFFDC2626) : AppTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  // Banner Edukasi & Pengingat saat status masih 'pending'
                  if (order['status'] == 'pending') ...[
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: isUnpaidQris ? () => _openQrisSheet(context, order) : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isUnpaidQris ? const Color(0xFFFFFBEB) : const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isUnpaidQris ? const Color(0xFFF59E0B) : const Color(0xFFFCD34D),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: isUnpaidQris ? const Color(0xFFFDE68A) : const Color(0xFFFDE68A),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                isUnpaidQris ? Icons.qr_code_scanner_rounded : Icons.hourglass_top_rounded,
                                color: const Color(0xFFB45309),
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isUnpaidQris ? 'Selesaikan Pembayaran QRIS Anda' : 'Mohon jangan menutup aplikasi dulu ya!',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF92400E),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    isUnpaidQris
                                        ? 'Ketuk di sini untuk scan QRIS. Pesanan akan otomatis diteruskan ke resto & dicarikan kurir setelah pembayaran lunas.'
                                        : (isMart
                                            ? 'Mungkin butuh waktu sekitar 1 menit hingga pihak toko memeriksa stok & mengonfirmasi pesanan Anda.'
                                            : 'Mungkin butuh waktu sekitar 1 menit hingga kasir resto memeriksa & mengonfirmasi pesanan Anda.'),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: Color(0xFF78350F),
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isUnpaidQris)
                              const Padding(
                                padding: EdgeInsets.only(top: 4, left: 4),
                                child: Icon(Icons.arrow_forward_ios_rounded, size: 13, color: Color(0xFFB45309)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (!isUnpaidQris) ...[
                      const SizedBox(height: 10),
                      _buildTitipConversionCard(context, order, isMart),
                    ],
                  ],
                  // Smart ETA Card or Cancellation Card
                  if (isCancelled)
                    _buildCancellationCard(order, isMart)
                  else
                    _buildSmartEtaCard(order['status'] ?? 'pending', isMart),
                  const SizedBox(height: 16),

                  // Merchant Info
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: AppTheme.primaryBlue.withOpacity(0.1),
                              backgroundImage: (order['merchant_photo'] != null && order['merchant_photo'].toString().isNotEmpty)
                                  ? NetworkImage(ApiClient.getImageUrl(order['merchant_photo']))
                                  : null,
                              child: (order['merchant_photo'] == null || order['merchant_photo'].toString().isEmpty)
                                  ? Icon(isMart ? Icons.store : Icons.restaurant, color: AppTheme.primaryBlue, size: 20)
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    order['merchant_name'] ?? (isMart ? 'Toko' : 'Restoran'),
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppTheme.textMain),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    isMart ? 'Mitra Toko MaiMart' : 'Mitra Restoran MaiFood',
                                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.more_vert, color: Colors.grey),
                              tooltip: isMart ? 'Hubungi Toko' : 'Hubungi Restoran',
                              onPressed: () {
                                ContactHelper.showContactModal(
                                  context,
                                  name: order['merchant_name'] ?? (isMart ? 'Toko' : 'Restoran'),
                                  phone: order['merchant_phone'],
                                  role: isMart ? 'Toko' : 'Restoran',
                                  photoUrl: order['merchant_photo'],
                                  orderId: order['id']?.toString(),
                                  onChatApp: () {
                                    Get.to(() => ChatView(
                                      orderId: order['id'].toString(),
                                      driverName: order['merchant_name'] ?? (isMart ? 'Toko' : 'Restoran'),
                                      isFood: true,
                                      driverPhone: order['merchant_phone'],
                                    ));
                                  },
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _buildContactButton(
                                icon: Icons.chat_bubble_outline,
                                label: isMart ? 'Chat Toko' : 'Chat Resto',
                                color: AppTheme.primaryBlue,
                                onTap: () {
                                  Get.to(() => ChatView(
                                    orderId: order['id'].toString(),
                                    driverName: order['merchant_name'] ?? (isMart ? 'Toko' : 'Restoran'),
                                    isFood: true,
                                    driverPhone: order['merchant_phone'],
                                  ));
                                },
                              ),
                            ),
                            if (order['merchant_phone'] != null && order['merchant_phone'].toString().trim().isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildContactButton(
                                  icon: Icons.chat,
                                  label: 'WhatsApp',
                                  color: const Color(0xFF25D366),
                                  onTap: () {
                                    ContactHelper.openWhatsApp(
                                      phone: order['merchant_phone'],
                                      name: order['merchant_name'] ?? (isMart ? 'Toko' : 'Restoran'),
                                      orderId: order['id']?.toString(),
                                      customMessage: 'Halo ${order['merchant_name'] ?? (isMart ? 'Toko' : 'Restoran')}, saya pemesan ${isMart ? 'MaiMart' : 'MaiFood'} order #${order['id']}. Mau konfirmasi pesanan saya ya, terima kasih.',
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildContactButton(
                                  icon: Icons.phone_in_talk,
                                  label: 'Telepon',
                                  color: Colors.blue.shade700,
                                  onTap: () {
                                    ContactHelper.makePhoneCall(order['merchant_phone']);
                                  },
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Driver Info
                  if (order['driver_name'] != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade50,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ClipOval(
                                child: Image.network(
                                  ApiClient.getImageUrl(order['driver_photo']),
                                  width: 44,
                                  height: 44,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) => Container(
                                    width: 44, height: 44, color: Colors.grey.shade300,
                                    child: const Icon(Icons.person, color: Colors.white),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      order['driver_name'] ?? 'Driver',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppTheme.textMain),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      '${order['driver_plate'] ?? '-'} • Driver Pengantar',
                                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.more_vert, color: Colors.grey),
                                tooltip: 'Hubungi Driver',
                                onPressed: () {
                                  ContactHelper.showContactModal(
                                    context,
                                    name: order['driver_name'] ?? 'Driver',
                                    phone: order['driver_phone'],
                                    role: 'Driver Pengantar',
                                    photoUrl: order['driver_photo'],
                                    orderId: order['id']?.toString(),
                                    onChatApp: () {
                                      Get.to(() => ChatView(
                                        orderId: order['id'].toString(),
                                        driverName: order['driver_name'] ?? 'Driver',
                                        driverPhoto: order['driver_photo'],
                                        isFood: true,
                                        driverPhone: order['driver_phone'],
                                      ));
                                    },
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              // 1. Chat Driver
                              Expanded(
                                child: _buildContactButton(
                                  icon: Icons.chat_bubble_outline,
                                  label: 'Chat Driver',
                                  color: Colors.green.shade700,
                                  onTap: () {
                                    Get.to(() => ChatView(
                                      orderId: order['id'].toString(),
                                      driverName: order['driver_name'] ?? 'Driver',
                                      driverPhoto: order['driver_photo'],
                                      isFood: true,
                                      driverPhone: order['driver_phone'],
                                    ));
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),

                              // 2. WhatsApp Driver
                              Expanded(
                                child: _buildContactButton(
                                  icon: Icons.chat,
                                  label: 'WhatsApp',
                                  color: const Color(0xFF25D366),
                                  onTap: () {
                                    ContactHelper.openWhatsApp(
                                      phone: order['driver_phone'],
                                      name: order['driver_name'],
                                      orderId: order['id']?.toString(),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),

                              // 3. Telepon Driver
                              Expanded(
                                child: _buildContactButton(
                                  icon: Icons.phone_in_talk,
                                  label: 'Telepon',
                                  color: Colors.blue.shade700,
                                  onTap: () {
                                    ContactHelper.makePhoneCall(order['driver_phone']);
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          InkWell(
                            onTap: () => _shareFoodOrder(context),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.teal.shade50,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.teal.shade200),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.shield_rounded, color: Colors.teal.shade700, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Bagikan status pesanan & driver ke keluarga',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.teal.shade900,
                                      ),
                                    ),
                                  ),
                                  Icon(Icons.arrow_forward_ios, size: 11, color: Colors.teal.shade700),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // 💳 Info Rincian Pembayaran (Split, MaiPay, Tunai)
                  if (order['status'] != 'cancelled') ...[
                    const SizedBox(height: 12),
                    _buildPaymentStatusCard(order),
                  ],

                  // 🚫 Tombol Batalkan Pesanan Mai-Food / MaiMart
                  // Hanya dapat dibatalkan jika resto/toko BELUM mengonfirmasi pesanan (masih 'pending')
                  if (order['status'] == 'pending') ...[
                    const SizedBox(height: 16),
                    Obx(() {
                      if (!isUnpaidQris && trackingController.canConvertToTitip.value) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              icon: const Icon(Icons.flash_on_rounded, color: Colors.white, size: 19),
                              label: const Text(
                                'Alihkan ke Mai-Titip (Driver Langsung Beli)',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                              ),
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 13),
                                backgroundColor: const Color(0xFF0F766E),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                elevation: 1,
                              ),
                              onPressed: () => _showConvertToTitipModal(context, order, isMart),
                            ),
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    }),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.cancel_outlined, color: Colors.red, size: 18),
                        label: const Text(
                          'Batalkan Pesanan',
                          style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: BorderSide(color: Colors.red.shade300, width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          backgroundColor: Colors.red.shade50.withOpacity(0.5),
                        ),
                        onPressed: () => _showCancelModal(context, order),
                      ),
                    ),
                  ] else if (['accepted_by_merchant', 'processing', 'ready'].contains(order['status'])) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.orange.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.lock_clock, size: 18, color: Colors.orange.shade800),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isMart
                                  ? 'Pesanan sudah dikonfirmasi toko & tidak dapat dibatalkan.'
                                  : 'Pesanan sudah dikonfirmasi restoran & tidak dapat dibatalkan.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.orange.shade900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // 🏠 Tombol Tindakan jika pesanan telah ditolak / dibatalkan
                  if (order['status'] == 'cancelled') ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.home, size: 18),
                            label: const Text('Beranda', style: TextStyle(fontWeight: FontWeight.bold)),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.grey.shade800,
                              side: BorderSide(color: Colors.grey.shade400),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: () {
                              if (Get.isRegistered<HomeController>()) {
                                Get.find<HomeController>().activeFoodOrder.value = null;
                                Get.find<HomeController>().checkActiveOrder();
                              }
                              Get.offAllNamed('/home');
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            icon: Icon(isMart ? Icons.storefront : Icons.restaurant_menu, color: Colors.white, size: 18),
                            label: Text(
                              isMart ? 'Cari Toko Lain' : 'Cari Menu Lain',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isMart ? const Color(0xFF059669) : Colors.orange.shade700,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              elevation: 0,
                            ),
                            onPressed: () {
                              if (Get.isRegistered<HomeController>()) {
                                Get.find<HomeController>().activeFoodOrder.value = null;
                                Get.find<HomeController>().checkActiveOrder();
                              }
                              if (isMart) {
                                Get.offNamed('/mart');
                              } else {
                                Get.off(() => MerchantsView());
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showCancelModal(BuildContext context, dynamic order) {
    if (order['status'] != 'pending') {
      bool isMart = (order['order_type'] ?? '').toString().toLowerCase() == 'mart';
      Get.snackbar(
        'Tidak Dapat Dibatalkan',
        isMart
            ? 'Pesanan sudah dikonfirmasi oleh toko dan tidak dapat dibatalkan.'
            : 'Pesanan sudah dikonfirmasi oleh restoran dan tidak dapat dibatalkan.',
        backgroundColor: Colors.orange.shade800,
        colorText: Colors.white,
      );
      return;
    }

    Get.bottomSheet(
      Container(
        padding: const EdgeInsets.all(24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 24),
                const SizedBox(width: 8),
                const Text(
                  'Batalkan Pesanan MaiFood?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppTheme.textMain),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Pilih alasan pembatalan. Jika membayar dengan saldo Mai-Pay, saldo Anda akan otomatis dikembalikan 100%.',
              style: TextStyle(fontSize: 13, color: AppTheme.textMuted, height: 1.3),
            ),
            const SizedBox(height: 16),
            ...[
              'Menunggu terlalu lama / tidak ada respon',
              'Driver tidak kunjung ditemukan',
              'Ingin mengganti menu / salah alamat',
              'Berubah pikiran',
              'Lainnya'
            ].map((reason) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.cancel_outlined, color: Colors.red, size: 20),
              title: Text(
                reason,
                style: const TextStyle(fontSize: 14, color: AppTheme.textMain, fontWeight: FontWeight.w500),
              ),
              onTap: () {
                Get.back(); // tutup modal
                trackingController.cancelOrder(reason);
              },
            )),
            const SizedBox(height: 10),
          ],
        ),
      ),
      isScrollControlled: true,
    );
  }

  Widget _buildPaymentStatusCard(dynamic order) {
    final String paymentMethod = (order['payment_method'] ?? 'cash').toString();
    final bool isSplit = paymentMethod == 'split_delivery_maipay' || (order['is_split_payment'] == true);
    final double foodTotal = double.tryParse(order['food_total']?.toString() ?? '0') ?? 0;
    final double deliveryFee = double.tryParse(order['delivery_fee']?.toString() ?? '0') ?? 0;
    final double discount = double.tryParse(order['discount_amount']?.toString() ?? '0') ?? 0;
    final double totalPrice = double.tryParse(order['total_price']?.toString() ?? '0') ?? (foodTotal + deliveryFee - discount);
    final double cashToDriver = (foodTotal - discount).clamp(0, double.infinity);

    if (isSplit) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FDF4),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF86EFAC), width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.bolt, color: Colors.deepOrange, size: 18),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Pembayaran Split (Digital + Tunai)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF14532D)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('💳 Ongkir via MaiPay:', style: TextStyle(fontSize: 12.5, color: Colors.black87)),
                Text('${Formatter.currency(deliveryFee)} (LUNAS)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Colors.blue)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('💵 Tunai / QRIS Driver (Makanan):', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black87)),
                Text(Formatter.currency(cashToDriver), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF16A34A))),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBBF7D0)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, size: 16, color: Color(0xFF15803D)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Hanya siapkan tunai ${Formatter.currency(cashToDriver)} untuk makanan. Ongkos kirim sudah dibayar digital.',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF15803D), fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else if (paymentMethod == 'qris') {
      final bool isPaid = (order['payment_status'] ?? '').toString().toLowerCase() == 'paid';
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isPaid ? Colors.indigo.shade50 : Colors.deepOrange.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isPaid ? Colors.indigo.shade200 : Colors.deepOrange.shade300),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Icon(
                  isPaid ? Icons.check_circle_rounded : Icons.qr_code_2_rounded,
                  color: isPaid ? Colors.indigo.shade700 : Colors.deepOrange,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isPaid
                            ? 'Lunas via QRIS (${Formatter.currency(totalPrice)})'
                            : 'Menunggu Pembayaran QRIS (${Formatter.currency(totalPrice)})',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: isPaid ? Colors.indigo.shade800 : Colors.deepOrange.shade900,
                        ),
                      ),
                      Text(
                        isPaid
                            ? 'Anda tidak perlu membayar tunai apapun ke driver.'
                            : 'Silakan scan & selesaikan pembayaran agar pesanan diproses.',
                        style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (!isPaid) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _openQrisSheet(context, order),
                  icon: const Icon(Icons.qr_code_scanner, size: 16),
                  label: const Text('Bayar QRIS Sekarang', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.deepOrange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    } else if (paymentMethod == 'maipay') {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.blue.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.blue.shade200),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Colors.blue, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Lunas via Mai-Pay (${Formatter.currency(totalPrice)})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.blue)),
                  const Text('Anda tidak perlu membayar tunai apapun ke driver.', style: TextStyle(fontSize: 11.5, color: Colors.black54)),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: Row(
          children: [
            const Icon(Icons.payments_outlined, color: Colors.green, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pembayaran Tunai / QRIS Driver: ${Formatter.currency(totalPrice)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87)),
                  const Text('Bayar tunai atau scan QRIS driver saat pesanan tiba.', style: TextStyle(fontSize: 11.5, color: Colors.black54)),
                ],
              ),
            ),
          ],
        ),
      );
    }
  }

  Widget _buildContactButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: color.withOpacity(0.09),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 17),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _shareFoodOrder(BuildContext context) {
    var order = trackingController.orderData;
    if (order.isEmpty) return;
    bool isMart = (order['order_type'] ?? '').toString().toLowerCase() == 'mart' || (order['service_type'] ?? '').toString().toLowerCase() == 'mart';

    String statusText;
    switch (order['status']) {
      case 'pending':
        statusText = isMart ? 'Menunggu Konfirmasi Toko' : 'Menunggu Konfirmasi Resto';
        break;
      case 'accepted_by_merchant':
        statusText = isMart ? 'Dikonfirmasi Toko' : 'Dikonfirmasi Resto';
        break;
      case 'processing':
        statusText = isMart ? 'Sedang Disiapkan di Toko' : 'Sedang Dimasak di Resto';
        break;
      case 'ready':
        statusText = isMart ? 'Belanjaan Siap / Menunggu Driver' : 'Makanan Siap / Menunggu Driver';
        break;
      case 'driver_assigned':
        statusText = isMart ? 'Driver Menuju Toko' : 'Driver Menuju Restoran';
        break;
      case 'driver_at_merchant':
        statusText = isMart ? 'Kurir Tiba di Toko / Warung' : 'Kurir Tiba di Resto / Warung';
        break;
      case 'delivering':
        statusText = isMart ? 'Belanjaan Sedang Diantar Driver ke Lokasi' : 'Makanan Sedang Diantar Driver ke Lokasi';
        break;
      case 'completed':
        statusText = isMart ? 'Belanjaan Telah Tiba' : 'Makanan Telah Tiba';
        break;
      default:
        statusText = 'Sedang Diproses';
    }

    String eta = trackingController.etaArrivalClock.value.isNotEmpty
        ? '${trackingController.etaArrivalClock.value} (${trackingController.etaRangeText.value})'
        : trackingController.etaRangeText.value;

    ContactHelper.shareTripViaWhatsApp(
      context: context,
      serviceName: isMart ? 'MaiMart' : 'MaiFood',
      orderId: order['id']?.toString(),
      driverName: order['driver_name'],
      vehiclePlate: order['driver_vehicle_plate'] ?? order['vehicle_plate'],
      vehicleType: 'Motor',
      pickupAddress: order['merchant_name'] != null ? '${order['merchant_name']} (${order['merchant_address'] ?? ''})' : null,
      dropoffAddress: order['delivery_address'],
      statusText: statusText,
      etaText: eta,
    );
  }

  /// Banner Waktu Tunggu & Penawaran Konversi Cerdas ke Mai-Titip (Jastip Kurir)
  Widget _buildTitipConversionCard(BuildContext context, dynamic order, bool isMart) {
    return Obx(() {
      final bool canConvert = trackingController.canConvertToTitip.value;
      final int elapsed = trackingController.elapsedSeconds.value;
      final int delaySeconds = trackingController.convertTitipDelaySeconds.value;
      final int remainingSeconds = (delaySeconds - elapsed).clamp(0, delaySeconds);
      final int mins = remainingSeconds ~/ 60;
      final int secs = remainingSeconds % 60;
      final String countdownStr = '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
      final double progress = delaySeconds > 0 ? (elapsed / delaySeconds).clamp(0.0, 1.0) : 1.0;
      final String delayLabel = delaySeconds % 60 == 0
          ? '${delaySeconds ~/ 60} Menit'
          : '$delaySeconds Detik';

      if (canConvert) {
        return Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFF0FDFA), Color(0xFFCCFBF1)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF14B8A6), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF14B8A6).withValues(alpha: 0.12),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.flash_on_rounded, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isMart ? 'Toko Belum Merespons (> $delayLabel)' : 'Resto Belum Merespons (> $delayLabel)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF115E59),
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Tersedia opsi cerdas alihkan ke kurir titip',
                          style: TextStyle(fontSize: 11, color: Color(0xFF0F766E)),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F766E),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Solusi Cepat',
                      style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                isMart
                    ? 'Pihak toko belum mengonfirmasi pesanan. Agar tidak menunggu lama, alihkan ke Mai-Titip agar Kurir Maijek langsung datang ke toko & membelikannya untuk Anda!'
                    : 'Resto belum mengonfirmasi pesanan. Agar tidak menunggu lama, alihkan ke Mai-Titip agar Driver Maijek langsung meluncur ke resto & memesankan menu Anda secara langsung!',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFF134E4A), height: 1.35),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.shopping_bag_outlined, color: Colors.white, size: 17),
                  label: const Text(
                    'Alihkan ke Mai-Titip (Driver Langsung Beli)',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 1,
                  ),
                  onPressed: () => _showConvertToTitipModal(context, order, isMart),
                ),
              ),
            ],
          ),
        );
      }

      // Jika masih dalam masa tunggu awal, tampilkan progress waktu tunggu ramah
      return Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.grey.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.timer_outlined, size: 14, color: Colors.grey.shade700),
                    const SizedBox(width: 6),
                    Text(
                      'Menunggu konfirmasi resto',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.grey.shade800),
                    ),
                  ],
                ),
                Text(
                  countdownStr,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.blueGrey.shade800),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: Colors.grey.shade200,
                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF0F766E)),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Jika ${isMart ? 'toko' : 'resto'} belum merespons dalam ${delayLabel.toLowerCase()}, Anda dapat mengalihkan pesanan ke Driver Mai-Titip.',
              style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
            ),
          ],
        ),
      );
    });
  }

  /// Lembar Konfirmasi Alihkan ke Mai-Titip
  void _showConvertToTitipModal(BuildContext context, dynamic order, bool isMart) {
    final String merchantName = order['merchant_name'] ?? (isMart ? 'Toko' : 'Restoran');
    final String merchantAddress = order['merchant_address'] ?? 'Lokasi Restoran';
    final String deliveryAddress = order['delivery_address'] ?? 'Alamat Tujuan';
    final double foodTotal = double.tryParse(order['food_total']?.toString() ?? '0') ?? 0;
    final double deliveryFee = double.tryParse(order['delivery_fee']?.toString() ?? '0') ?? 0;
    final List items = (order['items'] is List) ? (order['items'] as List) : [];

    Get.bottomSheet(
      Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        padding: const EdgeInsets.all(22),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: Color(0xFFCCFBF1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.swap_calls_rounded, color: Color(0xFF0F766E), size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Alihkan ke Mai-Titip?',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryNavy),
                        ),
                        Text(
                          'Kurir Maijek langsung belanja ke resto',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.storefront, color: Color(0xFF0F766E), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                merchantName,
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                merchantAddress,
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Divider(height: 1),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.location_on, color: Colors.red, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Lokasi Pengantaran:', style: TextStyle(fontSize: 11, color: Colors.grey)),
                              Text(
                                deliveryAddress,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Rincian Menu Pesanan
              if (items.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.blueGrey.shade100),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.restaurant_menu, size: 16, color: Color(0xFF0F766E)),
                          const SizedBox(width: 6),
                          Text(
                            'Menu yang Dipesan (${items.length} item):',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (var it in items.take(4))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Text(
                                '${it['quantity'] ?? 1}x',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0F766E)),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  (it['name'] ?? it['menu_name'] ?? 'Menu').toString(),
                                  style: const TextStyle(fontSize: 11.5, color: Colors.black87),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (items.length > 4)
                        Text(
                          '+ ${items.length - 4} item lainnya',
                          style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Colors.grey.shade600),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Card Informasi Biaya & Cara Kerja
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Estimasi Modal Belanja:', style: TextStyle(fontSize: 12, color: Colors.black87)),
                        Text(Formatter.currency(foodTotal), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Ongkir Kurir Titip:', style: TextStyle(fontSize: 12, color: Colors.black87)),
                        Text(Formatter.currency(deliveryFee), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const Divider(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 16, color: Colors.green.shade800),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Kurir akan membelikan pesanan langsung di kasir restoran. Total akhir belanja akan disesuaikan dengan struk riil toko yang diinput kurir.',
                            style: TextStyle(fontSize: 11, color: Colors.green.shade900, height: 1.3),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // Tombol Konfirmasi
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        side: BorderSide(color: Colors.grey.shade300),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Tunggu Resto', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.flash_on_rounded, color: Colors.white, size: 18),
                      label: const Text(
                        'Ya, Alihkan ke Titip',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 1,
                      ),
                      onPressed: () {
                        Navigator.of(context).pop();
                        trackingController.convertToTitip();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      isScrollControlled: true,
    );
  }
}
