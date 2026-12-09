import 'dart:ui' as ui;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/student/play_game_screen.dart';
import 'package:aprevo/screens/student/review_screen.dart';
import 'package:aprevo/services/settings.dart';
import 'package:aprevo/services/time_format.dart';

import 'fake_server.dart';
import 'fake_sound.dart';

final _deadline = DateTime(2026, 11, 3, 21);

QuizInfo _quiz() => QuizInfo(
  id: 'k1',
  kind: TestKind.pre,
  title: 'Pre-test',
  status: QuizStatus.open,
  availableFrom: DateTime(2026, 11, 1, 7),
  deadlineAt: _deadline,
);

Map<String, dynamic> _review({required bool withKey}) => {
  'attempt_id': 'a1',
  'quiz_id': 'k1',
  'quiz_title': 'Pre-test',
  'score': 1,
  'total_questions': 2,
  'deadline_at': isoWithOffset(_deadline),
  if (!withKey) 'discussion_available': false,
  'review': [
    {
      'question_id': 'q1',
      'type': 'multiple_choice',
      'question': 'Di mana fotosintesis terjadi?',
      'is_correct': true,
      'answer': null,
      'options': [
        {
          'option_id': 'o1',
          'text': 'Akar',
          'selected': false,
          if (withKey) 'is_correct': false,
        },
        {
          'option_id': 'o2',
          'text': 'Daun',
          'selected': true,
          if (withKey) 'is_correct': true,
        },
      ],
      if (withKey) 'explanation': 'Daun punya kloroplas.',
    },
    {
      'question_id': 'q2',
      'type': 'true_false',
      'question': 'Akar membuat makanan.',
      'is_correct': false,
      'answer': true,
      if (withKey) 'correct_answer': false,
      if (withKey) 'explanation': null,
    },
  ],
};

FakeServer _quizServer() => FakeServer({
  'GET /student/quizzes/k1': (_) => {
    'quiz': {'id': 'k1', 'title': 'Pre-test', 'attempt_limit': null},
    'questions': [
      {
        'id': 'q1',
        'type': 'multiple_choice',
        'question': 'Di mana fotosintesis terjadi?',
        'options': [
          {'id': 'o1', 'text': 'Akar'},
          {'id': 'o2', 'text': 'Daun'},
        ],
      },
      {'id': 'q2', 'type': 'true_false', 'question': 'Akar membuat makanan.'},
    ],
  },
  'POST /quizzes/k1/attempts': (_) => {
    'message': 'Percobaan kuis berhasil dimulai',
    'attempt': {'id': 'a1', 'submitted_at': null},
  },
  'PUT /student/attempts/a1/answers/q1': (_) => {'is_correct': true},
  'PUT /student/attempts/a1/answers/q2': (_) => {'is_correct': false},
  'POST /student/attempts/a1/submit': (_) => {
    'attempt_id': 'a1',
    'correct_count': 1,
    'total_questions': 2,
    'deadline_passed': false,
  },
})..install();

PlayGameScreen _play() => PlayGameScreen(
  quiz: _quiz(),
  materialTitle: 'Tumbuhan',
  studentName: 'Dimas',
);

