import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../core/saved_places_helper.dart';
import '../core/theme.dart';

/// Bar aksi ringkas untuk memakai atau menyimpan catatan/patokan jemput bawaan.
class DefaultPickupNoteBar extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String>? onApplyNote;
  final Color accentColor;
  final bool autoFillIfEmpty;
  final EdgeInsetsGeometry padding;

  const DefaultPickupNoteBar({
    super.key,
    required this.controller,
    this.onApplyNote,
    this.accentColor = AppTheme.primaryBlue,
    this.autoFillIfEmpty = true,
    this.padding = const EdgeInsets.only(top: 6),
  });

  @override
  State<DefaultPickupNoteBar> createState() => _DefaultPickupNoteBarState();
}

class _DefaultPickupNoteBarState extends State<DefaultPickupNoteBar> {
  String _savedNote = '';
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _initNote();
  }

  @override
  void didUpdateWidget(covariant DefaultPickupNoteBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initNote() async {
    final note = await SavedPlacesHelper.loadDefaultPickupNote();
    if (!mounted) return;
    setState(() {
      _savedNote = note;
      _loaded = true;
    });
    if (widget.autoFillIfEmpty &&
        widget.controller.text.trim().isEmpty &&
        note.isNotEmpty) {
      widget.controller.text = note;
      widget.onApplyNote?.call(note);
    }
  }

  Future<void> _saveCurrentAsDefault() async {
    final text = widget.controller.text.trim();
    if (text.isEmpty) return;
    await SavedPlacesHelper.saveDefaultPickupNote(text);
    if (!mounted) return;
    setState(() => _savedNote = text);
    Get.snackbar(
      'Patokan Disimpan',
      'Catatan "$text" akan otomatis terisi di pesanan berikutnya.',
      snackPosition: SnackPosition.TOP,
      backgroundColor: Colors.green.shade700,
      colorText: Colors.white,
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _clearSavedDefault() async {
    await SavedPlacesHelper.saveDefaultPickupNote('');
    if (!mounted) return;
    setState(() => _savedNote = '');
  }

  void _applySavedNote() {
    if (_savedNote.isEmpty) return;
    widget.controller.text = _savedNote;
    widget.controller.selection = TextSelection.fromPosition(
      TextPosition(offset: _savedNote.length),
    );
    widget.onApplyNote?.call(_savedNote);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();

    final current = widget.controller.text.trim();
    final List<Widget> items = [];

    if (current.isNotEmpty && current != _savedNote) {
      items.add(
        InkWell(
          onTap: _saveCurrentAsDefault,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: widget.accentColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: widget.accentColor.withValues(alpha: 0.3)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.bookmark_add_outlined, size: 14, color: widget.accentColor),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'Simpan jadi patokan bawaan',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: widget.accentColor,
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
    } else if (_savedNote.isNotEmpty && current == _savedNote) {
      items.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.green.shade50,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.green.shade300),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bookmark_added_rounded, size: 14, color: Colors.green.shade700),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  'Patokan bawaan aktif',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.green.shade800,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: _clearSavedDefault,
                child: Icon(Icons.close_rounded, size: 14, color: Colors.green.shade700),
              ),
            ],
          ),
        ),
      );
    }

    if (_savedNote.isNotEmpty && current != _savedNote) {
      final preview = _savedNote.length > 26 ? '${_savedNote.substring(0, 24)}…' : _savedNote;
      items.add(
        InkWell(
          onTap: _applySavedNote,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.edit_note_rounded, size: 15, color: Color(0xFF334155)),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'Pakai: $preview',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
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

    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: widget.padding,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: items,
      ),
    );
  }
}
