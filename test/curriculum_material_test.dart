// Materi dari kurikulum: guru memilih mata pelajaran, kelas, elemen CP, dan
// panjang materi, lalu AI (di server tiruan) menyusun draf.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/teacher/curriculum_material_screen.dart';
import 'package:aprevo/screens/teacher/material_editor_screen.dart';
import 'package:aprevo/screens/teacher/subject_detail_screen.dart';

import 'fake_server.dart';

final _subject = Subject(id: 's1', name: '7A Matematika', accessCode: 'KXPRTA');

const _cpAljabar = {
  'kode': 'MAT.D.ALJ',
  'mapel': 'matematika',
  'mapel_nama': 'Matematika',
  'fase': 'D',
  'kelas': [7, 8, 9],
  'elemen': 'Aljabar',
  'deskripsi':
      'Menyelesaikan persamaan linear satu variabel, misalnya x + 3 = 7.',
  'halaman_pdf': [116, 117],
};

const _cpBilangan = {
  'kode': 'MAT.D.BIL',
  'mapel': 'matematika',
  'mapel_nama': 'Matematika',
  'fase': 'D',
  'kelas': [7, 8, 9],
  'elemen': 'Bilangan',
  'deskripsi': 'Membaca, menulis, dan membandingkan bilangan bulat.',
  'halaman_pdf': [116, 116],
};

Map<String, dynamic> _material({String status = 'processing'}) => {
  'id': 'm9',
  'title': status == 'ready'
      ? 'Persamaan Linear'
      : 'Matematika Fase D: Aljabar',
  'is_published': false,
  'ai_generated': true,
  'curriculum_cp_kode': 'MAT.D.ALJ',
  'quizzes': [],
};

FakeServer _server({String finalStatus = 'ready'}) {
  var polls = 0;
  return FakeServer({
    'GET /curriculum/subjects': (_) => {
      'subjects': [
        {
          'mapel': 'ipas',
          'nama': 'IPAS',
          'fase': [
            {
              'fase': 'B',
              'kelas': [3, 4],
            },
            {
              'fase': 'C',
              'kelas': [5, 6],
            },
          ],
          'kelas': [3, 4, 5, 6],
        },
        {
          'mapel': 'matematika',
          'nama': 'Matematika',
          'fase': [
            {
              'fase': 'D',
              'kelas': [7, 8, 9],
            },
            {
              'fase': 'E',
              'kelas': [10, 11],
            },
            {
              'fase': 'F',
              'kelas': [11, 12],
            },
          ],
          'kelas': [7, 8, 9, 10, 11, 12],
        },
      ],
    },
    'GET /curriculum/cp': (r) => {
      'mapel': r.url.queryParameters['mapel'],
      'nama': 'Matematika',
      'sumber': {'nomor': '046/H/KR/2025'},
      'cp': r.url.queryParameters['kelas'] == '7'
          ? [_cpBilangan, _cpAljabar]
          : [],
    },
    'POST /teacher/materials/curriculum': (_) => {
      'material': _material(),
      'conversion': {
        'material_id': 'm9',
        'status': 'processing',
        'step': 'Menunggu giliran diproses.',
      },
    },
    'GET /teacher/materials/m9/conversion': (_) {
      polls++;
      if (polls < 2) {
        return {
          'material_id': 'm9',
          'status': 'processing',
          'step': 'Menyusun materi dengan AI dari Capaian Pembelajaran.',
        };
      }
      return finalStatus == 'ready'
          ? {
              'material_id': 'm9',
              'status': 'ready',
              'step': 'Selesai: 4 halaman.',
              'section_count': 4,
            }
          : {
              'material_id': 'm9',
              'status': 'failed',
              'error':
                  'Halaman terakhir dari AI bukan ringkasan. Coba buat lagi.',
            };
    },
    'DELETE /teacher/materials/m9': (_) => {'message': 'Materi dihapus'},
    'GET /teacher/subjects/s1/materials': (_) => {
      'materials': [
        {..._material(status: 'ready'), 'section_count': 4},
      ],
    },
    'GET /teacher/materials/m9/images': (_) => {'images': []},
  });
}

