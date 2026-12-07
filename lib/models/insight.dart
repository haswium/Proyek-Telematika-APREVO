/// Insight AI untuk guru: ringkasan progres kelas atau satu siswa
/// (`/teacher/subjects/{id}/insight`, lihat `docs/kontrak-api.md`).
library;

enum InsightJobStatus { idle, running, failed }

/// Materi atau soal yang perlu dijelaskan ulang. Halaman dan soal sudah
/// dicek backend: semuanya ada di materi itu.
class InsightReteach {
  const InsightReteach({
    required this.materialTitle,
    required this.topic,
    required this.reason,
    this.pages = const [],
    this.questions = const [],
  });

  factory InsightReteach.fromJson(Map<String, dynamic> json) => InsightReteach(
    materialTitle: '${json['material_title'] ?? ''}',
    topic: '${json['topic'] ?? ''}',
    reason: '${json['reason'] ?? ''}',
    pages: [
      for (final p in json['pages'] as List? ?? const []) (p as num).toInt(),
    ],
    questions: [
      for (final q in json['questions'] as List? ?? const [])
        InsightQuestion.fromJson(q as Map<String, dynamic>),
    ],
  );

  final String materialTitle;
  final String topic;
  final String reason;
  final List<int> pages;
  final List<InsightQuestion> questions;

  /// Satu kalimat utuh untuk TalkBack dan tampilan.
  String get detail {
    final parts = <String>[];
    if (pages.isNotEmpty) {
      parts.add(
        pages.length == 1
            ? 'Halaman ${pages.first}'
            : 'Halaman ${pages.join(', ')}',
      );
    }
    for (final q in questions) {
      parts.add('Soal ${q.number} ${q.kindLabel}: ${q.text}');
    }
    return parts.join('. ');
  }
}

class InsightQuestion {
  const InsightQuestion({
    required this.kind,
    required this.number,
    required this.text,
  });

  factory InsightQuestion.fromJson(Map<String, dynamic> json) =>
      InsightQuestion(
        kind: '${json['kind'] ?? ''}',
        number: (json['number'] as num?)?.toInt() ?? 0,
        text: '${json['text'] ?? ''}',
      );

  final String kind;
  final int number;
  final String text;

  String get kindLabel => kind == 'pre' ? 'pre-test' : 'post-test';
}

class InsightStudent {
  const InsightStudent({
    required this.studentId,
    required this.name,
    required this.reason,
    this.averageGain,
  });

  factory InsightStudent.fromJson(Map<String, dynamic> json) => InsightStudent(
    studentId: '${json['student_id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    reason: '${json['reason'] ?? ''}',
    averageGain: (json['average_gain'] as num?)?.toDouble(),
  );

  final String studentId;
  final String name;
  final String reason;

  /// Rata-rata kenaikan dari database, bukan dari AI.
  final double? averageGain;
}

class Insight {
  const Insight({
    required this.summary,
    this.createdAt,
    this.reteach = const [],
    this.attention = const [],
    this.topImprovers = const [],
    this.strengths = const [],
    this.actions = const [],
  });

  factory Insight.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) parse) => [
      for (final item in json[key] as List? ?? const [])
        parse(item as Map<String, dynamic>),
    ];
    return Insight(
      summary: '${json['summary'] ?? ''}',
      createdAt: DateTime.tryParse('${json['created_at'] ?? ''}'),
      reteach: list('reteach', InsightReteach.fromJson),
      attention: list('attention', InsightStudent.fromJson),
      topImprovers: list('top_improvers', InsightStudent.fromJson),
      strengths: [for (final s in json['strengths'] as List? ?? const []) '$s'],
      actions: [for (final a in json['actions'] as List? ?? const []) '$a'],
    );
  }

  final String summary;
  final DateTime? createdAt;
  final List<InsightReteach> reteach;
  final List<InsightStudent> attention;
  final List<InsightStudent> topImprovers;
  final List<String> strengths;
  final List<String> actions;
}

/// Status pembuatan dan insight terbaru (kalau ada).
class InsightState {
  const InsightState({required this.status, this.error, this.insight});

  factory InsightState.fromJson(Map<String, dynamic> json) {
    final job = json['job'] as Map<String, dynamic>? ?? const {};
    final insight = json['insight'];
    return InsightState(
      status: switch (job['status']) {
        'running' => InsightJobStatus.running,
        'failed' => InsightJobStatus.failed,
        _ => InsightJobStatus.idle,
      },
      error: job['error'] as String?,
      insight: insight is Map<String, dynamic>
          ? Insight.fromJson(insight)
          : null,
    );
  }

  final InsightJobStatus status;
  final String? error;
  final Insight? insight;

  bool get running => status == InsightJobStatus.running;
}
