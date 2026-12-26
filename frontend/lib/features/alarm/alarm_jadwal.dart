import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import '../../core/notification_service.dart';
import '../../core/alarm_notifier.dart';
import '../../core/colors.dart';

/// Pasang di MaterialApp(navigatorKey: navigatorKey)
final navigatorKey = GlobalKey<NavigatorState>();

class AlarmJadwal {
  static StreamSubscription<RemoteMessage>? _sub;
  static StreamSubscription<RemoteMessage>? _subBuka;
  static final aktif = ValueNotifier<bool>(false);

  /// Panggil sekali di main(), setelah NotificationService.init()
  static void init() {
    // 1. Pesan tiba saat app terbuka: bunyi hanya untuk jam jadwal tepat.
    _sub ??= FirebaseMessaging.onMessage.listen((m) {
      if (m.data['type'] == 'schedule_reminder' && m.data['kind'] == 'now') {
        bunyikan((m.data['message'] ?? 'Waktunya jadwal Anda').toString());
      }
    });

    // 2. Notif ditekan saat app di background.
    _subBuka ??= FirebaseMessaging.onMessageOpenedApp
        .listen((m) => _dariKetukan(m.data));

    // 3. App dibuka dari kondisi tertutup oleh notif.
    final tertunda = NotificationService.consumePendingMessage();
    if (tertunda != null) {
      _dariKetukan(tertunda);
    }

    // 4. Notif layar penuh / notif alarm lokal.
    AlarmNotifier.init(onTap: _dariKetukan);
    AlarmNotifier.dataPeluncur().then((d) {
      if (d != null) _dariKetukan(d);
    });
  }

  static void _dariKetukan(Map<String, dynamic> data) {
    if (data['type'] != 'schedule_reminder' || data['kind'] != 'now') return;
    bunyikan((data['message'] ?? 'Waktunya jadwal Anda').toString());
  }

  /// Menunggu navigator siap (penting saat app dibuka dari notif).
  static Future<BuildContext?> _tungguNavigator() async {
    for (var i = 0; i < 40; i++) {
      final c = navigatorKey.currentState?.overlay?.context;
      if (c != null) return c;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return null;
  }

  static Future<void> bunyikan(String pesan) async {
    if (aktif.value) return;
    aktif.value = true;
    // Hentikan suara notif bawaan, diganti suara alarm berulang.
    unawaited(AlarmNotifier.batalkanSemua());

    final context = await _tungguNavigator();
    if (context == null) {
      aktif.value = false;
      return;
    }

    final player = AudioPlayer();
    final tts = FlutterTts();
    Timer? getar;
    Timer? batas;
    OverlayEntry? entry;
    var berjalan = true;

    try {
      // ---------- Suara alarm berulang + getar ----------
      await player.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          usageType: AndroidUsageType.alarm,
          contentType: AndroidContentType.sonification,
          audioFocus: AndroidAudioFocus.none,
        ),
      ));
      await player.setReleaseMode(ReleaseMode.loop);
      unawaited(player.play(AssetSource('sounds/reminder_sound.mp3')));
      getar = Timer.periodic(const Duration(seconds: 1), (_) {
        HapticFeedback.vibrate();
        if (player.state == PlayerState.paused) unawaited(player.resume());
      });
      await player.setVolume(0.3); // dikecilkan supaya ucapan jelas

      // ---------- Ucapan: judul jadwal + cara mematikan ----------
      await tts.setLanguage('id-ID');
      await tts.setSpeechRate(0.5);
      await tts.setVolume(1.0);
      await tts.awaitSpeakCompletion(true);
      final ucapan =
          'Jadwal sedang berlangsung. $pesan. Ketuk layar dua kali untuk mematikan alarm.';
      unawaited(() async {
        // Jeda kecil supaya TTS halaman lain sempat berhenti.
        await Future<void>.delayed(const Duration(milliseconds: 600));
        while (berjalan) {
          await tts.speak(ucapan);
          if (!berjalan) break;
          await Future<void>.delayed(const Duration(milliseconds: 1500));
        }
      }());

      if (!context.mounted) return;

      // ---------- Tampilan layar alarm ----------
      final selesai = Completer<void>();
      final sisa = ValueNotifier<int>(60); // hitung mundur (detik)
      final mati = ValueNotifier<bool>(false); // true = layar penutup
      final petunjuk = ValueNotifier<bool>(false); // true = habis ketuk sekali

