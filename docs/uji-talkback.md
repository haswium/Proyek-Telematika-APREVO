# Uji TalkBack APREVO

Daftar langkah untuk dicoba langsung di HP Android dengan TalkBack menyala.
Isi kolom **Hasil** dengan `OK` atau `GAGAL`, lalu tulis apa yang terdengar
di kolom **Catatan** kalau berbeda dari yang seharusnya.

- Tanggal uji:
- HP dan versi Android:
- Versi TalkBack:
- Penguji:

## Persiapan

1. Pasang aplikasi ke HP: sambungkan HP lewat USB (USB debugging aktif),
   lalu jalankan `flutter run --dart-define-from-file=config/app_env.json`.
   Tanpa file itu aplikasi tidak bisa masuk atau daftar (lihat `docs/deploy.md`).
   - Kalau ingin daftar materi siswa diambil dari backend, jalankan backend
     dengan `--host 0.0.0.0`, lalu jalankan aplikasi dengan
     `flutter run --dart-define-from-file=config/app_env.json --dart-define=API_BASE_URL=http://<IP-laptop>:8000`.
     HP dan laptop harus satu Wi-Fi. Tanpa itu, aplikasi memakai server
     Render. Alamat server juga bisa diubah di menu pengembang (ketuk
     "Tentang APREVO" 7 kali). Kalau server tidak bisa dihubungi, layar Kelas
     akan menampilkan pesan gagal; itu juga perlu diuji.
2. Siapkan dua akun: satu **siswa** dan satu **guru**. Kalau belum ada,
   buat lewat layar Daftar saat pengujian.
3. Nyalakan TalkBack: Setelan > Aksesibilitas > TalkBack.
4. Atur bahasa suara TalkBack ke Bahasa Indonesia (Setelan TalkBack >
   Setelan text-to-speech).

Gestur yang dipakai:

| Gestur | Fungsi |
|---|---|
| Geser kanan / kiri satu jari | Pindah ke elemen berikutnya / sebelumnya |
| Ketuk dua kali | Aktifkan elemen yang sedang difokus |
| Geser bawah lalu kanan | Kembali (sama dengan tombol kembali) |
| Geser atas lalu bawah, pilih "Judul" | Lompat antarjudul |

Data uji yang perlu disiapkan dengan akun guru sebelum menguji sisi siswa:

1. Buat satu kelas, misalnya "7A Geografi". Catat kode aksesnya (6 huruf
   kapital, contoh `KXPRTA`).
2. Unggah satu materi PDF di kelas itu, buat pre-test dan post-test, lalu
   publikasikan.
3. Supaya semua jenis soal teruji (bagian 8 sampai 11), siapkan empat
   materi dengan jenis soal berbeda: pilihan ganda, benar/salah, isian
   singkat, dan puzzle urutan.

## Pemeriksaan umum (berlaku di semua layar)

Periksa sambil mengerjakan layar-layar di bawah. Isi sekali di akhir.

| No | Yang diperiksa | Yang seharusnya | Hasil | Catatan |
|---|---|---|---|---|
| U1 | Tombol kembali di kiri atas | Terbaca "Kembali, tombol" (bukan "Back") | | |
| U2 | Hiasan (logo APREVO, gelembung latar, ikon centang, batang progres) | Tidak pernah difokus TalkBack | | |
| U3 | Semua tombol | Terbaca nama tombolnya, tidak ada yang hanya "tombol" tanpa nama | | |
| U4 | Ukuran tombol | Semua tombol mudah diketuk dengan satu jari, tidak perlu presisi | | |
| U5 | Pesan error dan umpan balik | Dibacakan **satu kali** saja, tidak dobel | | |
| U6 | Pesan error yang sama muncul dua kali berturut-turut | Tetap dibacakan pada kali kedua | | |
| U7 | Setelan > Aksesibilitas > Hapus animasi, lalu buka aplikasi | Odi, logo, dan putaran loading berhenti bergerak. Di layar sambutan Odi tampil diam dengan tentakel terangkat, tanpa pantulan | | |

## 1. Layar pembuka (splash)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 1.1 | Buka aplikasi | "APREVO, judul", lalu "Into knowledge, endlessly accessible". Logo tidak dibacakan | | |
| 1.2 | Tunggu sekitar 2 detik | Pindah sendiri ke layar sambutan | | |
| 1.3 | Lihat layar (penguji yang melihat) | Latar gradasi ungu tua ke ungu dengan bukit ungu muda di bawah. Tidak ada gelembung atau lingkaran berdenyut | | |

## 2. Layar sambutan

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 2.1 | Geser kanan dari awal sampai akhir | Urutan: "APREVO, judul", "Into knowledge, endlessly accessible", "Hai, aku Odi! APREVO adalah media belajar interaktif...", "Masuk, tombol", "Daftar, tombol" | | |
| 2.2 | Fokus ke "Daftar", ketuk dua kali | Layar Daftar terbuka | | |
| 2.3 | Jelajah dengan sentuhan di tengah layar (Odi) dan di latar | Odi, logo, dan latar tidak dibacakan (hiasan) | | |
| 2.4 | Lihat layar (penguji yang melihat) | Odi besar di tengah, muncul dengan pantulan kecil lalu melambai pelan. Hanya ungu tua, ungu muda, putih, kuning | | |
| 2.5 | Layar Masuk, Daftar, dan Pilih peran | Latar sama dengan layar sambutan, tanpa lengkung di pojok | | |

## 3. Layar Daftar

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 3.1 | Geser kanan dari awal | "Daftar ke APREVO, judul" (satu kalimat, tidak terpotong dua) | | |
| 3.2 | Geser ke pilihan peran | "Daftar sebagai Siswa, dipilih, tombol", lalu "Daftar sebagai Guru, tombol" | | |
| 3.3 | Ketuk dua kali "Daftar sebagai Guru" | Terdengar "dipilih" untuk Guru | | |
| 3.4 | Kembalikan pilihan ke Siswa | Siswa terbaca "dipilih" lagi | | |
| 3.5 | Geser ke kolom isian | "Nama, kotak edit", "Email, kotak edit", "Password, kotak edit". Nama kolom terbaca, bukan hanya "kotak edit" | | |
| 3.6 | Geser ke tombol mata di kolom password | "Tampilkan password, tombol". Setelah diketuk dua kali: "Sembunyikan password" | | |
| 3.7 | Kosongkan semua kolom, ketuk dua kali "Daftar" | "Nama belum diisi." dibacakan satu kali | | |
| 3.8 | Ketuk dua kali "Daftar" sekali lagi tanpa mengubah apa pun | "Nama belum diisi." dibacakan lagi | | |
| 3.9 | Isi nama, email salah (tanpa @), ketuk "Daftar" | "Email belum benar. Contoh: nama@email.com" | | |
| 3.10 | Isi password kurang dari 6 huruf, ketuk "Daftar" | "Password minimal 6 karakter." | | |
| 3.11 | Fokus ke "Sudah punya akun? Masuk" | Terbaca sebagai tombol | | |

## 4. Layar Masuk

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 4.1 | Geser kanan dari awal | "Masuk ke APREVO, judul", "Email, kotak edit", "Password, kotak edit", "Tampilkan password, tombol", "Masuk, tombol", "Masuk dengan Google, tombol" | | |
| 4.2 | Kata "atau" di antara tombol | Tidak difokus | | |
| 4.3 | Ketuk dua kali "Masuk" dengan kolom kosong | "Email belum benar..." dibacakan satu kali | | |
| 4.4 | Isi email benar dan password salah, ketuk "Masuk" | "Email atau password salah." | | |
| 4.5 | Masuk dengan akun **siswa** | Pindah ke layar Kelas; pertama kali di HP ini langsung disambut tur Odi (bagian 5) | | |
| 4.6 | Ketuk dua kali "Masuk dengan Google" | "Membuka halaman login Google", lalu browser terbuka. **Wajib dicek di HP** | | |
| 4.7 | Tutup browser tanpa memilih akun | Kembali ke aplikasi, sekitar 5 detik kemudian "Login Google dibatalkan" | | |
| 4.8 | Pilih akun Google yang sudah punya peran | Aplikasi terbuka lagi, "Berhasil masuk", lalu beranda sesuai perannya | | |
| 4.9 | Pilih akun Google yang baru | "Berhasil masuk", lalu layar "Pilih peran, judul" | | |
| 4.10 | Di "Pilih peran", geser kanan | Tombol "Guru" dan "Siswa" dibacakan beserta penjelasan dan "Peran tidak bisa diganti setelah dipilih", lalu "Batal dan keluar" | | |
| 4.11 | Ketuk dua kali "Guru", lalu buat kelas | Masuk ke beranda guru, dan kelas berhasil dibuat | | |
| 4.12 | Keluar, lalu masuk lagi dengan akun Google yang sama | Layar "Pilih peran" tidak muncul lagi, peran tetap sama | | |

## 5. Tur Odi (pertama kali masuk, siswa dan guru)

Pakai akun yang belum pernah masuk di HP ini, atau hapus data aplikasi.
Uji sekali sebagai siswa dan sekali sebagai guru.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 5.1 | Masuk, tunggu beranda tampil | Fokus TalkBack langsung di ucapan Odi: "Odi, langkah 1 dari 7: Kenalan dengan Odi. Hai, aku Odi! ..." dibacakan utuh, tidak terpotong judul beranda | | |
| 5.2 | Diam setelah ucapan selesai dibacakan | Fokus pindah sendiri ke "Lanjut, tombol" | | |
| 5.3 | Ulangi 5.1, tapi segera geser kanan saat Odi bicara | Fokus tidak direbut kembali ke Lanjut | | |
| 5.4 | Geser kanan dari ucapan Odi sampai habis | Urutan: ucapan Odi, "Lanjut", "Kembali" (redup di langkah 1), "Lewati panduan". Isi beranda dan menu bawah tidak bisa difokus selama tur | | |
| 5.5 | Ketuk dua kali Lanjut | Fokus pindah ke ucapan langkah 2 dan dibacakan. Siswa: "Gabung ke kelas"; guru: "Buat kelas" | | |
| 5.6 | Lihat layar di langkah 2 (penguji yang melihat) | Kolom Kode kelas (siswa) atau tombol Buat Kelas (guru) disorot cincin kuning, sisa layar digelapkan ungu tua | | |
| 5.7 | Langkah tab (Belajar, Tanya AI, Progres, Hasil, Profil) | Tab yang dijelaskan di menu bawah disorot; balon Odi pindah ke atas layar supaya tidak menutupi sorotan | | |
| 5.8 | Ketuk dua kali Kembali | Kembali ke langkah sebelumnya, ucapannya dibacakan | | |
| 5.9 | Geser kiri/kanan dua jari atau gestur geser biasa di layar | Tidak ada gestur geser untuk pindah langkah; hanya tombol | | |
| 5.10 | Sampai langkah terakhir | Tombol "Selesai" menggantikan Lanjut. Setelah diketuk: "Panduan Odi selesai. Bisa diputar ulang dari Profil." | | |
| 5.11 | Ulangi, ketuk "Lewati panduan" di tengah | Tur tertutup, "Panduan Odi dilewati. Bisa diputar ulang dari Profil." | | |
| 5.12 | Saat tur terbuka, tekan tombol kembali Android | Tur tertutup seperti Lewati panduan, aplikasi tidak keluar | | |
| 5.13 | Keluar lalu masuk lagi dengan akun yang sama | Tur tidak muncul lagi | | |
| 5.14 | Profil > "Putar ulang panduan Odi" | Pindah ke tab pertama, tur mulai dari langkah 1 | | |
| 5.15 | Siswa tanpa kelas: tab Belajar setelah tur | "Odi: Belum ada kelas. Minta kode ke gurumu, lalu ketik di kolom Kode kelas di atas." Gambar Odi tidak dibacakan | | |
| 5.16 | Guru tanpa kelas: tab Kelas | "Odi: Belum ada kelas. Tekan Buat Kelas di atas, lalu bagikan kodenya ke siswa." | | |
| 5.17 | Tidak ada suara selain TalkBack | Aplikasi tidak membacakan apa pun sendiri; dengan TalkBack mati tur tetap bisa dipakai lewat tombol | | |

