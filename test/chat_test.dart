// Chat AI siswa: tombol di daftar halaman (khusus siswa), kirim teks, label
// gelembung untuk TalkBack, jawaban di liveRegion, pengumuman "AI sedang
// menjawab", pertanyaan suara dengan perekam tiruan, dan pesan error.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_parser/http_parser.dart' show MediaType;

import 'package:aprevo/data/app_store.dart';
import 'package:aprevo/models/models.dart';
import 'package:aprevo/screens/student/material_chat_screen.dart';
import 'package:aprevo/screens/student/section_reader_screen.dart';
import 'package:aprevo/services/voice_recorder.dart';
import 'package:aprevo/theme/app_theme.dart';

import 'fake_server.dart';

const _text = 'POST /student/materials/m1/chat-text';
const _voice = 'POST /student/materials/m1/chat-voice';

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

Map<String, dynamic> _reply(String question, String answer) => {
  'question': question,
  'answer': answer,
  'blocked': false,
  'remaining_today': 29,
  'daily_limit': 30,
};

Future<void> _open(
  WidgetTester tester, {
  VoiceRecorder Function()? recorder,
  bool voice = true,
}) async {
  tallScreen(tester);
  await tester.pumpWidget(
    testApp(
      MaterialChatScreen(
        materialId: 'm1',
        materialTitle: 'Tumbuhan',
        recorderFactory: recorder,
        voiceInput: voice,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('tombol Tanya AI hanya untuk siswa, bukan tombol mengambang', (
    tester,
  ) async {
    tallScreen(tester);
    FakeServer({
      'GET /materials/m1/sections': (_) => {
        'sections': [
          {'id': 's1', 'position': 1, 'title': 'Daun', 'content': 'Isi.'},
        ],
      },
    }).install();
    Future<void> openAs(UserRole role) async {
      store.currentUser = Account(name: 'Sari', email: 'a@b.id', role: role);
      await tester.pumpWidget(
        testApp(
          MaterialSectionsScreen(
            key: ValueKey(role),
            materialId: 'm1',
            materialTitle: 'Tumbuhan',
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    addTearDown(() => store.currentUser = null);
    await openAs(UserRole.teacher);
    expect(find.text('Tanya AI tentang materi ini'), findsNothing);

    await openAs(UserRole.student);
    final button = find.widgetWithText(
      OutlinedButton,
      'Tanya AI tentang materi ini',
    );
    expect(button, findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(tester.getSize(button).height, greaterThanOrEqualTo(kTouchTarget));
    await tapAndPump(tester, button);
    await tester.pumpAndSettle();
    expect(find.text('Tanya AI: Tumbuhan'), findsOneWidget);
  });

  testWidgets('kirim teks: diumumkan, jawaban di liveRegion dengan label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final server = FakeServer({
      _text: (r) => _reply(
        jsonBody(r)['question_text'] as String,
        'Daun membuat makanan. Hasilnya 1/2 bagian.',
      ),
    }, delay: const Duration(milliseconds: 50))..install();
    final log = watchScreenReader(tester);
    await _open(tester);

    expect(
      find.text(
        'AI menjawab dari isi materi ini saja. Ketik pertanyaanmu, '
        'atau rekam pertanyaan suara.',
      ),
      findsOneWidget,
    );
    for (final label in ['Kirim pertanyaan', 'Rekam pertanyaan suara']) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (w) => w is FilledButton || w is OutlinedButton,
        ),
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(kTouchTarget));
    }

    await tester.enterText(find.byType(TextField), '  Daun untuk apa?  ');
    await tapAndPump(tester, find.text('Kirim pertanyaan'));
    expect(log.said, contains(kChatThinking));
    expect(find.bySemanticsLabel(kChatThinking), findsOneWidget);
    await tester.pumpAndSettle();

    expect(server.bodyOf(_text), {'question_text': 'Daun untuk apa?'});
    expect(find.bySemanticsLabel('Kamu: Daun untuk apa?'), findsOneWidget);
    const answer = 'AI: Daun membuat makanan. Hasilnya satu per dua bagian.';
    expectLive(tester, answer);
    expect(find.text('Sisa pertanyaan hari ini: 29.'), findsOneWidget);
    expect(find.bySemanticsLabel(kChatThinking), findsNothing);
    // Kolom pertanyaan dikosongkan setelah dikirim.
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    handle.dispose();
  });

  testWidgets('pertanyaan kosong dan error backend dibacakan', (tester) async {
    final handle = tester.ensureSemantics();
    FakeServer({
      _text: (_) => jsonResponse({
        'detail': 'Kamu sudah bertanya 30 kali hari ini.',
      }, 429),
    }).install();
    await _open(tester);
    await tapAndPump(tester, find.text('Kirim pertanyaan'));
    expectLive(tester, 'Tulis pertanyaanmu dulu, atau rekam pertanyaan suara.');

    await tester.enterText(find.byType(TextField), 'Akar?');
    await tapAndPump(tester, find.text('Kirim pertanyaan'));
    await tester.pumpAndSettle();
    expectLive(tester, 'Kamu sudah bertanya 30 kali hari ini.');
    // Pertanyaan yang gagal tidak tertinggal di percakapan.
    expect(find.bySemanticsLabel('Kamu: Akar?'), findsNothing);
    handle.dispose();
  });

  testWidgets('pertanyaan suara: rekam, kirim WAV, transkrip tampil', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final server = FakeServer({
      _voice: (_) => _reply('Akar gunanya apa?', 'Akar menyerap air.'),
    })..install();
    final recorder = _FakeRecorder();
    final log = watchScreenReader(tester);
    await _open(tester, recorder: () => recorder);

    await tapAndPump(tester, find.text('Rekam pertanyaan suara'));
    await tester.pumpAndSettle();
    expect(recorder.recording, isTrue);
    expect(log.said.last, startsWith('Merekam.'));
    expect(find.text('Berhenti merekam dan kirim'), findsOneWidget);
    // Selama merekam, kirim teks dimatikan.
    expect(
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('Kirim pertanyaan'),
              matching: find.byWidgetPredicate((w) => w is FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );

    await tapAndPump(tester, find.text('Berhenti merekam dan kirim'));
    await tester.pumpAndSettle();
    final request = server.requests.single;
    expect(request.url.path, '/student/materials/m1/chat-voice');
    expect(request.headers['content-type'], startsWith('multipart/form-data'));
    expect(log.said, contains(kChatThinking));
    expect(find.bySemanticsLabel('Kamu: Akar gunanya apa?'), findsOneWidget);
    expectLive(tester, 'AI: Akar menyerap air.');
    expect(find.text('Rekam pertanyaan suara'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    expect(recorder.disposed, isTrue);
    handle.dispose();
  });

  testWidgets('izin mikrofon ditolak', (tester) async {
    final handle = tester.ensureSemantics();
    FakeServer({}).install();
    await _open(tester, recorder: () => _FakeRecorder(allowed: false));
    await tapAndPump(tester, find.text('Rekam pertanyaan suara'));
    await tester.pumpAndSettle();
    expectLive(
      tester,
      'Izin mikrofon belum diberikan. Izinkan mikrofon untuk APREVO di '
      'pengaturan HP, atau ketik pertanyaanmu.',
    );
    handle.dispose();
  });

  testWidgets('tanpa input suara (web): tombol rekam tidak ada', (
    tester,
  ) async {
    FakeServer({}).install();
    await _open(tester, voice: false);
    expect(find.text('Rekam pertanyaan suara'), findsNothing);
    expect(
      find.text('AI menjawab dari isi materi ini saja. Ketik pertanyaanmu.'),
      findsOneWidget,
    );
  });
}
