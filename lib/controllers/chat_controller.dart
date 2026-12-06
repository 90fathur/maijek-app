import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'dart:async';
import 'dart:convert';
import '../core/api_client.dart';
import 'auth_controller.dart';

class ChatMessage {
  final String text;
  final bool isMe;
  final DateTime time;
  final String? senderType;
  final String? senderName;
  final String? senderRoleLabel;
  final String? imageUrl;
  final String? localImagePath;
  final bool isSending;

  ChatMessage({
    required this.text,
    required this.isMe,
    required this.time,
    this.senderType,
    this.senderName,
    this.senderRoleLabel,
    this.imageUrl,
    this.localImagePath,
    this.isSending = false,
  });
}

class ChatController extends GetxController {
  final String orderId;
  final String senderType; // 'user' or 'driver'
  final bool isFood;
  
  var messages = <ChatMessage>[].obs;
  var isLoading = true.obs;
  var isUploadingImage = false.obs;
  
  Timer? _timer;

  ChatController({required this.orderId, required this.senderType, this.isFood = false});

  @override
  void onInit() {
    super.onInit();
    fetchMessages();
    // Polling setiap 3 detik
    _timer = Timer.periodic(const Duration(seconds: 3), (timer) {
      fetchMessages(isBackground: true);
    });
  }

  @override
  void onClose() {
    _timer?.cancel();
    super.onClose();
  }

  String? _resolveChatImageUrl(dynamic msg) {
    final rawUrl = (msg['image_url'] ?? '').toString().trim();
    if (rawUrl.isNotEmpty) {
      return rawUrl.startsWith('http') ? rawUrl : ApiClient.getImageUrl(rawUrl);
    }
    final rawImg = (msg['image'] ?? '').toString().trim();
    if (rawImg.isNotEmpty) {
      return rawImg.startsWith('http')
          ? rawImg
          : ApiClient.getImageUrl('/uploads/chats/$rawImg');
    }
    return null;
  }

  Future<void> fetchMessages({bool isBackground = false}) async {
    if (!isBackground) isLoading.value = true;
    
    try {
      // Karena routingnya ada di group /user/orders/chat dan /driver/orders/chat
      String endpoint = senderType == 'user' 
          ? (isFood ? '/user/orders/food-chat/$orderId' : '/user/orders/chat/$orderId') 
          : (isFood ? '/driver/orders/food-chat/$orderId' : '/driver/orders/chat/$orderId');
      final response = await ApiClient.get(endpoint);
      
      if (response.statusCode == 200) {
        var body = jsonDecode(response.body);
        if (body['data'] != null) {
          List<ChatMessage> newMessages = [];
          for (var msg in body['data']) {
            final parsedTime = DateTime.tryParse((msg['created_at'] ?? '').toString()) ?? DateTime.now();
            newMessages.add(ChatMessage(
              text: (msg['message'] ?? '').toString(),
              isMe: msg['sender_type'] == senderType,
              time: parsedTime,
              senderType: msg['sender_type'],
              senderName: msg['sender_name'],
              senderRoleLabel: msg['sender_role_label'],
              imageUrl: _resolveChatImageUrl(msg),
            ));
          }
          final pendingLocal = messages.where((m) => m.isSending).toList();
          if (pendingLocal.isNotEmpty) {
            newMessages.addAll(pendingLocal);
          }
          messages.value = newMessages;
        }
      }
    } catch (e) {
      // ignore
    } finally {
      if (!isBackground) isLoading.value = false;
    }
  }

  Future<void> sendMessage(String text) async {
    if (text.trim().isEmpty) return;

    final authController = Get.find<AuthController>();
    final senderId = authController.userData['id'];

    // Optimistic UI update
    messages.add(ChatMessage(
      text: text.trim(),
      isMe: true,
      time: DateTime.now(),
    ));

    try {
      String endpoint = senderType == 'user' 
          ? (isFood ? '/user/orders/food-chat' : '/user/orders/chat') 
          : (isFood ? '/driver/orders/food-chat' : '/driver/orders/chat');
      
      var payload = isFood ? {
        'food_order_id': orderId,
        'message': text.trim(),
      } : {
        'order_id': orderId,
        'sender_type': senderType,
        'sender_id': senderId,
        'message': text.trim(),
      };

      await ApiClient.post(endpoint, payload);
      // Background fetch akan menyinkronkan chat tak lama lagi
    } catch (e) {
      Get.snackbar('Error', 'Gagal mengirim pesan');
    }
  }

  Future<void> sendImage(String imagePath, {String caption = ''}) async {
    if (imagePath.trim().isEmpty || isUploadingImage.value) return;

    final cleanCaption = caption.trim();
    final tempMsg = ChatMessage(
      text: cleanCaption.isNotEmpty ? cleanCaption : '📷 Foto',
      isMe: true,
      time: DateTime.now(),
      localImagePath: imagePath,
      isSending: true,
    );

    isUploadingImage.value = true;
    messages.add(tempMsg);

    try {
      String endpoint = senderType == 'user'
          ? (isFood ? '/user/orders/food-chat' : '/user/orders/chat')
          : (isFood ? '/driver/orders/food-chat' : '/driver/orders/chat');

      final fields = <String, String>{
        if (isFood) 'food_order_id': orderId else 'order_id': orderId,
        if (cleanCaption.isNotEmpty) 'message': cleanCaption,
      };

      final streamed = await ApiClient.multipartPost(
        endpoint,
        fields,
        fileKey: 'image',
        filePath: imagePath,
      );
      final respBody = await streamed.stream.bytesToString();

      messages.remove(tempMsg);

      if (streamed.statusCode == 200 || streamed.statusCode == 201) {
        await fetchMessages(isBackground: true);
      } else {
        String errMsg = 'Gagal mengirim foto';
        try {
          final parsed = jsonDecode(respBody);
          if (parsed is Map && parsed['message'] != null) {
            errMsg = parsed['message'].toString();
          }
        } catch (_) {}
        Get.snackbar(
          'Gagal Kirim Foto',
          errMsg,
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } catch (e) {
      messages.remove(tempMsg);
      Get.snackbar(
        'Error',
        'Gagal mengunggah foto ke chat',
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    } finally {
      isUploadingImage.value = false;
    }
  }
}
