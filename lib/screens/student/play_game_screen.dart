import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../data/app_store.dart';
import '../../models/models.dart';
import '../../services/pronunciation.dart';
import '../../services/api_client.dart';
import '../../services/a11y_focus.dart';
import '../../services/announce.dart';
import '../../services/sound_effects.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/mascot.dart';
import '../../widgets/playful.dart';
import 'result_screen.dart';

/// Layar pengerjaan pre-test atau post-test satu materi.
///
/// Soal diambil dari backend lalu percobaan dimulai (atau dilanjutkan kalau
/// ada yang belum dikumpulkan). Sebelum soal pertama tampil ringkasan tes
/// (jenis tes, jenis dan jumlah soal, cara menjawab) dengan tombol Mulai.
/// Tiap jawaban dikirim ke server dan hanya dijawab benar atau salah; jawaban
/// benar dan pembahasan baru terbuka setelah tenggat kuis lewat.
///
/// Urutan fokus TalkBack (lihat angka OrdinalSortKey): 1 nomor dan jenis
/// soal, 4 pertanyaan, 5 pilihan jawaban, 6 tombol Periksa Jawaban, 7 status
/// memeriksa, hasil, atau error, 8 tombol Soal berikutnya. Menu atas (tombol
/// Kembali) paling akhir.
class PlayGameScreen extends StatelessWidget {
  const PlayGameScreen({
    super.key,
    required this.quiz,
    required this.materialTitle,
    required this.studentName,
    this.preTest,
  });

  final QuizInfo quiz;
  final String materialTitle;
  final String studentName;

  /// Hasil pre-test siswa, untuk dibandingkan saat post-test selesai.
  final Attempt? preTest;

