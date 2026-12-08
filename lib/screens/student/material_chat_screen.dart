import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/chat.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../services/voice_recorder.dart';
import '../../theme/app_theme.dart';
import '../../widgets/chat_bubble.dart';
import '../../widgets/common.dart';
import '../../widgets/playful.dart';

/// Rekaman dihentikan dan dikirim otomatis setelah selama ini.
const Duration kMaxVoiceQuestion = Duration(minutes: 2);

const String kChatThinking = 'AI sedang menjawab.';

class _ChatMessage {
  _ChatMessage(this.text, {required this.isUser});

  String text;
  final bool isUser;
}

/// Chat AI siswa tentang satu materi, lewat teks atau suara. Urutan fokus
/// TalkBack: judul, penjelasan singkat, percakapan (tiap gelembung satu label
/// "Kamu: ..." atau "AI: ..."), status, lalu kolom pertanyaan dan tombol
/// Kirim dan Rekam. Jawaban terbaru ada di liveRegion, jadi langsung
/// dibacakan TalkBack. Tanpa TTS dan tanpa gestur geser.
class MaterialChatScreen extends StatefulWidget {
  const MaterialChatScreen({
    super.key,
    required this.materialId,
    required this.materialTitle,
    this.recorderFactory,
    this.voiceInput,
  });

  final String materialId;
  final String materialTitle;

  /// Untuk tes: perekam tiruan. Bawaan memakai mikrofon perangkat.
  final VoiceRecorder Function()? recorderFactory;

  /// Untuk tes. Bawaan: tersedia kecuali di web.
  final bool? voiceInput;

  @override
  State<MaterialChatScreen> createState() => _MaterialChatScreenState();
}

class _MaterialChatScreenState extends State<MaterialChatScreen> {
  final _messages = <_ChatMessage>[];
  final _question = TextEditingController();
  final _scroll = ScrollController();
  VoiceRecorder? _recorder;
  Timer? _recordLimit;
  bool _busy = false;
  bool _recording = false;
  String? _error;
  int _serial = 0;
  int? _remaining;

  bool get _voice => widget.voiceInput ?? voiceInputSupported;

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

  /// Mengirim pertanyaan ke backend dan menampilkan jawabannya. [user] sudah
  /// ada di percakapan; untuk pertanyaan suara isinya diganti transkrip.
  Future<void> _ask(
    _ChatMessage user,
    Future<ChatReply> Function() request,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    announce(kChatThinking);
    _scrollToEnd();
    try {
      final reply = await request();
      if (!mounted) return;
      setState(() {
        final heard = reply.question?.trim() ?? '';
        if (heard.isNotEmpty) user.text = heard;
        _messages.add(_ChatMessage(reply.answer, isUser: false));
        _remaining = reply.remainingToday;
        _busy = false;
      });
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
      _showError(
        _voice
            ? 'Tulis pertanyaanmu dulu, atau rekam pertanyaan suara.'
            : 'Tulis pertanyaanmu dulu.',
      );
      return;
    }
    final user = _ChatMessage(question, isUser: true);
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
          'Izin mikrofon belum diberikan. Izinkan mikrofon untuk APREVO di '
          'pengaturan HP, atau ketik pertanyaanmu.',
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
    final user = _ChatMessage('Pertanyaan suara', isUser: true);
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
    final lastAnswer = _messages.lastIndexWhere((m) => !m.isUser);
    return PurpleScaffold(
      appBar: aprevoAppBar('Tanya AI'),
      body: SafeArea(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.all(20),
          children: [
            Semantics(
              header: true,
              child: Text(
                'Tanya AI: ${widget.materialTitle}',
                style: AppType.headlineMedium.copyWith(color: AppColors.white),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _voice
                  ? 'AI menjawab dari isi materi ini saja. Ketik pertanyaanmu, '
                        'atau rekam pertanyaan suara.'
                  : 'AI menjawab dari isi materi ini saja. Ketik '
                        'pertanyaanmu.',
              style: white,
            ),
            const SizedBox(height: 16),
            if (_messages.isNotEmpty) const _OnPurpleTitle('Percakapan'),
            for (final (i, message) in _messages.indexed)
              ChatBubble(
                // Key baru tiap jawaban supaya liveRegion dibacakan.
                key: ValueKey('pesan-$i'),
                message: message.text,
                isUser: message.isUser,
                live: i == lastAnswer,
              ),
            if (_busy)
              Semantics(
                container: true,
                label: kChatThinking,
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(kChatThinking, style: white)),
                    ],
                  ),
                ),
              ),
            if (_error != null) ...[
              ErrorCard(key: ErrorCard.keyFor(_serial), message: _error!),
              const SizedBox(height: 12),
            ],
            if (_remaining != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Sisa pertanyaan hari ini: $_remaining.',
                  style: white,
                ),
              ),
            TextField(
              controller: _question,
              enabled: !_busy && !_recording,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendText(),
              decoration: fieldDecoration('Pertanyaanmu untuk AI'),
            ),
            PrimaryButton(
              label: 'Kirim pertanyaan',
              icon: Icons.send,
              onPressed: _busy || _recording ? null : _sendText,
            ),
            if (_voice) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: Icon(_recording ? Icons.stop : Icons.mic),
                label: Text(
                  _recording
                      ? 'Berhenti merekam dan kirim'
                      : 'Rekam pertanyaan suara',
                ),
                onPressed: _busy
                    ? null
                    : (_recording ? _stopRecording : _startRecording),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OnPurpleTitle extends StatelessWidget {
  const _OnPurpleTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: AppType.titleLarge.copyWith(color: AppColors.white),
        ),
      ),
    );
  }
}
