import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../controllers/order_controller.dart';

class NearbyDriverStatusPill extends StatelessWidget {
  final OrderController orderController;

  const NearbyDriverStatusPill({
    super.key,
    required this.orderController,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final bool fetched = orderController.hasFetchedNearbyDrivers.value;
      final int count = orderController.nearbyMatchingDriversCount;
      final String vehicleWord = orderController.isSelectedVehicleCar ? 'mobil' : 'motor';

      final Color dotColor = !fetched
          ? Colors.blueGrey
          : (count > 0 ? const Color(0xFF16A34A) : Colors.amber.shade700);
      final Color borderColor = !fetched
          ? Colors.grey.shade300
          : (count > 0 ? const Color(0xFFBBF7D0) : Colors.amber.shade200);
      final String text = !fetched
          ? 'Mencari driver...'
          : (count > 0 ? '$count driver $vehicleWord aktif' : 'Belum ada driver terdekat');

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: count > 0 || !fetched ? const Color(0xFF0F172A) : Colors.amber.shade900,
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}
