import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';

import 'core/api_config.dart';
import 'core/colors.dart';
import 'core/notification_service.dart';
import 'features/alarm/alarm_jadwal.dart';
import 'features/auth/splash_page.dart';
import 'features/pendamping/beranda/beranda_page.dart';
import 'features/pendamping/jadwal/jadwal_page.dart';
import 'features/pendamping/jadwal/jadwal_data.dart';
import 'features/pendamping/koneksi/koneksi_page.dart';
import 'features/pendamping/koneksi/tautkan_tunanetra_page.dart';
import 'features/pendamping/profile/profile_page.dart';
import 'features/pendamping/widgets/bottom_bar.dart';
import 'core/alarm_notifier.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

Future<void> main() async {
  // Firebase butuh pengikatan Flutter sebelum dipakai.
  WidgetsFlutterBinding.ensureInitialized();

  // Kegagalan di sini tidak menghentikan aplikasi: lihat NotificationService.
  await NotificationService.init();
  FirebaseMessaging.onBackgroundMessage(alarmBackgroundHandler);
  AlarmJadwal.init();

  // Facebook SDK berbasis JavaScript/WebView perlu diinisialisasi lebih
  // dulu pada web dan desktop. Android/iOS memakai SDK native.
  if (kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS) {
    try {
      await FacebookAuth.i
          .webAndDesktopInitialize(
            appId: ApiConfig.facebookAppId,
            cookie: true,
            xfbml: true,
            version: 'v19.0',
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      // Jangan sampai aplikasi gagal start hanya karena SDK Facebook
      // tidak bisa dimuat. Login Facebook akan menampilkan pesan error.
      debugPrint('Inisialisasi Facebook gagal: $e');
    }
  }

  runApp(const AliceApp());
}

class AliceApp extends StatelessWidget {
  const AliceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'ALICE',
      theme: ThemeData(
        colorSchemeSeed: kPurple,
        useMaterial3: true,
        fontFamily: 'Inter',
        scaffoldBackgroundColor: kBg,
      ),
      home: const SplashPage(),
    );
  }
}

// =====================================================================
//  SHELL APLIKASI (Beranda + Terhubung + Jadwal + Profile)
// =====================================================================
class HomeShell extends StatefulWidget {
  final String? name;
  final String? email;
  final String? role;

  const HomeShell({super.key, this.name, this.email, this.role});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;

  // Kunci ke state tab "Terhubung" supaya bisa disegarkan setelah
  // pendamping selesai menautkan tunanetra baru.
  final GlobalKey<KoneksiPageState> _koneksiKey = GlobalKey<KoneksiPageState>();

  // Kunci ke state tab "Beranda" supaya daftar tunanetra terhubung ikut
  // disegarkan saat tab ini dibuka lagi (mis. setelah menerima tautan baru).
  final GlobalKey<BerandaPageState> _berandaKey = GlobalKey<BerandaPageState>();

  /// Menyegarkan tab "Terhubung" secara berkala selagi tab itu terbuka.
  /// Dengan begitu perubahan status (mis. tunanetra menyetujui tautan dari
  /// perangkatnya) muncul sendiri tanpa perlu menarik layar.
  Timer? _koneksiPollTimer;

  /// Langganan notifikasi push dari backend (jawaban tunanetra atas
  /// pengajuan tautan/jadwal). Payload-nya hanya memicu penyegaran tab.
  StreamSubscription<Map<String, String>>? _pushSub;

  Future<void> _openTautkan() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const TautkanTunanetraPage()),
    );
    if (added == true) {
      _koneksiKey.currentState?.refresh();
      _berandaKey.currentState?.refresh();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _koneksiPollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted || _index != 1) return;
      _koneksiKey.currentState?.silentRefresh();
    });
    _listenToPush();
  }

  /// Berlangganan notifikasi balik dari tunanetra (jawaban pengajuan tautan
  /// maupun jadwal). Saat aplikasi sedang di depan, FCM tidak menampilkan
  /// notifikasi sendiri; pesannya cukup dipakai untuk menyegarkan data.
  void _listenToPush() {
    _pushSub = NotificationService.messages.listen(_onPushMessage);

    // Aplikasi yang baru dibuka dari notifikasi: aliran di atas belum sempat
    // mendengarnya. Segarkan sekarang agar data langsung terbarui.
    if (NotificationService.consumePendingMessage() != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _refreshForPush(null),
      );
    }
  }

  void _onPushMessage(Map<String, String> data) {
    if (!mounted) return;
    _refreshForPush(data['type']);
  }

  /// Menyegarkan tab yang relevan sesuai jenis notifikasi. Tipe tak dikenal
  /// (atau null untuk pesan tertunda) menyegarkan keduanya agar aman.
  void _refreshForPush(String? type) {
    if (type == null || type == 'connection_response') {
      _koneksiKey.currentState?.refresh();
      _berandaKey.currentState?.refresh();
    }
    if (type == null || type == 'schedule_response') {
      scheduleStore.load();
    }
  }

  @override
  void dispose() {
    _pushSub?.cancel();
    _koneksiPollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Setelah kembali ke aplikasi, status tautan bisa saja berubah (misalnya
    // tunanetra baru menyetujui dari perangkatnya). Segarkan tab yang aktif.
    if (_index == 0) _berandaKey.currentState?.refresh();
    if (_index == 1) _koneksiKey.currentState?.refresh();
  }

  void _onTabTapped(int i) {
    setState(() => _index = i);
    // Membuka kembali sebuah tab = kesempatan menyegarkan datanya, karena
    // status bisa saja berubah dari perangkat lain.
    if (i == 0) _berandaKey.currentState?.refresh();
    if (i == 1) _koneksiKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              // IndexedStack menjaga state tiap tab saat berpindah.
              child: IndexedStack(
                index: _index,
                children: [
                  BerandaPage(key: _berandaKey, onTautkan: _openTautkan),
                  KoneksiPage(key: _koneksiKey),
                  const SizedBox.shrink(),
                  const JadwalPage(),
                  ProfilePage(
                    initialName: widget.name,
                    initialEmail: widget.email,
                    initialRole: widget.role,
                  ),
                ],
              ),
            ),
            AppBottomBar(
              selectedIndex: _index,
              onTap: _onTabTapped,
              onAdd: _openTautkan,
            ),
          ],
        ),
      ),
    );
  }
}
