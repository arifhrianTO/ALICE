import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

import 'address_formatter.dart';
import 'monitoring_service.dart';

/// Mengirim lokasi, alamat, baterai, dan suhu perangkat tunanetra ke server
/// secara berkala, supaya pendamping bisa memantaunya di Beranda.
///
/// Pemakaian (di aplikasi tunanetra, setelah login):
///   DeviceReporter.start();
/// dan saat logout / halaman ditutup:
///   DeviceReporter.stop();
///
/// Baterai & suhu dikirim lebih dulu tanpa menunggu GPS/geocoding, supaya
/// data penting tetap cepat sampai walaupun lokasi lambat atau izin belum
/// diberikan. Lokasi dikirim terpisah; alamat menyusul setelah geocoding.
class DeviceReporter {
  /// Heartbeat baterai/suhu dan lokasi. Cukup cepat untuk pemantauan,
  /// tapi tidak terlalu boros baterai.
  static const _interval = Duration(seconds: 10);

  /// Alamat dicari ulang hanya kalau perangkat sudah berpindah sejauh ini.
  static const _regeocodeMeters = 50.0;

  static const _locationTimeout = Duration(seconds: 5);
  static const _geocodeTimeout = Duration(seconds: 5);

  /// Saluran ke kode Android (MainActivity.kt) untuk membaca suhu baterai.
  static const _channel = MethodChannel('alice/device');

  static Timer? _timer;
  static bool _sendingBasic = false;
  static bool _sendingLocation = false;

  /// Izin sudah pernah diminta pada sesi ini.
  static bool _askedPermission = false;

  /// True selama dialog izin lokasi sistem sedang terbuka. Dipakai
  /// WeatherReadinessService supaya tidak mengira izin ditolak saat pengguna
  /// masih menjawab dialog.
  static bool _requestingPermission = false;

  static bool get isRequestingLocationPermission => _requestingPermission;

  /// Titik dan alamat terakhir yang berhasil dicari.
  static Position? _addressPoint;
  static String? _addressText;

  /// geocoding 5.x: semua fungsi ada di kelas Geocoding. Bahasa hasil
  /// mengikuti bahasa perangkat.
  static final Geocoding _geocoding = Geocoding();

  /// Mulai mengirim: sekali sekarang, lalu tiap [_interval].
  static void start() {
    if (_timer != null) return;
    debugPrint('DeviceReporter: mulai');
    _tick();
    _timer = Timer.periodic(_interval, (_) => _tick());
  }

  /// Kirim sekarang juga (dipakai saat aplikasi kembali ke depan).
  static void triggerNow() {
    if (_timer == null) return;
    _tick();
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
    _addressPoint = null;
    _addressText = null;
  }

  static void _tick() {
    unawaited(_sendBasic());
    unawaited(_sendLocation());
  }

  /// Kirim baterai & suhu tanpa menunggu lokasi. Keduanya dibaca paralel.
  static Future<void> _sendBasic() async {
    if (_sendingBasic) return;
    _sendingBasic = true;

    try {
      final batteryFuture = _battery();
      final temperatureFuture = _temperature();
      final battery = await batteryFuture;
      final temperature = await temperatureFuture;

      if (battery == null && temperature == null) {
        debugPrint('DeviceReporter: baterai & suhu tidak tersedia');
        return;
      }

      await MonitoringService.updateMyStatus(
        batteryLevel: battery,
        temperature: temperature,
      );
      debugPrint('DeviceReporter: baterai=$battery suhu=$temperature terkirim');
    } catch (e) {
      // Dicoba lagi pada giliran berikutnya.
      debugPrint('Gagal mengirim baterai/suhu ($e)');
    } finally {
      _sendingBasic = false;
    }
  }

