import 'package:material_ui/material_ui.dart';

class MicButton extends StatelessWidget {
  final bool listening;
  final bool speaking;

  /// ALICE sedang menyiapkan jawaban. Tidak mengubah tampilan, hanya
  /// label supaya pembaca layar menyebut kondisi yang sedang berlangsung.
  final bool processing;
  final VoidCallback onTap;
  final double diameter;
  const MicButton({
    super.key,
    required this.listening,
    this.speaking = false,
    this.processing = false,
    required this.onTap,
    this.diameter = 360,
  });

  /// Label menyebut kondisi sekarang (dibacakan lebih dulu oleh pembaca
  /// layar), sedangkan [hint] menyebut aksi saat tombol diketuk. Urutan ini
  /// membuat tunanetra mendengar "sedang mendengarkan", bukan hanya perintah
  /// "berhenti mendengarkan".
  String get _label {
    if (speaking) return 'Mikrofon, ALICE sedang berbicara';
    if (listening) return 'Mikrofon, sedang mendengarkan';
    if (processing) return 'Mikrofon, ALICE sedang merespon';
    return 'Mikrofon, siap';
  }

  String get _hint {
    if (speaking) return 'Ketuk dua kali untuk menghentikan suara ALICE';
    if (listening) return 'Ketuk dua kali untuk berhenti mendengarkan';
    return 'Ketuk dua kali untuk mulai bicara dengan ALICE';
  }

  @override
  Widget build(BuildContext context) {
    final active = speaking || listening;
    return Semantics(
      button: true,
      onTap: onTap,
      label: _label,
      hint: _hint,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: diameter,
          height: diameter,
          child: Stack(
            alignment: Alignment.center,
            children: [
              _circle(diameter, const Color(0xFF6A5B9D)),
              _circle(diameter * 0.873, const Color(0xFF887CB1)),
              _circle(diameter * 0.696, Colors.white),
              Icon(
                speaking ? Icons.stop_rounded : Icons.mic,
                size: diameter * 0.30,
                color: active ? Colors.red : const Color(0xFF46467A),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _circle(double size, Color color) => SizedBox(
    width: size,
    height: size,
    child: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    ),
  );
}
