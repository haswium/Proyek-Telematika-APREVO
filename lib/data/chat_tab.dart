import 'package:flutter/foundation.dart';

import '../services/settings.dart';
import 'app_store.dart';

/// Materi yang sedang ditanyakan di tab Tanya AI.
@immutable
class ChatTarget {
  const ChatTarget({
    required this.materialId,
    required this.materialTitle,
    this.subjectName,
  });

  final String materialId;
  final String materialTitle;

  /// Nama kelas. Bisa kosong kalau dibuka dari daftar halaman; tab Tanya AI
  /// melengkapinya dari daftar materi.
  final String? subjectName;

  ChatTarget withSubject(String name) => ChatTarget(
    materialId: materialId,
    materialTitle: materialTitle,
    subjectName: name,
  );

  @override
  bool operator ==(Object other) =>
      other is ChatTarget &&
      other.materialId == materialId &&
      other.materialTitle == materialTitle &&
      other.subjectName == subjectName;

  @override
  int get hashCode => Object.hash(materialId, materialTitle, subjectName);
}

/// Penghubung tab Tanya AI dengan layar lain. Tombol "Tanya AI tentang materi
/// ini" memanggil [open]: kerangka siswa menutup layar di atasnya dan pindah
/// ke tab Tanya AI dengan materi itu terpilih.
class ChatTabController extends ChangeNotifier {
  ChatTarget? _requested;

  /// Bertambah setiap kali ada permintaan membuka tab.
  int openRequests = 0;

  /// Bertambah setiap kali tab Tanya AI ditampilkan (siswa memilih tab, atau
  /// dibuka lewat [open]).
  final ValueNotifier<int> visits = ValueNotifier(0);

  /// Materi yang diminta lewat [open] dan belum diambil tab Tanya AI.
  ChatTarget? takeRequested() {
    final target = _requested;
    _requested = null;
    return target;
  }

  void open(ChatTarget target) {
    _requested = target;
    openRequests++;
    notifyListeners();
  }

  /// Dicatat saat siswa membuka daftar halaman sebuah materi.
  void rememberRead(String materialId) {
    final email = store.currentUser?.email;
    if (email != null) Settings.setLastMaterial(email, materialId);
  }

  String? get lastRead {
    final email = store.currentUser?.email;
    return email == null ? null : Settings.lastMaterial(email);
  }

  @visibleForTesting
  void reset() {
    _requested = null;
    openRequests = 0;
    visits.value = 0;
  }
}

final chatTab = ChatTabController();