  @override
  Widget build(BuildContext context) {
    final appBar = aprevoAppBar('${quiz.kind.label}: $materialTitle');
    return PurpleScaffold(
      // Isi layar dibaca dulu, tombol Kembali di menu atas paling akhir:
      // siswa tidak tersasar ke Kembali saat isi layar berganti.
      appBar: PreferredSize(
        preferredSize: appBar.preferredSize,
        child: Semantics(
          container: true,
          sortKey: const OrdinalSortKey(1),
          child: appBar,
        ),
      ),
      body: Semantics(
        container: true,
        sortKey: const OrdinalSortKey(0),
        child: SafeArea(
          child: SubjectGoneGuard(
            child: LoadView<QuizSession>(
              listenToStore: false,
              loadingMessage: 'Menyiapkan soal ${quiz.kind.label}.',
              load: () => store.startQuiz(quiz.id),
              builder: (context, session, _) => session.questions.isEmpty
                  ? const EmptyState(message: 'Kuis ini belum punya soal.')
                  : _QuizRunner(
                      session: session,
                      quiz: quiz,
                      materialTitle: materialTitle,
                      studentName: studentName,
                      preTest: preTest,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ringkasan awal tes: "Pre-test Tumbuhan. 10 soal pilihan ganda,
/// masing-masing 4 pilihan. Pilih satu jawaban, lalu tekan Periksa Jawaban."
/// Kalimat pertama menjadi judul, sisanya [QuizSummary.details].
class QuizSummary {
  QuizSummary(TestKind kind, String materialTitle, List<StudentQuestion> qs)
    : title = '${kind.label} $materialTitle',
      details = _details(qs);

  final String title;
  final String details;

  String get spoken => '$title. $details';

  static String _details(List<StudentQuestion> qs) {
    final counts = <GameType, int>{};
    for (final q in qs) {
      counts[q.type] = (counts[q.type] ?? 0) + 1;
    }
    final optionCounts = {
      for (final q in qs)
        if (q.type == GameType.quiz) q.choices.length,
    };
    String options() {
      if (optionCounts.isEmpty) return '';
      final low = optionCounts.reduce((a, b) => a < b ? a : b);
      final high = optionCounts.reduce((a, b) => a > b ? a : b);
      return low == high
          ? ', masing-masing $low pilihan'
          : ', masing-masing $low sampai $high pilihan';
    }

    if (counts.length == 1) {
      final type = counts.keys.single;
      return '${qs.length} soal ${type.spokenName}${options()}. '
          '${type.howTo}, lalu tekan Periksa Jawaban.';
    }
    final parts = [
      for (final type in GameType.values)
        if (counts[type] != null)
          '${counts[type]} ${type.spokenName}'
              '${type == GameType.quiz ? options() : ''}',
    ];
    final ways = [
      for (final type in GameType.values)
        if (counts[type] != null)
          '${_capitalize(type.spokenName)}: ${type.howTo}.',
    ];
    return '${qs.length} soal: ${parts.join('; ')}. Jenis soal diumumkan '
        'saat berganti. ${ways.join(' ')} Lalu tekan Periksa Jawaban.';
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

class _QuizRunner extends StatefulWidget {
  const _QuizRunner({
    required this.session,
    required this.quiz,
    required this.materialTitle,
    required this.studentName,
    required this.preTest,
  });

  final QuizSession session;
  final QuizInfo quiz;
  final String materialTitle;
  final String studentName;
  final Attempt? preTest;

  @override
  State<_QuizRunner> createState() => _QuizRunnerState();
}

class _QuizRunnerState extends State<_QuizRunner> {
  static const List<Choice> _trueFalse = [
    Choice('true', 'Benar'),
    Choice('false', 'Salah'),
  ];

  /// Pesan saat jawaban sedang diperiksa server, diumumkan dan ditampilkan.
  static const checkingMessage = 'Sedang memeriksa jawaban, mohon tunggu';

  /// Jarak pengingat "Masih memeriksa" selama server belum menjawab.
  static const checkingReminder = Duration(seconds: 5);

  final _answer = TextEditingController();
  final _summaryKey = GlobalKey(debugLabel: 'judul ringkasan tes');
  final _promptKey = GlobalKey(debugLabel: 'teks soal');
  final _nextKey = GlobalKey(debugLabel: 'tombol soal berikutnya');
  final _nextFocus = FocusNode(debugLabel: 'tombol soal berikutnya');

  /// `false` selama ringkasan awal tes tampil.
  bool _started = false;
  int _index = 0;
  bool _answered = false;
  bool _correct = false;
  int? _picked;
  List<Choice> _order = [];

  /// Sedang mengirim jawaban atau mengumpulkan kuis.
  bool _busy = false;

  /// Sedang menunggu server memeriksa jawaban (bagian dari [_busy]).
  bool _checking = false;
  Timer? _checkingTimer;

  /// Menunggu kartu hasil selesai dibacakan sebelum fokus pindah. Batal
  /// kalau siswa memindahkan fokus sendiri selama menunggu.
  Timer? _focusTimer;
  String? _error;
  int _errorSerial = 0;

  late final QuizSummary _summary = QuizSummary(
    widget.quiz.kind,
    widget.materialTitle,
    _questions,
  );

  List<StudentQuestion> get _questions => widget.session.questions;
  StudentQuestion get _q => _questions[_index];
  GameType get _type => _q.type;
  int get _total => _questions.length;
  bool get _isLast => _index == _total - 1;

  List<Choice> get _choices =>
      _type == GameType.trueFalse ? _trueFalse : _q.choices;

  String get _resumedNote => widget.session.resumed
      ? 'Melanjutkan ${widget.quiz.kind.label} yang belum dikumpulkan. '
      : '';

  @override
  void initState() {
    super.initState();
    _prepare();
    // Tunggu layar tampil dulu supaya pengumuman tidak tertimpa pembacaan
    // judul halaman oleh TalkBack. Fokus awal di judul ringkasan.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      announce('$_resumedNote${_summary.spoken}');
      moveScreenReaderFocus(_summaryKey);
    });
  }

  @override
  void dispose() {
    _checkingTimer?.cancel();
    _cancelAutoFocus();
    _answer.dispose();
    _nextFocus.dispose();
    super.dispose();
  }

  void _prepare() {
    _answered = false;
    _correct = false;
    _picked = null;
    _error = null;
    _answer.clear();
    // Urutan item sudah diacak server.
    _order = _type == GameType.ordering ? List<Choice>.of(_q.choices) : [];
  }

  /// "Soal 3 dari 5. Pilih satu jawaban yang benar." Kalau jenis soal
  /// berbeda dari soal sebelumnya, jenis barunya disebut dulu.
  String _questionIntro() {
    final changed = _index > 0 && _questions[_index - 1].type != _type;
    final kind = changed ? 'Jenis soal berganti: ${_type.spokenName}. ' : '';
    return 'Soal ${_index + 1} dari $_total. $kind${_type.instruction}';
  }

  void _start() {
    setState(() => _started = true);
    announce(_questionIntro());
    // Tombol Mulai hilang; fokus TalkBack pindah ke teks soal pertama.
    moveScreenReaderFocus(_promptKey);
  }

  String _letter(int i) => String.fromCharCode(65 + i);

  bool get _canSubmit {
    if (_busy || _answered) return false;
    switch (_type) {
      case GameType.quiz:
      case GameType.trueFalse:
        return _picked != null;
      case GameType.shortAnswer:
        return _answer.text.trim().isNotEmpty;
      case GameType.ordering:
        return true;
    }
  }

  StudentAnswer _studentAnswer() {
    switch (_type) {
      case GameType.quiz:
        return StudentAnswer.option(_choices[_picked!].id);
      case GameType.trueFalse:
        return StudentAnswer.boolean(_picked == 0);
      case GameType.shortAnswer:
        return StudentAnswer.text(_answer.text.trim());
      case GameType.ordering:
        return StudentAnswer.order([for (final c in _order) c.id]);
    }
  }

  void _showError(String message) {
    _stopChecking();
    setState(() {
      _busy = false;
      _error = message;
      _errorSerial++;
    });
  }

  /// Status memeriksa: diumumkan, ditandai bunyi lembut, dan diulang
  /// "Masih memeriksa" tiap [checkingReminder] selama server belum menjawab
  /// (misalnya server baru bangun).
  void _startChecking() {
    _checking = true;
    announce('$checkingMessage.');
    soundEffects.playChecking();
    _checkingTimer?.cancel();
    _checkingTimer = Timer.periodic(checkingReminder, (_) {
      if (!mounted || !_checking) return;
      announce('Masih memeriksa.');
      soundEffects.playChecking();
    });
  }

  void _stopChecking() {
    _checking = false;
    _checkingTimer?.cancel();
    _checkingTimer = null;
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _startChecking();
    });
    try {
      final correct = await store.saveAnswer(
        widget.session.attemptId,
        _q.id,
        _studentAnswer(),
      );
      if (!mounted) return;
      _stopChecking();
      setState(() {
        _busy = false;
        _answered = true;
        _correct = correct;
      });
      // Bunyi pendek (kalau tidak dimatikan di Profil), lalu TalkBack
      // membacakan kartu hasil lewat liveRegion. Setelah itu fokus pindah ke
      // tombol Soal berikutnya.
      soundEffects.playAnswer(correct: correct);
      _focusNextAfterFeedback();
    } on ApiException catch (e) {
      if (!mounted) return;
      _showError('Jawaban belum terkirim. ${e.message}');
    }
  }

  /// Waktu kira-kira TalkBack membacakan [text]. Fokus baru dipindah sesudah
  /// itu, karena pindah fokus memotong pembacaan liveRegion.
  static Duration readingTime(String text) => Duration(
    milliseconds: (600 + 60 * text.length).clamp(1200, 8000).toInt(),
  );

  /// Setelah kartu hasil dibacakan, fokus pindah ke Soal berikutnya. Kalau
  /// selama jeda itu siswa menggeser TalkBack, menyentuh layar, atau menekan
  /// Tab, perpindahan dibatalkan: fokus tidak direbut dari siswa.
  void _focusNextAfterFeedback() {
    final index = _index;
    _cancelAutoFocus();
    ScreenReaderFocusWatch.addListener(_cancelAutoFocus);
    FocusManager.instance.addListener(_cancelAutoFocus);
    _focusTimer = Timer(readingTime(_feedbackLabel()), () {
      // Lepas pemantau dulu supaya perpindahan ini tidak membatalkan diri.
      _cancelAutoFocus();
      if (!mounted || _index != index || !_answered) return;
      _nextFocus.requestFocus();
      moveScreenReaderFocus(_nextKey);
    });
  }

  void _cancelAutoFocus() {
    _focusTimer?.cancel();
    _focusTimer = null;
    ScreenReaderFocusWatch.removeListener(_cancelAutoFocus);
    FocusManager.instance.removeListener(_cancelAutoFocus);
  }

  // ---- Umpan balik -------------------------------------------------------

  String get _headline =>
      _correct ? 'Benar! Hebat!' : 'Belum tepat, tidak apa-apa.';

  /// Jawaban yang diberikan siswa, dalam kalimat.
  String _yourAnswer() {
    switch (_type) {
      case GameType.quiz:
        return 'Pilihan ${_letter(_picked!)}, ${_choices[_picked!].text}';
      case GameType.trueFalse:
        return _choices[_picked!].text;
      case GameType.shortAnswer:
        return _answer.text.trim();
      case GameType.ordering:
        return _order.map((c) => c.text).join(', lalu ');
    }
  }

  /// [_yourAnswer] untuk TalkBack, simbol matematika dibaca sebagai kata.
  String _yourAnswerSpoken() {
    switch (_type) {
      case GameType.quiz:
        return 'Pilihan ${_letter(_picked!)}, '
            '${readAloud(_choices[_picked!].text)}';
      case GameType.trueFalse:
        return _choices[_picked!].text;
      case GameType.shortAnswer:
        return readAloud(_answer.text.trim());
      case GameType.ordering:
        return _order.map((c) => readAloud(c.text)).join(', lalu ');
    }
  }

  /// Saat mengerjakan, siswa hanya diberi tahu benar atau salah. Jawaban
  /// benar dan pembahasan baru terbuka setelah tenggat.
  String _feedbackLabel() {
    final b = StringBuffer('$_headline Jawabanmu: ${_yourAnswerSpoken()}. ');
    if (!_correct) b.write('Tetap semangat, kamu pasti bisa!');
    return b.toString();
  }

  // ---- Navigasi ----------------------------------------------------------

  Future<void> _next() async {
    if (_busy) return;
    _cancelAutoFocus();
    if (_isLast) {
      await _finish();
      return;
    }
    setState(() {
      _index++;
      _prepare();
    });
    announce(_questionIntro());
    // Fokus TalkBack pindah dari tombol "Soal berikutnya" ke teks soal baru,
    // supaya siswa tidak perlu menggeser kembali ke atas.
    moveScreenReaderFocus(_promptKey);
  }

  Future<void> _finish() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    announce('Mengumpulkan jawaban.');
    try {
      final result = await store.submitAttempt(widget.session.attemptId);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ResultScreen(
            attemptId: result.attemptId,
            materialTitle: widget.materialTitle,
            kind: widget.quiz.kind,
            score: result.score,
            total: result.total,
            studentName: widget.studentName,
            deadlineAt: widget.quiz.deadlineAt,
            discussionAvailable: result.deadlinePassed,
            preTest: widget.preTest,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      _showError('Jawaban belum terkumpul. ${e.message}');
    }
  }

  void _move(int from, int delta) {
    final to = from + delta;
    if (to < 0 || to >= _order.length) return;
    setState(() {
      final item = _order.removeAt(from);
      _order.insert(to, item);
    });
    announce('${readAloud(_order[to].text)} pindah ke urutan ${to + 1}.');
  }

  // `container: true` supaya tiap bagian menjadi node sendiri; sortKey
  // hanya berlaku pada node. Key tetap per bagian supaya node tombol tidak
  // dibuat ulang saat kartu hasil muncul di atasnya (fokus TalkBack tidak
  // hilang ke tombol Kembali).
  Widget _ordered(String key, double order, Widget child) {
    return Semantics(
      key: ValueKey(key),
      container: true,
      sortKey: OrdinalSortKey(order),
      child: child,
    );
  }

  String get _nextLabel {
    if (!_isLast) return 'Soal berikutnya';
    return _busy ? 'Mengumpulkan...' : 'Kumpulkan dan lihat hasil';
  }

  @override
  Widget build(BuildContext context) {
    if (!_started) return _buildSummary();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ordered('info', 1, _buildInfo()),
          const SizedBox(height: 16),
          _ordered(
            'prompt',
            4,
            // Key per soal supaya animasi masuk terulang tiap ganti soal.
            FadeSlideIn(
              key: ValueKey('prompt-$_index'),
              child: Text(
                _q.prompt,
                key: _promptKey,
                semanticsLabel: readAloudLabel(_q.prompt),
                style: AppType.headlineMedium,
              ),
            ),
          ),
          const SizedBox(height: 20),
          _ordered('answers', 5, _buildAnswerArea()),
          const SizedBox(height: 8),
          _ordered(
            'check',
            6,
            PrimaryButton(
              label: _checking ? 'Memeriksa...' : 'Periksa Jawaban',
              icon: Icons.check,
              onPressed: _canSubmit ? _submit : null,
            ),
          ),
          const SizedBox(height: 16),
          if (_checking) ...[
            _ordered('status', 7, _buildChecking()),
            const SizedBox(height: 16),
          ],
          if (_answered) ...[
            _ordered('feedback', 7, _buildFeedback()),
            const SizedBox(height: 16),
          ],
          if (_error != null) ...[
            _ordered(
              'error',
              7,
              ErrorCard(key: ErrorCard.keyFor(_errorSerial), message: _error!),
            ),
            const SizedBox(height: 16),
          ],
          if (_answered)
            _ordered(
              'next',
              8,
              PrimaryButton(
                label: _nextLabel,
                labelKey: _nextKey,
                focusNode: _nextFocus,
                icon: Icons.arrow_forward,
                onPressed: _busy ? null : _next,
              ),
            ),
        ],
      ),
    );
  }

  /// Ringkasan sebelum soal pertama. Judulnya menerima fokus awal.
  Widget _buildSummary() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const ExcludeSemantics(
          child: Center(child: Mascot(size: 120, decorative: true)),
        ),
        const SizedBox(height: 16),
        Semantics(
          container: true,
          header: true,
          child: Text(
            _summary.title,
            semanticsLabel: readAloudLabel(_summary.title),
            key: _summaryKey,
            style: AppType.headlineMedium,
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.session.resumed) ...[
                Text(_resumedNote.trim(), style: AppType.bodyMedium),
                const SizedBox(height: 8),
              ],
              Text(_summary.details, style: AppType.bodyLarge),
              const SizedBox(height: 8),
              Text(
                'Jawaban yang sudah diperiksa tidak bisa diganti.',
                style: AppType.bodyMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        PrimaryButton(
          label: 'Mulai',
          icon: Icons.play_arrow,
          onPressed: _start,
        ),
      ],
    );
  }

  /// Nomor soal, batang progres (hanya visual), jenis soal, dan instruksi.
  Widget _buildInfo() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Soal ${_index + 1} dari $_total',
            style: AppType.titleLarge,
          ),
        ),
        const SizedBox(height: 8),
        // Batang progres hanya visual; infonya sudah ada di judul.
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: (_index + 1) / _total),
              duration: reduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 450),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 12,
                backgroundColor: AppColors.soft,
                color: AppColors.accent,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Soal ${_type.spokenName}. ${_type.instruction}',
          style: AppType.bodySmall,
        ),
      ],
    );
  }

  /// Penanda sedang memeriksa. Pesannya sudah diumumkan saat mulai, jadi
  /// tanpa liveRegion; tetap terbaca kalau siswa menggeser ke sini.
  Widget _buildChecking() {
    return Semantics(
      label: checkingMessage,
      excludeSemantics: true,
      child: AppCard(
        child: Row(
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: reduceMotion(context)
                  ? const Icon(Icons.hourglass_top, color: AppColors.ink)
                  : const CircularProgressIndicator(
                      strokeWidth: 3,
                      color: AppColors.primary,
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(checkingMessage, style: AppType.bodyLarge)),
          ],
        ),
      ),
    );
  }

  /// Kartu umpan balik: Odi, judul benar/salah, dan jawaban siswa. Dibaca
  /// TalkBack sebagai satu pesan utuh begitu muncul.
  Widget _buildFeedback() {
    final color = _correct ? AppColors.success : AppColors.danger;
    return Semantics(
      liveRegion: true,
      container: true,
      label: _feedbackLabel(),
      excludeSemantics: true,
      child: FadeSlideIn(
        key: ValueKey('feedback-$_index'),
        child: AppCard(
          color: _correct ? AppColors.successBg : AppColors.dangerBg,
          borderColor: color,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Mascot(
                    size: 76,
                    mood: _correct ? MascotMood.cheer : MascotMood.oops,
                    decorative: true,
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    _correct ? Icons.check_circle : Icons.cancel,
                    color: color,
                    size: 28,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _headline,
                      style: AppType.titleLarge.copyWith(color: color),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Jawabanmu',
                style: AppType.bodySmall.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(_yourAnswer(), style: AppType.bodyLarge),
              if (!_correct) ...[
                const SizedBox(height: 12),
                Text(
                  'Tetap semangat, kamu pasti bisa!',
                  style: AppType.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnswerArea() {
    final locked = _answered || _busy;
    switch (_type) {
      case GameType.quiz:
        return Column(
          children: [
            for (var i = 0; i < _choices.length; i++)
              Bouncy(
                child: _OptionTile(
                  badge: _letter(i),
                  label: _choices[i].text,
                  semanticLabel:
                      'Pilihan ${_letter(i)}, ${readAloud(_choices[i].text)}',
                  selected: _picked == i,
                  onTap: locked ? null : () => setState(() => _picked = i),
                ),
              ),
          ],
        );
      case GameType.trueFalse:
        return Column(
          children: [
            for (var i = 0; i < _choices.length; i++)
              Bouncy(
                child: _OptionTile(
                  badge: i == 0 ? 'B' : 'S',
                  label: _choices[i].text,
                  semanticLabel: _choices[i].text,
                  selected: _picked == i,
                  onTap: locked ? null : () => setState(() => _picked = i),
                ),
              ),
          ],
        );
      case GameType.shortAnswer:
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _answer,
            enabled: !locked,
            style: AppType.bodyLarge,
            textInputAction: TextInputAction.done,
            decoration: fieldDecoration('Jawabanmu'),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
        );
      case GameType.ordering:
        return Column(
          children: [
            for (var i = 0; i < _order.length; i++)
              _OrderRow(
                position: i + 1,
                total: _order.length,
                label: _order[i].text,
                onUp: locked || i == 0 ? null : () => _move(i, -1),
                onDown: locked || i == _order.length - 1
                    ? null
                    : () => _move(i, 1),
              ),
          ],
        );
    }
  }
}

/// Pilihan jawaban. Dibaca TalkBack sebagai satu tombol:
/// "Pilihan A, Daun, tombol" dan "dipilih" kalau sedang terpilih.
class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.badge,
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
  });

  final String badge;
  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        label: semanticLabel,
        button: true,
        selected: selected,
        enabled: onTap != null,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: selected ? AppColors.accent : AppColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: AppColors.ink, width: selected ? 3 : 2),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? AppColors.white : AppColors.lilac,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 18,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    if (selected)
                      const Icon(Icons.check_circle, color: AppColors.ink),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Satu item puzzle urutan, mengikuti desain Figma. Tanpa drag and drop:
/// dipindahkan dengan tombol "Naikkan" dan "Turunkan" yang berlabel teks.
class _OrderRow extends StatelessWidget {
  const _OrderRow({
    required this.position,
    required this.total,
    required this.label,
    required this.onUp,
    required this.onDown,
  });

  final int position;
  final int total;
  final String label;
  final VoidCallback? onUp;
  final VoidCallback? onDown;

  ButtonStyle get _moveStyle => FilledButton.styleFrom(
    backgroundColor: AppColors.lilac,
    foregroundColor: AppColors.primary,
    disabledBackgroundColor: AppColors.soft,
    disabledForegroundColor: AppColors.muted,
    minimumSize: const Size(0, kTouchTarget),
    padding: const EdgeInsets.symmetric(horizontal: 8),
  );

  @override
  Widget build(BuildContext context) {
    final spoken = readAloud(label);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Semantics(
              label: 'Posisi $position dari $total: $spoken',
              excludeSemantics: true,
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '$position',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Posisi $position dari $total',
                          style: AppType.bodySmall,
                        ),
                        Text(label, style: AppType.titleMedium),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    label: 'Naikkan $spoken',
                    button: true,
                    enabled: onUp != null,
                    onTap: onUp,
                    excludeSemantics: true,
                    child: FilledButton.icon(
                      style: _moveStyle,
                      icon: const Icon(Icons.arrow_upward, size: 18),
                      label: const Text('Naikkan'),
                      onPressed: onUp,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    label: 'Turunkan $spoken',
                    button: true,
                    enabled: onDown != null,
                    onTap: onDown,
                    excludeSemantics: true,
                    child: FilledButton.icon(
                      style: _moveStyle,
                      icon: const Icon(Icons.arrow_downward, size: 18),
                      label: const Text('Turunkan'),
                      onPressed: onDown,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
