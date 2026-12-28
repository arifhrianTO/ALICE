import 'dart:convert';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/address_formatter.dart';
import '../../core/api_config.dart';

class AssistantReply {
  final String answer;
  final String intent;

  const AssistantReply({required this.answer, required this.intent});
}

class AssistantService {
  static const Duration _locationCacheDuration = Duration(minutes: 2);

  /// Pertanyaan cuaca dan lokasi membutuhkan lokasi perangkat sekaligus
  /// jaringan internet. Kalau salah satunya bermasalah, jangan menebak mana
  /// yang mati: minta pengguna memastikan keduanya aktif.
  static const _locationAndNetworkPrerequisite =
      'Pastikan lokasi dan jaringan internet aktif, lalu coba lagi.';

  static const _networkPrerequisite =
      'Pastikan jaringan internet aktif, lalu coba lagi.';

  static String _locationDependentFailure(String question) {
    final subject = _isWeatherQuestion(question)
        ? 'Cuaca tidak bisa dicek.'
        : 'Lokasi tidak bisa dibaca.';
    return '$subject $_locationAndNetworkPrerequisite';
  }

  static String _networkFailure() =>
      'Informasi tidak bisa diambil. $_networkPrerequisite';

  static final geo.Geocoding _geocoder = geo.Geocoding();

  static Position? _cachedPosition;
  static String? _cachedLocationName;
  static DateTime? _cachedAt;

  static Future<AssistantReply> ask(String question) async {
    double? latitude;
    double? longitude;
    String? locationName;
    final isSummary = _isSummaryQuestion(question);
    final needsLocation = _needsLocation(question);
    if (needsLocation) {
      try {
        final resolved = await _resolveLocation();
        latitude = resolved.position.latitude;
        longitude = resolved.position.longitude;
        locationName = resolved.name;
      } catch (e) {
        debugPrint('Lokasi tidak tersedia: $e');
        if (!isSummary) {
          // Cuaca/lokasi butuh lokasi dan internet sekaligus. Jangan membuat
          // pengguna menebak mana yang belum aktif.
          return AssistantReply(
            answer: _locationDependentFailure(question),
            intent: 'location_unavailable',
          );
        }
      }
    }

    int? batteryLevel;
    if (_isBatteryQuestion(question)) {
      try {
        batteryLevel = await Battery().batteryLevel;
      } catch (_) {
        // Backend explains when battery data is unavailable.
      }
    }

    final now = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('session_token') ?? '';
    http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/assistant/ask'),
            headers: {
              'Content-Type': 'application/json',
              // Endpoint ALICE butuh login: token dipakai server untuk
              // mengetahui jadwal milik siapa yang harus dibacakan.
              if (token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'question': question,
              'latitude': ?latitude,
              'longitude': ?longitude,
              'locationName': ?locationName,
              'timezoneOffsetMinutes': now.timeZoneOffset.inMinutes,
              'batteryLevel': ?batteryLevel,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      debugPrint('Permintaan ke ALICE gagal: $e');
      return AssistantReply(
        answer: (needsLocation && !isSummary)
            ? _locationDependentFailure(question)
            : _networkFailure(),
        intent: 'offline',
      );
    }

    Map<String, dynamic> body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('Balasan ALICE tidak valid: $e');
      return AssistantReply(
        answer: (needsLocation && !isSummary)
            ? _locationDependentFailure(question)
            : _networkFailure(),
        intent: 'offline',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        body['message'] as String? ?? 'Pertanyaan gagal diproses.',
      );
    }
    final data = body['data'] as Map<String, dynamic>;
    return AssistantReply(
      answer: data['answer'] as String? ?? 'Maaf, saya belum memiliki jawaban.',
      intent: data['intent'] as String? ?? 'unknown',
    );
  }

  static bool _needsLocation(String question) =>
      _isWeatherQuestion(question) ||
      _isLocationQuestion(question) ||
      _isSummaryQuestion(question);

  static bool _isSummaryQuestion(String question) {
    final normalized = question.toLowerCase();
    return [
      'ringkasan',
      'rangkuman',
      'semua informasi',
      'info lengkap',
    ].any(normalized.contains);
  }

  static bool _isWeatherQuestion(String question) {
    final normalized = question.toLowerCase();
    return [
      'cuaca',
      'hujan',
      'suhu',
      'prakiraan',
      'cerah',
      'berawan',
    ].any(normalized.contains);
  }

  static bool _isLocationQuestion(String question) {
    final normalized = question.toLowerCase();
    return [
      'dimana',
      'di mana',
      'lokasi saya',
      'posisi saya',
    ].any(normalized.contains);
  }

  static bool _isBatteryQuestion(String question) {
    if (_isSummaryQuestion(question)) return true;
    final normalized = question.toLowerCase();
    return [
      'baterai',
      'batre',
      'daya',
      'baterai habis',
      'baterai lemah',
    ].any(normalized.contains);
  }

  static Future<({Position position, String? name})> _resolveLocation() async {
    final now = DateTime.now();
    if (_cachedPosition != null &&
        _cachedAt != null &&
        now.difference(_cachedAt!) < _locationCacheDuration) {
      return (position: _cachedPosition!, name: _cachedLocationName);
    }

    final position = await _getPosition();
    String? name;
    try {
      final placemarks = await _geocoder.placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      if (placemarks.isNotEmpty) name = formatAddress(placemarks);
    } catch (_) {
      // Nama tempat hanya pelengkap; koordinat tetap dikirim ke backend.
    }

    _cachedPosition = position;
    _cachedLocationName = name;
    _cachedAt = DateTime.now();
    return (position: position, name: name);
  }

  static Future<Position> _getPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Layanan lokasi tidak aktif.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('Izin lokasi tidak diberikan.');
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
    ).timeout(const Duration(seconds: 8));
  }
}
