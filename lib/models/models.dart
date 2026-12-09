/// Model data APREVO, dipetakan dari respons backend
/// (lihat `docs/kontrak-api.md`).
library;

import 'dart:convert';

import '../services/pronunciation.dart';
import '../services/time_format.dart';
import 'material_file.dart';

export 'material_file.dart' show ConversionState, MaterialConversion;
export '../services/pronunciation.dart' show Pronunciation;

enum GameType { quiz, trueFalse, shortAnswer, ordering }

extension GameTypeInfo on GameType {
  String get label {
    switch (this) {
      case GameType.quiz:
        return 'Quiz';
      case GameType.trueFalse:
        return 'Benar atau Salah';
      case GameType.shortAnswer:
        return 'Isian Singkat';
      case GameType.ordering:
        return 'Puzzle Urutan';
    }
  }

  /// Instruksi singkat yang dibacakan ke siswa di awal soal.
  String get instruction {
    switch (this) {
      case GameType.quiz:
        return 'Pilih satu jawaban yang benar.';
      case GameType.trueFalse:
        return 'Tentukan pernyataan ini benar atau salah.';
      case GameType.shortAnswer:
        return 'Ketik jawaban singkat.';
      case GameType.ordering:
        return 'Susun urutan dengan tombol naik dan turun.';
    }
  }

  /// Nama jenis soal dalam kalimat, untuk ringkasan awal tes dan pengumuman
  /// saat jenis soal berganti: "10 soal pilihan ganda".
  String get spokenName {
    switch (this) {
      case GameType.quiz:
        return 'pilihan ganda';
      case GameType.trueFalse:
        return 'benar atau salah';
      case GameType.shortAnswer:
        return 'isian singkat';
      case GameType.ordering:
        return 'urutan';
    }
  }

  /// Cara menjawab singkat, tanpa "lalu tekan Periksa Jawaban".
  String get howTo {
    switch (this) {
      case GameType.quiz:
        return 'Pilih satu jawaban';
      case GameType.trueFalse:
        return 'Pilih Benar atau Salah';
      case GameType.shortAnswer:
        return 'Ketik jawaban singkat';
      case GameType.ordering:
        return 'Susun urutan dengan tombol Naikkan dan Turunkan';
    }
  }

  /// Nilai `type` di backend.
  String get api {
    switch (this) {
      case GameType.quiz:
        return 'multiple_choice';
      case GameType.trueFalse:
        return 'true_false';
      case GameType.shortAnswer:
        return 'text';
      case GameType.ordering:
        return 'ordering';
    }
  }
}

GameType gameTypeFromApi(Object? value) {
  switch (value) {
    case 'true_false':
      return GameType.trueFalse;
    case 'text':
      return GameType.shortAnswer;
    case 'ordering':
      return GameType.ordering;
    default:
      return GameType.quiz;
  }
}

String _str(Object? value) => value == null ? '' : value.toString();

int _int(Object? value) =>
    value is num ? value.toInt() : int.tryParse(_str(value)) ?? 0;

List<Map<String, dynamic>> _list(Object? value) => value is List
    ? [
        for (final item in value)
          if (item is Map<String, dynamic>) item,
      ]
    : const [];

/// Soal milik guru: draf yang sedang disusun di aplikasi ([id] `null`), atau
/// soal yang sudah tersimpan di server.
class Question {
  Question({
    this.id,
    required this.prompt,
    this.options = const [],
    this.correctIndex = 0,
    this.answerText = '',
    this.explanation,
    this.aiGenerated = false,
  });

  /// `null` selama soal masih draf di aplikasi.
  final String? id;

  final String prompt;

  /// quiz: pilihan jawaban. trueFalse: ['Benar', 'Salah'].
  /// ordering: item dalam urutan yang BENAR. shortAnswer: kosong.
  final List<String> options;

  /// Indeks jawaban benar (quiz dan trueFalse).
  final int correctIndex;

  /// Jawaban benar (shortAnswer). Beberapa jawaban yang diterima dipisah
  /// titik koma: "ketiga; 3".
  final String answerText;

  /// Pembahasan, baru dibuka ke siswa setelah tenggat kuis lewat.
  final String? explanation;

  /// Draf buatan AI: penjelasannya wajib, dan pilihan gandanya boleh kurang
  /// dari empat.
  final bool aiGenerated;

  bool get saved => id != null;

  List<String> get acceptedAnswers => [
    for (final a in answerText.split(';'))
      if (a.trim().isNotEmpty) a.trim(),
  ];

  String correctText(GameType type) {
    switch (type) {
      case GameType.quiz:
      case GameType.trueFalse:
        return options[correctIndex];
      case GameType.shortAnswer:
        return acceptedAnswers.join(' atau ');
      case GameType.ordering:
        return options.join(', lalu ');
    }
  }

  /// Bentuk satu soal di body `POST /quizzes/{id}/questions`.
  Map<String, dynamic> toApi(GameType type) {
    final body = <String, dynamic>{
      'type': type.api,
      'question': prompt,
      if (explanation != null && explanation!.isNotEmpty)
        'explanation': explanation,
    };
    switch (type) {
      case GameType.quiz:
        body['options'] = [
          for (var i = 0; i < options.length; i++)
            {'text': options[i], 'is_correct': i == correctIndex},
        ];
      case GameType.trueFalse:
        body['correct_answer'] = correctIndex == 0;
      case GameType.shortAnswer:
        body['answers'] = [
          for (final a in acceptedAnswers) {'answer': a},
        ];
      case GameType.ordering:
        body['items'] = [
          for (var i = 0; i < options.length; i++)
            {'text': options[i], 'correct_order': i + 1},
        ];
    }
    return body;
  }

