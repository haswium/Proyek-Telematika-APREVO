import 'dart:ui' as ui;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Meminta TalkBack memindahkan fokusnya ke widget dengan [key] setelah frame
/// berikutnya, misalnya ke judul halaman baru, soal baru, atau kartu hasil
/// yang baru muncul.
///
/// `FocusNode.requestFocus` hanya memindahkan fokus keyboard; TalkBack tidak
/// selalu mengikutinya. Widget tujuan sebaiknya `Semantics(container: true)`
/// supaya punya node sendiri. Kalau widgetnya tidak ada, tidak terjadi apa-apa.
void moveScreenReaderFocus(GlobalKey key) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = key.currentContext;
    if (context == null || !context.mounted) return;
    context.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
  });
}

/// Waktu kira-kira TalkBack membacakan [text]. Dipakai sebelum memindahkan
/// fokus ke tombol berikutnya, karena pindah fokus memotong pembacaan.
Duration screenReaderReadingTime(String text) =>
    Duration(milliseconds: (600 + 60 * text.length).clamp(1200, 8000).toInt());

/// Memberi tahu saat pengguna sendiri memindahkan fokus screen reader
/// (geser TalkBack, sentuh layar, atau NVDA), supaya perpindahan fokus
/// otomatis yang sedang menunggu bisa dibatalkan: aplikasi tidak merebut
/// fokus dari siswa.
///
/// TalkBack mengirim `didGainAccessibilityFocus` ke Flutter setiap kali
/// fokusnya pindah ke node mana pun. Aksi itu disadap di
/// `PlatformDispatcher.onSemanticsActionEvent` lalu diteruskan ke penangan
/// asli Flutter tanpa diubah.
class ScreenReaderFocusWatch {
  ScreenReaderFocusWatch._();

  static final _listeners = <VoidCallback>{};
  static ui.SemanticsActionEventCallback? _wrapped;

  static void addListener(VoidCallback listener) {
    _install();
    _listeners.add(listener);
  }

  static void removeListener(VoidCallback listener) =>
      _listeners.remove(listener);

  static void _install() {
    final dispatcher = WidgetsBinding.instance.platformDispatcher;
    final current = dispatcher.onSemanticsActionEvent;
    // Sudah terpasang (penangan sekarang adalah sadapan ini).
    if (current != null && identical(current, _wrapped)) return;
    void handler(ui.SemanticsActionEvent event) {
      if (event.type == ui.SemanticsAction.didGainAccessibilityFocus) {
        for (final listener in List.of(_listeners)) {
          listener();
        }
      }
      current?.call(event);
    }

    _wrapped = handler;
    dispatcher.onSemanticsActionEvent = handler;
  }
}
