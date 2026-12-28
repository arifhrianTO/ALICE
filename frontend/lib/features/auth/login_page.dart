import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_config.dart';
import '../../core/notification_service.dart';
import '../../main.dart';
import '../tunanetra/voice_page.dart';
import 'email_login_page.dart';
import 'role_page.dart';

/// Halaman pilih metode masuk.
/// Menerima [role] dari halaman pilih peran.
class LoginPage extends StatelessWidget {
  final String role;
  const LoginPage({super.key, this.role = 'pendamping'});

  // Warna sesuai desain
  static const _bg = Color(0xFF46337E);
  static const _ink = Color(0xFF46337E); // teks & ikon tombol
  static const _pink = Color(0xFFFFDADA);
  static const _lavender = Color(0xFFDEDDFF);
  static const _link = Color(0xFFFF9E9E);

  // Web Application client ID — dipakai sebagai serverClientId supaya
  // idToken di-generate dengan aud yang cocok untuk backend.
  static const _serverClientId =
      '562542839875-2le8jkh5cglu0n5fggfhv7njc6polhs7.apps.googleusercontent.com';

  void _back(BuildContext context) {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const RolePage()),
      );
    }
  }

  /// Login Google OAuth asli.
  Future<void> _googleLogin(BuildContext context) async {
    final googleSignIn = GoogleSignIn(
      // Di web, google_sign_in memakai `clientId` (Web OAuth client).
      // Di Android, `serverClientId` yang menentukan aud idToken.
      clientId: kIsWeb ? _serverClientId : null,
      serverClientId: _serverClientId,
      scopes: ['email', 'profile'],
    );

    try {
      final account = await googleSignIn.signIn();
      if (account == null) return; // user batal

      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Gagal mendapatkan token Google.')),
          );
        }
        return;
      }

      final url = Uri.parse('${ApiConfig.baseUrl}/api/auth/google');
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'id_token': idToken, 'role': role}),
          )
          .timeout(const Duration(seconds: 15));

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      if (response.statusCode != 200) {
        final msg =
            data['message'] as String? ??
            'Login gagal (${response.statusCode})';
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(msg)));
        }
        return;
      }

      final payload = data['data'] as Map<String, dynamic>? ?? {};
      final user = payload['user'] as Map<String, dynamic>? ?? {};
      final token = payload['token'] as String? ?? '';
      final userID = user['user_id'] as String? ?? '';
      final userName = user['name'] as String? ?? account.displayName ?? '';
      final userEmail = user['email'] as String? ?? account.email;
      final userRole = user['role'] as String? ?? role;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isLoggedIn', true);
      await prefs.setString('session_token', token);
      await prefs.setString('user_id', userID);
      await prefs.setString('user_role', userRole);
      await prefs.setString('user_name', userName);
      await prefs.setString('user_email', userEmail);

      // Daftarkan HP ini supaya bisa menerima notifikasi atas nama akun
      // yang baru saja masuk.
      await NotificationService.registerCurrentDevice();

      if (!context.mounted) return;

      if (userRole == 'tunanetra') {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => const VoicePage()),
          (_) => false,
        );
      } else {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) =>
                HomeShell(name: userName, email: userEmail, role: userRole),
          ),
          (_) => false,
        );
      }
    } catch (e) {
      debugPrint('Google login gagal: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Tidak dapat terhubung. Pastikan koneksi internet aktif, lalu coba lagi.',
            ),
          ),
        );
      }
    }
  }

  /// Login Facebook memakai SDK resmi, lalu menukar access token ke backend.
  Future<void> _loginWithFacebook(BuildContext context) async {
    LoginResult result;
    try {
      result = await FacebookAuth.instance.login(
        permissions: const ['email', 'public_profile'],
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Facebook tidak bisa dibuka: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    if (result.status == LoginStatus.cancelled) return;

    if (result.status != LoginStatus.success || result.accessToken == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message ?? 'Login Facebook gagal.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final accessToken = result.accessToken!;
    final accessTokenValue = accessToken.tokenString;
    // iOS memakai Limited Login (JWT OIDC) bila ATT tidak diberikan.
    final tokenType = accessToken is LimitedToken ? 'limited' : 'classic';

    if (!context.mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          const Center(child: CircularProgressIndicator(color: Colors.white)),
    );

    var loadingVisible = true;
    void closeLoading() {
      if (!loadingVisible || !context.mounted) return;
      loadingVisible = false;
      Navigator.of(context, rootNavigator: true).pop();
    }

    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/auth/facebook');
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'access_token': accessTokenValue,
              'token_type': tokenType,
              'role': role,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (!context.mounted) return;
      closeLoading();

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      if (response.statusCode != 200 && response.statusCode != 201) {
        final msg =
            data['message'] as String? ??
            'Login Facebook gagal (${response.statusCode})';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.redAccent),
        );
        return;
      }

      final payload = data['data'] as Map<String, dynamic>? ?? {};
      final user = payload['user'] as Map<String, dynamic>? ?? {};
      final sessionToken = payload['token'] as String? ?? '';
      final userID = user['user_id'] as String? ?? '';
      final userName = user['name'] as String? ?? 'Pengguna Facebook';
      final userEmail = user['email'] as String? ?? '';
      final userRole = user['role'] as String? ?? role;
      final userPhone = user['phone_number'] as String? ?? '';
      final userAddress = user['address'] as String? ?? '';

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isLoggedIn', true);
      await prefs.setString('session_token', sessionToken);
      await prefs.setString('user_id', userID);
      await prefs.setString('user_role', userRole);
      await prefs.setString('user_name', userName);
      await prefs.setString('user_email', userEmail);
      if (userPhone.isNotEmpty) {
        await prefs.setString('user_phone', userPhone);
      }
      if (userAddress.isNotEmpty) {
        await prefs.setString('user_address', userAddress);
      }

      if (!context.mounted) return;

      final isTunanetra = userRole == 'tunanetra';
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => isTunanetra ? const VoicePage() : const HomeShell(),
        ),
        (_) => false,
      );
    } catch (e) {
      closeLoading();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Tidak dapat terhubung. Pastikan koneksi internet aktif, lalu coba lagi.',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }


  /// Menampilkan pop-up Persyaratan Layanan atau Kebijakan Privasi.
  void _showLegalDialog(
    BuildContext context, {
    required String title,
    required List<Widget> sections,
  }) {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Container(
            constraints: const BoxConstraints(maxHeight: 560),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 22, 14, 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tutup',
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(Icons.close, color: _ink),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFEAE7F2)),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: sections,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 20),
                  child: SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _bg,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Mengerti',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _legalHeading(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          color: _ink,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _legalParagraph(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xFF55516A),
        fontSize: 13,
        height: 1.55,
      ),
    );
  }

  void _showTerms(BuildContext context) {
    _showLegalDialog(
      context,
      title: 'Persyaratan Layanan',
      sections: [
        _legalParagraph(
          'Dengan menggunakan aplikasi ALICE, Anda menyatakan telah membaca '
          'dan memahami persyaratan layanan berikut.',
        ),
        _legalHeading('1. Penggunaan Layanan'),
        _legalParagraph(
          'ALICE menyediakan fitur informasi harian, pengingat, jadwal, '
          'serta fitur pendukung komunikasi dan pendampingan. Anda wajib '
          'menggunakan layanan secara bertanggung jawab dan tidak '
          'menyalahgunakan fitur yang tersedia.',
        ),
        _legalHeading('2. Akun Pengguna'),
        _legalParagraph(
          'Anda bertanggung jawab menjaga keamanan akun dan memastikan '
          'informasi yang diberikan benar serta terkini. Jangan membagikan '
          'kata sandi, kode verifikasi, atau informasi akses kepada orang lain.',
        ),
        _legalHeading('3. Fitur Pendampingan dan Lokasi'),
        _legalParagraph(
          'Penggunaan fitur penautan, jadwal, dan informasi lokasi harus '
          'dilakukan dengan persetujuan pihak terkait. Informasi lokasi '
          'dapat bergantung pada izin perangkat, koneksi, dan ketersediaan '
          'layanan lokasi.',
        ),
        _legalHeading('4. Ketersediaan Layanan'),
        _legalParagraph(
          'Beberapa fitur dapat tidak tersedia atau mengalami keterlambatan '
          'karena gangguan jaringan, perangkat, pemeliharaan, atau faktor '
          'di luar kendali ALICE. ALICE bukan pengganti layanan darurat.',
        ),
        _legalHeading('5. Perubahan Persyaratan'),
        _legalParagraph(
          'Persyaratan dapat diperbarui dari waktu ke waktu. Perubahan akan '
          'ditampilkan melalui aplikasi. Dengan tetap menggunakan layanan '
          'setelah perubahan berlaku, Anda dianggap menyetujui persyaratan '
          'yang telah diperbarui.',
        ),
      ],
    );
  }

  void _showPrivacyPolicy(BuildContext context) {
    _showLegalDialog(
      context,
      title: 'Kebijakan Privasi',
      sections: [
        _legalParagraph(
          'Kebijakan ini menjelaskan bagaimana aplikasi ALICE menggunakan '
          'dan melindungi informasi pengguna saat layanan digunakan.',
        ),
        _legalHeading('1. Informasi yang Dikumpulkan'),
        _legalParagraph(
          'ALICE dapat memproses informasi akun seperti nama, alamat email, '
          'nomor telepon, serta informasi yang Anda masukkan saat menggunakan '
          'fitur aplikasi. Jika diizinkan, aplikasi juga dapat mengakses '
          'informasi lokasi untuk mendukung fitur pendampingan.',
        ),
        _legalHeading('2. Penggunaan Informasi'),
        _legalParagraph(
          'Informasi digunakan untuk menyediakan dan mengelola akun, '
          'menjalankan fitur aplikasi, menghubungkan pengguna dengan '
          'pendamping, mengelola jadwal dan pengingat, serta meningkatkan '
          'keamanan dan kualitas layanan.',
        ),
        _legalHeading('3. Berbagi Informasi'),
        _legalParagraph(
          'Informasi hanya ditampilkan atau dibagikan sesuai fungsi fitur '
          'yang digunakan dan izin yang diberikan. Informasi yang berkaitan '
          'dengan pendampingan dapat terlihat oleh akun yang telah ditautkan '
          'sesuai mekanisme aplikasi.',
        ),
        _legalHeading('4. Keamanan Data'),
        _legalParagraph(
          'ALICE menerapkan langkah-langkah yang wajar untuk menjaga '
          'informasi pengguna. Namun, tidak ada metode penyimpanan atau '
          'pengiriman data melalui jaringan yang dapat dijamin sepenuhnya '
          'aman.',
        ),
        _legalHeading('5. Izin Perangkat'),
        _legalParagraph(
          'Aplikasi dapat meminta izin seperti lokasi dan notifikasi. '
          'Anda dapat mengatur atau mencabut izin tersebut melalui '
          'pengaturan perangkat. Beberapa fitur mungkin tidak berfungsi '
          'optimal jika izin dinonaktifkan.',
        ),
        _legalHeading('6. Perubahan Kebijakan'),
        _legalParagraph(
          'Kebijakan Privasi dapat diperbarui sesuai perkembangan layanan '
          'dan kebutuhan perlindungan data. Versi terbaru akan tersedia '
          'melalui aplikasi.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    const footerStyle = TextStyle(
       color: Colors.white70,
      fontSize: 12,
      height: 1.4,
    );
    final linkStyle = footerStyle.copyWith(
      color: _link,
      decoration: TextDecoration.underline,
      decorationColor: _link,
    );

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            children: [
              const SizedBox(height: 38),

              // Tombol Kembali
              Align(
                alignment: Alignment.topLeft,
                child: Transform.translate(
                  offset: const Offset(-21, 0),
                  child: _BackPill(onTap: () => _back(context)),
                ),
              ),

              const SizedBox(height: 40),

              // Logo
              Semantics(
                label: 'Logo aplikasi ALICE',
                image: true,
                child: Image.asset(
                  'assets/icons/logo_icon.png',
                  height: 150,
                  fit: BoxFit.contain,
                ),
              ),

              const SizedBox(height: 10),

              const Text(
                'Masuk',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Masuk untuk memulai perjalanan bersama ALICE!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 15,
                  height: 1.35,
                ),
              ),

              const SizedBox(height: 56),

              _LoginButton(
                text: 'Masuk dengan Google',
                background: Colors.white,
                icon: Image.asset(
                  'assets/icons/Google.png',
                  width: 40,
                  height: 40,
                  fit: BoxFit.contain,
                ),
                onTap: () => _googleLogin(context),
              ),

              if (role == 'pendamping') ...[
                const SizedBox(height: 22),
                _LoginButton(
                  text: 'Masuk dengan Email',
                  background: _pink,
                  icon: const Icon(
                    Icons.email,
                    color: Color(0xFFD94545),
                    size: 30,
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EmailLoginPage(role: role),
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 22),
              _LoginButton(
                text: 'Masuk dengan Facebook',
                background: _lavender,
                icon: Image.asset(
                  'assets/icons/Facebook.png',
                  width: 40,
                  height: 40,
                  fit: BoxFit.contain,
                ),
                onTap: () => _loginWithFacebook(context),
              ),

              const SizedBox(height: 52),

              Semantics(
                label: 'Dengan melanjutkan, Anda menyatakan bahwa Anda menyetujui Persyaratan Layanan dan Kebijakan Privasi kami',
                excludeSemantics: false,
                child: RichText(
                  textAlign: TextAlign.center,
                  text: TextSpan(
                    style: footerStyle,
                    children: [
                      const TextSpan(
                        text: 'Dengan melanjutkan, Anda menyatakan bahwa bahwa Anda menyetujui ',
                      ),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: GestureDetector(
                          onTap: () => _showTerms(context),
                          child: Text(
                            'Persyaratan Layanan',
                            style: linkStyle,
                          ),
                        ),
                      ),
                      const TextSpan(text: ' dan '),
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: GestureDetector(
                          onTap: () => _showPrivacyPolicy(context),
                          child: Text(
                            'Kebijakan Privasi',
                            style: linkStyle,
                          ),
                        ),
                      ),
                      const TextSpan(text: ' kami'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tombol "Kembali" berbentuk pil.
class _BackPill extends StatelessWidget {
  final VoidCallback onTap;
  const _BackPill({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Kembali',
      hint: 'Ketuk dua kali untuk kembali ke pemilihan peran',
      excludeSemantics: true,
      child: Material(
        color: LoginPage._pink,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.arrow_back_ios_new, size: 12, color: LoginPage._ink),
                SizedBox(width: 8),
                Text(
                  'Kembali',
                  style: TextStyle(
                    color: LoginPage._ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tombol login lebar: ikon di kiri, teks rata kiri setelah ikon.
class _LoginButton extends StatelessWidget {
  final String text;
  final Color background;
  final Widget icon;
  final VoidCallback onTap;

  const _LoginButton({
    required this.text,
    required this.background,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: text,
      hint: 'Ketuk dua kali untuk $text',
      excludeSemantics: true,
      child: Material(
        color: background,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 55,
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.only(left: 20, right: 12),
              child: Row(
                children: [
                  SizedBox(width: 28, child: Center(child: icon)),
                  const SizedBox(width: 13),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        text,
                        maxLines: 1,
                        style: const TextStyle(
                          color: LoginPage._ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