  /// Draf dari hasil AI. Bentuknya sama seperti body `toApi`.
  static Question fromAi(Map<String, dynamic> json) {
    final prompt = _str(json['question']);
    final explanation = json['explanation'] as String?;
    switch (gameTypeFromApi(json['type'])) {
      case GameType.quiz:
        final options = _list(json['options']);
        final correct = options.indexWhere((o) => o['is_correct'] == true);
        return Question(
          prompt: prompt,
          options: [for (final o in options) _str(o['text'])],
          correctIndex: correct < 0 ? 0 : correct,
          explanation: explanation,
          aiGenerated: true,
        );
      case GameType.trueFalse:
        return Question(
          prompt: prompt,
          options: const ['Benar', 'Salah'],
          correctIndex: json['correct_answer'] == false ? 1 : 0,
          explanation: explanation,
          aiGenerated: true,
        );
      case GameType.shortAnswer:
        return Question(
          prompt: prompt,
          answerText: [
            for (final a in _list(json['answers'])) _str(a['answer']),
          ].join('; '),
          explanation: explanation,
          aiGenerated: true,
        );
      case GameType.ordering:
        final items = _list(json['items'])
          ..sort((a, b) => _int(a['correct_order']) - _int(b['correct_order']));
        return Question(
          prompt: prompt,
          options: [for (final i in items) _str(i['text'])],
          explanation: explanation,
          aiGenerated: true,
        );
    }
  }

  /// Soal tersimpan dari `GET /quizzes/{id}` (berisi kunci jawaban).
  static Question fromApi(Map<String, dynamic> json) {
    final type = gameTypeFromApi(json['type']);
    final explanation = json['explanation'] as String?;
    switch (type) {
      case GameType.quiz:
        final options = _list(json['options']);
        final correct = options.indexWhere((o) => o['is_correct'] == true);
        return Question(
          id: _str(json['id']),
          prompt: _str(json['question']),
          options: [for (final o in options) _str(o['text'])],
          correctIndex: correct < 0 ? 0 : correct,
          explanation: explanation,
        );
      case GameType.trueFalse:
        return Question(
          id: _str(json['id']),
          prompt: _str(json['question']),
          options: const ['Benar', 'Salah'],
          correctIndex: json['correct_answer'] == false ? 1 : 0,
          explanation: explanation,
        );
      case GameType.shortAnswer:
        return Question(
          id: _str(json['id']),
          prompt: _str(json['question']),
          answerText: [for (final a in _list(json['answer'])) _str(a['answer'])]
              .join('; '),
          explanation: explanation,
        );
      case GameType.ordering:
        final items = _list(json['items'])
          ..sort((a, b) => _int(a['correct_order']) - _int(b['correct_order']));
        return Question(
          id: _str(json['id']),
          prompt: _str(json['question']),
          options: [for (final i in items) _str(i['text'])],
          explanation: explanation,
        );
    }
  }
}

/// Hasil `GET /teacher/materials/{id}/generate-questions`.
class QuestionJob {
  QuestionJob({
    this.jobId,
    required this.running,
    required this.total,
    required this.type,
    required this.questions,
    this.error,
  });

  factory QuestionJob.fromJson(Map<String, dynamic> json) => QuestionJob(
    jobId: json['job_id'] as String?,
    running: json['running'] == true,
    total: _int(json['total']),
    type: gameTypeFromApi(json['quiz_type']),
    questions: [for (final q in _list(json['questions'])) Question.fromAi(q)],
    error: json['error'] as String?,
  );

  /// `null` kalau kuis ini tidak punya proses atau hasil.
  final String? jobId;
  final bool running;
  final int total;
  final GameType type;
  final List<Question> questions;
  final String? error;
}

/// Status pembuatan soal AI satu kuis di aplikasi.
class QuestionGeneration {
  const QuestionGeneration({required this.running, this.message});

  final bool running;

  /// Hasil terakhir: berhasil, sebagian, atau gagal.
  final String? message;
}

enum TestKind { pre, post }

extension TestKindInfo on TestKind {
  String get label => this == TestKind.pre ? 'Pre-test' : 'Post-test';
  String get api => this == TestKind.pre ? 'pre' : 'post';
}

/// Isi kelas yang ikut terhapus, untuk dialog konfirmasi guru.
class SubjectDeleteSummary {
  const SubjectDeleteSummary({
    required this.materials,
    required this.quizzes,
    required this.students,
  });

  factory SubjectDeleteSummary.fromJson(Map<String, dynamic> json) =>
      SubjectDeleteSummary(
        materials: _int(json['material_count']),
        quizzes: _int(json['quiz_count']),
        students: _int(json['student_count']),
      );

  final int materials;
  final int quizzes;
  final int students;

