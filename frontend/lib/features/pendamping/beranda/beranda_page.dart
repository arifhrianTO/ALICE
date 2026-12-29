import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/colors.dart';
import '../../../core/monitoring_service.dart';
import '../../../core/weather_service.dart';
import '../jadwal/jadwal_data.dart';
import 'tunanetra_location.dart';
import 'widgets/beranda_empty_state.dart';
import 'widgets/beranda_info_cards.dart';
import 'widgets/beranda_map_card.dart';
import 'widgets/profile_dropdown.dart';

// =====================================================================
//  HALAMAN BERANDA
// =====================================================================
//
// Daftar tunanetra, pilihan tunanetra, dan jadwal mendatang diambil dari
// `scheduleStore` yang sama dengan halaman Jadwal. Jadi tunanetra yang
// dipilih di Beranda ikut terpilih di Jadwal, dan sebaliknya.
class BerandaPage extends StatefulWidget {
  /// Aksi saat pengguna ingin menautkan tunanetra dari keadaan kosong.
  /// Disediakan oleh HomeShell supaya alurnya sama dengan tombol "+".
  final VoidCallback? onTautkan;

  const BerandaPage({super.key, this.onTautkan});

  @override
  State<BerandaPage> createState() => BerandaPageState();
}

class BerandaPageState extends State<BerandaPage> with WidgetsBindingObserver {
  /// Seberapa sering data perangkat (lokasi, baterai, suhu) diperbarui.
  static const _pollEvery = Duration(seconds: 5);

  Timer? _timer;

  /// Tunanetra yang datanya sedang dimuat/ditampilkan, dan datanya.
  String? _statusFor;
  MonitoringRecord? _status;

  /// Suhu udara di lokasi tunanetra (dari Open-Meteo).
  double? _weatherTemp;

  /// True saat data tunanetra terpilih sedang diambil pertama kali.
  bool _loadingStatus = false;

