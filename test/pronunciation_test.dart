// Kamus pelafalan singkatan untuk TalkBack: unit, label, dan layar
// Pengaturan kelas guru.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/teacher/pronunciation_screen.dart';
import 'package:aprevo/services/announce.dart';
import 'package:aprevo/services/pronunciation.dart';
import 'package:aprevo/widgets/common.dart';

import 'fake_server.dart';

void main() {
  tearDown(Pronunciations.clear);

  group('pronounce', () {
    test('singkatan bawaan dibaca dalam bahasa Indonesia', () {
      expect(pronounce('IPA'), 'ipa');
      expect(pronounce('IPS'), 'i pe es');
      expect(pronounce('TIK'), 'te i ka');
      expect(pronounce('Kelas IPS 7A'), 'Kelas i pe es 7A');
      expect(pronounce('PPKn dan PJOK'), 'pe pe ka en dan pe jok');
      expect(pronounce('Ringkasan (PDF).'), 'Ringkasan (pe de ef).');
      expect(pronounce('TIK-B'), 'te i ka-B');
      expect(pronounce('Insight AI kelas'), 'Insight a i kelas');
    });

    test('kata biasa dan huruf kecil tidak berubah', () {
      for (final word in [
        'Tika',
        'ipa',
        'Ipa',
        'ips',
        'tik',
        'TIKA',
        'IPAB',
        'Tika suka IPA',
        'saya',
        'Ai',
        'mai',
      ]) {
        final expected = word == 'Tika suka IPA' ? 'Tika suka ipa' : word;
        expect(pronounce(word), expected, reason: word);
      }
    });

    test('singkatan terpanjang dicocokkan dulu', () {
      expect(pronounce('IPAS'), 'ipas');
      expect(pronounce('PKn PPKn'), 'pe ka en pe pe ka en');
    });

    test('bersama mathSpeech: simbol lalu singkatan', () {
      expect(readAloud('IPA: 2 + 3 = 5'), startsWith('ipa: 2 tambah 3'));
      expect(readAloudLabel('Tumbuhan'), isNull);
      expect(readAloudLabel('Bab IPA'), 'Bab ipa');
    });

    test('pelafalan kelas menambah dan mengubah bawaan', () {
      Pronunciations.setClass('s1', const [
        Pronunciation('TIK', 'tik'),
        Pronunciation('BK', 'be ka'),
        // Tidak sah: diabaikan.
        Pronunciation('Tika', 'ti ka'),
      ]);
      expect(pronounce('TIK dan BK'), 'tik dan be ka');
      expect(pronounce('Tika'), 'Tika');
      Pronunciations.setClass('s1', const []);
      expect(pronounce('TIK dan BK'), 'te i ka dan BK');
    });

    test('aturan singkatan dan cara baca', () {
      for (final ok in ['TIK', 'PPKn', 'BK', 'SMP3']) {
        expect(isValidTerm(ok), isTrue, reason: ok);
      }
      for (final bad in ['Tika', 'ipa', 'A', 'Tk', 'TIK B', '1TIK', '']) {
        expect(isValidTerm(bad), isFalse, reason: bad);
      }
      expect(isValidReading(' te i ka '), isTrue);
      expect(isValidReading('te<i>'), isFalse);
      expect(isValidReading('  '), isFalse);
    });
  });

  testWidgets('label TalkBack memakai pelafalan, teks layar tetap', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      testApp(
        Scaffold(
          appBar: aprevoAppBar('Kelas IPS 7A'),
          body: ListView(
            children: [
              ListRow(icon: Icons.folder, title: 'TIK B', onTap: () {}),
              PrimaryButton(label: 'Insight AI kelas', onPressed: () {}),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Kelas IPS 7A'), findsOneWidget);
    expect(find.bySemanticsLabel('Kelas i pe es 7A'), findsOneWidget);
    expect(find.text('TIK B'), findsOneWidget);
    expect(find.bySemanticsLabel('te i ka B'), findsOneWidget);
    expect(find.bySemanticsLabel('Insight a i kelas'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('pengumuman memakai pelafalan, kecuali contoh mentah', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(const SizedBox()));
    final reader = watchScreenReader(tester);
    announce('Materi IPA dibuka.');
    announce('Dibaca: IPA', raw: true);
    expect(reader.said, ['Materi ipa dibuka.', 'Dibaca: IPA']);
  });

  group('Pengaturan kelas', () {
    final subject = Subject(id: 's1', name: 'TIK B');

    FakeServer server(List<Map<String, String>> rows) => FakeServer({
      'GET /teacher/subjects/s1/pronunciations': (_) => {
        'pronunciations': rows,
      },
      'PUT /teacher/subjects/s1/pronunciations': (request) {
        final body = jsonBody(request);
        rows
          ..removeWhere((r) => r['term'] == body['term'])
          ..add({'term': body['term'], 'reading': body['reading']});
        return {'pronunciation': body};
      },
      'DELETE /teacher/subjects/s1/pronunciations/BK': (_) {
        rows.removeWhere((r) => r['term'] == 'BK');
        return {'message': 'Pelafalan dihapus'};
      },
    })..install();

    Future<void> open(WidgetTester tester) async {
      tallScreen(tester);
      await tester.pumpWidget(testApp(PronunciationScreen(subject: subject)));
      await tester.pumpAndSettle();
    }

    Future<void> fill(WidgetTester tester, String term, String reading) async {
      await tester.enterText(find.widgetWithText(TextField, 'Singkatan'), term);
      await tester.enterText(
        find.widgetWithText(TextField, 'Cara baca'),
        reading,
      );
      await tester.pump();
    }

    testWidgets('Dengar contoh mengumumkan cara baca', (tester) async {
      server([]);
      final handle = tester.ensureSemantics();
      await open(tester);
      final reader = watchScreenReader(tester);
      await fill(tester, 'TIK', 'tik');
      await tapAndPump(tester, find.text('Dengar contoh'));
      expect(reader.said, ['Singkatan T I K dibaca: tik']);
      handle.dispose();
    });

    testWidgets('simpan: dikirim, diumumkan, dan langsung dipakai label', (
      tester,
    ) async {
      final s = server([]);
      final handle = tester.ensureSemantics();
      await open(tester);
      expect(
        find.text('Belum ada pelafalan khusus kelas ini.'),
        findsOneWidget,
      );

      await fill(tester, 'BK', 'be ka');
      await tapAndPump(tester, find.text('Simpan pelafalan'));
      await tester.pumpAndSettle();
      expect(s.bodyOf('PUT /teacher/subjects/s1/pronunciations'), {
        'term': 'BK',
        'reading': 'be ka',
      });
      expectLive(tester, 'Pelafalan B K disimpan: dibaca be ka.');
      expect(
        find.bySemanticsLabel('Singkatan B K, dibaca be ka'),
        findsOneWidget,
      );
      expect(pronounce('Guru BK'), 'Guru be ka');
      handle.dispose();
    });

    testWidgets('singkatan tidak sah ditolak sebelum dikirim', (tester) async {
      final s = server([]);
      final handle = tester.ensureSemantics();
      await open(tester);
      await fill(tester, 'Tika', 'ti ka');
      await tapAndPump(tester, find.text('Simpan pelafalan'));
      expect(
        find.textContaining('paling sedikit dua huruf besar'),
        findsOneWidget,
      );
      expect(s.requests.where((r) => r.method == 'PUT'), isEmpty);
      handle.dispose();
    });

    testWidgets('hapus pelafalan kelas, ubah bawaan dari daftar', (
      tester,
    ) async {
      server([
        {'term': 'BK', 'reading': 'be ka'},
      ]);
      final handle = tester.ensureSemantics();
      await open(tester);
      final reader = watchScreenReader(tester);

      await tapAndPump(tester, find.bySemanticsLabel('Hapus B K'));
      await tester.pumpAndSettle();
      expectLive(tester, 'Pelafalan B K dihapus.');
      expect(
        find.bySemanticsLabel('Singkatan B K, dibaca be ka'),
        findsNothing,
      );

      // Daftar bawaan tertutup dulu; dibuka lalu Ubah mengisi formulir.
      await tapAndPump(tester, find.textContaining('Daftar bawaan'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Singkatan I P S, dibaca i pe es'),
        findsOneWidget,
      );
      await tapAndPump(tester, find.bySemanticsLabel('Ubah I P S'));
      expect(reader.said.last, startsWith('Mengubah I P S.'));
      await tester.scrollUntilVisible(
        find.widgetWithText(TextField, 'Cara baca'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Cara baca'))
            .controller!
            .text,
        'i pe es',
      );
      handle.dispose();
    });
  });
}
