import 'package:flutter/material.dart';

import '../../data/chat_tab.dart';
import '../../models/models.dart';
import '../../services/announce.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/playful.dart';
import '../../widgets/search_box.dart';

/// Pemilih materi untuk tab Tanya AI: materi terbit dari semua kelas siswa,
/// dikelompokkan per kelas, dengan kolom cari. Jumlah materi diumumkan saat
/// layar dibuka. Memilih satu materi menutup layar dan mengembalikan
/// [ChatTarget].
class MaterialPickerScreen extends StatefulWidget {
  const MaterialPickerScreen({
    super.key,
    required this.groups,
    this.selectedId,
  });

  final List<(Subject, List<LessonMaterial>)> groups;
  final String? selectedId;

  @override
  State<MaterialPickerScreen> createState() => _MaterialPickerScreenState();
}

class _MaterialPickerScreenState extends State<MaterialPickerScreen> {
  final _query = SearchQuery();

  int get _total =>
      widget.groups.fold(0, (sum, group) => sum + group.$2.length);

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final classes = widget.groups.where((g) => g.$2.isNotEmpty).length;
      announce(
        _total == 0
            ? 'Belum ada materi terbit.'
            : '$_total materi dari $classes kelas.',
      );
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _matches(Subject subject, LessonMaterial m) {
    final q = _query.value;
    if (q.isEmpty) return true;
    return normalizeQuery('${m.title} ${subject.name}').contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = [
      for (final (subject, materials) in widget.groups)
        (
          subject,
          [
            for (final m in materials)
              if (_matches(subject, m)) m,
          ],
        ),
    ].where((g) => g.$2.isNotEmpty).toList();
    final shown = filtered.fold(0, (sum, g) => sum + g.$2.length);
    final searching = _query.value.isNotEmpty;
    return PurpleScaffold(
      appBar: aprevoAppBar('Pilih materi'),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Semantics(
              header: true,
              child: Text(
                'Mau tanya tentang materi apa?',
                style: AppType.headlineMedium.copyWith(color: AppColors.white),
              ),
            ),
            const SizedBox(height: 12),
            if (_total == 0)
              const EmptyState(
                message:
                    'Belum ada materi terbit. Gabung ke kelas lewat tab '
                    'Belajar, atau tunggu gurumu menerbitkan materi.',
              )
            else
              SearchBox(
                query: _query,
                label: 'Cari materi',
                status: searching ? searchStatus(shown, 'materi') : null,
              ),
            for (final (subject, materials) in filtered) ...[
              SectionTitle('Kelas ${subject.name}'),
              for (final m in materials)
                ListRow(
                  key: ValueKey('pilih-${m.id}'),
                  icon: m.id == widget.selectedId
                      ? Icons.check_circle
                      : Icons.menu_book_outlined,
                  title: m.title,
                  subtitle: m.id == widget.selectedId
                      ? 'Sedang ditanyakan'
                      : null,
                  semanticLabel:
                      '${m.title}, kelas ${subject.name}'
                      '${m.id == widget.selectedId ? ', sedang dipilih' : ''}',
                  onTap: () => Navigator.pop(
                    context,
                    ChatTarget(
                      materialId: m.id,
                      materialTitle: m.title,
                      subjectName: subject.name,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
