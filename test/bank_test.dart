// Bank materi bersama: cari, baca, salin ke kelas, bagikan, dan tarik.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/student/section_reader_screen.dart';
import 'package:aprevo/screens/teacher/bank_entry_screen.dart';
import 'package:aprevo/screens/teacher/bank_screen.dart';
import 'package:aprevo/screens/teacher/material_editor_screen.dart';
import 'package:aprevo/screens/teacher/share_to_bank_screen.dart';
import 'package:aprevo/screens/teacher/subject_detail_screen.dart';

import 'fake_server.dart';

final _subject = Subject(id: 's1', name: '7B Matematika', accessCode: 'KXPRTA');

Map<String, dynamic> _entry({bool mine = false, int used = 3}) => {
  'id': 'b1',
  'title': 'Persamaan Linear',
  'description': 'Untuk pemula',
  'mapel': 'matematika',
  'mapel_nama': 'Matematika',
  'kelas': 7,
  'cp_kode': 'MAT.D.ALJ',
  'elemen': 'Aljabar',
  'owner_name': 'Bu Rina',
  'is_mine': mine,
  'use_count': used,
  'page_count': 2,
  'ai_generated': true,
};

const _subjects = {
  'subjects': [
    {
      'mapel': 'matematika',
      'nama': 'Matematika',
      'fase': [
        {
          'fase': 'D',
          'kelas': [7, 8, 9],
        },
      ],
      'kelas': [7, 8, 9],
    },
  ],
};

const _cps = {
  'sumber': {'nomor': '046/H/KR/2025'},
  'cp': [
    {
      'kode': 'MAT.D.BIL',
      'mapel': 'matematika',
      'mapel_nama': 'Matematika',
      'fase': 'D',
      'kelas': [7, 8, 9],
      'elemen': 'Bilangan',
      'deskripsi': 'Bilangan bulat.',
    },
    {
      'kode': 'MAT.D.ALJ',
      'mapel': 'matematika',
      'mapel_nama': 'Matematika',
      'fase': 'D',
      'kelas': [7, 8, 9],
      'elemen': 'Aljabar',
      'deskripsi': 'Persamaan linear.',
    },
  ],
};

FakeServer _server({bool mine = false}) {
  var withdrawn = false;
  return FakeServer({
    'GET /curriculum/subjects': (_) => _subjects,
    'GET /curriculum/cp': (_) => _cps,
    'GET /curriculum/cp/MAT.D.ALJ': (_) => {
      'cp': (_cps['cp']! as List)[1],
      'sumber': {'nomor': '046/H/KR/2025'},
    },
    'GET /teacher/bank': (r) {
      final q = r.url.queryParameters['q'];
      final none = withdrawn || (q != null && q.contains('fotosintesis'));
      return {
        'total': none ? 0 : 1,
        'entries': none ? [] : [_entry(mine: mine)],
      };
    },
    'GET /teacher/bank/b1': (_) => {
      'entry': _entry(mine: mine),
      'sections': [
        {
          'id': 'p1',
          'position': 1,
          'title': 'Pengertian',
          'content': 'Timbangan seimbang seperti x + 3 = 7.',
        },
        {
          'id': 'p2',
          'position': 2,
          'title': 'Ringkasan',
          'content': '- Persamaan punya tanda =',
        },
      ],
      'images': [],
    },
    'POST /teacher/bank/b1/copy': (_) => {
      'material': {
        'id': 'm9',
        'title': 'Persamaan Linear',
        'is_published': false,
        'ai_generated': true,
        'curriculum_cp_kode': 'MAT.D.ALJ',
        'section_count': 2,
        'conversion': {'status': 'ready'},
      },
      'entry_id': 'b1',
    },
    'DELETE /teacher/bank/b1': (_) {
      withdrawn = true;
      return {'message': 'Materi ditarik dari bank', 'entry_id': 'b1'};
    },
    'POST /teacher/bank': (_) => {'entry': _entry(mine: true, used: 0)},
    'GET /teacher/subjects/s1/materials': (_) => {
      'materials': [
        {
          'id': 'm1',
          'title': 'Persamaan Linear',
          'is_published': true,
          'ai_generated': true,
          'curriculum_cp_kode': 'MAT.D.ALJ',
          'quizzes': [],
        },
        {
          'id': 'm9',
          'title': 'Persamaan Linear',
          'is_published': false,
          'quizzes': [],
        },
      ],
    },
    'GET /teacher/materials/m1/images': (_) => {'images': []},
    'GET /teacher/materials/m9/images': (_) => {'images': []},
  });
}