## 6. Layar Kelas (tab Belajar siswa)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 6.1 | Buka layar ini | "Memuat kelasmu." dibacakan sendiri | | |
| 6.2 | Kalau backend **tidak** jalan | Pesan gagal dibacakan sendiri, lalu ada tombol "Coba lagi" | | |
| 6.3 | Ketuk dua kali "Coba lagi" | Pesan memuat dibacakan lagi | | |
| 6.4 | Fokus ke balon Odi | Hanya teks balon yang terbaca. Gambar Odi di sebelahnya tidak difokus | | |
| 6.5 | Fokus ke kolom kode | "Kode kelas, kotak edit" dengan petunjuk "Contoh: KXPRTA" | | |
| 6.6 | Ketik beberapa huruf kecil | Huruf tampil kapital. Di bawah kolom: "Kode yang diketik: K X P ..." dieja per huruf, tidak dibacakan tiap ketukan | | |
| 6.7 | Kosongkan kolom, ketuk dua kali "Gabung" | "Kode belum diisi." dibacakan satu kali | | |
| 6.8 | Isi kurang dari 6 huruf, ketuk "Gabung" | "Kode harus 6 huruf. Baru ... huruf: ..." dengan kode dieja | | |
| 6.9 | Isi 6 huruf yang tidak ada, ketuk "Gabung" | "Kode ... tidak ditemukan..." dengan kode dieja | | |
| 6.10 | Isi kode kelas dari guru, ketuk "Gabung" | "Bergabung ke [nama kelas]." lalu kelas muncul di daftar | | |
| 6.11 | Gabung lagi dengan kode yang sama | "Kamu sudah ikut [nama kelas]." | | |
| 6.12 | Daftar kelas | Judul "Kelas yang kamu ikuti (jumlah)", lalu tiap kelas terbaca dalam satu fokus: "Kelas [nama]. [ringkasan]" | | |
| 6.13 | Menu bawah | "Belajar, tab 1 dari 4, dipilih", "Tanya AI, tab 2 dari 4", "Progres, tab 3 dari 4", "Profil, tab 4 dari 4" | | |

## 7. Isi kelas dan layar materi

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 7.1 | Buka satu kelas | "Memuat materi [nama kelas]." lalu judul "Daftar materi (jumlah)" | | |
| 7.2 | Tiap materi | "Materi [judul]. [status]" dalam satu fokus. Hanya materi publik yang muncul | | |
| 7.3 | Buka satu materi | Judul materi sebagai judul, balon Odi berisi langkah berikutnya | | |
| 7.4 | Kartu materi | "Materi, [judul], [jumlah sub bab]". Tidak ada tombol "Dengarkan" | | |
| 7.5 | Ketuk dua kali "Baca materi" | Daftar sub bab terbuka. Tiap sub bab terbaca dalam satu fokus | | |
| 7.6 | Buka satu sub bab | Terdengar "Sub bab 1 dari ...: [judul]". Judul sub bab bisa dilompati dengan gestur judul | | |
| 7.7 | Tombol "Sub bab berikutnya: [judul]" | Ketuk dua kali: "Sub bab 2 dari ...: [judul]" diumumkan | | |
| 7.8 | Kartu Pre-test | "Pre-test. [status]." dalam satu fokus, lalu tombol "Mulai Pre-test" | | |
| 7.9 | Kartu Post-test sebelum pre-test | "Post-test. Terkunci. Kerjakan pre-test dulu" | | |
| 7.10 | Ketuk dua kali "Mulai Post-test" | "Kerjakan pre-test dulu, ya." dibacakan satu kali | | |
| 7.11 | Ketuk dua kali "Mulai Pre-test" | Layar ringkasan tes terbuka (bagian 7a) | | |

## 7a. Ringkasan awal tes

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 7a.1 | Buka tes, tunggu soal dimuat | Terdengar ringkasan, misalnya "Pre-test [judul materi]. 10 soal pilihan ganda, masing-masing 4 pilihan. Pilih satu jawaban, lalu tekan Periksa Jawaban." Soal pertama belum tampil | | |
| 7a.2 | Posisi fokus awal | Di judul "Pre-test [judul materi]", terbaca sebagai judul. Bukan di tombol Kembali | | |
| 7a.3 | Geser kanan dari judul | Isi ringkasan, "Jawaban yang sudah diperiksa tidak bisa diganti.", lalu tombol "Mulai". Gambar Odi tidak difokus | | |
| 7a.4 | Tes dengan jenis soal campuran | Ringkasan menyebut jumlah per jenis, misalnya "5 soal: 3 pilihan ganda, masing-masing 4 pilihan; 2 benar atau salah. Jenis soal diumumkan saat berganti." dan cara menjawab tiap jenis | | |
| 7a.5 | Melanjutkan tes yang belum dikumpulkan | Ringkasan diawali "Melanjutkan Pre-test yang belum dikumpulkan." | | |
| 7a.6 | Ketuk dua kali "Mulai" | Terdengar "Soal 1 dari N" dan instruksi. Fokus pindah ke teks soal | | |

## 8. Layar soal: pilihan ganda

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 8.1 | Tekan Mulai di ringkasan | Terdengar "Soal 1 dari 2. Pilih satu jawaban yang benar." | | |
| 8.2 | Geser kanan dari awal | Urutan: "Soal 1 dari 2, judul", "Soal pilihan ganda. Pilih satu jawaban yang benar.", pertanyaan, pilihan A sampai D, "Periksa Jawaban". Tombol Kembali dan judul layar baru terbaca paling akhir | | |
| 8.3 | Batang progres | Tidak difokus | | |
| 8.4 | Fokus ke pilihan | "Pilihan A, Akar, tombol" dalam satu fokus (huruf dan teks tidak terpisah) | | |
| 8.5 | Ketuk dua kali satu pilihan | Terdengar "dipilih" | | |
| 8.6 | Fokus ke "Periksa Jawaban" sebelum memilih | Terbaca "dinonaktifkan" | | |
| 8.7 | Pilih jawaban **salah**, ketuk "Periksa Jawaban" | Terdengar "Sedang memeriksa jawaban, mohon tunggu." dan ketukan pelan. Lalu umpan balik dibacakan sendiri, satu kali: "Belum tepat, tidak apa-apa. Jawabanmu: ... Tetap semangat, kamu pasti bisa!" Tanpa jawaban benar dan pembahasan | | |
| 8.8 | Setelah umpan balik selesai dibacakan | Fokus pindah sendiri ke tombol "Soal berikutnya", **bukan** ke tombol Kembali. Umpan balik tidak terpotong | | |
| 8.8c | Tekan Periksa Jawaban, lalu langsung geser ke pertanyaan atau pilihan sebelum umpan balik selesai | Fokus tetap di tempat yang dipilih siswa, tidak ditarik ke "Soal berikutnya" | | |
| 8.8d | Keyboard: tekan Periksa Jawaban, lalu Tab sebelum umpan balik selesai | Fokus mengikuti Tab, tidak ditarik ke "Soal berikutnya" | | |
| 8.8a | Dari "Soal berikutnya", geser kiri | Kartu umpan balik, lalu "Periksa Jawaban" (dinonaktifkan), lalu pilihan jawaban | | |
| 8.8b | Dari "Soal berikutnya", geser kanan | Baru sampai ke tombol Kembali dan judul layar | | |
| 8.9 | Ketuk dua kali "Soal berikutnya" | Terdengar "Soal 2 dari 2..." | | |
| 8.10 | Jawab **benar** | Umpan balik "Benar! Hebat!" dengan jawabanmu | | |
| 8.11 | Soal terakhir, setelah umpan balik | Fokus pindah ke tombol "Kumpulkan dan lihat hasil" | | |
| 8.12 | Matikan Wi-Fi/data sebentar atau pakai server yang baru bangun, lalu Periksa Jawaban | Penanda "Sedang memeriksa jawaban, mohon tunggu" tampil dan terbaca kalau digeser. Tiap 5 detik terdengar "Masih memeriksa." dan ketukan pelan | | |
| 8.13 | Selama memeriksa, ketuk dua kali pilihan lain atau "Memeriksa..." | Terbaca dinonaktifkan, jawaban tidak terkirim dua kali | | |
| 8.14 | Tes dengan jenis soal campuran, pindah ke soal jenis lain | Terdengar "Soal 3 dari 5. Jenis soal berganti: benar atau salah. Tentukan pernyataan ini benar atau salah." | | |

## 9. Layar soal: benar atau salah

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 9.1 | Fokus ke pilihan | "Benar, tombol" dan "Salah, tombol" | | |
| 9.2 | Pilih lalu periksa | Umpan balik dibacakan satu kali, berisi jawabanmu dan jawaban yang benar | | |

## 10. Layar soal: isian singkat

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 10.1 | Fokus ke kolom jawaban | "Jawabanmu, kotak edit" | | |
| 10.2 | Ketik jawaban, tekan selesai di keyboard | Jawaban diperiksa dan umpan balik dibacakan | | |
| 10.3 | Fokus ke kolom setelah menjawab | Terbaca dinonaktifkan | | |

## 11. Layar soal: puzzle urutan

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 11.1 | Fokus ke satu item | "Posisi 1 dari 3: [teks item]" dalam satu fokus | | |
| 11.2 | Geser kanan dari item | "Naikkan [teks item], tombol", "Turunkan [teks item], tombol" | | |
| 11.3 | Tombol "Naikkan" di item pertama | Terbaca dinonaktifkan | | |
| 11.4 | Ketuk dua kali "Turunkan" di item pertama | Terdengar "[teks item] pindah ke urutan 2." | | |
| 11.5 | Setelah memindah, geser ke item lagi | Posisi dan teks item sudah sesuai urutan baru | | |
| 11.6 | Periksa jawaban yang salah | Umpan balik menyebut "Yang perlu diperbaiki: Urutan ... seharusnya ..." | | |
| 11.7 | Tidak ada gerakan seret (drag) yang diperlukan | Semua bisa diselesaikan dengan tombol | | |

