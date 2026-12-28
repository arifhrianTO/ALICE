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

  group('clockSpeech', () {
    test('titik dua jadi titik', () {
      expect(clockSpeech('07:30'), '07.30');
      expect(clockSpeech('08:00'), '08.00');
    });
  });

  group('rosterSpeech', () {
    test('belum ada jadwal', () {
      expect(rosterSpeech(const []), 'Anda belum memiliki jadwal.');
    });

    test('satu jadwal disebut khusus', () {
      expect(
        rosterSpeech(const ['Senam pagi pukul 07.00']),
        'Jadwal Anda hanya satu: Senam pagi pukul 07.00.',
      );
    });

    test('banyak jadwal digabung', () {
      expect(
        rosterSpeech(const [
          'Senam pagi pukul 07.00',
          'Minum obat pukul 08.30',
        ]),
        'Jadwal Anda: Senam pagi pukul 07.00, Minum obat pukul 08.30.',
      );
    });
  });

  group('matchScheduleName', () {
    const titles = ['Senam Pagi', 'Minum Obat', 'Senam Sore'];

    test('cocok persis', () {
      final r = matchScheduleName(titles, 'minum obat');
      expect(r.kind, ScheduleNameMatch.unique);
      expect(r.index, 1);
    });

    test('cocok sebagian', () {
      final r = matchScheduleName(titles, 'senam pagi');
      expect(r.kind, ScheduleNameMatch.unique);
      expect(r.index, 0);
    });

    test('cocok semua kata', () {
      final r = matchScheduleName(titles, 'senam');
      expect(r.kind, ScheduleNameMatch.ambiguous);
      expect(r.index, -1);
    });

    test('tidak ada yang cocok', () {
      final r = matchScheduleName(titles, 'les');
      expect(r.kind, ScheduleNameMatch.none);
    });
  });

  group('extractScheduleNameAfterCommand', () {
    test('mengambil nama setelah perintah', () {
      expect(
        extractScheduleNameAfterCommand(
          'ubah jadwal senam pagi',
          const ['ubah jadwal', 'hapus jadwal'],
        ),
        'senam pagi',
      );
      expect(
        extractScheduleNameAfterCommand(
          'tolong hapus jadwal minum obat',
          const ['ubah jadwal', 'hapus jadwal'],
        ),
        'minum obat',
      );
    });

    test('kosong kalau tidak ada perintah', () {
      expect(
        extractScheduleNameAfterCommand(
          'apa saja jadwal saya',
          const ['ubah jadwal', 'hapus jadwal'],
        ),
        isEmpty,
      );
    });
  });

  group('formatScheduleDateText', () {
    test('mengubah format ISO menjadi teks Indonesia', () {
      expect(formatScheduleDateText('2026-12-12'), '12 Desember 2026');
      expect(formatScheduleDateText('2026-01-05'), '5 Januari 2026');
      expect(
        formatScheduleDateText('2026-08-17T00:00:00Z'),
        '17 Agustus 2026',
      );
    });

    test('mengembalikan string asli jika tidak dikenali atau kosong', () {
      expect(formatScheduleDateText(''), '');
      expect(formatScheduleDateText('   '), '');
      expect(formatScheduleDateText('12 Desember 2026'), '12 Desember 2026');
    });
  });
}
