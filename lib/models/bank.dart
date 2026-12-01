/// Bank materi bersama (`/teacher/bank`, lihat `docs/kontrak-api.md`).
library;

import 'models.dart';

/// Satu materi di bank. Nama pembuat saja, tanpa email.
class BankEntry {
  const BankEntry({
    required this.id,
    required this.title,
    this.description = '',
    this.mapel = '',
    this.subjectName = '',
    this.kelas = 0,
    this.cpCode = '',
    this.element = '',
    this.ownerName = '',
    this.isMine = false,
    this.useCount = 0,
    this.pageCount = 0,
    this.aiGenerated = false,
  });

  factory BankEntry.fromJson(Map<String, dynamic> json) => BankEntry(
    id: '${json['id'] ?? ''}',
    title: '${json['title'] ?? ''}',
    description: '${json['description'] ?? ''}',
    mapel: '${json['mapel'] ?? ''}',
    subjectName: '${json['mapel_nama'] ?? ''}',
    kelas: (json['kelas'] as num?)?.toInt() ?? 0,
    cpCode: '${json['cp_kode'] ?? ''}',
    element: '${json['elemen'] ?? ''}',
    ownerName: '${json['owner_name'] ?? ''}',
    isMine: json['is_mine'] == true,
    useCount: (json['use_count'] as num?)?.toInt() ?? 0,
    pageCount: (json['page_count'] as num?)?.toInt() ?? 0,
    aiGenerated: json['ai_generated'] == true,
  );

  final String id;
  final String title;
  final String description;
  final String mapel;
  final String subjectName;
  final int kelas;
  final String cpCode;
  final String element;
  final String ownerName;
  final bool isMine;
  final int useCount;
  final int pageCount;
  final bool aiGenerated;

  /// "Matematika kelas 7, Aljabar".
  String get placement => '$subjectName kelas $kelas, $element';

  String get usage =>
      useCount == 0 ? 'Belum pernah dipakai' : 'Dipakai $useCount kali';

  /// Satu kalimat utuh untuk baris hasil pencarian.
  String get summary =>
      '$placement. Oleh ${isMine ? 'kamu' : ownerName}. $usage. '
      '$pageCount halaman.';
}

class BankSearchResult {
  const BankSearchResult({required this.total, required this.entries});

  factory BankSearchResult.fromJson(Map<String, dynamic> json) =>
      BankSearchResult(
        total: (json['total'] as num?)?.toInt() ?? 0,
        entries: [
          for (final e in json['entries'] as List? ?? const [])
            BankEntry.fromJson(e as Map<String, dynamic>),
        ],
      );

  /// Semua yang cocok; [entries] paling banyak 50.
  final int total;
  final List<BankEntry> entries;
}

/// Isi lengkap satu materi bank untuk dibaca sebelum disalin.
class BankEntryDetail {
  const BankEntryDetail({
    required this.entry,
    required this.sections,
    this.images = const {},
  });

  factory BankEntryDetail.fromJson(Map<String, dynamic> json) =>
      BankEntryDetail(
        entry: BankEntry.fromJson(json['entry'] as Map<String, dynamic>),
        sections: [
          for (final s in json['sections'] as List? ?? const [])
            MaterialSection.fromJson(s as Map<String, dynamic>),
        ],
        images: {
          for (final i in json['images'] as List? ?? const [])
            '${(i as Map)['image_key']}': PageImage.fromJson(
              i as Map<String, dynamic>,
            ),
        },
      );

  final BankEntry entry;
  final List<MaterialSection> sections;
  final Map<String, PageImage> images;
}

/// Saringan pencarian bank. `null` berarti semua.
class BankFilter {
  const BankFilter({this.mapel, this.kelas, this.element, this.mine = false});

  final String? mapel;
  final int? kelas;
  final String? element;
  final bool mine;

  String get query {
    final params = <String, String>{
      'mapel': ?mapel,
      if (kelas != null) 'kelas': '$kelas',
      'elemen': ?element,
      if (mine) 'mine': 'true',
    };
    return params.entries
        .map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
  }
}