## 12. Layar hasil

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 12.1 | Selesaikan satu tes | Ringkasan dibacakan sendiri: "[Pre-test] [judul] selesai. Kamu benar ... dari ... soal, ... dari 3 bintang..." | | |
| 12.2 | Geser kanan dari awal | Gambar Odi tidak difokus. Fokus pertama langsung ke ringkasan hasil | | |
| 12.3 | Bintang | Tidak dibaca per ikon, sudah masuk dalam ringkasan | | |
| 12.4 | Ketuk dua kali "Kembali ke langkah belajar" | Kembali ke layar materi. Post-test sudah tidak terkunci | | |

## 13. Tab Progres siswa

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 13.1 | Buka tab Progres | Balon Odi: "Kamu sudah mengumpulkan N bintang. X dari Y materi selesai. Materi selesai kalau post-test sudah dikerjakan. Bintang diambil dari post-test, atau dari pre-test kalau post-test belum dikerjakan." | | |
| 13.2 | Nama kelas | Terbaca sebagai judul, materi dikelompokkan per kelas | | |
| 13.3 | Kartu tiap materi | Judul materi sebagai judul, lalu "Pre-test: benar 2 dari 5", status post-test, lalu satu kalimat status, misalnya "Belum selesai, kerjakan post-test. 1 dari 3 bintang dari pre-test". Barisan ikon bintang tidak dibacakan terpisah | | |
| 13.4 | Kerjakan pre-test saja (benar 2 dari 5), kembali ke tab Progres | Tanpa memuat ulang manual: ringkasan "1 bintang", "0 dari ... materi selesai", kartu 1 bintang | | |
| 13.5 | Kerjakan post-test materi itu, kembali ke tab Progres (web dan Android) | Ringkasan dan kartu langsung berubah: materi itu selesai, bintang dari post-test | | |

## 14. Tab Profil (siswa dan guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 14.1 | Fokus ke Odi | Deskripsi Odi dibacakan sebagai gambar. Ketuk dua kali tidak melakukan apa pun | | |
| 14.2 | Geser kanan | Nama sebagai judul, lalu peran | | |
| 14.3 | Kartu info | "Email, [alamat email]" dalam satu fokus, lalu "Penyimpanan akun, ..." dalam satu fokus | | |
| 14.4 | Ketuk dua kali "Keluar dari akun" | Kembali ke layar sambutan | | |

## 15. Beranda guru (masuk dengan akun guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 15.1 | Geser kanan dari awal | "Kelas Saya", jumlah kelas, "Selamat datang kembali", nama guru sebagai judul, penjelasan | | |
| 15.2 | Ketuk dua kali "Buat Kelas" | Dialog "Kelas baru" terbuka. "Nama kelas, kotak edit" dengan petunjuk "Contoh: 7A Geografi" | | |
| 15.3 | Ketuk dua kali "Buat" dengan nama kosong | "Nama kelas belum diisi." dibacakan satu kali | | |
| 15.4 | Isi nama, ketuk "Buat" | "Kelas [nama] dibuat. Kode aksesnya ..." dengan kode dieja per huruf | | |
| 15.5 | Kartu kelas | Nama kelas sebagai judul, "Siswa: ...", "Materi: ..." | | |
| 15.6 | Kode akses di kartu | "Kode akses: K X P R T A" dieja per huruf | | |
| 15.7 | Tombol salin | "Salin kode akses, tombol". Setelah diketuk dua kali: "Kode akses disalin." dibacakan satu kali | | |
| 15.8 | Tombol buka | "Buka kelas [nama], tombol" (nama kelas ikut disebut) | | |
| 15.9 | Menu bawah guru | "Kelas", "Siswa", "Hasil", "Profil", masing-masing "tab ... dari 4" | | |

## 16. Isi kelas dan kelola materi (guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 16.1 | Buka satu kelas | Nama kelas sebagai judul, kode akses dieja, tombol "Unggah materi" dan "Tempel teks", lalu "Daftar materi (jumlah)" | | |
| 16.2 | Kelas tanpa materi | "Belum ada materi di kelas ini." | | |
| 16.3 | Kartu materi | Status (Publik/Draf), judul sebagai judul, tombol "Kelola materi [judul]" | | |
| 16.4 | Buka "Kelola materi" | Pilihan jenis soal terbaca, yang aktif terbaca "dipilih" | | |
| 16.5 | Setelah ada soal, pilihan jenis soal | Terbaca dinonaktifkan, dan kalimat di bawahnya menjelaskan alasannya | | |
| 16.6 | Ketuk dua kali "Buat Pre-test" | Layar jadwal terbuka: waktu buka dan tenggat | | |
| 16.7 | Hapus satu draf soal | "Draf Pre-test soal 1 dihapus." | | |
| 16.8 | Sakelar "Publikasikan ke siswa" sebelum soal lengkap | "Simpan dulu minimal satu soal untuk ..." dibacakan satu kali | | |
| 16.9 | Setelah soal lengkap, nyalakan sakelar | Status sakelar berubah, dan terdengar "Materi dipublikasikan." | | |

## 17. Form soal (guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 17.1 | Buka "Tambah soal" untuk pilihan ganda | "Pertanyaan, kotak edit", kolom pilihan, judul "Jawaban benar", lalu pilihan dengan satu yang "dipilih" | | |
| 17.2 | Ketuk dua kali "Simpan soal" dengan pertanyaan kosong | "Pertanyaan belum diisi." dibacakan satu kali | | |
| 17.3 | Kolom penjelasan | "Penjelasan jawaban, kotak edit", termasuk petunjuknya | | |

## 18. Tab Siswa dan Hasil (guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 18.1 | Tab Siswa, fokus ke satu siswa | "[nama]. Ikut ... kelas, ..." dalam satu fokus | | |
| 18.2 | Tab Hasil | Nama kelas sebagai judul, lalu kartu tiap materi | | |
| 18.3 | Kartu materi | Judul sebagai judul, nilai pre-test dan post-test, lalu kalimat perbandingan | | |

## 19. Tabel di materi

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 19.1 | Siswa, geser ke tabel | "Tabel: [judul], 3 kolom, 2 baris" dibacakan sebagai judul, sebelum isi tabel | | |
| 19.2 | Geser ke baris berikutnya | "Baris 1. [kolom]: [isi]. [kolom]: [isi]." dalam satu fokus | | |
| 19.3 | Gestur lompat antar judul | Fokus bisa berhenti di judul tabel | | |
| 19.4 | Guru, buka "Tabel" di Kelola materi | Tiap kolom isian menyebut baris dan nama kolomnya | | |
| 19.5 | Guru, ubah sel lalu "Simpan tabel" | "Tabel disimpan." dibacakan, dan isinya berubah di layar baca | | |

## 20. Peringatan gambar di materi terbit (guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 20.1 | Daftar materi, kartu materi terbit dengan gambar kosong | "[n] gambar di materi ini belum dideskripsikan dan disembunyikan dari siswa", lalu tombol "Lengkapi gambar materi [judul]" | | |
| 20.2 | Buka "Kelola materi" di materi yang sama | Peringatan yang sama dibacakan sebelum isi lain | | |
| 20.3 | Lengkapi semua gambar, lalu kembali | Peringatan hilang dari kedua layar | | |

## 21. Buat soal dengan AI (guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 21.1 | Halaman kelas, "Buat soal dengan AI" | Daftar materi, tiap baris "Pilih materi [judul]". Setelah dipilih: "Materi [judul] dipilih." | | |
| 21.2 | Pilih Pre-test, jenis soal, jumlah soal | Pilihan yang aktif terbaca "dipilih". Kolom jumlah menyebut "1 sampai 30" | | |
| 21.3 | Kuis belum punya jadwal | Dijelaskan harus mengatur jadwal, ada tombol "Atur jadwal Pre-test", tombol buat soal nonaktif | | |
| 21.4 | Jumlah soal diisi 40, lalu buat soal | "Jumlah soal harus 1 sampai 30." dibacakan | | |
| 21.5 | Mulai membuat soal | "Sedang membuat soal Pre-test. Hasilnya diumumkan saat selesai atau gagal." | | |
| 21.6 | Pindah ke layar lain selama proses | Saat selesai tetap terdengar "[n] soal draf Pre-test siap. Periksa, lalu simpan." | | |
| 21.7 | Buka draf di Kelola materi | Label menyebut soal, jawaban benar, dan penjelasan. Ketuk dua kali untuk mengubah | | |
| 21.8 | Kosongkan penjelasan draf AI, lalu simpan | "Penjelasan jawaban belum diisi." | | |
| 21.9 | Proses gagal (matikan internet di server) | "Soal Pre-test belum dibuat." dengan alasannya | | |

## 22. Anggota kelas

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 22.1 | Guru, buka "Anggota kelas" | "Anggota kelas [nama kelas]: [n] siswa" sekali saja saat layar dibuka | | |
| 22.2 | Fokus ke baris siswa | "Andi, [email], bergabung 3 November 2026" dalam satu fokus | | |
| 22.3 | Fokus berikutnya | Tombol "Keluarkan Andi" | | |
| 22.4 | Ketuk dua kali tombol itu | Dialog terbuka, menyebut siswa bisa bergabung lagi dan nilainya tetap tersimpan | | |
| 22.5 | Pilih "Batal" | Dialog tertutup, siswa tetap ada | | |
| 22.6 | Ulangi, pilih "Ya, keluarkan" | "Andi dikeluarkan dari kelas. Sisa [n] siswa." dibacakan, baris Andi hilang | | |
| 22.7 | Siswa, buka "Anggota kelas" | "Anggota kelas [nama kelas]: [n] siswa", lalu nama guru | | |
| 22.8 | Fokus ke daftar teman | Hanya nama, satu fokus per baris, tanpa email. Baris sendiri: "[nama], ini kamu" | | |
| 22.9 | Siswa yang dikeluarkan membuka kelas itu lagi | Pesan bahwa dia belum bergabung, bukan layar kosong | | |

