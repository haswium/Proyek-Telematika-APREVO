// Tautan buku teks resmi di SIBI: dibuka di browser, server tidak
// mengunduh bukunya.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/models/curriculum.dart';
import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/teacher/curriculum_material_screen.dart';
import 'package:aprevo/screens/teacher/new_material_screen.dart';
import 'package:aprevo/services/open_url.dart';
import 'package:aprevo/widgets/official_books.dart';

import 'fake_server.dart';

final _subject = Subject(id: 's1', name: '7A Matematika', accessCode: 'KXPRTA');

const _search =
    'https://buku.kemendikdasmen.go.id/pencarian?q=Matematika+Kelas+VII&jenis=kurmer';

FakeServer _server() => FakeServer({
  'GET /curriculum/subjects': (_) => {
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
  },
  'GET /curriculum/cp': (_) => {'cp': []},
  'GET /curriculum/books': (r) => {
    'mapel': 'matematika',
    'kelas': int.parse(r.url.queryParameters['kelas']!),
    'tautan': [
      {'judul': 'Buku teks Matematika kelas 7 di SIBI', 'url': _search},
      {
        'judul': 'Semua Buku Teks Kurikulum Merdeka di SIBI',
        'url': kSibiCatalogUrl,
      },
    ],
  },
});

/// Mengganti pembuka browser selama satu tes.
List<Uri> _fakeBrowser({bool works = true}) {
  final opened = <Uri>[];
  final previous = openExternalUrl;
  openExternalUrl = (url) async {
    opened.add(url);
    return works;
  };
  addTearDown(() => openExternalUrl = previous);
  return opened;
}

void main() {
  testWidgets(
    'kartu buku resmi muncul setelah memilih kelas dan membuka browser',
    (tester) async {
      final handle = tester.ensureSemantics();
      final log = watchScreenReader(tester);
      final opened = _fakeBrowser();
      tallScreen(tester);
      final server = _server()..install();
      await tester.pumpWidget(
        testApp(CurriculumMaterialScreen(subject: _subject)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Buku teks resmi Matematika kelas 7'), findsNothing);

      await tapAndPump(tester, find.text('Matematika'));
      await tester.pumpAndSettle();
      await tapAndPump(tester, find.text('Kelas 7'));
      await tester.pumpAndSettle();

      final books = server.requests.lastWhere(
        (r) => r.url.path == '/curriculum/books',
      );
      expect(books.url.queryParameters, {'mapel': 'matematika', 'kelas': '7'});
      expect(find.text('Buku teks resmi Matematika kelas 7'), findsOneWidget);
      expect(
        find.text(
          '3. Unggah PDF itu di APREVO lewat tombol Unggah materi di halaman '
          'kelas.',
        ),
        findsOneWidget,
      );
      final link = find.bySemanticsLabel(
        'Buku teks Matematika kelas 7 di SIBI. Membuka browser',
      );
      expect(tester.getSemantics(link), containsSemantics(isLink: true));

      await tapAndPump(
        tester,
        find.text('Buku teks Matematika kelas 7 di SIBI'),
      );
      await tester.pumpAndSettle();
      expect(opened, [Uri.parse(_search)]);
      expect(
        log.said.last,
        'Membuka Buku teks Matematika kelas 7 di SIBI di browser.',
      );
      handle.dispose();
    },
  );

  testWidgets('browser gagal dibuka: alamatnya dibacakan', (tester) async {
    final log = watchScreenReader(tester);
    _fakeBrowser(works: false);
    await openBookLink(
      const BookLink(title: 'Katalog SIBI', url: kSibiCatalogUrl),
    );
    expect(
      log.said.last,
      'Browser tidak bisa dibuka. Buka $kSibiCatalogUrl secara manual.',
    );
  });

  testWidgets('layar unggah materi menautkan katalog SIBI', (tester) async {
    final opened = _fakeBrowser();
    tallScreen(tester);
    await tester.pumpWidget(testApp(NewMaterialScreen(subject: _subject)));
    await tester.pumpAndSettle();
    expect(find.text('Pakai buku teks resmi'), findsOneWidget);
    await tapAndPump(tester, find.text('Buku Teks Kurikulum Merdeka di SIBI'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse(kSibiCatalogUrl)]);
  });

  test('alamat katalog sama dengan data backend', () {
    final data = jsonDecode(
      File('backend/curriculum/buku.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(kSibiCatalogUrl, data['katalog']);
  });
}
