import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

const _alarmChannelId = 'schedule_alarm';

/// Dipanggil Android saat pesan data-only tiba dan app tertutup/di background.
/// Harus top-level dan diberi pragma ini.
@pragma('vm:entry-point')
Future<void> alarmBackgroundHandler(RemoteMessage m) async {
  final d = m.data;
  if (d['type'] != 'schedule_reminder' || d['kind'] != 'now') return;
  await Firebase.initializeApp();
  await AlarmNotifier.init(mintaIzin: false);
  await AlarmNotifier.tampilkan(d);
}

class AlarmNotifier {
  static final _plugin = FlutterLocalNotificationsPlugin();

  /// [onTap] dipanggil saat notif ditekan atau layar penuh membuka app
  /// ketika proses app masih hidup.
  static Future<void> init({
    void Function(Map<String, dynamic> data)? onTap,
    bool mintaIzin = true,
  }) async {
    await _plugin.initialize(
        settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (r) {
        final data = _decode(r.payload);
        if (data != null) onTap?.call(data);
      },
    );

    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    await android?.createNotificationChannel(const AndroidNotificationChannel(
      _alarmChannelId,
      'Alarm Jadwal',
      description: 'Alarm saat jadwal sedang berlangsung',
      importance: Importance.max,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('reminder_sound'),
      audioAttributesUsage: AudioAttributesUsage.alarm,
      enableVibration: true,
    ));

    if (mintaIzin) {
      await android?.requestNotificationsPermission();
      await android?.requestFullScreenIntentPermission();
    }
  }

  static Future<void> tampilkan(Map<String, dynamic> d) async {
    final pesan = (d['message'] ?? 'Waktunya jadwal Anda').toString();
    final id = (d['schedule_id'] ?? 'alarm').toString().hashCode & 0x7fffffff;

    await _plugin.show(
      id: id,
      title: 'Jadwal Sedang Berlangsung',
      body: pesan,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _alarmChannelId,
          'Alarm Jadwal',
          channelDescription: 'Alarm saat jadwal sedang berlangsung',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          fullScreenIntent: true,
          ongoing: true,
          autoCancel: false,
          visibility: NotificationVisibility.public,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('reminder_sound'),
          audioAttributesUsage: AudioAttributesUsage.alarm,
        ),
      ),
      payload: jsonEncode(d),
    );
  }

  /// Data notif yang membuka app dari kondisi tertutup (atau null).
  static Future<Map<String, dynamic>?> dataPeluncur() async {
    final detail = await _plugin.getNotificationAppLaunchDetails();
    if (detail?.didNotificationLaunchApp != true) return null;
    return _decode(detail!.notificationResponse?.payload);
  }

  /// Menghentikan notif (dan suara bawaannya) setelah layar alarm tampil.
  static Future<void> batalkanSemua() => _plugin.cancelAll();

  static Map<String, dynamic>? _decode(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(payload) as Map);
    } catch (_) {
      return null;
    }
  }
}