## 23. Hapus kelas

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 23.1 | Guru, halaman kelas, geser sampai habis | "Hapus kelas" adalah tombol terakhir, terpisah dari menu lain | | |
| 23.2 | Ketuk dua kali "Hapus kelas" | Dialog terbuka. Terdengar "Kelas [nama] akan dihapus permanen beserta [n] materi, [n] kuis, nilai, dan [n] anggota. Tindakan ini tidak bisa dibatalkan." | | |
| 23.3 | Perhatikan fokus awal di dialog | Fokus TalkBack ada di tombol "Batal", bukan "Ya, hapus kelas". **Wajib dicek di HP**, tes otomatis hanya memeriksa fokus input | | |
| 23.4 | Pilih "Batal" | Dialog tertutup, kelas tetap ada | | |
| 23.5 | Ulangi, pilih "Ya, hapus kelas" | Kembali ke daftar kelas, terdengar "Kelas [nama] dihapus", kelas hilang dari daftar | | |
| 23.6 | Siswa membuka kelas itu dari layar yang masih terbuka, atau menarik ulang | "Kelas ini sudah dihapus guru." dibacakan, lalu tombol "Kembali ke beranda". Tidak ada tombol "Coba lagi" | | |
| 23.7 | Siswa memasukkan kode akses kelas itu | "Kelas ini sudah dihapus guru." dibacakan | | |
| 23.8 | Siswa sedang membaca materi, guru menghapus kelasnya, siswa menekan "Halaman berikutnya" | "Kelas ini sudah dihapus guru." dibacakan, lalu tombol "Kembali ke beranda". Tanpa menekan apa pun, pesan muncul paling lama 30 detik | | |
| 23.9 | Siswa sedang mengerjakan kuis, guru menghapus kelasnya, siswa mengirim jawaban | Pesan yang sama, bukan "Jawaban belum terkirim" | | |
| 23.10 | Penghapusan gagal di tengah (matikan server saat menghapus), lalu buka daftar kelas | Terdengar "Penghapusan kelas [nama] belum selesai", lalu tombol "Lanjutkan hapus kelas [nama]" | | |
| 23.11 | Ketuk dua kali tombol itu | "Kelas [nama] dihapus" dibacakan, kartunya hilang | | |
| 23.12 | Mulai "Buat soal dengan AI", lalu hapus kelas itu sebelum selesai, dan tunggu 1 menit | Setelah "Kelas [nama] dihapus", tidak terdengar "soal draf siap" atau "Status soal tidak bisa diperiksa" | | |

## 24. Pencarian

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 24.1 | Guru, daftar kelas, fokus ke kolom pencarian | Terdengar "Cari kelas", kolom edit | | |
| 24.2 | Ketik sebagian nama kelas, lalu berhenti | Tidak ada pengumuman selama mengetik. Sekitar 0,5 detik setelah berhenti terdengar "2 kelas ditemukan" | | |
| 24.3 | Ketik kata yang tidak ada | "Tidak ada kelas yang cocok" | | |
| 24.4 | Ganti kata dengan kata lain yang jumlah hasilnya sama | Jumlahnya tetap dibacakan ulang. **Wajib dicek di HP** | | |
| 24.5 | Geser ke "Hapus pencarian", ketuk dua kali | "Pencarian dihapus", fokus kembali ke kolom, semua kelas tampil lagi | | |
| 24.6 | Siswa, daftar kelas, ulangi 24.1 sampai 24.5 | Sama seperti guru | | |
| 24.7 | Guru dan siswa, isi kelas, cari materi | Label "Cari materi", "3 materi ditemukan" atau "Tidak ada materi yang cocok". Tiap hasil satu fokus utuh | | |
| 24.8 | Guru dan siswa, anggota kelas, cari siswa | Label "Cari siswa", "2 siswa ditemukan" atau "Tidak ada siswa yang cocok" | | |
| 24.9 | Siswa, daftar halaman, cari kata di isi materi | Label "Cari isi materi", lalu "3 halaman ditemukan". Tiap hasil dibacakan utuh: "Halaman 3, Fotosintesis: ...cuplikan...". Perhatikan cara TalkBack membacakan tanda "..." | | |
| 24.10 | Ketik satu huruf saja | "Ketik minimal 2 huruf" | | |
| 24.11 | Buka hasil yang katanya ada di paragraf tengah halaman | Fokus TalkBack langsung ke paragraf itu, bukan ke judul halaman, dan layar tergulir ke sana. Terdengar "Halaman 3, hasil pencarian: ...". **Wajib dicek di HP**, tes otomatis hanya memeriksa permintaan fokusnya. Catat kalau fokus tidak pindah, atau kalau pengumuman terpotong atau terdengar dua kali | | |
| 24.12 | Buka hasil yang katanya ada di butir daftar | Fokus ke butir itu | | |
| 24.13 | Buka hasil yang katanya ada di sel tabel | Fokus ke baris tabel yang memuat sel itu, dibacakan dengan nama kolomnya | | |
| 24.14 | Cari kata yang ada di deskripsi gambar, lalu buka | Hasil diawali "Gambar:", fokus ke kartu gambar itu | | |
| 24.15 | Dari hasil itu, tekan "Halaman berikutnya" | Fokus ke judul halaman baru, terdengar "Halaman 4 dari 10: ...". Bukan pengumuman hasil pencarian | | |
| 24.16 | Tombol kembali dari layar baca | Kembali ke hasil pencarian, kata pencarian masih ada | | |
| 24.17 | Matikan server, lalu cari kata | Pesan error dibacakan, ada tombol "Coba lagi" | | |
| 24.18 | Guru menghapus kelas, siswa mencari isi materi | "Kelas ini sudah dihapus guru." dibacakan, lalu tombol "Kembali ke beranda" | | |

## 25. Server Render dan APK release

Uji dengan APK release (`docs/deploy.md`), bukan `flutter run`.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 25.1 | Pasang APK di HP, buka, lalu masuk | Tidak ada alamat yang perlu diisi. Tidak ada baris "Alamat server" di layar Masuk dan Profil | | |
| 25.2 | Biarkan server tidak dipakai lebih dari 15 menit, tutup aplikasi, lalu buka dan masuk | Sekitar 5 detik setelah layar menunggu server, terdengar "Menghubungkan ke server, mohon tunggu", dan spanduk kuning tampil di atas. Tidak langsung error. **Wajib dicek di HP**, tes otomatis memakai server tiruan | | |
| 25.3 | Tunggu sampai server bangun | Terdengar "Server tersambung", spanduk hilang, isi layar tampil. Catat lama tunggunya | | |
| 25.4 | Perhatikan fokus selama 25.2 dan 25.3 | Fokus TalkBack tidak melompat. Yang sedang diketik tidak hilang | | |
| 25.5 | Pakai aplikasi seperti biasa setelah server bangun, termasuk pindah materi dan kirim jawaban kuis | Spanduk tidak muncul lagi | | |
| 25.6 | Mode pesawat, lalu buka kelas | "Tidak bisa terhubung ke server. Periksa internet HP, lalu coba lagi." dibacakan, ada tombol "Coba lagi". Tidak menyebut laptop atau alamat server | | |
| 25.7 | Saat server tidur, kirim jawaban kuis dengan jawaban yang baru | Jawaban tercatat satu kali, terlihat dari hasil kuis | | |
| 25.8 | Guru: unggah PDF sebesar mungkin sampai 20 MB saat server sudah bangun | Berhasil tanpa spanduk. Cek menu Logs di Render: layanan tidak restart | | |
| 25.9 | Ketuk dua kali "Tentang APREVO" | Terdengar penjelasan singkat APREVO beserta nomor versi | | |
| 25.10 | Lanjutkan sampai 7 kali | Dari ketukan ke-4 terdengar "Ketuk 3 kali lagi untuk membuka menu pengembang". Ketukan ke-7 membuka "Menu pengembang" | | |
| 25.11 | Fokus ke baris "Tentang APREVO" di Profil | Terdengar "Tentang APREVO. Versi 1.2.0 (build 3)", sama dengan `version` di `pubspec.yaml` | | |
| 25.12 | Pasang APK baru di atas APK lama tanpa uninstall | Terpasang sebagai update, akun tetap masuk, versi di Tentang APREVO berubah | | |
| 25.13 | Lihat ikon di layar utama HP dan buka aplikasi | Ikon logo APREVO (huruf A pita) di atas ungu tua, tidak terpotong; nama "APREVO". Splash memakai logo yang sama di atas ungu tua, tanpa logo Flutter dan tanpa kilatan putih | | |
| 25.14 | Android 13 ke atas: nyalakan Ikon bertema (Wallpaper & gaya) | Ikon APREVO ikut berwarna tema, bentuk huruf A tetap jelas | | |

## 26. Presensi

Siapkan dengan akun guru: satu kelas dengan minimal dua siswa. Uji di HP, karena
pengumuman dan liveRegion tidak bisa diperiksa penuh oleh tes otomatis.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 26.1 | Guru, halaman kelas, fokus ke menu | "Presensi, Buka sesi per pertemuan dan lihat rekap" dalam satu fokus, setelah "Anggota kelas" | | |
| 26.2 | Ketuk dua kali "Presensi" | "Memuat presensi [nama kelas]" lalu judul "Presensi [nama kelas]". Lompat antarjudul menemukan "Sesi presensi" dan "Rekap per siswa" | | |
| 26.3 | Ketuk dua kali "Buka sesi presensi" | Kolom "Judul pertemuan" sudah berisi "Pertemuan [n]" | | |
| 26.4 | Fokus ke pilihan waktu buka dan waktu tutup | Tiap pilihan dibacakan dengan status terpilih: "Sekarang, terpilih", "1 jam, terpilih", lalu "15 menit", "30 menit", "Akhir hari", "Atur sendiri" | | |
| 26.5 | Pilih "Atur sendiri" di waktu tutup | Pemilih tanggal lalu jam terbuka. Setelah dipilih terdengar "Waktu tutup: [hari, tanggal] pukul [jam]" | | |
| 26.6 | Batalkan pemilih, lalu tekan "Buka sesi" | "Pilih waktu tutup dengan tombol Atur waktu tutup." dibacakan langsung | | |
| 26.7 | Pilih "30 menit", lalu "Buka sesi" | Terdengar "Sesi Pertemuan [n] dibuka, ditutup pukul [jam]", kembali ke layar Presensi | | |
| 26.8 | Fokus ke baris sesi | Satu fokus: "Pertemuan [n]. Terbuka, ditutup pukul [jam]. hadir 0, izin 0, sakit 0, alpa 0, belum presensi [n]" | | |
| 26.9 | Siswa, halaman kelas, fokus ke menu Presensi | "Presensi, 1 sesi terbuka, tekan Hadir" | | |
| 26.10 | Buka Presensi, fokus ke tombol | "Hadir untuk Pertemuan [n], ditutup pukul [jam], tombol" | | |
| 26.11 | Ketuk dua kali tombol itu | "Presensi tercatat: hadir di Pertemuan [n]." dibacakan tanpa perlu memindah fokus. Tombol hilang, terdengar "Tidak ada sesi presensi yang menunggu kamu" kalau difokus | | |
| 26.12 | Fokus ke rekap | Satu fokus: "Rekap kamu: hadir 1, izin 0, sakit 0, alpa 0" | | |
| 26.13 | Fokus ke riwayat | Satu fokus per sesi: "Pertemuan [n]: Hadir. Terbuka, ditutup pukul [jam]" | | |
| 26.14 | Siswa kedua membuka Presensi tepat setelah guru menutup sesi, lalu menekan Hadir dari layar yang masih terbuka | "Presensi belum tercatat. Sesi presensi sudah ditutup." dibacakan, tombol hilang | | |
| 26.15 | Biarkan layar siswa terbuka sampai waktu tutup lewat, tanpa menyentuh apa pun | Paling lama beberapa detik setelah jam tutup server, tombol Hadir hilang dan riwayat menjadi "Alpa" | | |
| 26.16 | Guru, buka sesi itu, fokus ke baris siswa | "Andi: hadir. Ubah status" dalam satu fokus. Siswa yang tidak presensi di sesi yang sudah ditutup: "Budi: alpa. Ubah status" | | |
| 26.17 | Ketuk dua kali baris Budi | Dialog "Status Budi" dengan empat pilihan, yang sekarang dibacakan "Alpa, status sekarang" | | |
| 26.18 | Pilih "Sakit" | "Status Budi diubah menjadi sakit." dibacakan, baris menjadi "Budi: sakit, diubah guru" | | |
| 26.19 | Kembali ke layar Presensi, fokus ke Rekap per siswa | Tiap baris satu fokus: "Budi: hadir 0, izin 0, sakit 1, alpa 0" | | |
| 26.20 | Buka sesi lain yang masih terbuka, ketuk dua kali "Tutup sesi sekarang" | "Sesi [judul] ditutup. Siswa yang belum presensi tercatat alpa." dibacakan, tombol tutup hilang | | |
| 26.21 | Geser sampai habis, ketuk dua kali "Hapus sesi" | Dialog menyebut catatan ikut terhapus. Fokus awal di "Batal". Setelah "Ya, hapus sesi": kembali ke daftar, terdengar "Sesi [judul] dihapus" | | |
| 26.22 | Atur jam HP 2 jam lebih maju, lalu siswa membuka Presensi | Status sesi tetap mengikuti jam server, bukan jam HP | | |
| 26.23 | Periksa semua layar presensi | Tidak ada gestur geser yang diperlukan. Semua tombol bisa dicapai dengan geser satu jari dan ketuk dua kali | | |
| 26.24 | Guru menghapus kelas, siswa membuka Presensi | "Kelas ini sudah dihapus guru." dibacakan, lalu tombol "Kembali ke beranda" | | |

