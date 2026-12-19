import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../widgets/mascot.dart';

/// Nama elemen yang bisa disorot tur Odi. Elemennya dibungkus `OdiTarget`
/// dengan nama yang sama (lihat `lib/widgets/odi_target.dart`).
class OdiTargets {
  OdiTargets._();

  /// Kolom kode kelas di beranda siswa.
  static const String joinCode = 'kode-kelas';

  /// Tombol Buat Kelas di beranda guru.
  static const String createClass = 'buat-kelas';

  /// Tab ke-[index] di menu bawah.
  static String tab(int index) => 'tab-$index';
}

/// Satu langkah tur: judul, ucapan Odi, suasana Odi, dan elemen yang disorot
/// (boleh tidak ada).
class OdiTourStep {
  const OdiTourStep({
    required this.title,
    required this.text,
    this.mood = MascotMood.happy,
    this.target,
  });

  final String title;
  final String text;
  final MascotMood mood;
  final String? target;
}

/// Tur siswa. Kalau label tombol atau tab berubah, perbarui juga di sini.
const List<OdiTourStep> studentTour = [
  OdiTourStep(
    title: 'Kenalan dengan Odi',
    text:
        'Hai, aku Odi! Aku akan menemanimu belajar. Tekan Lanjut untuk tur '
        'singkat, atau Lewati panduan kalau sudah paham.',
    mood: MascotMood.cheer,
  ),
  OdiTourStep(
    title: 'Gabung ke kelas',
    text:
        'Minta kode kelas 6 huruf dari gurumu. Ketik di kolom Kode kelas di '
        'tab Belajar, lalu tekan Gabung.',
    target: OdiTargets.joinCode,
  ),
  OdiTourStep(
    title: 'Tab Belajar',
    text:
        'Tab Belajar berisi kelasmu. Pilih kelas, lalu pilih materi untuk '
        'dibaca halaman demi halaman.',
    target: 'tab-0',
  ),
  OdiTourStep(
    title: 'Tab Tanya AI',
    text:
        'Di tab Tanya AI, kamu bisa bertanya padaku tentang materi, dengan '
        'mengetik atau merekam suara.',
    mood: MascotMood.thinking,
    target: 'tab-1',
  ),
  OdiTourStep(
    title: 'Kuis dan bintang',
    text:
        'Setiap materi punya pre-test dan post-test. Makin banyak jawaban '
        'benar, makin banyak bintang, sampai 3 bintang.',
    mood: MascotMood.cheer,
  ),
  OdiTourStep(
    title: 'Tab Progres',
    text: 'Tab Progres menunjukkan bintangmu dan materi yang sudah selesai.',
    target: 'tab-2',
  ),
  OdiTourStep(
    title: 'Siap belajar',
    text:
        'Panduan lengkap ada di tab Profil, menu Panduan. Tur ini bisa '
        'diputar lagi dengan tombol Putar ulang panduan Odi. Selamat belajar!',
    mood: MascotMood.cheer,
    target: 'tab-3',
  ),
];

/// Tur guru. Kalau label tombol atau tab berubah, perbarui juga di sini.
const List<OdiTourStep> teacherTour = [
  OdiTourStep(
    title: 'Kenalan dengan Odi',
    text:
        'Hai, aku Odi! Aku akan membantumu menyiapkan kelas untuk siswa '
        'tunanetra. Tekan Lanjut untuk tur singkat, atau Lewati panduan.',
    mood: MascotMood.cheer,
  ),
  OdiTourStep(
    title: 'Buat kelas',
    text: 'Tekan Buat Kelas, lalu ketik nama kelas, misalnya 7A Geografi.',
    target: OdiTargets.createClass,
  ),
  OdiTourStep(
    title: 'Bagikan kode',
    text:
        'Setiap kelas punya kode akses 6 huruf. Bagikan kode itu ke siswa '
        'supaya mereka bisa bergabung. Tombol Salin menyalin kodenya.',
    target: 'tab-0',
  ),
  OdiTourStep(
    title: 'Unggah materi',
    text:
        'Buka kelas, lalu tekan Unggah materi. Dokumen, foto, audio, dan '
        'video diubah menjadi halaman yang bisa dibaca TalkBack.',
  ),
  OdiTourStep(
    title: 'Cek dan terbitkan',
    text:
        'AI bisa salah. Periksa teks dan deskripsi gambar, buat pre-test dan '
        'post-test, lalu nyalakan Publikasikan ke siswa.',
    mood: MascotMood.thinking,
  ),
  OdiTourStep(
    title: 'Lihat Insight',
    text:
        'Tab Hasil berisi nilai tiap materi. Di dalam kelas, buka Progres '
        'siswa lalu Insight AI kelas untuk ringkasan perkembangan siswa.',
    target: 'tab-2',
  ),
  OdiTourStep(
    title: 'Siap mengajar',
    text:
        'Panduan lengkap ada di tab Profil, menu Panduan. Tur ini bisa '
        'diputar lagi dengan tombol Putar ulang panduan Odi.',
    mood: MascotMood.cheer,
    target: 'tab-3',
  ),
];

List<OdiTourStep> tourFor(UserRole role) =>
    role == UserRole.teacher ? teacherTour : studentTour;

/// Permintaan memutar ulang tur dari Profil. Kerangka guru/siswa
/// mendengarkannya, pindah ke tab pertama, lalu memulai tur.
class OdiTourRequests extends ChangeNotifier {
  void replay() => notifyListeners();
}

final odiTour = OdiTourRequests();
