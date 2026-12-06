import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/theme.dart';
import '../../core/api_client.dart';
import '../../core/contact_helper.dart';
import '../../controllers/chat_controller.dart';

class ChatView extends StatefulWidget {
  final String orderId;
  final String driverName;
  final String? driverPhoto;
  final bool isFood;
  final String? driverPhone;

  const ChatView({
    super.key,
    required this.orderId,
    required this.driverName,
    this.driverPhoto,
    this.isFood = false,
    this.driverPhone,
  });

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  late final ChatController chatController;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _picker = ImagePicker();
  Worker? _messagesWorker;

  final List<String> quickReplies = [
    'Oke, saya tunggu',
    'Tolong agak cepat ya',
    'Sesuai titik ya Pak',
    'Saya pakai baju merah',
    'Terima kasih'
  ];

  @override
  void initState() {
    super.initState();
    chatController = Get.put(
      ChatController(
        orderId: widget.orderId,
        senderType: 'user',
        isFood: widget.isFood,
      ),
      tag: widget.orderId,
    );

    // Auto scroll saat ada pesan baru
    _messagesWorker = ever(chatController.messages, (_) {
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted && _scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });
    });
  }

  @override
  void dispose() {
    _messagesWorker?.dispose();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _pickAndSendPhoto(ImageSource source) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1280,
      );
      if (picked == null) return;
      final caption = _controller.text.trim();
      if (caption.isNotEmpty) {
        _controller.clear();
      }
      await chatController.sendImage(picked.path, caption: caption);
    } catch (_) {
      Get.snackbar(
        'Foto Gagal',
        'Tidak dapat mengakses kamera/galeri.',
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  void _showPhotoPickerSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Kirim Foto ke Chat',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.12),
                  child: const Icon(Icons.camera_alt_rounded, color: AppTheme.primaryBlue),
                ),
                title: const Text('Ambil Foto dari Kamera'),
                subtitle: const Text('Foto patokan rumah / lokasi jemput', style: TextStyle(fontSize: 12)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndSendPhoto(ImageSource.camera);
                },
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.teal.withValues(alpha: 0.12),
                  child: const Icon(Icons.photo_library_rounded, color: Colors.teal),
                ),
                title: const Text('Pilih dari Galeri'),
                subtitle: const Text('Kirim gambar yang sudah tersimpan', style: TextStyle(fontSize: 12)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickAndSendPhoto(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showFullImage(BuildContext context, String imageUrl) {
    showDialog(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          alignment: Alignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 4.0,
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  loadingBuilder: (_, child, progress) {
                    if (progress == null) return child;
                    return const SizedBox(
                      height: 240,
                      child: Center(child: CircularProgressIndicator(color: Colors.white)),
                    );
                  },
                  errorBuilder: (_, __, ___) => Container(
                    padding: const EdgeInsets.all(24),
                    color: Colors.black54,
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.broken_image_rounded, color: Colors.white70, size: 48),
                        SizedBox(height: 8),
                        Text('Gagal memuat gambar', style: TextStyle(color: Colors.white70)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: CircleAvatar(
                backgroundColor: Colors.black54,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        backgroundColor: AppTheme.primaryBlue,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Get.back(),
        ),
        title: Row(
          children: [
            CircleAvatar(
              backgroundImage: NetworkImage(ApiClient.getImageUrl(widget.driverPhoto)),
              radius: 18,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.driverName,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    widget.isFood ? 'Mitra MaiFood' : 'Driver Maijek',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (widget.driverPhone != null && widget.driverPhone!.trim().isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.chat, color: Color(0xFF25D366)),
              tooltip: 'Chat WhatsApp',
              onPressed: () {
                ContactHelper.openWhatsApp(
                  phone: widget.driverPhone,
                  name: widget.driverName,
                  orderId: widget.orderId,
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.phone_in_talk, color: Colors.white),
              tooltip: 'Panggilan Telepon',
              onPressed: () {
                ContactHelper.makePhoneCall(widget.driverPhone);
              },
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          // Info Banner
          Container(
            color: Colors.orange.shade50,
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
            child: Row(
              children: [
                Icon(Icons.shield, color: Colors.orange.shade700, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Pesan Anda aman. Jangan berikan informasi sensitif seperti password.',
                    style: TextStyle(color: Colors.orange.shade800, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),

          // Chat List
          Expanded(
            child: Obx(() {
              if (chatController.isLoading.value && chatController.messages.isEmpty) {
                return const Center(child: CircularProgressIndicator());
              }
              return ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.all(16),
                itemCount: chatController.messages.length,
                itemBuilder: (context, index) {
                  final msg = chatController.messages[index];
                  return _buildMessageBubble(msg, context);
                },
              );
            }),
          ),

          // Input Box
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, -5))],
            ),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 38,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: quickReplies.length,
                      itemBuilder: (context, index) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            label: Text(quickReplies[index], style: const TextStyle(fontSize: 12, color: AppTheme.primaryBlue)),
                            backgroundColor: AppTheme.primaryBlue.withOpacity(0.1),
                            side: BorderSide.none,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                            onPressed: () {
                              chatController.sendMessage(quickReplies[index]);
                            },
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Obx(() => IconButton(
                            tooltip: 'Kirim Foto',
                            onPressed: chatController.isUploadingImage.value
                                ? null
                                : () => _showPhotoPickerSheet(context),
                            icon: chatController.isUploadingImage.value
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.add_photo_alternate_rounded, color: AppTheme.primaryBlue, size: 26),
                          )),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          decoration: InputDecoration(
                            hintText: 'Ketik pesan...',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(24),
                              borderSide: BorderSide.none,
                            ),
                            filled: true,
                            fillColor: Colors.grey.shade200,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                          ),
                          onSubmitted: (text) {
                            if (text.trim().isNotEmpty) {
                              chatController.sendMessage(text);
                              _controller.clear();
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      CircleAvatar(
                        backgroundColor: AppTheme.primaryBlue,
                        radius: 22,
                        child: IconButton(
                          icon: const Icon(Icons.send, color: Colors.white, size: 19),
                          onPressed: () {
                            if (_controller.text.trim().isNotEmpty) {
                              chatController.sendMessage(_controller.text);
                              _controller.clear();
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage msg, BuildContext context) {
    final bool hasLocalImage = msg.localImagePath != null && msg.localImagePath!.isNotEmpty;
    final bool hasRemoteImage = msg.imageUrl != null && msg.imageUrl!.isNotEmpty;
    final bool hasImage = hasLocalImage || hasRemoteImage;
    final bool showText = msg.text.trim().isNotEmpty && !(hasImage && msg.text.trim() == '📷 Foto');

    return Align(
      alignment: msg.isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          gradient: msg.isMe
              ? const LinearGradient(colors: [AppTheme.primaryBlue, AppTheme.secondaryBlue])
              : null,
          color: msg.isMe ? null : Colors.white,
          borderRadius: BorderRadius.circular(20).copyWith(
            bottomRight: msg.isMe ? const Radius.circular(0) : const Radius.circular(20),
            bottomLeft: !msg.isMe ? const Radius.circular(0) : const Radius.circular(20),
          ),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 8, offset: const Offset(0, 4))
          ],
          border: msg.isMe ? null : Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          crossAxisAlignment: msg.isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (!msg.isMe && widget.isFood) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: msg.senderType == 'merchant' ? Colors.orange.shade50 : Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: msg.senderType == 'merchant' ? Colors.orange.shade300 : Colors.blue.shade300,
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      msg.senderType == 'merchant' ? Icons.storefront : Icons.two_wheeler,
                      size: 11,
                      color: msg.senderType == 'merchant' ? Colors.orange.shade900 : Colors.blue.shade900,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      msg.senderRoleLabel ?? (msg.senderType == 'merchant' ? 'Restoran / Toko' : 'Kurir Driver'),
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: msg.senderType == 'merchant' ? Colors.orange.shade900 : Colors.blue.shade900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (hasLocalImage)
              Padding(
                padding: EdgeInsets.only(bottom: showText ? 8 : 2),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Image.file(
                        File(msg.localImagePath!),
                        width: 210,
                        height: 180,
                        fit: BoxFit.cover,
                      ),
                      if (msg.isSending)
                        Container(
                          width: 210,
                          height: 180,
                          color: Colors.black45,
                          child: const Center(
                            child: CircularProgressIndicator(color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                ),
              )
            else if (hasRemoteImage)
              Padding(
                padding: EdgeInsets.only(bottom: showText ? 8 : 2),
                child: GestureDetector(
                  onTap: () => _showFullImage(context, msg.imageUrl!),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      msg.imageUrl!,
                      width: 210,
                      height: 180,
                      fit: BoxFit.cover,
                      loadingBuilder: (_, child, progress) {
                        if (progress == null) return child;
                        return Container(
                          width: 210,
                          height: 180,
                          color: Colors.black12,
                          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                        );
                      },
                      errorBuilder: (_, __, ___) => Container(
                        width: 210,
                        height: 100,
                        color: Colors.black12,
                        child: const Icon(Icons.broken_image_rounded, color: Colors.grey, size: 32),
                      ),
                    ),
                  ),
                ),
              ),
            if (showText)
              Text(
                msg.text,
                style: TextStyle(
                  color: msg.isMe ? Colors.white : AppTheme.textMain,
                  fontSize: 15,
                  height: 1.3,
                ),
              ),
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${msg.time.hour.toString().padLeft(2, '0')}:${msg.time.minute.toString().padLeft(2, '0')}',
                  style: TextStyle(
                    color: msg.isMe ? Colors.white70 : AppTheme.textMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (msg.isMe) ...[
                  const SizedBox(width: 4),
                  Icon(
                    msg.isSending ? Icons.schedule : Icons.done_all,
                    color: Colors.white70,
                    size: 12,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
