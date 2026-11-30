import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/data/app_store.dart';
import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/student/student_shell.dart';

import 'fake_server.dart';

Map<String, dynamic> _quiz(String id, String kind, [int? correct]) => {
  'id': id,
  'kind': kind,
  'title': kind == 'pre' ? 'Pre-test' : 'Post-test',
  'status': 'open',
  'available_from': '2026-11-01T08:00:00+07:00',
  'deadline_at': '2026-12-30T21:00:00+07:00',
  'attempts_used': correct == null ? 0 : 1,
  'latest_attempt': correct == null
      ? null
      : {
          'attempt_id': 'a-$id',
          'correct_count': correct,
          'total_questions': 5,
          'submitted_at': '2026-11-10T08:00:00+07:00',
        },
};

void main() {
  test('bintang dari post-test, atau pre-test kalau post-test belum', () {
    LessonMaterial material(int? pre, int? post) => LessonMaterial.fromJson({
      'id': 'm',
      'title': 'M',
      'quizzes': [_quiz('p', 'pre', pre), _quiz('q', 'post', post)],
    });

    expect(material(2, null).stars, 1);
    expect(material(2, null).finished, isFalse);
    expect(material(2, null).starSource, TestKind.pre);
    expect(material(2, 5).stars, 3);
    expect(material(2, 5).finished, isTrue);
    expect(material(5, 3).stars, 2, reason: 'post-test 3/5 = 60%');
    expect(material(null, null).stars, 0);
    expect(material(null, null).starSource, isNull);
  });

  testWidgets('ringkasan sama dengan kartu dan ter-refresh setelah kuis', (
    tester,
  ) async {
    tallScreen(tester);
    int? post;
    final server = FakeServer({
      'GET /student/subjects': (_) => {
        'subjects': [
          {'id': 's1', 'name': '7A Geografi'},
        ],
      },
      'GET /student/subjects/s1/materials': (_) => {
        'subject': {'id': 's1', 'name': '7A Geografi'},
        'materials': [
          {
            'id': 'm1',
            'title': 'Peta',
            'quizzes': [_quiz('pre1', 'pre', 2), _quiz('post1', 'post', post)],
          },
          {
            'id': 'm2',
            'title': 'Iklim',
            'quizzes': [_quiz('pre2', 'pre', 2), _quiz('post2', 'post')],
          },
        ],
      },
      'POST /student/attempts/x/submit': (_) {
        post = 5;
        return {'correct_count': 5, 'total_questions': 5};
      },
    })..install();

    await tester.pumpWidget(
      testApp(const StudentProgressTab(studentName: 'Sari')),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('mengumpulkan 2 bintang'), findsOneWidget);
    expect(find.textContaining('0 dari 2 materi selesai'), findsOneWidget);
    expect(
      find.textContaining('Materi selesai kalau post-test sudah dikerjakan'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Belum selesai, kerjakan post-test. 1 dari 3 bintang dari pre-test',
      ),
      findsNWidgets(2),
    );

    // Siswa mengumpulkan post-test materi pertama: tab ikut diperbarui.
    await store.submitAttempt('x');
    await tester.pumpAndSettle();
    expect(server.requests.length, greaterThan(3));
    expect(find.textContaining('mengumpulkan 4 bintang'), findsOneWidget);
    expect(find.textContaining('1 dari 2 materi selesai'), findsOneWidget);
    expect(
      find.text('Selesai. 3 dari 3 bintang dari post-test'),
      findsOneWidget,
    );
  });
}