  String warning(String subjectName) =>
      'Kelas $subjectName akan dihapus permanen beserta $materials materi, '
      '$quizzes kuis, nilai, dan $students anggota. Tindakan ini tidak bisa '
      'dibatalkan.';
}

/// Satu siswa di daftar anggota kelas untuk guru.
class SubjectMember {
  SubjectMember({
    required this.id,
    required this.name,
    this.email,
    this.joinedAt,
  });

  factory SubjectMember.fromJson(Map<String, dynamic> json) => SubjectMember(
    id: _str(json['id']),
    name: _str(json['name']),
    email: json['email'] as String?,
    joinedAt: parseTime(json['joined_at']),
  );

  final String id;
  final String name;

  /// `null` kalau server gagal mengambilnya dari Supabase Auth.
  final String? email;
  final DateTime? joinedAt;

  String get emailText => email ?? 'email tidak tersedia';

  String? get joinedText =>
      joinedAt == null ? null : 'bergabung ${formatShortDate(joinedAt!)}';

  /// Satu label TalkBack: "Andi, andi@contoh.com, bergabung 3 November 2026".
  String get label => [name, emailText, ?joinedText].join(', ');
}

/// Satu teman di daftar anggota kelas untuk siswa: nama saja.
class Classmate {
  const Classmate({required this.name, this.isMe = false});

  factory Classmate.fromJson(Map<String, dynamic> json) =>
      Classmate(name: _str(json['name']), isMe: json['is_me'] == true);

  final String name;
  final bool isMe;

  String get label => isMe ? '$name, ini kamu' : name;
}

/// Hasil `GET /student/subjects/{id}/members`.
class ClassmateList {
  ClassmateList({
    this.teacherName,
    required this.count,
    required this.classmates,
  });

  factory ClassmateList.fromJson(Map<String, dynamic> json) => ClassmateList(
    teacherName: json['teacher_name'] as String?,
    count: _int(json['student_count']),
    classmates: [
      for (final c in _list(json['classmates'])) Classmate.fromJson(c),
    ],
  );

  final String? teacherName;
  final int count;
  final List<Classmate> classmates;
}

/// Panjang kode akses kelas: 6 huruf kapital A-Z, tanpa strip.
const int kAccessCodeLength = 6;

/// Merapikan ketikan kode akses: huruf kecil jadi kapital, karakter selain
/// huruf A-Z dibuang. "kx-prta" menjadi "KXPRTA".
String cleanAccessCode(String raw) =>
    raw.toUpperCase().replaceAll(RegExp('[^A-Z]'), '');

/// Kelas, misalnya "7A Geografi". Guru melihat kode akses dan
/// jumlah siswa; siswa melihat nama gurunya.
class Subject {
  Subject({
    required this.id,
    required this.name,
    this.accessCode = '',
    this.studentCount = 0,
    this.materialCount = 0,
    this.teacherName,
    this.pronunciations = const [],
  });

  factory Subject.fromJson(Map<String, dynamic> json) => Subject(
    id: _str(json['id']),
    name: _str(json['name']),
    accessCode: _str(json['access_code']),
    studentCount: _int(json['student_count']),
    materialCount: _int(json['material_count']),
    teacherName: json['teacher_name'] as String?,
    pronunciations: [
      for (final p in json['pronunciations'] as List? ?? const [])
        Pronunciation.fromJson(p as Map<String, dynamic>),
    ],
  );

  final String id;
  final String name;

  /// Kode unik 6 huruf kapital, dibuat backend. Kosong di sisi siswa.
  final String accessCode;

  final int studentCount;

  /// Guru: semua materi termasuk draf. Siswa: hanya yang dipublikasikan.
  final int materialCount;

  final String? teacherName;

  /// Pelafalan singkatan khusus kelas ini (di luar daftar bawaan).
  final List<Pronunciation> pronunciations;
}

enum QuizStatus { unscheduled, upcoming, open, closed }

QuizStatus _status(Object? value) {
  switch (value) {
    case 'upcoming':
      return QuizStatus.upcoming;
    case 'open':
      return QuizStatus.open;
    case 'closed':
      return QuizStatus.closed;
    default:
      return QuizStatus.unscheduled;
  }
}

/// Skor bintang: 3 bintang untuk 85% ke atas, 2 untuk 60% ke atas,
/// 1 kalau ada yang benar, 0 kalau belum ada yang benar.
int starsFor(int score, int total) {
  if (total <= 0 || score <= 0) return 0;
  final ratio = score / total;
  if (ratio >= 0.85) return 3;
  if (ratio >= 0.6) return 2;
  return 1;
}

/// Percobaan kuis yang sudah dikumpulkan.
class Attempt {
  Attempt({
    required this.id,
    required this.score,
    required this.total,
    this.submittedAt,
  });

  static Attempt? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return Attempt(
      id: _str(json['attempt_id']),
      score: _int(json['correct_count']),
      total: _int(json['total_questions']),
      submittedAt: parseTime(json['submitted_at']),
    );
  }

  final String id;
  final int score;
  final int total;
  final DateTime? submittedAt;

  int get stars => starsFor(score, total);
}

