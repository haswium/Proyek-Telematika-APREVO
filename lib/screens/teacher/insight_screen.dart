import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/insight.dart';
import '../../models/models.dart';
import '../../models/progress.dart';
import '../../services/a11y_focus.dart';
import '../../services/announce.dart';
import '../../services/api_client.dart';
import '../../services/math_speech.dart';
import '../../services/time_format.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/playful.dart';

/// Jeda antar pemeriksaan status saat insight sedang dibuat.
const Duration kInsightPollInterval = Duration(seconds: 3);

/// Penanda bahwa isinya dari AI. Dibaca TalkBack sebagai teks biasa.
const String kInsightDisclaimer =
    'Dibuat AI dari nilai, presensi, dan pertanyaan siswa ke chat AI. AI bisa '
    'salah, jadi cocokkan dengan angka di Progres siswa.';

/// Insight AI untuk guru: ringkasan progres satu kelas, atau satu siswa kalau
/// [studentId] diisi. Dibuat backend di latar belakang; layar ini memantau
/// statusnya, mengumumkan saat selesai, lalu memindahkan fokus TalkBack ke
/// ringkasan. Angka aslinya tetap di layar Progres siswa.
class InsightScreen extends StatefulWidget {
  const InsightScreen({
    super.key,
    required this.subject,
    this.studentId,
    this.studentName,
  });

  final Subject subject;
  final String? studentId;
  final String? studentName;

  @override
  State<InsightScreen> createState() => _InsightScreenState();
}

class _InsightScreenState extends State<InsightScreen> {
  final _summaryKey = GlobalKey();
  Timer? _poll;
  InsightJobStatus? _lastStatus;
  bool _starting = false;
  String? _startError;
  int _errorSerial = 0;

