import 'package:geocoding/geocoding.dart';

/// Plus Code Google, contoh "2XV2+HX9". Bukan nama jalan, jadi dibuang.
final RegExp _plusCode = RegExp(r'^[0-9A-Z]{4,8}\+[0-9A-Z]{2,}');

/// Kunci pembanding supaya "Kec. Sagulung" dan "Kecamatan Sagulung"
/// dianggap sama.
String _key(String v) => v
    .toLowerCase()
    .replaceFirst(RegExp(r'^(kecamatan|kec\.?)\s+'), '')
    .trim();

/// Menyusun alamat yang bisa dibaca dari bagian-bagian [Placemark]: jalan
/// (kalau ada), kelurahan, kecamatan, kota, dan provinsi. Bagian yang kosong,
/// ganda, Plus Code, dan kode pos dibuang supaya hasilnya singkat dan enak
/// dibacakan (kode pos hanya deretan angka yang tidak membantu pendengar).
///
/// Kolom `street` di Android sering berisi seluruh alamat (lengkap dengan
/// Plus Code dan negara), jadi hanya dipakai kalau berupa satu nama jalan
/// sederhana dan `thoroughfare` kosong.
String? formatAddress(List<Placemark> marks) {
  if (marks.isEmpty) return null;
  final m = marks.first;

  String clean(String? v) => v?.trim() ?? '';

  var road = clean(m.thoroughfare);
  final number = clean(m.subThoroughfare);
  if (road.isNotEmpty && number.isNotEmpty) road = '$road No. $number';

  if (road.isEmpty) {
    final street = clean(m.street);
    if (street.isNotEmpty && !street.contains(',')) road = street;
  }
  if (_plusCode.hasMatch(road)) road = '';

  final parts = <String>[];
  final seen = <String>{};
  for (final raw in [
    road,
    clean(m.subLocality),
    clean(m.locality),
    clean(m.subAdministrativeArea),
    clean(m.administrativeArea),
  ]) {
    if (raw.isEmpty || _plusCode.hasMatch(raw)) continue;
    if (seen.add(_key(raw))) parts.add(raw);
  }

  return parts.isEmpty ? null : parts.join(', ');
}