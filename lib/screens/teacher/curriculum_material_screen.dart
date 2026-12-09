import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/curriculum.dart';
import '../../models/models.dart';
import '../../services/a11y_focus.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../services/pronunciation.dart';
import '../../theme/app_theme.dart';
import '../../widgets/choice_row.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/official_books.dart';
import '../../widgets/playful.dart';
import 'material_editor_screen.dart';
import 'new_material_screen.dart' show kConversionPollInterval;

/// Guru membuat materi baru yang disusun AI dari Capaian Pembelajaran
/// Kurikulum Merdeka: pilih mata pelajaran, kelas, elemen CP, dan panjang
/// materi. Hasilnya draf yang wajib diperiksa guru sebelum terbit.
///
/// Pilihan bertahap memakai [ChoiceRow] (seperti tombol radio), dan setiap
/// tahap berikutnya muncul tepat di bawahnya, jadi TalkBack dan NVDA cukup
/// bergerak maju. Setiap pilihan diumumkan beserta langkah berikutnya.
class CurriculumMaterialScreen extends StatefulWidget {
  const CurriculumMaterialScreen({
    super.key,
    required this.subject,
    this.pollInterval = kConversionPollInterval,
  });

  final Subject subject;
  final Duration pollInterval;

  @override
  State<CurriculumMaterialScreen> createState() =>
      _CurriculumMaterialScreenState();
}

enum _Status { info, working, success, error }

class _CurriculumMaterialScreenState extends State<CurriculumMaterialScreen> {
  final _topic = TextEditingController();
  final _title = TextEditingController();
  final _statusKey = GlobalKey(debugLabel: 'status kurikulum');

  CurriculumSubject? _mapel;
  int? _kelas;
  List<CurriculumCp>? _cps;
  String? _cpsError;
  CurriculumCp? _cp;
  List<BookLink>? _books;
  MaterialLength _length = MaterialLength.medium;

  LessonMaterial? _material;
  Timer? _poll;
  bool _done = false;
  String? _status;
  _Status _statusKind = _Status.info;
  int _statusSerial = 0;

  bool get _working => _statusKind == _Status.working;
  bool get _locked => _working || _done;

  @override
  void dispose() {
    _poll?.cancel();
    _topic.dispose();
    _title.dispose();
    super.dispose();
  }

  void _setStatus(_Status kind, String? message) {
    if (kind == _statusKind && message == _status) return;
    setState(() {
      _statusKind = kind;
      _status = message;
      _statusSerial++;
    });
  }

  void _chooseSubject(CurriculumSubject mapel) {
    setState(() {
      _mapel = mapel;
      _kelas = null;
      _cps = null;
      _cpsError = null;
      _cp = null;
      _books = null;
    });
    announce('${mapel.name} dipilih. Berikutnya pilih kelas.');
  }

