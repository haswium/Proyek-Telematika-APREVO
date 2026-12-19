import 'dart:async';

import 'package:aprevo/services/settings.dart';
import 'package:aprevo/services/sound_effects.dart';

import 'fake_sound.dart';

/// Berlaku untuk semua tes: efek bunyi tidak pernah memanggil plugin audio,
/// dan pengaturan perangkat kembali ke bawaan.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  soundEffects = FakeSoundEffects();
  Settings.reset();
  // Tur Odi menutupi beranda di tes lain. Tes tur menyalakannya sendiri.
  Settings.offerTour = false;
  await testMain();
}
