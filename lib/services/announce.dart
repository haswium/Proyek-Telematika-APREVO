import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import 'pronunciation.dart';

/// Mengirim pesan ke screen reader (TalkBack/VoiceOver), untuk perubahan
/// kondisi seperti pindah halaman, pindah soal, benar/salah, atau item
/// pindah. Tidak berbunyi kalau screen reader mati: APREVO tidak punya TTS.
/// Singkatan di [message] dibaca sesuai kamus pelafalan ([pronounce]),
/// kecuali [raw] (misalnya contoh cara baca di layar pengaturan pelafalan).
void announce(String message, {bool raw = false}) {
  final dispatcher = WidgetsBinding.instance.platformDispatcher;
  final view =
      dispatcher.implicitView ??
      (dispatcher.views.isEmpty ? null : dispatcher.views.first);
  if (view == null) return;
  SemanticsService.sendAnnouncement(
    view,
    raw ? message : pronounce(message),
    TextDirection.ltr,
  );
}