  String get _target => widget.studentName ?? widget.subject.name;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Dipanggil tiap kali data baru tampil: atur pemantauan dan umumkan
  /// perubahan status (sedang dibuat ke selesai atau gagal).
  void _onData(InsightState data, VoidCallback reload) {
    final previous = _lastStatus;
    _lastStatus = data.status;
    if (data.running) {
      _poll ??= Timer(kInsightPollInterval, () {
        _poll = null;
        if (mounted) reload();
      });
      return;
    }
    if (previous != InsightJobStatus.running) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (data.status == InsightJobStatus.idle && data.insight != null) {
        announce('Insight selesai dibuat.');
        moveScreenReaderFocus(_summaryKey);
      }
      // Gagal: pesan error tampil di liveRegion dan langsung dibacakan.
    });
  }

  Future<void> _start(VoidCallback reload) async {
    setState(() {
      _starting = true;
      _startError = null;
    });
    try {
      await store.startInsight(widget.subject.id, studentId: widget.studentId);
      if (!mounted) return;
      announce(
        'Odi sedang membuat insight $_target. Tunggu sebentar, biasanya '
        'kurang dari satu menit.',
      );
      // Status "sedang dibuat" ditandai di sini supaya selesainya diumumkan
      // walaupun pekerjaannya sudah beres sebelum pemeriksaan pertama.
      _lastStatus = InsightJobStatus.running;
      reload();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _startError = e.message;
        _errorSerial++;
      });
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Insight AI'),
      body: SafeArea(
        child: LoadView<InsightState>(
          listenToStore: false,
          // Gangguan sesaat saat memantau tidak langsung menutup layar.
          failuresBeforeError: 3,
          loadingMessage: 'Memuat insight $_target.',
          load: () =>
              store.insightFor(widget.subject.id, studentId: widget.studentId),
          builder: (context, data, reload) {
            _onData(data, reload);
            return _body(data, reload);
          },
        ),
      ),
    );
  }

  Widget _body(InsightState data, VoidCallback reload) {
    final white = AppType.bodyMedium.copyWith(color: AppColors.white);
    final insight = data.insight;
    final busy = _starting || data.running;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Semantics(
          header: true,
          child: Text(
            'Insight $_target',
            style: AppType.headlineMedium.copyWith(color: AppColors.white),
          ),
        ),
        const SizedBox(height: 8),
        Text(kInsightDisclaimer, style: white),
        const SizedBox(height: 16),
        PrimaryButton(
          label: insight == null ? 'Buat insight' : 'Buat ulang insight',
          icon: Icons.auto_awesome,
          onPressed: busy ? null : () => _start(reload),
        ),
        const SizedBox(height: 12),
        if (data.running)
          Semantics(
            container: true,
            label: 'Odi sedang membuat insight.',
            excludeSemantics: true,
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
                Expanded(
                  child: Text('Odi sedang membuat insight…', style: white),
                ),
              ],
            ),
          ),
        if (_startError != null)
          ErrorCard(key: ErrorCard.keyFor(_errorSerial), message: _startError!)
        else if (data.status == InsightJobStatus.failed && data.error != null)
          ErrorCard(
            key: const ValueKey('insight-failed'),
            message: data.error!,
          ),
        if (insight == null && !data.running)
          EmptyState(
            message: widget.studentId == null
                ? 'Belum ada insight untuk kelas ini. Tekan Buat insight.'
                : 'Belum ada insight untuk siswa ini. Tekan Buat insight.',
          ),
        if (insight != null) ..._insight(insight, white),
      ],
    );
  }

  List<Widget> _insight(Insight insight, TextStyle white) {
    final when = insight.createdAt == null
        ? ''
        : 'Dibuat ${formatDateTime(insight.createdAt!)}.';
    return [
      const SizedBox(height: 8),
      const SectionTitle('Ringkasan'),
      Semantics(
        key: _summaryKey,
        container: true,
        label: '${mathSpeech(insight.summary)} $when'.trim(),
        excludeSemantics: true,
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(insight.summary, style: AppType.bodyLarge),
              if (when.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(when, style: AppType.bodySmall),
              ],
            ],
          ),
        ),
      ),
      if (insight.reteach.isNotEmpty) ...[
        const SizedBox(height: 16),
        const SectionTitle('Perlu dijelaskan ulang'),
        for (final item in insight.reteach)
          _Item(
            title: '${item.materialTitle}: ${item.topic}',
            body: item.reason,
            detail: item.detail,
          ),
      ],
      if (insight.attention.isNotEmpty) ...[
        const SizedBox(height: 16),
        const SectionTitle('Siswa yang perlu perhatian'),
        for (final s in insight.attention) _Item(title: s.name, body: s.reason),
      ],
      if (insight.topImprovers.isNotEmpty) ...[
        const SizedBox(height: 16),
        const SectionTitle('Kenaikan terbanyak'),
        for (final s in insight.topImprovers)
          _Item(
            title: s.averageGain == null
                ? s.name
                : '${s.name}, rata-rata kenaikan ${gainSigned(s.averageGain!)}',
            body: s.reason,
          ),
      ],
      if (insight.strengths.isNotEmpty) ...[
        const SizedBox(height: 16),
        const SectionTitle('Yang sudah dikuasai'),
        for (final s in insight.strengths) _Item(body: s),
      ],
      if (insight.actions.isNotEmpty) ...[
        const SizedBox(height: 16),
        const SectionTitle('Saran tindakan'),
        for (final (i, a) in insight.actions.indexed)
          _Item(title: 'Saran ${i + 1}', body: a),
      ],
    ];
  }
}

/// Satu butir insight, dibaca TalkBack sebagai satu label utuh.
class _Item extends StatelessWidget {
  const _Item({this.title, required this.body, this.detail = ''});

  final String? title;
  final String body;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final label = [?title, body, if (detail.isNotEmpty) detail]
        .map((part) => mathSpeech(part).trim())
        .map((part) => RegExp(r'[.?!]$').hasMatch(part) ? part : '$part.')
        .join(' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        container: true,
        label: label,
        excludeSemantics: true,
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null) ...[
                Text(title!, style: AppType.titleMedium),
                const SizedBox(height: 4),
              ],
              Text(body, style: AppType.bodyMedium),
              if (detail.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(detail, style: AppType.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
