import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../models/curriculum.dart';
import '../services/announce.dart';
import '../services/api_client.dart';
import '../theme/app_theme.dart';
import 'choice_row.dart';
import 'common.dart';
import 'load_view.dart';

/// Pilihan bertahap mata pelajaran, kelas, lalu elemen Capaian Pembelajaran,
/// dengan [ChoiceRow]. Tahap berikutnya muncul tepat di bawahnya dan setiap
/// pilihan diumumkan.
///
/// [initialCode] dan [initialKelas] mengisi pilihan awal, misalnya CP materi
/// yang dibuat dari kurikulum atau info entri bank yang sedang diubah.
class CpPicker extends StatefulWidget {
  const CpPicker({
    super.key,
    required this.onChanged,
    this.initialCode,
    this.initialKelas,
    this.enabled = true,
  });

  /// Dipanggil setiap pilihan berubah. `cp` `null` kalau elemen belum dipilih.
  final void Function(CurriculumCp? cp, int? kelas) onChanged;
  final String? initialCode;
  final int? initialKelas;
  final bool enabled;

  @override
  State<CpPicker> createState() => _CpPickerState();
}

class _CpPickerState extends State<CpPicker> {
  String? _mapel;
  int? _kelas;
  List<CurriculumCp>? _cps;
  String? _error;
  String? _code;

  Future<List<CurriculumSubject>> _load() async {
    final subjects = await store.curriculumSubjects();
    final code = widget.initialCode;
    if (code != null && _mapel == null) {
      try {
        final cp = await store.curriculumCp(code);
        final match = subjects.where((s) => s.mapel == cp.mapel);
        if (match.isNotEmpty) {
          final kelas = widget.initialKelas ?? cp.kelas.first;
          _mapel = match.first.mapel;
          _kelas = kelas;
          _code = cp.code;
          _cps = await store.curriculumCps(match.first.mapel, kelas);
          widget.onChanged(_selected, _kelas);
        }
      } on ApiException catch (_) {
        // Pilihan awal hanya bantuan; guru tetap bisa memilih sendiri.
      }
    }
    return subjects;
  }

  CurriculumCp? get _selected {
    for (final cp in _cps ?? const <CurriculumCp>[]) {
      if (cp.code == _code) return cp;
    }
    return null;
  }

  void _chooseSubject(CurriculumSubject subject) {
    setState(() {
      _mapel = subject.mapel;
      _kelas = null;
      _cps = null;
      _code = null;
      _error = null;
    });
    widget.onChanged(null, null);
    announce('${subject.name} dipilih. Berikutnya pilih kelas.');
  }

  Future<void> _chooseClass(CurriculumSubject subject, int kelas) async {
    setState(() {
      _kelas = kelas;
      _cps = null;
      _code = null;
      _error = null;
    });
    widget.onChanged(null, kelas);
    try {
      final cps = await store.curriculumCps(subject.mapel, kelas);
      if (!mounted || _kelas != kelas || _mapel != subject.mapel) return;
      setState(() => _cps = cps);
      announce(
        'Kelas $kelas dipilih. ${cps.length} elemen Capaian Pembelajaran. '
        'Pilih satu.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Elemen belum bisa dimuat. ${e.message}');
    }
  }

  void _chooseCp(CurriculumCp cp) {
    setState(() => _code = cp.code);
    widget.onChanged(cp, _kelas);
    announce('${cp.element} dipilih.');
  }

  @override
  Widget build(BuildContext context) {
    return LoadView<List<CurriculumSubject>>(
      loadingMessage: 'Memuat daftar mata pelajaran.',
      load: _load,
      listenToStore: false,
      scrollable: false,
      padding: EdgeInsets.zero,
      builder: (context, subjects, _) {
        final subject = subjects.where((s) => s.mapel == _mapel).firstOrNull;
        final cps = _cps;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle('Mata pelajaran'),
            for (final s in subjects)
              ChoiceRow(
                title: s.name,
                selected: s.mapel == _mapel,
                onSelected: widget.enabled ? () => _chooseSubject(s) : null,
              ),
            if (subject != null) ...[
              const SectionTitle('Kelas'),
              for (final kelas in subject.kelas)
                ChoiceRow(
                  title: 'Kelas $kelas',
                  selected: kelas == _kelas,
                  onSelected: widget.enabled
                      ? () => _chooseClass(subject, kelas)
                      : null,
                ),
            ],
            if (_kelas != null) ...[
              const SectionTitle('Elemen Capaian Pembelajaran'),
              if (_error != null)
                ErrorCard(message: _error!)
              else if (cps == null)
                Text(
                  'Memuat elemen.',
                  style: AppType.bodyMedium.copyWith(color: AppColors.white),
                )
              else if (cps.isEmpty)
                const EmptyState(
                  message: 'Belum ada Capaian Pembelajaran untuk kelas ini.',
                )
              else
                for (final cp in cps)
                  ChoiceRow(
                    title: cp.element,
                    subtitle: 'Fase ${cp.fase}, kode ${cp.code}',
                    semanticLabel:
                        '${cp.element}. Fase ${cp.fase}, kode '
                        '${cp.code.split('.').join(' ')}',
                    selected: cp.code == _code,
                    onSelected: widget.enabled ? () => _chooseCp(cp) : null,
                  ),
            ],
          ],
        );
      },
    );
  }
}
