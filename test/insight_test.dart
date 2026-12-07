// Insight AI guru: membuat insight, memantau status, pengumuman selesai dan
// fokus TalkBack ke ringkasan, pesan gagal di liveRegion, dan insight satu
// siswa.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/teacher/insight_screen.dart';

import 'fake_server.dart';

final _subject = Subject(id: 's1', name: '7 Geografi');
const _url = 'GET /teacher/subjects/s1/insight';
const _start = 'POST /teacher/subjects/s1/insight';

const _insight = {
  'id': 'i1',
  'created_at': '2026-12-03T03:00:00+00:00',
  'ai_generated': true,
  'scope': 'class',
  'summary': 'Nilai kelas naik 1/2 kali lipat di materi Peta.',
  'reteach': [
    {
      'material_id': 'm1',
      'material_title': 'Peta',
      'topic': 'Skala',
      'reason': 'Banyak yang salah soal skala.',
      'pages': [2, 3],
      'questions': [
        {'kind': 'post', 'number': 1, 'text': 'Apa arti skala peta?'},
      ],
    },
  ],
  'attention': [
    {'student_id': 'u2', 'name': 'Budi Santoso', 'reason': 'Belum hadir.'},
  ],
  'top_improvers': [
    {
      'student_id': 'u1',
      'name': 'Andi',
      'reason': 'Naik pesat.',
      'average_gain': 25,
    },
  ],
  'strengths': <String>[],
  'actions': ['Ulangi halaman 2.', 'Ajak Budi mengerjakan kuis.'],
};

Map<String, dynamic> _state(String status, {Object? insight, String? error}) =>
    {
      'job': {'status': status, 'error': error},
      'insight': insight,
    };

Future<void> _open(WidgetTester tester, Widget screen) async {
  tallScreen(tester);
  await tester.pumpWidget(testApp(screen));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('membuat insight kelas, diumumkan, dan fokus ke ringkasan', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var status = 'idle';
    Object? insight;
    final server = FakeServer({
      _url: (_) => _state(status, insight: insight),
      _start: (_) {
        status = 'running';
        return _state('running');
      },
    })..install();
    final log = watchScreenReader(tester);
    await _open(tester, InsightScreen(subject: _subject));

    expect(find.text(kInsightDisclaimer), findsOneWidget);
    expect(
      find.text('Belum ada insight untuk kelas ini. Tekan Buat insight.'),
      findsOneWidget,
    );

    await tapAndPump(tester, find.text('Buat insight'));
    await tester.pump();
    expect(server.bodyOf(_start), isEmpty);
    expect(log.said.last, startsWith('Odi sedang membuat insight 7 Geografi'));
    expect(find.text('Odi sedang membuat insight…'), findsOneWidget);
    // Tombol tidak bisa ditekan lagi selama insight dibuat.
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Buat insight'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(button.onPressed, isNull);

    status = 'idle';
    insight = _insight;
    await tester.pump(kInsightPollInterval);
    await tester.pumpAndSettle();

    expect(log.said.last, 'Insight selesai dibuat.');
    final summary = find.bySemanticsLabel(
      RegExp(r'^Nilai kelas naik satu per dua kali lipat'),
    );
    expect(log.focusedOn(tester, summary), isTrue);
    expect(find.text('Buat ulang insight'), findsOneWidget);
    expect(find.text('Perlu dijelaskan ulang'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Peta: Skala. Banyak yang salah soal skala. Halaman 2, 3. '
        'Soal 1 post-test: Apa arti skala peta?',
      ),
      findsOneWidget,
    );
    expect(find.text('Andi, rata-rata kenaikan +25'), findsOneWidget);
    expect(find.text('Budi Santoso'), findsOneWidget);
    expect(find.text('Saran 2'), findsOneWidget);
    // Kekuatan kosong: judulnya tidak tampil.
    expect(find.text('Yang sudah dikuasai'), findsNothing);
    handle.dispose();
  });

  testWidgets('gagal dibuat: pesan backend di liveRegion', (tester) async {
    final handle = tester.ensureSemantics();
    var status = 'idle';
    FakeServer({
      _url: (_) => status == 'failed'
          ? _state('failed', error: 'Batas pemakaian Gemini tercapai.')
          : _state(status),
      _start: (_) {
        status = 'running';
        return _state('running');
      },
    }).install();
    await _open(tester, InsightScreen(subject: _subject));
    await tapAndPump(tester, find.text('Buat insight'));
    await tester.pump();
    status = 'failed';
    await tester.pump(kInsightPollInterval);
    await tester.pumpAndSettle();
    expectLive(tester, 'Batas pemakaian Gemini tercapai.');
    expect(find.text('Buat insight'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('belum ada nilai: penolakan backend dibacakan', (tester) async {
    final handle = tester.ensureSemantics();
    FakeServer({
      _url: (_) => _state('idle'),
      _start: (_) => jsonResponse({
        'detail': 'Belum ada pre-test atau post-test yang dikumpulkan.',
      }, 409),
    }).install();
    await _open(tester, InsightScreen(subject: _subject));
    await tapAndPump(tester, find.text('Buat insight'));
    await tester.pumpAndSettle();
    expectLive(tester, 'Belum ada pre-test atau post-test yang dikumpulkan.');
    handle.dispose();
  });

  testWidgets('insight satu siswa memakai student_id', (tester) async {
    final server = FakeServer({
      _url: (_) => _state('idle', insight: {..._insight, 'scope': 'student'}),
      _start: (_) => _state('running'),
    })..install();
    await _open(
      tester,
      InsightScreen(subject: _subject, studentId: 'u1', studentName: 'Andi'),
    );
    expect(find.text('Insight Andi'), findsOneWidget);
    expect(server.requests.first.url.queryParameters['student_id'], 'u1');
    await tapAndPump(tester, find.text('Buat ulang insight'));
    await tester.pumpAndSettle();
    expect(server.bodyOf(_start), {'student_id': 'u1'});
    // Pemantauan berhenti saat layar ditutup.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(kInsightPollInterval);
  });
}
