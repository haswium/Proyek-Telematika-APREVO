// Tab Tanya AI siswa: urutan menu bawah, pemilih materi (dikelompokkan per
// kelas, cari, jumlah diumumkan), materi terakhir dibaca, riwayat per materi,
// Odi menyapa dan berpikir, label gelembung "Kamu"/"Odi", jawaban di
// liveRegion lalu fokus pindah, pertanyaan suara, dan tombol dari daftar
// halaman.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:http_parser/http_parser.dart' show MediaType;

import 'package:aprevo/data/app_store.dart';
import 'package:aprevo/data/chat_tab.dart';
import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/student/chat_tab_screen.dart';
import 'package:aprevo/screens/student/section_reader_screen.dart';
import 'package:aprevo/screens/student/student_shell.dart';
import 'package:aprevo/services/settings.dart';
import 'package:aprevo/services/voice_recorder.dart';
import 'package:aprevo/theme/app_theme.dart';
import 'package:aprevo/widgets/mascot.dart';

import 'fake_server.dart';

const _email = 'sari@contoh.id';

class _FakeRecorder implements VoiceRecorder {
  _FakeRecorder({this.allowed = true});

  final bool allowed;
  bool recording = false;
  bool disposed = false;

  @override
  Future<bool> start() async {
    recording = allowed;
    return allowed;
  }

  @override
  Future<VoiceClip?> stop() async {
    recording = false;
    return VoiceClip(
      bytes: Uint8List.fromList([1, 2, 3]),
      fileName: 'pertanyaan.wav',
      contentType: MediaType('audio', 'wav'),
    );
  }

  @override
  Future<void> dispose() async => disposed = true;
}

Map<String, dynamic> _material(String id, String title, {bool on = true}) => {
  'id': id,
  'title': title,
  'is_published': on,
  'quizzes': const [],
};

Map<String, dynamic> _reply(String question, String answer) => {
  'question': question,
  'answer': answer,
  'blocked': false,
  'remaining_today': 29,
  'daily_limit': 30,
};

/// Dua kelas: TIK B (Pesan Rahasia, Algoritma) dan IPA (Tumbuhan, plus satu
/// draf yang tidak boleh muncul).
FakeServer _server({
  Map<String, List<Map<String, dynamic>>> history = const {},
  Map<String, Object Function(dynamic request)> extra = const {},
  Duration? delay,
}) => FakeServer({
  'GET /student/subjects': (_) => {
    'subjects': [
      {'id': 's1', 'name': 'TIK B'},
      {'id': 's2', 'name': 'IPA'},
    ],
  },
  'GET /student/subjects/s1/materials': (_) => {
    'subject': {'id': 's1', 'name': 'TIK B'},
    'materials': [
      _material('m1', 'Pesan Rahasia'),
      _material('m2', 'Algoritma'),
    ],
  },
  'GET /student/subjects/s2/materials': (_) => {
    'subject': {'id': 's2', 'name': 'IPA'},
    'materials': [
      _material('m3', 'Tumbuhan'),
      _material('m4', 'Draf rahasia', on: false),
    ],
  },
  for (final id in ['m1', 'm2', 'm3'])
    'GET /student/materials/$id/chat': (_) => {
      'messages': history[id] ?? const [],
      'remaining_today': 30,
      'daily_limit': 30,
    },
  'POST /student/materials/m1/chat-text': (r) => _reply(
    jsonBody(r)['question_text'] as String,
    'Pesan rahasia memakai sandi. Kuncinya 1/2 huruf.',
  ),
  'POST /student/materials/m1/chat-voice': (_) =>
      _reply('Sandi itu apa?', 'Sandi adalah aturan menyamarkan pesan.'),
  ...extra,
}, delay: delay);

void _signIn({String? lastRead}) {
  store.currentUser = Account(
    name: 'Sari',
    email: _email,
    role: UserRole.student,
  );
  if (lastRead != null) Settings.setLastMaterial(_email, lastRead);
  addTearDown(() {
    store.currentUser = null;
    chatTab.reset();
    Settings.reset();
  });
}

Future<void> _openTab(
  WidgetTester tester, {
  VoiceRecorder Function()? recorder,
}) async {
  tallScreen(tester);
  await tester.pumpWidget(testApp(ChatTabScreen(recorderFactory: recorder)));
  await tester.pumpAndSettle();
}

Finder _button(String tooltip) => find.byTooltip(tooltip);

