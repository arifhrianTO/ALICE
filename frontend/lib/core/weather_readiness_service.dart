import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

/// Satu kondisi yang membuat peringatan cuaca belum bisa berjalan.
class ReadinessIssue {
  /// Penanda tetap, dipakai untuk mendeteksi perubahan status.
  final String id;

  /// Nama singkat untuk banner, contoh: "Izin lokasi".
  final String label;

  /// Kalimat yang dibacakan ALICE.
  final String message;

  const ReadinessIssue({
    required this.id,
    required this.label,
    required this.message,
  });
}

/// Memeriksa kesiapan peringatan cuaca di perangkat tunanetra.
///
/// Yang diperiksa hanya empat hal:
///   1. izin lokasi
///   2. GPS / layanan lokasi
///   3. notifikasi ALICE (izin aplikasi + channel)
///   4. internet
///
/// Penghemat baterai sengaja belum diperiksa. Mikrofon bukan bagian dari
/// kesiapan cuaca karena sudah ditangani alur izinnya sendiri.
class WeatherReadinessService {
  WeatherReadinessService._();

  static const _channel = MethodChannel('alice/device');

  static const _locationPermissionId = 'location_permission';
  static const _locationServiceId = 'location_service';
  static const _notificationId = 'notification';
  static const _internetId = 'internet';

  /// Memeriksa semua kondisi, urut dari yang paling penting.
  static Future<List<ReadinessIssue>> check() async {
    // Fitur ini untuk aplikasi mobile. Di web, izin dan notifikasi berbeda
    // dan pemeriksaan internet bisa terhalang CORS, jadi tidak dipaksakan.
    if (kIsWeb) return const [];

    final issues = <ReadinessIssue>[];

    final location = await _checkLocation();
    issues.addAll(location);

    final notification = await _checkNotification();
    if (notification != null) issues.add(notification);

    final internet = await _checkInternet();
    if (internet != null) issues.add(internet);

    return issues;
  }

  /// Kalimat tunggal untuk dibacakan. Null kalau semua siap.
  static String? messageFor(List<ReadinessIssue> issues) {
    if (issues.isEmpty) return null;
    if (issues.length == 1) return issues.first.message;

    final joined = joinLabels(issues.map((issue) => issue.label).toList());
    var message = '$joined belum aktif. Silakan aktifkan di pengaturan HP.';
    if (issues.any((issue) => issue.id == _locationPermissionId)) {
      // Kalau izin lokasi diblokir permanen, pengaturan aplikasi yang perlu
      // dibuka, bukan dialog izin biasa.
      final blocked = issues.firstWhere(
        (issue) => issue.id == _locationPermissionId,
      );
      if (blocked.message.contains('pengaturan aplikasi')) {
        message +=
            ' Izin lokasi harus diaktifkan lewat pengaturan aplikasi ALICE.';
      }
    }
    return message;
  }

  /// Menggabungkan nama kondisi: "A", "A dan B", "A, B, dan C".
  static String joinLabels(List<String> labels) {
    if (labels.isEmpty) return '';
    if (labels.length == 1) return labels.first;
    if (labels.length == 2) return '${labels[0]} dan ${labels[1]}';
    return '${labels.sublist(0, labels.length - 1).join(', ')}, dan ${labels.last}';
  }

  static Future<List<ReadinessIssue>> _checkLocation() async {
    final issues = <ReadinessIssue>[];

    LocationPermission permission;
    try {
      permission = await Geolocator.checkPermission();
    } catch (e) {
      debugPrint('[kesiapan] gagal membaca izin lokasi: $e');
      return issues;
    }

    if (permission == LocationPermission.deniedForever) {
      issues.add(
        const ReadinessIssue(
          id: _locationPermissionId,
          label: 'Lokasi',
          message:
              'Izin lokasi belum aktif. Silakan aktifkan lewat pengaturan '
              'aplikasi ALICE.',
        ),
      );
    } else if (permission == LocationPermission.denied) {
      issues.add(
        const ReadinessIssue(
          id: _locationPermissionId,
          label: 'Lokasi',
          message:
              'Izin lokasi belum aktif. Silakan aktifkan izin lokasi '
              'untuk ALICE di pengaturan HP.',
        ),
      );
    }

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        issues.add(
          const ReadinessIssue(
            id: _locationServiceId,
            label: 'GPS',
            message: 'GPS belum aktif. Silakan aktifkan GPS di pengaturan HP.',
          ),
        );
      }
    } catch (e) {
      debugPrint('[kesiapan] gagal membaca status GPS: $e');
    }

    return issues;
  }

  static Future<ReadinessIssue?> _checkNotification() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final state = await _channel.invokeMapMethod<String, dynamic>(
          'notificationState',
        );
        final enabled = state?['enabled'] == true;
        final channelActive = state?['channelActive'] == true;
        if (!enabled || !channelActive) {
          return const ReadinessIssue(
            id: _notificationId,
            label: 'Notifikasi ALICE',
            message:
                'Notifikasi ALICE belum aktif. Silakan aktifkan notifikasi '
                'ALICE di pengaturan HP.',
          );
        }
        return null;
      }

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final settings = await FirebaseMessaging.instance
            .getNotificationSettings();
        final status = settings.authorizationStatus;
        final allowed =
            status == AuthorizationStatus.authorized ||
            status == AuthorizationStatus.provisional;
        if (!allowed) {
          return const ReadinessIssue(
            id: _notificationId,
            label: 'Notifikasi ALICE',
            message:
                'Notifikasi ALICE belum aktif. Silakan aktifkan notifikasi '
                'ALICE di pengaturan HP.',
          );
        }
      }
    } catch (e) {
      // Jangan menakuti pengguna kalau status tidak bisa dibaca (misalnya
      // perangkat tanpa layanan Google). Fitur lain tetap berjalan.
      debugPrint('[kesiapan] gagal membaca status notifikasi: $e');
    }
    return null;
  }

  static Future<ReadinessIssue?> _checkInternet() async {
    try {
      // Permintaan kecil ke endpoint publik. Kalau ada respons, berarti
      // perangkat bisa menjangkau internet. Memakai http (bukan dart:io)
      // supaya file ini tetap bisa dikompilasi untuk web.
      await http
          .get(Uri.parse('https://www.google.com/generate_204'))
          .timeout(const Duration(seconds: 3));
      // Ada respons apa pun berarti perangkat bisa menjangkau internet.
      return null;
    } catch (e) {
      debugPrint('[kesiapan] internet tidak tersedia: $e');
    }
    return const ReadinessIssue(
      id: _internetId,
      label: 'Internet',
      message:
          'Internet belum aktif. Silakan aktifkan Wi-Fi atau data seluler.',
    );
  }
}