  Future<void> _chooseClass(int kelas) async {
    final mapel = _mapel!;
    setState(() {
      _kelas = kelas;
      _cps = null;
      _cpsError = null;
      _cp = null;
      _books = null;
    });
    announce('Kelas $kelas dipilih. Memuat elemen Capaian Pembelajaran.');
    _loadBooks(mapel, kelas);
    try {
      final cps = await store.curriculumCps(mapel.mapel, kelas);
      if (!mounted || _kelas != kelas || _mapel != mapel) return;
      setState(() => _cps = cps);
      announce(
        cps.isEmpty
            ? 'Belum ada Capaian Pembelajaran ${mapel.name} untuk kelas $kelas.'
            : '${cps.length} elemen Capaian Pembelajaran ${mapel.name} kelas '
                  '$kelas. Pilih satu.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _cpsError = 'Elemen belum bisa dimuat. ${e.message}');
    }
  }

  /// Tautan buku resmi hanya pelengkap: kalau gagal dimuat, kartunya tidak
  /// tampil dan pilihan CP tetap bisa dipakai.
  Future<void> _loadBooks(CurriculumSubject mapel, int kelas) async {
    try {
      final books = await store.curriculumBooks(mapel.mapel, kelas);
      if (!mounted || _kelas != kelas || _mapel != mapel) return;
      setState(() => _books = books);
    } on ApiException catch (_) {}
  }

  void _chooseCp(CurriculumCp cp) {
    setState(() => _cp = cp);
    announce(
      '${cp.element} dipilih. Deskripsi Capaian Pembelajaran tampil di '
      'bawahnya, lalu pilih panjang materi.',
    );
  }

  void _chooseLength(MaterialLength length) {
    setState(() => _length = length);
    announce('${length.label}, ${length.pages}, dipilih.');
  }

  Future<void> _create() async {
    final cp = _cp;
    if (cp == null) {
      _setStatus(
        _Status.error,
        'Pilih mata pelajaran, kelas, dan elemen Capaian Pembelajaran dulu.',
      );
      return;
    }
    _setStatus(_Status.working, 'Meminta AI menyusun materi.');
    try {
      final material = await store.createCurriculumMaterial(
        widget.subject,
        cp: cp,
        length: _length,
        topic: _topic.text,
        title: _title.text,
      );
      if (!mounted) return;
      setState(() => _material = material);
      _onConversion(material.conversion);
    } on ApiException catch (e) {
      if (!mounted) return;
      _setStatus(_Status.error, 'Materi belum bisa dibuat. ${e.message}');
    }
  }

  void _onConversion(MaterialConversion conversion) {
    if (conversion.processing) {
      _setStatus(_Status.working, conversion.message);
      _poll?.cancel();
      _poll = Timer(widget.pollInterval, _check);
      return;
    }
    if (conversion.failed) {
      _failed(conversion);
      return;
    }
    _finished(conversion);
  }

  Future<void> _check() async {
    final material = _material;
    if (material == null || !mounted) return;
    try {
      final conversion = await store.materialConversion(material.id);
      if (!mounted) return;
      _onConversion(conversion);
    } on ApiException catch (_) {
      if (!mounted) return;
      _poll = Timer(widget.pollInterval, _check);
    }
  }

  /// Materi yang gagal dihapus, supaya tidak menumpuk sebagai draf kosong.
  Future<void> _failed(MaterialConversion conversion) async {
    final material = _material;
    try {
      if (material != null) await store.deleteFailedMaterial(material.id);
    } on ApiException catch (_) {
      // Tetap tampil di daftar materi sebagai "Gagal diproses".
    }
    if (!mounted) return;
    setState(() => _material = null);
    _setStatus(
      _Status.error,
      'Materi gagal dibuat. ${conversion.error ?? ''}'.trim(),
    );
    moveScreenReaderFocus(_statusKey);
  }

  Future<void> _finished(MaterialConversion conversion) async {
    final material = await store
        .teacherMaterial(widget.subject.id, _material!.id)
        .catchError((_) => _material!);
    if (!mounted) return;
    setState(() {
      _material = material;
      _done = true;
    });
    _setStatus(
      _Status.success,
      '${conversion.step ?? 'Selesai.'} Materi draf ${material.title} dibuat '
      'AI berdasarkan CP ${_cp!.code}. Periksa kembali isinya sebelum terbit.',
    );
    moveScreenReaderFocus(_statusKey);
  }

  void _openEditor() {
    final material = _material;
    if (material == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MaterialEditorScreen(subject: widget.subject, material: material),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Materi dari kurikulum'),
      body: SafeArea(
        child: LoadView<List<CurriculumSubject>>(
          loadingMessage: 'Memuat daftar mata pelajaran.',
          load: store.curriculumSubjects,
          listenToStore: false,
          builder: (context, subjects, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _intro(),
              const SizedBox(height: 16),
              ..._subjectStep(subjects),
              if (_mapel != null) ..._classStep(_mapel!),
              if (_books != null && _books!.isNotEmpty) ...[
                const SizedBox(height: 8),
                OfficialBooksCard(
                  links: _books!,
                  title: 'Buku teks resmi ${_mapel!.name} kelas $_kelas',
                ),
                const SizedBox(height: 8),
              ],
              if (_kelas != null) ..._cpStep(),
              if (_cp != null) ...[
                _CpCard(cp: _cp!),
                const SizedBox(height: 16),
                ..._detailsStep(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _intro() => HeroCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Pill(
          widget.subject.name,
          icon: Icons.folder_outlined,
          color: const Color(0x33FFFFFF),
          textColor: AppColors.white,
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: const Text(
            'Buat materi dari kurikulum',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: AppColors.white,
            ),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'AI menyusun materi baru sesuai Capaian Pembelajaran Kurikulum '
          'Merdeka, tanpa gambar dan ramah pembaca layar. Hasilnya masuk '
          'sebagai draf yang wajib kamu periksa sebelum terbit.',
          style: TextStyle(color: AppColors.white),
        ),
      ],
    ),
  );

  List<Widget> _subjectStep(List<CurriculumSubject> subjects) => [
    const SectionTitle('1. Mata pelajaran'),
    if (subjects.isEmpty)
      const EmptyState(message: 'Belum ada data Capaian Pembelajaran.'),
    for (final s in subjects)
      ChoiceRow(
        title: s.name,
        subtitle: 'Kelas ${s.kelas.first} sampai ${s.kelas.last}',
        selected: _mapel?.mapel == s.mapel,
        onSelected: _locked ? null : () => _chooseSubject(s),
      ),
  ];

  List<Widget> _classStep(CurriculumSubject mapel) => [
    const SectionTitle('2. Kelas'),
    for (final kelas in mapel.kelas)
      ChoiceRow(
        title: 'Kelas $kelas',
        subtitle: _faseOf(mapel, kelas),
        selected: _kelas == kelas,
        onSelected: _locked ? null : () => _chooseClass(kelas),
      ),
  ];

  String _faseOf(CurriculumSubject mapel, int kelas) {
    final fases = [
      for (final f in mapel.fases)
        if (f.kelas.contains(kelas)) f.fase,
    ];
    return 'Fase ${fases.join(' dan ')}';
  }

  List<Widget> _cpStep() {
    final cps = _cps;
    return [
      const SectionTitle('3. Elemen Capaian Pembelajaran'),
      if (_cpsError != null)
        ErrorCard(message: _cpsError!)
      else if (cps == null)
        Semantics(
          liveRegion: true,
          child: Text(
            'Memuat elemen.',
            style: AppType.bodyMedium.copyWith(color: AppColors.white),
          ),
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
                '${cp.element}. Fase ${cp.fase}, kode ${_spell(cp.code)}',
            selected: _cp?.code == cp.code,
            onSelected: _locked ? null : () => _chooseCp(cp),
          ),
    ];
  }

  List<Widget> _detailsStep() => [
    const SectionTitle('4. Panjang materi'),
    for (final length in MaterialLength.values)
      ChoiceRow(
        title: length.label,
        subtitle: length.pages,
        selected: _length == length,
        onSelected: _locked ? null : () => _chooseLength(length),
      ),
    const SizedBox(height: 8),
    TextField(
      controller: _topic,
      enabled: !_locked,
      maxLength: 200,
      textCapitalization: TextCapitalization.sentences,
      decoration: fieldDecoration('Topik (boleh dikosongkan)'),
    ),
    Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        'Misalnya "persamaan linear satu variabel". Kalau kosong, AI memilih '
        'bagian CP yang paling mendasar.',
        style: AppType.bodySmall.copyWith(color: AppColors.white),
      ),
    ),
    TextField(
      controller: _title,
      enabled: !_locked,
      maxLength: 200,
      textCapitalization: TextCapitalization.sentences,
      decoration: fieldDecoration('Judul materi (boleh dikosongkan)'),
    ),
    Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        'Kalau kosong, judul dibuat AI.',
        style: AppType.bodySmall.copyWith(color: AppColors.white),
      ),
    ),
    KeyedSubtree(
      key: _statusKey,
      child: _status == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _statusCard(),
            ),
    ),
    if (!_done)
      PrimaryButton(
        label: _working ? 'Sedang disusun AI...' : 'Buat materi dengan AI',
        icon: Icons.auto_awesome,
        onPressed: _working ? null : _create,
      )
    else
      PrimaryButton(
        label: 'Lanjut periksa materi, jadwal, dan soal',
        icon: Icons.arrow_forward,
        onPressed: _openEditor,
      ),
  ];

