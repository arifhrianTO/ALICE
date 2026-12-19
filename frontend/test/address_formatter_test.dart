import 'package:alice_app/core/address_formatter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';

void main() {
  Placemark placemark({
    String thoroughfare = '',
    String subThoroughfare = '',
    String street = '',
    String subLocality = '',
    String locality = '',
    String subAdministrativeArea = '',
    String administrativeArea = '',
    String postalCode = '',
  }) {
    return Placemark(
      name: '',
      street: street,
      isoCountryCode: '',
      country: '',
      administrativeArea: administrativeArea,
      subAdministrativeArea: subAdministrativeArea,
      locality: locality,
      subLocality: subLocality,
      thoroughfare: thoroughfare,
      subThoroughfare: subThoroughfare,
      postalCode: postalCode,
    );
  }

  test('formatAddress merangkai alamat lengkap yang penting saja', () {
    final marks = [
      placemark(
        thoroughfare: 'Jalan Ahmad Yani',
        subThoroughfare: '12',
        subLocality: 'Batu Selicin',
        locality: 'Batam',
        subAdministrativeArea: 'Lubuk Baja',
        administrativeArea: 'Kepulauan Riau',
        postalCode: '29411',
      ),
    ];

    final result = formatAddress(marks);
    expect(
      result,
      'Jalan Ahmad Yani No. 12, Batu Selicin, Batam, Lubuk Baja, '
      'Kepulauan Riau',
    );
    expect(result, isNot(contains('29411')));
  });

  test('formatAddress membuang kode pos', () {
    final marks = [
      placemark(
        thoroughfare: 'Jalan Imam Bonjol',
        locality: 'Batam',
        postalCode: '29432',
      ),
    ];

    expect(formatAddress(marks), 'Jalan Imam Bonjol, Batam');
  });

  test('formatAddress membuang Plus Code dan bagian kosong', () {
    final marks = [
      placemark(
        street: '2XV2+HX9, Batam Center, Batam City, Riau Islands, Indonesia',
        subLocality: 'Batam Center',
        locality: 'Batam',
        administrativeArea: 'Kepulauan Riau',
      ),
    ];

    final result = formatAddress(marks);
    expect(result, contains('Batam Center'));
    expect(result, contains('Batam'));
    expect(result, contains('Kepulauan Riau'));
    expect(result, isNot(contains('2XV2')));
    expect(result, isNot(contains('Indonesia')));
  });

  test('formatAddress menghilangkan duplikat kecamatan vs kota yang sama', () {
    final marks = [
      placemark(
        thoroughfare: 'Jalan Imam Bonjol',
        subLocality: 'Nagoya',
        locality: 'Batam',
        subAdministrativeArea: 'Batam',
        administrativeArea: 'Kepulauan Riau',
      ),
    ];

    final result = formatAddress(marks);
    expect(result, 'Jalan Imam Bonjol, Nagoya, Batam, Kepulauan Riau');
  });

  test('formatAddress mengembalikan null untuk data kosong', () {
    expect(formatAddress(const []), isNull);
  });

  test('formatAddress memakai street bila thoroughfare kosong', () {
    final marks = [
      placemark(
        street: 'Jalan Sudirman',
        locality: 'Batam',
        subAdministrativeArea: 'Lubuk Baja',
        administrativeArea: 'Kepulauan Riau',
      ),
    ];

    expect(
      formatAddress(marks),
      'Jalan Sudirman, Batam, Lubuk Baja, Kepulauan Riau',
    );
  });
}