  bool _fetching = false;
  bool _pendingFetch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scheduleStore.addListener(_onStoreChanged);
    // Tunda ke frame berikutnya supaya notifyListeners() di dalam load()
    // tidak terpanggil saat fase build (bisa memicu "setState during build").
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) scheduleStore.load();
    });
    _timer = Timer.periodic(_pollEvery, (_) => _fetchStatus());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    scheduleStore.removeListener(_onStoreChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _fetchStatus();
  }

  /// Tunanetra terpilih berganti (di sini atau di halaman Jadwal):
  /// buang data lama dan muat data tunanetra yang baru.
  void _onStoreChanged() {
    final id = scheduleStore.selectedTunanetra?.tunanetraId;
    if (id == _statusFor) return;

    _statusFor = id;
    _status = null;
    _weatherTemp = null;
    _loadingStatus = id != null;
    _fetchStatus();
  }

  Future<void> _fetchStatus() async {
    if (_statusFor == null) return;
    if (_fetching) {
      _pendingFetch = true;
      return;
    }

    _fetching = true;
    try {
      do {
        _pendingFetch = false;
        final id = _statusFor;
        if (id == null) break;

        try {
          final s = await MonitoringService.fetchStatus(id);
          // Pilihan sudah berganti selama menunggu: abaikan hasil ini.
          if (!mounted || id != _statusFor) continue;
          setState(() {
            _status = s;
            _loadingStatus = false;
          });

          // Suhu udara di lokasi tunanetra (di-cache 10 menit).
          if (s != null && s.hasLocation) {
            final t = await WeatherService.fetchTemperature(
              s.latitude!,
              s.longitude!,
            );
            if (!mounted || id != _statusFor) continue;
            setState(() => _weatherTemp = t ?? _weatherTemp);
          }
        } catch (e) {
          // Data lama dipertahankan; percobaan berikutnya menyusul otomatis.
          if (mounted && id == _statusFor) {
            setState(() => _loadingStatus = false);
          }
          debugPrint('Gagal memuat data perangkat tunanetra ($e)');
        }
      } while (_pendingFetch && mounted);
    } finally {
      _fetching = false;
    }
  }

  /// Memuat ulang daftar tunanetra terhubung dan jadwalnya.
  ///
  /// Dipanggil saat tab beranda dibuka lagi, supaya tautan yang baru
  /// diterima (status "Terhubung") langsung ikut muncul di dropdown.
  void refresh() {
    scheduleStore.load();
    _fetchStatus();
  }

  String _statusLabel(MonitoringRecord? status, bool loading) {
    if (status == null || status.lastSeenAt == null) {
      return loading
          ? 'Memuat data perangkat...'
          : 'Menunggu data perangkat tunanetra...';
    }
    final state = status.isOnline ? 'Aktif' : 'Nonaktif';
    final age = status.secondsSinceSeen ?? _ageFromLastSeen(status.lastSeenAt);
    if (age == null) return state;
    return '$state · ${_formatAge(age)}';
  }

  int? _ageFromLastSeen(String? lastSeen) {
    if (lastSeen == null) return null;
    final parsed = DateTime.tryParse(lastSeen);
    if (parsed == null) return null;
    final seconds = DateTime.now().difference(parsed).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  String _formatAge(int seconds) {
    if (seconds <= 5) return 'baru saja';
    if (seconds < 60) return '$seconds dtk lalu';
    if (seconds < 3600) return '${seconds ~/ 60} mnt lalu';
    if (seconds < 86400) return '${seconds ~/ 3600} jam lalu';
    return '${seconds ~/ 86400} hari lalu';
  }

  /// Jadwal berikutnya yang belum lewat (hari ini sampai 7 hari ke depan).
  /// `forDay` sudah terurut berdasarkan jam.
  ({Schedule schedule, DateTime date})? _findUpcoming() {
    final now = DateTime.now();
    final today = dateOnly(now);
    final nowMin = now.hour * 60 + now.minute;

    for (var i = 0; i < 8; i++) {
      final day = DateTime(today.year, today.month, today.day + i);
      for (final s in scheduleStore.forDay(day)) {
        if (i == 0 && s.minutes < nowMin) continue;
        return (schedule: s, date: day);
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ScrollConfiguration(
      behavior: const _NoStretchScrollBehavior(),
      child: ListenableBuilder(
        listenable: scheduleStore,
        builder: (context, _) {
          // Pertama kali memuat.
          if (!scheduleStore.loaded && scheduleStore.error == null) {
            return _page(const [
              DropdownLoadingPlaceholder(),
              SizedBox(height: 14),
              _LocationCard(
                address: AddressRow(address: 'Memuat alamat lokasi...'),
                map: MapLoadingFallback(),
                status: _OnlineStatusBar(online: false, label: 'Memuat...'),
              ),
              SizedBox(height: 14),
              _InfoCardRow(
                left: _InfoCard(
                  imagePath: 'assets/icons/baterai.png',
                  value: '--',
                  label: 'Baterai saat ini',
                ),
                right: _InfoCard(
                  imagePath: 'assets/icons/suhu.png',
                  value: '--',
                  label: 'Suhu lokasi',
                ),
              ),
              SizedBox(height: 14),
              BerandaUpcomingCard(),
            ]);
          }

          // Gagal memuat dan belum ada data sama sekali.
          if (!scheduleStore.loaded && scheduleStore.error != null) {
            return _page([
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: Text(
                    'Gagal memuat data tunanetra',
                    style: TextStyle(fontSize: 14, color: Colors.black54),
                  ),
                ),
              ),
              Center(
                child: TextButton(
                  onPressed: scheduleStore.load,
                  child: const Text('Coba lagi'),
                ),
              ),
            ]);
          }

          final list = [
            for (final c in scheduleStore.connectedTunanetra)
              TunanetraLocation.fromConnection(
                c,
                status: c.tunanetraId == _statusFor ? _status : null,
              ),
          ];

          // Keadaan kosong: belum ada tunanetra berstatus "Terhubung".
          // Tampilkan ajakan menautkan, bukan peta dan kartu data kosong.
          if (list.isEmpty) {
            return _page([
              EmptyTunanetraDropdown(onTap: widget.onTautkan),
              const SizedBox(height: 14),
              const EmptyTunanetraPlaceholder(),
              const SizedBox(height: 28),
              TautkanTunanetraButton(onTap: widget.onTautkan),
            ]);
          }

          final selectedId = scheduleStore.selectedTunanetra?.tunanetraId;
          final index = list.indexWhere((t) => t.id == selectedId);
          final safeIndex = index < 0 ? 0 : index;
          final current = list[safeIndex];
          final upcoming = _findUpcoming();
          final status = _status;
          final waitingForData = status == null || status.lastSeenAt == null;
          final waitingText = _loadingStatus
              ? 'Memuat data perangkat...'
              : 'Menunggu data perangkat tunanetra...';

          return _page([
            ProfileDropdown(
              accounts: list,
              currentIndex: safeIndex,
              onSelected: (i) => scheduleStore.selectTunanetra(list[i].id),
            ),
            const SizedBox(height: 14),
            _LocationCard(
              address: AddressRow(
                address:
                    current.address ??
                    (current.hasLocation
                        ? '${current.latitude.toStringAsFixed(5)}, '
                              '${current.longitude.toStringAsFixed(5)}'
                        : waitingForData
                        ? waitingText
                        : 'Lokasi belum tersedia'),
              ),
              map: current.hasLocation
                  ? BerandaMapCard(location: current)
                  : _LocationUnavailableCard(
                      message: waitingForData
                          ? waitingText
                          : 'Lokasi tunanetra\nbelum tersedia',
                    ),
              status: _OnlineStatusBar(
                online: status?.isOnline ?? false,
                label: _statusLabel(status, _loadingStatus),
              ),
            ),
            const SizedBox(height: 14),
            _InfoCardRow(
              left: _InfoCard(
                imagePath: 'assets/icons/baterai.png',
                value: current.battery ?? '--',
                label: 'Baterai saat ini',
              ),
              right: _InfoCard(
                imagePath: 'assets/icons/suhu.png',
                value: _weatherTemp != null
                    ? '${_weatherTemp!.round()}°C'
                    : '--',
                label: 'Suhu lokasi',
              ),
            ),
            const SizedBox(height: 14),
            BerandaUpcomingCard(
              schedule: upcoming?.schedule,
              date: upcoming?.date,
            ),
          ]);
        },
      ),
    );
  }

  /// Kerangka halaman: judul "Beranda" lalu isinya.
  Widget _page(List<Widget> children) {
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 12),
            child: Text(
              'Beranda',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: kTextPurple,
              ),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// Dua card info (baterai & suhu) dengan lebar dan tinggi yang sama.
class _InfoCardRow extends StatelessWidget {
  final Widget left;
  final Widget right;

  const _InfoCardRow({required this.left, required this.right});

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          const SizedBox(width: 12),
          Expanded(child: right),
        ],
      ),
    );
  }
}

