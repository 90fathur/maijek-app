import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/theme.dart';
import '../../core/contact_helper.dart';
import '../../core/utils.dart';
import '../../controllers/auth_controller.dart';
import 'edit_profile_view.dart';
import 'cs_chat_view.dart';
import 'legal_view.dart';

class ProfileView extends StatelessWidget {
  const ProfileView({super.key});

  @override
  Widget build(BuildContext context) {
    final AuthController authController = Get.find<AuthController>();

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      appBar: AppBar(
        title: const Text('Profil Saya', style: TextStyle(color: AppTheme.textMain, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0.5,
        iconTheme: const IconThemeData(color: AppTheme.textMain),
      ),
      body: Obx(() {
        final user = authController.userData;
        String userName = (user['name'] ?? 'Pengguna Maijek').toString();
        String userPhone = (user['phone'] ?? '').toString();
        String? userEmail = user['email']?.toString();
        int coins = int.tryParse(user['coins']?.toString() ?? '0') ?? 0;
        int nameChangesCount = int.tryParse(user['name_changes_count']?.toString() ?? '0') ?? 0;
        bool canChangeName = user['can_change_name'] != false && nameChangesCount < 1;

        int totalOrdersCompleted = int.tryParse(user['total_orders_completed']?.toString() ?? '0') ?? 0;
        String customerTier = (user['customer_tier'] ?? (totalOrdersCompleted >= 10 ? 'Pelanggan Setia' : (totalOrdersCompleted >= 3 ? 'Pelanggan Aktif' : (totalOrdersCompleted >= 1 ? 'Mencoba Layanan' : 'Pelanggan Baru')))).toString();
        int totalRideOrders = int.tryParse(user['total_ride_orders']?.toString() ?? '0') ?? 0;
        int totalFoodOrders = int.tryParse(user['total_food_orders']?.toString() ?? '0') ?? 0;

        bool referralEnabled = user['referral_enabled'] != false && user['referral_enabled']?.toString() != '0';
        String referralCode = (user['referral_code'] ?? '').toString().trim();
        int referrerBonus = int.tryParse(user['referral_referrer_bonus']?.toString() ?? '5000') ?? 5000;
        int refereeBonus = int.tryParse(user['referral_referee_bonus']?.toString() ?? '3000') ?? 3000;
        int minOrderAmt = int.tryParse(user['referral_min_order_amount']?.toString() ?? '10000') ?? 10000;
        int invitedCount = int.tryParse(user['referral_invited_count']?.toString() ?? '0') ?? 0;
        int rewardedCount = int.tryParse(user['referral_rewarded_count']?.toString() ?? '0') ?? 0;

        return RefreshIndicator(
          onRefresh: () => authController.fetchProfile(),
          color: const Color(0xFF059669),
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            children: [
            // 1. Avatar & Info Header
            Center(
              child: Stack(
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: AppTheme.primaryNavy,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppTheme.accentGold, width: 3),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.primaryNavy.withValues(alpha: 0.15),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: (user['photo_url'] != null && user['photo_url'].toString().isNotEmpty)
                          ? (user['photo_url'].toString().startsWith('http')
                              ? Image.network(
                                  user['photo_url'].toString(),
                                  fit: BoxFit.cover,
                                  errorBuilder: (c, e, s) => const Icon(Icons.person, color: Colors.white, size: 50),
                                )
                              : Image.file(
                                  File(user['photo_url'].toString()),
                                  fit: BoxFit.cover,
                                  errorBuilder: (c, e, s) => const Icon(Icons.person, color: Colors.white, size: 50),
                                ))
                          : const Icon(Icons.person, color: Colors.white, size: 50),
                    ),
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: GestureDetector(
                      onTap: () => Get.to(() => const EditProfileView()),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppTheme.accentGold, width: 1.5),
                          boxShadow: [
                            BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 4),
                          ],
                        ),
                        child: const Icon(Icons.edit, color: AppTheme.primaryNavy, size: 16),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              userName,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.textMain),
            ),
            const SizedBox(height: 6),

            // Nomor HP Pill Badge Utama di Header
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF059669).withValues(alpha: 0.4)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF059669).withValues(alpha: 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.phone_android_rounded, size: 16, color: Color(0xFF059669)),
                    const SizedBox(width: 6),
                    Text(
                      userPhone.isNotEmpty && userPhone != '-'
                          ? ContactHelper.formatDisplayPhone(userPhone)
                          : 'Nomor HP belum diatur',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: Color(0xFF065F46), letterSpacing: 0.3),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text('Terverifikasi', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF059669))),
                    ),
                  ],
                ),
              ),
            ),
            if (userEmail != null && userEmail.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                userEmail,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
              ),
            ],
            const SizedBox(height: 12),

            // Badge Koin Maijek
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
                decoration: BoxDecoration(
                  color: AppTheme.goldLight,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppTheme.accentGold.withValues(alpha: 0.6)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.stars_rounded, color: AppTheme.goldDark, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      'Koin Reward: $coins',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.goldDark),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Kartu Jam Terbang & Aktivitas Pesanan Maijek
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF065F46), Color(0xFF047857), Color(0xFF059669)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF059669).withValues(alpha: 0.25),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.verified_rounded, color: Colors.white, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                customerTier.toUpperCase(),
                                style: const TextStyle(
                                  color: Color(0xFFFEF08A),
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                            const Spacer(),
                            if (totalOrdersCompleted > 0)
                              Text(
                                '$totalRideOrders Ride • $totalFoodOrders Food',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.8),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '$totalOrdersCompleted Kali Menggunakan Maijek',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          totalOrdersCompleted == 0
                              ? 'Yuk pesan perjalanan atau makanan pertamamu!'
                              : 'Terima kasih telah setia mempercayakan Maijek!',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (referralEnabled && referralCode.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF5B21B6), Color(0xFF7C3AED)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF7C3AED).withValues(alpha: 0.25),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFDE68A), size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Undang Teman & Dapat Saldo',
                                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                refereeBonus > 0
                                    ? 'Bonus ${Formatter.currency(referrerBonus)} untukmu & ${Formatter.currency(refereeBonus)} untuk teman!'
                                    : 'Dapat bonus Mai-Pay ${Formatter.currency(referrerBonus)} per teman!',
                                style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'KODE REFERRAL ANDA',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.grey.shade600, letterSpacing: 0.6),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  referralCode,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF4C1D95),
                                    letterSpacing: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: referralCode));
                                  Get.snackbar(
                                    'Kode Disalin',
                                    'Kode referral $referralCode siap dibagikan!',
                                    snackPosition: SnackPosition.TOP,
                                    backgroundColor: const Color(0xFF5B21B6),
                                    colorText: Colors.white,
                                    duration: const Duration(seconds: 2),
                                  );
                                },
                                icon: const Icon(Icons.copy_rounded, size: 15),
                                label: const Text('Salin', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF5B21B6),
                                  side: const BorderSide(color: Color(0xFFDDD6FE)),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: () async {
                                  final bonusLine = refereeBonus > 0
                                      ? 'dan dapat bonus Mai-Pay ${Formatter.currency(refereeBonus)} setelah order pertama!'
                                      : 'untuk nikmati layanan ojek & kurir lokal Maijek!';
                                  final msg = Uri.encodeComponent(
                                    'Yuk pakai aplikasi Maijek! Daftar dengan kode referral aku *$referralCode* $bonusLine',
                                  );
                                  final uri = Uri.parse('https://wa.me/?text=$msg');
                                  try {
                                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                                  } catch (_) {
                                    Get.snackbar('Info', 'Tidak dapat membuka WhatsApp');
                                  }
                                },
                                icon: const Icon(Icons.share_rounded, size: 15),
                                label: const Text('Bagikan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            '$invitedCount teman bergabung • $rewardedCount cair',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 11.5, fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Min. order ${Formatter.currency(minOrderAmt)}',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),

            // Informasi Akun & Keamanan
            _buildSectionHeader('Informasi Akun'),
            _buildCardGroup([
              _buildInfoTile(
                icon: Icons.person_outline_rounded,
                iconColor: AppTheme.primaryNavy,
                label: 'Nama Lengkap Akun',
                value: userName,
                badgeText: canChangeName ? 'Bisa Diubah (1x)' : 'Nama Terkunci',
                badgeColor: canChangeName ? AppTheme.primaryBlue : Colors.orange.shade800,
                badgeBg: canChangeName ? AppTheme.primaryBlue.withValues(alpha: 0.1) : Colors.orange.shade50,
                subtitle: canChangeName
                    ? 'Nama akun hanya dapat diubah 1 kali saja'
                    : 'Nama telah diubah dan terkunci secara permanen',
              ),
              _buildDivider(),
              _buildInfoTile(
                icon: Icons.phone_android_rounded,
                iconColor: const Color(0xFF059669),
                label: 'Nomor Handphone Terdaftar',
                value: userPhone.isNotEmpty && userPhone != '-' ? ContactHelper.formatDisplayPhone(userPhone) : '-',
                badgeText: 'WhatsApp Aktif',
                badgeColor: const Color(0xFF059669),
                badgeBg: const Color(0xFFECFDF5),
                subtitle: 'Digunakan untuk login akun & komunikasi pesanan',
              ),
              _buildDivider(),
              _buildInfoTile(
                icon: Icons.receipt_long_rounded,
                iconColor: const Color(0xFF059669),
                label: 'Aktivitas Penggunaan Layanan',
                value: '$totalOrdersCompleted Kali Pesanan Selesai',
                badgeText: customerTier,
                badgeColor: const Color(0xFF059669),
                badgeBg: const Color(0xFFECFDF5),
                subtitle: totalOrdersCompleted == 0
                    ? 'Belum ada riwayat pesanan selesai'
                    : 'Akumulasi total pesanan Ride, Send, Titip & MaiFood',
              ),
              if (userEmail != null && userEmail.trim().isNotEmpty) ...[
                _buildDivider(),
                _buildInfoTile(
                  icon: Icons.email_outlined,
                  iconColor: Colors.deepPurple,
                  label: 'Alamat Email',
                  value: userEmail,
                ),
              ],
            ]),
            const SizedBox(height: 20),

            // Kategori 1: Akun & Aktivitas
            _buildSectionHeader('Menu Profil'),
            _buildCardGroup([
              _buildMenuTile(
                icon: Icons.edit_note_rounded,
                iconColor: AppTheme.primaryBlue,
                title: 'Edit Data Profil',
                subtitle: canChangeName
                    ? 'Ubah Nama (1x), Foto Profil & Email'
                    : 'Ubah Foto Profil & Email (Nama Sudah Terkunci)',
                onTap: () => Get.to(() => const EditProfileView()),
              ),
              _buildDivider(),
              _buildMenuTile(
                icon: Icons.history,
                iconColor: Colors.teal,
                title: 'Riwayat Pesanan',
                subtitle: 'Daftar perjalanan & pesanan MaiFood Anda',
                onTap: () => Get.toNamed('/history'),
              ),
            ]),

            const SizedBox(height: 20),

            // Kategori 2: Pusat Bantuan & Dukungan
            _buildSectionHeader('Bantuan & Layanan Pelanggan'),
            _buildCardGroup([
              _buildMenuTile(
                icon: Icons.support_agent,
                iconColor: AppTheme.primaryBlue,
                title: 'Pusat Bantuan (Chat CS)',
                subtitle: 'Konsultasi keluhan langsung di aplikasi',
                onTap: () => Get.to(() => const CsChatView()),
              ),
              _buildDivider(),
              _buildMenuTile(
                icon: Icons.chat,
                iconColor: const Color(0xFF25D366),
                title: 'WhatsApp CS Resmi (24/7)',
                subtitle: 'Hubungi admin resmi Maijek (+62 851-1722-8559)',
                onTap: () {
                  ContactHelper.openWhatsApp(
                    phone: '085117228559',
                    name: 'CS Maijek',
                    customMessage: 'Halo Tim Layanan Maijek, saya $userName ($userPhone). Saya butuh bantuan terkait aplikasi Maijek.',
                  );
                },
              ),
            ]),

            const SizedBox(height: 20),

            // Kategori 3: Legal & Keamanan (Play Store Compliance)
            _buildSectionHeader('Ketentuan & Privasi (Legal)'),
            _buildCardGroup([
              _buildMenuTile(
                icon: Icons.gavel_rounded,
                iconColor: Colors.deepPurple,
                title: 'Syarat & Ketentuan Layanan',
                subtitle: 'Aturan & ketentuan penggunaan layanan Maijek',
                onTap: () => Get.to(() => const LegalView(type: LegalType.terms)),
              ),
              _buildDivider(),
              _buildMenuTile(
                icon: Icons.security_rounded,
                iconColor: Colors.indigo,
                title: 'Kebijakan Privasi (Privacy Policy)',
                subtitle: 'Perlindungan data pribadi & izin lokasi GPS',
                onTap: () => Get.to(() => const LegalView(type: LegalType.privacy)),
              ),
              _buildDivider(),
              _buildMenuTile(
                icon: Icons.delete_forever_rounded,
                iconColor: Colors.red.shade700,
                title: 'Hapus Akun Saya',
                subtitle: 'Penghapusan data akun (Sesuai Google Play)',
                textColor: Colors.red.shade700,
                onTap: () => _confirmDeleteAccount(context, authController),
              ),
            ]),

            const SizedBox(height: 28),

            // Tombol Keluar Akun
            OutlinedButton.icon(
              onPressed: () {
                Get.defaultDialog(
                  title: 'Keluar Akun',
                  titleStyle: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.textMain),
                  middleText: 'Apakah Anda yakin ingin keluar dari akun ini?',
                  textConfirm: 'Ya, Keluar',
                  textCancel: 'Batal',
                  confirmTextColor: Colors.white,
                  buttonColor: Colors.red,
                  cancelTextColor: Colors.grey.shade700,
                  onConfirm: () {
                    Get.back();
                    authController.logout();
                  },
                );
              },
              icon: const Icon(Icons.logout, color: Colors.red, size: 20),
              label: const Text('Keluar dari Akun', style: TextStyle(color: Colors.red, fontSize: 15, fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: const BorderSide(color: Colors.red),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),

            const SizedBox(height: 24),

            // Footer Versi Aplikasi
            Center(
              child: Column(
                children: [
                  Text(
                    'Maijek Indonesia v1.0.13',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '© 2026 CV Mandarlink Group • Polewali Mandar',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      );
    }),
  );
}

  Widget _buildInfoTile({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    String? badgeText,
    Color? badgeColor,
    Color? badgeBg,
    String? subtitle,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: AppTheme.textMain)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                ],
              ],
            ),
          ),
          if (badgeText != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: badgeBg ?? Colors.grey.shade100,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: (badgeColor ?? Colors.grey).withValues(alpha: 0.3)),
              ),
              child: Text(
                badgeText,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: badgeColor ?? Colors.grey.shade800),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: AppTheme.textMuted,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildCardGroup(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }

  Widget _buildMenuTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    Color? textColor,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 22),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 15,
          color: textColor ?? AppTheme.textMain,
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            )
          : null,
      trailing: const Icon(Icons.chevron_right, color: Colors.grey, size: 20),
      onTap: onTap,
    );
  }

  Widget _buildDivider() {
    return Divider(height: 1, indent: 64, endIndent: 16, color: Colors.grey.shade200);
  }

  void _confirmDeleteAccount(BuildContext context, AuthController authController) {
    Get.defaultDialog(
      title: 'Hapus Akun Permanen?',
      titleStyle: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red, fontSize: 18),
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.warning_amber_rounded, color: Colors.red, size: 40),
            ),
            const SizedBox(height: 14),
            const Text(
              'Tindakan ini bersifat permanen dan tidak dapat dibatalkan.\n\n'
              'Seluruh data pribadi, saldo koin, dan riwayat pesanan Anda akan dihapus dari server Maijek sesuai dengan Kebijakan Perlindungan Data (Google Play Data Safety).',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppTheme.textMuted, height: 1.5),
            ),
          ],
        ),
      ),
      textConfirm: 'Ya, Hapus Akun Saya',
      textCancel: 'Batal',
      confirmTextColor: Colors.white,
      buttonColor: Colors.red,
      cancelTextColor: Colors.grey.shade700,
      onConfirm: () {
        Get.back();
        authController.deleteAccount();
      },
    );
  }
}