/// Pre-test atau post-test satu materi beserta jadwalnya. Kolom siswa
/// ([locked], [attemptsUsed], dan seterusnya) bernilai bawaan di sisi guru.
class QuizInfo {
  QuizInfo({
    required this.id,
    required this.kind,
    required this.title,
    required this.status,
    this.availableFrom,
    this.deadlineAt,
    this.attemptLimit,
    this.attemptsUsed = 0,
    this.unfinishedAttemptId,
    this.locked = false,
    this.discussionAvailable = false,
    this.latestAttempt,
  });

  factory QuizInfo.fromJson(Map<String, dynamic> json) {
    final limit = json['attempt_limit'];
    return QuizInfo(
      id: _str(json['id']),
      kind: json['kind'] == 'post' ? TestKind.post : TestKind.pre,
      title: _str(json['title']),
      status: _status(json['status']),
      availableFrom: parseTime(json['available_from']),
      deadlineAt: parseTime(json['deadline_at']),
      attemptLimit: limit is num ? limit.toInt() : null,
      attemptsUsed: _int(json['attempts_used']),
      unfinishedAttemptId: json['unfinished_attempt_id'] as String?,
      locked: json['locked'] == true,
      discussionAvailable: json['discussion_available'] == true,
      latestAttempt: Attempt.fromJson(json['latest_attempt']),
    );
  }

  final String id;
  final TestKind kind;
  final String title;
  final QuizStatus status;
  final DateTime? availableFrom;
  final DateTime? deadlineAt;

  /// `null` berarti tidak dibatasi.
  final int? attemptLimit;
  final int attemptsUsed;
  final String? unfinishedAttemptId;

  /// Post-test terkunci sampai pre-test dikumpulkan.
  final bool locked;
  final bool discussionAvailable;
  final Attempt? latestAttempt;

  bool get limitReached =>
      attemptLimit != null &&
      unfinishedAttemptId == null &&
      attemptsUsed >= attemptLimit!;

  /// Jadwal dalam satu kalimat, misalnya "Dibuka sampai Senin, 3 November
  /// 2026 pukul 21.00".
  String get scheduleText {
    final from = availableFrom;
    final until = deadlineAt;
    switch (status) {
      case QuizStatus.unscheduled:
        return 'Jadwal belum diatur';
      case QuizStatus.upcoming:
        return 'Belum dibuka. Dibuka ${formatDateTime(from!)}';
      case QuizStatus.open:
        return 'Dibuka sampai ${formatDateTime(until!)}';
      case QuizStatus.closed:
        return 'Sudah ditutup ${formatDateTime(until!)}';
    }
  }
}

/// Satu materi di kelas. Isinya per sub-bab, diambil terpisah
/// lewat `GET /materials/{id}/sections`.
class LessonMaterial {
  LessonMaterial({
    required this.id,
    required this.title,
    this.published = true,
    this.sectionCount = 0,
    this.hiddenImages = 0,
    this.quizzes = const [],
    this.conversion = const MaterialConversion(),
    this.aiGenerated = false,
    this.curriculumCode,
  });

  factory LessonMaterial.fromJson(Map<String, dynamic> json) => LessonMaterial(
    id: _str(json['id']),
    title: _str(json['title']),
    // Daftar materi siswa hanya berisi materi yang dipublikasikan.
    published: json['is_published'] != false,
    sectionCount: _int(json['section_count']),
    hiddenImages: _int(json['hidden_image_count']),
    quizzes: [for (final q in _list(json['quizzes'])) QuizInfo.fromJson(q)],
    conversion: MaterialConversion.fromJson(
      json['conversion'] as Map<String, dynamic>?,
    ),
    aiGenerated: json['ai_generated'] == true,
    curriculumCode: json['curriculum_cp_kode'] as String?,
  );

  final String id;
  final String title;
  final bool published;
  final int sectionCount;

  /// Gambar yang disembunyikan dari siswa karena belum punya deskripsi.
  /// Hanya dikirim untuk guru, dan hanya untuk materi yang sudah terbit.
  final int hiddenImages;
  final List<QuizInfo> quizzes;

  /// Status pengubahan file ke halaman (hanya untuk guru). Materi lama dan
  /// materi siswa selalu siap.
  final MaterialConversion conversion;

  /// Materi disusun AI dari Capaian Pembelajaran [curriculumCode]. Hanya
  /// dikirim untuk guru, supaya diperiksa sebelum terbit.
  final bool aiGenerated;
  final String? curriculumCode;

  /// Peringatan untuk guru di editor materi, atau `null`.
  String? get aiNotice {
    if (!aiGenerated) return null;
    final code = curriculumCode;
    return code == null
        ? 'Dibuat AI, periksa kembali sebelum terbit.'
        : 'Dibuat AI berdasarkan CP $code, periksa kembali sebelum terbit.';
  }

  QuizInfo? quiz(TestKind kind) {
    for (final q in quizzes) {
      if (q.kind == kind) return q;
    }
    return null;
  }

  /// Percobaan yang menentukan bintang materi: post-test terakhir kalau
  /// sudah dikerjakan, kalau belum pre-test terakhir.
  Attempt? get starAttempt =>
      quiz(TestKind.post)?.latestAttempt ?? quiz(TestKind.pre)?.latestAttempt;

  /// Tes asal [starAttempt], atau `null` kalau belum ada tes yang dikerjakan.
  TestKind? get starSource {
    if (quiz(TestKind.post)?.latestAttempt != null) return TestKind.post;
    if (quiz(TestKind.pre)?.latestAttempt != null) return TestKind.pre;
    return null;
  }