  Widget _statusCard() {
    final message = _status!;
    final key = ValueKey('status-$_statusSerial');
    if (_statusKind == _Status.error) {
      return ErrorCard(key: key, message: message);
    }
    return Semantics(
      key: key,
      container: true,
      liveRegion: true,
      label: message,
      excludeSemantics: true,
      child: AppCard(
        color: _statusKind == _Status.success
            ? AppColors.highlight
            : AppColors.white,
        child: Row(
          children: [
            Icon(
              _statusKind == _Status.success
                  ? Icons.check_circle
                  : Icons.hourglass_top,
              color: AppColors.primary,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(message, style: AppType.bodyMedium)),
          ],
        ),
      ),
    );
  }
}

/// Kode CP untuk screen reader: titik diganti spasi supaya tidak dibaca
/// "titik", misalnya "MAT D ALJ".
String _spell(String code) => code.split('.').join(' ');

/// Deskripsi CP yang dipilih, supaya guru tahu materi akan membahas apa.
class _CpCard extends StatelessWidget {
  const _CpCard({required this.cp});

  final CurriculumCp cp;

  @override
  Widget build(BuildContext context) {
    final note = cp.note;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Capaian Pembelajaran ${cp.element}, Fase ${cp.fase}',
              style: AppType.titleMedium,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            cp.description,
            semanticsLabel: readAloudLabel(cp.description),
            style: AppType.bodyMedium,
          ),
          if (note != null) ...[
            const SizedBox(height: 8),
            Text('Catatan: $note', style: AppType.bodySmall),
          ],
          if (cp.source.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Sumber: Keputusan Kepala BSKAP Nomor ${cp.source}.',
              style: AppType.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