Future<void> _pumpScreen(WidgetTester tester) async {
  tallScreen(tester);
  await tester.pumpWidget(
    testApp(
      CurriculumMaterialScreen(subject: _subject, pollInterval: Duration.zero),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String text) async {
  await tapAndPump(tester, find.text(text));
  await tester.pumpAndSettle();
}

Future<void> _pickAljabar(WidgetTester tester) async {
  await _choose(tester, 'Matematika');
  await _choose(tester, 'Kelas 7');
  await _choose(tester, 'Aljabar');
}

void main() {
  testWidgets('pilihan bertahap berlabel, terpilih dibacakan, dan diumumkan', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final log = watchScreenReader(tester);
    _server().install();
    await _pumpScreen(tester);

    expect(find.text('2. Kelas'), findsNothing);
    final math = find.bySemanticsLabel('Matematika. Kelas 7 sampai 12');
    expect(
      tester.getSemantics(math),
      containsSemantics(
        isInMutuallyExclusiveGroup: true,
        hasCheckedState: true,
        isChecked: false,
        hasTapAction: true,
      ),
    );

    await _choose(tester, 'Matematika');
    expect(
      tester.getSemantics(math),
      containsSemantics(hasCheckedState: true, isChecked: true),
    );
    expect(log.said.last, 'Matematika dipilih. Berikutnya pilih kelas.');
    // Kelas 11 punya CP Fase E dan F.
    expect(find.bySemanticsLabel('Kelas 11. Fase E dan F'), findsOneWidget);

    await _choose(tester, 'Kelas 7');
    expect(
      log.said.last,
      '2 elemen Capaian Pembelajaran Matematika kelas 7. Pilih satu.',
    );
    expect(
      find.bySemanticsLabel('Aljabar. Fase D, kode MAT D ALJ'),
      findsOneWidget,
    );

    await _choose(tester, 'Aljabar');
    expect(find.text('Capaian Pembelajaran Aljabar, Fase D'), findsOneWidget);
    // Simbol matematika di deskripsi CP dibacakan sebagai kata.
    expect(
      find.bySemanticsLabel(RegExp('x tambah 3 sama dengan 7')),
      findsOneWidget,
    );
    expect(
      find.text('Sumber: Keputusan Kepala BSKAP Nomor 046/H/KR/2025.'),
      findsOneWidget,
    );
    expect(find.text('4. Panjang materi'), findsOneWidget);

    await _choose(tester, 'Lengkap');
    expect(log.said.last, 'Lengkap, 7 sampai 10 halaman, dipilih.');
    handle.dispose();
  });

  testWidgets('kelas tanpa CP diumumkan', (tester) async {
    final log = watchScreenReader(tester);
    _server().install();
    await _pumpScreen(tester);
    await _choose(tester, 'Matematika');
    await _choose(tester, 'Kelas 8');
    expect(
      log.said.last,
      'Belum ada Capaian Pembelajaran Matematika untuk kelas 8.',
    );
  });

  testWidgets('membuat materi: dipantau sampai siap lalu membuka editor', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final server = _server()..install();
    await _pumpScreen(tester);
    await _pickAljabar(tester);
    await _choose(tester, 'Singkat');
    await tester.enterText(
      find.widgetWithText(TextField, 'Topik (boleh dikosongkan)'),
      '  persamaan linear ',
    );

    await tapAndPump(tester, find.text('Buat materi dengan AI'));
    await tester.pumpAndSettle();

    expect(server.bodyOf('POST /teacher/materials/curriculum'), {
      'subject_id': 's1',
      'cp_kode': 'MAT.D.ALJ',
      'panjang': 'singkat',
      'topik': 'persamaan linear',
    });
    expectLive(
      tester,
      'Selesai: 4 halaman. Materi draf Persamaan Linear dibuat AI berdasarkan '
      'CP MAT.D.ALJ. Periksa kembali isinya sebelum terbit.',
    );

    await _choose(tester, 'Lanjut periksa materi, jadwal, dan soal');
    expect(find.byType(MaterialEditorScreen), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Dibuat AI berdasarkan CP MAT.D.ALJ, periksa kembali sebelum terbit.',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('AI gagal: materi dihapus dan pesannya dibacakan', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final server = _server(finalStatus: 'failed')..install();
    await _pumpScreen(tester);
    await _pickAljabar(tester);
    await tapAndPump(tester, find.text('Buat materi dengan AI'));
    await tester.pumpAndSettle();

    expect(
      server.requests.any(
        (r) => r.method == 'DELETE' && r.url.path == '/teacher/materials/m9',
      ),
      isTrue,
    );
    expectLive(
      tester,
      'Materi gagal dibuat. Halaman terakhir dari AI bukan ringkasan. Coba '
      'buat lagi.',
    );
    // Bisa langsung dicoba lagi.
    expect(find.text('Buat materi dengan AI'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('tombol di halaman kelas membuka layar kurikulum', (
    tester,
  ) async {
    tallScreen(tester);
    _server().install();
    await tester.pumpWidget(testApp(SubjectDetailScreen(subject: _subject)));
    await tester.pumpAndSettle();
    await _choose(tester, 'Buat materi dari kurikulum');
    expect(find.byType(CurriculumMaterialScreen), findsOneWidget);
    expect(find.text('1. Mata pelajaran'), findsOneWidget);
  });

  test('peringatan AI hanya untuk materi buatan AI', () {
    expect(LessonMaterial(id: 'a', title: 'A').aiNotice, isNull);
    expect(
      LessonMaterial.fromJson({
        'id': 'b',
        'title': 'B',
        'ai_generated': true,
        'curriculum_cp_kode': 'IPA.D.PMH',
      }).aiNotice,
      'Dibuat AI berdasarkan CP IPA.D.PMH, periksa kembali sebelum terbit.',
    );
  });
}
