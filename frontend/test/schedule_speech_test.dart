import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:alice_app/features/pendamping/jadwal/jadwal_data.dart';
import 'package:alice_app/features/tunanetra/schedule_speech.dart';

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

void main() {
  group('parseDayName', () {
    test('mengenali nama hari', () {
      expect(parseDayName('hari senin'), 'Senin');
      expect(parseDayName('kamis'), 'Kamis');
      expect(parseDayName('setiap hari minggu'), 'Minggu');
    });

    test('null kalau tidak ada nama hari', () {
      expect(parseDayName('senam pagi'), isNull);
      expect(parseDayName('tanggal 12'), isNull);
    });
  });

  group('parseSpokenDate', () {
    test('kata kunci relatif', () {
      final now = DateTime.now();
      expect(parseSpokenDate('hari ini'), _dateOnly(now));
      expect(parseSpokenDate('besok'), _dateOnly(now.add(const Duration(days: 1))));
      expect(parseSpokenDate('lusa'), _dateOnly(now.add(const Duration(days: 2))));
    });

    test('tanggal lengkap dengan tahun', () {
      expect(parseSpokenDate('tanggal 12 maret 2026'), DateTime(2026, 3, 12));
      expect(parseSpokenDate('25 des 2026'), isNull); // singkatan bulan tak dikenali
    });

    test('tanggal tanpa tahun menyesuaikan', () {
      final now = DateTime.now();
      var expected = DateTime(now.year, 3, 12);
      if (expected.isBefore(_dateOnly(now))) {
        expected = DateTime(now.year + 1, 3, 12);
      }
      expect(parseSpokenDate('tanggal 12 maret'), expected);
    });
  });

  group('parseClock', () {
    test('pola eksplisit', () {
      expect(parseClock('07:30'), const TimeOfDay(hour: 7, minute: 30));
      expect(parseClock('pukul 07.30'), const TimeOfDay(hour: 7, minute: 30));
      expect(parseClock('jam 23:05'), const TimeOfDay(hour: 23, minute: 5));
    });

    test('dengan sebutan waktu', () {
      expect(parseClock('jam 7 pagi'), const TimeOfDay(hour: 7, minute: 0));
      expect(parseClock('pukul 8 malam'), const TimeOfDay(hour: 20, minute: 0));
      expect(parseClock('jam 12 siang'), const TimeOfDay(hour: 12, minute: 0));
      expect(parseClock('tujuh pagi'), const TimeOfDay(hour: 7, minute: 0));
      expect(parseClock('dua belas malam'), const TimeOfDay(hour: 0, minute: 0));
      expect(parseClock('jam sembilan malam'), const TimeOfDay(hour: 21, minute: 0));
    });

    test('setengah', () {
      expect(parseClock('setengah delapan'), const TimeOfDay(hour: 7, minute: 30));
      expect(
        parseClock('setengah delapan malam'),
        const TimeOfDay(hour: 19, minute: 30),
      );
    });

    test('null kalau tidak ada pola jam', () {
      expect(parseClock('senam pagi'), isNull);
      expect(parseClock('tidak tahu'), isNull);
    });
  });

  group('parseRepeat', () {
    test('mengenali pengulangan', () {
      expect(parseRepeat('sekali saja'), RepeatType.once);
      expect(parseRepeat('tidak berulang'), RepeatType.once);
      expect(parseRepeat('setiap hari'), RepeatType.daily);
      expect(parseRepeat('harian'), RepeatType.daily);
      expect(parseRepeat('setiap minggu'), RepeatType.weekly);
      expect(parseRepeat('mingguan'), RepeatType.weekly);
    });

    test('null kalau tidak dikenali', () {
      expect(parseRepeat('senam'), isNull);
    });
  });
}
