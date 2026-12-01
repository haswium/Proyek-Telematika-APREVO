/// Capaian Pembelajaran (CP) Kurikulum Merdeka dari backend
/// (`GET /curriculum/subjects` dan `GET /curriculum/cp`).
library;

/// Satu fase dan kelas-kelasnya, misalnya Fase D untuk kelas 7, 8, dan 9.
class CurriculumFase {
  const CurriculumFase({required this.fase, required this.kelas});

  factory CurriculumFase.fromJson(Map<String, dynamic> json) => CurriculumFase(
    fase: '${json['fase'] ?? ''}',
    kelas: _ints(json['kelas']),
  );

  final String fase;
  final List<int> kelas;
}

/// Mata pelajaran yang punya data CP.
class CurriculumSubject {
  const CurriculumSubject({
    required this.mapel,
    required this.name,
    this.fases = const [],
    this.kelas = const [],
  });

  factory CurriculumSubject.fromJson(Map<String, dynamic> json) =>
      CurriculumSubject(
        mapel: '${json['mapel'] ?? ''}',
        name: '${json['nama'] ?? ''}',
        fases: [
          for (final f in json['fase'] as List? ?? const [])
            CurriculumFase.fromJson(f as Map<String, dynamic>),
        ],
        kelas: _ints(json['kelas']),
      );

  /// Kunci mata pelajaran di backend, misalnya `matematika`.
  final String mapel;
  final String name;
  final List<CurriculumFase> fases;

  /// Kelas yang punya CP, urut dari 1.
  final List<int> kelas;
}

/// Satu Capaian Pembelajaran untuk satu elemen di satu fase.
class CurriculumCp {
  const CurriculumCp({
    required this.code,
    this.mapel = '',
    required this.subjectName,
    required this.fase,
    required this.kelas,
    required this.element,
    required this.description,
    this.note,
    this.source = '',
  });

  /// [source]: nomor dokumen resmi dari `sumber.nomor` respons.
  factory CurriculumCp.fromJson(
    Map<String, dynamic> json, {
    String source = '',
  }) => CurriculumCp(
    code: '${json['kode'] ?? ''}',
    mapel: '${json['mapel'] ?? ''}',
    subjectName: '${json['mapel_nama'] ?? ''}',
    fase: '${json['fase'] ?? ''}',
    kelas: _ints(json['kelas']),
    element: '${json['elemen'] ?? ''}',
    description: '${json['deskripsi'] ?? ''}',
    note: json['catatan'] as String?,
    source: source,
  );

  /// Kode buatan APREVO, misalnya `MAT.D.ALJ`.
  final String code;

  /// Kunci mata pelajaran di backend, misalnya `matematika`.
  final String mapel;
  final String subjectName;
  final String fase;
  final List<int> kelas;
  final String element;
  final String description;

  /// Perbedaan dari dokumen resmi, misalnya kelas yang salah ketik.
  final String? note;

  /// Nomor dokumen resmi, misalnya "046/H/KR/2025".
  final String source;
}

/// Satu tautan buku teks resmi di SIBI.
class BookLink {
  const BookLink({required this.title, required this.url});

  factory BookLink.fromJson(Map<String, dynamic> json) =>
      BookLink(title: '${json['judul'] ?? ''}', url: '${json['url'] ?? ''}');

  final String title;
  final String url;
}

/// Panjang materi yang diminta dari AI.
enum MaterialLength { short, medium, full }

extension MaterialLengthInfo on MaterialLength {
  /// Nilai `panjang` di backend.
  String get apiValue => switch (this) {
    MaterialLength.short => 'singkat',
    MaterialLength.medium => 'sedang',
    MaterialLength.full => 'lengkap',
  };

  String get label => switch (this) {
    MaterialLength.short => 'Singkat',
    MaterialLength.medium => 'Sedang',
    MaterialLength.full => 'Lengkap',
  };

  /// Jumlah halaman, termasuk halaman ringkasan.
  String get pages => switch (this) {
    MaterialLength.short => '2 sampai 3 halaman',
    MaterialLength.medium => '4 sampai 6 halaman',
    MaterialLength.full => '7 sampai 10 halaman',
  };
}

List<int> _ints(Object? value) => [
  for (final v in value is List ? value : const [])
    ?(v is num ? v.toInt() : null),
];