  /// Bintang materi menurut [starsFor], dari [starAttempt].
  int get stars => starAttempt?.stars ?? 0;

  /// Materi dianggap selesai kalau post-test sudah dikumpulkan.
  bool get finished => quiz(TestKind.post)?.latestAttempt != null;
}

/// Ringkasan progres beberapa materi, dihitung dari data kuis yang sama
/// dengan kartu materi.
class ProgressSummary {
  ProgressSummary(Iterable<LessonMaterial> materials) {
    for (final m in materials) {
      count++;
      stars += m.stars;
      if (m.finished) finished++;
    }
  }

  int count = 0;
  int stars = 0;
  int finished = 0;

  /// Kalimat untuk maskot dan TalkBack.
  String get sentence =>
      'Kamu sudah mengumpulkan $stars bintang. '
      '$finished dari $count materi selesai. '
      'Materi selesai kalau post-test sudah dikerjakan. '
      'Bintang diambil dari post-test, atau dari pre-test kalau post-test '
      'belum dikerjakan.';
}

/// Satu sub-bab materi hasil pemecahan PDF.
/// Tabel di isi halaman, disimpan sebagai baris `[[tabel:{json}]]`.
class ContentTable {
  const ContentTable({
    required this.title,
    required this.columns,
    required this.rows,
  });

  static final RegExp _marker = RegExp(r'^\[\[tabel:(\{.*\})\]\]$');

  static bool isMarker(String line) => _marker.hasMatch(line);

  /// Tabel dari satu baris isi halaman, atau null kalau bukan tabel yang utuh.
  static ContentTable? tryParseLine(String line) {
    final match = _marker.firstMatch(line);
    if (match == null) return null;
    try {
      final data = jsonDecode(match.group(1)!) as Map<String, dynamic>;
      final columns = [for (final c in data['columns'] as List) c as String];
      return ContentTable(
        title: _str(data['title']),
        columns: columns,
        rows: [
          for (final row in data['rows'] as List)
            [for (final cell in row as List) cell as String],
        ],
      );
    } on Object {
      return null;
    }
  }

  final String title;
  final List<String> columns;
  final List<List<String>> rows;

  /// Dibacakan TalkBack sebelum baris pertama.
  String get summary =>
      'Tabel${title.isEmpty ? '' : ': $title'}, ${columns.length} kolom, '
      '${rows.length} baris';

  /// "Baris 1. Langkah: Ambil. Keterangan: ...". Sel kosong dilewati.
  String rowLabel(int index) {
    final parts = ['Baris ${index + 1}.'];
    for (var i = 0; i < columns.length && i < rows[index].length; i++) {
      final sentences = [
        for (final piece in rows[index][i].split('\n'))
          if (piece.trim().isNotEmpty)
            RegExp(r'[.!?]$').hasMatch(piece.trim())
                ? piece.trim()
                : '${piece.trim()}.',
      ];
      if (sentences.isNotEmpty) {
        parts.add('${columns[i]}: ${sentences.join(' ')}');
      }
    }
    return parts.join(' ');
  }
}

/// Satu hasil `GET /materials/{id}/search`: halaman yang memuat kata yang
/// dicari, dan blok tempat kata itu ada. [line] menunjuk baris di isi halaman,
/// [row] baris tabel di dalamnya. [line] null berarti yang cocok judul halaman.
class ContentSearchHit {
  const ContentSearchHit({
    required this.sectionId,
    required this.pageIndex,
    required this.title,
    required this.snippet,
    this.line,
    this.row,
  });

  factory ContentSearchHit.fromJson(Map<String, dynamic> json) {
    final line = json['line'];
    final row = json['row'];
    return ContentSearchHit(
      sectionId: _str(json['section_id']),
      pageIndex: _int(json['page_index']),
      title: _str(json['title']),
      snippet: _str(json['snippet']),
      line: line is num ? line.toInt() : null,
      row: row is num ? row.toInt() : null,
    );
  }

  final String sectionId;
  final int pageIndex;
  final String title;
  final String snippet;
  final int? line;
  final int? row;

  /// "Halaman 3, Fotosintesis: ...cuplikan teks..."
  String get label {
    final page = 'Halaman ${pageIndex + 1}';
    final name = title.trim();
    return name.isEmpty ? '$page: $snippet' : '$page, $name: $snippet';
  }
}

class MaterialSection {
  MaterialSection({
    required this.id,
    required this.position,
    required this.title,
    this.content = '',
    this.imageDescription,
    this.imageCount = 0,
    this.pageStart,
    this.pageEnd,
  });

  factory MaterialSection.fromJson(Map<String, dynamic> json) {
    final start = json['page_start'];
    final end = json['page_end'];
    return MaterialSection(
      id: _str(json['id']),
      position: _int(json['position']),
      title: _str(json['title']),
      content: _str(json['content']),
      imageDescription: json['image_description'] as String?,
      imageCount: _int(json['image_count']),
      pageStart: start is num ? start.toInt() : null,
      pageEnd: end is num ? end.toInt() : null,
    );
  }

  final String id;
  final int position;
  final String title;
  final String content;
  final String? imageDescription;

