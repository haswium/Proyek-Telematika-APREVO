import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/models.dart';
import '../../services/api_client.dart';
import '../../services/announce.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/playful.dart';
import '../student/section_reader_screen.dart';
import 'generate_questions_screen.dart';
import 'material_images_screen.dart';
import 'material_tables_screen.dart';
import 'odi_questions_screen.dart';
import 'question_form_screen.dart';
import 'quiz_schedule_screen.dart';
import 'results_screen.dart';
import 'section_text_screen.dart';
import 'share_to_bank_screen.dart';

/// Data editor: materi beserta soal tersimpan pre-test dan post-test, dan
/// gambarnya.
class _EditorData {
  _EditorData(this.material, this.quizzes, this.images);

  final LessonMaterial material;
  final Map<TestKind, TeacherQuiz?> quizzes;
  final List<PageImage> images;

  int get pendingImages => images.where((i) => i.needsDescription).length;

  /// Jenis soal yang sudah dipakai soal tersimpan, atau `null`.
  GameType? get savedType {
    for (final q in quizzes.values) {
      if (q?.type != null) return q!.type;
    }
    return null;
  }

  int savedCount(TestKind kind) => quizzes[kind]?.questions.length ?? 0;
}

/// Guru mengatur satu materi: sub-bab hasil PDF, jadwal dan soal pre-test
/// serta post-test, lalu publikasi.
///
/// Satu materi memakai SATU jenis soal. Soal baru disusun dulu sebagai draf
/// di aplikasi (manual atau lewat AI), bisa diubah dan dihapus, lalu
/// dikirim ke server sekaligus. Soal yang sudah tersimpan hanya bisa
/// dilihat, karena backend belum punya endpoint ubah atau hapus soal.
class MaterialEditorScreen extends StatefulWidget {
  const MaterialEditorScreen({
    super.key,
    required this.subject,
    required this.material,
  });

  final Subject subject;
  final LessonMaterial material;

  @override
  State<MaterialEditorScreen> createState() => _MaterialEditorScreenState();
}

class _MaterialEditorScreenState extends State<MaterialEditorScreen> {
  List<Question> _drafts(TestKind kind) =>
      store.questionDrafts(widget.material.id, kind);

  /// Kuis yang sedang dikirim.
  TestKind? _saving;
  bool _publishing = false;

  bool get _busy => _saving != null || _publishing;

  Future<_EditorData> _load() async {
    await store.resumeQuestionGeneration(widget.material.id);
    final m = await store.teacherMaterial(
      widget.subject.id,
      widget.material.id,
    );
    final pre = m.quiz(TestKind.pre);
    final post = m.quiz(TestKind.post);
    final quizzes = await Future.wait([
      pre == null ? Future.value(null) : store.teacherQuiz(pre),
      post == null ? Future.value(null) : store.teacherQuiz(post),
    ]);
    final images = await store.teacherImages(m.id);
    return _EditorData(m, {
      TestKind.pre: quizzes[0],
      TestKind.post: quizzes[1],
    }, images);
  }