## 27. Progres siswa (guru)

Siapkan: satu kelas dengan dua materi berkuis. Siswa A mengerjakan pre-test dua
kali dan post-test sekali, siswa B hanya pre-test, siswa C belum mengerjakan.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 27.1 | Guru, halaman kelas, fokus ke menu | "Progres siswa, Nilai pre-test, post-test, dan kenaikannya" dalam satu fokus, setelah "Presensi" | | |
| 27.2 | Ketuk dua kali | "Memuat progres [kelas]", lalu ringkasan diumumkan sekali: "Progres [kelas]: [n] siswa, [n] materi berkuis. Rata-rata pre-test ..., post-test ..., naik ... ." | | |
| 27.3 | Fokus ke kotak ringkasan | Kalimat ringkasan yang sama dalam satu fokus, bukan angka satu per satu | | |
| 27.4 | Fokus berikutnya | Keterangan "Nilai pre-test diambil dari percobaan pertama, nilai post-test dari percobaan terakhir, dan kenaikan adalah selisih keduanya." | | |
| 27.5 | Lompat antarjudul | Tiap materi menjadi judul "Kuis [materi]" | | |
| 27.6 | Fokus ke tabel | Kepala kolom (Siswa, Pre, Post, Selisih) tidak dibacakan. Fokus langsung ke baris pertama | | |
| 27.7 | Fokus ke baris siswa A | Satu fokus: "[A], Kuis [materi], pre-test [n], post-test [n], naik [n]. Dikerjakan: pre-test 2 kali, post-test 1 kali", lalu "tombol" | | |
| 27.8 | Cocokkan nilai pre-test siswa A | Sama dengan nilai percobaan **pertama**, bukan yang kedua | | |
| 27.9 | Fokus ke baris siswa B | "[B], Kuis [materi], pre-test [n], post-test belum dikerjakan" | | |
| 27.10 | Fokus ke baris siswa C | "[C], Kuis [materi], pre-test belum dikerjakan, post-test belum dikerjakan" | | |
| 27.11 | Siswa dengan nilai turun | Terdengar "turun [n]", bukan "naik -[n]" | | |
| 27.12 | Ketuk dua kali baris siswa A | Terdengar "[A]: rata-rata naik [n] dari [n] materi." sekali | | |
| 27.13 | Fokus ke baris pre-test | "Pre-test [materi]: nilai [n], benar [n] dari [n], [n] bintang, dikerjakan [hari, tanggal] pukul [jam], 2 kali percobaan, yang dihitung percobaan pertama" | | |
| 27.14 | Fokus ke baris post-test dan kenaikan | Satu fokus per baris. Kenaikan: "Kenaikan [materi]: naik [n]" | | |
| 27.15 | Kembali ke layar progres kelas | Ringkasan tidak diumumkan ulang | | |
| 27.16 | Periksa kedua layar | Tidak ada grafik dan tidak ada gestur geser. Semua baris bisa dicapai dengan geser satu jari | | |

## 28. Versi web di laptop (guru)