/// Label yang dibaca TalkBack lebih dari sekali di layar (node berbeda dengan
/// label sama, atau label yang mengulang kata yang sama dua kali).
List<String> _repeatedLabels(WidgetTester tester) {
  final seen = <String, int>{};
  void visit(SemanticsNode node) {
    final label = node.label.trim();
    if (label.isNotEmpty) seen[label] = (seen[label] ?? 0) + 1;
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return [
    for (final e in seen.entries)
      if (e.value > 1) e.key,
  ];
}

void main() {
  testWidgets('menu bawah siswa: Belajar, Tanya AI, Progres, Profil', (
    tester,
  ) async {
    _signIn(lastRead: 'm1');
    _server().install();
    tallScreen(tester);
    await tester.pumpWidget(testApp(const StudentShell(studentName: 'Sari')));
    await tester.pumpAndSettle();
    final labels = tester
        .widgetList<NavigationDestination>(find.byType(NavigationDestination))
        .map((d) => d.label)
        .toList();
    expect(labels, ['Belajar', 'Tanya AI', 'Progres', 'Profil']);
    final chat = tester.widget<NavigationDestination>(
      find.widgetWithText(NavigationDestination, 'Tanya AI'),
    );
    expect((chat.icon as Icon).icon, Icons.chat_bubble_outline);
    // Tab chat baru dibangun saat dibuka.
    expect(find.byType(ChatTabScreen), findsNothing);

    await tester.tap(find.text('Tanya AI'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatTabScreen), findsOneWidget);
    expect(
      find.bySemanticsLabel('Materi: Pesan Rahasia, kelas te i ka B'),
      findsOneWidget,
    );
  });

  testWidgets('tiap tab dibuka, materi terakhir dibaca yang dipakai', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm1');
    _server(
      history: {
        'm3': [
          {'role': 'user', 'content': 'Daun untuk apa?'},
          {'role': 'assistant', 'content': 'Membuat makanan.'},
          {'role': 'user', 'content': 'Akar?'},
          {'role': 'assistant', 'content': 'Menyerap air.'},
        ],
      },
    ).install();
    final log = watchScreenReader(tester);
    tallScreen(tester);
    await tester.pumpWidget(testApp(const StudentShell(studentName: 'Sari')));
    await tester.pumpAndSettle();
    Future<void> openTab(String name) async {
      await tester.tap(find.widgetWithText(NavigationDestination, name));
      await tester.pumpAndSettle();
    }

    await openTab('Tanya AI');
    expect(
      find.bySemanticsLabel('Materi: Pesan Rahasia, kelas te i ka B'),
      findsOneWidget,
    );

    // Siswa membaca materi lain, lalu kembali ke tab Tanya AI: tanpa memuat
    // ulang data, materinya ikut berganti.
    await openTab('Belajar');
    Settings.setLastMaterial(_email, 'm3');
    await openTab('Tanya AI');
    expect(
      find.bySemanticsLabel('Materi: Tumbuhan, kelas ipa'),
      findsOneWidget,
    );
    expect(log.said.sublist(log.said.length - 2), [
      'Bertanya tentang materi Tumbuhan',
      '2 percakapan sebelumnya',
    ]);
    expect(find.bySemanticsLabel('Kamu: Akar?'), findsOneWidget);

    // Kembali lagi tanpa perubahan: tidak ada pengumuman baru.
    final before = log.said.length;
    await openTab('Progres');
    await openTab('Tanya AI');
    expect(log.said.length, before);

    // Setelah siswa memilih sendiri, materi pilihannya tetap dipakai.
    await tester.tap(find.text('Ganti'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Algoritma, kelas te i ka B'));
    await tester.pumpAndSettle();
    await openTab('Belajar');
    Settings.setLastMaterial(_email, 'm1');
    await openTab('Tanya AI');
    expect(
      find.bySemanticsLabel('Materi: Algoritma, kelas te i ka B'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('belum ada materi dibaca: siswa diminta memilih, lalu memilih', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _signIn();
    _server().install();
    final log = watchScreenReader(tester);
    await _openTab(tester);

    expect(find.text(kChooseMaterialFirst), findsOneWidget);
    expect(_button('Kirim pertanyaan'), findsNothing);
    // Belum ada materi: bar pemilih di atas tidak ada, hanya satu tombol
    // "Pilih materi" di bawah pesan Odi.
    expect(find.bySemanticsLabel(RegExp('^Materi')), findsNothing);
    expect(find.text('Ganti'), findsNothing);
    expect(find.text('Pilih materi dulu'), findsNothing);
    final choose = find.bySemanticsLabel('Pilih materi');
    expect(choose, findsOneWidget);
    expect(
      tester.getSemantics(choose),
      isSemantics(label: 'Pilih materi', isButton: true, hasTapAction: true),
    );
    // TalkBack tidak membaca label yang sama berulang: satu label per node.
    expect(_repeatedLabels(tester), isEmpty);

    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(log.said.last, '3 materi dari 2 kelas.');
    expect(find.text('Kelas TIK B'), findsOneWidget);
    expect(find.text('Kelas IPA'), findsOneWidget);
    // Materi draf tidak ditawarkan.
    expect(find.text('Draf rahasia'), findsNothing);
    expect(find.bySemanticsLabel('Tumbuhan, kelas ipa'), findsOneWidget);

    // Cari: jumlah hasil diumumkan lewat status pencarian.
    await tester.enterText(find.byType(TextField), 'algo');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Pesan Rahasia'), findsNothing);
    expect(find.text('1 materi ditemukan'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Algoritma, kelas te i ka B'));
    await tester.pumpAndSettle();
    expect(log.said.sublist(log.said.length - 2), [
      'Bertanya tentang materi Algoritma',
      'Belum ada percakapan',
    ]);
    expect(log.said, isNot(contains('Memuat percakapan.')));
    final label = find.bySemanticsLabel('Materi: Algoritma, kelas te i ka B');
    expect(
      tester.getSemantics(label),
      isSemantics(
        label: 'Materi: Algoritma, kelas te i ka B',
        isButton: true,
        onTapHint: 'ganti materi',
      ),
    );
    // Sudah ada materi: tombol kuning hilang, bar atas dengan "Ganti",
    // percakapan, dan kolom ketik tampil.
    expect(find.bySemanticsLabel('Pilih materi'), findsNothing);
    expect(find.text(kChooseMaterialFirst), findsNothing);
    expect(find.text('Ganti'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(_button('Kirim pertanyaan'), findsOneWidget);
    expect(_repeatedLabels(tester), isEmpty);
    expect(find.text(kOdiGreeting), findsOneWidget);
    // Odi hanya hiasan: semua gambar Odi disembunyikan dari screen reader.
    final odis = tester.widgetList<Mascot>(find.byType(Mascot));
    expect(odis, isNotEmpty);
    expect(odis.every((m) => m.decorative), isTrue);
    handle.dispose();
  });

  testWidgets('materi terakhir dibaca dipilih dan riwayatnya tampil', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm1');
    _server(
      history: {
        'm1': [
          {'role': 'user', 'content': 'Apa itu sandi?'},
          {'role': 'assistant', 'content': 'Sandi menyamarkan pesan.'},
        ],
        'm3': [
          {'role': 'user', 'content': 'Daun untuk apa?'},
        ],
      },
    ).install();
    final log = watchScreenReader(tester);
    await _openTab(tester);

    expect(
      find.bySemanticsLabel('Materi: Pesan Rahasia, kelas te i ka B'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Kamu: Apa itu sandi?'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Odi: Sandi menyamarkan pesan.'),
      findsOneWidget,
    );
    expect(find.text(kOdiGreeting), findsNothing);
    // Riwayat tidak dibacakan otomatis.
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Odi: Sandi menyamarkan pesan.'),
      ),
      isNot(isSemantics(isLiveRegion: true)),
    );

    // Ganti materi: riwayat materi itu yang tampil.
    await tester.tap(find.text('Ganti'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Pesan Rahasia, kelas te i ka B, sedang dipilih'),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Tumbuhan, kelas ipa'));
    await tester.pumpAndSettle();
    // Materi dulu, lalu jumlah percakapannya; tanpa "Memuat percakapan".
    final said = log.said.join(' | ');
    expect(
      said,
      endsWith('Bertanya tentang materi Tumbuhan | 1 percakapan sebelumnya'),
    );
    expect(log.said, isNot(contains('Memuat percakapan.')));
    expect(find.bySemanticsLabel('Kamu: Daun untuk apa?'), findsOneWidget);
    expect(find.bySemanticsLabel('Kamu: Apa itu sandi?'), findsNothing);
    handle.dispose();
  });

  testWidgets('kirim teks: Odi berpikir, jawaban di liveRegion lalu difokus', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm1');
    final server = _server(delay: const Duration(milliseconds: 50))..install();
    final log = watchScreenReader(tester);
    await _openTab(tester);

    for (final tooltip in ['Kirim pertanyaan', 'Rekam pertanyaan suara']) {
      final size = tester.getSize(_button(tooltip));
      expect(size.height, greaterThanOrEqualTo(kTouchTarget));
      expect(size.width, greaterThanOrEqualTo(kTouchTarget));
    }

    await tester.enterText(find.byType(TextField), '  Sandi itu apa?  ');
    await tapAndPump(tester, _button('Kirim pertanyaan'));
    expect(log.said, contains(kOdiThinking));
    expect(find.bySemanticsLabel(kOdiThinking), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is Mascot && w.mood == MascotMood.thinking && w.decorative,
      ),
      findsOneWidget,
    );
    await tester.pumpAndSettle();

    expect(server.bodyOf('POST /student/materials/m1/chat-text'), {
      'question_text': 'Sandi itu apa?',
    });
    expect(find.bySemanticsLabel('Kamu: Sandi itu apa?'), findsOneWidget);
    const answer =
        'Odi: Pesan rahasia memakai sandi. Kuncinya satu per dua huruf.';
    expectLive(tester, answer);
    expect(log.focusedOn(tester, find.bySemanticsLabel(answer)), isTrue);
    expect(find.bySemanticsLabel(kOdiThinking), findsNothing);
    expect(find.text('Sisa pertanyaan hari ini: 29.'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    handle.dispose();
  });

  testWidgets('pertanyaan kosong dan error backend dibacakan', (tester) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm1');
    _server(
      extra: {
        'POST /student/materials/m1/chat-text': (_) => jsonResponse({
          'detail': 'Kamu sudah bertanya 30 kali hari ini.',
        }, 429),
      },
    ).install();
    await _openTab(tester);
    await tapAndPump(tester, _button('Kirim pertanyaan'));
    expectLive(tester, 'Tulis pertanyaanmu dulu, atau rekam pertanyaan suara.');

    await tester.enterText(find.byType(TextField), 'Sandi?');
    await tapAndPump(tester, _button('Kirim pertanyaan'));
    await tester.pumpAndSettle();
    expectLive(tester, 'Kamu sudah bertanya 30 kali hari ini.');
    expect(find.bySemanticsLabel('Kamu: Sandi?'), findsNothing);
    handle.dispose();
  });

  testWidgets('pertanyaan suara: rekam, kirim, transkrip dan jawaban', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm1');
    final server = _server()..install();
    final recorder = _FakeRecorder();
    final log = watchScreenReader(tester);
    await _openTab(tester, recorder: () => recorder);

    await tapAndPump(tester, _button('Rekam pertanyaan suara'));
    await tester.pumpAndSettle();
    expect(recorder.recording, isTrue);
    expect(log.said.last, startsWith('Merekam.'));
    expect(_button('Berhenti merekam dan kirim'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: _button('Kirim pertanyaan'),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );

    await tapAndPump(tester, _button('Berhenti merekam dan kirim'));
    await tester.pumpAndSettle();
    final request = server.requests.last;
    expect(request.url.path, '/student/materials/m1/chat-voice');
    expect(request.headers['content-type'], startsWith('multipart/form-data'));
    expect(log.said, contains(kOdiThinking));
    expect(find.bySemanticsLabel('Kamu: Sandi itu apa?'), findsOneWidget);
    expectLive(tester, 'Odi: Sandi adalah aturan menyamarkan pesan.');

    await tester.pumpWidget(const SizedBox());
    expect(recorder.disposed, isTrue);
    handle.dispose();
  });

  testWidgets('sisa pertanyaan berkurang setiap jawaban berhasil', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm1');
    var asked = 0;
    _server(
      extra: {
        // Server yang hitungannya tertinggal tetap mengirim 30.
        'POST /student/materials/m1/chat-text': (r) {
          asked++;
          return {
            ..._reply('Tanya $asked', 'Jawab $asked.'),
            'remaining_today': 30,
          };
        },
        'POST /student/materials/m1/chat-voice': (_) => jsonResponse({
          'detail': 'Kuota AI sedang penuh. Coba lagi 1 menit lagi.',
        }, 429),
      },
    ).install();
    await _openTab(tester, recorder: () => _FakeRecorder());
    expect(find.text('Sisa pertanyaan hari ini: 30.'), findsOneWidget);

    for (final expected in [29, 28]) {
      await tester.enterText(find.byType(TextField), 'Tanya');
      await tapAndPump(tester, _button('Kirim pertanyaan'));
      await tester.pumpAndSettle();
      expect(find.text('Sisa pertanyaan hari ini: $expected.'), findsOneWidget);
    }

    // Pertanyaan yang gagal tidak mengurangi sisa.
    await tapAndPump(tester, _button('Rekam pertanyaan suara'));
    await tester.pumpAndSettle();
    await tapAndPump(tester, _button('Berhenti merekam dan kirim'));
    await tester.pumpAndSettle();
    expectLive(tester, 'Kuota AI sedang penuh. Coba lagi 1 menit lagi.');
    expect(find.text('Sisa pertanyaan hari ini: 28.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('suara tidak terdengar: pesan khusus, pertanyaan dibuang', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm1');
    _server(
      extra: {
        'POST /student/materials/m1/chat-voice': (_) => jsonResponse({
          'detail':
              'Suaramu belum terdengar. Coba rekam lagi lebih dekat ke HP, '
              'atau ketik pertanyaanmu.',
        }, 422),
      },
    ).install();
    await _openTab(tester, recorder: () => _FakeRecorder());
    await tapAndPump(tester, _button('Rekam pertanyaan suara'));
    await tester.pumpAndSettle();
    await tapAndPump(tester, _button('Berhenti merekam dan kirim'));
    await tester.pumpAndSettle();
    expectLive(
      tester,
      'Suaramu belum terdengar. Coba rekam lagi lebih dekat ke HP, '
      'atau ketik pertanyaanmu.',
    );
    expect(find.bySemanticsLabel('Kamu: Pertanyaan suara'), findsNothing);
    expect(find.text('Sisa pertanyaan hari ini: 30.'), findsOneWidget);
    handle.dispose();
  });

  test('remainingAfterAnswer', () {
    expect(remainingAfterAnswer(30, 29), 29);
    expect(remainingAfterAnswer(30, 30), 29);
    expect(remainingAfterAnswer(30, 25), 25);
    expect(remainingAfterAnswer(30, null), 29);
    expect(remainingAfterAnswer(null, 12), 12);
    expect(remainingAfterAnswer(0, 0), 0);
    expect(remainingAfterAnswer(null, null), isNull);
  });

  testWidgets('izin mikrofon ditolak', (tester) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm1');
    _server().install();
    await _openTab(tester, recorder: () => _FakeRecorder(allowed: false));
    await tapAndPump(tester, _button('Rekam pertanyaan suara'));
    await tester.pumpAndSettle();
    expectLive(
      tester,
      'Izin mikrofon belum diberikan. Izinkan mikrofon untuk APREVO, '
      'atau ketik pertanyaanmu.',
    );
    handle.dispose();
  });

  testWidgets('daftar halaman: tombol membuka tab Tanya AI dengan materinya', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    _signIn(lastRead: 'm3');
    _server(
      extra: {
        'GET /materials/m2/sections': (_) => {
          'sections': [
            {'id': 'a', 'position': 1, 'title': 'Urutan', 'content': 'Isi.'},
          ],
        },
      },
    ).install();
    final log = watchScreenReader(tester);
    tallScreen(tester);
    await tester.pumpWidget(testApp(const StudentShell(studentName: 'Sari')));
    await tester.pumpAndSettle();
    final shell = tester.element(find.byType(StudentShell));
    Navigator.of(shell).push(
      MaterialPageRoute<void>(
        builder: (_) => const MaterialSectionsScreen(
          materialId: 'm2',
          materialTitle: 'Algoritma',
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Membuka daftar halaman mencatat materi terakhir dibaca.
    expect(Settings.lastMaterial(_email), 'm2');
    expect(find.byType(FloatingActionButton), findsNothing);
    final button = find.widgetWithText(
      OutlinedButton,
      'Tanya AI tentang materi ini',
    );
    expect(tester.getSize(button).height, greaterThanOrEqualTo(kTouchTarget));
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.byType(MaterialSectionsScreen), findsNothing);
    expect(find.byType(ChatTabScreen), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      kStudentChatTab,
    );
    expect(
      find.bySemanticsLabel('Materi: Algoritma, kelas te i ka B'),
      findsOneWidget,
    );
    expect(log.said, contains('Bertanya tentang materi Algoritma'));
    handle.dispose();
  });

  testWidgets('guru tidak melihat tombol Tanya AI di daftar halaman', (
    tester,
  ) async {
    store.currentUser = Account(
      name: 'Bu',
      email: 'g@b.id',
      role: UserRole.teacher,
    );
    addTearDown(() => store.currentUser = null);
    FakeServer({
      'GET /materials/m1/sections': (_) => {
        'sections': [
          {'id': 'a', 'position': 1, 'title': 'Daun', 'content': 'Isi.'},
        ],
      },
    }).install();
    tallScreen(tester);
    await tester.pumpWidget(
      testApp(
        const MaterialSectionsScreen(
          materialId: 'm1',
          materialTitle: 'Tumbuhan',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tanya AI tentang materi ini'), findsNothing);
    expect(Settings.lastMaterial('g@b.id'), isNull);
  });
}