      void matikan() {
        if (mati.value) return;
        mati.value = true;
        berjalan = false;
        getar?.cancel();
        batas?.cancel();
        unawaited(player.stop());
        unawaited(() async {
          await tts.stop();
          await tts.speak('Alarm dimatikan.');
        }());
        // Beri waktu layar penutup terlihat dan terdengar.
        Future<void>.delayed(const Duration(milliseconds: 2000), () {
          if (!selesai.isCompleted) selesai.complete();
        });
      }

      entry = OverlayEntry(
        builder: (_) => Material(
          color: kDarkPurple,
          child: Semantics(
            button: true,
            label:
                'Alarm berbunyi. $pesan. Ketuk dua kali di mana saja untuk mematikan alarm.',
            excludeSemantics: true,
            onTap: matikan, // aktivasi dua kali ketuk dari TalkBack
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Ketuk sekali: beri feedback, JANGAN matikan alarm.
              onTap: () {
                HapticFeedback.heavyImpact();
                petunjuk.value = true;
                Future<void>.delayed(const Duration(seconds: 2), () {
                  petunjuk.value = false;
                });
              },
              onDoubleTap: matikan,
              child: SizedBox.expand(
                child: SafeArea(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: mati,
                    builder: (_, sudahMati, __) {
                      // Penutup: akhir interaksi yang jelas.
                      if (sudahMati) {
                        return const Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle,
                                  size: 120, color: Colors.white),
                              SizedBox(height: 24),
                              Text(
                                'Alarm dimatikan',
                                style: TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      return Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Status sistem
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 8),
                                decoration: BoxDecoration(
                                  color: AliceColors.primary,
                                  borderRadius: BorderRadius.circular(30),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.alarm,
                                        size: 22, color: AliceColors.pinkMid),
                                    SizedBox(width: 8),
                                    Text(
                                      'ALARM BERBUNYI',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              // Jam berjalan (diperbarui tiap detik)
                              ValueListenableBuilder<int>(
                                valueListenable: sisa,
                                builder: (_, __, ___) {
                                  final n = DateTime.now();
                                  final jam =
                                      '${n.hour.toString().padLeft(2, '0')}.${n.minute.toString().padLeft(2, '0')}';
                                  return Text(
                                    jam,
                                    style: const TextStyle(
                                      fontSize: 56,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Jadwal sedang berlangsung',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  color: kLightPurple,
                                ),
                              ),
                              const SizedBox(height: 16),
                              // Informasi utama (paling menonjol)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 28),
                                decoration: BoxDecoration(
                                  color: kBg,
                                  borderRadius: BorderRadius.circular(28),
                                ),
                                child: Text(
                                  pesan,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 34,
                                    fontWeight: FontWeight.bold,
                                    color: kTitleIndigo,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 32),
                              // Instruksi + feedback ketuk sekali
                              ValueListenableBuilder<bool>(
                                valueListenable: petunjuk,
                                builder: (_, tampil, __) => AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24, vertical: 18),
                                  decoration: BoxDecoration(
                                    color: tampil
                                        ? AliceColors.alertChat
                                        : kLightPurple,
                                    borderRadius: BorderRadius.circular(40),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.touch_app,
                                          size: 28, color: kDarkPurple),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(
                                          tampil
                                              ? 'Ketuk dua kali dengan cepat'
                                              : 'Ketuk dua kali untuk mematikan',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w700,
                                            color: kDarkPurple,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              // Informasi pendukung (paling kecil)
                              ValueListenableBuilder<int>(
                                valueListenable: sisa,
                                builder: (_, detik, __) => Text(
                                  'Berhenti otomatis dalam $detik detik',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    color: kLightPurple,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      navigatorKey.currentState!.overlay!.insert(entry);

      // Hitung mundur 60 detik, lalu berhenti sendiri.
      batas = Timer.periodic(const Duration(seconds: 1), (_) {
        sisa.value--;
        if (sisa.value <= 0) matikan();
      });
      await selesai.future;
    } finally {
      entry?.remove();
      getar?.cancel();
      berjalan = false;
      batas?.cancel();
      await tts.stop();
      await player.dispose();
      aktif.value = false;
    }
  }
}