  Future<void> _shareToBank(LessonMaterial m) async {
    final message = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => ShareToBankScreen(material: m)),
    );
    if (message == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => announce(message));
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _schedule(TestKind kind, QuizInfo? existing) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => QuizScheduleScreen(
          materialId: widget.material.id,
          kind: kind,
          existing: existing,
        ),
      ),
    );
    // Store memberi tahu LoadView untuk memuat ulang setelah tersimpan.
  }

  Future<void> _addOrEdit(TestKind kind, GameType type, {int? index}) async {
    final list = _drafts(kind);
    final result = await Navigator.push<Question>(
      context,
      MaterialPageRoute(
        builder: (_) => QuestionFormScreen(
          type: type,
          initial: index == null ? null : list[index],
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        list.add(result);
      } else {
        list[index] = result;
      }
    });
    announce(
      index == null
          ? 'Soal draf ${kind.label} ditambahkan. Jangan lupa simpan ke '
                'server.'
          : 'Soal draf ${kind.label} diubah.',
    );
  }

  void _copyPreToPost(_EditorData data) {
    final pre = [
      ...?data.quizzes[TestKind.pre]?.questions,
      ..._drafts(TestKind.pre),
    ];
    setState(() {
      _drafts(TestKind.post).addAll([
        // Disalin sebagai draf baru (tanpa id) supaya dikirim ke post-test.
        for (final q in pre)
          Question(
            prompt: q.prompt,
            options: q.options,
            correctIndex: q.correctIndex,
            answerText: q.answerText,
            explanation: q.explanation,
            aiGenerated: q.aiGenerated,
          ),
      ]);
    });
    _toast('${pre.length} soal pre-test disalin ke draf post-test.');
  }

  Future<void> _saveDrafts(TestKind kind, QuizInfo quiz, GameType type) async {
    final drafts = _drafts(kind);
    if (drafts.isEmpty) return;
    setState(() => _saving = kind);
    announce('Menyimpan ${drafts.length} soal ${kind.label}.');
    try {
      await store.addQuestions(quiz.id, type, List.of(drafts));
      if (!mounted) return;
      final count = drafts.length;
      setState(() {
        _saving = null;
        drafts.clear();
        store.dismissQuestionMessage(widget.material.id, kind);
      });
      _toast('$count soal ${kind.label} tersimpan di server.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = null);
      _toast('Soal ${kind.label} belum tersimpan. ${e.message}');
    }
  }

  void _openImages(LessonMaterial m) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            MaterialImagesScreen(materialId: m.id, materialTitle: m.title),
      ),
    );
  }

  Future<void> _setPublished(_EditorData data, bool value) async {
    if (value) {
      if (data.pendingImages > 0) {
        _toast(
          'Belum bisa terbit: ${data.pendingImages} gambar belum '
          'dideskripsikan atau ditandai dekoratif.',
        );
        return;
      }
      final missing = [
        for (final kind in TestKind.values)
          if (data.savedCount(kind) == 0) kind.label,
      ];
      if (missing.isNotEmpty) {
        _toast('Simpan dulu minimal satu soal untuk ${missing.join(' dan ')}.');
        return;
      }
    }
    setState(() => _publishing = true);
    try {
      await store.setPublished(data.material.id, value);
      if (!mounted) return;
      setState(() => _publishing = false);
      _toast(value ? 'Materi dipublikasikan.' : 'Materi jadi draf.');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _publishing = false);
      _toast('Status materi belum berubah. ${e.message}');
    }
  }

  /// Dua langkah: dialog pertama menyebut apa saja yang ikut terhapus,
  /// dialog kedua meminta kepastian dan menjalankan penghapusan. Fokus awal
  /// TalkBack di Batal pada keduanya. Berhasil: kembali ke halaman kelas
  /// dengan judul materi, yang lalu menampilkan "Materi (judul) dihapus".
  Future<void> _deleteDraft(LessonMaterial m) async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (context) => DeleteDraftFirstDialog(title: m.title),
    );
    if (proceed != true || !mounted) return;
    final deleted = await showDialog<bool>(
      context: context,
      // Tidak tertutup tanpa sengaja selama penghapusan berjalan.
      barrierDismissible: false,
      builder: (_) => DeleteDraftConfirmDialog(material: m),
    );
    if (deleted != true || !mounted) return;
    Navigator.pop(context, m.title);
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar(widget.material.title),
      body: SafeArea(
        child: LoadView<_EditorData>(
          loadingMessage: 'Memuat materi ${widget.material.title}.',
          load: _load,
          builder: (context, data, _) => _body(data),
        ),
      ),
    );
  }

  Widget _body(_EditorData data) {
    final m = data.material;
    final subject = widget.subject;
    final savedType = data.savedType;
    final type = savedType ?? store.draftType(m.id) ?? GameType.quiz;
    final typeLocked =
        savedType != null ||
        store.hasQuestionDrafts(m.id) ||
        store.isGeneratingQuestions(m.id);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (m.aiNotice != null) ...[
          AiNoticeCard(message: m.aiNotice!),
          const SizedBox(height: 16),
        ],
        if (m.hiddenImages > 0) ...[
          HiddenImagesWarning(material: m),
          const SizedBox(height: 16),
        ],
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Pill(
                    subject.name,
                    icon: Icons.folder_outlined,
                    color: const Color(0x33FFFFFF),
                    textColor: AppColors.white,
                  ),
                  Pill(
                    'Soal ${type.label}',
                    icon: gameIcon(type),
                    color: const Color(0x33FFFFFF),
                    textColor: AppColors.white,
                  ),
                  Pill(
                    m.published ? 'Publik' : 'Draf',
                    color: m.published
                        ? AppColors.accent
                        : const Color(0x33FFFFFF),
                    textColor: m.published ? AppColors.ink : AppColors.white,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(
                  m.title,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppColors.white,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                m.published
                    ? 'Publik, terlihat oleh siswa ${subject.name}.'
                    : 'Draf, belum terlihat oleh siswa.',
                style: const TextStyle(color: AppColors.white),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ListRow(
          icon: Icons.menu_book_outlined,
          title: 'Lihat halaman materi',
          subtitle: '${m.sectionCount} halaman',
          semanticLabel:
              'Lihat halaman materi ${m.title}. ${m.sectionCount} halaman',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => MaterialSectionsScreen(
                materialId: m.id,
                materialTitle: m.title,
              ),
            ),
          ),
        ),
        ListRow(
          icon: Icons.edit_note,
          title: 'Ubah teks halaman',
          subtitle:
              'Perbaiki hasil baca foto, transkrip audio atau video, atau '
              'teks lain',
          semanticLabel:
              'Ubah teks halaman ${m.title}. Perbaiki hasil baca foto, '
              'transkrip audio atau video, atau teks lain',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => SectionTextListScreen(
                materialId: m.id,
                materialTitle: m.title,
              ),
            ),
          ),
        ),
        ListRow(
          icon: Icons.image_outlined,
          title: 'Gambar dan deskripsi',
          subtitle: 'Periksa deskripsi AI sebelum terbit',
          semanticLabel:
              'Gambar dan deskripsi materi ${m.title}. Periksa deskripsi AI '
              'sebelum terbit',
          onTap: () => _openImages(m),
        ),
        ListRow(
          icon: Icons.table_chart_outlined,
          title: 'Tabel',
          subtitle: 'Periksa isi tabel dari PDF sebelum terbit',
          semanticLabel:
              'Tabel materi ${m.title}. Periksa isi tabel dari PDF sebelum '
              'terbit',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => MaterialTablesScreen(
                materialId: m.id,
                materialTitle: m.title,
              ),
            ),
          ),
        ),
        ListRow(
          icon: Icons.question_answer_outlined,
          title: 'Pertanyaan siswa ke Odi',
          subtitle: 'Apa yang ditanyakan siswa tentang materi ini',
          semanticLabel: 'Pertanyaan siswa ke Odi untuk materi ${m.title}',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  OdiQuestionsScreen(materialId: m.id, materialTitle: m.title),
            ),
          ),
        ),
        if (m.published)
          ListRow(
            icon: Icons.share_outlined,
            title: 'Bagikan ke bank materi',
            subtitle: 'Guru lain bisa membaca dan menyalinnya',
            semanticLabel:
                'Bagikan ${m.title} ke bank materi. Guru lain bisa membaca '
                'dan menyalinnya',
            onTap: () => _shareToBank(m),
          ),
        ListRow(
          icon: Icons.insights_outlined,
          title: 'Hasil siswa',
          subtitle: 'Nilai pre-test dan post-test tiap siswa',
          semanticLabel: 'Hasil siswa untuk materi ${m.title}',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => MaterialResultScreen(
                subjectId: subject.id,
                materialId: m.id,
                materialTitle: m.title,
              ),
            ),
          ),
        ),
        const SectionTitle('Jenis soal materi ini'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in GameType.values)
              AppChoiceChip(
                icon: gameIcon(t),
                label: t.label,
                selected: type == t,
                onSelected: typeLocked
                    ? null
                    : (_) => setState(() => store.setDraftType(m.id, t)),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Text(
            typeLocked
                ? 'Jenis soal terkunci karena sudah ada soal.'
                : 'Satu materi memakai satu jenis soal untuk pre-test dan '
                      'post-test.',
            style: AppType.bodySmall,
          ),
        ),
        for (final kind in TestKind.values) ..._testSection(data, kind, type),
        const SizedBox(height: 16),
        if (!m.published && data.pendingImages > 0) ...[
          PendingImagesCard(images: data.images),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.image_outlined),
            label: const Text('Lengkapi gambar'),
            onPressed: () => _openImages(m),
          ),
          const SizedBox(height: 16),
        ],
        AppCard(
          color: m.published ? AppColors.mint : AppColors.soft,
          borderColor: AppColors.ink,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          // Material transparan: ListTile menggambar efek sentuhnya di
          // Material terdekat, yang tertutup latar AppCard.
          child: Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              value: m.published,
              onChanged: _busy ? null : (v) => _setPublished(data, v),
              title: Text('Publikasikan ke siswa', style: AppType.titleMedium),
              subtitle: Text(
                _publishing
                    ? 'Sedang menyimpan...'
                    : m.published
                    ? 'Siswa ${subject.name} bisa melihat materi ini'
                    : 'Masih draf, siswa belum bisa melihat',
                style: AppType.bodySmall,
              ),
            ),
          ),
        ),
        if (!m.published) ...[
          // Paling bawah dan berjarak, supaya tidak tertekan tanpa sengaja.
          const SizedBox(height: 64),
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: const Text('Hapus materi draf'),
            onPressed: _busy ? null : () => _deleteDraft(m),
          ),
        ],
      ],
    );
  }

  List<Widget> _testSection(_EditorData data, TestKind kind, GameType type) {
    final label = kind.label;
    final teacherQuiz = data.quizzes[kind];
    final info = data.material.quiz(kind);
    if (info == null) {
      return [
        SectionTitle(label),
        Text(
          'Belum ada $label. Buat dulu dengan jadwal buka dan tenggatnya.',
          style: AppType.bodyMedium,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.event_outlined),
          label: Text('Buat $label'),
          onPressed: _busy ? null : () => _schedule(kind, null),
        ),
        const SizedBox(height: 16),
      ];
    }
    final saved = teacherQuiz?.questions ?? const <Question>[];
    final drafts = _drafts(kind);
    final preCount =
        data.savedCount(TestKind.pre) + _drafts(TestKind.pre).length;
    final generation = store.questionGeneration(data.material.id, kind);
    final generating = generation?.running ?? false;
    return [
      SectionTitle('$label (${saved.length} soal tersimpan)'),
      Text('${info.scheduleText}.', style: AppType.bodyMedium),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.edit_calendar_outlined),
        label: Text('Ubah jadwal $label'),
        onPressed: _busy ? null : () => _schedule(kind, info),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < saved.length; i++)
        ListRow(
          icon: gameIcon(type),
          title: 'Soal ${i + 1}',
          subtitle: saved[i].prompt,
          semanticLabel:
              '$label soal ${i + 1}, tersimpan. ${saved[i].prompt}. Jawaban '
              'benar: ${saved[i].correctText(type)}',
        ),
      for (var i = 0; i < drafts.length; i++)
        ListRow(
          icon: Icons.edit_note,
          title: 'Draf soal ${saved.length + i + 1}',
          subtitle: drafts[i].prompt,
          semanticLabel:
              '$label draf soal ${saved.length + i + 1}, belum tersimpan. '
              '${drafts[i].prompt}. Jawaban benar: '
              '${drafts[i].correctText(type)}. Penjelasan: '
              '${drafts[i].explanation ?? 'belum ada'}. Ketuk untuk ubah',
          onTap: _busy ? null : () => _addOrEdit(kind, type, index: i),
          trailing: IconButton(
            tooltip: 'Hapus draf $label soal ${saved.length + i + 1}',
            color: AppColors.danger,
            constraints: const BoxConstraints(
              minWidth: kTouchTarget,
              minHeight: kTouchTarget,
            ),
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy
                ? null
                : () {
                    setState(() => drafts.removeAt(i));
                    // Tombol yang difokus TalkBack ikut hilang, jadi beri tahu.
                    announce('Draf $label soal ${i + 1} dihapus.');
                  },
          ),
        ),
      // Sudah diumumkan oleh store, jadi bukan liveRegion. Teks ini untuk
      // guru yang baru sampai ke layar ini.
      if (generating || generation?.message != null) ...[
        Semantics(
          container: true,
          child: Text(
            generating ? 'Sedang membuat soal $label' : generation!.message!,
            style: AppType.bodyMedium,
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (drafts.isNotEmpty) ...[
        PrimaryButton(
          label: _saving == kind
              ? 'Menyimpan...'
              : 'Simpan ${drafts.length} soal $label ke server',
          icon: Icons.cloud_upload_outlined,
          onPressed: _busy ? null : () => _saveDrafts(kind, info, type),
        ),
        const SizedBox(height: 12),
      ],
      OutlinedButton.icon(
        icon: const Icon(Icons.add),
        label: Text('Tambah soal $label'),
        onPressed: _busy ? null : () => _addOrEdit(kind, type),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        icon: const Icon(Icons.auto_awesome),
        label: Text('Buat soal $label dengan AI'),
        onPressed: _busy || generating
            ? null
            : () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => GenerateQuestionsScreen(
                    subject: widget.subject,
                    material: data.material,
                    kind: kind,
                  ),
                ),
              ),
      ),
      if (kind == TestKind.post &&
          saved.isEmpty &&
          drafts.isEmpty &&
          preCount > 0) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.copy_all),
          label: const Text('Salin soal dari pre-test'),
          onPressed: _busy ? null : () => _copyPreToPost(data),
        ),
      ],
      const SizedBox(height: 16),
    ];
  }
}

