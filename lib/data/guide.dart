import 'package:flutter/material.dart';

import '../models/models.dart';
import '../widgets/mascot.dart';

/// Ilustrasi satu halaman panduan: Odi dengan suasana tertentu, atau ikon
/// fitur. Selalu dekoratif; isi halaman ada di judul dan penjelasannya.
class GuideArt {
  const GuideArt.odi(MascotMood this.mood) : icon = null;
  const GuideArt.icon(IconData this.icon) : mood = null;

  final MascotMood? mood;
  final IconData? icon;
}

/// Satu halaman buku panduan: satu langkah.
class GuidePage {
  const GuidePage(this.title, this.body, this.art);

  final String title;
  final String body;
  final GuideArt art;
}

/// Satu bab buku panduan.
class GuideChapter {
  const GuideChapter(this.title, this.icon, this.pages);

  final String title;
  final IconData icon;
  final List<GuidePage> pages;
}

const _odiHappy = GuideArt.odi(MascotMood.happy);
const _odiCheer = GuideArt.odi(MascotMood.cheer);
const _odiThinking = GuideArt.odi(MascotMood.thinking);

const studentGuide = [
  GuideChapter('Kelas', Icons.groups_outlined, [
    GuidePage(
      'Bergabung ke kelas',
      'Minta kode akses 6 huruf dari guru. Di Beranda, ketik kodenya; huruf '
          'yang diketik dibacakan satu per satu. Lalu tekan Gabung.',
      GuideArt.icon(Icons.vpn_key_outlined),
    ),
    GuidePage(
      'Membuka kelas',
      'Kelasmu ada di Beranda. Pilih satu kelas untuk melihat materi, '
          'presensi, dan teman sekelas.',
      _odiHappy,
    ),
  ]),
  GuideChapter('Baca materi', Icons.menu_book_outlined, [
    GuidePage(
      'Memilih materi',
      'Di dalam kelas, pilih materi. Kerjakan pre-test dulu kalau diminta, '
          'lalu tekan Baca materi.',
      GuideArt.icon(Icons.library_books_outlined),
    ),
    GuidePage(
      'Pindah halaman',
      'Tombol Halaman berikutnya dan Halaman sebelumnya ada di bawah teks. '
          'Setiap pindah, nomor dan judul halaman dibacakan.',
      GuideArt.icon(Icons.import_contacts_outlined),
    ),
    GuidePage(
      'Gambar, audio, dan video',
      'Gambar dibacakan sebagai "Gambar:" lalu deskripsinya. Kalau materinya '
          'rekaman suara, tombol Putar audio, Jeda audio, Mundur 10 detik, dan '
          'Maju 10 detik ada di atas transkrip. Materi video memakai tombol '
          'yang sama: Putar video dan Jeda video.',
      GuideArt.icon(Icons.headphones_outlined),
    ),
    GuidePage(
      'Mencari di materi',
      'Buka Daftar halaman untuk lompat ke halaman tertentu, atau ketik kata '
          'di kolom Cari isi materi.',
      GuideArt.icon(Icons.search),
    ),
    GuidePage(
      'Tanya AI',
      'Bingung dengan materi? Buka tab Tanya AI di menu bawah. Tombol di '
          'atas menyebut materi yang ditanyakan; ketuk untuk ganti materi. '
          'Ketik pertanyaan lalu tekan Kirim pertanyaan, atau tekan Rekam '
          'pertanyaan suara, bicara, lalu tekan lagi untuk mengirim. Odi '
          'menjawab dari isi materi dulu. Kamu juga boleh bertanya dasar '
          'yang dibutuhkan, misalnya istilah atau pelajaran sebelumnya; kalau '
          'tidak ada di materi, Odi bilang dulu "Ini tidak ada di materimu". '
          'Pertanyaan di luar pelajaran tidak dijawab. Dari Daftar halaman, '
          'tombol Tanya AI tentang materi ini langsung membuka tab itu.',
      GuideArt.icon(Icons.chat_bubble_outline),
    ),
  ]),
  GuideChapter('Kuis', Icons.quiz_outlined, [
    GuidePage(
      'Pre-test dan post-test',
      'Setiap materi punya pre-test sebelum membaca dan post-test sesudahnya. '
          'Post-test terbuka setelah pre-test selesai.',
      _odiThinking,
    ),
    GuidePage(
      'Menjawab soal',
      'Sebelum soal pertama, dengarkan ringkasan jenis dan jumlah soal, lalu '
          'tekan Mulai. Dengarkan soal, pilih satu jawaban, lalu tekan Periksa '
          'Jawaban. Selama diperiksa terdengar ketukan pelan. Setelah itu kamu '
          'mendengar bunyi pendek dan pesan benar atau salah, lalu fokus '
          'pindah ke tombol Soal berikutnya.',
      GuideArt.icon(Icons.check_circle_outline),
    ),
    GuidePage(
      'Soal berikutnya',
      'Tekan Soal berikutnya. Setelah soal terakhir, tekan Kumpulkan dan lihat '
          'hasil. Jawaban yang sudah dikirim tidak bisa diganti.',
      GuideArt.icon(Icons.arrow_forward),
    ),
    GuidePage(
      'Jawaban dan pembahasan',
      'Tekan Lihat jawabanku untuk mendengar jawabanmu. Jawaban benar dan '
          'pembahasan terbuka setelah tenggat kuis lewat.',
      _odiCheer,
    ),
  ]),
  GuideChapter('Presensi', Icons.how_to_reg_outlined, [
    GuidePage(
      'Menekan Hadir',
      'Di dalam kelas, pilih Presensi. Saat guru membuka sesi, tekan tombol '
          'Hadir. Tombolnya menyebutkan jam tutup sesi.',
      GuideArt.icon(Icons.front_hand_outlined),
    ),
    GuidePage(
      'Riwayat presensi',
      'Setelah tercatat, pesan Presensi tercatat dibacakan. Rekap dan riwayat '
          'kehadiranmu ada di bawahnya.',
      _odiCheer,
    ),
  ]),
];

