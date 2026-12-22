import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';
import '../features/alarm/alarm_jadwal.dart';


/// Bungkus widget dengan [NoSpeak] kalau teks di dalamnya TIDAK ingin
/// ikut dibacakan oleh [TtsService.speakPage] (contoh: teks tombol, logo).
class NoSpeak extends StatelessWidget {
  final Widget child;
  const NoSpeak({super.key, required this.child});

  @override
  Widget build(BuildContext context) => child;
}

class TtsService {
      TtsService._() {
    AlarmJadwal.aktif.addListener(() {
      if (AlarmJadwal.aktif.value) {
        // Alarm mulai: simpan yang sedang dibaca, lalu hentikan.
        if (_sedangText != null) {
          _tertundaText = _sedangText;
          _tertundaLang = _sedangLang;
        }
        stop();
      } else {
        // Alarm mati: bacakan lagi yang tertunda.
        final t = _tertundaText;
        final l = _tertundaLang;
        _tertundaText = null;
        if (t != null) {
          Future<void>.delayed(
            const Duration(milliseconds: 1500),
            () => speak(t, language: l),
          );
        }
      }
    });
  }
  static final TtsService instance = TtsService._();

  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  int _speakId = 0;
  String? _lang; // bahasa yang sedang aktif di engine

  String? _sedangText;
  String _sedangLang = 'id-ID';
  String? _tertundaText;
  String _tertundaLang = 'id-ID';

  /// Bernilai true selama ALICE sedang membacakan suara.
  final ValueNotifier<bool> speaking = ValueNotifier<bool>(false);

  bool get isSpeaking => speaking.value;

  Future<void> init() async {
    if (_ready) return;
    try {
      final langOk = await _tts.isLanguageAvailable('id-ID');
      debugPrint('TTS: id-ID tersedia = $langOk');
      final setLang = await _tts.setLanguage('id-ID');
      debugPrint('TTS: setLanguage hasil = $setLang');
      _lang = 'id-ID';
      await _tts.setSpeechRate(0.45);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
      _ready = true;
    } catch (e) {
      debugPrint('TTS init error: $e');
    }
  }

  /// Membacakan string biasa. Tidak pernah melempar error.
  /// [language] contoh: 'id-ID' (Indonesia, default) atau 'en-US' (Inggris).
    Future<void> speak(String text, {String language = 'id-ID'}) async {
    if (AlarmJadwal.aktif.value) {
      // Alarm aktif: simpan, dibacakan setelah alarm dimatikan.
      _tertundaText = text;
      _tertundaLang = language;
      return;
    }
    final id = ++_speakId;
    _sedangText = text;
    _sedangLang = language;
    try {
      await init();
      if (AlarmJadwal.aktif.value) {
        _tertundaText = text;
        _tertundaLang = language;
        return;
      }
      await _tts.stop();
      if (_lang != language) {
        final ok = await _tts.setLanguage(language);
        debugPrint('TTS: ganti bahasa ke $language, hasil = $ok');
        _lang = language;
      }
      if (id != _speakId) return;
      speaking.value = true;
      final r = await _tts.speak(text);
      debugPrint('TTS: speak hasil = $r | teks = $text');
    } catch (e) {
      debugPrint('TTS speak error: $e');
    } finally {
      if (id == _speakId) {
        speaking.value = false;
        _sedangText = null;
      }
    }
  }

    Future<void> stop() async {
    _speakId++;
    _sedangText = null;
    speaking.value = false;
    try {
      await _tts.stop();
    } catch (_) {}
  }

  /// Mengumpulkan semua widget Text di bawah [context], urut sesuai layar.
  List<String> extractTexts(BuildContext context) {
    final result = <String>[];

    void visit(Element element) {
      final widget = element.widget;
      if (widget is NoSpeak) return;
      if (widget is Offstage && widget.offstage) return;

      if (widget is Text) {
        final raw = widget.data ?? widget.textSpan?.toPlainText() ?? '';
        final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (clean.isNotEmpty) result.add(clean);
        return;
      }
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    return result;
  }

  /// Membacakan semua teks pada halaman, dengan prefix/suffix opsional.
  Future<void> speakPage(
    BuildContext context, {
    String? prefix,
    String? suffix,
    String language = 'id-ID',
  }) async {
    // Jika TalkBack / screen reader sistem sedang aktif, lewati TTS otomatis
    // agar suara tidak bertabrakan dengan pembaca layar sistem.
    if (MediaQuery.of(context).accessibleNavigation) {
      debugPrint('TTS: TalkBack sistem terdeteksi aktif, lewati speakPage.');
      return;
    }

    final parts = <String>[
      if (prefix != null && prefix.trim().isNotEmpty) prefix,
      ...extractTexts(context),
      if (suffix != null && suffix.trim().isNotEmpty) suffix,
    ];

    final sentence = parts
        .map((t) => RegExp(r'[.!?]$').hasMatch(t) ? t : '$t.')
        .join(' ');

    if (sentence.isEmpty) return;
    await speak(sentence, language: language);
  }
}