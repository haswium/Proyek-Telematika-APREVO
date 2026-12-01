import 'package:flutter/material.dart';

import '../models/curriculum.dart';
import '../services/announce.dart';
import '../services/open_url.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// Katalog Buku Teks Kurikulum Merdeka di SIBI. Sama dengan `katalog` di
/// backend/curriculum/buku.json.
const String kSibiCatalogUrl =
    'https://buku.kemendikdasmen.go.id/katalog/buku-kurikulum-merdeka';

/// Langkah memakai buku resmi. APREVO tidak mengunduh atau menyimpan buku
/// itu sendiri; guru mengunggah PDF-nya seperti materi lain.
const List<String> kOfficialBookSteps = [
  'Buka tautan buku di SIBI. Tautan terbuka di browser.',
  'Pilih buku siswa, lalu unduh PDF-nya.',
  'Unggah PDF itu di APREVO lewat tombol Unggah materi di halaman kelas.',
];

Future<void> openBookLink(BookLink link) async {
  announce('Membuka ${link.title} di browser.');
  final ok = await openExternalUrl(Uri.parse(link.url))
      .catchError((_) => false);
  if (!ok) {
    announce('Browser tidak bisa dibuka. Buka ${link.url} secara manual.');
  }
}

/// Kartu "Buku teks resmi": tautan ke SIBI dan langkah memakainya.
class OfficialBooksCard extends StatelessWidget {
  const OfficialBooksCard({super.key, required this.links, this.title});

  final List<BookLink> links;

  /// Judul kartu, misalnya "Buku teks resmi Matematika kelas 7".
  final String? title;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(title ?? 'Buku teks resmi', style: AppType.titleMedium),
          ),
          const SizedBox(height: 4),
          Text(
            'Buku teks Kurikulum Merdeka dari SIBI (Sistem Informasi '
            'Perbukuan Indonesia) bisa dipakai sebagai materi.',
            style: AppType.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final link in links)
            Semantics(
              link: true,
              child: ListRow(
                icon: Icons.open_in_new,
                title: link.title,
                semanticLabel: '${link.title}. Membuka browser',
                onTap: () => openBookLink(link),
              ),
            ),
          const SizedBox(height: 4),
          for (var i = 0; i < kOfficialBookSteps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${i + 1}. ${kOfficialBookSteps[i]}',
                style: AppType.bodyMedium,
              ),
            ),
        ],
      ),
    );
  }
}
