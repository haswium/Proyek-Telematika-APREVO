import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/app_store.dart';
import '../../data/chat_tab.dart';
import '../../models/chat.dart';
import '../../models/models.dart';
import '../../services/a11y_focus.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../services/voice_recorder.dart';
import '../../theme/app_theme.dart';
import '../../widgets/chat_bubble.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/mascot.dart';
import '../../widgets/playful.dart';
import '../../services/pronunciation.dart';
import 'material_picker_screen.dart';

/// Rekaman dihentikan dan dikirim otomatis setelah selama ini.
const Duration kMaxVoiceQuestion = Duration(minutes: 2);

const String kOdiThinking = 'Odi sedang menjawab.';
const String kOdiGreeting = 'Hai, aku Odi. Mau tanya apa tentang materi ini?';
const String kChooseMaterialFirst =
    'Pilih materi dulu, supaya Odi tahu materi yang mau kamu tanyakan.';

/// "3 percakapan sebelumnya" atau "Belum ada percakapan". Satu percakapan =
/// satu pertanyaan siswa beserta jawabannya.
String chatHistoryCount(int questions) => questions == 0
    ? 'Belum ada percakapan'
    : '$questions percakapan sebelumnya';

/// Sisa pertanyaan setelah satu jawaban berhasil: selalu turun satu dari
/// angka di layar, atau lebih rendah lagi kalau server mencatat lebih banyak
/// (misalnya siswa juga bertanya di HP lain). Angka server yang tidak turun
/// tidak dipakai.
int? remainingAfterAnswer(int? shown, int? fromServer) {
  final local = shown == null ? null : (shown - 1).clamp(0, shown);
  if (fromServer == null) return local;
  if (local == null) return fromServer;
  return fromServer < local ? fromServer : local;
}

/// Kelas siswa beserta materi terbitnya.
typedef MaterialGroups = List<(Subject, List<LessonMaterial>)>;

/// Tab Tanya AI siswa: tombol pemilih materi di atas, percakapan dengan Odi,
/// lalu kolom pertanyaan dan tombol rekam di bawah seperti chat biasa.
///
/// Saat pertama dibuka, materi yang terpilih adalah materi terakhir yang
/// dibaca. Tombol "Tanya AI tentang materi ini" di daftar halaman membuka tab
/// ini lewat [chatTab] dengan materinya terpilih.
class ChatTabScreen extends StatefulWidget {
  const ChatTabScreen({super.key, this.recorderFactory});

  /// Untuk tes: perekam tiruan. Bawaan memakai mikrofon perangkat.
  final VoiceRecorder Function()? recorderFactory;

  @override
  State<ChatTabScreen> createState() => _ChatTabScreenState();
}

class _ChatTabScreenState extends State<ChatTabScreen> {
  /// Materi yang dipilih siswa atau diminta layar lain. `null`: pakai materi
  /// terakhir yang dibaca.
  ChatTarget? _chosen;

  /// `true` setelah siswa memilih sendiri lewat pemilih materi. Sebelum itu,
  /// setiap kali tab dibuka, materi terakhir yang dibaca yang dipakai.
  bool _pickedByStudent = false;

  /// Materi yang sedang tampil dan data materi terakhir, untuk tahu apakah
  /// materinya berganti saat tab dibuka lagi.
  String? _shownId;
  MaterialGroups? _groups;

  /// Pengumuman materi yang sudah dijadwalkan tapi belum dibacakan, supaya
  /// tidak dobel saat permintaan dan kunjungan tab datang bersamaan.
  String? _pendingAnnounce;

  /// Materi yang jumlah percakapannya diumumkan setelah riwayatnya dimuat.
  String? _countFor;

  @override
  void initState() {
    super.initState();
    _chosen = chatTab.takeRequested();
    if (_chosen != null) _announceTarget(_chosen!);
    chatTab.addListener(_onRequest);
    chatTab.visits.addListener(_onVisit);
  }

  @override
  void dispose() {
    chatTab.removeListener(_onRequest);
    chatTab.visits.removeListener(_onVisit);
    super.dispose();
  }

  void _onRequest() {
    final requested = chatTab.takeRequested();
    if (requested == null || !mounted) return;
    setState(() => _chosen = requested);
    if (requested.materialId != _shownId) _announceTarget(requested);
  }

