import 'package:material_ui/material_ui.dart';

import '../../../../core/colors.dart';
import '../jadwal_data.dart';

// =====================================================================
// FUNGSI PUBLIK POP UP (TAMBAH / UBAH / HAPUS)
// =====================================================================
//
// Ketiganya mengirim PENGAJUAN ke tunanetra lewat scheduleStore.
// Jadwal baru berubah setelah tunanetra menyetujui.

Future<void> showAddScheduleDialog(BuildContext context) async {
  final draft = await _showAnimatedDialog<ScheduleDraft>(
    context,
    const ScheduleFormDialog(),
  );

  if (draft == null || !context.mounted) return;

  try {
    await scheduleStore.add(
      draft.title,
      draft.repeat,
      draft.time,
      draft.date,
    );
    if (!context.mounted) return;
    _snack(context, 'Pengajuan jadwal terkirim, menunggu persetujuan');
  } catch (e) {
    if (!context.mounted) return;
    _snack(context, _errorText(e));
  }
}

Future<void> showEditScheduleDialog(BuildContext context, Schedule s) async {
  final draft = await _showAnimatedDialog<ScheduleDraft>(
    context,
    ScheduleFormDialog(initial: s),
  );

  if (draft == null || !context.mounted) return;

  try {
    await scheduleStore.update(
      s.id,
      draft.title,
      draft.repeat,
      draft.time,
      draft.date,
    );
    if (!context.mounted) return;
    _snack(context, 'Pengajuan ubah jadwal terkirim, menunggu persetujuan');
  } catch (e) {
    if (!context.mounted) return;
    _snack(context, _errorText(e));
  }
}

Future<void> showDeleteScheduleDialog(BuildContext context, Schedule s) async {
  final ok = await _showAnimatedDialog<bool>(
    context,
    DeleteDialog(title: s.title),
  );

  if (ok != true || !context.mounted) return;

  try {
    await scheduleStore.remove(s.id);
    if (!context.mounted) return;
    _snack(context, 'Pengajuan hapus jadwal terkirim, menunggu persetujuan');
  } catch (e) {
    if (!context.mounted) return;
    _snack(context, _errorText(e));
  }
}

/// Ambil pesan yang enak dibaca dari error (buang awalan "Exception: ").
String _errorText(Object e) {
  final text = e.toString();
  const prefix = 'Exception: ';
  final msg = text.startsWith(prefix) ? text.substring(prefix.length) : text;
  if (msg.contains('SocketException') ||
      msg.contains('TimeoutException') ||
      msg.contains('ClientException')) {
    return 'Gagal menghubungi server';
  }
  return msg;
}

// =====================================================================
// ANIMASI DIALOG
// =====================================================================

