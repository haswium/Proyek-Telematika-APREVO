// Simbol matematika di layar siswa: tampil sebagai simbol, dibaca TalkBack
// sebagai kata.
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/screens/student/review_screen.dart';
import 'package:aprevo/screens/student/section_reader_screen.dart';

import 'fake_server.dart';

void main() {
  testWidgets('layar baca: paragraf, subjudul, dan butir daftar', (
    tester,
  ) async {
    tallScreen(tester);
    FakeServer({
      'GET /materials/m1/sections': (_) => {
        'material': {'id': 'm1', 'title': 'Aljabar'},
        'sections': [
          {
            'id': 's1',
            'position': 1,
            'title': 'Kuadrat',
            'content':
                '## Rumus x²\nLuas persegi L = s².\n- 1/2 + 1/2 = 1\n'
                '- anak-anak tetap',
          },
        ],
        'images': [],
      },
    }).install();
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      testApp(
        const MaterialSectionsScreen(
          materialId: 'm1',
          materialTitle: 'Aljabar',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapAndPump(tester, find.text('Halaman 1: Kuadrat'));
    await tester.pumpAndSettle();

    // Di layar tetap simbol.
    expect(find.text('Luas persegi L = s².'), findsOneWidget);
    expect(find.text('Rumus x²'), findsOneWidget);
    // TalkBack membaca kata.
    expect(
      find.bySemanticsLabel('Luas persegi L sama dengan s pangkat dua.'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Rumus x pangkat dua'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp('satu per dua tambah satu per dua sama dengan 1'),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('anak-anak tetap')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('pembahasan: soal, jawaban, dan penjelasan', (tester) async {
    tallScreen(tester);
    FakeServer({
      'GET /student/attempts/a1/discussion': (_) => {
        'attempt_id': 'a1',
        'quiz_title': 'Post-test',
        'score': 1,
        'total_questions': 1,
        'review': [
          {
            'question_id': 'q1',
            'type': 'short_answer',
            'question': 'Berapa 3² + 4²?',
            'is_correct': true,
            'answer': '25',
            'accepted_answers': ['25'],
            'explanation': '3² = 9 dan 4² = 16, jadi 9 + 16 = 25.',
          },
        ],
      },
    }).install();
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      testApp(const ReviewScreen(attemptId: 'a1', withKey: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Berapa 3² + 4²?'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'^Soal 1\. Berapa 3 pangkat dua tambah 4 pangkat dua\? Jawabanmu: '
          r'.*Penjelasan: 3 pangkat dua sama dengan 9 dan 4 pangkat dua sama '
          r'dengan 16, jadi 9 tambah 16 sama dengan 25\.$',
        ),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });
}
