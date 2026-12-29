import 'package:material_ui/material_ui.dart';

import '../pendamping/jadwal/jadwal_data.dart';

// =====================================================================
//  PARSING UCAPAN UNTUK ALUR "BUAT JADWAL"
// =====================================================================
//
// Semua fungsi murni (tanpa I/O, tanpa state) supaya mudah diuji lewat
// `flutter test`. Mengurai ucapan bahasa Indonesia menjadi nilai jadwal:
// nama hari, tanggal acuan, jam, dan pengulangan.

const Map<String, int> _months = {
  'januari': 1, 'februari': 2, 'maret': 3, 'april': 4, 'mei': 5, 'juni': 6,
  'juli': 7, 'agustus': 8, 'september': 9, 'oktober': 10, 'november': 11, 'desember': 12,
};

const List<String> _monthFullNames = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

/// Mengubah tanggal ISO (mis. "2026-12-12") menjadi teks Indonesia
/// seperti "12 Desember 2026". Mengembalikan string asli jika formatnya
/// tidak dikenali, atau string kosong jika [raw] kosong.
String formatScheduleDateText(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';

  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(trimmed);
  if (match != null) {
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year != null && month != null && day != null && month >= 1 && month <= 12) {
      return '$day ${_monthFullNames[month - 1]} $year';
    }
  }

  final parsed = DateTime.tryParse(trimmed);
  if (parsed != null) {
    return '${parsed.day} ${_monthFullNames[parsed.month - 1]} ${parsed.year}';
  }

  return trimmed;
}

const Map<String, int> _numberWords = {
  'satu': 1, 'dua': 2, 'tiga': 3, 'empat': 4, 'lima': 5, 'enam': 6,
  'tujuh': 7, 'delapan': 8, 'sembilan': 9, 'sepuluh': 10, 'sebelas': 11, 'dua belas': 12,
};

