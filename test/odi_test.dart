// Tanya Odi: tombol di layar baca, saran cepat, jawaban di liveRegion dan
// fokus TalkBack, batas harian, dan daftar pertanyaan untuk guru.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/student/odi_screen.dart';
import 'package:aprevo/screens/student/section_reader_screen.dart';
import 'package:aprevo/screens/teacher/odi_questions_screen.dart';
import 'package:aprevo/theme/app_theme.dart';

import 'fake_server.dart';

final _section = MaterialSection(
  id: 'sec-1',
  position: 1,
  title: 'Fotosintesis',
  content: 'Tumbuhan membuat makanan di daun.',
);

Map<String, dynamic> _item(String q, String a, {bool blocked = false}) => {
  'id': 'o-$q',
  'question': q,
  'answer': a,
  'blocked': blocked,
  'page_position': 1,
  'created_at': '2026-12-03T03:00:00+00:00',
};

FakeServer _server({
  int remaining = 29,
  Object Function()? onAsk,
  Duration? delay,
}) => FakeServer({
  'GET /student/materials/m1/odi': (_) => {
    'items': [_item('Daun untuk apa?', 'Daun tempat fotosintesis.')],
    'remaining_today': remaining,
    'daily_limit': 30,
  },
  'POST /student/materials/m1/odi': (r) =>
      onAsk?.call() ??
      {
        'item': _item(jsonBody(r)['question'] as String, 'Intinya: 1/2 daun.'),
        'remaining_today': remaining - 1,
        'daily_limit': 30,
      },
  'GET /teacher/materials/m1/odi-questions': (_) => {
    'material': {'id': 'm1', 'title': 'Tumbuhan'},
    'total': 2,
    'student_count': 1,
    'items': [
      {..._item('Apa itu akar?', 'Akar menyerap air.'), 'student_name': 'Sari'},
      {
        ..._item(
          'Jawaban soal 1?',
          'Pertanyaan ini mirip soal kuis.',
          blocked: true,
        ),
        'student_name': 'Sari',
      },
    ],
  },
}, delay: delay);

Future<void> _openOdi(WidgetTester tester) async {
  tallScreen(tester);
  await tester.pumpWidget(
    testApp(
      OdiScreen(materialId: 'm1', materialTitle: 'Tumbuhan', section: _section),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tombol Tanya Odi hanya untuk siswa dan cukup besar', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    tallScreen(tester);
    Future<void> pump(String? odi) => tester.pumpWidget(
      testApp(
        SectionReaderScreen(
          materialTitle: 'Tumbuhan',
          sections: [_section],
          odiMaterialId: odi,
        ),
      ),
    );
    await pump(null);
    await tester.pumpAndSettle();
    expect(find.text('Tanya Odi tentang halaman ini'), findsNothing);

    await pump('m1');
    await tester.pumpAndSettle();
    final button = find.widgetWithText(
      OutlinedButton,
      'Tanya Odi tentang halaman ini',
    );
    expect(tester.getSize(button).height, greaterThanOrEqualTo(kTouchTarget));
    expect(
      tester.getSemantics(button),
      containsSemantics(
        label: 'Tanya Odi tentang halaman ini',
        isButton: true,
        hasTapAction: true,
      ),
    );
    _server().install();
    await tapAndPump(tester, button);
    await tester.pumpAndSettle();
    expect(find.byType(OdiScreen), findsOneWidget);
    handle.dispose();
  });

  testWidgets(
    'saran cepat: Odi berpikir diumumkan, jawaban live lalu difokus',
    (tester) async {
      final handle = tester.ensureSemantics();
      final log = watchScreenReader(tester);
      final server = _server(delay: const Duration(milliseconds: 50))
        ..install();
      await _openOdi(tester);
      expect(
        find.textContaining('Sisa 29 pertanyaan hari ini'),
        findsOneWidget,
      );
      expect(find.text('Riwayat tanya jawab (1)'), findsOneWidget);

      await tester.tap(find.text('Apa inti halaman ini?'));
      await tester.pump();
      expect(log.said.last, 'Odi sedang berpikir.');
      expect(find.text('Odi sedang berpikir...'), findsOneWidget);
      await tester.pumpAndSettle();

      expect(server.bodyOf('POST /student/materials/m1/odi'), {
        'question': 'Apa inti halaman ini?',
        'section_id': 'sec-1',
      });
      const label =
          'Pertanyaan: Apa inti halaman ini?. Halaman 1. Jawaban Odi: '
          'Intinya: satu per dua daun.';
      expectLive(tester, label);
      expect(log.focusedOn(tester, find.bySemanticsLabel(label)), isTrue);
      expect(find.textContaining('Sisa 28 pertanyaan'), findsOneWidget);
      expect(find.text('Riwayat tanya jawab (1)'), findsOneWidget);
      handle.dispose();
    },
  );

  testWidgets('pertanyaan diketik dan pertanyaan kosong ditolak', (
    tester,
  ) async {
    final server = _server()..install();
    await _openOdi(tester);
    await tapAndPump(tester, find.text('Kirim ke Odi'));
    expect(
      find.text('Tulis pertanyaanmu dulu, atau pilih salah satu saran.'),
      findsOneWidget,
    );
    expect(server.requests.where((r) => r.method == 'POST'), isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, 'Pertanyaanmu untuk Odi'),
      '  Kenapa daun hijau? ',
    );
    await tapAndPump(tester, find.text('Kirim ke Odi'));
    await tester.pumpAndSettle();
    expect(
      server.bodyOf('POST /student/materials/m1/odi')['question'],
      'Kenapa daun hijau?',
    );
  });

  testWidgets('batas harian: pesan ramah dibacakan', (tester) async {
    final handle = tester.ensureSemantics();
    _server(
      onAsk: () => jsonResponse({
        'detail':
            'Odi sudah menjawab 30 pertanyaanmu hari ini. Odi istirahat dulu, '
            'ya.',
      }, 429),
    ).install();
    await _openOdi(tester);
    await tapAndPump(tester, find.text('Beri contoh'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Odi istirahat dulu'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('jatah habis: tombol mati dan alasannya dibacakan', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _server(remaining: 0).install();
    await _openOdi(tester);
    expectLive(
      tester,
      'Jatah pertanyaan hari ini sudah habis. Besok kamu bisa bertanya lagi, '
      'atau tanyakan ke gurumu.',
    );
    final send = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Beri contoh'),
    );
    expect(send.onPressed, isNull);
    handle.dispose();
  });

  testWidgets('guru membaca pertanyaan siswa per materi', (tester) async {
    final handle = tester.ensureSemantics();
    _server().install();
    tallScreen(tester);
    await tester.pumpWidget(
      testApp(
        const OdiQuestionsScreen(materialId: 'm1', materialTitle: 'Tumbuhan'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 pertanyaan dari 1 siswa.'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Sari, halaman 1, .*Pertanyaan: Apa itu akar\?'),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Jawaban ditahan karena mirip soal kuis')),
      findsOneWidget,
    );
    handle.dispose();
  });
}