  /// Tabel di halaman ini, urut dari atas.
  List<ContentTable> get tables => [
    for (final line in content.split('\n'))
      ?ContentTable.tryParseLine(line.trim()),
  ];
  final int imageCount;
  final int? pageStart;
  final int? pageEnd;

  /// "Halaman 3" atau "Halaman 3 sampai 4", kosong kalau tidak diketahui.
  String get pagesText {
    final start = pageStart;
    final end = pageEnd;
    if (start == null) return '';
    if (end == null || end == start) return 'Halaman $start';
    return 'Halaman $start sampai $end';
  }
}

/// Gambar di halaman materi. Di isi halaman, posisinya ditandai baris
/// `[[gambar:<imageKey>]]`.
class PageImage {
  PageImage({
    required this.id,
    required this.imageKey,
    this.pageNumber,
    this.description,
    this.isDecorative = false,
    this.previewUrl,
  });

  factory PageImage.fromJson(Map<String, dynamic> json) {
    final page = json['page_number'];
    final description = json['description'];
    final preview = json['preview_url'];
    return PageImage(
      id: _str(json['id']),
      imageKey: _str(json['image_key']),
      pageNumber: page is num ? page.toInt() : null,
      description: description is String && description.trim().isNotEmpty
          ? description.trim()
          : null,
      isDecorative: json['is_decorative'] == true,
      previewUrl: preview is String ? preview : null,
    );
  }

  final String id;
  final String imageKey;
  final int? pageNumber;
  final String? description;
  final bool isDecorative;

  /// Tautan sementara untuk pratinjau, hanya untuk guru.
  final String? previewUrl;

  /// Belum punya deskripsi dan bukan dekoratif: menghalangi materi terbit.
  bool get needsDescription => !isDecorative && description == null;
}

/// Gambar yang gagal dideskripsikan AI, bisa dicoba ulang satu per satu.
class FailedImage {
  FailedImage({required this.imageId, this.pageNumber, required this.message});

  factory FailedImage.fromJson(Map<String, dynamic> json) {
    final page = json['page_number'];
    return FailedImage(
      imageId: _str(json['image_id']),
      pageNumber: page is num ? page.toInt() : null,
      message: _str(json['message']),
    );
  }

  final String imageId;
  final int? pageNumber;
  final String message;
}

/// Progres pembuatan deskripsi gambar yang berjalan di latar belakang.
class DescribeStatus {
  DescribeStatus({
    this.running = false,
    this.total = 0,
    this.done = 0,
    this.failed = const [],
    this.error,
    this.pending = 0,
  });

  factory DescribeStatus.fromJson(Map<String, dynamic> json) {
    final error = json['error'];
    return DescribeStatus(
      running: json['running'] == true,
      total: _int(json['total']),
      done: _int(json['done']),
      failed: [for (final f in _list(json['failed'])) FailedImage.fromJson(f)],
      error: error is String && error.trim().isNotEmpty ? error.trim() : null,
      pending: _int(json['pending']),
    );
  }

  final bool running;
  final int total;
  final int done;
  final List<FailedImage> failed;

  /// Proses berhenti di tengah karena kesalahan server.
  final String? error;

  /// Gambar yang masih belum punya deskripsi dan bukan dekoratif.
  final int pending;

  /// "3 dari 12 gambar selesai".
  String get progressText => '$done dari $total gambar selesai';
}

/// Halaman satu materi beserta gambar yang dirujuk isinya.
class MaterialPages {
  MaterialPages({
    required this.sections,
    this.images = const {},
    this.hasAudio = false,
    this.isVideo = false,
    this.audioSeconds,
    this.sourceType = 'pdf',
  });

  final List<MaterialSection> sections;

  /// Gambar menurut `imageKey`.
  final Map<String, PageImage> images;

  /// Materi dari rekaman audio atau video: layar baca menampilkan pemutar.
  final bool hasAudio;

  /// Pemutarnya untuk video (label tombol "Putar video").
  final bool isVideo;
  final int? audioSeconds;
  final String sourceType;
}

/// Pilihan jawaban atau item urutan, tanpa kunci jawaban.
class Choice {
  const Choice(this.id, this.text);

  final String id;
  final String text;
}

/// Soal untuk siswa dari `GET /student/quizzes/{id}`.
class StudentQuestion {
  StudentQuestion({
    required this.id,
    required this.type,
    required this.prompt,
    this.choices = const [],
  });

  factory StudentQuestion.fromJson(Map<String, dynamic> json) {
    final type = gameTypeFromApi(json['type']);
    final raw = type == GameType.ordering ? json['items'] : json['options'];
    return StudentQuestion(
      id: _str(json['id']),
      type: type,
      prompt: _str(json['question']),
      choices: [
        for (final c in _list(raw)) Choice(_str(c['id']), _str(c['text'])),
      ],
    );
  }

  final String id;
  final GameType type;
  final String prompt;

  /// quiz: pilihan jawaban. ordering: item dalam urutan acak. Lainnya
  /// kosong.
  final List<Choice> choices;
}

/// Jawaban siswa untuk satu soal. Hanya satu format yang terisi.
class StudentAnswer {
  const StudentAnswer.option(String optionId)
    : _optionId = optionId,
      booleanValue = null,
      textValue = null,
      orderedItemIds = null;