/// Langkah pertama hapus materi draf: apa saja yang ikut terhapus.
class DeleteDraftFirstDialog extends StatelessWidget {
  const DeleteDraftFirstDialog({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(
      minimumSize: const Size(kTouchTarget, kTouchTarget),
    );
    return AlertDialog(
      title: Text('Hapus materi $title?'),
      semanticLabel: 'Hapus materi $title?',
      content: Text(
        'Semua halaman, gambar, soal pre-test dan post-test, serta file asli '
        'materi ini ikut terhapus. Siswa belum melihatnya karena masih draf.',
        style: AppType.bodyMedium,
      ),
      actions: [
        TextButton(
          autofocus: true,
          style: style,
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Batal'),
        ),
        TextButton(
          style: style,
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Lanjutkan'),
        ),
      ],
    );
  }
}

/// Langkah kedua: kepastian terakhir, lalu penghapusan di server.
class DeleteDraftConfirmDialog extends StatefulWidget {
  const DeleteDraftConfirmDialog({super.key, required this.material});

  final LessonMaterial material;

  @override
  State<DeleteDraftConfirmDialog> createState() =>
      _DeleteDraftConfirmDialogState();
}

class _DeleteDraftConfirmDialogState extends State<DeleteDraftConfirmDialog> {
  bool _busy = false;
  String? _error;
  int _errorSerial = 0;

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    announce('Sedang menghapus materi.');
    try {
      await store.deleteMaterial(widget.material.id);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Materi belum terhapus. ${e.message}';
        _errorSerial++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.material.title;
    final style = TextButton.styleFrom(
      minimumSize: const Size(kTouchTarget, kTouchTarget),
    );
    return AlertDialog(
      title: Text('Yakin hapus $title?'),
      semanticLabel: 'Yakin hapus $title?',
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Materi yang dihapus tidak bisa dikembalikan.',
              style: AppType.bodyMedium,
            ),
            if (_busy) ...[
              const SizedBox(height: 12),
              Text('Sedang menghapus materi.', style: AppType.bodyMedium),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              ErrorCard(key: ErrorCard.keyFor(_errorSerial), message: _error!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          autofocus: true,
          style: style,
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Batal'),
        ),
        TextButton(
          style: style,
          onPressed: _busy ? null : _delete,
          child: const Text('Ya, hapus materi'),
        ),
      ],
    );
  }
}

/// Peringatan untuk materi yang disusun AI. Tampil paling atas dan dibaca
/// pertama oleh TalkBack, supaya guru memeriksa isinya sebelum terbit.
class AiNoticeCard extends StatelessWidget {
  const AiNoticeCard({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: message,
    excludeSemantics: true,
    child: AppCard(
      color: AppColors.highlight,
      child: Row(
        children: [
          const Icon(Icons.auto_awesome, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: AppType.bodyMedium)),
        ],
      ),
    ),
  );
}