String _normalize(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Mengambil nama hari dari ucapan ("senin", "hari senin", ...).
/// Mengembalikan "Senin".."Minggu", atau null kalau tidak ada.
String? parseDayName(String text) {
  final t = _normalize(text);
  for (final d in dayFull) {
    if (t.contains(d.toLowerCase())) return d;
  }
  return null;
}

/// Tanggal acuan dari ucapan:
///   - "hari ini", "besok", "lusa"
///   - "tanggal 12", "tanggal 12 maret 2026", "12 maret"
///
/// Kalau tanggal tanpa tahun sudah lewat, dianggap tahun berikutnya.
/// Null kalau tidak dikenali.
DateTime? parseSpokenDate(String text) {
  final t = _normalize(text);
  final now = DateTime.now();

  if (t.contains('lusa')) return dateOnly(now.add(const Duration(days: 2)));
  if (t.contains('besok') || t.contains('esok')) {
    return dateOnly(now.add(const Duration(days: 1)));
  }
  if (t.contains('hari ini') || t.contains('sekarang')) return dateOnly(now);

  final m = RegExp(r'(?:tanggal\s+)?(\d{1,2})\s+([a-z]+)(?:\s+(\d{4}))?')
      .firstMatch(t);
  if (m == null) return null;

  final day = int.tryParse(m.group(1)!);
  final month = _months[m.group(2) ?? ''];
  if (day == null || month == null) return null;

  final year = m.group(3) != null ? int.tryParse(m.group(3)!) : null;
  var date = DateTime(year ?? now.year, month, day);

  // Tanpa tahun dan sudah lewat: yang dimaksud pasti tahun depan.
  if (year == null && dateOnly(date).isBefore(dateOnly(now))) {
    date = DateTime(now.year + 1, month, day);
  }
  return dateOnly(date);
}

/// Mengurai jam dari ucapan. Mengembalikan TimeOfDay, atau null kalau
/// tidak ditemukan pola jam.
///
/// Contoh yang dikenali:
///   - "jam 7 pagi", "pukul 8 malam"
///   - "07:30", "07.30", "pukul 7.30"
///   - "setengah delapan" (07:30), "setengah delapan malam" (19:30)
///   - "tujuh pagi", "dua belas siang"
TimeOfDay? parseClock(String text) {
  final t = _normalize(text);
  final period = _periodOf(t);

  // Kata periode dibuang dulu supaya tidak ikut tertangkap sebagai bagian
  // dari kata jam (mis. "jam sembilan malam" -> "jam sembilan").
  final stripped = t
      .replaceAll(RegExp(r'\b(pagi|siang|sore|malam)\b'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // Pola eksplisit "07:30" / "07.30" (titik & titik dua dinormalisasi
  // menjadi spasi, jadi keduanya terbaca "07 30").
  final explicit = RegExp(r'(\d{1,2})[.: ](\d{2})').firstMatch(stripped);
  if (explicit != null) {
    final h = int.tryParse(explicit.group(1)!) ?? -1;
    final m = int.tryParse(explicit.group(2)!) ?? -1;
    if (h >= 0 && h <= 23 && m >= 0 && m <= 59) {
      return TimeOfDay(hour: h, minute: m);
    }
    return null;
  }

  // "setengah delapan" = setengah sebelum delapan, yaitu 07:30
  // (dan "setengah delapan malam" = 19:30).
  final half =
      RegExp(r'setengah\s+(?:jam\s+)?(\w+(?:\s+\w+)?)').firstMatch(stripped);
  if (half != null) {
    final h = _hourWord(half.group(1)!);
    if (h != null) {
      final base = h == 0 ? 23 : h - 1;
      return TimeOfDay(hour: _applyPeriod(base, period), minute: 30);
    }
  }

  // "jam 7 pagi", "pukul 8 malam", "jam sembilan".
  final jam = RegExp(r'(?:jam|pukul)\s+(\d{1,2}|\w+(?:\s+\w+)?)')
      .firstMatch(stripped);
  if (jam != null) {
    final h = _hourWord(jam.group(1)!);
    if (h != null) return TimeOfDay(hour: _applyPeriod(h, period), minute: 0);
  }

  // "tujuh pagi", "dua belas malam" (tanpa kata jam/pukul).
  final bare = RegExp(r'^(\d{1,2}|\w+(?:\s+\w+)?)$').firstMatch(stripped);
  if (bare != null) {
    final h = _hourWord(bare.group(1)!);
    if (h != null) return TimeOfDay(hour: _applyPeriod(h, period), minute: 0);
  }

  return null;
}

String _periodOf(String t) {
  if (t.contains('pagi')) return 'pagi';
  if (t.contains('malam')) return 'malam';
  if (t.contains('sore')) return 'sore';
  if (t.contains('siang')) return 'siang';
  return 'none';
}

int _applyPeriod(int h, String period) {
  switch (period) {
    case 'pagi':
      return h == 12 ? 0 : h;
    case 'siang':
      return h; // 12 siang = 12:00
    case 'sore':
    case 'malam':
      if (h == 12) return 0; // 12 malam = 00:00
      return h < 12 ? h + 12 : h;
    default:
      return h;
  }
}

int? _hourWord(String word) {
  final w = _normalize(word);
  final n = int.tryParse(w);
  if (n != null && n >= 1 && n <= 24) return n;
  return _numberWords[w];
}

/// Mengurai pengulangan dari ucapan.
///   - "sekali saja", "tidak berulang"   -> RepeatType.once
///   - "setiap hari", "harian"           -> RepeatType.daily
///   - "setiap minggu", "mingguan"       -> RepeatType.weekly
///
/// Null kalau tidak dikenali.
RepeatType? parseRepeat(String text) {
  final t = _normalize(text);
  if (t.contains('setiap hari') || t.contains('harian') || t.contains('tiap hari')) {
    return RepeatType.daily;
  }
  if (t.contains('setiap minggu') || t.contains('mingguan') || t.contains('tiap minggu')) {
    return RepeatType.weekly;
  }
  if (t.contains('sekali') || t.contains('tidak berulang') || t.contains('tidak diulang')) {
    return RepeatType.once;
  }
  return null;
}

/// Jam untuk dibacakan: "07:30" menjadi "07.30" agar terdengar alami.
String clockSpeech(String time) => time.replaceAll(':', '.');

/// Kalimat yang membacakan daftar jadwal di awal alur ubah/hapus.
///
/// [entries] sudah berbentuk "Nama jadwal pukul 07.00" (satu per jadwal).
String rosterSpeech(List<String> entries) {
  if (entries.isEmpty) return 'Anda belum memiliki jadwal.';
  if (entries.length == 1) return 'Jadwal Anda hanya satu: ${entries.first}.';
  return 'Jadwal Anda: ${entries.join(', ')}.';
}

/// Hasil pencarian jadwal berdasarkan nama yang diucapkan.
enum ScheduleNameMatch { none, unique, ambiguous }

/// Mencari judul jadwal yang paling cocok dengan [query].
///
/// Urutan pencocokan (sama seperti asisten di backend):
///   1. persis (setelah dinormalisasi)
///   2. sebagian, salah satu mengandung yang lain
///   3. semua kata [query] ada di judul
///
/// Kalau lebih dari satu cocok di suatu tingkat, hasilnya [ambiguous] —
/// jangan menebak, minta pengguna menyebut lebih lengkap.
({ScheduleNameMatch kind, int index}) matchScheduleName(
  List<String> titles,
  String query,
) {
  final n = _normalize(query);
  if (n.isEmpty) return (kind: ScheduleNameMatch.none, index: -1);

  List<int> hits = [];
  for (var i = 0; i < titles.length; i++) {
    if (_normalize(titles[i]) == n) hits.add(i);
  }
  if (hits.length == 1) {
    return (kind: ScheduleNameMatch.unique, index: hits.first);
  }
  if (hits.isNotEmpty) {
    return (kind: ScheduleNameMatch.ambiguous, index: -1);
  }

  hits = [];
  for (var i = 0; i < titles.length; i++) {
    final title = _normalize(titles[i]);
    if (title.isNotEmpty && (title.contains(n) || n.contains(title))) {
      hits.add(i);
    }
  }
  if (hits.length == 1) {
    return (kind: ScheduleNameMatch.unique, index: hits.first);
  }
  if (hits.isNotEmpty) {
    return (kind: ScheduleNameMatch.ambiguous, index: -1);
  }

  final words = n.split(' ').where((w) => w.isNotEmpty).toList();
  hits = [];
  for (var i = 0; i < titles.length; i++) {
    final title = _normalize(titles[i]);
    if (title.isNotEmpty && words.every(title.contains)) hits.add(i);
  }
  if (hits.length == 1) {
    return (kind: ScheduleNameMatch.unique, index: hits.first);
  }
  if (hits.isNotEmpty) {
    return (kind: ScheduleNameMatch.ambiguous, index: -1);
  }

  return (kind: ScheduleNameMatch.none, index: -1);
}

/// Mengambil sisa nama jadwal setelah kata perintah, misalnya
/// "ubah jadwal senam pagi" -> "senam pagi".
/// Mengembalikan string kosong kalau tidak ada perintah di ucapan.
String extractScheduleNameAfterCommand(String text, List<String> commands) {
  final t = _normalize(text);
  for (final command in commands) {
    final c = _normalize(command);
    final at = t.indexOf(c);
    if (at >= 0) return t.substring(at + c.length).trim();
  }
  return '';
}
