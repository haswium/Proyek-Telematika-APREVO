/// Tanya Odi: tanya jawab siswa dengan tutor AI tentang satu materi
/// (`/student/materials/{id}/odi`, lihat `docs/kontrak-api.md`).
library;

class OdiItem {
  const OdiItem({
    required this.id,
    required this.question,
    required this.answer,
    this.blocked = false,
    this.pagePosition,
    this.studentName,
    this.createdAt,
  });

  factory OdiItem.fromJson(Map<String, dynamic> json) => OdiItem(
    id: '${json['id'] ?? ''}',
    question: '${json['question'] ?? ''}',
    answer: '${json['answer'] ?? ''}',
    blocked: json['blocked'] == true,
    pagePosition: (json['page_position'] as num?)?.toInt(),
    studentName: json['student_name'] as String?,
    createdAt: DateTime.tryParse('${json['created_at'] ?? ''}'),
  );

  final String id;
  final String question;
  final String answer;

  /// Jawaban ditahan karena pertanyaannya mirip soal kuis yang masih
  /// berjalan.
  final bool blocked;
  final int? pagePosition;

  /// Hanya di daftar guru.
  final String? studentName;
  final DateTime? createdAt;
}

/// Riwayat siswa untuk satu materi dan sisa jatah hari ini.
class OdiHistory {
  const OdiHistory({
    required this.items,
    required this.remainingToday,
    required this.dailyLimit,
  });

  factory OdiHistory.fromJson(Map<String, dynamic> json) => OdiHistory(
    items: [
      for (final i in json['items'] as List? ?? const [])
        OdiItem.fromJson(i as Map<String, dynamic>),
    ],
    remainingToday: (json['remaining_today'] as num?)?.toInt() ?? 0,
    dailyLimit: (json['daily_limit'] as num?)?.toInt() ?? 0,
  );

  final List<OdiItem> items;
  final int remainingToday;
  final int dailyLimit;
}

/// Satu jawaban baru dan sisa jatah setelahnya.
class OdiReply {
  const OdiReply({required this.item, required this.remainingToday});

  factory OdiReply.fromJson(Map<String, dynamic> json) => OdiReply(
    item: OdiItem.fromJson(json['item'] as Map<String, dynamic>),
    remainingToday: (json['remaining_today'] as num?)?.toInt() ?? 0,
  );

  final OdiItem item;
  final int remainingToday;
}

/// Pertanyaan semua siswa untuk satu materi, untuk guru.
class TeacherOdiQuestions {
  const TeacherOdiQuestions({
    required this.total,
    required this.studentCount,
    required this.items,
  });

  factory TeacherOdiQuestions.fromJson(Map<String, dynamic> json) =>
      TeacherOdiQuestions(
        total: (json['total'] as num?)?.toInt() ?? 0,
        studentCount: (json['student_count'] as num?)?.toInt() ?? 0,
        items: [
          for (final i in json['items'] as List? ?? const [])
            OdiItem.fromJson(i as Map<String, dynamic>),
        ],
      );

  final int total;
  final int studentCount;
  final List<OdiItem> items;
}

/// Saran cepat di layar Tanya Odi.
const List<String> kOdiSuggestions = [
  'Jelaskan halaman ini lebih sederhana',
  'Apa inti halaman ini?',
  'Beri contoh',
];