/// Card kecil berisi ikon, nilai, dan label (baterai / suhu).
/// Label dan nilai selalu satu baris; jika sempit, ukurannya mengecil
/// otomatis lewat FittedBox.
class _InfoCard extends StatelessWidget {
  final String imagePath;
  final String value;
  final String label;

  const _InfoCard({
    required this.imagePath,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE6E3EE)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Image.asset(imagePath, width: 32, height: 40, fit: BoxFit.contain),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                      color: kTextPurple,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF7A6F9B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Card putih yang membungkus alamat, peta, dan kolom status.
class _LocationCard extends StatelessWidget {
  final Widget address;
  final Widget map;
  final Widget status;

  const _LocationCard({
    required this.address,
    required this.map,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE6E3EE)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          address,
          const SizedBox(height: 10),
          map,
          const SizedBox(height: 10),
          status,
        ],
      ),
    );
  }
}

/// Kolom status di bawah peta: hijau "Aktif", abu-abu "Nonaktif".
class _OnlineStatusBar extends StatelessWidget {
  final bool online;
  final String? label;

  const _OnlineStatusBar({required this.online, this.label});

  @override
  Widget build(BuildContext context) {
    final bg = online ? const Color(0xFFB9F6B9) : const Color(0xFFEDECEF);
    final border = online ? const Color(0xFF4CD964) : const Color(0xFFDDDBE3);
    final fg = online ? const Color(0xFF1B5E20) : Colors.black45;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
      ),
      child: Text(
        label ?? (online ? 'Aktif' : 'Nonaktif'),
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

/// Pengganti peta saat perangkat tunanetra belum mengirim lokasi.
class _LocationUnavailableCard extends StatelessWidget {
  final String message;

  const _LocationUnavailableCard({
    this.message = 'Lokasi tunanetra\nbelum tersedia',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 300,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFEDECEF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFDDDBE3)),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 14,
          color: Colors.black45,
          height: 1.4,
        ),
      ),
    );
  }
}

class _NoStretchScrollBehavior extends MaterialScrollBehavior {
  const _NoStretchScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}