const teacherGuide = [
  GuideChapter('Kelas', Icons.groups_outlined, [
    GuidePage(
      'Membuat kelas',
      'Di tab Kelas, tekan Buat Kelas, lalu ketik nama kelas, misalnya "7A '
          'Geografi".',
      GuideArt.icon(Icons.add_circle_outline),
    ),
    GuidePage(
      'Membagikan kode akses',
      'Setiap kelas punya kode akses 6 huruf. Bagikan ke siswa; tombol Salin '
          'menyalin kodenya.',
      GuideArt.icon(Icons.vpn_key_outlined),
    ),
    GuidePage(
      'Anggota kelas',
      'Siswa yang sudah bergabung ada di Anggota kelas. Dari sana, siswa juga '
          'bisa dikeluarkan.',
      _odiHappy,
    ),
    GuidePage(
      'Pelafalan singkatan',
      'Buka Pengaturan kelas untuk mengatur cara TalkBack membaca singkatan, '
          'misalnya TIK dibaca "te i ka". Ketik singkatan dan cara baca, tekan '
          'Dengar contoh untuk mencoba, lalu Simpan pelafalan. Teks di layar '
          'tidak berubah.',
      GuideArt.icon(Icons.record_voice_over_outlined),
    ),
  ]),
  GuideChapter('Baca materi', Icons.menu_book_outlined, [
    GuidePage(
      'Memeriksa halaman',
      'Di Kelola materi, pilih Lihat halaman materi untuk membaca materi '
          'seperti yang didengar siswa.',
      GuideArt.icon(Icons.import_contacts_outlined),
    ),
    GuidePage(
      'Memperbaiki teks dan gambar',
      'Tulisan dari foto, transkrip audio, dan deskripsi AI bisa salah. '
          'Perbaiki di Ubah teks halaman dan Gambar dan deskripsi.',
      GuideArt.icon(Icons.edit_note),
    ),
    GuidePage(
      'Menerbitkan materi',
      'Materi masih draf sampai saklar Publikasikan ke siswa dinyalakan. '
          'Siswa hanya melihat materi yang sudah terbit.',
      _odiCheer,
    ),
  ]),
  GuideChapter('Kuis', Icons.quiz_outlined, [
    GuidePage(
      'Pre-test dan post-test',
      'Setiap materi punya pre-test dan post-test. Masing-masing perlu minimal '
          'satu soal supaya materi bisa diterbitkan.',
      _odiThinking,
    ),
    GuidePage(
      'Jadwal kuis',
      'Atur waktu buka dan tenggat setiap kuis. Jawaban benar dan pembahasan '
          'terbuka untuk siswa setelah tenggat.',
      GuideArt.icon(Icons.event_outlined),
    ),
    GuidePage(
      'Hasil kuis',
      'Tab Hasil berisi nilai pre-test, post-test, rata-rata, dan soal yang '
          'paling banyak salah.',
      GuideArt.icon(Icons.insights_outlined),
    ),
  ]),
  GuideChapter('Presensi', Icons.how_to_reg_outlined, [
    GuidePage(
      'Membuka sesi',
      'Di dalam kelas, pilih Presensi, lalu Buka sesi presensi. Pilih waktu '
          'tutup: 15 menit, 30 menit, 1 jam, akhir hari, atau atur sendiri.',
      GuideArt.icon(Icons.timer_outlined),
    ),
    GuidePage(
      'Mengubah status',
      'Siswa yang tidak menekan Hadir sampai sesi ditutup dihitung alpa. Buka '
          'sesinya lalu pilih nama siswa untuk mengubah ke hadir, izin, sakit, '
          'atau alpa.',
      GuideArt.icon(Icons.fact_check_outlined),
    ),
  ]),
  GuideChapter('Unggah materi', Icons.cloud_upload_outlined, [
    GuidePage(
      'Memilih file',
      'Di halaman kelas, tekan Unggah materi. Bisa dokumen, presentasi, tabel, '
          'teks, foto halaman buku, rekaman audio, atau video. Suara audio dan '
          'video dibuatkan transkrip.',
      GuideArt.icon(Icons.attach_file),
    ),
    GuidePage(
      'Menunggu proses',
      'File diubah menjadi halaman di latar belakang. Setiap langkahnya '
          'dibacakan sampai selesai.',
      _odiThinking,
    ),
    GuidePage(
      'Tempel teks',
      'Kalau isinya dari dokumen lain, tekan Tempel teks, tempel isinya, lalu '
          'periksa pratinjau pembagian halaman sebelum menyimpan.',
      GuideArt.icon(Icons.content_paste),
    ),
    GuidePage(
      'Materi dari kurikulum',
      'Tekan Buat materi dari kurikulum, lalu pilih mata pelajaran, kelas, '
          'elemen Capaian Pembelajaran, dan panjang materi. AI menyusun draf '
          'materi baru tanpa gambar. Periksa isinya sebelum terbit.',
      GuideArt.icon(Icons.school_outlined),
    ),
    GuidePage(
      'Buku teks resmi',
      'Di layar Unggah materi atau setelah memilih kelas di Buat materi dari '
          'kurikulum, buka tautan buku di SIBI, unduh PDF buku siswa, lalu '
          'unggah lewat Unggah materi.',
      GuideArt.icon(Icons.open_in_new),
    ),
    GuidePage(
      'Bank materi',
      'Tekan Bank materi di halaman kelas untuk mencari materi guru lain '
          'menurut mata pelajaran, kelas, elemen, atau kata kunci, lalu Salin '
          'ke kelas. Materimu yang sudah terbit bisa dibagikan lewat Bagikan '
          'ke bank materi di Kelola materi.',
      GuideArt.icon(Icons.library_books_outlined),
    ),
  ]),
  GuideChapter('Buat soal', Icons.edit_outlined, [
    GuidePage(
      'Menambah soal',
      'Di Kelola materi, tekan Tambah soal. Pilih jenis soal: pilihan ganda, '
          'benar atau salah, isian singkat, atau puzzle urutan.',
      GuideArt.icon(Icons.playlist_add),
    ),
    GuidePage(
      'Soal dengan AI',
      'Tekan Buat soal dengan AI untuk membuat draf soal dari isi materi. '
          'Periksa setiap draf sebelum disimpan.',
      GuideArt.icon(Icons.auto_awesome),
    ),
    GuidePage(
      'Menyalin soal',
      'Post-test bisa memakai soal pre-test lewat Salin soal dari pre-test, '
          'supaya kenaikan nilai bisa dibandingkan.',
      GuideArt.icon(Icons.copy),
    ),
  ]),
  GuideChapter('Progres siswa', Icons.trending_up, [
    GuidePage(
      'Tabel progres',
      'Di halaman kelas, pilih Progres siswa. Tabelnya berisi nilai pre-test, '
          'post-test, dan kenaikannya per siswa.',
      GuideArt.icon(Icons.table_chart_outlined),
    ),
    GuidePage(
      'Progres per siswa',
      'Pilih nama siswa untuk melihat semua kuisnya. Pre-test memakai '
          'percobaan pertama, post-test memakai percobaan terakhir.',
      _odiCheer,
    ),
    GuidePage(
      'Insight AI',
      'Di Progres siswa, pilih Insight AI kelas, atau Insight AI di progres '
          'satu siswa, lalu tekan Buat insight. Odi merangkum materi yang '
          'perlu dijelaskan ulang, siswa yang perlu perhatian, dan saran '
          'tindakan. AI bisa salah, jadi cocokkan dengan angka di tabel.',
      GuideArt.icon(Icons.auto_awesome),
    ),
  ]),
];

List<GuideChapter> guideFor(UserRole role) =>
    role == UserRole.teacher ? teacherGuide : studentGuide;
