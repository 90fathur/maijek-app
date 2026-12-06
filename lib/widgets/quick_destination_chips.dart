import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../core/saved_places_helper.dart';
import '../core/theme.dart';
import '../views/home/map_picker_view.dart';

class QuickDestinationChips extends StatefulWidget {
  final ValueChanged<SavedPlace> onPlaceSelected;
  final LatLng? fallbackPickerCenter;
  final Color accentColor;
  final EdgeInsetsGeometry padding;

  const QuickDestinationChips({
    super.key,
    required this.onPlaceSelected,
    this.fallbackPickerCenter,
    this.accentColor = AppTheme.primaryBlue,
    this.padding = EdgeInsets.zero,
  });

  @override
  State<QuickDestinationChips> createState() => _QuickDestinationChipsState();
}

class _QuickDestinationChipsState extends State<QuickDestinationChips> {
  SavedPlacesSnapshot _snapshot = const SavedPlacesSnapshot();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final snap = await SavedPlacesHelper.loadAll();
    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _loaded = true;
    });
  }

  Future<void> _handleNamedTap({required bool isHome, SavedPlace? existing}) async {
    if (existing != null) {
      widget.onPlaceSelected(existing);
      return;
    }

    final label = isHome ? 'Rumah' : 'Kantor';
    final result = await Get.to(() => MapPickerView(
          initialPosition: widget.fallbackPickerCenter,
          title: 'Atur Lokasi $label',
        ));
    if (result != null && result is Map && result['latLng'] is LatLng) {
      final LatLng picked = result['latLng'];
      final String addr = (result['address'] ?? label).toString();
      await SavedPlacesHelper.saveNamedPlace(
        isHome: isHome,
        latLng: picked,
        address: addr,
      );
      await _load();
      widget.onPlaceSelected(SavedPlace(
        label: label,
        address: addr,
        latLng: picked,
        isHome: isHome,
        isWork: !isHome,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();

    final List<Widget> chips = [
      _buildChip(
        icon: Icons.home_rounded,
        label: _snapshot.home != null ? 'Rumah' : 'Atur Rumah',
        isConfigured: _snapshot.home != null,
        onTap: () => _handleNamedTap(isHome: true, existing: _snapshot.home),
      ),
      const SizedBox(width: 8),
      _buildChip(
        icon: Icons.work_rounded,
        label: _snapshot.work != null ? 'Kantor' : 'Atur Kantor',
        isConfigured: _snapshot.work != null,
        onTap: () => _handleNamedTap(isHome: false, existing: _snapshot.work),
      ),
    ];

    for (final recent in _snapshot.recent.take(3)) {
      chips.add(const SizedBox(width: 8));
      chips.add(
        _buildChip(
          icon: Icons.history_rounded,
          label: recent.shortLabel,
          isConfigured: true,
          isRecent: true,
          onTap: () => widget.onPlaceSelected(recent),
        ),
      );
    }

    return Padding(
      padding: widget.padding,
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          children: chips,
        ),
      ),
    );
  }

  Widget _buildChip({
    required IconData icon,
    required String label,
    required bool isConfigured,
    bool isRecent = false,
    required VoidCallback onTap,
  }) {
    final Color fg = isConfigured
        ? (isRecent ? const Color(0xFF334155) : widget.accentColor)
        : Colors.grey.shade600;
    final Color bg = isConfigured
        ? (isRecent ? const Color(0xFFF1F5F9) : widget.accentColor.withValues(alpha: 0.08))
        : Colors.white;
    final Color border = isConfigured
        ? (isRecent ? const Color(0xFFCBD5E1) : widget.accentColor.withValues(alpha: 0.3))
        : Colors.grey.shade300;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isConfigured ? FontWeight.w700 : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
