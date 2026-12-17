import 'package:alice_app/core/weather_readiness_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const internet = ReadinessIssue(
    id: 'internet',
    label: 'Internet',
    message: 'Internet belum aktif. Silakan aktifkan Wi-Fi atau data seluler.',
  );
  const location = ReadinessIssue(
    id: 'location_permission',
    label: 'Lokasi',
    message:
        'Izin lokasi belum aktif. Silakan aktifkan izin lokasi '
        'untuk ALICE di pengaturan HP.',
  );
  const gps = ReadinessIssue(
    id: 'location_service',
    label: 'GPS',
    message: 'GPS belum aktif. Silakan aktifkan GPS di pengaturan HP.',
  );

  group('messageFor', () {
    test('memakai kalimat spesifik untuk satu kondisi', () {
      expect(
        WeatherReadinessService.messageFor(const [gps]),
        'GPS belum aktif. Silakan aktifkan GPS di pengaturan HP.',
      );
    });

    test('menggabungkan beberapa kondisi yang belum aktif', () {
      expect(
        WeatherReadinessService.messageFor(const [location, internet]),
        'Lokasi dan Internet belum aktif. '
        'Silakan aktifkan di pengaturan HP.',
      );
    });

    test('mengembalikan null kalau semua aktif', () {
      expect(WeatherReadinessService.messageFor(const []), isNull);
    });
  });

  group('joinLabels', () {
    test('menggabungkan dua label dengan kata dan', () {
      expect(WeatherReadinessService.joinLabels(const ['A', 'B']), 'A dan B');
    });

    test('menggabungkan tiga label dengan koma dan kata dan', () {
      expect(
        WeatherReadinessService.joinLabels(const ['A', 'B', 'C']),
        'A, B, dan C',
      );
    });
  });
}