  /// Tab dibuka lagi: ikuti materi terakhir yang dibaca, kecuali siswa sudah
  /// memilih sendiri di sesi ini.
  void _onVisit() {
    if (!mounted || _pickedByStudent) return;
    final requested = _chosen;
    setState(() => _chosen = null);
    final groups = _groups;
    final target = groups == null ? null : _target(groups);
    // Materi yang diminta tapi belum tercatat sebagai terakhir dibaca tetap
    // dipakai.
    if (target == null && requested != null) {
      setState(() => _chosen = requested);
      return;
    }
    if (target != null && target.materialId != _shownId) {
      _announceTarget(target);
    }
  }

  void _announceTarget(ChatTarget target) {
    if (target.materialId != _shownId) _countFor = target.materialId;
    if (_pendingAnnounce == target.materialId) return;
    _pendingAnnounce = target.materialId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingAnnounce = null;
      if (mounted) announce('Bertanya tentang materi ${target.materialTitle}');
    });
  }

  static MaterialGroups _published(MaterialGroups groups) => [
    for (final (subject, materials) in groups)
      (
        subject,
        [
          for (final m in materials)
            if (m.published) m,
        ],
      ),
  ];

  /// Materi yang sedang ditanyakan, dilengkapi nama kelasnya.
  ChatTarget? _target(MaterialGroups groups) {
    final id = _chosen?.materialId ?? chatTab.lastRead;
    if (id == null) return null;
    for (final (subject, materials) in groups) {
      for (final m in materials) {
        if (m.id == id) {
          return ChatTarget(
            materialId: m.id,
            materialTitle: m.title,
            subjectName: subject.name,
          );
        }
      }
    }
    // Materi terakhir dibaca sudah tidak ada: siswa memilih lagi.
    return _chosen;
  }

  Future<void> _pick(MaterialGroups groups, ChatTarget? current) async {
    final picked = await Navigator.push<ChatTarget>(
      context,
      MaterialPageRoute(
        builder: (_) => MaterialPickerScreen(
          groups: groups,
          selectedId: current?.materialId,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _pickedByStudent = true;
    _announceTarget(picked);
    if (picked.materialId != current?.materialId) {
      setState(() => _chosen = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Tanya AI'),
      body: SafeArea(
        child: LoadView<MaterialGroups>(
          loadingMessage: 'Memuat materimu.',
          load: () async => _published(await store.studentProgress()),
          builder: (context, groups, _) {
            final target = _target(groups);
            _groups = groups;
            _shownId = target?.materialId;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Bar pemilih hanya ada kalau materi sudah terpilih. Kalau
                // belum, satu-satunya tombol adalah "Pilih materi" di bawah
                // pesan Odi, supaya TalkBack tidak membaca "pilih materi"
                // berulang kali.
                if (target != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: _MaterialButton(
                      target: target,
                      onPressed: () => _pick(groups, target),
                    ),
                  ),
                Expanded(
                  child: target == null
                      ? ListView(
                          padding: const EdgeInsets.all(20),
                          children: [
                            const MascotBubble(text: kChooseMaterialFirst),
                            const SizedBox(height: 16),
                            PrimaryButton(
                              label: 'Pilih materi',
                              icon: Icons.menu_book_outlined,
                              onPressed: () => _pick(groups, null),
                            ),
                          ],
                        )
                      : LoadView<ChatHistory>(
                          key: ValueKey('riwayat-${target.materialId}'),
                          listenToStore: false,
                          // Yang diumumkan: materinya, lalu jumlah
                          // percakapannya setelah dimuat.
                          announceLoadingMessage: false,
                          loadingMessage: 'Memuat percakapan.',
                          load: () => store.chatHistory(target.materialId),
                          builder: (context, history, _) => _Conversation(
                            key: ValueKey('chat-${target.materialId}'),
                            materialId: target.materialId,
                            history: history,
                            recorderFactory: widget.recorderFactory,
                            announceCount: _countFor == target.materialId,
                            onCountAnnounced: () => _countFor = null,
                          ),
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Bar di atas layar: materi yang sedang ditanyakan dan tulisan "Ganti".
/// TalkBack membacanya sebagai satu tombol "Materi: Pesan Rahasia, kelas
/// TIK B", lalu "Ketuk dua kali untuk ganti materi" (onTapHint). Tulisan
/// "Ganti" tidak dibaca terpisah.
class _MaterialButton extends StatelessWidget {
  const _MaterialButton({required this.target, required this.onPressed});

  final ChatTarget target;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = target;
    final subject = t.subjectName;
    final label = pronounce(
      'Materi: ${t.materialTitle}'
      '${subject == null ? '' : ', kelas $subject'}',
    );
    return Semantics(
      button: true,
      label: label,
      onTapHint: 'ganti materi',
      onTap: onPressed,
      excludeSemantics: true,
      child: Material(
        color: AppColors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: kStickerSide,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kTouchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  const Icon(Icons.menu_book_outlined, color: AppColors.ink),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(t.materialTitle, style: AppType.titleMedium),
                        if (subject != null)
                          Text('Kelas $subject', style: AppType.bodySmall),
                      ],
                    ),
                  ),
                  Text('Ganti', style: AppType.titleMedium),
                  const Icon(Icons.chevron_right, color: AppColors.ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Message {
  _Message(this.text, {required this.fromUser});

  String text;
  final bool fromUser;
}

/// Percakapan satu materi: riwayat, Odi menyapa atau berpikir, lalu kolom
/// pertanyaan dan tombol di bawah.
class _Conversation extends StatefulWidget {
  const _Conversation({
    super.key,
    required this.materialId,
    required this.history,
    this.recorderFactory,
    this.announceCount = false,
    this.onCountAnnounced,
  });

  final String materialId;
  final ChatHistory history;
  final VoiceRecorder Function()? recorderFactory;

  /// Materi baru saja diganti: umumkan jumlah percakapan sebelumnya.
  final bool announceCount;
  final VoidCallback? onCountAnnounced;

  @override
  State<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<_Conversation> {
  late final _messages = <_Message>[
    for (final m in widget.history.messages)
      _Message(m.text, fromUser: m.fromUser),
  ];
  late int? _remaining = widget.history.remainingToday;
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _answerKey = GlobalKey();
  VoiceRecorder? _recorder;
  Timer? _recordLimit;
  bool _busy = false;
  bool _recording = false;

  /// Jawaban yang baru datang di layar ini (bukan dari riwayat): dibacakan
  /// lewat liveRegion dan menerima fokus TalkBack.
  _Message? _fresh;
  String? _error;
  int _serial = 0;

  @override
  void initState() {
    super.initState();
    _scrollToEnd();
    if (widget.announceCount) {
      widget.onCountAnnounced?.call();
      final count = widget.history.messages.where((m) => m.fromUser).length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) announce(chatHistoryCount(count));
      });
    }
  }

  @override
  void dispose() {
    _recordLimit?.cancel();
    _recorder?.dispose();
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _showError(String message) {
    setState(() {
      _error = message;
      _serial++;
    });
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _ask(_Message user, Future<ChatReply> Function() request) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    announce(kOdiThinking);
    _scrollToEnd();
    try {
      final reply = await request();
      if (!mounted) return;
      final answer = _Message(reply.answer, fromUser: false);
      setState(() {
        final heard = reply.question?.trim() ?? '';
        if (heard.isNotEmpty) user.text = heard;
        _messages.add(answer);
        _fresh = answer;
        _remaining = remainingAfterAnswer(_remaining, reply.remainingToday);
        _busy = false;
      });
      moveScreenReaderFocus(_answerKey);
    } on ApiException catch (e) {
      if (!mounted) return;
      // Pertanyaan yang gagal dijawab dibuang supaya bisa dikirim ulang.
      setState(() {
        _messages.remove(user);
        _busy = false;
      });
      _showError(e.message);
    }
    _scrollToEnd();
  }

  Future<void> _sendText() async {
    final question = _question.text.trim();
    if (question.isEmpty) {
      _showError('Tulis pertanyaanmu dulu, atau rekam pertanyaan suara.');
      return;
    }
    final user = _Message(question, fromUser: true);
    setState(() => _messages.add(user));
    _question.clear();
    await _ask(user, () => store.chatText(widget.materialId, question));
  }

  Future<void> _startRecording() async {
    setState(() => _error = null);
    final recorder = _recorder ??=
        (widget.recorderFactory ?? createVoiceRecorder)();
    try {
      final started = await recorder.start();
      if (!mounted) return;
      if (!started) {
        _showError(
          'Izin mikrofon belum diberikan. Izinkan mikrofon untuk APREVO, '
          'atau ketik pertanyaanmu.',
        );
        return;
      }
    } catch (_) {
      if (mounted) _showError('Rekaman belum bisa dimulai. Coba lagi.');
      return;
    }
    setState(() => _recording = true);
    announce('Merekam. Tekan Berhenti merekam dan kirim kalau sudah selesai.');
    _recordLimit = Timer(kMaxVoiceQuestion, () {
      if (mounted && _recording) _stopRecording();
    });
  }

  Future<void> _stopRecording() async {
    _recordLimit?.cancel();
    _recordLimit = null;
    setState(() => _recording = false);
    VoiceClip? clip;
    try {
      clip = await _recorder?.stop();
    } catch (_) {
      clip = null;
    }
    if (!mounted) return;
    if (clip == null) {
      _showError('Rekaman kosong. Coba rekam lagi.');
      return;
    }
    final audio = clip;
    final user = _Message('Pertanyaan suara', fromUser: true);
    setState(() => _messages.add(user));
    await _ask(
      user,
      () => store.chatVoice(
        widget.materialId,
        bytes: audio.bytes,
        fileName: audio.fileName,
        contentType: audio.contentType,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final white = AppType.bodyMedium.copyWith(color: AppColors.white);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            children: [
              if (_messages.isEmpty && !_busy)
                const MascotBubble(text: kOdiGreeting),
              for (final (i, m) in _messages.indexed)
                ChatBubble(
                  key: ValueKey('pesan-$i'),
                  message: m.text,
                  isUser: m.fromUser,
                  live: identical(m, _fresh),
                  focusKey: identical(m, _fresh) ? _answerKey : null,
                ),
              if (_busy) const _OdiThinking(),
              if (_error != null)
                ErrorCard(key: ErrorCard.keyFor(_serial), message: _error!),
              if (_remaining != null) ...[
                const SizedBox(height: 8),
                Text('Sisa pertanyaan hari ini: $_remaining.', style: white),
              ],
            ],
          ),
        ),
        _InputBar(
          controller: _question,
          busy: _busy,
          recording: _recording,
          onSend: _sendText,
          onRecord: _recording ? _stopRecording : _startRecording,
        ),
      ],
    );
  }
}

/// Odi berpikir selama jawaban ditunggu. Odi hanya hiasan; kalimatnya yang
/// dibaca TalkBack. Gerakannya berhenti kalau animasi dimatikan.
class _OdiThinking extends StatelessWidget {
  const _OdiThinking();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: kOdiThinking,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            const Mascot(size: 64, mood: MascotMood.thinking, decorative: true),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Odi sedang menjawab…',
                style: AppType.bodyLarge.copyWith(color: AppColors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kolom pertanyaan dan tombol di bagian bawah, seperti aplikasi chat.
class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.busy,
    required this.recording,
    required this.onSend,
    required this.onRecord,
  });

  final TextEditingController controller;
  final bool busy;
  final bool recording;
  final VoidCallback onSend;
  final VoidCallback onRecord;

  Widget _button({
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return IconButton.filled(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        minimumSize: const Size.square(kTouchTarget),
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.ink,
        disabledBackgroundColor: AppColors.soft,
        disabledForegroundColor: AppColors.muted,
        side: kStickerSide,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final voice = voiceInputSupported;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.ink,
        border: Border(top: BorderSide(color: AppColors.violet, width: 2)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled: !busy && !recording,
                minLines: 1,
                maxLines: 3,
                inputFormatters: [LengthLimitingTextInputFormatter(500)],
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                style: AppType.bodyLarge,
                decoration: fieldDecoration('Pertanyaanmu untuk Odi'),
              ),
            ),
            const SizedBox(width: 8),
            _button(
              label: 'Kirim pertanyaan',
              icon: Icons.send,
              onPressed: busy || recording ? null : onSend,
            ),
            if (voice) ...[
              const SizedBox(width: 8),
              _button(
                label: recording
                    ? 'Berhenti merekam dan kirim'
                    : 'Rekam pertanyaan suara',
                icon: recording ? Icons.stop : Icons.mic,
                onPressed: busy ? null : onRecord,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