  const StudentAnswer.boolean(bool value)
    : _optionId = null,
      booleanValue = value,
      textValue = null,
      orderedItemIds = null;

  const StudentAnswer.text(String value)
    : _optionId = null,
      booleanValue = null,
      textValue = value,
      orderedItemIds = null;

  const StudentAnswer.order(List<String> itemIds)
    : _optionId = null,
      booleanValue = null,
      textValue = null,
      orderedItemIds = itemIds;

  final String? _optionId;
  final bool? booleanValue;
  final String? textValue;
  final List<String>? orderedItemIds;

  Map<String, dynamic> toJson(String questionId) => {
    'question_id': questionId,
    if (_optionId != null) 'selected_option_ids': [_optionId],
    if (booleanValue != null) 'boolean_value': booleanValue,
    if (textValue != null) 'text_value': textValue,
    if (orderedItemIds != null) 'ordered_item_ids': orderedItemIds,
  };
}

/// Kuis yang siap dikerjakan: soal dan percobaan yang sedang berjalan.
class QuizSession {
  QuizSession({
    required this.quizId,
    required this.attemptId,
    required this.title,
    required this.questions,
    required this.resumed,
  });

  final String quizId;
  final String attemptId;
  final String title;
  final List<StudentQuestion> questions;

  /// `true` kalau melanjutkan percobaan yang belum dikumpulkan.
  final bool resumed;
}

/// Hasil `POST /student/attempts/{id}/submit`.
class SubmitResult {
  SubmitResult({
    required this.attemptId,
    required this.score,
    required this.total,
    required this.deadlinePassed,
  });

  final String attemptId;
  final int score;
  final int total;
  final bool deadlinePassed;
}

class ReviewOption {
  ReviewOption({required this.text, required this.selected, this.isCorrect});

  final String text;
  final bool selected;

  /// Hanya terisi di pembahasan.
  final bool? isCorrect;
}

class ReviewOrderItem {
  ReviewOrderItem({required this.text, this.selectedOrder, this.correctOrder});

  final String text;
  final int? selectedOrder;

  /// Hanya terisi di pembahasan.
  final int? correctOrder;
}

/// Satu soal di lihat ulang jawaban atau pembahasan.
class ReviewItem {
  ReviewItem({
    required this.type,
    required this.prompt,
    required this.isCorrect,
    this.answer,
    this.options = const [],
    this.items = const [],
    this.correctAnswer,
    this.acceptedAnswers,
    this.explanation,
  });

  factory ReviewItem.fromJson(Map<String, dynamic> json) {
    final accepted = json['accepted_answers'];
    return ReviewItem(
      type: gameTypeFromApi(json['type']),
      prompt: _str(json['question']),
      isCorrect: json['is_correct'] == true,
      answer: json['answer'],
      options: [
        for (final o in _list(json['options']))
          ReviewOption(
            text: _str(o['text']),
            selected: o['selected'] == true,
            isCorrect: o['is_correct'] as bool?,
          ),
      ],
      items: [
        for (final i in _list(json['items']))
          ReviewOrderItem(
            text: _str(i['text']),
            selectedOrder: (i['selected_order'] as num?)?.toInt(),
            correctOrder: (i['correct_order'] as num?)?.toInt(),
          ),
      ],
      correctAnswer: json['correct_answer'] as bool?,
      acceptedAnswers: accepted is List
          ? [for (final a in accepted) _str(a)]
          : null,
      explanation: json['explanation'] as String?,
    );
  }

  final GameType type;
  final String prompt;
  final bool isCorrect;

  /// Benar/salah: `bool`. Isian: `String`. Lainnya `null`.
  final Object? answer;
  final List<ReviewOption> options;
  final List<ReviewOrderItem> items;
  final bool? correctAnswer;
  final List<String>? acceptedAnswers;
  final String? explanation;

  /// Jawaban siswa dalam kalimat.
  String get yourAnswer {
    switch (type) {
      case GameType.quiz:
        for (final o in options) {
          if (o.selected) return o.text;
        }
        return 'Tidak dijawab';
      case GameType.trueFalse:
        final a = answer;
        if (a is! bool) return 'Tidak dijawab';
        return a ? 'Benar' : 'Salah';
      case GameType.shortAnswer:
        final a = answer;
        if (a is! String || a.trim().isEmpty) return 'Tidak dijawab';
        return a;
      case GameType.ordering:
        final chosen = [
          for (final i in items)
            if (i.selectedOrder != null) i,
        ]..sort((a, b) => a.selectedOrder! - b.selectedOrder!);
        if (chosen.isEmpty) return 'Tidak dijawab';
        return chosen.map((i) => i.text).join(', lalu ');
    }
  }

  /// Jawaban benar, `null` kalau belum boleh dibuka (sebelum tenggat).
  String? get rightAnswer {
    switch (type) {
      case GameType.quiz:
        for (final o in options) {
          if (o.isCorrect == true) return o.text;
        }
        return null;
      case GameType.trueFalse:
        final c = correctAnswer;
        if (c == null) return null;
        return c ? 'Benar' : 'Salah';
      case GameType.shortAnswer:
        final accepted = acceptedAnswers;
        if (accepted == null || accepted.isEmpty) return null;
        return accepted.join(' atau ');
      case GameType.ordering:
        if (items.any((i) => i.correctOrder == null)) return null;
        final sorted = [...items]
          ..sort((a, b) => a.correctOrder! - b.correctOrder!);
        return sorted.map((i) => i.text).join(', lalu ');
    }
  }
}

