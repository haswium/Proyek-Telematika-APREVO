import 'package:flutter/material.dart';

import '../../data/app_store.dart';
import '../../models/odi.dart';
import '../../services/math_speech.dart';
import '../../services/time_format.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/load_view.dart';
import '../../widgets/playful.dart';

/// Guru membaca pertanyaan siswa ke Tanya Odi untuk satu materi, terbaru
/// dulu. Membantu melihat bagian materi yang membingungkan siswa.
class OdiQuestionsScreen extends StatelessWidget {
  const OdiQuestionsScreen({
    super.key,
    required this.materialId,
    required this.materialTitle,
  });

  final String materialId;
  final String materialTitle;

  @override
  Widget build(BuildContext context) {
    return PurpleScaffold(
      appBar: aprevoAppBar('Pertanyaan ke Odi'),
      body: SafeArea(
        child: LoadView<TeacherOdiQuestions>(
          loadingMessage: 'Memuat pertanyaan siswa.',
          load: () => store.teacherOdiQuestions(materialId),
          builder: (context, data, _) => ListView(
            padding: const EdgeInsets.all(20),
            children: [
              SectionTitle('Pertanyaan siswa: $materialTitle'),
              Text(
                data.total == 0
                    ? 'Belum ada pertanyaan.'
                    : '${data.total} pertanyaan dari ${data.studentCount} '
                          'siswa.',
                style: AppType.bodyMedium.copyWith(color: AppColors.white),
              ),
              const SizedBox(height: 12),
              if (data.items.isEmpty)
                const EmptyState(
                  message:
                      'Siswa bisa bertanya lewat tombol Tanya Odi di layar '
                      'baca materi.',
                ),
              for (final item in data.items) _QuestionCard(item: item),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.item});

  final OdiItem item;

  @override
  Widget build(BuildContext context) {
    final page = item.pagePosition == null
        ? ''
        : ', halaman ${item.pagePosition}';
    final when = item.createdAt == null
        ? ''
        : ', ${formatDateTime(item.createdAt!)}';
    final heading = '${item.studentName ?? 'Siswa'}$page$when';
    final held = item.blocked
        ? ' Jawaban ditahan karena mirip soal kuis yang masih berjalan.'
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        container: true,
        label:
            '$heading. Pertanyaan: ${mathSpeech(item.question)}. Jawaban '
            'Odi: ${mathSpeech(item.answer)}$held',
        excludeSemantics: true,
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(heading, style: AppType.bodySmall),
              const SizedBox(height: 4),
              Text(item.question, style: AppType.titleMedium),
              const SizedBox(height: 8),
              Text(item.answer, style: AppType.bodyMedium),
              if (item.blocked) ...[
                const SizedBox(height: 4),
                Text(held.trim(), style: AppType.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
