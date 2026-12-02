import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/models.dart';
import '../../models/odi.dart';
import '../../services/a11y_focus.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../services/math_speech.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/playful.dart';

/// Tanya Odi: siswa bertanya tentang halaman yang sedang dibaca, dan Odi
/// (Gemini di backend) menjawab hanya dari isi materi itu.
///
/// Untuk TalkBack: "Odi sedang berpikir" diumumkan saat menunggu, jawaban
/// tampil di liveRegion, lalu fokus pindah ke jawaban. Pertanyaan diketik
/// (dikte suara keyboard HP juga bisa) atau dipilih dari saran cepat.
class OdiScreen extends StatefulWidget {
  const OdiScreen({
    super.key,
    required this.materialId,
    required this.materialTitle,
    required this.section,
  });

  final String materialId;
  final String materialTitle;
  final MaterialSection section;

  @override
  State<OdiScreen> createState() => _OdiScreenState();
}

class _OdiScreenState extends State<OdiScreen> {
  final _question = TextEditingController();
  final _answerKey = GlobalKey(debugLabel: 'jawaban Odi');
  final _asked = <OdiItem>[];
  int? _remaining;
  bool _thinking = false;
  String? _error;
  int _serial = 0;

  String get _pageLabel {
    final title = widget.section.title.trim();
    return 'Halaman ${widget.section.position}${title.isEmpty ? '' : ': $title'}';
  }

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<void> _ask(String text) async {
    final question = text.trim();
    if (question.isEmpty) {
      setState(() {
        _error = 'Tulis pertanyaanmu dulu, atau pilih salah satu saran.';
        _serial++;
      });
      return;
    }
    setState(() {
      _thinking = true;
      _error = null;
      _serial++;
    });
    announce('Odi sedang berpikir.');
    try {
      final reply = await store.askOdi(
        widget.materialId,
        question: question,
        sectionId: widget.section.id,
      );
      if (!mounted) return;
      setState(() {
        _thinking = false;
        _asked.insert(0, reply.item);
        _remaining = reply.remainingToday;
        _question.clear();
        _serial++;
      });
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => moveScreenReaderFocus(_answerKey),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _thinking = false;
        _error = e.message;
        _serial++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Tanya Odi'),
      body: SafeArea(
        child: LoadView<OdiHistory>(
          loadingMessage: 'Memuat Tanya Odi.',
          load: () => store.odiHistory(widget.materialId),
          listenToStore: false,
          builder: (context, history, _) {
            final remaining = _remaining ?? history.remainingToday;
            final latest = _asked.isEmpty ? null : _asked.first;
            final older = [..._asked.skip(1), ...history.items];
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                HeroCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: const Text(
                          'Tanya Odi',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: AppColors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.materialTitle}, $_pageLabel. Odi menjawab '
                        'dari isi materi ini. Sisa $remaining pertanyaan hari '
                        'ini.',
                        style: const TextStyle(color: AppColors.white),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const SectionTitle('Saran cepat'),
                for (final suggestion in kOdiSuggestions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.lightbulb_outline),
                      label: Text(suggestion),
                      onPressed: _thinking || remaining == 0
                          ? null
                          : () => _ask(suggestion),
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _question,
                  enabled: !_thinking && remaining > 0,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 500,
                  textCapitalization: TextCapitalization.sentences,
                  keyboardType: TextInputType.multiline,
                  decoration: fieldDecoration('Pertanyaanmu untuk Odi'),
                ),
                PrimaryButton(
                  label: _thinking ? 'Odi sedang berpikir...' : 'Kirim ke Odi',
                  icon: Icons.send,
                  onPressed: _thinking || remaining == 0
                      ? null
                      : () => _ask(_question.text),
                ),
                const SizedBox(height: 16),
                if (_thinking)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Odi sedang berpikir.',
                      style: AppType.bodyLarge.copyWith(color: AppColors.white),
                    ),
                  ),
                if (_error != null)
                  ErrorCard(key: ErrorCard.keyFor(_serial), message: _error!),
                if (remaining == 0 && _error == null)
                  const LiveNotice(
                    message:
                        'Jatah pertanyaan hari ini sudah habis. Besok kamu '
                        'bisa bertanya lagi, atau tanyakan ke gurumu.',
                  ),
                if (latest != null) ...[
                  const SectionTitle('Jawaban Odi'),
                  // Key baru tiap jawaban supaya liveRegion dibacakan lagi.
                  KeyedSubtree(
                    key: ValueKey('jawaban-${latest.id}'),
                    child: _OdiCard(
                      item: latest,
                      live: true,
                      focusKey: _answerKey,
                    ),
                  ),
                ],
                if (older.isNotEmpty) ...[
                  SectionTitle('Riwayat tanya jawab (${older.length})'),
                  for (final item in older)
                    _OdiCard(key: ValueKey(item.id), item: item),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Satu tanya jawab, dibaca sebagai satu label utuh. Simbol matematika
/// dibacakan sebagai kata.
class _OdiCard extends StatelessWidget {
  const _OdiCard({
    super.key,
    required this.item,
    this.live = false,
    this.focusKey,
  });

  final OdiItem item;
  final bool live;

  /// Dipasang di node semantics kartu, tujuan `moveScreenReaderFocus`.
  final GlobalKey? focusKey;

  @override
  Widget build(BuildContext context) {
    final page = item.pagePosition == null
        ? ''
        : ' Halaman ${item.pagePosition}.';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        key: focusKey,
        container: true,
        liveRegion: live,
        label:
            'Pertanyaan: ${mathSpeech(item.question)}.$page Jawaban Odi: '
            '${mathSpeech(item.answer)}',
        excludeSemantics: true,
        child: AppCard(
          color: live ? AppColors.highlight : AppColors.white,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.question, style: AppType.titleMedium),
              const SizedBox(height: 8),
              Text(item.answer, style: AppType.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}
