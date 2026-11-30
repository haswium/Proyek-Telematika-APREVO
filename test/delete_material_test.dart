import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/teacher/material_editor_screen.dart';
import 'package:aprevo/screens/teacher/subject_detail_screen.dart';

import 'fake_server.dart';

final _subject = Subject(id: 's1', name: 'Kelas 2', accessCode: 'KXPRTA');

FakeServer _server({bool published = false}) {
  var deleted = false;
  return FakeServer({
    'GET /teacher/subjects/s1/materials': (_) => {
      'materials': [
        if (!deleted)
          {
            'id': 'm1',
            'title': 'Peta',
            'is_published': published,
            'quizzes': [],
          },
      ],
    },
    'GET /teacher/materials/m1/images': (_) => {'images': []},
    'GET /teacher/materials/m1/image-description': (_) => {
      'running': false,
      'total': 0,
      'done': 0,
      'failed': [],
      'error': null,
      'pending': 0,
    },
    'DELETE /teacher/materials/m1': (_) {
      deleted = true;
      return {'message': 'Materi dihapus', 'material_id': 'm1'};
    },
  });
}

Future<void> _openEditor(WidgetTester tester) async {
  await tester.pumpWidget(testApp(SubjectDetailScreen(subject: _subject)));
  await tester.pumpAndSettle();
  await tapAndPump(tester, find.text('Kelola materi'));
  await tester.pumpAndSettle();
  expect(find.byType(MaterialEditorScreen), findsOneWidget);
}

void _expectFocusedCancel(WidgetTester tester) {
  expect(
    tester.getSemantics(find.widgetWithText(TextButton, 'Batal')),
    matchesSemantics(
      label: 'Batal',
      isButton: true,
      isFocusable: true,
      isFocused: true,
      hasEnabledState: true,
      isEnabled: true,
      hasTapAction: true,
      hasFocusAction: true,
    ),
  );
}

void main() {
  testWidgets('dua langkah, fokus di Batal, lalu pesan liveRegion', (
    tester,
  ) async {
    tallScreen(tester);
    final handle = tester.ensureSemantics();
    final server = _server()..install();
    await _openEditor(tester);

    await tapAndPump(tester, find.text('Hapus materi draf'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Hapus materi Peta?'), findsWidgets);
    _expectFocusedCancel(tester);
    await tapAndPump(tester, find.text('Lanjutkan'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Yakin hapus Peta?'), findsWidgets);
    _expectFocusedCancel(tester);
    expect(server.requests.where((r) => r.method == 'DELETE'), isEmpty);
    await tapAndPump(tester, find.text('Ya, hapus materi'));
    await tester.pumpAndSettle();

    expect(server.requests.where((r) => r.method == 'DELETE'), hasLength(1));
    expect(find.byType(MaterialEditorScreen), findsNothing);
    expectLive(tester, 'Materi Peta dihapus');
    expect(find.text('Kelola materi'), findsNothing);
    handle.dispose();
  });

  testWidgets('Batal di langkah mana pun tidak menghapus', (tester) async {
    tallScreen(tester);
    final server = _server()..install();
    await _openEditor(tester);

    await tapAndPump(tester, find.text('Hapus materi draf'));
    await tester.pumpAndSettle();
    await tapAndPump(tester, find.text('Batal'));
    await tester.pumpAndSettle();

    await tapAndPump(tester, find.text('Hapus materi draf'));
    await tester.pumpAndSettle();
    await tapAndPump(tester, find.text('Lanjutkan'));
    await tester.pumpAndSettle();
    await tapAndPump(tester, find.text('Batal'));
    await tester.pumpAndSettle();

    expect(server.requests.where((r) => r.method == 'DELETE'), isEmpty);
    expect(find.byType(MaterialEditorScreen), findsOneWidget);
  });

  testWidgets('materi terbit tidak punya tombol hapus', (tester) async {
    tallScreen(tester);
    _server(published: true).install();
    await _openEditor(tester);
    expect(find.text('Hapus materi draf'), findsNothing);
  });
}