/// Hasil `GET /student/attempts/{id}/result` atau `/discussion`.
class AttemptReview {
  AttemptReview({
    required this.attemptId,
    required this.quizTitle,
    required this.score,
    required this.total,
    required this.withKey,
    required this.items,
    this.deadlineAt,
    this.discussionAvailable = false,
  });

  factory AttemptReview.fromJson(
    Map<String, dynamic> json, {
    required bool withKey,
  }) => AttemptReview(
    attemptId: _str(json['attempt_id']),
    quizTitle: _str(json['quiz_title']),
    score: _int(json['score']),
    total: _int(json['total_questions']),
    withKey: withKey,
    deadlineAt: parseTime(json['deadline_at']),
    // Respons pembahasan tidak berisi kolom ini; kalau pembahasannya
    // berhasil dibuka, berarti tersedia.
    discussionAvailable: withKey || json['discussion_available'] == true,
    items: [for (final i in _list(json['review'])) ReviewItem.fromJson(i)],
  );

  final String attemptId;
  final String quizTitle;
  final int score;
  final int total;

  /// `true` untuk pembahasan (berisi jawaban benar dan penjelasan).
  final bool withKey;
  final DateTime? deadlineAt;
  final bool discussionAvailable;
  final List<ReviewItem> items;
}

/// Soal tersimpan satu kuis, untuk guru.
class TeacherQuiz {
  TeacherQuiz({required this.info, required this.questions, this.type});

  final QuizInfo info;
  final List<Question> questions;

  /// Jenis soal kuis ini, diambil dari soal pertama. `null` kalau belum
  /// ada soal.
  final GameType? type;
}

class StudentResult {
  StudentResult({
    required this.studentId,
    required this.name,
    required this.attemptCount,
    this.latest,
  });

  factory StudentResult.fromJson(Map<String, dynamic> json) => StudentResult(
    studentId: _str(json['student_id']),
    name: _str(json['name']),
    attemptCount: _int(json['attempt_count']),
    latest: Attempt.fromJson(json['latest_attempt']),
  );

  final String studentId;
  final String name;
  final int attemptCount;

  /// Percobaan terakhir yang sudah dikumpulkan.
  final Attempt? latest;
}

class QuizResult {
  QuizResult({
    required this.kind,
    required this.status,
    required this.submittedCount,
    required this.students,
    this.averagePercent,
  });

  factory QuizResult.fromJson(Map<String, dynamic> json) => QuizResult(
    kind: json['kind'] == 'post' ? TestKind.post : TestKind.pre,
    status: _status(json['status']),
    submittedCount: _int(json['submitted_count']),
    averagePercent: (json['average_percent'] as num?)?.toDouble(),
    students: [
      for (final s in _list(json['students'])) StudentResult.fromJson(s),
    ],
  );

  final TestKind kind;
  final QuizStatus status;
  final int submittedCount;

  /// `null` kalau belum ada yang mengumpulkan.
  final double? averagePercent;
  final List<StudentResult> students;
}

class MaterialResult {
  MaterialResult({
    required this.id,
    required this.title,
    required this.published,
    required this.quizzes,
  });

  factory MaterialResult.fromJson(Map<String, dynamic> json) => MaterialResult(
    id: _str(json['id']),
    title: _str(json['title']),
    published: json['is_published'] == true,
    quizzes: [for (final q in _list(json['quizzes'])) QuizResult.fromJson(q)],
  );

  final String id;
  final String title;
  final bool published;
  final List<QuizResult> quizzes;

  QuizResult? quiz(TestKind kind) {
    for (final q in quizzes) {
      if (q.kind == kind) return q;
    }
    return null;
  }
}

/// Hasil `GET /teacher/subjects/{id}/results`.
class SubjectResults {
  SubjectResults({
    required this.subject,
    required this.studentCount,
    required this.materials,
  });

  factory SubjectResults.fromJson(Map<String, dynamic> json) => SubjectResults(
    subject: Subject.fromJson(
      json['subject'] is Map<String, dynamic>
          ? json['subject'] as Map<String, dynamic>
          : const {},
    ),
    studentCount: _int(json['student_count']),
    materials: [
      for (final m in _list(json['materials'])) MaterialResult.fromJson(m),
    ],
  );

  final Subject subject;
  final int studentCount;
  final List<MaterialResult> materials;
}

enum JoinStatus { joined, alreadyJoined, notFound }

/// Hasil siswa memasukkan kode akses. [subject] terisi kecuali
/// [JoinStatus.notFound].
class JoinResult {
  const JoinResult(this.status, [this.subject]);

  final JoinStatus status;
  final Subject? subject;
}

enum UserRole { teacher, student }

extension UserRoleInfo on UserRole {
  String get label => this == UserRole.teacher ? 'Guru' : 'Siswa';
}

class Account {
  Account({
    required this.name,
    required this.email,
    required this.role,
    this.roleChosen = true,
  });

  final String name;
  final String email;
  final UserRole role;

  /// `false` untuk akun Google yang baru pertama kali masuk.
  final bool roleChosen;
}