  /// Kirim lokasi terpisah dari baterai/suhu. Koordinat dikirim lebih dulu;
  /// alamat hasil geocoding menyusul kalau berhasil didapat.
  static Future<void> _sendLocation() async {
    if (_sendingLocation) return;
    _sendingLocation = true;

    try {
      final position = await _position();
      if (position == null) return;

      final cachedAddress = _cachedAddressFor(position);
      await MonitoringService.updateMyStatus(
        latitude: position.latitude,
        longitude: position.longitude,
        address: cachedAddress,
      );
      debugPrint(
        'DeviceReporter: lokasi=${position.latitude},${position.longitude} '
        'terkirim',
      );

      if (cachedAddress == null) {
        final text = await _geocode(position);
        if (text != null && _timer != null) {
          await MonitoringService.updateMyStatus(address: text);
          debugPrint('DeviceReporter: alamat terkirim');
        }
      }
    } catch (e) {
      // Dicoba lagi pada giliran berikutnya.
      debugPrint('Gagal mengirim lokasi ($e)');
    } finally {
      _sendingLocation = false;
    }
  }

  /// Lokasi saat ini, atau null kalau layanan mati / izin belum diberikan.
  static Future<Position?> _position() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        debugPrint('DeviceReporter: layanan lokasi perangkat mati');
        return null;
      }

      var permission = await Geolocator.checkPermission();

      // Minta izin satu kali. Kalau sedang ada permintaan izin lain
      // (misalnya dari asisten suara), Geolocator melempar error dan
      // pengiriman lokasi dicoba lagi pada giliran berikutnya.
      if (permission == LocationPermission.denied && !_askedPermission) {
        _askedPermission = true;
        _requestingPermission = true;
        try {
          permission = await Geolocator.requestPermission();
        } finally {
          _requestingPermission = false;
        }
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        debugPrint('DeviceReporter: izin lokasi belum diberikan ($permission)');
        return null;
      }

      try {
        return await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: _locationTimeout,
          ),
        );
      } catch (e) {
        // Kalau GPS belum dapat fix dalam batas waktu, pakai posisi terakhir
        // yang diketahui supaya pemantauan tetap punya titik.
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) {
          debugPrint('DeviceReporter: pakai lokasi terakhir ($e)');
          return last;
        }
        rethrow;
      }
    } catch (e) {
      debugPrint('DeviceReporter: gagal membaca lokasi ($e)');
      return null;
    }
  }

  static String? _cachedAddressFor(Position p) {
    final last = _addressPoint;
    if (last == null || _addressText == null) return null;
    final distance = Geolocator.distanceBetween(
      last.latitude,
      last.longitude,
      p.latitude,
      p.longitude,
    );
    return distance < _regeocodeMeters ? _addressText : null;
  }

  /// Alamat teks untuk [p]. Null kalau alamat tidak bisa dicari; server lalu
  /// menyimpan alamat kosong dan Beranda menampilkan koordinatnya.
  static Future<String?> _geocode(Position p) async {
    try {
      final marks = await _geocoding
          .placemarkFromCoordinates(p.latitude, p.longitude)
          .timeout(_geocodeTimeout);
      final text = formatAddress(marks);
      if (text != null) {
        _addressPoint = p;
        _addressText = text;
        return text;
      }
    } catch (e) {
      debugPrint('DeviceReporter: gagal mencari alamat ($e)');
    }

    // Sudah berpindah dan alamat baru belum didapat: jangan kirim alamat
    // lama yang sudah tidak cocok dengan lokasi sekarang.
    _addressPoint = null;
    _addressText = null;
    return null;
  }

  /// Level baterai 0..100, atau null kalau tidak bisa dibaca
  /// (misalnya di desktop).
  static Future<int?> _battery() async {
    try {
      return await Battery().batteryLevel;
    } catch (e) {
      debugPrint('DeviceReporter: gagal membaca baterai ($e)');
      return null;
    }
  }

  /// Suhu perangkat dalam derajat Celsius: suhu baterai HP, satu-satunya
  /// suhu yang tersedia di hampir semua HP Android. Null kalau tidak bisa
  /// dibaca (misalnya bukan Android).
  static Future<double?> _temperature() async {
    try {
      return await _channel.invokeMethod<double>('batteryTemperature');
    } catch (e) {
      debugPrint('DeviceReporter: gagal membaca suhu ($e)');
      return null;
    }
  }
}