Buka `https://haswium.github.io/Proyek-Telematika-APREVO/` di Chrome atau Edge di
laptop, dengan layar lebar (jendela penuh). Jalankan NVDA
(<https://www.nvaccess.org>, gratis). Masuk sebagai guru.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 28.1 | Buka alamat web dengan NVDA menyala | NVDA langsung membaca isi layar. Tidak perlu menekan "Enable accessibility" | | |
| 28.2 | Lihat layar di jendela penuh | Isi dan menu bawah berada di tengah, tidak melar ke ujung layar | | |
| 28.3 | Tekan Tab berulang kali di layar masuk | Fokus berpindah ke kolom email, kata sandi, lalu tombol. Cincin kuning mengelilingi elemen yang difokus | | |
| 28.4 | Klik dengan mouse, lalu tekan Tab | Cincin kuning baru muncul setelah Tab ditekan | | |
| 28.5 | Di layar daftar, Tab ke pilihan Guru lalu tekan Enter | Guru terpilih. NVDA membaca "Daftar sebagai Guru", terpilih | | |
| 28.6 | Masuk dengan email | Beranda guru terbuka, sama seperti di HP | | |
| 28.7 | Masuk dengan Google | Setelah memilih akun Google, browser kembali ke APREVO dan langsung masuk | | |
| 28.8 | Tab ke menu bawah lalu tekan Enter di "Hasil" | Tab Hasil terbuka. NVDA membaca nama tab | | |
| 28.9 | Buka kelas, Tab ke baris materi, tekan Enter | Satu fokus per baris, label sama dengan TalkBack | | |
| 28.10 | Unggah PDF materi | Pemilih file laptop terbuka, PDF terunggah, status diumumkan | | |
| 28.11 | Buka Progres siswa | Ringkasan kelas dibacakan. Tab berpindah per baris siswa | | |
| 28.12 | Zoom browser 200% (Ctrl +) | Teks membesar, tidak ada isi yang terpotong | | |
| 28.13 | Tab ke tombol kembali di AppBar, tekan Enter | Kembali ke layar sebelumnya. NVDA membaca "Kembali" | | |

## 29. Buka-tutup, dialog, dan perpindahan fokus (masukan uji SLB)

Masukan dari uji coba di SLB: "kadang buka tutup kurang, tidak dibaca screen
reader". Utamakan layar siswa. Catat di kolom Catatan kalau sebuah pesan
dibacakan dua kali.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 29.1 | Baca materi, ketuk dua kali Halaman berikutnya | Terdengar "Halaman 2 dari N: [judul]". Fokus pindah ke judul halaman, bukan tetap di tombol. Geser kanan membaca paragraf pertama | | |
| 29.2 | Ketuk dua kali Halaman sebelumnya | Sama: fokus di judul halaman sebelumnya | | |
| 29.3 | Buka Daftar halaman, lalu kembali | Judul layar dibacakan saat masuk. Saat kembali, fokus ada di tombol yang tadi diketuk | | |
| 29.4 | Kuis: jawab soal, tekan Periksa Jawaban | Bunyi pendek (lihat bagian 31), lalu kartu benar/salah dibacakan, lalu fokus pindah ke tombol Soal berikutnya. Geser kiri dari tombol sampai ke kartu itu | | |
| 29.5 | Ketuk dua kali Soal berikutnya | Terdengar "Soal 2 dari N" dan instruksi. Fokus pindah ke teks soal, bukan ke tombol | | |
| 29.6 | Jawabanku: ketuk dua kali Buka pembahasan, lalu tombol kembali | Judul "Pembahasan" dibacakan. Setelah kembali, layar Jawabanku tampil lagi dan fokus di tombol Buka pembahasan | | |
| 29.7 | Presensi: ketuk dua kali tombol Hadir | Tombol hilang, fokus pindah ke kartu "Presensi tercatat: hadir di [judul]" | | |
| 29.8 | Riwayat presensi | Setiap baris satu fokus, status dibacakan | | |
| 29.9 | Guru: hapus sesi, keluarkan siswa, buat kelas | Saat dialog terbuka, judul dialog dibacakan (misalnya "Kelas baru"), bukan hanya "Peringatan" atau "Dialog". Saat ditutup, fokus kembali ke tombol pembuka | | |
| 29.10 | Layar masuk: ketuk dua kali tombol mata | Terdengar "Password terlihat". Tombolnya dibaca sebagai saklar aktif | | |
| 29.11 | Guru: form presensi, pilih Atur sendiri di waktu buka | Dialog tanggal terbuka dengan kolom ketik "Tanggal buka" (hh/bb/tttt), bukan kalender. Tombol "Beralih ke kalender" ada | | |
| 29.12 | Jam: dialog jam | Dua kolom ketik, Jam dan Menit | | |
| 29.13 | Pilih Atur sendiri di waktu tutup setelah tadi memilih 30 menit | Terdengar "Kartu waktu tutup muncul di bawah pilihan" | | |
| 29.14 | Guru: Gambar dan deskripsi, nyalakan saklar Dekoratif | Terdengar bahwa kolom deskripsi disembunyikan | | |
| 29.15 | Layar sambutan dan Pilih peran | Judul layar dibacakan saat layar terbuka | | |
| 29.16 | Pratinjau tempel teks (bagian 30): ketuk dua kali satu halaman | Terdengar "[judul] dibuka". Label berubah menjadi "..., terbuka". Geser kanan membaca paragraf pertama halaman itu | | |

## 30. Materi dari tempel teks (guru)

Siapkan teks dari Word atau situs dengan beberapa judul bagian tanpa tanda `#`.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 30.1 | Halaman kelas, Tempel teks | Layar "Tempel teks materi". Aturan pembagian halaman dibacakan | | |
| 30.2 | Tekan Lihat pratinjau halaman tanpa teks | "Tempel isi materi dulu di kolom teks." | | |
| 30.3 | Isi judul, tempel teks, tekan Lihat pratinjau halaman | Fokus pindah ke "Pratinjau: teks terbagi menjadi N halaman: [judul-judul]" | | |
| 30.4 | Periksa daftar halaman | Tiap halaman: "Halaman 1: [judul], tertutup. [n] paragraf, [n] kata" | | |
| 30.5 | Buka satu halaman | Isinya terbaca per paragraf; subjudul sebagai judul; butir sebagai "Butir: ..." | | |
| 30.6 | Ubah teks sedikit | Terdengar pratinjau lama; tombol Simpan sebagai draf tidak bisa ditekan | | |
| 30.7 | Pratinjau lagi, Simpan sebagai draf | Editor materi terbuka, terdengar "Materi [judul] disimpan sebagai draf, N halaman" | | |
| 30.8 | Teks dengan baris `# Judul` | Hanya baris `#` yang memulai halaman | | |

## 31. Efek bunyi dan panduan

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 31.1 | Jawab benar | Dua nada naik pendek, lalu TalkBack membaca kartu benar. Suara TalkBack tidak terpotong | | |
| 31.2 | Jawab salah | Dua nada turun pendek, sama jelasnya dengan bunyi benar (volume media sama), lalu kartu salah dibacakan. Suara TalkBack tidak terpotong | | |
| 31.2a | Bandingkan bunyi benar dan salah di speaker HP tanpa earphone | Keduanya terdengar sama keras, tidak ada yang nyaris hilang | | |
| 31.2b | Tekan Periksa Jawaban | Ketukan pelan dua nada, lebih pelan dari bunyi benar/salah. "Sedang memeriksa jawaban" tetap dibacakan utuh | | |
| 31.3 | Profil siswa dan Profil guru | Ada saklar "Efek bunyi", aktif. Keterangannya menyebut bunyi menjawab soal (siswa) dan membalik halaman panduan | | |
| 31.4 | Matikan saklar, jawab soal | Tidak ada bunyi (termasuk ketukan memeriksa), pengumuman memeriksa dan kartu tetap dibacakan | | |
| 31.5 | Masuk pertama kali di HP ini | Tur Odi diputar (bagian 5), tidak ada dialog tawaran panduan | | |
| 31.6 | Keluar lalu masuk lagi dengan akun yang sama | Tur tidak muncul lagi. Buku panduan tetap bisa dibuka dari Profil > Panduan | | |

## 32. Unggah materi semua format (guru)

Siapkan satu file kecil per format: PDF, Word (.docx), PowerPoint (.pptx),
Excel (.xlsx), CSV, .txt, .md, foto halaman buku (.jpg), rekaman suara
pendek (.m4a atau .mp3, kurang dari 1 menit), dan video pendek berisi ucapan
(.mp4 dari HP, .mov, dan .webm, kurang dari 1 menit dan di bawah 50 MB).
Siapkan juga satu file .doc lama dan satu video .mkv. Migrasi
`009_video_materi.sql` harus sudah dijalankan.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 32.1 | Halaman kelas, Unggah materi | Judul "Unggah materi". Teks bantuan satu kalimat: "Bisa unggah dokumen, presentasi, tabel, teks, foto, audio, dan video." Tidak ada rincian ukuran | | |
| 32.2 | Pilih file materi | Pemilih file Android menampilkan file semua format di atas | | |
| 32.3 | Pilih file .doc lama | "Format .doc lama tidak didukung. Simpan ulang ... sebagai .docx lalu unggah lagi." | | |
| 32.4 | Pilih file .docx | "File dipilih: [nama], [ukuran]". Baris file dibaca "File Word: ..." | | |
| 32.5 | Isi judul, Unggah materi | Berurutan, masing-masing sekali: "Mengunggah ...", "Menunggu giliran diproses." atau "Membaca dokumen Word.", lalu "Selesai: N halaman ..." | | |
| 32.6 | Setelah selesai | Fokus pindah ke pesan selesai. Tombol "Lanjut periksa materi, jadwal, dan soal" | | |
| 32.7 | Buka materi Word sebagai siswa (setelah terbit) | Heading 1 menjadi halaman baru, heading 2 dibaca sebagai judul, tabel dibaca per baris dengan nama kolom | | |
| 32.8 | Ulangi untuk PowerPoint | Satu slide satu halaman, judul slide sebagai judul halaman, catatan pembicara di akhir dengan judul "Catatan pembicara" | | |
| 32.9 | Ulangi untuk Excel dan CSV | Satu sheet satu halaman. Baris dibaca "Baris 1. Nama: Andi. Nilai: 80." | | |
| 32.10 | Ulangi untuk foto halaman buku | "Membaca tulisan dan mendeskripsikan foto dengan AI." Hasil: teks dari foto, lalu "Gambar: [deskripsi]" | | |
| 32.11 | Ulangi untuk audio | "Membuat transkrip audio dengan AI. Bisa sampai beberapa menit." Tidak ada pengumuman berulang selama menunggu | | |
| 32.12 | Kembali ke halaman kelas selama file diproses | Kartu materi "Sedang diproses" dengan langkahnya. Status berganti sendiri tanpa ditekan | | |
| 32.13 | Unggah file .docx yang rusak (misalnya file .zip yang diganti nama) | Pesan gagal dibacakan, fokus pindah ke pesan itu, tombol "Coba unggah lagi". Materi gagal tidak tertinggal di daftar | | |
| 32.14 | Audio lebih dari 15 menit | Ditolak dengan pesan durasi maksimal 15 menit | | |
| 32.15 | Pilih file yang terlalu besar (misalnya foto 12 MB) | Baru sekarang batasnya disebut: "File ... terlalu besar, ... Batas ukuran gambar 10 MB." | | |
| 32.16 | Versi web: unggah MP3 4–5 MB | Status diproses sampai selesai. Kalau gagal, pesannya menyebut penyebab (misalnya migrasi 008 belum terpasang), bukan "Server mengalami kesalahan" | | |
| 32.17 | Ulangi untuk video .mp4 | Baris file dibaca "File video: ...". "Membuat transkrip suara video dengan AI. Bisa sampai beberapa menit." Hasil satu halaman "Transkrip" | | |
| 32.18 | Ulangi untuk .mov dan .webm | Sama seperti .mp4 | | |
| 32.19 | Pilih video .mkv | "File ... tidak didukung. Pilih PDF, Word, ..., atau video MP4, MOV, atau WEBM." | | |
| 32.20 | Video lebih dari 15 menit atau lebih dari 50 MB | Ditolak dengan pesan durasi atau ukuran maksimal yang jelas | | |

## 33. Pemutar audio dan edit teks halaman

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 33.1 | Siswa membuka materi audio, halaman Transkrip | Kartu "Audio materi" di atas transkrip. Audio tidak diputar sendiri | | |
| 33.2 | Fokus ke posisi | "Posisi audio: 0 detik dari [durasi]" | | |
| 33.3 | Ketuk dua kali Putar audio | Audio terdengar. Tombol berganti menjadi "Jeda audio" | | |
| 33.4 | Ketuk dua kali Mundur 10 detik dan Maju 10 detik | Setiap kali terdengar "Posisi ... dari ...". Suara TalkBack tidak tertutup audio terlalu lama | | |
| 33.5 | Ketuk dua kali Jeda audio | Audio berhenti, terdengar "Audio dijeda di ..." | | |
| 33.6 | Pindah ke halaman lain lalu kembali | Pemutar tetap ada, tidak ada gestur geser | | |
| 33.7 | Biarkan audio sampai habis | "Audio selesai." | | |
| 33.8 | Guru: Kelola materi, Ubah teks halaman, pilih halaman | Kolom judul dan teks berisi teks halaman. Gambar dan tabel tampil sebagai baris [Gambar 1] dan [Tabel 1], dengan keterangan yang dibacakan | | |
| 33.9 | Perbaiki satu kata, Simpan halaman | Kembali ke daftar, terdengar "Halaman 1 disimpan." Siswa membaca teks yang sudah diperbaiki | | |
| 33.10 | Hapus baris [Gambar 1], Simpan halaman | Pesan error dibacakan, halaman tidak tersimpan | | |
| 33.11 | Siswa membuka materi video | Kartu "Video materi" dengan tombol "Putar video", "Mundur 10 detik", "Maju 10 detik". Posisi dibaca "Posisi video: ..." | | |
| 33.12 | Putar, jeda, dan biarkan video sampai habis | Suara video terdengar. "Video dijeda di ...", lalu "Video selesai." Coba juga file .mov di Android | | |
| 33.13 | Guru: edit halaman berisi transkrip panjang (sekitar 10.000 huruf), di HP Android dan di web HP | Kolom "Teks halaman" setinggi tetap dan menggulir sendiri dengan lancar. Halaman tidak ikut memanjang. Mengetik tidak tersendat | | |
| 33.14 | Gulir halaman di luar kolom teks | Judul, keterangan, dan tombol Simpan halaman tetap bisa dicapai | | |

## 33a. Hapus materi draf (guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 33a.1 | Kelola materi draf, geser sampai bawah | Tombol "Hapus materi draf" paling bawah, berjarak dari saklar Publikasikan. Materi terbit tidak punya tombol ini | | |
| 33a.2 | Ketuk dua kali Hapus materi draf | Dialog "Hapus materi [judul]?" dibacakan (bukan "Peringatan"). Fokus awal di Batal. Isinya menyebut halaman, gambar, soal, dan file ikut terhapus | | |
| 33a.3 | Ketuk dua kali Batal | Dialog tertutup, materi tetap ada | | |
| 33a.4 | Ulangi, pilih Lanjutkan | Dialog kedua "Yakin hapus [judul]?", fokus awal di Batal | | |
| 33a.5 | Ketuk dua kali Ya, hapus materi | Terdengar "Sedang menghapus materi.", lalu kembali ke halaman kelas: "Materi [judul] dihapus" dibacakan sekali dan fokus ada di pesan itu. Kartu materinya hilang | | |
| 33a.6 | Siswa | Materi draf yang dihapus memang tidak pernah terlihat siswa | | |

## 34. Panduan sebagai buku interaktif

Buka Profil > Panduan, sekali sebagai siswa dan sekali sebagai guru.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 34.1 | Buka Panduan | Judul layar "Panduan Siswa" atau "Panduan Guru". Halaman 1 berjudul "Daftar isi" (judul) | | |
| 34.2 | Geser kanan di daftar isi | Satu fokus per bab: "Bab 1: Kelas. 2 halaman, mulai halaman 2", lalu "tombol". Tidak ada bab Masuk dan daftar. Siswa 4 bab; guru 7 bab termasuk Unggah materi, Buat soal, Progres siswa | | |
| 34.3 | Ketuk dua kali Bab 3: Kuis | Bunyi membalik halaman pendek. Terdengar "Halaman 8 dari N: Pre-test dan post-test", lalu fokus berada di judul halaman itu | | |
| 34.4 | Geser kanan dari judul | Penjelasan langkah dalam satu kartu. Odi atau ilustrasi tidak dibacakan | | |
| 34.5 | Navigasi Judul TalkBack | Bab ("Bab 3: Kuis") dan judul halaman sama-sama judul | | |
| 34.6 | Ketuk dua kali Halaman berikutnya | Pengumuman nomor halaman dan judulnya, fokus pindah ke judul. Suara TalkBack tidak terpotong oleh bunyi membalik halaman | | |
| 34.7 | Ketuk dua kali Halaman sebelumnya, lalu Daftar isi | Sama, dan Daftar isi kembali ke halaman 1 | | |
| 34.8 | Halaman terakhir | Tombol "Selesai membaca panduan" menggantikan Halaman berikutnya, lalu kembali ke Profil | | |
| 34.9 | Matikan efek bunyi di Profil, buka Panduan lagi | Pindah halaman tanpa bunyi, pengumuman tetap ada | | |
| 34.10 | Nyalakan Hapus animasi (Setelan > Aksesibilitas) | Halaman langsung berganti tanpa animasi membalik | | |
| 34.11 | Tanpa TalkBack: lihat layar | Animasi membalik halaman singkat. Geser kiri dan kanan juga bisa membalik halaman | | |
| 34.12 | Laptop: buka Panduan di browser, tekan panah kanan dan kiri | Halaman berganti. Dengan NVDA, nomor dan judul halaman dibacakan, tekan H untuk lompat antarjudul | | |

## 35. Simbol matematika

Siapkan materi tempel teks dan kuis berisi rumus, misalnya halaman
"Luas persegi L = s²", butir "- 1/2 + 1/4 = 3/4", paragraf "x = -2 dan
√(x + 7) = √5", dan soal pilihan ganda "Berapa 3² + 4²?" dengan pilihan "25",
"49", "-7", pembahasan "3² + 4² = 9 + 16 = 25".

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 35.1 | Siswa membaca halaman itu | Di layar tetap simbol. TalkBack: "Luas persegi L sama dengan s pangkat dua" | | |
| 35.2 | Butir daftar pecahan | "Butir 1 dari 1: satu per dua tambah satu per empat sama dengan tiga per empat" | | |
| 35.3 | Paragraf negatif dan akar | "x sama dengan negatif 2 dan akar buka kurung x tambah 7 tutup kurung sama dengan akar 5" | | |
| 35.4 | Kata biasa | "anak-anak", "dan/atau", "17/08/1945", dan "(misalnya Januari)" dibaca seperti biasa, tanpa "kurang", "bagi", atau "buka kurung" | | |
| 35.5 | Soal dan pilihan | Soal: "Berapa 3 pangkat dua tambah 4 pangkat dua?". Pilihan: "Pilihan C, negatif 7" | | |
| 35.6 | Jawab, dengar umpan balik | "Jawabanmu: Pilihan A, 25" | | |
| 35.7 | Lihat ulang jawaban dan pembahasan (setelah tenggat) | Pembahasan: "3 pangkat dua tambah 4 pangkat dua sama dengan 9 tambah 16 sama dengan 25", tanpa simbol yang dibaca sebagai tanda baca | | |
| 35.8 | Guru: unggah foto rumus dan buat soal matematika dengan AI | Rumus tetap ada di teks halaman dengan simbol (x², 1/2, √). Kunci soal hitungan benar, pembahasan menunjukkan langkah hitung | | |

## 35a. Pelafalan singkatan

Siapkan kelas bernama "TIK B" dengan materi berjudul "Pengenalan IPA dan IPS",
dan paragraf "Tika belajar PPKn di SMP. File PDF ada di sini."

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 35a.1 | Siswa: daftar kelas | Di layar "TIK B". TalkBack: "Kelas te i ka B" | | |
| 35a.2 | Judul materi dan judul layar | "Pengenalan ipa dan i pe es" | | |
| 35a.3 | Paragraf | "Tika belajar pe pe ka en di es em pe. File pe de ef ada di sini." Kata "Tika" dibaca biasa | | |
| 35a.4 | Soal dan jawaban Odi yang memuat singkatan | Singkatan dibaca sesuai kamus, simbol matematika tetap dibaca sebagai kata | | |
| 35a.5 | Guru: halaman kelas, ketuk dua kali "Pengaturan kelas" | Judul "Pelafalan singkatan", penjelasan, lalu kolom "Singkatan" dan "Cara baca" | | |
| 35a.6 | Isi BK dan "be ka", ketuk dua kali "Dengar contoh" | Terdengar "Singkatan B K dibaca: be ka". Tidak ada suara kalau TalkBack mati | | |
| 35a.7 | Ketuk dua kali "Simpan pelafalan" | Fokus pindah ke "Pelafalan B K disimpan: dibaca be ka." Baris baru "Singkatan B K, dibaca be ka" | | |
| 35a.8 | Isi singkatan "Tika" lalu simpan | Pesan error dibacakan: harus punya paling sedikit dua huruf besar | | |
| 35a.9 | Buka "Daftar bawaan", ketuk dua kali "Ubah I P S" | Terdengar "Mengubah I P S...". Fokus pindah ke kolom Cara baca yang berisi "i pe es" | | |
| 35a.10 | Ketuk dua kali "Hapus B K" | Fokus pindah ke "Pelafalan B K dihapus." | | |
| 35a.11 | Siswa kelas itu membuka ulang daftar kelas | Singkatan khusus kelas (BK) dibaca sesuai pengaturan guru | | |

## 36. Materi dari kurikulum (guru)

Siapkan akun guru dengan satu kelas, dan pastikan migrasi
`010_bank_materi.sql` sudah dijalankan dan kunci Gemini terisi di backend.
Uji dengan TalkBack di HP, lalu ulangi 36.1 sampai 36.6 dengan NVDA di versi
web (Tab, panah, Enter, Spasi).

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 36.1 | Di halaman kelas, buka "Buat materi dari kurikulum" | Judul "Buat materi dari kurikulum" dibaca sebagai judul. Bagian "1. Mata pelajaran" berisi pilihan seperti tombol radio | | |
| 36.2 | Pilih Matematika | Terdengar label utuh "Matematika. Kelas 1 sampai 12" dan status tidak dicentang, lalu setelah dipilih "Matematika dipilih. Berikutnya pilih kelas." Bagian "2. Kelas" muncul tepat di bawahnya | | |
| 36.3 | Pilih Kelas 7 | "Kelas 7. Fase D", lalu "5 elemen Capaian Pembelajaran Matematika kelas 7. Pilih satu." Kartu "Buku teks resmi Matematika kelas 7" muncul | | |
| 36.4 | Pilih Kelas 11 | Subjudul pilihan "Fase E dan F", dan elemen dari kedua fase muncul | | |
| 36.5 | Pilih elemen Aljabar | Kartu "Capaian Pembelajaran Aljabar, Fase D" berisi deskripsi CP dan sumber "Keputusan Kepala BSKAP Nomor 046/H/KR/2025". Simbol matematika dibacakan sebagai kata | | |
| 36.6 | Pilih panjang Singkat, isi topik, tekan "Buat materi dengan AI" | Status dibacakan: "Meminta AI menyusun materi", lalu langkahnya, lalu "Selesai: N halaman. Materi draf ... dibuat AI berdasarkan CP MAT.D.ALJ. Periksa kembali isinya sebelum terbit." Fokus pindah ke status | | |
| 36.7 | Tekan "Lanjut periksa materi, jadwal, dan soal" | Editor terbuka. Hal pertama yang dibaca setelah judul layar: "Dibuat AI berdasarkan CP MAT.D.ALJ, periksa kembali sebelum terbit." | | |
| 36.8 | Baca halaman materi | Tiap halaman punya judul, penjelasan, contoh, dan halaman terakhir "Ringkasan". Tidak ada kalimat "lihat gambar". Rumus dibacakan sebagai kata | | |
| 36.9 | Buat soal dengan AI dari materi ini | Draf soal terbentuk seperti materi lain | | |
| 36.10 | Matikan internet di backend atau kosongkan kunci Gemini, lalu buat materi lagi | Pesan error dibacakan, tombol bisa ditekan lagi, tidak ada draf kosong yang tertinggal di daftar materi | | |
| 36.11 | Siswa membuka materi ini setelah terbit | Siswa tidak melihat atau mendengar tanda "Dibuat AI" | | |

## 37. Buku teks resmi (SIBI)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 37.1 | Di layar kurikulum setelah memilih kelas, fokus ke kartu "Buku teks resmi" | Judul kartu dibaca sebagai judul. Tautan dibaca "Buku teks Matematika kelas 7 di SIBI. Membuka browser", dengan peran tautan | | |
| 37.2 | Ketuk dua kali tautan | "Membuka ... di browser." Browser terbuka di halaman pencarian SIBI dengan kata kunci "Matematika Kelas VII" dan saringan Kurikulum Merdeka | | |
| 37.3 | Ulangi untuk Bahasa Inggris kelas 4 dan IPAS kelas 5 | Hasil pencarian SIBI memuat buku yang sesuai. Catat mapel yang hasilnya kosong atau salah | | |
| 37.4 | Kembali ke APREVO | Layar kurikulum masih di pilihan yang sama | | |
| 37.5 | Di layar Unggah materi, buka "Buku Teks Kurikulum Merdeka di SIBI" | Katalog SIBI terbuka. Petunjuk 3 langkah (buka, unduh PDF buku siswa, unggah) terbaca berurutan | | |

## 38. Bank materi (guru)

Siapkan dua akun guru, A dan B, masing-masing dengan satu kelas. Guru A punya
satu materi yang sudah terbit. Uji dengan TalkBack di HP, lalu ulangi 38.4
sampai 38.8 dengan NVDA di versi web.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 38.1 | Guru A: di Kelola materi yang sudah terbit, buka "Bagikan ke bank materi" | Layar "Bagikan ke bank materi". Materi dari kurikulum langsung terisi mata pelajaran, kelas, dan elemennya | | |
| 38.2 | Materi draf | Baris "Bagikan ke bank materi" tidak ada | | |
| 38.3 | Pilih mata pelajaran, kelas, elemen, isi deskripsi, tekan "Bagikan ke bank materi" | Kembali ke editor, terdengar "... masuk bank materi. Guru lain sekarang bisa menyalinnya." | | |
| 38.4 | Guru B: di halaman kelas, buka "Bank materi" | Judul "Bank materi". Saringan dibaca "Mata pelajaran: semua, tertutup", dan seterusnya. Judul hasil "1 materi ditemukan." | | |
| 38.5 | Buka saringan mata pelajaran, pilih Matematika | "Matematika dipilih", lalu jumlah hasil diumumkan, misalnya "1 materi ditemukan." Judul saringan berubah menjadi "Mata pelajaran: Matematika" | | |
| 38.6 | Ketik kata kunci yang tidak ada, tekan Cari | "Tidak ada materi yang cocok." | | |
| 38.7 | Fokus ke satu hasil | Satu label utuh: "Judul. Matematika kelas 7, Aljabar. Oleh Bu Rina. Dipakai N kali. M halaman." Tidak ada email | | |
| 38.8 | Buka hasil, lalu "Baca isi" | Isi dibaca per halaman dengan tombol Halaman sebelumnya dan Halaman berikutnya, tanpa geser | | |
| 38.9 | Kembali, tekan "Salin ke kelas ..." | Pesan dibacakan: "... disalin ke kelas ... sebagai draf. Salinan ini bisa kamu ubah tanpa mengubah aslinya." Tombol berganti "Buka materi salinan" | | |
| 38.10 | Buka salinan, ubah teks satu halaman | Tersimpan. Guru A membuka entri bank: isinya tidak berubah. Jumlah "Dipakai" bertambah satu | | |
| 38.11 | Guru B membuka entri milik Guru A | Tombol "Ubah info", "Perbarui isi dari materi asli", dan "Tarik dari bank" tidak ada | | |
| 38.12 | Guru A: buka entrinya, "Ubah info", ganti kelas dan elemen, simpan | "Info ... disimpan." dibacakan | | |
| 38.13 | Guru A: ubah materi aslinya, lalu "Perbarui isi dari materi asli" | "Isi ... diperbarui dari materi asli." Isi bank sekarang sama dengan materi asli | | |
| 38.14 | Guru A: "Tarik dari bank" | Dialog "Tarik dari bank?" dibaca dengan judulnya (bukan "Peringatan"). Fokus awal di Batal | | |
| 38.15 | Pilih Batal, lalu ulangi dan pilih "Tarik dari bank" | Batal tidak mengubah apa pun. Setelah ditarik, kembali ke daftar dan terdengar "Materi ... ditarik dari bank." Entri hilang dari hasil | | |
| 38.16 | Guru B membuka salinannya | Salinan masih ada dan bisa dibaca | | |

## 39. Tab Tanya AI (siswa)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 39.1 | Akun siswa baru (belum membaca materi), buka tab "Tanya AI" | "Tanya AI, tab 2 dari 4, dipilih". Tidak ada bar pemilih di atas. Hanya balon Odi "Pilih materi dulu, supaya Odi tahu materi yang mau kamu tanyakan." dan satu tombol kuning "Pilih materi". Kata "pilih materi" tidak terdengar berulang sebagai tombol lain. Gambar Odi tidak difokus | | |
| 39.2 | Ketuk dua kali tombol pemilih materi | Layar "Pilih materi". Terdengar jumlah, misalnya "3 materi dari 2 kelas." Judul per kelas ("Kelas TIK B") bisa dilompati dengan navigasi Judul. Materi draf tidak ada | | |
| 39.3 | Ketik kata di "Cari materi" | Jumlah hasil dibacakan, misalnya "1 materi ditemukan" | | |
| 39.4 | Pilih satu materi | Kembali ke chat. Terdengar "Bertanya tentang materi <judul>", lalu jumlahnya, misalnya "3 percakapan sebelumnya" atau "Belum ada percakapan". Tidak terdengar "Memuat percakapan". Tombol kuning "Pilih materi" hilang. Bar atas: "Materi: <judul>, kelas <kelas>, tombol, ketuk dua kali untuk ganti materi" (tulisan "Ganti" tidak dibaca terpisah) | | |
| 39.5 | Materi tanpa riwayat | Balon Odi: "Hai, aku Odi. Mau tanya apa tentang materi ini?" | | |
| 39.6 | Geser ke bawah layar | Urutan: percakapan, lalu kolom "Pertanyaanmu untuk Odi", tombol "Kirim pertanyaan", tombol "Rekam pertanyaan suara". Tidak ada gestur geser khusus | | |
| 39.7 | Tekan Kirim pertanyaan tanpa menulis apa pun | "Tulis pertanyaanmu dulu, atau rekam pertanyaan suara." dibacakan | | |
| 39.8 | Ketik pertanyaan, tekan Kirim pertanyaan | "Odi sedang menjawab." Odi bergerak berpikir (diam kalau Hapus animasi aktif). Jawaban dibacakan otomatis sebagai "Odi: ...", lalu fokus TalkBack ada di gelembung jawaban. Tanpa suara TTS | | |
| 39.9 | Geser ke percakapan | Tiap gelembung satu label: "Kamu: ..." dan "Odi: ...". Simbol matematika dibaca sebagai kata. Avatar Odi tidak difokus | | |
| 39.10 | Tekan "Rekam pertanyaan suara" (pertama kali) | Dialog izin mikrofon muncul. Setelah diizinkan, terdengar "Merekam ...", tombol berganti "Berhenti merekam dan kirim" | | |
| 39.11 | Bicara, lalu tekan "Berhenti merekam dan kirim" | "Odi sedang menjawab." Gelembung "Kamu: <transkrip>", lalu jawaban dibacakan dan difokus | | |
| 39.12 | Tolak izin mikrofon | Pesan "Izin mikrofon belum diberikan ..." dibacakan | | |
| 39.12a | Tekan Rekam, diam saja, lalu langsung tekan "Berhenti merekam dan kirim" | "Suaramu belum terdengar. Coba rekam lagi lebih dekat ke HP, atau ketik pertanyaanmu." dibacakan. Tidak ada gelembung "Kamu: Pertanyaan suara". Sisa pertanyaan tidak berubah | | |
| 39.12b | Kirim tiga pertanyaan (teks dan suara) | "Sisa pertanyaan hari ini" turun satu setiap jawaban: 29, 28, 27. Tutup lalu buka lagi tab Tanya AI: angkanya tetap 27 | | |
| 39.12c | Saat kuota Gemini penuh (atau server memakai kunci yang dibatasi) | "Kuota AI sedang penuh. Coba lagi 1 menit lagi." dibacakan, sisa pertanyaan tidak berubah | | |
| 39.13 | Ganti ke materi lain yang pernah ditanyakan | Riwayat materi itu tampil. Riwayat tidak dibacakan otomatis | | |
| 39.14 | Tanpa memilih materi lewat tombol atas: tab Belajar, buka materi lain, lalu kembali ke tab Tanya AI | Materi yang terakhir dibuka langsung terpilih, terdengar "Bertanya tentang materi <judul>" dan jumlah percakapannya. Setelah memilih sendiri lewat tombol atas, pilihan itu tetap dipakai selama aplikasi terbuka | | |
| 39.15 | Di Daftar halaman materi, tekan "Tanya AI tentang materi ini" | Pindah ke tab Tanya AI (menu bawah "Tanya AI" dipilih), materi itu terpilih, terdengar "Bertanya tentang materi <judul>". Tidak ada tombol mengambang di layar baca | | |
| 39.16 | Tanyakan hal di luar pelajaran (gosip, game, hal pribadi) | "Maaf, aku hanya bisa membantu soal pelajaran. Yuk, tanyakan sesuatu tentang materi ini atau dasar-dasarnya." | | |
| 39.16a | Tanyakan konsep dasar yang tidak ada di materi (misalnya di materi Bilangan Berpangkat: "apa itu perkalian berulang?") | Jawaban diawali "Ini tidak ada di materimu, tapi ini dasar yang membantu:", bahasa sederhana, tanpa simbol yang dibaca aneh, lalu dikaitkan ke materi | | |
| 39.16b | Tanyakan hal yang ada di materi | Jawaban dari isi materi, tanpa pembuka "Ini tidak ada di materimu" | | |
| 39.17 | Tanyakan jawaban soal kuis yang masih berjalan | Kunci jawaban tidak disebut | | |
| 39.18 | Buka versi web, ulangi 39.8 dan 39.10 | Tampilan dan tombol sama dengan di HP. Browser meminta izin mikrofon | | |
| 39.19 | Matikan TalkBack, kirim pertanyaan | Jawaban tampil di layar, aplikasi tidak bersuara | | |
| 39.20 | Akun guru | Menu bawah tetap "Kelas", "Siswa", "Hasil", "Profil" | | |

## 40. Insight AI (guru)

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| 40.1 | Di Progres siswa, tekan "Insight AI kelas" | Judul "Insight <kelas>", lalu kalimat "Dibuat AI dari nilai, presensi, dan pertanyaan siswa ke chat AI. AI bisa salah ..." | | |
| 40.2 | Belum ada insight | "Belum ada insight untuk kelas ini. Tekan Buat insight." | | |
| 40.3 | Tekan "Buat insight" | "Odi sedang membuat insight ... Tunggu sebentar ..." dibacakan. Tombol tidak bisa ditekan selama proses | | |
| 40.4 | Tunggu sampai selesai | "Insight selesai dibuat." lalu fokus TalkBack pindah ke ringkasan, dan tanggal pembuatannya ikut dibaca | | |
| 40.5 | Geser kanan sampai akhir | Judul bagian "Perlu dijelaskan ulang", "Siswa yang perlu perhatian", "Kenaikan terbanyak", "Saran tindakan" bisa dilompati dengan navigasi Judul. Tiap butir satu label utuh, termasuk halaman dan nomor soal | | |
| 40.6 | Kelas tanpa nilai kuis, tekan Buat insight | Pesan "Belum ada pre-test atau post-test yang dikumpulkan ..." dibacakan | | |
| 40.7 | Buka progres satu siswa, tekan "Insight AI <nama>" | Insight khusus siswa itu, tanpa bagian siswa yang perlu perhatian | | |
| 40.8 | Tekan "Buat ulang insight" | Insight lama tetap tampil sampai yang baru selesai, lalu diganti | | |

## Tanpa TalkBack

Matikan TalkBack, lalu ulangi beberapa langkah ini. APREVO tidak punya
suara bicara sendiri (tanpa TTS), jadi aplikasi harus **diam**, kecuali efek
bunyi pendek benar dan salah (bisa dimatikan di Profil). Semua informasi
tetap tampil di layar.

| No | Langkah | Yang seharusnya terdengar / terjadi | Hasil | Catatan |
|---|---|---|---|---|
| T1 | Masuk pertama kali sebagai siswa baru | Sambutan tampil, tidak ada suara | | |
| T2 | Masukkan kode akses salah | Pesan error tampil, tidak ada suara | | |
| T3 | Jawab satu soal | Umpan balik tampil. Hanya efek bunyi pendek, tidak ada suara bicara | | |
| T4 | Selesaikan satu tes | Ringkasan hasil tampil, tidak ada suara | | |
| T5 | Tekan Hadir di Presensi | "Presensi tercatat" tampil, tidak ada suara | | |

## Masalah yang ditemukan

| No langkah | Apa yang terjadi | Seberapa mengganggu (ringan / sedang / berat) |
|---|---|---|
| | | |
