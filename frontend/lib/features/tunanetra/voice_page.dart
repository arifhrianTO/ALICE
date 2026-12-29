import 'dart:async';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../core/schedule_service.dart';
import '../alarm/alarm_jadwal.dart';

import '../../core/api_config.dart';
import '../../core/colors.dart';
import '../../core/notification_service.dart';
import '../../core/social_signout.dart';
import '../../core/tts_service.dart';
import '../../core/weather_readiness_service.dart';
import '../auth/role_page.dart';
import '../pendamping/jadwal/jadwal_data.dart';
import 'assistant_service.dart';
import 'incoming_request_data.dart';
import 'schedule_speech.dart';
import 'widgets/chat_bubble.dart';
import 'widgets/mic_button.dart';
import '../../core/device_reporter.dart';

class VoicePage extends StatefulWidget {
  const VoicePage({super.key});

  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage> with WidgetsBindingObserver {
  final stt.SpeechToText _speech = stt.SpeechToText();
  final ScrollController _scrollController = ScrollController();
  final List<_Conversation> _conversations = [];

  bool listening = false;
  bool processing = false;

  /// True kalau jawaban terakhir tidak dikenali: dari server (intent
  /// fallback) maupun karena suara tidak terdengar. Dipakai oleh label
  /// "Perilaku Alice" di halaman utama.
  bool _lastResponseUnrecognized = false;

  bool _speechAvailable = false;
  bool _greeted = false;
  bool _disposed = false;
  bool _wakeActive = false;
  bool _wokeByVoice = false;
  String _userName = '';
  bool _lastSessionWasWake = false;
  bool _listeningWake = false;
  bool _startingListen = false;
  bool _awaitingLogoutConfirmation = false;

  /// True begitu proses keluar akun dimulai. Dipakai untuk mematikan semua
  /// aktivitas lain (mikrofon, pemeriksaan permintaan, dialog) supaya tidak
  /// ada yang berjalan di tengah proses keluar.
  bool _loggingOut = false;
  int _noMatchRetries = 0;

  Timer? _wakeRestartTimer;
  Timer? _listenTimer;
  Timer? _endOfSpeechTimer;
  VoidCallback? _afterSpeak;

  /// Kapan terakhir kali ada aktivitas audio (TTS selesai, sesi mikrofon
  /// berakhir). Jeda penyesuaian mikrofon hanya diberikan kalau aktivitas
  /// itu baru saja terjadi, jadi menekan tombol mikrofon saat sepi langsung
  /// diproses tanpa menunggu.
  DateTime _lastAudioActivity = DateTime.fromMillisecondsSinceEpoch(0);

  /// Level suara paling sepi pada sesi mendengar yang sedang berjalan.
  double? _levelBaseline;
  int _levelLogCount = 0;

  /// Bahasa pengenalan suara disimpan setelah dicari sekali, karena
  /// `_speech.locales()` memanggil platform dan bisa memakan waktu.
  String? _speechLocale;
  bool _localeResolved = false;

  /// Waktu getaran terakhir saat pengguna berbicara. Dipakai membatasi
  /// jarak antar-getaran supaya tidak bergetar terus-menerus.
  DateTime _lastUserSpeechHaptic = DateTime.fromMillisecondsSinceEpoch(0);

  /// Ucapan final terakhir. Dipakai membuang hasil final ganda yang kadang
  /// dikirim dua kali oleh recognizer Android.
  String _lastFinalText = '';
  DateTime _lastFinalAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Pendengar notifikasi push. Dipakai supaya dialog permintaan muncul
  /// seketika saat notifikasi tiba, tanpa menunggu pemeriksaan berkala.
  StreamSubscription<Map<String, String>>? _pushSubscription;

  /// Teks peringatan cuaca yang tertunda karena dialog permintaan atau TTS
  /// sedang berjalan. Dibacakan begitu aktivitas itu selesai.
  String? _pendingWeatherAlert;

  /// Teks peringatan cuaca terakhir, dipakai untuk perintah "bacakan ulang".
  String? _lastWeatherAlertText;
  DateTime _lastWeatherAlertAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Kondisi yang sedang belum aktif. Dipakai untuk banner status di atas
  /// daftar percakapan.
  List<ReadinessIssue> _readinessIssues = const [];

  /// Pesan kesiapan yang tertunda karena TTS atau dialog permintaan sedang
  /// berjalan.
  String? _pendingReadinessMessage;

  /// Pemberitahuan hanya diberikan sekali, yaitu pada pemeriksaan pertama
  /// setelah aplikasi dibuka. Pemeriksaan berikutnya hanya memperbarui banner
  /// tanpa suara, termasuk saat ada yang diaktifkan atau dimatikan.
  bool _readinessCheckedOnce = false;
  bool _readinessInFlight = false;

  /// Mencegah peringatan cuaca dan pengingat kesiapan berbicara bersamaan.
  bool _announcingSystemMessage = false;

  /// Pesan pengingat jadwal yang tertunda karena dialog permintaan atau TTS
  /// sedang berjalan. Dibacakan begitu aktivitas itu selesai.
  String? _pendingReminderMessage;

  // --- Pemantauan permintaan tautan masuk dari pendamping ---
  Timer? _requestPollTimer;
  Timer? _requestRepromptTimer;
  IncomingRequest? _incomingRequest;
  ScheduleRequestRecord? _incomingSchedule;
  bool _requestCheckInFlight = false;
  bool _appResumed = true;

  /// Tahap dialog permintaan tautan yang sedang berjalan.
  /// idle = tidak ada dialog, decide = menanyakan setuju/tolak.
  _RequestStage _requestStage = _RequestStage.idle;

  /// Pilihan dari pertanyaan pertama; dipakai saat konfirmasi kedua.
  bool? _requestAccept;

  /// Sedang mengirim jawaban ke server (tombol diganti indikator).
  bool _requestSubmitting = false;

  /// Ucapan terakhir yang tertangkap saat dialog permintaan. Boleh masih
  /// hasil sementara (belum final). Disimpan karena recognizer Android
  /// sering mengirim jawaban pendek seperti "ya" hanya sebagai hasil
  /// sementara, lalu menutup sesi dengan error tanpa hasil final.
  String _lastRequestHeard = '';

  /// Penjaga agar satu jawaban tidak diproses dua kali (mis. hasil sementara
  /// yang lalu diikuti error atau status selesai).
  bool _requestAnswerHandled = false;

  /// Prompt terakhir yang dibacakan. Dipakai membuang hasil pengenalan yang
  /// sebenarnya gema suara TTS perangkat sendiri.
  String _lastSpokenPrompt = '';

  // --- Alur suara "buat jadwal" (jadwal mandiri tunanetra) ---
  Timer? _createRepromptTimer;
  _ScheduleCreateStage _createStage = _ScheduleCreateStage.idle;
  String _createTitle = '';
  DateTime? _createAnchor;
  TimeOfDay? _createTime;
  RepeatType _createRepeat = RepeatType.once;
  bool _createSubmitting = false;
  String _createHeard = '';
  bool _createAnswerHandled = false;

  /// Id jadwal lama yang bertabrakan (judul sama di hari yang sama) saat
  /// membuat jadwal mandiri. Dipakai untuk alur "buat di hari lain / hapus
  /// jadwal lama".
  List<String> _createConflictIds = const [];

  // --- Alur suara "ubah / hapus jadwal" (jadwal mandiri tunanetra) ---
  Timer? _editRepromptTimer;
  _ScheduleEditStage _editStage = _ScheduleEditStage.idle;
  bool _editIsDelete = false;
  List<ScheduleRecord> _editItems = const [];
  ScheduleRecord? _editTarget;
  String _editTitle = '';
  String? _editDay;
  DateTime? _editAnchor;
  TimeOfDay? _editTime;
  RepeatType? _editRepeat;
  bool _editSubmitting = false;
  bool _editFetching = false;
  String _editHeard = '';
  bool _editAnswerHandled = false;

  static const int _maxNoMatchRetries = 2;
  static const Duration _wakeListenFor = Duration(minutes: 5);
  static const Duration _wakePauseFor = Duration(seconds: 15);
  static const Duration _commandListenFor = Duration(seconds: 30);

  /// Lama diam sebelum ucapan dianggap selesai. Dulu 6 detik, sehingga
  /// jawaban baru diproses lama setelah pengguna berhenti bicara.
  /// Naikkan sedikit (mis. 4 detik) kalau ucapan sering terpotong.
  static const Duration _commandPauseFor = Duration(seconds: 4);

  /// Jika tidak ada kata baru selama ini setelah pengguna mulai bicara,
  /// ucapan dianggap selesai dan mikrofon dimatikan sendiri (tidak menunggu
  /// recognizer Android yang kadang lama menutup sesi). Naikkan (mis. 2
  /// detik) kalau kalimat sering terpotong saat pengguna berhenti sejenak.
  static const Duration _endOfSpeechSilence = Duration(milliseconds: 1500);

  /// Jeda singkat agar mikrofon benar-benar lepas sebelum dipakai lagi.
  /// Dulu 800 ms. Kalau muncul error "busy" atau mikrofon gagal menyala,
  /// naikkan lagi ke 500 ms.
  static const Duration _micSettleDelay = Duration(milliseconds: 300);

  static const Duration _commandHardTimeout = Duration(seconds: 15);
  static const Duration _wakeHardTimeout = Duration(seconds: 20);
  static const bool _wakeEnabled = true;

  /// Jeda setelah TTS selesai sebelum mikrofon dinyalakan di dialog
  /// permintaan. Dulu 600 ms.
  ///
  /// Tanpa jeda ini, mikrofon langsung menangkap ekor suara TTS perangkat
  /// sendiri ("gema") dan bisa salah mengira itu jawaban pengguna.
  static const Duration _postSpeechDelay = Duration(milliseconds: 300);

  /// Jeda ekstra sebelum ALICE bicara saat pembaca layar sistem (TalkBack)
  /// aktif, supaya suara TalkBack sempat membacakan elemen UI dulu dan tidak
  /// bertabrakan dengan suara ALICE.
  static const Duration _talkBackGuardDelay = Duration(milliseconds: 1200);

  /// Jarak minimum antar-getaran saat pengguna berbicara.
  static const Duration _userSpeechHapticGap = Duration(milliseconds: 350);

  /// Seberapa jauh level suara harus naik dari level paling sepi pada sesi
  /// itu supaya dianggap pengguna sedang berbicara. Pada Android levelnya
  /// kira-kira -2 (sepi) sampai 10 (keras). Turunkan (mis. 2.5) kalau
  /// bicara pelan tidak bergetar; naikkan (mis. 5) kalau suara sekitar
  /// ikut membuatnya bergetar.
  static const double _voiceLevelRise = 3.5;

  /// Selang antar-pemeriksaan permintaan tautan masuk.
  static const Duration _requestPollInterval = Duration(seconds: 5);

  /// Kata pembuka yang boleh mendahului nama. Tambahkan kata baru di sini.
  static const List<String> _wakePrefixes = [
    'hi',
    'hai',
    'hei',
    'hey',
    'hay',
    'halo',
    'hello',
    'oke',
    'ok',
    'okay',
    'permisi',
    'tolong',
  ];

  /// Cara pengenal suara menuliskan nama "Alice". Tambahkan kalau ada
  /// tulisan lain yang muncul di log (`Speech recognized: "..."`).
  static const List<String> _wakeNames = [
    'alice',
    'alise',
    'alis',
    'elis',
    'elise',
    'ellis',
    'alicia',
  ];

  static final RegExp _wakePattern = RegExp(
    '\\b(${_wakePrefixes.join('|')})\\s+(${_wakeNames.join('|')})\\b',
  );

  static final RegExp _bareNamePattern = RegExp(
    r'^(alice|alise|elis|elise|ellis|alicia)\b',
  );

  static final RegExp _nonWord = RegExp(r'[^a-z0-9\s]');
  static final RegExp _spaces = RegExp(r'\s+');

  static const _logoutWords = [
    'keluar',
    'logout',
    'log out',
    'logud',
    'keluar aplikasi',
    'keluar akun',
  ];
  static const _yesWords = ['ya', 'iya', 'yakin', 'betul', 'benar'];
  static const _noWords = [
    'tidak',
    'batal',
    'jangan',
    'nggak',
    'gak',
    'enggak',
  ];
  static const _cancelCreateWords = [
    'batal',
    'batalkan',
    'tidak jadi',
    'gak jadi',
    'gajadi',
    'ga jadi',
    'nggak jadi',
    'enggak jadi',
    'cancel',
    'hentikan',
    'jangan jadi',
    'tidak usah',
    'gak usah',
    'sudah tidak jadi',
  ];
  static const _differentDayWords = [
    'hari lain',
    'hari berbeda',
    'pindah hari',
    'lain hari',
    'ubah hari',
    'ganti hari',
  ];
  static const _deleteOldWords = [
    'hapus yang lama',
    'hapus jadwal lama',
    'hapus lama',
    'ganti yang lama',
    'timpa',
    'overwrite',
    'hapus',
  ];
  static const _createScheduleCommands = [
    'buat jadwal',
    'buatkan jadwal',
    'buatin jadwal',
    'bikin jadwal',
    'bikinin jadwal',
    'tambah jadwal',
    'tambahkan jadwal',
    'membuat jadwal',
    'jadwal baru',
    'mau buat jadwal',
    'ingin buat jadwal',
    'saya mau buat jadwal baru',
    'catat jadwal',
    'catatkan jadwal',
    'jadwal pribadi',
    'jadwal mandiri',
  ];
  static const _editScheduleCommands = [
    'ubah jadwal',
    'edit jadwal',
    'ganti jadwal',
  ];
  static const _deleteScheduleCommands = ['hapus jadwal'];
  static const _editDoneWords = ['selesai', 'simpan', 'sudah', 'cukup'];
  static const _editFieldTitleWords = ['judul', 'nama', 'title'];
  static const _editFieldDayWords = ['hari', 'tanggal', 'kapan'];
  static const _editFieldTimeWords = ['jam', 'waktu', 'pukul'];
  static const _editFieldRepeatWords = ['pengulangan', 'ulang', 'berulang'];

  /// Apakah ucapan ini meminta memulai alur pembuatan jadwal.
  static const _createVerbs = [
    'buat',
    'buatin',
    'buatkan',
    'buatkanlah',
    'membuat',
    'bikin',
    'bikinin',
    'bikinkan',
    'tambah',
    'tambahkan',
    'tambahin',
    'catat',
    'catatkan',
    'catetin',
    'tuliskan',
  ];

  bool _isCreateScheduleCommand(String text) {
    if (_hasAnyPhrase(text, _createScheduleCommands)) return true;

    // Kata kerja + "jadwal" boleh dipisah kata lain, mis. "buatin saya jadwal".
    // Kalau kalimat memuat ubah/hapus, biarkan alur itu yang menangani.
    final words = _normalize(text).split(' ');
    final hasJadwal = words.any((w) => w == 'jadwal' || w == 'jadwalnya');
    final hasVerb = words.any(_createVerbs.contains);
    final isEditOrDelete =
        _hasAnyPhrase(text, _editScheduleCommands) ||
        _hasAnyPhrase(text, _deleteScheduleCommands);
    return hasJadwal && hasVerb && !isEditOrDelete;
  }

  /// Apakah ucapan ini meminta mengubah / menghapus jadwal.
  bool _isEditScheduleCommand(String text) =>
      _hasAnyPhrase(text, _editScheduleCommands);

  bool _isDeleteScheduleCommand(String text) =>
      _hasAnyPhrase(text, _deleteScheduleCommands);

  static const _repeatPopupCommands = [
    'bacakan ulang',
    'bacakan lagi',
    'ulangi',
    'ulang lagi',
    'ulang pemberitahuan',
    'bacakan pemberitahuan ini',
    'ulangi pemberitahuan ini',
    'bacakan popup ini',
    'ulangi popup ini',
    'apa isi popup ini',
    'bacakan permintaan ini',
    'ulangi permintaan ini',
    'jelaskan permintaan ini',
    'bacakan pengajuan ini',
    'ulangi pengajuan ini',
    'bacakan ulang jadwal',
    'ulangi jadwal',
    'bacakan jadwal tadi',
    'bacakan permintaan jadwal',
  ];

  bool _isRepeatPopupCommand(String text) =>
      _hasAnyPhrase(text, _repeatPopupCommands);

  static const _weatherRepeatCommands = [
    'bacakan ulang peringatan cuaca',
    'ulangi peringatan cuaca',
    'bacakan peringatan cuaca',
    'peringatan cuaca tadi',
    'ulangi peringatan cuaca ini',
    'apa isi peringatan cuaca',
  ];

  bool _isWeatherRepeatCommand(String text) =>
      _hasAnyPhrase(text, _weatherRepeatCommands);

  Future<void> _repeatActivePopup() async {
    if (_disposed ||
        _requestStage == _RequestStage.idle ||
        (_incomingRequest == null && _incomingSchedule == null)) {
      return;
    }

    if (_requestStage == _RequestStage.confirm) {
      await _askRequestConfirmation();
    } else {
      await _askRequestDecision();
    }
  }

  /// Merapikan teks: huruf kecil, tanpa tanda baca, spasi tunggal.
  static String _normalize(String text) => text
      .toLowerCase()
      .replaceAll(_nonWord, ' ')
      .replaceAll(_spaces, ' ')
      .trim();

  /// Apakah [text] memuat salah satu kata/frasa sebagai KATA UTUH.
  ///
  /// Berbeda dengan `contains` biasa: "saya" tidak lagi dianggap memuat "ya".
  static bool _hasAnyPhrase(String text, List<String> phrases) {
    final padded = ' ${_normalize(text)} ';
    return phrases.any((p) => padded.contains(' $p '));
  }

  @override
  void initState() {
    super.initState();
    DeviceReporter.start();
    _loadUserName();
    WidgetsBinding.instance.addObserver(this);
    TtsService.instance.speaking.addListener(_onSpeakingChanged);
    _initSpeech();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _greet();
      if (_disposed) return;
      await _checkReadiness();
    });
    _startRequestPolling();
    _listenToPushNotifications();
    AlarmJadwal.aktif.addListener(_onAlarm);
  }

  /// Berlangganan notifikasi push pengajuan tautan.
  ///
  /// Begitu notifikasi datang (aplikasi sedang di depan, atau baru diketuk
  /// dari latar belakang), permintaan langsung diperiksa. Pemeriksaan
  /// berkala tetap berjalan sebagai jaring pengaman kalau notifikasi tidak
  /// sampai.
  void _listenToPushNotifications() {
    _pushSubscription = NotificationService.messages.listen(_onPushMessage);

    // Aplikasi yang baru saja dibuka dari notifikasi: aliran di atas belum
    // sempat mendengarnya. Tangani sekarang juga supaya tidak menunggu
    // interval berkala. (Pemeriksaan juga aman dijalankan dua kali.)
    final pending = NotificationService.consumePendingMessage();
    if (pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_disposed) return;
        final type = pending['type'];
        if (type == 'weather_alert') {
          _handleWeatherAlert(pending);
        } else if (type == 'schedule_reminder') {
          _handleScheduleReminder(pending);
        } else {
          _checkIncomingRequest();
        }
      });
    }
  }

  /// Menanggapi notifikasi push. Pemeriksaan server menjadi sumber data
  /// utama, sehingga payload cukup menjadi pemicu untuk memuat ulang daftar
  /// permintaan tautan maupun permintaan jadwal.
  void _onPushMessage(Map<String, String> data) {
    if (_disposed || _loggingOut) return;
    if (data['type'] == 'weather_alert') {
      _handleWeatherAlert(data);
      return;
    }
    if (data['type'] == 'schedule_reminder') {
      _handleScheduleReminder(data);
      return;
    }
    _checkIncomingRequest();
  }

  /// Menangani peringatan cuaca dari server.
  ///
  /// Kalau sedang ada dialog permintaan atau ALICE sedang bicara, peringatan
  /// ditunda dulu supaya tidak memotong percakapan yang sedang berjalan.
  void _handleWeatherAlert(Map<String, String> data) {
    if (_disposed || _loggingOut) return;

    final message = (data['message'] ?? '').trim();
    if (message.isEmpty) return;

    // Abaikan kiriman ganda yang sama dalam waktu singkat.
    final now = DateTime.now();
    if (message == _lastWeatherAlertText &&
        now.difference(_lastWeatherAlertAt) < const Duration(minutes: 2)) {
      return;
    }

    if (_requestStage != _RequestStage.idle ||
        TtsService.instance.isSpeaking ||
        _announcingSystemMessage ||
        processing) {
      _pendingWeatherAlert = message;
      debugPrint('[cuaca] peringatan ditunda sampai aktivitas selesai');
      return;
    }

    unawaited(_announceWeatherAlert(message));
  }

  /// Membacakan peringatan cuaca + getar + bubble peringatan, lalu kembali
  /// ke mode siap.
  Future<void> _announceWeatherAlert(
    String message, {
    bool showInChat = true,
  }) async {
    _lastWeatherAlertText = message;
    _lastWeatherAlertAt = DateTime.now();
    _announcingSystemMessage = true;

    try {
      if (showInChat && mounted) {
        setState(() {
          _conversations.insert(0, _Conversation.alert(message));
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
        });
      }

      HapticFeedback.heavyImpact();
      await _speak(message, then: _resumeWake);
    } finally {
      _announcingSystemMessage = false;
      _maybeAnnouncePendingWeather();
      _maybeAnnouncePendingReadiness();
    }
  }

  /// Membacakan peringatan cuaca tertunda kalau semua aktivitas sudah selesai.
  void _maybeAnnouncePendingWeather() {
    if (_disposed || _loggingOut) return;
    final message = _pendingWeatherAlert;
    if (message == null) return;
    if (_requestStage != _RequestStage.idle) return;
    if (TtsService.instance.isSpeaking || _announcingSystemMessage) return;

    _pendingWeatherAlert = null;
    unawaited(_announceWeatherAlert(message));
  }

  // -----------------------------------------------------------------
  //  Kesiapan peringatan cuaca
  // -----------------------------------------------------------------

  /// Memeriksa kesiapan peringatan cuaca (izin lokasi, GPS, notifikasi,
  /// internet) dan memperbarui banner di atas daftar percakapan.
  ///
  /// ALICE hanya memberi tahu pada pemeriksaan pertama setelah aplikasi
  /// dibuka. Saat aplikasi kembali ke depan, perubahan status (misalnya ada
  /// yang diaktifkan atau dimatikan) hanya memperbarui banner tanpa suara.
  Future<void> _checkReadiness() async {
    if (_disposed || _loggingOut || _readinessInFlight) return;
    if (DeviceReporter.isRequestingLocationPermission) {
      _scheduleReadinessRetry();
      return;
    }
    _readinessInFlight = true;

    try {
      final issues = await WeatherReadinessService.check();
      if (_disposed || _loggingOut) return;

      // Dialog izin lokasi bisa terbuka saat pemeriksaan berjalan. Jangan
      // menganggap izin ditolak sebelum pengguna menjawab.
      if (DeviceReporter.isRequestingLocationPermission) {
        _scheduleReadinessRetry();
        return;
      }

      final firstCheck = !_readinessCheckedOnce;
      _readinessCheckedOnce = true;

      if (mounted) setState(() => _readinessIssues = issues);

      if (firstCheck) {
        // Pembukaan aplikasi: beri tahu semua yang belum aktif sekaligus.
        // Setelah ini ALICE tidak lagi mengumumkan perubahan status.
        final message = WeatherReadinessService.messageFor(issues);
        if (message != null && message.trim().isNotEmpty) {
          _queueReadinessMessage(message);
        }
      } else if (_pendingReadinessMessage != null) {
        // Pengingat awal mungkin belum sempat dibacakan. Samakan isinya
        // dengan kondisi terbaru, atau buang kalau semua sudah aktif.
        _pendingReadinessMessage = issues.isEmpty
            ? null
            : WeatherReadinessService.messageFor(issues);
      }
    } catch (e) {
      debugPrint('[kesiapan] pemeriksaan gagal: $e');
    } finally {
      _readinessInFlight = false;
    }
  }

  void _scheduleReadinessRetry() {
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (_disposed || _loggingOut) return;
      unawaited(_checkReadiness());
    });
  }

  void _queueReadinessMessage(String message) {
    if (_disposed || _loggingOut) return;
    if (_requestStage != _RequestStage.idle ||
        TtsService.instance.isSpeaking ||
        _announcingSystemMessage ||
        processing) {
      _pendingReadinessMessage = message;
      debugPrint('[kesiapan] pengingat ditunda sampai aktivitas selesai');
      return;
    }
    unawaited(_announceReadiness(message));
  }

  Future<void> _announceReadiness(String message) async {
    if (_disposed || _loggingOut) return;
    _announcingSystemMessage = true;

    try {
      if (mounted) {
        setState(() {
          _conversations.insert(0, _Conversation.alert(message));
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
        });
      }

      HapticFeedback.mediumImpact();
      await _speak(message, then: _resumeWake);
    } finally {
      _announcingSystemMessage = false;
      _maybeAnnouncePendingWeather();
      _maybeAnnouncePendingReadiness();
    }
  }

  void _maybeAnnouncePendingReadiness() {
    if (_disposed || _loggingOut) return;
    final message = _pendingReadinessMessage;
    if (message == null) return;
    if (_requestStage != _RequestStage.idle) return;
    if (TtsService.instance.isSpeaking || _announcingSystemMessage) return;

    _pendingReadinessMessage = null;
    unawaited(_announceReadiness(message));
  }

  // -----------------------------------------------------------------
  //  Pengingat & alarm jadwal
  // -----------------------------------------------------------------

  /// Dipanggil setiap status alarm jadwal berubah. Membangun ulang layar
  /// supaya banner dan kondisi alarm ikut diperbarui saat alarm berbunyi
  /// atau berhenti.
  void _onAlarm() {
    if (mounted) setState(() {});
  }

  /// Menangani push pengingat jadwal dari server.
  ///
  /// Pengingat "before" (beberapa menit sebelum jadwal) dibacakan lewat TTS
  /// beserta bubble-nya. Pengingat "now" (tepat di jam jadwal) sudah
  /// dibunyikan sebagai alarm penuh oleh AlarmJadwal, jadi di sini cukup
  /// menyegarkan layar.
  void _handleScheduleReminder(Map<String, String> data) {
    if (_disposed || _loggingOut) return;

    final kind = data['kind'] ?? '';
    if (kind == 'now') {
      if (mounted) setState(() {});
      return;
    }

    final message = (data['message'] ?? '').trim();
    if (message.isEmpty) return;

    // Jangan memotong dialog permintaan atau ucapan lain yang sedang
    // berjalan: tunda sampai aktivitas itu selesai.
    if (_requestStage != _RequestStage.idle ||
        TtsService.instance.isSpeaking ||
        _announcingSystemMessage ||
        processing) {
      _pendingReminderMessage = message;
      debugPrint('[pengingat] dibawa ke belakang sampai aktivitas selesai');
      return;
    }

    unawaited(_announceReminder(message));
  }

  /// Membacakan pengingat jadwal + bubble, lalu kembali ke mode siap.
  Future<void> _announceReminder(String message) async {
    if (_disposed || _loggingOut) return;
    _announcingSystemMessage = true;

    try {
      if (mounted) {
        setState(() {
          _conversations.insert(0, _Conversation.alert(message));
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.animateTo(
              0,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
        });
      }

      HapticFeedback.mediumImpact();
      await _speak(message, then: _resumeWake);
    } finally {
      _announcingSystemMessage = false;
      _maybeAnnouncePendingWeather();
      _maybeAnnouncePendingReadiness();
      _maybeAnnouncePendingReminder();
    }
  }

  /// Membacakan pengingat jadwal yang tertunda kalau semua aktivitas sudah
  /// selesai.
  void _maybeAnnouncePendingReminder() {
    if (_disposed || _loggingOut) return;
    final message = _pendingReminderMessage;
    if (message == null) return;
    if (_requestStage != _RequestStage.idle) return;
    if (TtsService.instance.isSpeaking || _announcingSystemMessage) return;

    _pendingReminderMessage = null;
    unawaited(_announceReminder(message));
  }

  // -----------------------------------------------------------------
  //  Alur suara: membuat jadwal mandiri
  // -----------------------------------------------------------------

  Future<void> _startCreateScheduleFlow() async {
    if (_disposed || _loggingOut || _createStage != _ScheduleCreateStage.idle) {
      return;
    }
    // Hentikan aktivitas suara lain supaya dialog bisa memakai mikrofon dan
    // pengeras suara tanpa tabrakan.
    _wakeActive = false;
    _wakeRestartTimer?.cancel();
    _listenTimer?.cancel();
    _createRepromptTimer?.cancel();
    _afterSpeak = null;
    await _speech.cancel();
    if (!mounted) return;

    setState(() {
      _createStage = _ScheduleCreateStage.title;
      _createSubmitting = false;
      _createTitle = '';
      _createAnchor = null;
      _createTime = null;
      _createRepeat = RepeatType.once;
      _createHeard = '';
      _createAnswerHandled = false;
      _createConflictIds = const [];
    });
    HapticFeedback.heavyImpact();
    await _createAskTitle();
  }

  Future<void> _createAskTitle() async {
    await _speak(
      'Jadwal apa yang ingin Anda buat? Sebutkan nama jadwalnya, misalnya senam pagi.',
      then: _createListen,
    );
  }

  Future<void> _createAskDay() async {
    await _speak(
      'Kapan jadwalnya? Sebutkan hari, misalnya Senin, atau ucapkan hari ini, '
      'besok, atau tanggal dengan angkanya.',
      then: _createListen,
    );
  }

  Future<void> _createAskTime() async {
    await _speak(
      'Pukul berapa jadwalnya? Misalnya jam 7 pagi, atau setengah delapan.',
      then: _createListen,
    );
  }

  Future<void> _createAskRepeat() async {
    await _speak(
      'Apakah jadwal ini berulang? Katakan sekali saja, setiap hari, atau '
      'setiap minggu.',
      then: _createListen,
    );
  }

  Future<void> _createAskConfirmation() async {
    final summary = _createSummary();
    await _speak(
      '$summary Katakan ya untuk menyimpan, atau tidak untuk mengulang.',
      then: _createListen,
    );
  }

  Future<void> _createAskCurrent() async {
    switch (_createStage) {
      case _ScheduleCreateStage.title:
        return _createAskTitle();
      case _ScheduleCreateStage.day:
        return _createAskDay();
      case _ScheduleCreateStage.time:
        return _createAskTime();
      case _ScheduleCreateStage.repeat:
        return _createAskRepeat();
      case _ScheduleCreateStage.confirm:
        return _createAskConfirmation();
      case _ScheduleCreateStage.duplicateChoice:
        return _createAskDuplicateChoice();
      case _ScheduleCreateStage.duplicateDay:
        return _createAskDuplicateDay();
      case _ScheduleCreateStage.idle:
        return;
    }
  }

  void _createListen() {
    if (_disposed ||
        _createStage == _ScheduleCreateStage.idle ||
        _createSubmitting) {
      return;
    }
    _scheduleCreateListen(_postSpeechDelay);
  }

  void _scheduleCreateListen(Duration delay) {
    _createRepromptTimer?.cancel();
    _createRepromptTimer = Timer(delay, () {
      if (_disposed ||
          _createStage == _ScheduleCreateStage.idle ||
          _createSubmitting) {
        return;
      }
      if (TtsService.instance.isSpeaking ||
          listening ||
          _startingListen ||
          _speech.isListening) {
        _scheduleCreateListen(const Duration(milliseconds: 300));
        return;
      }
      _createHeard = '';
      _createAnswerHandled = false;
      _beginListen(wake: false);
    });
  }

  Future<void> _onCreateSpeech(String raw) async {
    if (_disposed ||
        _createSubmitting ||
        _createAnswerHandled ||
        _createStage == _ScheduleCreateStage.idle) {
      return;
    }
    final text = raw.trim();
    if (text.isEmpty) return;
    if (_looksLikePromptEcho(text)) {
      debugPrint('[buat jadwal] abaikan gema prompt: "$text"');
      return;
    }

    // Pembatalan dari pengguna.
    if (_hasAnyPhrase(text, _cancelCreateWords)) {
      _createAnswerHandled = true;
      _createRepromptTimer?.cancel();
      _endOfSpeechTimer?.cancel();
      await _cancelCreateFlow();
      return;
    }

    _createHeard = text;

    switch (_createStage) {
      case _ScheduleCreateStage.title:
        _createAnswerHandled = true;
        _createRepromptTimer?.cancel();
        await _createNextFromTitle(text);
        return;
      case _ScheduleCreateStage.day:
        final day = parseDayName(text);
        final date = parseSpokenDate(text);
        if (day == null && date == null) return;
        _createAnswerHandled = true;
        _createRepromptTimer?.cancel();
        await _createNextFromDay(day, date);
        return;
      case _ScheduleCreateStage.time:
        final t = parseClock(text);
        if (t == null) return;
        _createAnswerHandled = true;
        _createRepromptTimer?.cancel();
        await _createNextFromTime(t);
        return;
      case _ScheduleCreateStage.repeat:
        final r = parseRepeat(text);
        if (r == null) return;
        _createAnswerHandled = true;
        _createRepromptTimer?.cancel();
        await _createNextFromRepeat(r);
        return;
      case _ScheduleCreateStage.confirm:
        final saysYes = _hasAnyPhrase(text, _yesWords);
        final saysNo = _hasAnyPhrase(text, _noWords);
        if (saysYes == saysNo) return;
        _createAnswerHandled = true;
        _createRepromptTimer?.cancel();
        if (saysYes) {
          await _createHandleConfirmation(true);
        } else {
          await _cancelCreateFlow();
        }
        return;
      case _ScheduleCreateStage.duplicateChoice:
        await _createHandleDuplicateChoice(text);
        return;
      case _ScheduleCreateStage.duplicateDay:
        final day = parseDayName(text);
        final date = parseSpokenDate(text);
        if (day == null && date == null) return;
        _createAnswerHandled = true;
        _createRepromptTimer?.cancel();
        await _createDuplicatePickDay(day, date);
        return;
      case _ScheduleCreateStage.idle:
        return;
    }
  }

  Future<void> _createNextFromTitle(String text) async {
    _createTitle = text.trim();
    _createStage = _ScheduleCreateStage.day;
    await _createAskDay();
  }

  Future<void> _createNextFromDay(String? dayName, DateTime? date) async {
    if (dayName != null) {
      // Hari berikutnya yang bernama sama dijadikan acuan pengulangan.
      _createAnchor = nextWeekday(dayFull.indexOf(dayName) + 1);
    } else if (date != null) {
      _createAnchor = date;
    }
    _createStage = _ScheduleCreateStage.time;
    await _createAskTime();
  }

  Future<void> _createNextFromTime(TimeOfDay t) async {
    _createTime = t;
    _createStage = _ScheduleCreateStage.repeat;
    await _createAskRepeat();
  }

  Future<void> _createNextFromRepeat(RepeatType r) async {
    _createRepeat = r;
    _createStage = _ScheduleCreateStage.confirm;
    await _createAskConfirmation();
  }

  Future<void> _createHandleConfirmation(bool yes) async {
    if (!yes) {
      _createStage = _ScheduleCreateStage.title;
      await _createAskTitle();
      return;
    }

    // Cek duplikat dulu: jadwal bernama sama yang juga terjadi pada hari
    // acuan jadwal baru. Kalau ada, sistem bertanya dulu sebelum menyimpan.
    List<ScheduleRecord> items;
    try {
      items = await ScheduleService.fetchSchedules();
    } catch (e) {
      await _speak(
        'Gagal memeriksa jadwal yang sudah ada. ${_friendlyError(e)}. '
        'Katakan ya untuk mencoba lagi.',
        then: _createListen,
      );
      return;
    }
    if (_disposed || _loggingOut) return;

    final conflicts = _createFindConflicts(
      items,
      _createTitle,
      _createAnchor ?? dateOnly(DateTime.now()),
    );
    if (conflicts.isNotEmpty) {
      _createConflictIds = conflicts;
      _createStage = _ScheduleCreateStage.duplicateChoice;
      await _createAskDuplicateChoice();
      return;
    }

    await _createSaveNewSchedule();
  }

  /// Mencari jadwal dengan judul sama yang terjadi pada tanggal [day].
  /// Mengembalikan id jadwal lama yang bertabrakan (bisa kosong).
  List<String> _createFindConflicts(
    List<ScheduleRecord> items,
    String title,
    DateTime day,
  ) {
    final target = title.trim().toLowerCase();
    final conflicts = <String>[];
    for (final s in items) {
      if (s.title.trim().toLowerCase() != target) continue;
      if (!_recordOccursOn(s, day)) continue;
      conflicts.add(s.id);
    }
    return conflicts;
  }

  /// Apakah jadwal (dari server) terjadi pada tanggal [day].
  bool _recordOccursOn(ScheduleRecord s, DateTime day) {
    final d = dateOnly(day);
    final start = s.startDate == null ? null : DateTime.tryParse(s.startDate!);
    final weekday = s.day == null ? -1 : dayFull.indexOf(s.day!) + 1;

    switch (s.repeatType) {
      case 'Setiap hari':
        return true;
      case 'Setiap minggu':
        if (start != null) {
          return !d.isBefore(dateOnly(start)) && d.weekday == start.weekday;
        }
        return weekday > 0 && d.weekday == weekday;
      default: // 'Tidak berulang'
        return start != null && d == dateOnly(start);
    }
  }

  Future<void> _createAskDuplicateChoice() async {
    await _speak(
      'Sudah ada jadwal bernama $_createTitle pada hari yang sama. '
      'Ingin membuatnya di hari yang lain, atau menghapus jadwal yang lama? '
      'Katakan hari lain, atau hapus jadwal lama.',
      then: _createListen,
    );
  }

  Future<void> _createAskDuplicateDay() async {
    await _speak(
      'Mau pindah ke hari apa? Sebutkan harinya, misalnya Senin, atau '
      'ucapkan hari ini, besok, atau tanggal dengan angkanya.',
      then: _createListen,
    );
  }

  Future<void> _createHandleDuplicateChoice(String text) async {
    if (_hasAnyPhrase(text, _differentDayWords)) {
      _createAnswerHandled = true;
      _createRepromptTimer?.cancel();
      _createStage = _ScheduleCreateStage.duplicateDay;
      await _createAskDuplicateDay();
      return;
    }
    if (_hasAnyPhrase(text, _deleteOldWords)) {
      _createAnswerHandled = true;
      _createRepromptTimer?.cancel();
      await _createDeleteOldAndSave();
      return;
    }
  }

  /// Menghapus semua jadwal lama yang bertabrakan, lalu menyimpan jadwal baru.
  Future<void> _createDeleteOldAndSave() async {
    _createSubmitting = true;
    try {
      for (final id in _createConflictIds) {
        await ScheduleService.deleteOwn(id);
      }
      _createSubmitting = false;
      final title = _createTitle;
      final msg = await _createSaveNow();
      if (msg != null) {
        await _speak(msg, then: _resumeWake);
        return;
      }
      await _speak(
        'Jadwal $title sudah disimpan. Jadwal lama yang sama sudah dihapus.',
        then: _resumeWake,
      );
    } catch (e) {
      _createSubmitting = false;
      _createResetCreate();
      await _speak(
        'Gagal menyimpan jadwal. ${_friendlyError(e)}',
        then: _resumeWake,
      );
    }
  }

  /// Memilih hari baru untuk jadwal duplikat, lalu menyimpannya di hari itu.
  Future<void> _createDuplicatePickDay(String? dayName, DateTime? date) async {
    if (dayName != null) {
      _createAnchor = nextWeekday(dayFull.indexOf(dayName) + 1);
    } else if (date != null) {
      _createAnchor = date;
    }
    _createSubmitting = true;
    final title = _createTitle;
    final a = _createAnchor ?? dateOnly(DateTime.now());
    final msg = await _createSaveNow();
    if (msg != null) {
      await _speak(msg, then: _resumeWake);
      return;
    }
    await _speak(
      'Jadwal $title sudah disimpan untuk ${_anchorSpeech(a)}.',
      then: _resumeWake,
    );
  }

  /// Menyimpan jadwal mandiri sekarang. Mengembalikan pesan gagal kalau
  /// gagal (state sudah di-reset), atau null kalau berhasil (state sudah
  /// di-reset). Memakai [_createTitle], [_createTime], [_createRepeat],
  /// [_createAnchor] yang sudah diisi.
  Future<String?> _createSaveNow() async {
    final t = _createTime;
    if (t == null) {
      _createSubmitting = false;
      _createResetCreate();
      return 'Gagal menyimpan jadwal. Waktu jadwal tidak terbaca.';
    }
    try {
      await ScheduleService.createOwn(
        title: _createTitle,
        time: formatTime(t),
        repeatType: _createRepeat.dbLabel,
        startDate: _createAnchor ?? dateOnly(DateTime.now()),
        reminderMinutes: 10,
      );
      _createSubmitting = false;
      _createResetCreate();
      return null;
    } catch (e) {
      _createSubmitting = false;
      _createResetCreate();
      return 'Gagal menyimpan jadwal. ${_friendlyError(e)}';
    }
  }

  Future<void> _createSaveNewSchedule() async {
    _createSubmitting = true;
    final title = _createTitle;
    final msg = await _createSaveNow();
    if (msg != null) {
      await _speak(msg, then: _resumeWake);
      return;
    }
    await _speak('Jadwal $title sudah disimpan.', then: _resumeWake);
  }

  Future<void> _cancelCreateFlow() async {
    _createResetCreate();
    await _speak('Baik, pembuatan jadwal dibatalkan.', then: _resumeWake);
  }

  void _createResetCreate() {
    _createRepromptTimer?.cancel();
    _createStage = _ScheduleCreateStage.idle;
    _createSubmitting = false;
    _createTitle = '';
    _createAnchor = null;
    _createTime = null;
    _createRepeat = RepeatType.once;
    _createHeard = '';
    _createAnswerHandled = false;
    _createConflictIds = const [];
    if (mounted) setState(() {});
  }

  String _createSummary() {
    final parts = <String>['Jadwal $_createTitle'];
    final t = _createTime;
    if (t != null) parts.add('pukul ${formatTime(t)}');
    parts.add(_createRepeatSpeech());
    final a = _createAnchor;
    if (a != null) parts.add('mulai ${_anchorSpeech(a)}');
    return parts.join(', ');
  }

  String _createRepeatSpeech() {
    switch (_createRepeat) {
      case RepeatType.daily:
        return 'setiap hari';
      case RepeatType.weekly:
        return 'setiap minggu';
      case RepeatType.once:
        return 'sekali saja';
    }
  }

  String _anchorSpeech(DateTime d) {
    return 'hari ${dayFull[d.weekday - 1]}, tanggal ${d.day} '
        '${monthAbbr[d.month - 1]} ${d.year}';
  }

  Future<void> _handleCreateSpeechEnded() async {
    if (_disposed || _createStage == _ScheduleCreateStage.idle) return;
    if (_createAnswerHandled) return;

    // Kalau sempat tertangkap ucapan yang sah, pakai itu dulu.
    if (_createHeard.isNotEmpty) {
      await _onCreateSpeech(_createHeard);
      if (_createAnswerHandled) return;
    }
    if (_createSubmitting) return;
    _createRepromptTimer?.cancel();
    await _createAskCurrent();
  }

  // -----------------------------------------------------------------
  //  Alur suara: ubah / hapus jadwal mandiri
  // -----------------------------------------------------------------

  Future<void> _startEditScheduleFlow({
    required bool delete,
    String spokenName = '',
  }) async {
    if (_disposed || _loggingOut || _editStage != _ScheduleEditStage.idle) {
      return;
    }
    // Hentikan aktivitas suara lain supaya dialog bisa memakai mikrofon.
    _wakeActive = false;
    _wakeRestartTimer?.cancel();
    _listenTimer?.cancel();
    _editRepromptTimer?.cancel();
    _afterSpeak = null;
    await _speech.cancel();
    if (!mounted) return;

    setState(() {
      _editStage = _ScheduleEditStage.pickName;
      _editIsDelete = delete;
      _editItems = const [];
      _editTarget = null;
      _editTitle = '';
      _editDay = null;
      _editAnchor = null;
      _editTime = null;
      _editRepeat = null;
      _editSubmitting = false;
      _editFetching = true;
      _editHeard = '';
      _editAnswerHandled = false;
    });
    HapticFeedback.heavyImpact();

    List<ScheduleRecord> items;
    try {
      items = await ScheduleService.fetchSchedules();
    } catch (e) {
      _editFetching = false;
      _editReset();
      await _speak(
        'Gagal mengambil daftar jadwal. ${_friendlyError(e)}',
        then: _resumeWake,
      );
      return;
    }
    if (_disposed || _loggingOut) return;
    _editFetching = false;
    _editItems = items;

    final roster = _editRosterSpeech();
    if (items.isEmpty) {
      _editReset();
      await _speak(roster, then: _resumeWake);
      return;
    }

    // Nama sudah disebut bersama perintah: tetap bacakan daftar dulu,
    // lalu langsung pakai kalau cocok unik.
    if (spokenName.trim().isNotEmpty) {
      final match = matchScheduleName(
        items.map((s) => s.title).toList(),
        spokenName,
      );
      if (match.kind == ScheduleNameMatch.unique) {
        final target = items[match.index];
        _editSelectTarget(target);
        await _speak(
          '$roster Jadwal ${target.title} dipilih. ${_editNextPrompt()}',
          then: _editListen,
        );
        return;
      }
    }

    // Tepat satu jadwal: tidak perlu menyebut nama, langsung konfirmasi.
    if (items.length == 1) {
      _editTarget = items.first;
      _editStage = _ScheduleEditStage.singleConfirm;
      await _speak(
        '$roster Katakan ya untuk ${delete ? 'menghapus' : 'mengubah'}, '
        'atau tidak untuk membatalkan.',
        then: _editListen,
      );
      return;
    }

    await _speak(
      '$roster Sebutkan nama jadwal yang ingin di'
      '${delete ? 'hapus' : 'ubah'}.',
      then: _editListen,
    );
  }

  String _editRosterSpeech() => rosterSpeech(
    _editItems.map((s) => '${s.title} pukul ${clockSpeech(s.time)}').toList(),
  );

  String _editNextPrompt() {
    if (_editIsDelete) return 'Yakin ingin menghapusnya? Katakan ya.';
    return 'Apa yang ingin diubah? Judul, hari, jam, pengulangan, atau selesai.';
  }

  void _editSelectTarget(ScheduleRecord target) {
    _editTarget = target;
    _editTitle = target.title;
    _editDay = target.day;
    _editAnchor = target.startDate == null
        ? null
        : DateTime.tryParse(target.startDate!);
    _editTime = parseClock(target.time);
    _editRepeat = RepeatTypeX.fromDb(target.repeatType);
    _editStage = _editIsDelete
        ? _ScheduleEditStage.deleteConfirm
        : _ScheduleEditStage.field;
    if (mounted) setState(() {});
  }

  void _editListen() {
    if (_disposed || _editStage == _ScheduleEditStage.idle || _editSubmitting) {
      return;
    }
    _scheduleEditListen(_postSpeechDelay);
  }

  void _scheduleEditListen(Duration delay) {
    _editRepromptTimer?.cancel();
    _editRepromptTimer = Timer(delay, () {
      if (_disposed ||
          _editStage == _ScheduleEditStage.idle ||
          _editSubmitting) {
        return;
      }
      if (TtsService.instance.isSpeaking ||
          listening ||
          _startingListen ||
          _speech.isListening) {
        _scheduleEditListen(const Duration(milliseconds: 300));
        return;
      }
      _editHeard = '';
      _editAnswerHandled = false;
      _beginListen(wake: false);
    });
  }

  Future<void> _editAskCurrent() async {
    switch (_editStage) {
      case _ScheduleEditStage.pickName:
        return _speak(
          'Sebutkan nama jadwal yang ingin di'
          '${_editIsDelete ? 'hapus' : 'ubah'}.',
          then: _editListen,
        );
      case _ScheduleEditStage.singleConfirm:
        return _editAskSingleConfirm();
      case _ScheduleEditStage.field:
        return _speak(
          'Apa yang ingin diubah? Judul, hari, jam, pengulangan, atau selesai.',
          then: _editListen,
        );
      case _ScheduleEditStage.title:
        return _speak('Judul baru apa?', then: _editListen);
      case _ScheduleEditStage.day:
        return _speak(
          'Kapan jadwalnya? Sebutkan hari atau tanggal.',
          then: _editListen,
        );
      case _ScheduleEditStage.time:
        return _speak('Pukul berapa jadwalnya?', then: _editListen);
      case _ScheduleEditStage.repeat:
        return _speak(
          'Pengulangannya? Sekali saja, setiap hari, atau setiap minggu.',
          then: _editListen,
        );
      case _ScheduleEditStage.confirm:
        return _editAskConfirm();
      case _ScheduleEditStage.deleteConfirm:
        return _editAskDeleteConfirm();
      case _ScheduleEditStage.idle:
        return;
    }
  }

  Future<void> _editAskSingleConfirm() async {
    await _speak(
      'Katakan ya untuk ${_editIsDelete ? 'menghapus' : 'mengubah'}, '
      'atau tidak untuk membatalkan.',
      then: _editListen,
    );
  }

  Future<void> _editAskConfirm() async {
    await _speak(
      '${_editSummary()}. Katakan ya untuk menyimpan, atau tidak untuk mengulang.',
      then: _editListen,
    );
  }

  Future<void> _editAskDeleteConfirm() async {
    final target = _editTarget;
    if (target == null) {
      _editReset();
      return;
    }
    await _speak(
      'Yakin ingin menghapus jadwal ${target.title} pukul '
      '${clockSpeech(target.time)}? Katakan ya untuk menghapus.',
      then: _editListen,
    );
  }

  Future<void> _onEditSpeech(String raw) async {
    if (_disposed ||
        _editSubmitting ||
        _editFetching ||
        _editAnswerHandled ||
        _editStage == _ScheduleEditStage.idle) {
      return;
    }
    final text = raw.trim();
    if (text.isEmpty) return;
    if (_looksLikePromptEcho(text)) {
      debugPrint('[ubah jadwal] abaikan gema prompt: "$text"');
      return;
    }

    if (_hasAnyPhrase(text, _cancelCreateWords)) {
      _editAnswerHandled = true;
      _editRepromptTimer?.cancel();
      _endOfSpeechTimer?.cancel();
      await _cancelEditFlow();
      return;
    }

    _editHeard = text;

    switch (_editStage) {
      case _ScheduleEditStage.pickName:
        await _editResolveName(text);
        return;

      case _ScheduleEditStage.singleConfirm:
        final yes = _hasAnyPhrase(text, _yesWords);
        final no = _hasAnyPhrase(text, _noWords);
        if (yes == no) return;
        _editAnswerHandled = true;
        _editRepromptTimer?.cancel();
        if (!yes) {
          await _cancelEditFlow();
          return;
        }
        final target = _editTarget;
        if (target == null) {
          _editReset();
          return;
        }
        _editSelectTarget(target);
        await _speak(_editNextPrompt(), then: _editListen);
        return;

      case _ScheduleEditStage.field:
        if (_hasAnyPhrase(text, _editDoneWords)) {
          _editAnswerHandled = true;
          _editRepromptTimer?.cancel();
          _editStage = _ScheduleEditStage.confirm;
          await _editAskConfirm();
          return;
        }
        if (_hasAnyPhrase(text, _editFieldTitleWords)) {
          _editAnswerHandled = true;
          _editRepromptTimer?.cancel();
          _editStage = _ScheduleEditStage.title;
          await _speak('Judul baru apa?', then: _editListen);
          return;
        }
        if (_hasAnyPhrase(text, _editFieldDayWords)) {
          _editAnswerHandled = true;
          _editRepromptTimer?.cancel();
          _editStage = _ScheduleEditStage.day;
          await _speak(
            'Kapan jadwalnya? Sebutkan hari atau tanggal.',
            then: _editListen,
          );
          return;
        }
        if (_hasAnyPhrase(text, _editFieldTimeWords)) {
          _editAnswerHandled = true;
          _editRepromptTimer?.cancel();
          _editStage = _ScheduleEditStage.time;
          await _speak('Pukul berapa jadwalnya?', then: _editListen);
          return;
        }
        if (_hasAnyPhrase(text, _editFieldRepeatWords)) {
          _editAnswerHandled = true;
          _editRepromptTimer?.cancel();
          _editStage = _ScheduleEditStage.repeat;
          await _speak(
            'Pengulangannya? Sekali saja, setiap hari, atau setiap minggu.',
            then: _editListen,
          );
          return;
        }
        return;

      case _ScheduleEditStage.title:
        _editAnswerHandled = true;
        _editRepromptTimer?.cancel();
        _editTitle = text;
        _editStage = _ScheduleEditStage.field;
        await _speak(
          'Judul diubah menjadi $text. Ada lagi?',
          then: _editListen,
        );
        return;

      case _ScheduleEditStage.day:
        final day = parseDayName(text);
        final date = parseSpokenDate(text);
        if (day == null && date == null) return;
        _editAnswerHandled = true;
        _editRepromptTimer?.cancel();
        if (day != null) {
          _editDay = day;
          _editAnchor = nextWeekday(dayFull.indexOf(day) + 1);
        } else if (date != null) {
          _editAnchor = date;
          _editDay = dayFull[date.weekday - 1];
        }
        _editStage = _ScheduleEditStage.field;
        await _speak(
          'Hari diubah. Ada lagi yang ingin diubah?',
          then: _editListen,
        );
        return;

      case _ScheduleEditStage.time:
        final t = parseClock(text);
        if (t == null) return;
        _editAnswerHandled = true;
        _editRepromptTimer?.cancel();
        _editTime = t;
        _editStage = _ScheduleEditStage.field;
        await _speak(
          'Jam diubah menjadi ${clockSpeech(formatTime(t))}. Ada lagi?',
          then: _editListen,
        );
        return;

      case _ScheduleEditStage.repeat:
        final r = parseRepeat(text);
        if (r == null) return;
        _editAnswerHandled = true;
        _editRepromptTimer?.cancel();
        _editRepeat = r;
        _editStage = _ScheduleEditStage.field;
        await _speak('Pengulangan diubah. Ada lagi?', then: _editListen);
        return;

      case _ScheduleEditStage.confirm:
        final yes = _hasAnyPhrase(text, _yesWords);
        final no = _hasAnyPhrase(text, _noWords);
        if (yes == no) return;
        _editAnswerHandled = true;
        _editRepromptTimer?.cancel();
        if (yes) {
          await _editSave();
        } else {
          _editStage = _ScheduleEditStage.field;
          await _editAskCurrent();
        }
        return;

      case _ScheduleEditStage.deleteConfirm:
        final yes = _hasAnyPhrase(text, _yesWords);
        final no = _hasAnyPhrase(text, _noWords);
        if (yes == no) return;
        _editAnswerHandled = true;
        _editRepromptTimer?.cancel();
        if (yes) {
          await _editDelete();
        } else {
          await _cancelEditFlow();
        }
        return;

      case _ScheduleEditStage.idle:
        return;
    }
  }

  Future<void> _editResolveName(String name) async {
    final match = matchScheduleName(
      _editItems.map((s) => s.title).toList(),
      name,
    );
    final roster = _editRosterSpeech();

    switch (match.kind) {
      case ScheduleNameMatch.unique:
        _editAnswerHandled = true;
        _editRepromptTimer?.cancel();
        final target = _editItems[match.index];
        _editSelectTarget(target);
        await _speak(
          'Jadwal ${target.title} dipilih. ${_editNextPrompt()}',
          then: _editListen,
        );
      case ScheduleNameMatch.none:
        await _speak(
          'Tidak ada jadwal bernama $name. $roster Sebutkan lebih lengkap.',
          then: _editListen,
        );
      case ScheduleNameMatch.ambiguous:
        await _speak(
          'Ada beberapa jadwal yang cocok. $roster Sebutkan lebih lengkap.',
          then: _editListen,
        );
    }
  }

  String _editSummary() {
    final parts = <String>[
      'Jadwal ${_editTitle.isNotEmpty ? _editTitle : (_editTarget?.title ?? '')}',
    ];
    final t = _editTime;
    if (t != null) parts.add('pukul ${clockSpeech(formatTime(t))}');
    final repeat =
        _editRepeat ??
        (_editTarget == null
            ? null
            : RepeatTypeX.fromDb(_editTarget!.repeatType));
    if (repeat != null) parts.add(_editRepeatSpeech(repeat));
    final anchor =
        _editAnchor ??
        (_editTarget?.startDate == null
            ? null
            : DateTime.tryParse(_editTarget!.startDate!));
    if (anchor != null) {
      parts.add(
        'mulai ${dayFull[anchor.weekday - 1]}, ${anchor.day} '
        '${monthAbbr[anchor.month - 1]} ${anchor.year}',
      );
    }
    return parts.join(', ');
  }

  String _editRepeatSpeech(RepeatType repeat) {
    switch (repeat) {
      case RepeatType.daily:
        return 'setiap hari';
      case RepeatType.weekly:
        return 'setiap minggu';
      case RepeatType.once:
        return 'sekali saja';
    }
  }

  Future<void> _editSave() async {
    final target = _editTarget;
    if (target == null) {
      _editReset();
      return;
    }
    _editSubmitting = true;
    try {
      final repeat = _editRepeat ?? RepeatTypeX.fromDb(target.repeatType);
      final title = _editTitle.trim().isEmpty
          ? target.title
          : _editTitle.trim();
      final time = _editTime == null ? target.time : formatTime(_editTime!);

      DateTime? anchor = _editAnchor;
      if (repeat == RepeatType.weekly) {
        final day = _editDay ?? target.day;
        if (day != null) {
          final idx = dayFull.indexOf(day);
          if (idx >= 0) anchor = nextWeekday(idx + 1);
        }
      }
      anchor ??= target.startDate == null
          ? null
          : DateTime.tryParse(target.startDate!);
      anchor ??= dateOnly(DateTime.now());

      await ScheduleService.updateOwn(
        scheduleId: target.id,
        title: title,
        time: time,
        repeatType: repeat.dbLabel,
        day: _editDay,
        startDate: anchor,
        reminderMinutes: target.reminderMinutes,
      );
      _editReset();
      await _speak('Jadwal $title berhasil diubah.', then: _resumeWake);
    } catch (e) {
      _editReset();
      await _speak(
        'Gagal mengubah jadwal. ${_friendlyError(e)}',
        then: _resumeWake,
      );
    }
  }

  Future<void> _editDelete() async {
    final target = _editTarget;
    if (target == null) {
      _editReset();
      return;
    }
    _editSubmitting = true;
    try {
      await ScheduleService.deleteOwn(target.id);
      final title = target.title;
      _editReset();
      await _speak('Jadwal $title dihapus.', then: _resumeWake);
    } catch (e) {
      _editReset();
      await _speak(
        'Gagal menghapus jadwal. ${_friendlyError(e)}',
        then: _resumeWake,
      );
    }
  }

  Future<void> _cancelEditFlow() async {
    _editReset();
    await _speak('Baik, dibatalkan.', then: _resumeWake);
  }

  void _editReset() {
    _editRepromptTimer?.cancel();
    _editStage = _ScheduleEditStage.idle;
    _editIsDelete = false;
    _editItems = const [];
    _editTarget = null;
    _editTitle = '';
    _editDay = null;
    _editAnchor = null;
    _editTime = null;
    _editRepeat = null;
    _editSubmitting = false;
    _editFetching = false;
    _editHeard = '';
    _editAnswerHandled = false;
    if (mounted) setState(() {});
  }

  Future<void> _handleEditSpeechEnded() async {
    if (_disposed || _editStage == _ScheduleEditStage.idle) return;
    if (_editAnswerHandled) return;

    if (_editHeard.isNotEmpty) {
      await _onEditSpeech(_editHeard);
      if (_editAnswerHandled) return;
    }
    if (_editSubmitting || _editFetching) return;
    _editRepromptTimer?.cancel();
    await _editAskCurrent();
  }

  Future<void> _greet() async {
    if (_greeted || !mounted) return;
    _greeted = true;
    if (MediaQuery.of(context).accessibleNavigation) {
      _resumeWake();
      return;
    }
    await _speak(
      'Halo, selamat datang di ALICE. Tekan tombol mikrofon lalu ucapkan pertanyaan Anda. '
      'Anda bisa bertanya tentang waktu, tanggal, cuaca, lokasi, baterai, atau jadwal Anda. '
      'Untuk jadwal, coba ucapkan: apa saja jadwal saya, jadwal saya hari ini, '
      'atau detail jadwal diikuti nama jadwalnya. '
      'Ucapkan bantuan untuk keterangan lain, dan ucapkan keluar untuk mengakhiri sesi.',
      then: _resumeWake,
    );
  }

  Future<void> _initSpeech() async {
    try {
      final available = await _speech.initialize(
        debugLogging: true,
        onStatus: _onSpeechStatus,
        onError: (error) {
          if (_disposed) return;
          debugPrint('Speech error: ${error.errorMsg}');
          _touchAudio();
          _endOfSpeechTimer?.cancel();
          final fromWake = _lastSessionWasWake;
          _listeningWake = false;
          if (mounted && listening) setState(() => listening = false);
          if (fromWake) {
            if (_wakeActive && !TtsService.instance.isSpeaking && !processing) {
              final infra = _isSpeechInfraError(error.errorMsg);
              _scheduleWakeRestart(
                delay: infra
                    ? const Duration(milliseconds: 2500)
                    : const Duration(milliseconds: 1200),
              );
            }
          } else if (_editStage != _ScheduleEditStage.idle) {
            // Alur ubah/hapus jadwal aktif: coba pakai ucapan yang sempat
            // tertangkap dulu sebelum menyerah dan mengulang pertanyaan.
            _handleEditSpeechEnded();
          } else if (_createStage != _ScheduleCreateStage.idle) {
            // Alur "buat jadwal" aktif: coba pakai ucapan yang sempat
            // tertangkap dulu sebelum menyerah dan mengulang pertanyaan.
            _handleCreateSpeechEnded();
          } else if (_requestStage != _RequestStage.idle) {
            // Dialog permintaan aktif: coba pakai ucapan yang sempat
            // tertangkap dulu sebelum menyerah dan mengulang pertanyaan.
            _handleRequestSpeechEnded(errorCode: error.errorMsg);
          } else {
            if (_isSpeechInfraError(error.errorMsg)) {
              _handleCommandFailure();
            } else {
              _handleCommandNoMatch();
            }
          }
        },
      );
      if (!mounted) return;
      setState(() => _speechAvailable = available);
      if (available && !_localeResolved) {
        _speechLocale = await _pickLocale();
        _localeResolved = true;
      }
      debugPrint(
        'Speech init: available = $available, wakeActive = $_wakeActive',
      );
      if (available && _wakeActive) _scheduleWakeRestart();
    } catch (_) {
      debugPrint('Speech init: error');
      if (mounted) setState(() => _speechAvailable = false);
    }
  }

  bool _isSpeechInfraError(String code) =>
      code == 'error_server_disconnected' ||
      code == 'error_network' ||
      code == 'error_busy' ||
      code == 'error_client';

  Future<void> _handleCommandFailure() async {
    if (_disposed || _loggingOut) return;
    _noMatchRetries = 0;
    if (_editStage != _ScheduleEditStage.idle) {
      await _speak(
        'Pengenalan suara sedang bermasalah. Silakan coba lagi.',
        then: _editListen,
      );
      return;
    }
    if (_createStage != _ScheduleCreateStage.idle) {
      await _speak(
        'Pengenalan suara sedang bermasalah. Silakan coba lagi.',
        then: _createListen,
      );
      return;
    }
    if (_requestStage != _RequestStage.idle) {
      await _speak(
        'Pengenalan suara sedang bermasalah. Silakan katakan setuju atau tolak.',
        then: _listenForRequestAnswer,
      );
      return;
    }
    await _speak(
      'Pengenalan suara sedang bermasalah. Silakan coba lagi sebentar lagi.',
      then: _resumeWake,
    );
  }

  void _onSpeechStatus(String status) {
    if (_disposed) return;
    if (status == 'listening') {
      // Mikrofon benar-benar sudah aktif: bunyi klik sebagai tanda
      // "silakan bicara".
      if (!_listeningWake && listening) {
        unawaited(SystemSound.play(SystemSoundType.click));
      }
      return;
    }
    if (status != 'done' && status != 'notListening') return;
    debugPrint('Speech status: $status');
    _touchAudio();
    _endOfSpeechTimer?.cancel();
    final wasCommandListening = !_listeningWake && listening;
    _listeningWake = false;
    if (mounted && wasCommandListening) setState(() => listening = false);
    if (TtsService.instance.isSpeaking || processing) return;

    // CATATAN: status konfirmasi keluar sengaja TIDAK direset di sini.
    // Status "done/notListening" juga dikirim oleh setiap `_speech.cancel()`
    // (yang dipanggil tepat sebelum pertanyaan konfirmasi dibacakan), jadi
    // dulu penanda konfirmasi ikut terhapus dan jawaban "ya" malah dianggap
    // pertanyaan biasa. Kalau pengguna diam, error "no match" dari recognizer
    // yang membatalkan konfirmasi (lihat [_handleCommandNoMatch]).

    if (_editStage != _ScheduleEditStage.idle) {
      // Alur ubah/hapus jadwal aktif: pakai ucapan terakhir kalau sah, atau
      // ulangi pertanyaan tahap itu.
      _handleEditSpeechEnded();
      return;
    }
    if (_createStage != _ScheduleCreateStage.idle) {
      // Alur "buat jadwal" aktif: pakai ucapan terakhir kalau memang memuat
      // jawaban yang sah; kalau tidak, ulangi pertanyaan tahap itu.
      _handleCreateSpeechEnded();
      return;
    }
    if (_requestStage != _RequestStage.idle) {
      // Dialog permintaan aktif: pakai ucapan terakhir kalau memang memuat
      // pilihan; kalau tidak, dengarkan lagi (tombol tetap bisa dipakai).
      _handleRequestSpeechEnded();
      return;
    }
    if (_wakeActive) _scheduleWakeRestart();
  }

  /// Dipanggil setiap status TTS berubah.
  ///
  /// Tidak ada getaran di sini: getaran sekarang hanya aktif saat PENGGUNA
  /// berbicara (lihat [_hapticForUserSpeech]), bukan saat ALICE berbicara.
  void _onSpeakingChanged() {
    if (_disposed || _loggingOut) return;
    if (TtsService.instance.isSpeaking) {
      _listeningWake = false;
      _listenTimer?.cancel();
      _endOfSpeechTimer?.cancel();
      _speech.cancel();
      if (mounted && listening) setState(() => listening = false);
      return;
    }

    _touchAudio();
    final action = _afterSpeak;
    _afterSpeak = null;
    if (action != null) {
      action();
    } else if (_wakeActive) {
      _scheduleWakeRestart();
    }

    // Setelah semua ucapan selesai, bacakan pesan sistem yang sempat
    // ditunda karena dialog permintaan atau ucapan lain sedang berjalan.
    _maybeAnnouncePendingWeather();
  }

  /// Getaran singkat selama pengguna berbicara.
  ///
  /// Dipicu dari dua sumber, supaya tetap terasa walaupun recognizer jarang
  /// mengirim hasil sementara:
  ///   1. level suara mikrofon ([_onSoundLevel]), terus-menerus selama
  ///      pengguna bersuara;
  ///   2. kata baru yang tertangkap ([_hapticForUserSpeech]).
  /// Keduanya dibatasi [_userSpeechHapticGap] supaya tidak bergetar rapat.
  void _pulseForUserSpeech() {
    if (_disposed ||
        _loggingOut ||
        !listening ||
        TtsService.instance.isSpeaking) {
      return;
    }
    final now = DateTime.now();
    if (now.difference(_lastUserSpeechHaptic) < _userSpeechHapticGap) return;
    _lastUserSpeechHaptic = now;
    HapticFeedback.mediumImpact();
  }

  /// Getaran saat ada kata baru yang tertangkap.
  void _hapticForUserSpeech(String words) {
    final text = words.trim();
    if (text.isEmpty || _looksLikePromptEcho(text)) return;
    _pulseForUserSpeech();
  }

  /// Dipanggil terus-menerus oleh mikrofon dengan level suara saat ini.
  /// Bergetar kalau levelnya naik jelas di atas level paling sepi sesi ini.
  void _onSoundLevel(double level) {
    if (_disposed || !listening || _listeningWake) return;

    // Catatan untuk menyetel [_voiceLevelRise]: level dicetak berkala.
    if (_levelLogCount++ % 20 == 0) {
      debugPrint(
        'Speech level: ${level.toStringAsFixed(1)} '
        '(sepi: ${_levelBaseline?.toStringAsFixed(1)})',
      );
    }

    final base = _levelBaseline;
    if (base == null || level < base) {
      _levelBaseline = level;
      return;
    }
    if (level - base >= _voiceLevelRise) _pulseForUserSpeech();
  }

  void _touchAudio() => _lastAudioActivity = DateTime.now();

  /// Mematikan mikrofon sendiri kalau pengguna sudah berhenti bicara.
  ///
  /// Dipanggil tiap ada hasil (sementara/final). Selama kata terus bertambah,
  /// timer diulang. Begitu tidak ada kata baru selama [_endOfSpeechSilence],
  /// mikrofon dihentikan dan hasil dikirim, tanpa menunggu recognizer
  /// menutup sesi sendiri.
  void _armEndOfSpeechTimer(String words, bool isFinal) {
    _endOfSpeechTimer?.cancel();
    if (isFinal || words.trim().isEmpty) return;
    _endOfSpeechTimer = Timer(_endOfSpeechSilence, () {
      if (_disposed || _loggingOut || !_speech.isListening) return;
      debugPrint('Speech: tidak ada kata baru, hentikan mendengar');
      if (mounted && listening) setState(() => listening = false);
      _speech.stop();

      // Recognizer di sebagian HP tidak mengirim hasil final setelah stop().
      // Pakai kalimat sementara terakhir sebagai pertanyaan, supaya tidak hilang.
      // Dialog permintaan tautan punya jalurnya sendiri (_onRequestSpeech).
      if (_editStage != _ScheduleEditStage.idle) {
        _onEditSpeech(words);
      } else if (_createStage != _ScheduleCreateStage.idle) {
        _onCreateSpeech(words);
      } else if (_requestStage == _RequestStage.idle) {
        _handleFinal(words);
      }
    });
  }

  Future<void> _speak(String text, {VoidCallback? then}) async {
    // Disimpan supaya hasil pengenalan yang sebenarnya gema suara TTS
    // perangkat sendiri bisa dibuang (lihat [_looksLikePromptEcho]).
    _lastSpokenPrompt = text;
    _afterSpeak = then;

    // Kalau pembaca layar sistem (TalkBack) aktif, beri jeda dulu supaya
    // suaranya tidak bertumpuk dengan pengumuman TalkBack.
    if (MediaQuery.of(context).accessibleNavigation) {
      await Future<void>.delayed(_talkBackGuardDelay);
    }

    await TtsService.instance.speak(text);
  }

  Future<String?> _pickLocale() async {
    try {
      final locales = await _speech.locales();
      for (final locale in locales) {
        final id = locale.localeId.toLowerCase().replaceAll('-', '_');
        if (id == 'id_id' ||
            id == 'in_id' ||
            id.startsWith('id_') ||
            id.startsWith('in_')) {
          return locale.localeId;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _beginListen({required bool wake}) async {
    if (!_speechAvailable ||
        AlarmJadwal.aktif.value ||
        _startingListen ||
        _disposed ||
        _loggingOut ||
        TtsService.instance.isSpeaking) {
      debugPrint(
        'Speech beginListen($wake): skipped (available=$_speechAvailable, '
        'starting=$_startingListen, disposed=$_disposed, '
        'speaking=${TtsService.instance.isSpeaking})',
      );
      return;
    }
    if (_speech.isListening) {
      if (_listeningWake && !wake) {
        // Pengguna menekan tombol mic saat sesi "wake" masih berjalan:
        // hentikan sesi wake supaya sesi perintah bisa langsung mulai.
        debugPrint('Speech beginListen(false): menghentikan sesi wake');
        await _speech.cancel();
        _listeningWake = false;
      } else {
        debugPrint(
          'Speech beginListen($wake): still listening, retrying later',
        );
        _scheduleListenRetry(wake: wake);
        return;
      }
    }
    _startingListen = true;
    try {
      // Tampilan langsung berubah (mikrofon merah + satu getaran) begitu
      // tombol ditekan, tanpa menunggu mikrofon siap. Bunyi klik menyusul
      // saat mikrofon benar-benar aktif (lihat status 'listening').
      _lastSessionWasWake = wake;
      _listeningWake = wake;
      if (!wake && mounted) {
        setState(() => listening = true);
        HapticFeedback.mediumImpact();
      }
      await _waitMicReleased();
      if (!_localeResolved) {
        _speechLocale = await _pickLocale();
        _localeResolved = true;
      }
      final locale = _speechLocale;
      _levelBaseline = null;
      debugPrint('Speech beginListen($wake): starting, locale=$locale');
      if (_disposed || _loggingOut) return;
      await _speech.listen(
        listenOptions: stt.SpeechListenOptions(
          localeId: locale,
          listenFor: wake ? _wakeListenFor : _commandListenFor,
          pauseFor: wake ? _wakePauseFor : _commandPauseFor,
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.confirmation,
        ),
        onSoundLevelChange: _onSoundLevel,
        onResult: (result) {
          if (_disposed) return;
          debugPrint(
            'Speech recognized: "${result.recognizedWords}" '
            'final=${result.finalResult}',
          );
          if (wake) {
            _maybeWake(result.recognizedWords, result.finalResult);
            return;
          }

          // Pengguna sedang berbicara: bergetar, dan pantau kapan berhenti.
          _hapticForUserSpeech(result.recognizedWords);
          _armEndOfSpeechTimer(result.recognizedWords, result.finalResult);

          if (_editStage != _ScheduleEditStage.idle) {
            // Alur ubah/hapus jadwal: pakai juga hasil sementara.
            _onEditSpeech(result.recognizedWords);
          } else if (_createStage != _ScheduleCreateStage.idle) {
            // Alur buat jadwal: pakai juga hasil sementara.
            _onCreateSpeech(result.recognizedWords);
          } else if (_requestStage != _RequestStage.idle) {
            // Dialog permintaan: pakai juga hasil sementara, karena jawaban
            // pendek seperti "ya" sering tidak pernah menjadi hasil final.
            _onRequestSpeech(result.recognizedWords);
          } else if (result.finalResult) {
            final text = result.recognizedWords.trim();
            if (text.isEmpty) {
              _handleCommandNoMatch();
            } else {
              _handleFinal(text);
            }
          }
        },
      );
      _listenTimer?.cancel();
      final hardTimeout = wake ? _wakeHardTimeout : _commandHardTimeout;
      _listenTimer = Timer(hardTimeout, () {
        if (_disposed) return;

        debugPrint('Speech hard timeout ($wake): forcing stop');

        if (_speech.isListening) {
          if (wake) _listeningWake = false;
          if (mounted && listening) {
            setState(() => listening = false);
          }
          _speech.stop();
        }

        // Pastikan popup tetap memberikan respons ketika pengguna diam.
        if (!wake && _requestStage != _RequestStage.idle) {
          Future<void>.delayed(const Duration(milliseconds: 300), () {
            if (_disposed ||
                _requestStage == _RequestStage.idle ||
                _requestAnswerHandled) {
              return;
            }

            _handleRequestSpeechEnded();
          });
        }
      });
    } catch (error) {
      debugPrint('Speech listen error: $error');
      _listeningWake = false;
      if (mounted && listening) setState(() => listening = false);
      if (wake) {
        _scheduleWakeRestart(delay: const Duration(milliseconds: 1200));
      } else {
        _handleCommandFailure();
      }
    } finally {
      _startingListen = false;
    }
  }

  Future<void> _waitMicReleased() async {
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (_speech.isListening && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    // Jeda hanya sisa waktu sejak aktivitas audio terakhir. Kalau sudah
    // lama sepi (mis. pengguna baru menekan tombol), langsung lanjut.
    final remaining =
        _micSettleDelay - DateTime.now().difference(_lastAudioActivity);
    if (remaining > Duration.zero) await Future<void>.delayed(remaining);
  }

  void _scheduleListenRetry({required bool wake, int attempts = 0}) {
    if (_disposed || TtsService.instance.isSpeaking) return;
    if (attempts >= 5) {
      debugPrint('Speech listenRetry: give up after 5 attempts');
      return;
    }
    _wakeRestartTimer?.cancel();
    _wakeRestartTimer = Timer(const Duration(milliseconds: 500), () {
      if (_disposed || TtsService.instance.isSpeaking) return;
      if (_startingListen || _speech.isListening) {
        _scheduleListenRetry(wake: wake, attempts: attempts + 1);
        return;
      }
      if (wake) {
        if (_wakeActive && !listening) _beginListen(wake: true);
      } else {
        _beginListen(wake: false);
      }
    });
  }

  void _scheduleWakeRestart({
    Duration delay = const Duration(milliseconds: 500),
  }) {
    if (_disposed ||
        !_wakeEnabled ||
        !_wakeActive ||
        listening ||
        TtsService.instance.isSpeaking) {
      return;
    }
    _wakeRestartTimer?.cancel();
    _wakeRestartTimer = Timer(delay, () {
      if (_disposed ||
          !_wakeActive ||
          listening ||
          TtsService.instance.isSpeaking ||
          _startingListen) {
        return;
      }
      _beginListen(wake: true);
    });
  }

  void _resumeWake() {
    if (_disposed) return;
    _wakeActive = _wakeEnabled;
    _listeningWake = false;
    if (_wakeEnabled) _scheduleWakeRestart();
    _maybeAnnouncePendingWeather();
    _maybeAnnouncePendingReminder();
  }

  void _listenForCommand() {
    if (_disposed || _loggingOut) return;
    _wakeActive = true;
    _beginListen(wake: false);
  }

  Future<void> _handleCommandNoMatch() async {
    if (_disposed || _loggingOut) return;
    if (_awaitingLogoutConfirmation) {
      _awaitingLogoutConfirmation = false;
      _resumeWake();
      return;
    }
    if (_editStage != _ScheduleEditStage.idle) {
      await _editAskCurrent();
      return;
    }
    if (_createStage != _ScheduleCreateStage.idle) {
      await _createAskCurrent();
      return;
    }
    if (_requestStage != _RequestStage.idle) {
      await _repeatUnclearAnswer();
      return;
    }
    if (_wokeByVoice) {
      _wokeByVoice = false;
      HapticFeedback.lightImpact();
      _resumeWake();
      return;
    }
    if (mounted) setState(() => _lastResponseUnrecognized = true);
    if (_noMatchRetries < _maxNoMatchRetries) {
      _noMatchRetries++;
      HapticFeedback.heavyImpact();
      await _speak(
        'Maaf, saya tidak mendengar dengan jelas. Silakan ucapkan ulang. '
        'Kalau perlu, ucapkan bantuan untuk tahu apa saja yang bisa saya lakukan.',
        then: _listenForCommand,
      );
      return;
    }
    _noMatchRetries = 0;
    await _speak(
      'Saya belum mendengar ucapan Anda. Silakan tekan tombol mikrofon lalu ucapkan pertanyaan Anda. '
      'Anda bisa bertanya tentang waktu, tanggal, cuaca, lokasi, baterai, atau jadwal. '
      'Ucapkan bantuan untuk keterangan lebih lanjut.',
      then: _resumeWake,
    );
  }

  Future<void> _loadUserName() async {
    final prefs = await SharedPreferences.getInstance();
    _userName = (prefs.getString('user_name') ?? '').trim();
  }

  /// Sapaan memakai nama depan saja ...
  String _wakeGreeting() {
    final first = _userName.split(RegExp(r'\s+')).first;
    if (first.isEmpty || first.contains('@')) {
      return 'Iya, ada yang bisa saya bantu?';
    }
    return 'Iya $first, ada yang bisa saya bantu?';
  }

  void _maybeWake(String text, bool isFinal) {
    if (!_wakeActive || _disposed) return;
    final normalized = _normalize(text);

    if (normalized.split(' ').length > 5) return;
    final match =
        _wakePattern.firstMatch(normalized) ??
        _bareNamePattern.firstMatch(normalized);
    if (match == null) return;

    // Ada perintah di belakang "Hi Alice" tapi ucapan belum selesai:
    // tunggu hasil final supaya perintahnya tidak terpotong.
    final command = normalized.substring(match.end).trim();
    if (command.isNotEmpty && !isFinal) return;

    debugPrint('Wake word terdeteksi: "$normalized"');
    _wakeActive = false;
    _listeningWake = false;
    _speech.cancel();
    HapticFeedback.heavyImpact();

    if (command.isNotEmpty) {
      _handleFinal(command);
      return;
    }

    if (mounted) setState(() => listening = true);
    _wokeByVoice = true;
    _speak(_wakeGreeting(), then: _listenForCommand);
  }

  Future<void> _toggle() async {
    if (_loggingOut) return;
    if (TtsService.instance.isSpeaking) {
      HapticFeedback.lightImpact();
      await TtsService.instance.stop();
      return;
    }
    if (listening) {
      _wakeActive = true;
      _endOfSpeechTimer?.cancel();
      await _speech.stop();
      if (mounted) setState(() => listening = false);
      _scheduleWakeRestart();
      return;
    }
    if (!_speechAvailable) {
      await _initSpeech();
      if (!_speechAvailable) {
        _showError('Pengenalan suara tidak tersedia di perangkat ini.');
        HapticFeedback.heavyImpact();
        await _speak(
          'Maaf, mikrofon tidak dapat digunakan. Periksa izin mikrofon pada pengaturan perangkat.',
          then: _resumeWake,
        );
        return;
      }
    }
    _wokeByVoice = false;
    _wakeActive = true;
    _noMatchRetries = 0;
    _wakeRestartTimer?.cancel();
    // _beginListen sudah membatalkan sesi lama dan menunggu mikrofon lepas,
    // jadi tidak perlu diulang di sini (dulu menambah jeda dua kali lipat).
    await _beginListen(wake: false);
  }

  /// True kalau [text] sama dengan ucapan final yang baru saja diproses.
  /// Recognizer Android kadang mengirim hasil final dua kali; tanpa ini
  /// "keluar" yang kedua dianggap jawaban konfirmasi dan membatalkan keluar.
  bool _isDuplicateFinal(String text) {
    final now = DateTime.now();
    final duplicate =
        text == _lastFinalText &&
        now.difference(_lastFinalAt) < const Duration(seconds: 2);
    _lastFinalText = text;
    _lastFinalAt = now;
    return duplicate;
  }

  Future<void> _handleFinal(String raw) async {
    final text = raw.trim();
    debugPrint('Final diterima: "$raw"');
    if (text.isEmpty || _disposed || _loggingOut) return;
    if (_isDuplicateFinal(text)) {
      debugPrint('Speech final ganda diabaikan: "$text"');
      return;
    }

    _wokeByVoice = false;
    _noMatchRetries = 0;
    _wakeActive = false;
    _listeningWake = false;
    _wakeRestartTimer?.cancel();
    _endOfSpeechTimer?.cancel();
    if (mounted) setState(() => listening = false);
    await _speech.cancel();

    if (_requestStage != _RequestStage.idle) {
      if (_isRepeatPopupCommand(text)) {
        await _repeatActivePopup();
        return;
      }

      await _handleRequestAnswer(text);
      return;
    }
    if (_createStage != _ScheduleCreateStage.idle) {
      if (_isRepeatPopupCommand(text)) {
        await _repeatActivePopup();
        return;
      }
      await _onCreateSpeech(text);
      return;
    }
    if (_editStage != _ScheduleEditStage.idle) {
      if (_isRepeatPopupCommand(text)) {
        await _repeatActivePopup();
        return;
      }
      await _onEditSpeech(text);
      return;
    }
    if (_hasAnyPhrase(text, _cancelCreateWords)) {
      _wakeActive = true;
      await _speak('Baik, tidak jadi.', then: _resumeWake);
      return;
    }
    if (_isEditScheduleCommand(text)) {
      final name = extractScheduleNameAfterCommand(text, _editScheduleCommands);
      await _startEditScheduleFlow(delete: false, spokenName: name);
      return;
    }
    if (_isDeleteScheduleCommand(text)) {
      final name = extractScheduleNameAfterCommand(
        text,
        _deleteScheduleCommands,
      );
      await _startEditScheduleFlow(delete: true, spokenName: name);
      return;
    }
    if (_isCreateScheduleCommand(text)) {
      await _startCreateScheduleFlow();
      return;
    }
    if (_lastWeatherAlertText != null && _isWeatherRepeatCommand(text)) {
      await _announceWeatherAlert(_lastWeatherAlertText!, showInChat: false);
      return;
    }
    if (_awaitingLogoutConfirmation) {
      await _handleLogoutConfirmation(text);
      return;
    }
    if (_isLogoutCommand(text)) {
      await _beginLogoutConfirmation(text);
      return;
    }
    await _submitQuestion(text);
  }

  bool _isLogoutCommand(String text) => _hasAnyPhrase(text, _logoutWords);

  Future<void> _beginLogoutConfirmation(String question) async {
    const prompt =
        'Apakah Anda yakin ingin keluar dari akun? Katakan ya untuk keluar, atau tidak untuk membatalkan.';
    setState(() {
      listening = false;
      _awaitingLogoutConfirmation = true;
      processing = false;
      _conversations.insert(
        0,
        _Conversation(question: question, answer: prompt),
      );
    });
    await _speech.cancel();

    if (!_speechAvailable) {
      await _handleLogoutConfirmation('ya');
      return;
    }
    await _speak(prompt, then: _listenForCommand);
  }

  Future<void> _handleLogoutConfirmation(String text) async {
    final saysNo = _hasAnyPhrase(text, _noWords);
    final saysYes = _hasAnyPhrase(text, _yesWords);
    setState(() {
      listening = false;
      _awaitingLogoutConfirmation = false;
    });

    if (saysYes && !saysNo) {
      await _performLogout();
      return;
    }

    _wakeActive = true;
    final message = saysNo
        ? 'Baik, saya batalkan. Ada lagi yang bisa saya bantu?'
        : 'Saya tidak yakin, jadi saya batalkan agar aman. Ada lagi yang bisa saya bantu?';
    if (_conversations.isNotEmpty) {
      setState(() {
        _conversations[0] = _conversations.first.copyWith(answer: message);
      });
    }
    await _speak(message, then: _resumeWake);
  }

  /// Menjalankan [action] dan menelan semua error. Dipakai pada langkah
  /// pembersihan saat keluar: kegagalan satu langkah tidak boleh
  /// menghentikan proses keluar.
  Future<void> _safely(Future<dynamic> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Sengaja diabaikan.
    }
  }

  /// Mengucapkan salam perpisahan lalu menunggu selesai (maksimal 3 detik).
  /// Sebagian mesin TTS mengembalikan Future sebelum suara selesai, jadi
  /// status "sedang bicara" ikut dipantau supaya ucapan tidak terpotong.
  Future<void> _sayGoodbye() async {
    await _safely(() => TtsService.instance.speak('Baik, sampai jumpa.'));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (TtsService.instance.isSpeaking &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    await _safely(() => TtsService.instance.stop());
  }

  Future<void> _performLogout() async {
    if (_loggingOut) return;
    _loggingOut = true;

    // Hentikan pengiriman data perangkat supaya perangkat tidak terus
    // mencoba mengirim dengan token yang sebentar lagi dihapus.
    DeviceReporter.stop();

    // Hentikan semua aktivitas lain lebih dulu.
    _wakeActive = false;
    _awaitingLogoutConfirmation = false;
    _wakeRestartTimer?.cancel();
    _listenTimer?.cancel();
    _endOfSpeechTimer?.cancel();
    _requestPollTimer?.cancel();
    _requestPollTimer = null;
    _requestRepromptTimer?.cancel();
    _afterSpeak = null;
    if (mounted && listening) setState(() => listening = false);
    await _safely(() => _speech.cancel());

    await _sayGoodbye();

    // Lepaskan HP ini dari akun dulu, selagi token sesi masih tersimpan.
    // Dibatasi 3 detik supaya keluar tidak tertahan kalau server mati.
    await _safely(
      () => NotificationService.unregisterCurrentDevice().timeout(
        const Duration(seconds: 3),
      ),
    );

    // Keluarkan akun Google/Facebook dari HP supaya login berikutnya
    // menampilkan pilihan akun lagi.
    await signOutSocialAccounts();

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('session_token') ?? '';

    for (final key in const [
      'isLoggedIn',
      'session_token',
      'user_id',
      'user_role',
      'user_name',
      'user_email',
      'user_phone',
      'user_address',
    ]) {
      await prefs.remove(key);
    }
    scheduleStore.reset();

    // Beri tahu server di latar belakang. Tidak ditunggu, supaya perpindahan
    // halaman tidak tertahan; keluar tetap berlaku di HP walau server gagal.
    if (token.isNotEmpty) {
      unawaited(
        _safely(
          () => http
              .post(
                Uri.parse('${ApiConfig.baseUrl}/api/auth/logout'),
                headers: {'Authorization': 'Bearer $token'},
              )
              .timeout(const Duration(seconds: 5)),
        ),
      );
    }

    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const RolePage()),
      (_) => false,
    );
  }

  Future<void> _submitQuestion(String question) async {
    final text = question.trim();
    if (text.isEmpty || processing) {
      debugPrint(
        'Pertanyaan diabaikan (kosong=${text.isEmpty}, processing=$processing)',
      );
      return;
    }
    debugPrint('Kirim ke server: "$text"');

    _wakeActive = false;
    _wakeRestartTimer?.cancel();
    setState(() {
      listening = false;
      processing = true;
      _lastResponseUnrecognized = false;
      _conversations.insert(0, _Conversation(question: text));
    });

    String answer;
    var unrecognized = false;
    try {
      final reply = await AssistantService.ask(text);
      debugPrint('Jawaban server: "${reply.answer}" intent=${reply.intent}');
      answer = reply.answer;
      unrecognized = reply.intent == 'fallback' || reply.intent == 'unknown';
    } catch (error) {
      debugPrint('AssistantService error: $error');
      answer = _friendlyError(error);
    }

    if (mounted) {
      setState(() {
        _conversations[0] = _conversations.first.copyWith(answer: answer);
        processing = false;
        _lastResponseUnrecognized = unrecognized;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    }
    debugPrint('Mengucapkan jawaban');
    await _speak(answer, then: _resumeWake);
  }

  String _friendlyError(Object error) {
    final text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('ClientException') ||
        text.contains('TimeoutException') ||
        text.contains('Failed host lookup') ||
        text.contains('Connection refused')) {
      return 'ALICE tidak dapat terhubung. Pastikan koneksi internet aktif, lalu coba lagi.';
    }
    return text.replaceFirst('Exception: ', '');
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _disposed = true;
    DeviceReporter.stop();
    AlarmJadwal.aktif.removeListener(_onAlarm);
    WidgetsBinding.instance.removeObserver(this);
    _requestPollTimer?.cancel();
    _requestRepromptTimer?.cancel();
    _createRepromptTimer?.cancel();
    _editRepromptTimer?.cancel();
    _pushSubscription?.cancel();
    TtsService.instance.speaking.removeListener(_onSpeakingChanged);
    _wakeRestartTimer?.cancel();
    _listenTimer?.cancel();
    _endOfSpeechTimer?.cancel();
    _speech.cancel();
    _scrollController.dispose();
    TtsService.instance.stop();
    super.dispose();
  }

  // -----------------------------------------------------------------
  //  Permintaan tautan masuk (dipantau berkala)
  // -----------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _appResumed) return;
    _appResumed = resumed;
    if (resumed) {
      if (!_loggingOut) {
        _startRequestPolling();
        unawaited(_checkReadiness());
        DeviceReporter.triggerNow();
      }
    } else {
      // Berhenti memeriksa saat aplikasi tidak di depan, supaya tidak
      // membuang kuota saat tunanetra pindah ke aplikasi lain.
      _requestPollTimer?.cancel();
      _requestPollTimer = null;
    }
  }

  void _startRequestPolling() {
    _requestPollTimer?.cancel();
    _requestPollTimer = Timer.periodic(
      _requestPollInterval,
      (_) => _checkIncomingRequest(),
    );
    // Jangan tunggu satu interval penuh untuk pemeriksaan pertama.
    _checkIncomingRequest();
  }

  /// Mengambil permintaan tautan dan jadwal yang masih menunggu.
  /// Permintaan tautan diprioritaskan; setelah selesai, pemeriksaan berkala
  /// berikutnya akan menampilkan permintaan jadwal yang masih tertunda.
  Future<void> _checkIncomingRequest() async {
    if (_disposed || _loggingOut || _requestCheckInFlight || !_appResumed) {
      return;
    }
    if (_requestStage != _RequestStage.idle) return;
    if (AlarmJadwal.aktif.value) return;
    _requestCheckInFlight = true;
    try {
      final linkRequests = await IncomingRequestService.fetchIncoming();
      if (_disposed || _loggingOut) return;

      List<ScheduleRequestRecord> scheduleRequests = [];
      try {
        scheduleRequests = await ScheduleService.fetchIncoming();
      } catch (error) {
        // Kegagalan endpoint jadwal tidak boleh menghalangi permintaan tautan.
        debugPrint('[jadwal] gagal memeriksa permintaan: $error');
      }
      if (_disposed || _loggingOut) return;

      final linkPending = linkRequests.isEmpty ? null : linkRequests.first;
      final schedulePending = scheduleRequests.isEmpty
          ? null
          : scheduleRequests.first;

      if (linkPending != null) {
        if (_incomingRequest?.id == linkPending.id &&
            _incomingSchedule == null) {
          return;
        }
        setState(() {
          _incomingRequest = linkPending;
          _incomingSchedule = null;
        });
        debugPrint(
          '[permintaan] tautan dari ${linkPending.companionName} '
          '(id=${linkPending.id})',
        );
        await _startRequestFlow(linkPending);
        return;
      }

      if (schedulePending != null) {
        if (_incomingSchedule?.id == schedulePending.id &&
            _incomingRequest == null) {
          return;
        }
        setState(() {
          _incomingRequest = null;
          _incomingSchedule = schedulePending;
        });
        debugPrint(
          '[permintaan] jadwal dari ${schedulePending.companionName} '
          '(id=${schedulePending.id}, action=${schedulePending.action})',
        );
        await _startRequestFlow(schedulePending);
        return;
      }

      if (_incomingRequest != null || _incomingSchedule != null) {
        setState(() {
          _incomingRequest = null;
          _incomingSchedule = null;
        });
      }
    } catch (error) {
      debugPrint('[permintaan] gagal memeriksa: $error');
    } finally {
      _requestCheckInFlight = false;
    }
  }

  // -----------------------------------------------------------------
  //  Dialog permintaan tautan: pertanyaan pertama (setuju / tolak)
  // -----------------------------------------------------------------

  Future<void> _startRequestFlow(Object request) async {
    if (_disposed || _loggingOut || _requestStage != _RequestStage.idle) return;

    // Hentikan aktivitas suara yang sedang berjalan supaya dialog bisa
    // memakai mikrofon dan pengeras suara tanpa tabrakan.
    _wakeActive = false;
    _wakeRestartTimer?.cancel();
    _listenTimer?.cancel();
    _requestRepromptTimer?.cancel();
    _afterSpeak = null;
    await _speech.cancel();
    if (!mounted) return;

    setState(() {
      _requestStage = _RequestStage.decide;
      _requestAccept = null;
      _requestSubmitting = false;
      _lastRequestHeard = '';
      _requestAnswerHandled = false;
      listening = false;
      processing = false;
    });
    HapticFeedback.heavyImpact();
    await _askRequestDecision();
  }

  String get _activeCompanionName =>
      _incomingSchedule?.companionName ??
      _incomingRequest?.companionName ??
      'pendamping';

  String? get _activeScheduleSummary {
    final request = _incomingSchedule;
    if (request == null) return null;

    final action = _scheduleActionLabel(request.action);
    final title = (request.title ?? '').trim();

    final lines = <String>[
      'Permintaan $action jadwal',
      'Nama jadwal: ${title.isEmpty ? 'Tidak tersedia' : title}',
    ];

    final description = (request.description ?? '').trim();

    if (description.isNotEmpty) {
      lines.add('Keterangan: $description');
    }

    final time = (request.time ?? '').trim();
    if (time.isNotEmpty) {
      lines.add('Waktu: $time');
    }

    final day = (request.day ?? '').trim();
    if (day.isNotEmpty) {
      lines.add('Hari: $day');
    }

    final startDate = (request.startDate ?? '').trim();
    if (startDate.isNotEmpty) {
      lines.add('Tanggal mulai: $startDate');
    }

    final repeat = _scheduleRepeatSpeech(request.repeatType ?? '');
    if (repeat.isNotEmpty) {
      lines.add('Pengulangan: $repeat');
    }

    final reminder = request.reminderMinutes ?? 0;
    if (reminder > 0) {
      lines.add('Pengingat: $reminder menit sebelum jadwal dimulai');
    }

    return lines.join('\n');
  }

  String _scheduleActionLabel(String action) {
    switch (action.toLowerCase()) {
      case 'add':
      case 'create':
      case 'tambah':
        return 'penambahan';
      case 'edit':
      case 'update':
      case 'ubah':
        return 'perubahan';
      case 'delete':
      case 'remove':
      case 'hapus':
        return 'penghapusan';
      default:
        return 'pengajuan';
    }
  }

  String _scheduleActionInstruction(String action) {
    switch (action.toLowerCase()) {
      case 'add':
      case 'create':
      case 'tambah':
        return 'menambahkan';
      case 'edit':
      case 'update':
      case 'ubah':
        return 'mengubah';
      case 'delete':
      case 'remove':
      case 'hapus':
        return 'menghapus';
      default:
        return 'mengajukan';
    }
  }

  String _scheduleRepeatSpeech(String repeatType) {
    switch (repeatType.toLowerCase()) {
      case 'daily':
      case 'every_day':
      case 'harian':
        return 'setiap hari';
      case 'weekly':
      case 'every_week':
      case 'mingguan':
        return 'setiap minggu';
      case 'monthly':
      case 'every_month':
      case 'bulanan':
        return 'setiap bulan';
      case 'none':
      case 'never':
      case 'once':
      case 'tidak_berulang':
      case '':
        return 'tidak berulang';
      default:
        return repeatType;
    }
  }

  String _scheduleSpeech(ScheduleRequestRecord request) {
    final action = _scheduleActionLabel(request.action);
    final instruction = _scheduleActionInstruction(request.action);

    final titleValue = (request.title ?? '').trim();
    final title = titleValue.isEmpty
        ? 'jadwal yang sudah tersimpan'
        : 'jadwal $titleValue';

    if (action == 'penghapusan') {
      return '${request.companionName} mengajukan permintaan '
          '$action jadwal. '
          '${request.companionName} ingin $instruction $title. '
          'Katakan setuju untuk menyetujui penghapusan, '
          'atau tolak untuk menolak.';
    }

    final parts = <String>[
      '${request.companionName} mengajukan permintaan $action jadwal. '
          '${request.companionName} ingin $instruction $title',
    ];

    final time = (request.time ?? '').trim();
    if (time.isNotEmpty) parts.add('pukul $time');

    final day = (request.day ?? '').trim();
    if (day.isNotEmpty) parts.add('hari $day');

    final startDate = (request.startDate ?? '').trim();
    if (startDate.isNotEmpty) {
      parts.add('mulai tanggal $startDate');
    }

    final repeat = _scheduleRepeatSpeech(request.repeatType ?? '');
    if (repeat.isNotEmpty) parts.add('pengulangan $repeat');

    final reminderMinutes = request.reminderMinutes ?? 0;
    if (reminderMinutes > 0) {
      parts.add('pengingat $reminderMinutes menit sebelum jadwal dimulai');
    }

    return '${parts.join(', ')}. '
        'Katakan setuju untuk menerima, atau tolak untuk menolak.';
  }

  Future<void> _askRequestDecision() async {
    if (_disposed) return;

    final schedule = _incomingSchedule;
    final prompt = schedule != null
        ? _scheduleSpeech(schedule)
        : _incomingRequest == null
        ? ''
        : 'Ada permintaan tautan dari '
              '${_incomingRequest!.companionName}. '
              'Katakan setuju untuk menerima, atau tolak untuk menolak.';

    if (prompt.isEmpty) return;

    await _speak(prompt, then: _listenForRequestAnswer);
  }

  void _listenForRequestAnswer() {
    if (_disposed ||
        _requestStage == _RequestStage.idle ||
        _requestSubmitting) {
      return;
    }
    // Jeda dulu supaya ekor suara TTS tidak ikut tertangkap mikrofon.
    _scheduleRequestListen(_postSpeechDelay);
  }

  void _scheduleRequestReprompt() {
    if (_disposed || _requestStage == _RequestStage.idle) return;

    _requestRepromptTimer?.cancel();

    _requestRepromptTimer = Timer(const Duration(milliseconds: 20), () async {
      if (_disposed || _requestStage == _RequestStage.idle) return;

      await _speak(
        'Saya tidak mendengar apa-apa. Silakan katakan setuju atau tolak.',
        then: _listenForRequestAnswer,
      );
    });
  }

  /// Menjadwalkan satu sesi mendengar untuk dialog permintaan.
  /// Menjadwalkan satu sesi mendengar untuk dialog permintaan.
  void _scheduleRequestListen(Duration delay) {
    _requestRepromptTimer?.cancel();

    _requestRepromptTimer = Timer(delay, () {
      if (_disposed ||
          _requestStage == _RequestStage.idle ||
          _requestSubmitting) {
        return;
      }

      // Jika TTS masih berbicara atau mikrofon belum siap,
      // coba kembali setelah jeda singkat.
      if (TtsService.instance.isSpeaking ||
          listening ||
          _startingListen ||
          _speech.isListening) {
        _scheduleRequestListen(const Duration(milliseconds: 300));
        return;
      }

      // Bersihkan jawaban sesi sebelumnya sebelum mulai mendengar lagi.
      _lastRequestHeard = '';
      _requestAnswerHandled = false;

      _beginListen(wake: false);
    });
  }

  bool? _parseCurrentRequestAnswer(String text) {
    if (_requestStage == _RequestStage.decide) {
      return parseRequestDecision(text);
    }

    if (_requestStage == _RequestStage.confirm) {
      final saysYes = _hasAnyPhrase(text, _yesWords);
      final saysNo = _hasAnyPhrase(text, _noWords);

      if (saysYes == saysNo) return null;

      return saysYes;
    }

    return null;
  }

  /// Menangani ucapan selama dialog permintaan (termasuk hasil sementara).
  ///
  /// Hasil sementara dipakai supaya jawaban pendek seperti "ya" langsung
  /// ditanggapi, tanpa menunggu hasil final yang sering tidak datang.

  Future<void> _onRequestSpeech(String raw) async {
    if (_disposed ||
        _requestSubmitting ||
        _requestAnswerHandled ||
        _requestStage == _RequestStage.idle) {
      return;
    }

    final text = raw.trim();
    if (text.isEmpty) return;

    if (_looksLikePromptEcho(text)) {
      debugPrint('[permintaan] abaikan gema prompt: "$text"');
      return;
    }

    // Periksa perintah untuk mengulangi pemberitahuan popup.
    // Harus diperiksa sebelum jawaban Setuju/Tolak.
    if (_isRepeatPopupCommand(text)) {
      debugPrint('[permintaan] perintah ulang pemberitahuan: "$text"');

      _requestAnswerHandled = true;
      _requestRepromptTimer?.cancel();
      _endOfSpeechTimer?.cancel();

      await _repeatActivePopup();
      return;
    }

    _lastRequestHeard = text;

    if (_parseCurrentRequestAnswer(text) == null) {
      return;
    }

    _requestAnswerHandled = true;
    _requestRepromptTimer?.cancel();

    await _handleRequestAnswer(text);
  }

  /// Dipanggil saat sesi mendengar dialog berakhir (status selesai/error).
  ///
  /// Kalau sempat tertangkap ucapan yang memuat pilihan, pakai itu dulu.
  /// Kalau tidak, baru minta ulang — atau arahkan ke tombol bila error.
  Future<void> _handleRequestSpeechEnded({String? errorCode}) async {
    if (_disposed || _requestStage == _RequestStage.idle) return;
    if (_requestAnswerHandled) return;

    if (_lastRequestHeard.isNotEmpty &&
        _parseCurrentRequestAnswer(_lastRequestHeard) != null) {
      await _onRequestSpeech(_lastRequestHeard);
      return;
    }

    if (errorCode != null) {
      _requestRepromptTimer?.cancel();

      if (_isSpeechInfraError(errorCode)) {
        await _speak(
          'Pengenalan suara sedang bermasalah. Silakan coba jawab kembali.',
          then: _listenForRequestAnswer,
        );
      } else {
        _scheduleRequestReprompt();
      }

      return;
    }

    if (!TtsService.instance.isSpeaking) {
      _scheduleRequestReprompt();
    }
  }

  /// Apakah [text] tampak sebagai gema prompt yang baru dibacakan?
  ///
  /// Gema biasanya panjang dan hampir sama dengan prompt. Jawaban pengguna
  /// (misalnya "ya") pendek, jadi sengaja tidak dianggap gema.
  bool _looksLikePromptEcho(String text) {
    if (_lastSpokenPrompt.isEmpty) return false;
    final said = _normalize(text);
    final prompt = _normalize(_lastSpokenPrompt);
    if (said.isEmpty || prompt.isEmpty) return false;
    if (said.split(' ').length < 3) return false;
    return prompt.contains(said) || said.contains(prompt);
  }

  /// Menafsirkan jawaban suara lalu meneruskannya sesuai tahap dialog.
  ///
  /// Tahap "decide"  : setuju/tolak -> lanjut ke konfirmasi.
  /// Tahap "confirm" : ya = kirim jawaban, tidak = kembali ke pertanyaan awal.
  Future<void> _handleRequestAnswer(String text) async {
    final choice = _parseCurrentRequestAnswer(text);

    if (choice == null) {
      await _repeatUnclearAnswer();
      return;
    }

    if (_requestStage == _RequestStage.decide) {
      await _goToConfirmation(choice);
    } else if (_requestStage == _RequestStage.confirm) {
      if (choice) {
        await _submitRequestResponse();
      } else {
        await _backToDecision();
      }
    }
  }

  /// Ucapan tidak dikenali: minta ulang sesuai tahap yang sedang berjalan.
  Future<void> _repeatUnclearAnswer() async {
    if (_requestStage == _RequestStage.confirm) {
      await _speak(
        'Maaf, saya belum paham. Katakan ya untuk melanjutkan, atau tidak untuk membatalkan.',
        then: _listenForRequestAnswer,
      );
      return;
    }
    await _speak(
      'Maaf, saya belum paham. Katakan setuju untuk menerima, atau tolak untuk menolak.',
      then: _listenForRequestAnswer,
    );
  }

  /// Pindah dari pertanyaan pertama ke konfirmasi kedua.
  Future<void> _goToConfirmation(bool accept) async {
    if (_disposed) return;
    _requestRepromptTimer?.cancel();
    await _speech.cancel();
    if (!mounted) return;
    setState(() {
      _requestAccept = accept;
      _requestStage = _RequestStage.confirm;
      listening = false;
    });
    HapticFeedback.mediumImpact();
    await _askRequestConfirmation();
  }

  /// Membatalkan pilihan dan kembali ke pertanyaan pertama.
  Future<void> _backToDecision() async {
    if (_disposed) return;
    _requestRepromptTimer?.cancel();
    await _speech.cancel();
    if (!mounted) return;
    setState(() {
      _requestAccept = null;
      _requestStage = _RequestStage.decide;
      listening = false;
    });
    HapticFeedback.mediumImpact();
    await _askRequestDecision();
  }

  Future<void> _askRequestConfirmation() async {
    final accept = _requestAccept;

    if (accept == null ||
        _disposed ||
        (_incomingRequest == null && _incomingSchedule == null)) {
      return;
    }

    final option = accept ? 'menerima' : 'menolak';

    String kind;

    if (_incomingSchedule != null) {
      final action = _scheduleActionLabel(_incomingSchedule!.action);
      kind = 'permintaan $action jadwal';
    } else {
      kind = 'tautan';
    }

    final prompt =
        'Anda memilih $option $kind dari $_activeCompanionName. '
        'Yakin? Katakan ya untuk melanjutkan, atau tidak untuk membatalkan.';

    await _speak(prompt, then: _listenForRequestAnswer);
  }

  /// Mengirim jawaban akhir ke server lalu membacakan hasilnya.
  Future<void> _submitRequestResponse() async {
    final linkRequest = _incomingRequest;
    final scheduleRequest = _incomingSchedule;
    final accept = _requestAccept;
    if ((linkRequest == null && scheduleRequest == null) ||
        accept == null ||
        _disposed) {
      return;
    }

    _requestRepromptTimer?.cancel();
    _listenTimer?.cancel();
    await _speech.cancel();
    if (!mounted) return;
    setState(() {
      _requestSubmitting = true;
      listening = false;
    });
    HapticFeedback.heavyImpact();

    try {
      if (scheduleRequest != null) {
        await ScheduleService.respond(scheduleRequest.id, accept: accept);
      } else {
        await IncomingRequestService.respond(linkRequest!.id, accept: accept);
      }
      if (_disposed) return;

      final kind = scheduleRequest == null ? 'tautan' : 'permintaan jadwal';
      debugPrint(
        '[permintaan] jawaban $kind terkirim: ${accept ? 'terima' : 'tolak'}',
      );
      _closeRequestDialog();
      String message;

      if (scheduleRequest == null) {
        message = accept
            ? 'Baik, Anda menerima tautan dari ${linkRequest!.companionName}. Sekarang Anda sudah terhubung.'
            : 'Baik, Anda menolak tautan dari ${linkRequest!.companionName}.';
      } else {
        final action = _scheduleActionLabel(scheduleRequest.action);

        if (action == 'penghapusan') {
          message = accept
              ? 'Baik, Anda menyetujui permintaan penghapusan jadwal dari ${scheduleRequest.companionName}.'
              : 'Baik, Anda menolak permintaan penghapusan jadwal dari ${scheduleRequest.companionName}.';
        } else if (action == 'perubahan') {
          message = accept
              ? 'Baik, Anda menyetujui permintaan perubahan jadwal dari ${scheduleRequest.companionName}.'
              : 'Baik, Anda menolak permintaan perubahan jadwal dari ${scheduleRequest.companionName}.';
        } else {
          message = accept
              ? 'Baik, Anda menyetujui permintaan penambahan jadwal dari ${scheduleRequest.companionName}.'
              : 'Baik, Anda menolak permintaan penambahan jadwal dari ${scheduleRequest.companionName}.';
        }
      }

      await _speak(message, then: _resumeWake);
    } on RequestRespondException catch (error) {
      if (_disposed) return;
      debugPrint('[permintaan] gagal mengirim: $error (gone=${error.gone})');
      if (error.gone) {
        _closeRequestDialog();
        await _speak(
          'Pengajuan ini sudah tidak berlaku lagi.',
          then: _resumeWake,
        );
        return;
      }
      if (!mounted) return;
      setState(() => _requestSubmitting = false);
      await _speak(
        'Maaf, jawaban belum terkirim. Kita coba sekali lagi.',
        then: _askRequestConfirmation,
      );
    } catch (error) {
      if (_disposed) return;
      debugPrint('[permintaan] gagal mengirim: $error');
      if (!mounted) return;
      setState(() => _requestSubmitting = false);
      await _speak(
        'Maaf, jawaban belum terkirim. Kita coba sekali lagi.',
        then: _askRequestConfirmation,
      );
    }
  }

  /// Menutup dialog permintaan dan mengembalikan state ke normal.
  void _closeRequestDialog() {
    setState(() {
      _requestSubmitting = false;
      _requestStage = _RequestStage.idle;
      _requestAccept = null;
      _incomingRequest = null;
      _incomingSchedule = null;
      _lastRequestHeard = '';
      _requestAnswerHandled = false;
      listening = false;
    });
  }

  /// Dipanggil tombol pada dialog. [primary] = tombol utama
  /// (Setuju / Ya), false = tombol kedua (Tolak / Batal).
  Future<void> _onRequestButton(bool primary) async {
    if (_requestSubmitting || _requestStage == _RequestStage.idle) return;

    _wakeRestartTimer?.cancel();
    _listenTimer?.cancel();
    _requestRepromptTimer?.cancel();
    _afterSpeak = null;
    // Tombol sudah menentukan jawaban; cegah hasil suara yang datang
    // telat ikut menjawab.
    _requestAnswerHandled = true;
    await TtsService.instance.stop();
    if (!mounted) return;
    setState(() => listening = false);

    if (_requestStage == _RequestStage.decide) {
      await _goToConfirmation(primary);
      return;
    }
    if (primary) {
      await _submitRequestResponse();
    } else {
      await _backToDecision();
    }
  }

  /// Teks indikator "Perilaku Alice" sesuai kondisi saat ini.
  ///
  /// Dipetakan ke empat perilaku:
  ///   - mikrofon aktif          -> "Sedang mendengarkan"
  ///   - sistem menyiapkan jawaban -> "Alice merespon"
  ///   - jawaban tidak dikenali  -> "Pertanyaan tidak dikenali"
  ///   - sudah dijawab & dikenali -> "Alice merespon"
  ///   - belum bertanya          -> "Silakan bertanya"
  String get _aliceBehavior {
    if (listening) return 'Sedang mendengarkan';
    if (processing) return 'Alice merespon';
    if (_lastResponseUnrecognized) return 'Pertanyaan tidak dikenali';
    if (_conversations.isNotEmpty) return 'Alice merespon';
    return 'Silakan bertanya';
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          backgroundColor: AliceColors.primaryDark,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            centerTitle: true,
            title: Semantics(
              header: true,
              label: 'Halaman Suara ALICE',
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Image.asset(
                  'assets/icons/logo_full.png',
                  width: 142,
                  height: 48,
                  fit: BoxFit.contain,
                  semanticLabel: 'Logo ALICE',
                ),
              ),
            ),
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                    child: ValueListenableBuilder<bool>(
                      valueListenable: TtsService.instance.speaking,
                      builder: (context, speaking, _) => MicButton(
                        listening: listening,
                        speaking: speaking,
                        processing: processing,
                        onTap: _toggle,
                        diameter: constraints.maxWidth.clamp(0.0, 360.0),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: Semantics(
                      liveRegion: true,
                      label: 'Perilaku Alice: $_aliceBehavior',
                      excludeSemantics: true,
                      child: Text(
                        _aliceBehavior,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  if (_readinessIssues.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                      child: _ReadinessBanner(issues: _readinessIssues),
                    ),
                  Expanded(
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                      itemCount: _conversations.length + (processing ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (processing && index == 0) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: Colors.white,
                              ),
                            ),
                          );
                        }
                        final conversation =
                            _conversations[processing ? index - 1 : index];
                        if (conversation.isAlert) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 20),
                            child: ChatBubble.alice(
                              label: 'Respon Sistem',
                              body: conversation.answer,
                              isAlert: true,
                            ),
                          );
                        }
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: Column(
                            children: [
                              ChatBubble.user(
                                label: 'Suara Anda',
                                body: conversation.question,
                              ),
                              const SizedBox(height: 12),
                              ChatBubble.alice(
                                label: 'Respon Sistem',
                                body:
                                    conversation.answer ??
                                    'Sedang menyiapkan jawaban...',
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_requestStage != _RequestStage.idle &&
            (_incomingRequest != null || _incomingSchedule != null))
          Positioned.fill(
            child: _RequestOverlay(
              companionName: _activeCompanionName,
              scheduleSummary: _activeScheduleSummary,
              confirmation: _requestStage == _RequestStage.confirm,
              accepting: _requestAccept ?? false,
              busy: _requestSubmitting,
              onPrimary: () => _onRequestButton(true),
              onSecondary: () => _onRequestButton(false),
            ),
          ),
      ],
    );
  }
}

class _Conversation {
  final String question;
  final String? answer;

  /// True untuk gelembung peringatan cuaca: hanya bubble Respon Sistem
  /// dengan warna berbeda, tanpa bubble "Suara Anda".
  final bool isAlert;

  const _Conversation({
    required this.question,
    this.answer,
    this.isAlert = false,
  });

  const _Conversation.alert(String message)
    : question = '',
      answer = message,
      isAlert = true;

  _Conversation copyWith({String? answer}) => _Conversation(
    question: question,
    answer: answer ?? this.answer,
    isAlert: isAlert,
  );
}

/// Tahap dialog permintaan tautan yang sedang berjalan.
///
/// idle    = tidak ada dialog.
/// decide  = menanyakan "setuju" atau "tolak".
/// confirm = menanyakan "yakin?" sebelum jawaban dikirim.
enum _RequestStage { idle, decide, confirm }

/// Tahap alur suara "buat jadwal" yang sedang berjalan.
///
/// idle            = tidak ada alur pembuatan.
/// title           = menanyakan nama jadwal.
/// day             = menanyakan hari/tanggal acuan.
/// time            = menanyakan jam.
/// repeat          = menanyakan pengulangan.
/// confirm         = membacakan ringkasan lalu menanyakan ya/tidak.
/// duplicateChoice = jadwal sama sudah ada: tanya buat di hari lain / hapus lama.
/// duplicateDay    = memilih hari baru untuk jadwal duplikat.
enum _ScheduleCreateStage {
  idle,
  title,
  day,
  time,
  repeat,
  confirm,
  duplicateChoice,
  duplicateDay,
}

/// Tahap alur suara "ubah / hapus jadwal".
///
/// idle          = tidak ada alur.
/// pickName      = pengguna menyebut nama jadwal yang dipilih.
/// singleConfirm = hanya ada satu jadwal, minta konfirmasi.
/// field         = menanyakan bagian jadwal yang ingin diubah.
/// title/day/time/repeat = mengumpulkan nilai baru.
/// confirm       = konfirmasi menyimpan perubahan.
/// deleteConfirm = konfirmasi penghapusan jadwal.
enum _ScheduleEditStage {
  idle,
  pickName,
  singleConfirm,
  field,
  title,
  day,
  time,
  repeat,
  confirm,
  deleteConfirm,
}

/// Overlay layar penuh untuk dialog permintaan tautan.
///
/// Menangani dua tahap:
///   - [confirmation] false -> menanyakan "Setuju / Tolak".
///   - [confirmation] true  -> menanyakan "Yakin?" sebelum jawaban dikirim.
///
/// Lapisan gelap di belakang menahan sentuhan agar pengguna tidak tanpa
/// sengaja menekan halaman di baliknya. Tampilan kartu mengikuti desain:
/// lingkaran ungu tua berisi ikon, judul, penjelasan, dua tombol
/// berdampingan, lalu petunjuk jawaban suara.
class _RequestOverlay extends StatelessWidget {
  final String companionName;
  final String? scheduleSummary;
  final bool confirmation;
  final bool accepting;
  final bool busy;
  final VoidCallback onPrimary;
  final VoidCallback onSecondary;

  const _RequestOverlay({
    required this.companionName,
    this.scheduleSummary,
    required this.confirmation,
    required this.accepting,
    required this.busy,
    required this.onPrimary,
    required this.onSecondary,
  });

  /// Warna tombol Setuju / Terima (hijau) dan Tolak (merah).
  static const Color _approveColor = Color(0xFF16A34A);
  static const Color _rejectColor = Color(0xFFDD0000);

  bool get _isSchedule => scheduleSummary != null;

  /// Jenis jadwal untuk permintaan jadwal, mis. "permintaan penghapusan jadwal".
  String get _scheduleKind {
    if (scheduleSummary!.startsWith('Permintaan penghapusan')) {
      return 'permintaan penghapusan jadwal';
    }
    if (scheduleSummary!.startsWith('Permintaan perubahan')) {
      return 'permintaan perubahan jadwal';
    }
    return 'permintaan penambahan jadwal';
  }

  String get _title {
    if (confirmation) {
      if (_isSchedule) {
        return accepting ? 'Terima $_scheduleKind?' : 'Tolak $_scheduleKind?';
      }
      return accepting ? 'Terima tautan akun?' : 'Tolak permintaan penautan?';
    }
    if (!_isSchedule) return 'Permintaan Penautan';

    if (scheduleSummary!.startsWith('Permintaan penghapusan')) {
      return 'Permintaan Penghapusan Jadwal';
    }

    if (scheduleSummary!.startsWith('Permintaan perubahan')) {
      return 'Permintaan Perubahan Jadwal';
    }

    return 'Permintaan Penambahan Jadwal';
  }

  String get _message {
    if (!confirmation) {
      if (_isSchedule) {
        return '$companionName mengajukan permintaan jadwal berikut:';
      }

      return '$companionName ingin menautkan akunnya dengan Anda.';
    }

    final String kind;
    if (_isSchedule) {
      kind = _scheduleKind;
    } else {
      kind = accepting ? 'tautan' : 'permintaan penautan';
    }

    return accepting
        ? 'Apakah Anda yakin ingin MENERIMA $kind dari $companionName?'
        : 'Apakah Anda yakin ingin MENOLAK $kind dari $companionName?';
  }

  String get _hint {
    if (!confirmation) {
      return 'Anda bisa menjawab dengan suara: “setuju” atau “tolak”';
    }

    return 'Anda bisa menjawab dengan suara: “Ya” atau “tidak”';
  }

  IconData get _icon {
    if (!confirmation) {
      return _isSchedule ? Icons.calendar_month_rounded : Icons.link_rounded;
    }
    return accepting ? Icons.check_rounded : Icons.close_rounded;
  }

  String get _primaryLabel {
    if (!confirmation) return 'Setuju';
    return accepting ? 'Ya, terima' : 'Ya, tolak';
  }

  String get _secondaryLabel => confirmation ? 'Batal' : 'Tolak';

  /// Tombol utama: "Setuju" selalu hijau. Pada konfirmasi, mengikuti pilihan
  /// ("Ya, terima" hijau, "Ya, tolak" merah).
  Color get _primaryBackground {
    if (!confirmation) return _approveColor;
    return accepting ? _approveColor : _rejectColor;
  }

  /// Tombol kedua: "Tolak" merah. Pada konfirmasi ("Batal") tetap ungu muda.
  Color get _secondaryBackground => confirmation ? kLightPurple : _rejectColor;

  Color get _secondaryForeground => confirmation ? kDarkPurple : Colors.white;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      namesRoute: true,
      label: confirmation
          ? 'Konfirmasi jawaban untuk permintaan dari $companionName'
          : _isSchedule
          ? 'Permintaan jadwal dari $companionName'
          : 'Permintaan tautan dari $companionName',
      child: Stack(
        children: [
          Positioned.fill(
            child: AbsorbPointer(
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.65)),
            ),
          ),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Material(
                  color: const Color(0xFFFAFAFC),
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 120,
                          height: 120,
                          decoration: const BoxDecoration(
                            color: kTitleIndigo,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: (!confirmation && !_isSchedule)
                                // Pop up permintaan penautan: gambar link.png
                                ? const Image(
                                    image: AssetImage('assets/icons/link.png'),
                                    width: 64,
                                    height: 64,
                                    color: Colors.white,
                                  )
                                // Konfirmasi terima/tolak dan permintaan
                                // jadwal: tetap memakai ikon bawaan.
                                : Icon(_icon, color: Colors.white, size: 64),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          _title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: Colors.black,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _message,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: Color(0xFF333344),
                          ),
                        ),
                        if (_isSchedule) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE5E5E5),
                                width: 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Detail Jadwal',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF333333),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                ...scheduleSummary!
                                    .split('\n')
                                    .skip(1)
                                    .where((line) => line.trim().isNotEmpty)
                                    .map((line) {
                                      final parts = line.split(':');
                                      final hasLabel = parts.length > 1;

                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 10,
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              flex: 4,
                                              child: Text(
                                                hasLabel
                                                    ? parts.first.trim()
                                                    : '',
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  color: Color(0xFF777777),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              flex: 6,
                                              child: Text(
                                                hasLabel
                                                    ? parts
                                                          .skip(1)
                                                          .join(':')
                                                          .trim()
                                                    : line,
                                                textAlign: TextAlign.right,
                                                style: const TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w500,
                                                  color: Color(0xFF333333),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        if (busy)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 18),
                            child: Column(
                              children: [
                                CircularProgressIndicator(color: kPurple),
                                SizedBox(height: 12),
                                Text(
                                  'Mengirim jawaban...',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: kTextPurple,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else ...[
                          Row(
                            children: [
                              Expanded(
                                child: _RequestOverlayButton(
                                  label: _secondaryLabel,
                                  background: _secondaryBackground,
                                  foreground: _secondaryForeground,
                                  onTap: onSecondary,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: _RequestOverlayButton(
                                  label: _primaryLabel,
                                  background: _primaryBackground,
                                  foreground: Colors.white,
                                  onTap: onPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text.rich(
                            TextSpan(
                              children: [
                                const WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(
                                    padding: EdgeInsets.only(right: 4),
                                    child: Icon(
                                      Icons.mic,
                                      size: 14,
                                      color: Color(0xFF8A8AA0),
                                    ),
                                  ),
                                ),
                                TextSpan(text: _hint),
                              ],
                            ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: Color(0xFF6B6B7B),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tombol pada overlay permintaan tautan (dua tombol berdampingan).
class _RequestOverlayButton extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  const _RequestOverlayButton({
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      hint: 'Ketuk dua kali untuk $label',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: background,
        elevation: 2,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            height: 48,
            width: double.infinity,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Banner status kesiapan peringatan cuaca.
///
/// Sengaja tidak menutup layar dan tidak memakai liveRegion supaya tidak
/// memotong ucapan atau pembaca layar. Pengguna bisa memfokuskannya untuk
/// mendengar ringkasan masalah yang tersisa.
class _ReadinessBanner extends StatelessWidget {
  final List<ReadinessIssue> issues;

  const _ReadinessBanner({required this.issues});

  @override
  Widget build(BuildContext context) {
    final message = WeatherReadinessService.messageFor(issues) ?? '';
    return Semantics(
      container: true,
      label: message,
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AliceColors.alertChat,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE0A458)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              size: 20,
              color: Color(0xFF6B3E00),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF6B3E00),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