/// Membuka kuis dua soal, menekan Mulai di ringkasan, dan menunggu soal
/// pertama tampil.
///
/// Dengan [pushed], layar dibuka di atas layar lain sehingga ada tombol
/// Kembali.
Future<void> _openQuiz(WidgetTester tester, {bool pushed = false}) async {
  if (pushed) {
    await tester.pumpWidget(
      testApp(
        Builder(
          builder: (context) => GestureDetector(
            onTap: () => Navigator.push(
              context,
              PageRouteBuilder<void>(pageBuilder: (_, _, _) => _play()),
            ),
            child: const Text('Buka kuis'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka kuis'));
  } else {
    await tester.pumpWidget(testApp(_play()));
  }
  await tester.pumpAndSettle();
  await tapAndPump(tester, find.text('Mulai'));
  await tester.pumpAndSettle();
}

/// Menjawab soal yang tampil dan menunggu hasilnya.
Future<void> _answer(WidgetTester tester, String choice) async {
  await tapAndPump(tester, find.bySemanticsLabel(choice));
  await tapAndPump(tester, find.text('Periksa Jawaban'));
  await tester.pumpAndSettle();
}

/// Meniru TalkBack yang memindahkan fokusnya ke node [finder] karena siswa
/// menggeser: Android mengirim aksi didGainAccessibilityFocus ke Flutter.
void _screenReaderFocusedOn(WidgetTester tester, Finder finder) {
  tester.binding.platformDispatcher.onSemanticsActionEvent!(
    ui.SemanticsActionEvent(
      type: SemanticsAction.didGainAccessibilityFocus,
      viewId: tester.view.viewId,
      nodeId: tester.getSemantics(finder).id,
    ),
  );
}

/// Label dalam urutan geser kanan TalkBack.
List<String> _labelsInOrder(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    if (node.label.isNotEmpty) node.label,
];

const _mixedSummary =
    'Pre-test Tumbuhan. 2 soal: 1 pilihan ganda, masing-masing 2 pilihan; '
    '1 benar atau salah. Jenis soal diumumkan saat berganti. Pilihan ganda: '
    'Pilih satu jawaban. Benar atau salah: Pilih Benar atau Salah. Lalu '
    'tekan Periksa Jawaban.';

void main() {
  testWidgets('kuis: tiap soal hanya benar/salah, lalu hasil', (tester) async {
    tallScreen(tester);
    final server = _quizServer();
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(testApp(_play()));
    expect(find.bySemanticsLabel('Menyiapkan soal Pre-test.'), findsOneWidget);
    await tester.pumpAndSettle();
    await tapAndPump(tester, find.text('Mulai'));
    await tester.pumpAndSettle();
    expect(find.text('Soal 1 dari 2'), findsOneWidget);
    // Hanya TalkBack: tidak ada tombol suara aplikasi.
    expect(find.textContaining('Dengarkan'), findsNothing);

    await tapAndPump(tester, find.bySemanticsLabel('Pilihan B, Daun'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pumpAndSettle();
    expect(server.bodyOf('PUT /student/attempts/a1/answers/q1'), {
      'question_id': 'q1',
      'selected_option_ids': ['o2'],
    });
    expectLive(tester, 'Benar! Hebat! Jawabanmu: Pilihan B, Daun. ');

    await tapAndPump(tester, find.text('Soal berikutnya'));
    await tapAndPump(tester, find.bySemanticsLabel('Benar'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pumpAndSettle();
    expect(server.bodyOf('PUT /student/attempts/a1/answers/q2'), {
      'question_id': 'q2',
      'boolean_value': true,
    });
    // Tanpa jawaban benar dan pembahasan.
    expectLive(
      tester,
      'Belum tepat, tidak apa-apa. Jawabanmu: Benar. Tetap semangat, kamu '
      'pasti bisa!',
    );
    expect(find.textContaining('Jawaban yang benar'), findsNothing);

    await tapAndPump(tester, find.text('Kumpulkan dan lihat hasil'));
    await tester.pumpAndSettle();
    expect(find.text('Benar 1 dari 2'), findsOneWidget);
    expect(find.text('Lihat jawabanku'), findsOneWidget);
    expect(find.textContaining('Dengarkan'), findsNothing);
    expect(find.text('Buka pembahasan'), findsNothing);
    expect(
      find.text(
        'Jawaban benar dan pembahasan terbuka setelah '
        '${formatDateTime(_deadline)}.',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('bunyi benar dan salah, pengumuman tetap ada', (tester) async {
    tallScreen(tester);
    _quizServer();
    fakeSound.played.clear();
    final handle = tester.ensureSemantics();
    await _openQuiz(tester);

    await tapAndPump(tester, find.bySemanticsLabel('Pilihan B, Daun'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pumpAndSettle();
    expect(fakeSound.played, ['sounds/checking.wav', 'sounds/correct.wav']);
    expectLive(tester, 'Benar! Hebat! Jawabanmu: Pilihan B, Daun. ');

    await tapAndPump(tester, find.text('Soal berikutnya'));
    await tapAndPump(tester, find.bySemanticsLabel('Benar'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pumpAndSettle();
    expect(fakeSound.played, [
      'sounds/checking.wav',
      'sounds/correct.wav',
      'sounds/checking.wav',
      'sounds/wrong.wav',
    ]);
    expectLive(
      tester,
      'Belum tepat, tidak apa-apa. Jawabanmu: Benar. Tetap semangat, kamu '
      'pasti bisa!',
    );
    handle.dispose();
  });

  testWidgets('bunyi dimatikan di Profil: tidak berbunyi', (tester) async {
    tallScreen(tester);
    _quizServer();
    fakeSound.played.clear();
    await Settings.setSoundEffects(false);
    addTearDown(() => Settings.setSoundEffects(true));
    await _openQuiz(tester);

    await tapAndPump(tester, find.bySemanticsLabel('Pilihan B, Daun'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pumpAndSettle();
    expect(fakeSound.played, isEmpty);
    expect(find.text('Benar! Hebat!'), findsOneWidget);
  });

  testWidgets('soal berikutnya: fokus TalkBack pindah ke teks soal', (
    tester,
  ) async {
    tallScreen(tester);
    _quizServer();
    final handle = tester.ensureSemantics();
    await _openQuiz(tester);
    await tapAndPump(tester, find.bySemanticsLabel('Pilihan B, Daun'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pumpAndSettle();
    final reader = watchScreenReader(tester);

    await tapAndPump(tester, find.text('Soal berikutnya'));
    await tester.pump();
    expect(
      reader.focusedOn(tester, find.text('Akar membuat makanan.')),
      isTrue,
    );
    // Jenis soal berganti dari pilihan ganda ke benar atau salah.
    expect(
      reader.said.last,
      'Soal 2 dari 2. Jenis soal berganti: benar atau salah. Tentukan '
      'pernyataan ini benar atau salah.',
    );
    handle.dispose();
  });

  testWidgets('ringkasan awal tes: diumumkan, fokus di judul, lalu Mulai', (
    tester,
  ) async {
    tallScreen(tester);
    _quizServer();
    final handle = tester.ensureSemantics();
    final reader = watchScreenReader(tester);
    await tester.pumpWidget(testApp(_play()));
    await tester.pumpAndSettle();

    expect(find.text('Soal 1 dari 2'), findsNothing);
    expect(reader.said, contains(_mixedSummary));
    expect(reader.focusedOn(tester, find.text('Pre-test Tumbuhan')), isTrue);
    expect(
      tester.getSemantics(find.text('Pre-test Tumbuhan')),
      isSemantics(label: 'Pre-test Tumbuhan', isHeader: true),
    );

    await tapAndPump(tester, find.text('Mulai'));
    await tester.pump();
    expect(find.text('Soal 1 dari 2'), findsOneWidget);
    expect(reader.said.last, 'Soal 1 dari 2. Pilih satu jawaban yang benar.');
    expect(
      reader.focusedOn(tester, find.text('Di mana fotosintesis terjadi?')),
      isTrue,
    );
    handle.dispose();
  });

  test('ringkasan: satu jenis soal menyebut jumlah pilihan', () {
    StudentQuestion mc(String id) => StudentQuestion(
      id: id,
      type: GameType.quiz,
      prompt: 'Soal $id',
      choices: const [
        Choice('a', 'A'),
        Choice('b', 'B'),
        Choice('c', 'C'),
        Choice('d', 'D'),
      ],
    );
    expect(
      QuizSummary(TestKind.pre, 'Pesan Rahasia', [
        for (var i = 0; i < 10; i++) mc('$i'),
      ]).spoken,
      'Pre-test Pesan Rahasia. 10 soal pilihan ganda, masing-masing 4 '
      'pilihan. Pilih satu jawaban, lalu tekan Periksa Jawaban.',
    );
    expect(
      QuizSummary(TestKind.post, 'Peta', [
        StudentQuestion(id: '1', type: GameType.ordering, prompt: 'Urutkan'),
      ]).spoken,
      'Post-test Peta. 1 soal urutan. Susun urutan dengan tombol Naikkan dan '
      'Turunkan, lalu tekan Periksa Jawaban.',
    );
  });

  testWidgets('setelah diperiksa: hasil dibacakan, lalu fokus ke Soal '
      'berikutnya', (tester) async {
    tallScreen(tester);
    _quizServer();
    final handle = tester.ensureSemantics();
    await _openQuiz(tester, pushed: true);
    final reader = watchScreenReader(tester);

    await tapAndPump(tester, find.bySemanticsLabel('Pilihan B, Daun'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pump();
    expectLive(tester, 'Benar! Hebat! Jawabanmu: Pilihan B, Daun. ');
    // Fokus belum dipindah supaya kartu hasil selesai dibacakan dulu.
    expect(reader.focused, isEmpty);

    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(reader.focusedOn(tester, find.text('Soal berikutnya')), isTrue);

    // Urutan geser kanan: nomor soal, pertanyaan, pilihan, Periksa Jawaban,
    // hasil, Soal berikutnya. Tombol Kembali sesudahnya.
    final labels = _labelsInOrder(tester);
    int at(String label) => labels.indexWhere((l) => l.startsWith(label));
    final order = [
      at('Soal 1 dari 2'),
      at('Di mana fotosintesis terjadi?'),
      at('Pilihan A, Akar'),
      at('Pilihan B, Daun'),
      at('Periksa Jawaban'),
      at('Benar! Hebat!'),
      at('Soal berikutnya'),
      at('Kembali'),
    ];
    expect(order, everyElement(isNonNegative), reason: '$labels');
    expect(order, orderedEquals([...order]..sort()), reason: '$labels');
    // Hanya menu atas (Kembali dan judulnya) yang dibaca setelah isi layar.
    expect(labels.sublist(at('Kembali')), [
      'Kembali',
      'Pre-test: Tumbuhan',
    ], reason: '$labels');

    // Soal terakhir: fokus ke tombol Kumpulkan dan lihat hasil.
    await tapAndPump(tester, find.text('Soal berikutnya'));
    await tester.pumpAndSettle();
    await _answer(tester, 'Benar');
    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(
      reader.focusedOn(tester, find.text('Kumpulkan dan lihat hasil')),
      isTrue,
    );
    handle.dispose();
  });

  testWidgets('siswa menggeser TalkBack selama jeda: fokus tidak direbut', (
    tester,
  ) async {
    tallScreen(tester);
    _quizServer();
    final handle = tester.ensureSemantics();
    await _openQuiz(tester);
    final reader = watchScreenReader(tester);

    await tapAndPump(tester, find.bySemanticsLabel('Pilihan B, Daun'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pump(const Duration(seconds: 1));
    // TalkBack melaporkan fokusnya pindah ke pertanyaan karena siswa
    // menggeser sendiri.
    _screenReaderFocusedOn(tester, find.text('Di mana fotosintesis terjadi?'));

    await tester.pump(const Duration(seconds: 10));
    expect(reader.focused, isEmpty);
    expect(find.text('Soal berikutnya'), findsOneWidget);

    // Soal berikutnya: kalau siswa diam, fokus tetap pindah seperti biasa.
    await tapAndPump(tester, find.text('Soal berikutnya'));
    await tester.pumpAndSettle();
    await _answer(tester, 'Benar');
    reader.focused.clear();
    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(
      reader.focusedOn(tester, find.text('Kumpulkan dan lihat hasil')),
      isTrue,
    );
    handle.dispose();
  });

  testWidgets('siswa menekan Tab selama jeda: fokus tidak direbut', (
    tester,
  ) async {
    tallScreen(tester);
    _quizServer();
    final handle = tester.ensureSemantics();
    await _openQuiz(tester);
    final reader = watchScreenReader(tester);

    await tapAndPump(tester, find.bySemanticsLabel('Pilihan B, Daun'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final chosen = FocusManager.instance.primaryFocus;

    await tester.pump(const Duration(seconds: 10));
    expect(reader.focused, isEmpty);
    // Fokus keyboard tetap di tempat yang dipilih siswa.
    expect(FocusManager.instance.primaryFocus, same(chosen));
    handle.dispose();
  });

  testWidgets('memeriksa jawaban: diumumkan, ada penanda, tombol terkunci', (
    tester,
  ) async {
    tallScreen(tester);
    // Server lambat: tiap permintaan dijawab setelah 12 detik.
    final server = FakeServer(
      _quizServer().routes,
      delay: const Duration(seconds: 12),
    )..install();
    fakeSound.played.clear();
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(testApp(_play()));
    await tester.pump(const Duration(seconds: 13));
    await tester.pump(const Duration(seconds: 13));
    await tester.pumpAndSettle();
    await tapAndPump(tester, find.text('Mulai'));
    await tester.pumpAndSettle();
    final reader = watchScreenReader(tester);

    await tapAndPump(tester, find.bySemanticsLabel('Pilihan B, Daun'));
    await tapAndPump(tester, find.text('Periksa Jawaban'));
    expect(reader.said, ['Sedang memeriksa jawaban, mohon tunggu.']);
    expect(fakeSound.played, ['sounds/checking.wav']);
    expect(
      find.bySemanticsLabel('Sedang memeriksa jawaban, mohon tunggu'),
      findsOneWidget,
    );
    expect(find.text('Memeriksa...'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Memeriksa...')),
      isSemantics(isButton: true, isEnabled: false),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Pilihan A, Akar')),
      isSemantics(isEnabled: false),
    );
    // Ketukan kedua tidak mengirim ulang.
    await tester.tap(find.text('Memeriksa...'));
    await tester.tap(find.bySemanticsLabel('Pilihan A, Akar'));
    await tester.pump();

    await tester.pump(const Duration(seconds: 5));
    expect(reader.said.last, 'Masih memeriksa.');
    expect(fakeSound.played, ['sounds/checking.wav', 'sounds/checking.wav']);

    await tester.pump(const Duration(seconds: 8));
    await tester.pump();
    expect(server.requests.where((r) => r.method == 'PUT'), hasLength(1));
    expect(server.bodyOf('PUT /student/attempts/a1/answers/q1'), {
      'question_id': 'q1',
      'selected_option_ids': ['o2'],
    });
    expect(
      find.bySemanticsLabel('Sedang memeriksa jawaban, mohon tunggu'),
      findsNothing,
    );
    expect(find.text('Benar! Hebat!'), findsOneWidget);
    final count = reader.said.length;
    await tester.pump(const Duration(seconds: 10));
    expect(
      reader.said.skip(count).where((m) => m.startsWith('Masih')),
      isEmpty,
    );
    handle.dispose();
  });

  testWidgets('kuis di luar jadwal: pesan backend dibacakan', (tester) async {
    FakeServer({
      'GET /student/quizzes/k1': (_) =>
          jsonResponse({'detail': 'Deadline kuis telah lewat'}, 403),
    }).install();
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      testApp(
        PlayGameScreen(
          quiz: _quiz(),
          materialTitle: 'Tumbuhan',
          studentName: 'Dimas',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expectLive(tester, 'Deadline kuis telah lewat.');
    expect(find.text('Coba lagi'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('lihat ulang: tanpa kunci sebelum tenggat', (tester) async {
    tallScreen(tester);
    FakeServer({
      'GET /student/attempts/a1/result': (_) => _review(withKey: false),
    }).install();
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      testApp(const ReviewScreen(attemptId: 'a1', withKey: false)),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        'Soal 1. Di mana fotosintesis terjadi? Jawabanmu: Daun. Benar.',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        'Soal 2. Akar membuat makanan. Jawabanmu: Benar. Salah.',
      ),
      findsOneWidget,
    );
    expect(find.text('Jawaban benar'), findsNothing);
    expect(find.text('Buka pembahasan'), findsNothing);
    handle.dispose();
  });

  testWidgets('tutup pembahasan: kembali ke Jawabanku, bukan ke luar', (
    tester,
  ) async {
    // Pembahasan dibuka di atas Jawabanku, jadi saat ditutup Flutter
    // mengembalikan fokus TalkBack ke tombol Buka pembahasan.
    tallScreen(tester);
    FakeServer({
      'GET /student/attempts/a1/result': (_) => {
        ..._review(withKey: false),
        'discussion_available': true,
      },
      'GET /student/attempts/a1/discussion': (_) => _review(withKey: true),
    }).install();
    await tester.pumpWidget(
      testApp(const ReviewScreen(attemptId: 'a1', withKey: false)),
    );
    await tester.pumpAndSettle();

    await tapAndPump(tester, find.text('Buka pembahasan'));
    await tester.pumpAndSettle();
    expect(find.text('Pembahasan'), findsOneWidget);

    await tester.tap(find.byTooltip('Kembali'));
    await tester.pumpAndSettle();
    expect(find.text('Jawabanku'), findsOneWidget);
    expect(find.text('Buka pembahasan'), findsOneWidget);
  });

  testWidgets('pembahasan: jawaban benar dan penjelasan', (tester) async {
    tallScreen(tester);
    FakeServer({
      'GET /student/attempts/a1/discussion': (_) => _review(withKey: true),
    }).install();
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      testApp(const ReviewScreen(attemptId: 'a1', withKey: true)),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(
        'Soal 1. Di mana fotosintesis terjadi? Jawabanmu: Daun. Benar. '
        'Jawaban benar: Daun. Penjelasan: Daun punya kloroplas.',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        'Soal 2. Akar membuat makanan. Jawabanmu: Benar. Salah. Jawaban '
        'benar: Salah.',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });
}
