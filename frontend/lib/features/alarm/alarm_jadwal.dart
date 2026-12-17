import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Pasang di MaterialApp(navigatorKey: navigatorKey)
final navigatorKey = GlobalKey<NavigatorState>();

class AlarmJadwal {
  static StreamSubscription<RemoteMessage>? _sub;
  static final aktif = ValueNotifier<bool>(false);

  /// Panggil sekali di main(), setelah Firebase.initializeApp()
  static void init() {
    _sub ??= FirebaseMessaging.onMessage.listen((m) {
      if (m.data['type'] == 'schedule_reminder' && m.data['kind'] == 'now') {
        bunyikan(m.data['message'] ?? 'Waktunya jadwal Anda');
      }
    });
  }

  static Future<void> bunyikan(String pesan) async {
    final context = navigatorKey.currentState?.overlay?.context;
    if (context == null || aktif.value) return;
    aktif.value = true;

    final player = AudioPlayer();
    Timer? getar;
    Timer? batas;
    try {
      // Pakai jalur alarm dan jangan mengalah ke audio lain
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
        // Kalau sempat terhenti, lanjutkan lagi
        if (player.state == PlayerState.paused) unawaited(player.resume());
      });

      if (!context.mounted) return;
      final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: Dialog.fullscreen(
            // Seluruh layar jadi tombol, supaya mudah untuk tunanetra
            child: Semantics(
              button: true,
              label: '$pesan Ketuk di mana saja untuk mematikan alarm.',
              excludeSemantics: true,
              onTap: () => Navigator.of(ctx).pop(),
              child: InkWell(
                onTap: () => Navigator.of(ctx).pop(),
                child: Center(
                  child: Text(
                    '$pesan\n\nKetuk untuk mematikan',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 30),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      // Berhenti sendiri setelah 1 menit
      batas = Timer(const Duration(minutes: 1), () {
        if (route.isActive) route.navigator?.removeRoute(route);
      });
      unawaited(navigatorKey.currentState!.push(route));
      await route.completed;
    } finally {
      getar?.cancel();
      batas?.cancel();
      await player.dispose();
      aktif.value = false;
    }
  }
}