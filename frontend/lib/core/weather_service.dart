import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

/// Mengambil suhu udara di sebuah lokasi dari Open-Meteo
/// (gratis, tanpa API key). Dipakai di aplikasi TUNANETRA, sebelum
/// memanggil `MonitoringService.updateMyStatus(...)`.
///
/// Hasilnya di-cache supaya tidak memanggil API di setiap pengiriman:
/// dipakai ulang selama masih baru (< 10 menit) dan lokasinya belum
/// berpindah jauh (< 3 km).
class WeatherService {
  static const _timeout = Duration(seconds: 6);
  static const _cacheTtl = Duration(minutes: 10);
  static const _cacheRadiusKm = 3.0;

  static double? _cachedTemp;
  static double? _cachedLat;
  static double? _cachedLon;
  static DateTime? _cachedAt;

  /// Suhu udara (derajat Celsius) di [latitude],[longitude].
  /// Null kalau gagal (offline, API bermasalah, dsb). Tidak pernah melempar
  /// error, jadi aman dipanggil tanpa try/catch.
  static Future<double?> fetchTemperature(
    double latitude,
    double longitude,
  ) async {
    if (_isCacheValid(latitude, longitude)) return _cachedTemp;

    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': latitude.toStringAsFixed(4),
        'longitude': longitude.toStringAsFixed(4),
        'current': 'temperature_2m',
      });

      final res = await http.get(uri).timeout(_timeout);
      if (res.statusCode != 200) return _staleOrNull();

      final body = jsonDecode(res.body);
      final t = (body is Map ? body['current'] : null);
      final raw = (t is Map ? t['temperature_2m'] : null);
      final temp = raw is num ? raw.toDouble() : double.tryParse('$raw');
      if (temp == null) return _staleOrNull();

      _cachedTemp = temp;
      _cachedLat = latitude;
      _cachedLon = longitude;
      _cachedAt = DateTime.now();
      return temp;
    } catch (_) {
      return _staleOrNull();
    }
  }

  /// Kalau request gagal, pakai nilai cache lama (kalau ada) daripada kosong.
  static double? _staleOrNull() => _cachedTemp;

  static bool _isCacheValid(double lat, double lon) {
    if (_cachedTemp == null ||
        _cachedLat == null ||
        _cachedLon == null ||
        _cachedAt == null) {
      return false;
    }
    if (DateTime.now().difference(_cachedAt!) > _cacheTtl) return false;
    return _distanceKm(_cachedLat!, _cachedLon!, lat, lon) < _cacheRadiusKm;
  }

  /// Jarak kira-kira dua titik (rumus haversine), dalam km.
  static double _distanceKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const r = 6371.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLon = rad(lon2 - lon1);
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(lat1)) *
            math.cos(rad(lat2)) *
            math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.asin(math.sqrt(a));
  }
}