Future<void> _openBank(WidgetTester tester) async {
  tallScreen(tester);
  await tester.pumpWidget(testApp(BankScreen(subject: _subject)));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tapAndPump(tester, finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('hasil berlabel utuh dan jumlahnya diumumkan saat menyaring', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final log = watchScreenReader(tester);
    final server = _server()..install();
    await _openBank(tester);

    expect(find.text('1 materi ditemukan.'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Persamaan Linear. Matematika kelas 7, Aljabar. Oleh Bu Rina. '
        'Dipakai 3 kali. 2 halaman.',
      ),
      findsOneWidget,
    );
    // Halaman pertama tidak mengumumkan apa-apa selain pesan memuat.
    expect(log.said.where((m) => m.contains('ditemukan')), isEmpty);

    await _tap(tester, find.text('Mata pelajaran: semua'));
    await _tap(tester, find.text('Matematika'));
    expect(
      server.requests.any(
        (r) =>
            r.url.path == '/teacher/bank' &&
            r.url.queryParameters['mapel'] == 'matematika',
      ),
      isTrue,
    );
    expect(log.said, contains('1 materi ditemukan.'));
    expect(find.text('Mata pelajaran: Matematika'), findsOneWidget);

    // Elemen dari CP mata pelajaran yang dipilih.
    await _tap(tester, find.text('Elemen: semua'));
    await _tap(tester, find.text('Aljabar'));
    final last = server.requests.lastWhere(
      (r) => r.url.path == '/teacher/bank',
    );
    expect(last.url.queryParameters, {
      'mapel': 'matematika',
      'elemen': 'Aljabar',
    });

    await tester.enterText(
      find.widgetWithText(TextField, 'Kata kunci'),
      'fotosintesis',
    );
    await _tap(tester, find.text('Cari'));
    expect(log.said.last, 'Tidak ada materi yang cocok.');
    expect(find.text('Tidak ada materi yang cocok.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('baca isi lalu salin ke kelas sendiri', (tester) async {
    final handle = tester.ensureSemantics();
    final server = _server()..install();
    await _openBank(tester);
    await _tap(tester, find.text('Persamaan Linear'));
    expect(find.byType(BankEntryScreen), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Dibuat AI berdasarkan CP MAT.D.ALJ, periksa kembali sebelum terbit.',
      ),
      findsOneWidget,
    );
    // Bukan milik sendiri: tidak ada tombol pembuat.
    expect(find.text('Tarik dari bank'), findsNothing);
    expect(find.text('Ubah info'), findsNothing);

    await _tap(tester, find.text('Baca isi'));
    expect(find.textContaining('Pengertian'), findsWidgets);
    Navigator.of(tester.element(find.byType(SectionReaderScreen))).pop();
    await tester.pumpAndSettle();

    await _tap(tester, find.text('Salin ke kelas 7B Matematika'));
    expect(server.bodyOf('POST /teacher/bank/b1/copy'), {'subject_id': 's1'});
    expectLive(
      tester,
      'Persamaan Linear disalin ke kelas 7B Matematika sebagai draf. Salinan '
      'ini bisa kamu ubah tanpa mengubah aslinya.',
    );
    await _tap(tester, find.text('Buka materi salinan'));
    expect(find.byType(MaterialEditorScreen), findsOneWidget);
    handle.dispose();
  });

  testWidgets('pembuat menarik materi: dialog fokus di Batal, lalu diumumkan', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final log = watchScreenReader(tester);
    final server = _server(mine: true)..install();
    await _openBank(tester);
    expect(find.textContaining('Oleh kamu'), findsOneWidget);
    await _tap(tester, find.text('Persamaan Linear'));
    expect(find.text('Ubah info'), findsOneWidget);
    expect(find.text('Perbarui isi dari materi asli'), findsOneWidget);

    await _tap(tester, find.text('Tarik dari bank'));
    expect(find.bySemanticsLabel('Tarik dari bank?'), findsWidgets);
    final cancel = tester.getSemantics(
      find.widgetWithText(TextButton, 'Batal'),
    );
    expect(cancel, containsSemantics(isFocused: true));
    await _tap(tester, find.widgetWithText(TextButton, 'Batal'));
    expect(server.requests.any((r) => r.method == 'DELETE'), isFalse);

    await _tap(tester, find.text('Tarik dari bank'));
    await _tap(tester, find.widgetWithText(TextButton, 'Tarik dari bank'));
    expect(server.requests.any((r) => r.method == 'DELETE'), isTrue);
    expect(find.byType(BankScreen), findsOneWidget);
    expect(log.said, contains('Materi Persamaan Linear ditarik dari bank.'));
    expect(find.text('Tidak ada materi yang cocok.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('materi terbit dibagikan dari editor, CP terisi dari kurikulum', (
    tester,
  ) async {
    final log = watchScreenReader(tester);
    final server = _server()..install();
    tallScreen(tester);
    await tester.pumpWidget(
      testApp(
        MaterialEditorScreen(
          subject: _subject,
          material: LessonMaterial(id: 'm1', title: 'Persamaan Linear'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Bagikan ke bank materi'));
    expect(find.byType(ShareToBankScreen), findsOneWidget);

    // Materi dari CP MAT.D.ALJ: mata pelajaran, kelas, dan elemen terisi.
    expect(find.text('Elemen Capaian Pembelajaran'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Deskripsi singkat (boleh dikosongkan)'),
      'Untuk pemula',
    );
    await _tap(tester, find.text('Bagikan ke bank materi').last);
    expect(server.bodyOf('POST /teacher/bank'), {
      'material_id': 'm1',
      'cp_kode': 'MAT.D.ALJ',
      'kelas': 7,
      'title': 'Persamaan Linear',
      'description': 'Untuk pemula',
    });
    expect(find.byType(MaterialEditorScreen), findsOneWidget);
    expect(
      log.said.last,
      'Persamaan Linear masuk bank materi. Guru lain sekarang bisa '
      'menyalinnya.',
    );
  });

  testWidgets('draf tidak bisa dibagikan', (tester) async {
    _server()..install();
    tallScreen(tester);
    await tester.pumpWidget(
      testApp(
        MaterialEditorScreen(
          subject: _subject,
          material: LessonMaterial(id: 'm9', title: 'Persamaan Linear'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bagikan ke bank materi'), findsNothing);
  });

  testWidgets('tombol Bank materi di halaman kelas', (tester) async {
    tallScreen(tester);
    _server().install();
    await tester.pumpWidget(testApp(SubjectDetailScreen(subject: _subject)));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Bank materi'));
    expect(find.byType(BankScreen), findsOneWidget);
  });
}