Future<T?> _showAnimatedDialog<T>(
  BuildContext context,
  Widget child,
) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (_, _, _) => child,
    transitionBuilder: (context, anim, _, child) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeIn,
      );

      return FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(
            begin: 0.85,
            end: 1,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

void _snack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: kDarkPurple,
        duration: const Duration(seconds: 2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
}

// =====================================================================
// FORM TAMBAH / UBAH
// =====================================================================

class ScheduleDraft {
  final String title;
  final RepeatType repeat;
  final TimeOfDay time;
  final DateTime date;

  const ScheduleDraft(
    this.title,
    this.repeat,
    this.time,
    this.date,
  );
}

// =====================================================================
// POP UP TAMBAH / UBAH
// =====================================================================

class ScheduleFormDialog extends StatefulWidget {
  final Schedule? initial;

  const ScheduleFormDialog({super.key, this.initial});

  @override
  State<ScheduleFormDialog> createState() => _ScheduleFormDialogState();
}

class _ScheduleFormDialogState extends State<ScheduleFormDialog> {
  late final TextEditingController _title =
      TextEditingController(text: widget.initial?.title ?? '');

  late RepeatType _repeat =
      widget.initial?.repeat ?? RepeatType.once;

  late TimeOfDay _time =
      widget.initial?.time ?? const TimeOfDay(hour: 0, minute: 0);

  late DateTime _date =
      widget.initial?.date ?? DateTime.now();

  bool _error = false;

  bool get _isEdit => widget.initial != null;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  // ===============================================================
  // PILIH TANGGAL
  // ===============================================================

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: 'Pilih Tanggal Jadwal',
      cancelText: 'Batal',
      confirmText: 'Pilih',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              primary: kPurple,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _date = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _date.hour,
          _date.minute,
        );
      });
    }
  }

  // ===============================================================
  // PILIH JAM
  // ===============================================================

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time,
      cancelText: 'Batal',
      confirmText: 'Pilih',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          alwaysUse24HourFormat: true,
        ),
        child: Theme(
          data: Theme.of(ctx).copyWith(
            colorScheme: Theme.of(ctx).colorScheme.copyWith(
              primary: kPurple,
            ),
          ),
          child: child!,
        ),
      ),
    );

    if (picked != null) {
      setState(() {
        _time = picked;
      });
    }
  }

  // ===============================================================
  // SIMPAN JADWAL
  // ===============================================================

  void _submit() {
    final text = _title.text.trim();

    if (text.isEmpty) {
      setState(() => _error = true);
      return;
    }

    Navigator.of(context).pop(
      ScheduleDraft(
        text,
        _repeat,
        _time,
        _date,
      ),
    );
  }

  String get _formattedDate {
    return '${_date.day.toString().padLeft(2, '0')}/'
        '${_date.month.toString().padLeft(2, '0')}/'
        '${_date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return DialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isEdit ? 'Ubah Jadwal' : 'Tambahkan Jadwal',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: kTitleIndigo,
            ),
          ),

          const SizedBox(height: 22),

          // Baris 1: tanggal + jam
          Row(
            children: [
              Expanded(
                child: _buildDateField(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildTimeField(),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Baris 2: pengulangan
          _buildRepeatDropdown(),

          const SizedBox(height: 16),

          // Baris 3: nama jadwal
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              if (_error) {
                setState(() => _error = false);
              }
            },
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: 'Masukkan Jadwal',
              hintStyle: const TextStyle(
                fontSize: 16,
                color: Color.fromARGB(96, 12, 11, 11),
              ),
              errorText: _error ? 'Nama jadwal wajib diisi' : null,
              filled: true,
              fillColor: kFieldBg,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 16,
              ),
              border: _outline(const Color(0xFFE8E2EA)),
              enabledBorder: _outline(const Color(0xFFE8E2EA)),
              focusedBorder: _outline(kPurple, width: 1.5),
              errorBorder: _outline(const Color(0xFFD32F2F)),
              focusedErrorBorder: _outline(
                const Color(0xFFD32F2F),
                width: 1.5,
              ),
            ),
          ),

          const SizedBox(height: 26),

          // Tombol
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              DialogButton(
                label: 'Batal',
                onTap: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 12),
              DialogButton(
                label: _isEdit ? 'Ubah' : 'Tambah',
                primary: true,
                onTap: _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }

  OutlineInputBorder _outline(
    Color color, {
    double width = 1,
  }) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(
        color: color,
        width: width,
      ),
    );
  }

  // ===============================================================
  // FIELD TANGGAL
  // ===============================================================

  Widget _buildDateField() {
    return GestureDetector(
      onTap: _pickDate,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: fieldDecoration(),
        child: Row(
          children: [
            const Icon(
              Icons.calendar_month_rounded,
              size: 22,
              color: kTextPurple,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _formattedDate,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                ),
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 22,
              color: Colors.black87,
            ),
          ],
        ),
      ),
    );
  }

  // ===============================================================
  // DROPDOWN PENGULANGAN
  // ===============================================================

  Widget _buildRepeatDropdown() {
    return _dropdown<RepeatType>(
      value: _repeat,
      items: [
        for (final r in RepeatType.values)
          DropdownMenuItem(
            value: r,
            child: Text(r.dropdownLabel(_date.weekday)),
          ),
      ],
      onChanged: (v) {
        setState(() {
          _repeat = v ?? _repeat;
        });
      },
    );
  }

  Widget _dropdown<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
  }) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: fieldDecoration(),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(12),
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 26,
            color: Colors.black87,
          ),
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Colors.black,
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }

  // ===============================================================
  // FIELD JAM
  // ===============================================================

  Widget _buildTimeField() {
    return GestureDetector(
      onTap: _pickTime,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: fieldDecoration(),
        child: Row(
          children: [
            Expanded(
              child: Text(
                formatTime(_time),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                ),
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 22,
              color: Colors.black87,
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================================
// POP UP HAPUS
// =====================================================================

class DeleteDialog extends StatelessWidget {
  /// Nama jadwal yang akan dihapus, ditampilkan di teks konfirmasi.
  final String title;

  const DeleteDialog({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return DialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Ikon tempat sampah dalam lingkaran
          Container(
            width: 120,
            height: 120,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Color(0xFF27007F),
              shape: BoxShape.circle,
            ),
            child: Image.asset(
              'assets/icons/delete.png',
              width: 68,
              height: 68,
              fit: BoxFit.contain,
            ),
          ),

          const SizedBox(height: 28),

          const Text(
            'Hapus jadwal?',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w600,
              color: Colors.black,
              height: 1.2,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            'yakin ingin menghapus jadwal $title?',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              color: Color(0xFF444444),
              height: 1.3,
            ),
          ),

          const SizedBox(height: 22),

          Row(
            children: [
              Expanded(
                child: _DeleteActionButton(
                  label: 'Batal',
                  background: const Color(0xFFE0E0FF),
                  foreground: const Color(0xFF27007F),
                  onTap: () => Navigator.of(context).pop(false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _DeleteActionButton(
                  label: 'Hapus',
                  background: const Color(0xFFDD0000),
                  foreground: Colors.white,
                  onTap: () => Navigator.of(context).pop(true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Tombol lebar penuh untuk pop up hapus (Batal / Hapus).
class _DeleteActionButton extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  const _DeleteActionButton({
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      elevation: 2,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          height: 54,
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// KOMPONEN BERSAMA POP UP
// =====================================================================

class DialogShell extends StatelessWidget {
  final Widget child;

  const DialogShell({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      padding: MediaQuery.of(context).viewInsets,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: 420,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Material(
              color: Colors.white,
              elevation: 6,
              shadowColor: Colors.black38,
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SingleChildScrollView(
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DialogButton extends StatelessWidget {
  final String label;
  final bool primary;
  final VoidCallback onTap;

  const DialogButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: primary ? kPurple : kBtnLight,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 10,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: primary
                  ? Colors.white
                  : const Color(0xFF2A2A5C),
            ),
          ),
        ),
      ),
    );
  }
}

BoxDecoration fieldDecoration() => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(12),
  border: Border.all(
    color: const Color(0xFFEAE6F2),
  ),
  boxShadow: [
    BoxShadow(
      color: kPurple.withValues(alpha: 0.08),
      blurRadius: 6,
      offset: const Offset(0, 2),
    ),
  ],
);