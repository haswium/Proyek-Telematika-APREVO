# Kontrak API APREVO

Dokumen ini mengikuti `backend/main.py` di branch `feat/backend-lengkap`.
Perbarui dokumen ini setiap kali endpoint berubah.

## Umum

- Base URL lokal: `http://localhost:8000`. Dokumentasi interaktif di `/docs`.
- Autentikasi: header `Authorization: Bearer <access_token>` dari Supabase Auth.
  Token tidak valid atau kedaluwarsa menghasilkan `401`.
- Peran dibaca dari tabel `public.users.role` (`teacher` atau `student`).
  Baris ini dibuat otomatis dari metadata akun saat daftar
  (`backend/migrations/006_pilih_peran.sql`). Akun tanpa peran di metadata, misalnya
  akun Google yang baru pertama kali masuk, belum punya baris sampai memanggil
  `POST /me/role`. Peran salah atau profil belum ada menghasilkan `403`.
- Error memakai format FastAPI: `{"detail": "<pesan>"}`.
- Waktu memakai ISO 8601 dengan zona waktu. Waktu tanpa zona ditolak `400`.
- CORS mengizinkan `localhost`, `127.0.0.1`, dan IP jaringan lokal (`10.x`,
  `172.16-31.x`, `192.168.x`) di port mana pun, ditambah `CORS_ORIGINS` di `.env`.

### Kelas yang dihapus

Begitu `subjects.deleted_at` terisi, semua endpoint kelas, materi, kuis, percobaan,
dan anggota menolak, walau baris anggota dan isi kelas belum terhapus. Siswa
mendapat `410 "Kelas ini sudah dihapus guru"`, guru mendapat `404`. Daftar
`GET /student/subjects`, `GET /student/materials`, dan `GET /teacher/subjects`
tidak lagi memuat isi kelas itu. Yang tetap terbuka hanya
`DELETE /teacher/subjects/{subject_id}`, untuk melanjutkan penghapusan.
Presensi ikut aturan ini (lihat bagian Presensi), dan sesi serta catatannya
ikut terhapus bersama kelas.

### Jadwal kuis

Tiap kuis punya `available_from` (waktu buka) dan `deadline_at` (waktu tutup).

| `status`      | Arti |
|---------------|------|
| `unscheduled` | Jadwal belum diisi |
| `upcoming`    | Belum dibuka |
| `open`        | Bisa dikerjakan |
| `closed`      | Tenggat lewat, pembahasan terbuka |

Membuka soal, memulai percobaan, dan menyimpan jawaban di luar jadwal ditolak
`403 "Kuis belum tersedia"` atau `403 "Deadline kuis telah lewat"`.

### Pre-test dan post-test

`quizzes.kind` bernilai `pre` atau `post`, satu masing-masing per materi.
Post-test terkunci (`403 "Kerjakan pre-test terlebih dahulu"`) sampai siswa
mengumpulkan pre-test materi yang sama. Materi tanpa pre-test tidak mengunci
post-test.

### Umpan balik jawaban

1. Saat mengerjakan: tiap jawaban hanya mendapat `is_correct`.
2. Setelah dikumpulkan: `result` menampilkan soal, jawaban siswa, dan
   `is_correct`, tanpa kunci jawaban.
3. Setelah tenggat lewat: `discussion` menambahkan jawaban benar dan
   `explanation`.

## Jenis soal

| `type`            | Kunci jawaban                            | Format jawaban siswa            |
|-------------------|------------------------------------------|---------------------------------|
| `multiple_choice` | `question_options.is_correct` (tepat 1)  | `selected_option_ids` (tepat 1) |
| `true_false`      | `questions.correct_answer`               | `boolean_value`                 |
| `text`            | `question_answers.answer` (bisa banyak)  | `text_value`                    |
| `ordering`        | `question_items.correct_order` (mulai 1) | `ordered_item_ids` (semua item) |

Isian singkat dinilai setelah dinormalisasi: spasi di awal/akhir dibuang,
huruf kecil, spasi ganda dijadikan satu.

### GET `/health`

Tanpa login dan tanpa database. Respons: `{"status": "ok"}`. Dipakai health check
Render, dan aplikasi memanggilnya saat dibuka untuk membangunkan server.

### GET `/health/db`

Tanpa login. Membaca satu baris `id` dari tabel `subjects` lewat Supabase supaya
proyek Supabase tidak di-pause karena tidak aktif. Isi baris tidak dikembalikan.
Respons: `{"status": "ok"}`, atau `503` `{"status": "error"}` kalau Supabase
gagal (jenis error ditulis ke log sebagai `HEALTH_DB_GAGAL`). Dipanggil workflow
`.github/workflows/keep-alive.yml` setiap 3 hari.

### POST `/me/role`

Perlu login, tetapi boleh dipanggil oleh akun yang belum punya baris
`public.users`. Body: `{"role": "teacher" | "student"}`. Respons:
`{"name": "...", "role": "teacher" | "student"}`.

Peran hanya tersimpan sekali. Kalau akun sudah punya peran, permintaan tetap `200`
dan respons berisi peran lama, walaupun body meminta peran lain. Peran di luar dua
nilai itu ditolak `422`.

## Endpoint pengembangan

`/test-auth`, `/test-supabase`, `/debug-auth`, `/debug-policy`, dan `/test-login` hanya aktif
kalau `ENABLE_DEBUG_ENDPOINTS=1`. Selain itu `404`. Di Render selalu `404`, walau
nilainya `1`.

| Metode | Path             | Auth | Keterangan |
|--------|------------------|------|------------|
| GET    | `/`              | -    | `{"message": "Hello World"}` |
| GET    | `/test-auth`     | ya   | `{"message", "user_id"}` |
| GET    | `/test-supabase` | -    | Satu baris `materials` |
| GET    | `/debug-auth`    | ya   | Uji RLS pada satu kuis dengan ID tetap |
| GET    | `/debug-policy`  | ya   | Uji RLS pada satu kuis dengan ID tetap |
| POST   | `/test-login`    | -    | Login dengan `TEST_LOGIN_EMAIL`/`TEST_LOGIN_PASSWORD` dari `.env`, mengembalikan `{"access_token"}` |
| POST   | `/validate-ai`   | guru | Validasi body `AIOutput`, mengembalikan `{"message", "data"}` |

## Guru

### POST `/teacher/subjects`

Body `{"name": "7A Geografi"}`. Kode akses 6 huruf kapital dibuat otomatis.
Respons: `{"message", "subject": {id, name, access_code, teacher_id, created_at}}`.

### GET `/teacher/subjects`

Respons: `{"subjects": [{id, name, access_code, created_at, student_count,
material_count, pronunciations}]}`. `pronunciations`: `[{term, reading}]`,
pelafalan singkatan khusus kelas (lihat Pelafalan singkatan), kosong kalau
migrasi 012 belum dijalankan.

`GET /teacher/subjects` juga berisi `unfinished_deletions`: `[{id, name}]`, kelas
yang penghapusannya berhenti di tengah.

### Pelafalan singkatan

Daftar bawaan ada di aplikasi (`lib/services/pronunciation.dart`). Guru
menambah atau mengubah cara baca untuk kelasnya (tabel
`subject_pronunciations`, migrasi `012_pelafalan.sql`). Hanya kata utuh yang
ditulis persis sama yang diganti di label TalkBack; teks di layar tetap.

- `GET /teacher/subjects/{subject_id}/pronunciations` →
  `{"pronunciations": [{term, reading}]}`, urut menurut singkatan.
- `PUT /teacher/subjects/{subject_id}/pronunciations` body
  `{"term": "TIK", "reading": "te i ka"}` menambah atau mengubah (kunci:
  `term`). `term`: 2-12 huruf/angka, diawali huruf besar, minimal dua huruf
  besar (`PPKn` boleh, `Tika` tidak). `reading`: huruf, spasi, petik, strip,
  maks. 60. Salah format → `422` dengan pesan bahasa Indonesia.
- `DELETE /teacher/subjects/{subject_id}/pronunciations/{term}` → `404` kalau
  tidak ada.

Hanya guru pemilik (`404` untuk guru lain atau kelas terhapus, `403` siswa).
Tanpa migrasi 012: `503` dengan pesan menjalankan migrasinya. Menghapus kelas
ikut menghapus pelafalannya.

### GET `/teacher/subjects/{subject_id}/materials`

Semua materi, termasuk draf. Respons: `{"subject": {...}, "materials": [{id,
title, is_published, created_at, section_count, quizzes: [{id, title,
material_id, kind, attempt_limit, available_from, deadline_at, status}]}]}`.

### POST `/teacher/materials/upload`

Multipart: `title` (teks), `file` (PDF, maksimal 20 MB), `subject_id`
(opsional, harus milik guru). PDF disimpan di bucket `materials-pdf` lalu
dipecah per sub-bab ke `material_sections`.

```json
{
  "message": "PDF berhasil diunggah dan diekstraksi.",
  "material": { "id": "...", "title": "...", "subject_id": "...", "is_published": false, "...": "..." },
  "extraction": { "total_pages": 3, "total_images": 1, "extracted_text": "..." },
  "sections": [
    { "id": "...", "position": 1, "title": "Fotosintesis", "page_start": 1, "page_end": 2, "image_count": 1 }
  ]
}
```

Judul sub-bab diambil dari daftar isi PDF. Kalau tidak ada, judul dicari dari
huruf yang lebih besar, baris tebal, atau penomoran (`BAB 1`, `1.2 Judul`).
Kalau tetap tidak ada, satu sub-bab per halaman. Teks sebelum judul pertama
menjadi sub-bab "Pendahuluan".

File dianggap PDF kalau namanya berakhiran `.pdf` dan isinya diawali `%PDF-`.
`content_type` dari klien tidak dipakai, karena HP sering mengirimnya sebagai
`application/octet-stream`. Aplikasi tetap mengirim `application/pdf`.

Error: `400` bukan PDF (`"File harus berformat PDF."` atau `"Isi file bukan
PDF yang valid."`) atau tidak bisa diproses, `403` bukan guru, `404`
kelas tidak ditemukan, `413` terlalu besar, `500` gagal simpan.

### POST `/teacher/materials/files`

Hanya guru pemilik kelas. Satu endpoint untuk semua format; tombol "Unggah
materi" di aplikasi memakainya. Multipart: `title`, `subject_id`, `file`.

Jenis file dikenali dari **isinya** (magic bytes), bukan dari nama. Nama hanya
membedakan CSV/MD dari teks biasa dan menyebut format yang benar saat menolak
format lama.

| Isi file | Jenis | Batas | Hasil |
|---|---|---|---|
| `%PDF-` | `pdf` | 20 MB | Sama seperti `/teacher/materials/upload` |
| ZIP berisi `word/document.xml` | `docx` | 20 MB | Heading 1 dan page break = halaman baru, Heading 2+ = subjudul, daftar, tabel, gambar |
| ZIP berisi `ppt/presentation.xml` | `pptx` | 20 MB | Satu slide satu halaman, judul slide, teks, tabel, grafik (sebagai tabel), gambar, catatan pembicara |
| ZIP berisi `xl/workbook.xml` | `xlsx` | 10 MB | Satu sheet terlihat satu halaman berisi satu tabel (maks. 1.000 baris x 30 kolom) |
| Teks, nama `.csv` | `csv` | 2 MB | Satu halaman berisi satu tabel; pemisah `,` `;` tab atau `|` |
| Teks, nama `.md` | `md` | 2 MB | Markdown dirapikan, lalu aturan tempel teks |
| Teks lain | `txt` | 2 MB | Aturan tempel teks |
| JPEG / PNG | `image` | 10 MB | Gemini membaca tulisan dan mendeskripsikan foto; foto disimpan sebagai gambar berdeskripsi |
| MP3 / M4A / WAV / OGG | `audio` | 25 MB, 15 menit | Transkrip Gemini (Files API); audio asli bisa diputar |
| MP4 / MOV (`ftyp`, bukan `.m4a`) / WebM | `video` | 50 MB, 15 menit | Transkrip suara oleh Gemini (Files API, gambar resolusi rendah); video asli bisa diputar dengan tombol yang sama seperti audio |

Durasi video dibaca dari isi file tanpa ffmpeg: kotak `moov/mvhd` untuk MP4 dan
MOV, `Info/Duration` untuk WebM (atau cap waktu blok terakhir kalau rekaman
browser tidak punya `Duration`), lihat `backend/media_duration.py`. Batas 50 MB
mengikuti batas file tunggal Supabase paket gratis. Durasi video disimpan di
kolom `audio_duration_seconds`. Video butuh migrasi `009_video_materi.sql`.

Semua prompt Gemini (foto, deskripsi gambar, transkrip audio dan video,
pembuatan soal) memuat `MATH_FORMAT_RULES` di `backend/ai_client.py`: rumus
tidak dihilangkan dan ditulis dalam satu baris dengan simbol Unicode (`x²`,
`1/2`, `(a + b)/2`, `√(x + 1)`, `3 × 4`, `-5`), format yang dibaca `mathSpeech`
di aplikasi.

Gambar di DOCX/PPTX memakai teks alternatif dari Office sebagai deskripsi awal
(nama file seperti `image.png` diabaikan); sisanya dideskripsikan job deskripsi
gambar yang sudah ada. Gambar EMF/WMF/SVG dilewati dengan catatan.

Ditolak langsung (tidak ada materi yang dibuat):

- `400` format Office lama (`.doc`, `.ppt`, `.xls`): "Format .ppt lama tidak
  didukung. Simpan ulang sebagai .pptx lalu unggah lagi."; video `.mkv`
  ("Video .mkv tidak didukung. Simpan ulang sebagai .mp4 atau .webm..."), ZIP
  lain, atau biner tidak dikenal ("Jenis file tidak didukung. Gunakan PDF, Word
  (.docx), ..., audio (.mp3, .m4a, .wav, .ogg), dan video (.mp4, .mov, .webm)");
  durasi audio atau video tidak terbaca.
- `413` melewati batas per format atau 50 MB saat diterima ("Ukuran file Excel
  (.xlsx) maksimal 10 MB."), audio atau video lebih dari 15 menit ("Video
  terlalu panjang (16 menit). Maksimal 15 menit..."), atau isi ZIP lebih dari
  150 MB setelah diekstrak.
- `503` foto, audio, dan video kalau `GEMINI_API_KEY` belum diatur.
- `503` "Server belum siap menerima video: database belum memuat migrasi
  009_video_materi.sql..." kalau constraint `source_type` belum mengenal
  `video`.
- `503` "Server belum siap menerima unggahan: database belum memuat migrasi
  008_format_materi.sql..." kalau kolom migrasi 008 tidak ada (PostgREST
  `PGRST204` atau Postgres `42703`).
- `500` "Materi gagal disimpan di database (kode ...)" untuk error database lain.
  Keduanya dicatat di log dengan awalan `UPLOAD_GAGAL`.
- `404` kelas bukan milik guru atau sudah dihapus. `403` bukan guru.

Kalau diterima, server langsung menjawab **`202`** dengan materi draf berstatus
`processing`:

```json
{
  "material": { "id": "...", "title": "Iklim", "is_published": false, "section_count": 0, "...": "..." },
  "conversion": {
    "material_id": "...",
    "source_type": "docx",
    "status": "processing",
    "step": "Menunggu giliran diproses.",
    "error": null
  }
}
```

Pengubahan ke halaman berjalan di latar belakang, satu file per waktu supaya
memori Render gratis cukup. File asli disimpan di bucket `material-files`
(`materials.source_path`), kecuali PDF yang tetap di `materials-pdf`.

### GET `/teacher/materials/{material_id}/conversion`

Hanya guru pemilik. Dipantau aplikasi setiap 3 detik selama `processing`.

```json
{
  "material_id": "...",
  "source_type": "audio",
  "status": "processing",
  "step": "Membuat transkrip audio dengan AI. Bisa sampai beberapa menit.",
  "error": null,
  "section_count": 0
}
```

- `status`: `processing`, `ready`, atau `failed`. Materi sebelum migrasi 008
  selalu `ready`.
- `step`: langkah yang sedang berjalan; setelah `ready` berisi ringkasan, misalnya
  "Selesai: 3 halaman, 1 gambar." ditambah catatan (gambar yang dilewati).
- `error`: pesan untuk guru kalau `failed`: file rusak, Gemini gagal, bucket
  `material-files` belum ada, Storage menolak jenis atau ukuran file, atau
  "Server dimulai ulang saat file ini diproses..." kalau backend restart di
  tengah proses. Dicatat di log dengan awalan `KONVERSI_GAGAL`.

Setelah `ready`, aplikasi memanggil `generate-image-description` untuk gambar
yang belum berdeskripsi. Materi yang belum `ready` tidak bisa diterbitkan
(`409` di `PATCH /teacher/materials/{material_id}`).

Daftar materi guru (`GET /teacher/subjects/{subject_id}/materials`) juga berisi
`source_type` dan `conversion` (bentuk sama seperti di atas, tanpa
`section_count`).

### DELETE `/teacher/materials/{material_id}`

Hanya guru pemilik materi dan kelasnya. Untuk **materi draf** (`is_published`
false) dan materi yang `failed`. Menghapus halaman, gambar, akses, kuis, soal,
percobaan dan jawaban siswa, file di Storage (`material-images`,
`materials-pdf`, `material-files`), lalu materinya; proses AI materi itu
dihentikan. Respons: `{"message": "Materi dihapus", "material_id", "title"}`.

Error: `409` "Materi yang sudah terbit tidak bisa dihapus..." (jadikan draf
dulu) atau "Materi masih diproses..."; `404` materi bukan milik guru atau kelas
dihapus; `403` bukan guru; `500` "Materi belum terhapus sepenuhnya. Coba lagi"
(bisa diulang).

Aplikasi memanggilnya dari tombol "Hapus materi draf" di layar Kelola materi
(konfirmasi dua langkah, fokus awal di Batal; setelah berhasil halaman kelas
menampilkan liveRegion "Materi (judul) dihapus"), setelah pesan gagal di layar
unggah, dan dari tombol "Hapus materi ini" di kartu materi yang gagal.

### PATCH `/teacher/materials/{material_id}/sections/{section_id}`

Hanya guru pemilik. Memperbaiki judul dan teks satu halaman, misalnya tulisan
foto yang salah baca atau transkrip yang salah dengar. Body: `{"title"?,
"content"?}`. Isi dirapikan seperti teks lain (tanda butir menjadi `- `,
baris kosong dibuang).

Penanda `[[gambar:...]]` dan `[[tabel:...]]` harus tetap ada dengan urutan sama;
kalau berubah, `422` "Gambar dan tabel di halaman ini tidak boleh dihapus atau
dipindah dari editor teks...". Di aplikasi, penanda itu tampil sebagai baris
`[Gambar 1]` dan `[Tabel 1]`. Error lain: `404` materi atau halaman, `400` tanpa
perubahan.

Respons: `{"section": {id, title, content}}`.

### GET `/materials/{material_id}/audio`

Hak akses sama dengan `GET /materials/{material_id}/sections` (siswa: `410` kalau
kelas dihapus). Untuk materi `source_type` `audio` dan `video` (namanya tetap
`/audio` supaya APK lama bisa memutar video juga); lainnya `404` "Materi ini
tidak punya audio".

```json
{ "url": "https://...signed...", "expires_in": 3600, "duration_seconds": 300, "media_type": "video" }
```

Alamat berlaku 1 jam, jadi aplikasi memintanya saat siswa menekan Putar audio
atau Putar video. `media_type` `audio` atau `video` menentukan label tombol.

### POST `/teacher/materials/text/preview`

Hanya guru. Pembagian halaman teks tempelan, **tanpa menyimpan apa pun**.
Body: `{"title": "Iklim", "text": "..."}` (`text` maksimal 100.000 karakter).

```json
{
  "pages": [
    {
      "title": "Musim",
      "content": "Ada dua musim:\n- kemarau\n- hujan",
      "paragraph_count": 1,
      "subheading_count": 0,
      "list_item_count": 2,
      "word_count": 5
    }
  ]
}
```

Aturan pembagian (kode: `backend/text_material.py`), satu judul bagian = satu
halaman:

1. Ada baris berawalan `# `: hanya baris itu yang memulai halaman baru, `## `
   menjadi subjudul.
2. Tidak ada `# `: baris pendek yang berdiri sendiri menjadi judul bagian, yaitu
   kurang dari 60 karakter, tidak diakhiri titik, bukan butir daftar, dan
   diapit baris kosong (atau teksnya tidak punya baris kosong sama sekali, atau
   baris berikutnya memulai kalimat baru dengan huruf besar).
3. Baris berurutan tanpa baris kosong digabung menjadi satu paragraf (teks
   salinan sering terpotong di tengah kalimat). Kalau teksnya tidak punya baris
   kosong sama sekali, setiap baris satu paragraf. Butir (`-`, `•`, `1.`) selalu
   satu baris sendiri.
4. Teks sebelum judul pertama masuk ke halaman berjudul sama dengan judul
   materi. Dua judul berturut-turut menjadi judul halaman dan subjudul.

Error: `403` bukan guru; `422` teks kosong ("Teks materi masih kosong..."),
terlalu panjang, atau lebih dari 200 halaman.

### POST `/teacher/materials/text`

Hanya guru pemilik kelas. Membuat materi **draf** dari teks tempelan dengan
pembagian yang sama seperti pratinjau. Tidak ada file: `file_url` kosong,
dan halaman disimpan di `material_sections` seperti materi PDF, jadi editor,
pencarian, dan layar baca siswa sama.

Body: `{"title": "Iklim", "subject_id": "...", "text": "..."}`.

```json
{
  "material": { "id": "...", "title": "Iklim", "is_published": false, "file_url": "", "...": "..." },
  "sections": [ { "id": "...", "position": 1, "title": "Musim" } ]
}
```

Error: `403` bukan guru; `404` kelas bukan milik guru atau sudah dihapus;
`422` judul atau teks kosong, terlalu panjang, atau lebih dari 200 halaman.

Daftar materi guru (`GET /teacher/subjects/{subject_id}/materials`) juga
berisi `hidden_image_count`: jumlah gambar yang disembunyikan dari siswa di
materi yang sudah terbit karena belum punya deskripsi. Draf selalu `0`.
Daftar itu juga berisi `ai_generated` dan `curriculum_cp_kode` (migrasi 010)
untuk materi yang disusun AI dari kurikulum; lihat bagian Kurikulum dan bank
materi.

### PATCH `/teacher/materials/{material_id}`

Body (isi salah satu atau keduanya): `{"title": "...", "is_published": true}`.
Respons: `{"message", "material"}`. Error: `409` saat menerbitkan kalau masih
ada gambar yang belum punya deskripsi atau tanda dekoratif.

### POST `/teacher/materials/{material_id}/quizzes`

```json
{ "kind": "pre", "title": "Pre-test Tumbuhan", "attempt_limit": 1,
  "available_from": "2026-11-01T07:00:00+07:00", "deadline_at": "2026-11-03T21:00:00+07:00" }
```

`title` opsional (bawaan "Pre-test"/"Post-test"), `attempt_limit` opsional.
Respons: `{"message", "quiz"}`. Error: `400` tenggat tidak setelah waktu buka,
`409` materi sudah punya kuis jenis itu.

### PATCH `/teacher/quizzes/{quiz_id}/schedule`

Body `{"available_from", "deadline_at"}`. Respons: `{"message", "quiz"}`.

### POST `/teacher/materials/{material_id}/generate-questions`

Memulai pembuatan draf soal oleh AI di latar belakang, dari teks halaman materi.
Prompt meminta jawaban soal hitungan dihitung ulang dan pembahasan berisi langkah
hitung, dengan format rumus `MATH_FORMAT_RULES`. Server juga menghitung ulang
soal yang memuat tepat satu hitungan angka murni dengan jawaban angka
(`backend/math_check.py`, tanpa eval): kalau kunci pilihan ganda, isian, atau
benar/salah tidak cocok, satu panggilan itu ditolak dan Gemini diminta lagi
(sampai batas gagal). Soal cerita dan soal bervariabel tidak dihitung ulang.
Body: `{"test_kind": "pre", "quiz_type": "multiple_choice", "total_questions": 5}`
(1 sampai 30). Sampai 10 soal memakai satu panggilan Gemini; lebih dari itu dipecah
per 10. Kalau proses kuis ini masih berjalan, tidak dimulai proses kedua. Respons:
status seperti GET di bawah. Error: `403`, `404`, `409` kuis belum punya jadwal
atau materi sudah memakai jenis soal lain, `422` materi tanpa teks, `503` kunci
Gemini belum diatur.

### GET `/teacher/materials/{material_id}/generate-questions?test_kind=pre`

Respons: `{"job_id", "test_kind", "running", "total", "done", "quiz_type",
"questions", "error"}`. `questions` berbentuk sama seperti body `POST
/quizzes/{quiz_id}/questions` dan baru terisi setelah `running` false. Kalau gagal
di tengah, `error` terisi dan soal yang sudah jadi tetap dikirim. Hasil disimpan di
memori backend, jadi hilang kalau backend dimulai ulang.

### DELETE `/teacher/materials/{material_id}/generate-questions?test_kind=pre`

Menghapus hasil setelah diambil aplikasi sebagai draf. Error: `409` proses masih
berjalan.

### POST `/quizzes/{quiz_id}/questions`

Hanya guru pemilik kuis. Body `AIOutput`. `explanation` opsional di setiap soal.

```json
{
  "questions": [
    { "type": "multiple_choice", "question": "...", "explanation": "...",
      "options": [ { "text": "...", "is_correct": true }, { "text": "...", "is_correct": false } ] },
    { "type": "true_false", "question": "...", "correct_answer": true },
    { "type": "text", "question": "...", "answers": [ { "answer": "..." } ] },
    { "type": "ordering", "question": "...",
      "items": [ { "text": "...", "correct_order": 1 }, { "text": "...", "correct_order": 2 } ] }
  ]
}
```

Respons: `{"message", "questions": [<baris questions>]}`. Error: `403`, `404`,
`422` (misalnya pilihan ganda dengan lebih dari satu jawaban benar).

### GET `/quizzes/{quiz_id}`

Hanya guru pemilik. Respons: `{"quiz": {id, title, material_id, teacher_id,
attempt_limit, created_at, kind, available_from, deadline_at}, "questions":
[...]}`. Tiap soal berisi `explanation` dan kunci jawaban: `options` (dengan
`is_correct`), `answer` (daftar `{id, answer}` untuk isian), atau `items`
(dengan `correct_order`).

### GET `/teacher/subjects/{subject_id}/results`

```json
{
  "subject": { "...": "..." },
  "student_count": 2,
  "materials": [
    { "id": "...", "title": "...", "is_published": true, "quizzes": [
      { "id": "...", "kind": "pre", "status": "closed", "submitted_count": 1, "average_percent": 50.0,
        "students": [
          { "student_id": "...", "name": "Andi", "attempt_count": 1,
            "latest_attempt": { "attempt_id": "...", "correct_count": 1, "total_questions": 2, "submitted_at": "..." } },
          { "student_id": "...", "name": "Budi", "attempt_count": 0, "latest_attempt": null }
        ] }
    ] }
  ]
}
```

`latest_attempt` adalah percobaan terakhir yang sudah dikumpulkan.
`average_percent` dihitung dari siswa yang sudah mengumpulkan. Bintang dihitung
di aplikasi dengan `starsFor`.

## Progres siswa

Hanya guru pemilik kelas. Tidak ada tabel baru: dihitung dari `quiz_attempts`
yang sudah dikumpulkan (`submitted_at` terisi).

### Aturan

- Nilai = persen benar, dibulatkan ke bilangan bulat terdekat (setengah ke atas,
  1 dari 8 = 13). Kuis tanpa soal bernilai `null`.
- **Pre-test memakai percobaan pertama** yang dikumpulkan (kemampuan awal).
  **Post-test memakai percobaan terakhir.** `attempt_count` tetap melaporkan
  semua percobaan yang sudah dikumpulkan.
- Kenaikan (`gain`) = nilai post-test dikurangi nilai pre-test, hanya kalau
  keduanya ada. Bisa negatif.
- Bintang sama dengan `starsFor` di aplikasi: 85% ke atas 3, 60% ke atas 2, ada
  yang benar 1, selain itu 0.
- Hanya materi yang punya minimal satu kuis, urut waktu dibuat. Kuis yang dihapus
  tidak dihitung. Siswa yang dihitung hanya anggota kelas saat ini, urut nama.
- Rata-rata (`average_*`) berupa angka dengan satu desimal, `null` kalau belum
  ada nilai.
- Error: `404` kelas tidak ditemukan, bukan milik guru, atau sudah dihapus;
  `403` akun bukan guru.

Bentuk nilai satu kuis (`pre` atau `post`). Isinya `null` kalau kuis itu belum
dibuat. Kalau siswa belum mengumpulkan, `attempt_count` 0 dan kolom lain `null`.

```json
{ "quiz_id": "...", "kind": "pre", "attempt_count": 2, "attempt_id": "...",
  "score": 60, "correct_count": 3, "total_questions": 5, "stars": 2,
  "submitted_at": "2026-11-02T01:00:00+00:00" }
```

### GET `/teacher/subjects/{subject_id}/progress`

```json
{
  "subject": { "id": "...", "name": "IPA" },
  "summary": {
    "student_count": 3, "material_count": 2,
    "average_pre": 51.0, "average_post": 77.5, "average_gain": 7.5,
    "complete_count": 2, "improved": 1, "same": 0, "declined": 0
  },
  "materials": [
    { "id": "...", "title": "Fotosintesis", "is_published": true,
      "has_pre": true, "has_post": true,
      "average_pre": 36.5, "average_post": 85.0, "average_gain": 25.0,
      "rows": [
        { "student_id": "...", "name": "Andi", "pre": {}, "post": {}, "gain": 25 }
      ] }
  ]
}
```

- `average_pre` dan `average_post` di `summary`: rata-rata semua nilai di kelas.
- `average_gain`: rata-rata kenaikan dari pasangan pre-test dan post-test yang
  lengkap. `complete_count` adalah jumlah pasangan itu.
- `improved`, `same`, `declined`: jumlah siswa menurut rata-rata kenaikannya
  sendiri. Siswa tanpa pasangan lengkap tidak dihitung.

### GET `/teacher/subjects/{subject_id}/students/{student_id}/progress`

```json
{
  "subject": { "id": "...", "name": "IPA" },
  "student": { "id": "...", "name": "Andi", "joined_at": "..." },
  "average_gain": 7.5, "complete_count": 2,
  "materials": [ { "id": "...", "title": "Fotosintesis", "pre": {}, "post": {}, "gain": 25 } ]
}
```

Error tambahan: `404 "Siswa bukan anggota kelas ini"`.

## Siswa

### GET `/teacher/subjects/{subject_id}/members`

Hanya guru pemilik. Respons: `{"subject": {id, name}, "student_count", "students":
[{id, name, email, joined_at}]}`, urut nama. `email` diambil dari Supabase Auth dan
`null` kalau gagal diambil. Error: `404` kelas tidak ditemukan atau bukan milik guru.

### DELETE `/teacher/subjects/{subject_id}/members/{student_id}`

Hanya guru pemilik. Mengeluarkan siswa dan mencabut `material_access` siswa itu
untuk materi kelas ini. Nilainya tetap tersimpan. Siswa bisa bergabung lagi dengan
kode akses, dan nilainya muncul lagi. Respons: `{"message", "student_count"}`.
Error: `404` kelas tidak ditemukan, bukan milik guru, atau siswa bukan anggota.

### GET `/teacher/subjects/{subject_id}/delete-summary`

Hanya guru pemilik. Isi yang ikut terhapus, untuk dialog konfirmasi. Respons:
`{"material_count", "quiz_count", "student_count"}`. Error: `404` kelas tidak
ditemukan atau bukan milik guru.

### DELETE `/teacher/subjects/{subject_id}`

Hanya guru pemilik. Menghapus permanen materi, halaman, gambar, kuis, soal, hasil,
jawaban, anggota, serta berkas di Storage `materials-pdf` dan `material-images`.
Urutannya: isi `deleted_at`, hapus data, hapus berkas, lalu hapus `material_images`
dan `materials` yang menyimpan alamat berkas. Baris kelas tetap ada dengan
`deleted_at` terisi, hanya berisi nama dan kode akses, supaya siswa mendapat
penjelasan dan kode aksesnya tidak dipakai ulang. Respons: `{"message", "subject":
{id, name}}`. Error: `404` kelas tidak ditemukan, bukan milik guru, atau sudah
terhapus habis; `500` berhenti di tengah. Setelah `500`, kelas masuk
`unfinished_deletions` di `GET /teacher/subjects`, dan memanggil endpoint ini lagi
melanjutkan sisanya.

Proses AI kelas ini (pembuatan soal dan deskripsi gambar) ikut dihentikan. Panggilan
Gemini yang sudah berjalan tidak bisa diputus, tetapi hasilnya dibuang dan tidak ada
panggilan berikutnya. Setelah itu status prosesnya menjawab `404`.

### POST `/student/subjects/join`

Body `{"code": "KXPRTA"}`. Huruf kecil, spasi, dan strip diabaikan. Bergabung
ulang tidak error. Respons: `{"message", "already_joined", "subject": {id,
name}}`. Error: `400` format kode salah, `404` kode tidak ditemukan, `410` kelas
sudah dihapus guru.

### GET `/student/subjects`

Respons: `{"subjects": [{id, name, teacher_name, material_count, joined_at,
pronunciations}]}`. `material_count` hanya menghitung materi yang
dipublikasikan. `pronunciations` sama seperti di daftar kelas guru, supaya
aplikasi siswa membaca singkatan kelas itu dengan benar.

### GET `/student/subjects/{subject_id}/members`

Hanya anggota. Respons: `{"subject": {id, name}, "teacher_name", "student_count",
"classmates": [{name, is_me}]}`, urut nama, tanpa id, email, dan tanggal bergabung.
Error: `403` belum bergabung, `404` kelas tidak ditemukan, `410` kelas sudah dihapus
guru (`"Kelas ini sudah dihapus guru"`).

### GET `/student/subjects/{subject_id}/materials`

Hanya anggota. `410` kalau kelas sudah dihapus guru. Materi yang dipublikasikan
beserta status kuis:

```json
{
  "subject": { "id": "...", "name": "IPA" },
  "materials": [
    { "id": "...", "title": "Tumbuhan", "section_count": 4, "quizzes": [
      { "id": "...", "kind": "post", "title": "Post-test", "available_from": "...", "deadline_at": "...",
        "status": "open", "attempt_limit": null, "attempts_used": 0, "unfinished_attempt_id": null,
        "locked": true, "discussion_available": false, "latest_attempt": null }
    ] }
  ]
}
```

`latest_attempt` (`attempt_id`, `correct_count`, `total_questions`,
`submitted_at`) adalah percobaan terakhir yang sudah dikumpulkan. Tab Progres
siswa dan kartu materi menghitung dari data ini dengan aturan yang sama
(`LessonMaterial.stars`, `finished`, dan `ProgressSummary` di
`lib/models/models.dart`):

- Bintang materi memakai `starsFor`: dari post-test terakhir kalau sudah ada,
  kalau belum dari pre-test terakhir.
- Materi **selesai** kalau post-test sudah dikumpulkan.
- Ringkasan: "Kamu sudah mengumpulkan N bintang. X dari Y materi selesai.
  Materi selesai kalau post-test sudah dikerjakan. ..." Dimuat ulang setiap
  store berubah, termasuk setelah kuis dikumpulkan.

### GET `/materials/{material_id}/sections`

Untuk guru pemilik materi, atau siswa yang punya akses ke materi yang sudah
dipublikasikan. Respons: `{"material": {id, title, source_type, has_audio,
media_type, audio_duration_seconds}, "sections": [{id, position, title,
content, image_description, image_count, page_start, page_end}]}`, diurutkan
dari `position`. `image_description` masih `null` sampai deskripsi gambar
diisi. `has_audio` `true` untuk materi audio dan video: layar baca menampilkan
pemutar (lihat `GET /materials/{material_id}/audio`). `media_type` `audio`,
`video`, atau `null`; `audio_duration_seconds` berisi durasi audio atau video.

Baris `[[tabel:{json}]]` di `content` adalah tabel, dengan kunci `title`,
`columns`, dan `rows`. Baris pertama tabel di PDF menjadi `columns`.

### GET `/materials/{material_id}/search?q=<kata>`

Mencari kata di isi materi. Hak aksesnya sama dengan
`GET /materials/{material_id}/sections`. Huruf besar dan kecil tidak dibedakan.
`q` harus 2 sampai 100 huruf, selain itu `400`. Respons:

```json
{
  "query": "fotosintesis",
  "results": [
    {
      "section_id": "...",
      "page_index": 2,
      "title": "Fotosintesis",
      "line": 4,
      "row": null,
      "snippet": "...daun memakai cahaya untuk fotosintesis di siang..."
    }
  ]
}
```

Satu hasil per halaman, di blok pertama yang memuat kata itu. Yang dicari sama
dengan yang dibacakan layar baca: teks, butir, sel dan judul tabel, serta deskripsi
gambar yang tidak dekoratif. JSON tabel dan penanda gambar tidak ikut. Judul halaman
hanya dipakai kalau isinya tidak cocok.

- `page_index`: urutan halaman di layar baca, mulai 0, bukan nomor halaman PDF.
- `line`: nomor baris (mulai 0) di `content` dari `GET .../sections`. `null` kalau
  yang cocok hanya judul halaman.
- `row`: baris tabel (mulai 0) kalau yang cocok ada di dalam tabel. `null` untuk
  blok lain dan judul tabel. Nama kolom yang cocok menunjuk baris pertama.
- `snippet`: cuplikan sekitar 120 huruf, diawali `Gambar: ` kalau dari deskripsi
  gambar.

### PATCH `/teacher/materials/{material_id}/sections/{section_id}/tables/{table_index}`

Guru mengedit tabel ke-`table_index` (mulai 0) di halaman itu. Body:
`{"title": "...", "columns": ["..."], "rows": [["..."]]}`. Respons:
`{"message", "table"}`. Error: `400` kolom tanpa nama, jumlah sel tidak sama
dengan jumlah kolom, tabel kosong, atau sel lebih dari 2000 huruf; `404`
materi, halaman, atau tabel tidak ditemukan.

### GET `/student/materials`

Materi yang dipublikasikan dari `material_access` (cara lama) dan dari kelas
yang diikuti. Respons: `{"materials": [{id, title, is_published}]}`.

### GET `/student/quizzes/{quiz_id}`

Soal tanpa kunci jawaban. Opsi dan item diacak. Mengikuti jadwal dan kunci
post-test. Respons: `{"quiz": {id, title, attempt_limit}, "questions": [{id,
type, question, options?: [{id, text}], items?: [{id, text}]}]}`.
Error: `400` belum ada soal, `403` jadwal, kunci, belum dipublikasikan, atau
tanpa akses, `404`.

### POST `/quizzes/{quiz_id}/attempts`

Memulai percobaan. Kalau ada percobaan yang belum dikumpulkan, percobaan itu
dikembalikan. Respons: `{"message", "attempt": {id, submitted_at, ...}}`.
Error: `403` jadwal, kunci post-test, akses, atau batas percobaan; `404`;
`400` belum ada soal.

### PUT `/student/attempts/{attempt_id}/answers/{question_id}`

Menyimpan atau mengganti jawaban satu soal. Body (isi tepat satu format jawaban):

```json
{ "question_id": "<sama dengan di URL>", "selected_option_ids": ["..."] }
```

Respons: `{"message", "attempt_id", "question_id", "is_correct"}`. Tidak berisi
jawaban benar atau pembahasan. Error: `400` format salah, `403` jadwal, `404`,
`409` sudah dikumpulkan.

### POST `/student/attempts/{attempt_id}/submit`

Menilai ulang semua jawaban di server dan menutup percobaan. Respons:
`{"message", "attempt_id", "correct_count", "total_questions", "submitted_at",
"deadline_passed"}`. Error: `404` tidak ditemukan, `409` sudah dikumpulkan.

### GET `/student/attempts/{attempt_id}/result`

Hanya untuk percobaan yang sudah dikumpulkan. Tidak berisi kunci jawaban.
Respons: `{"attempt_id", "quiz_id", "quiz_title", "score", "total_questions",
"submitted_at", "deadline_at", "discussion_available", "review": [...]}`.
Tiap item `review` berisi `question_id`, `type`, `question`, `is_correct`,
`answer` (nilai untuk benar/salah dan isian), `options` (`{option_id, text,
selected}`), atau `items` (`{item_id, text, selected_order}`).

### GET `/student/attempts/{attempt_id}/discussion`

Hanya setelah `deadline_at` lewat, selain itu `403 "Pembahasan baru terbuka
setelah tenggat kuis lewat."`. Bentuknya sama dengan `result`, ditambah per
soal:

- `explanation`
- pilihan ganda: `is_correct` di tiap opsi
- benar/salah: `correct_answer`
- isian: `accepted_answers` (daftar teks)
- urutan: `correct_order` di tiap item

## Presensi

Migrasi: `backend/migrations/007_presensi.sql` (tabel `attendance_sessions` dan
`attendance_records`, RLS aktif tanpa policy, jadi hanya backend dengan service
role yang bisa membaca dan menulis).

### Aturan

- Guru membuka sesi per pertemuan: judul (1 sampai 100 huruf), waktu buka, dan
  waktu tutup.
- Status sesi selalu dihitung backend dengan jam server, tidak pernah dengan jam
  HP. Zona sekolah WIB (UTC+7). Waktu tanpa zona dianggap WIB.

  | `state`    | Arti |
  |------------|------|
  | `upcoming` | Belum dibuka (`now < opens_at`) |
  | `open`     | Siswa bisa menekan Hadir |
  | `closed`   | Sudah ditutup (`now >= closes_at`) |

- Tiap sesi di respons membawa `seconds_until_open` (hanya `upcoming`) dan
  `seconds_until_close` (`upcoming` dan `open`), selain itu `null`. Aplikasi
  memuat ulang setelah detik-detik itu, tanpa membandingkan dengan jam HP.
- Status catatan: `hadir`, `izin`, `sakit`, `alpa`. Satu siswa satu catatan per
  sesi (primary key `session_id, student_id`). `source` bernilai `siswa` (tombol
  Hadir) atau `guru` (diubah guru).
- **Alpa dihitung saat data dibaca**, tidak ditulis oleh cron atau tugas
  terjadwal karena server Render bisa tidur: siswa tanpa catatan di sesi yang
  sudah `closed` dihitung `alpa`. Di sesi yang belum tutup, siswa tanpa catatan
  berstatus `null` (belum presensi).
- Siswa hanya dihitung di sesi yang tutup setelah ia bergabung ke kelas. Siswa
  baru tidak dihitung alpa di sesi lama.
- Kelas yang dihapus: guru `404`, siswa `410 "Kelas ini sudah dihapus guru"`.
- Bukan guru pemilik kelas: `404`. Siswa bukan anggota: `403`.
- Error validasi memakai `422` dengan `detail` berbahasa Indonesia.

Bentuk sesi (`session`) di semua respons:

```json
{
  "id": "...", "subject_id": "...", "title": "Pertemuan 3",
  "opens_at": "2026-11-10T09:00:00+07:00",
  "closes_at": "2026-11-10T10:00:00+07:00",
  "state": "open", "seconds_until_open": null, "seconds_until_close": 1800
}
```

`counts` berisi `{"hadir", "izin", "sakit", "alpa"}`. Di data sesi guru ada
tambahan `belum` (siswa tanpa catatan di sesi yang belum tutup).

### POST `/teacher/subjects/{subject_id}/attendance/sessions`

Hanya guru pemilik. Body: `title`, `opens_at` (boleh kosong: dibuka sekarang
menurut jam server), dan tepat satu dari:

- `close_preset`: `15m`, `30m`, `1h`, atau `end_of_day` (pukul 23.59.59 WIB di
  hari yang sama). Dihitung dari waktu buka atau jam server, mana yang lebih akhir.
- `closes_at`: waktu tutup sendiri ("Atur sendiri" di aplikasi).

```json
{ "title": "Pertemuan 3", "close_preset": "30m" }
```

Respons: `{"server_time", "session": {...}}`. `server_time` dipakai aplikasi
untuk pengumuman "ditutup pukul ...", bukan jam HP. Error: `404` kelas; `422` judul kosong, waktu
tutup tidak diisi atau diisi dua-duanya ("Pilih waktu tutup: pilihan cepat atau
atur sendiri"), "Waktu tutup harus setelah waktu buka", "Waktu tutup sudah lewat.
Pilih waktu lain".

### GET `/teacher/subjects/{subject_id}/attendance/sessions`

Hanya guru pemilik. Respons: `{"server_time", "sessions": [{...session,
"counts"}]}`, urut waktu buka terbaru lebih dulu.

### GET `/teacher/attendance/sessions/{session_id}`

Hanya guru pemilik. Rekap satu sesi. Respons: `{"session": {...session,
"counts"}, "students": [{student_id, name, status, source, marked_at}]}`.
`status` `null` berarti belum presensi di sesi yang belum tutup. Error: `404`
sesi tidak ditemukan, bukan milik guru, atau kelasnya dihapus.

### PATCH `/teacher/attendance/sessions/{session_id}`

Hanya guru pemilik. Body (semua boleh kosong): `title`, `opens_at`, `closes_at`,
`close_preset`, `close_now`. `close_now: true` menutup sesi sekarang menurut jam
server. Respons: `{"session": {...}}`. Error: `404`; `409` "Sesi sudah ditutup",
atau sesi belum dibuka ("Hapus sesi kalau tidak jadi dipakai"); `422` seperti
saat membuat.

### DELETE `/teacher/attendance/sessions/{session_id}`

Hanya guru pemilik. Menghapus sesi beserta catatannya. Respons: `{"message",
"session_id"}`. Error: `404`.

### PUT `/teacher/attendance/sessions/{session_id}/students/{student_id}`

Hanya guru pemilik. Body `{"status": "izin"}` (`hadir`, `izin`, `sakit`,
`alpa`). Menimpa catatan yang ada, termasuk Hadir dari siswa, dan boleh di sesi
yang sudah tutup. Respons: `{"student": {student_id, name, status, source:
"guru", marked_at}}`. Error: `404` sesi, atau "Siswa bukan anggota kelas ini";
`422` status tidak dikenal.

### GET `/teacher/subjects/{subject_id}/attendance/summary`

Hanya guru pemilik. Rekap per siswa di semua sesi kelas. Sesi yang belum tutup
hanya dihitung kalau sudah ada catatannya. Respons: `{"session_count",
"students": [{student_id, name, counts}]}`. Aplikasi membacakan tiap baris
sebagai "Andi: hadir 5, izin 1, sakit 0, alpa 2".

### GET `/student/subjects/{subject_id}/attendance`

Hanya siswa anggota. Riwayat presensi siswa itu sendiri. Respons:
`{"server_time", "counts", "sessions": [{...session, status, source,
marked_at}]}`. Error: `403` bukan anggota, `410` kelas dihapus.

### POST `/student/attendance/sessions/{session_id}/present`

Hanya siswa anggota, tanpa body. Mencatat `hadir` dengan jam server. Respons:
`{"session": {...session, status: "hadir", source: "siswa", marked_at}}`.
Error: `403` bukan anggota; `404` sesi tidak ditemukan; `409` "Sesi presensi
belum dibuka", "Sesi presensi sudah ditutup", atau "Kamu sudah tercatat hadir di
Pertemuan 3" (ditambah "oleh guru" kalau guru yang mencatat); `410` kelas dihapus.

## Chat AI dan Insight AI

Migrasi `011_chat_insight.sql` wajib (tabel `chat_history` dan `ai_insights`,
RLS aktif tanpa policy; hanya backend yang membaca). Tanpa migrasi ini
endpoint di bawah menjawab 503 dengan pesan yang menyebut nama file
migrasinya. Tanpa `GEMINI_API_KEY` endpoint AI menjawab 503. Model mengikuti
`GEMINI_MODEL`.

### Chat AI (siswa)

Siswa bertanya tentang satu materi lewat teks atau rekaman suara. Gemini
(`backend/ai_chat.py`) menerima isi semua halaman materi dan 10 pesan
terakhir siswa itu untuk materi yang sama, dan hanya menjawab dari materi;
di luar materi jawabannya "Maaf, aku hanya bisa membantu tentang materi
ini." Jawaban paling banyak 5 kalimat, dibersihkan dari markdown dan emoji,
dan memakai `MATH_FORMAT_RULES` supaya cocok dengan `mathSpeech`.

- Hanya siswa anggota kelas, materi sudah terbit (403). Kelas terhapus: 410.
  Guru: 403.
- Soal kuis yang tenggatnya belum lewat dikirim tanpa kunci dengan larangan
  menjawabnya. Jawaban yang tetap memuat kuncinya ditahan server dan diganti
  pesan bahwa soal itu masih berjalan (`blocked: true`).
- Batas 30 pertanyaan per siswa per hari (WIB), teks dan suara digabung. Lebih
  dari itu: 429 dengan pesan ramah. Gemini gagal tidak menghabiskan jatah.

#### POST `/student/materials/{material_id}/chat-text`

```json
{ "question_text": "Fotosintesis terjadi di mana?" }
```

`question_text` 1 sampai 500 huruf.

#### POST `/student/materials/{material_id}/chat-voice`

Multipart, kolom `audio`. WAV, WEBM, OGG, MP3, M4A, atau AAC, paling besar
10 MB (aplikasi merekam WAV mono 16 kHz, paling lama 2 menit). Jenis dibaca
dari `Content-Type`, atau dari nama file kalau `application/octet-stream`.
Gemini mendengarkan audionya dan mengembalikan transkrip pertanyaan serta
jawabannya; transkrip dipakai untuk pemeriksaan kunci kuis dan disimpan di
riwayat. Error tambahan: 415 format tidak dikenali, 413 terlalu besar, 422
rekaman tidak ada. Suara yang tidak terdengar menjawab 422 dengan pesan
"Suaramu belum terdengar. Coba rekam lagi lebih dekat ke HP, atau ketik
pertanyaanmu.", tidak disimpan, dan tidak mengurangi jatah. Ini terjadi
kalau rekaman kosong, WAV lebih pendek dari 0,5 detik, WAV hening (puncak di
bawah 200 dari 32767; keduanya diperiksa sebelum memanggil Gemini), atau
Gemini tidak menangkap pertanyaan.

Jawaban kedua endpoint:

```json
{
  "answer": "Fotosintesis terjadi di daun.",
  "question": "Fotosintesis terjadi di mana?",
  "blocked": false,
  "remaining_today": 29,
  "daily_limit": 30
}
```

`question` untuk chat suara berisi transkrip, atau `""` kalau Gemini
menjawab tanpa transkrip. `remaining_today` dihitung ulang setelah pertanyaan
disimpan, dan selalu satu lebih kecil dari sebelum bertanya.

Error lain:
- 409 materi belum punya halaman.
- 429 kuota Gemini penuh: "Kuota AI sedang penuh. Coba lagi 1 menit lagi.",
  dengan `Retry-After: 60`. (429 batas harian siswa memakai pesannya
  sendiri.)
- 502 AI gagal menjawab: "AI belum bisa menjawab sekarang. Coba lagi sebentar
  lagi." Pesan error asli tidak dikirim. Gemini 500/503/504 dicoba sekali
  lagi sebelum 502.
- 503 kunci Gemini belum diatur atau migrasi 011 belum dijalankan.

Permintaan ke Gemini: aturan menjawab, isi materi, dan soal kuis yang masih
berjalan dikirim lewat `system_instruction`. `contents` berisi riwayat
sebagai giliran `user`/`model` (role `assistant`/`ai` di database menjadi
`model`), lalu pertanyaan baru (teks, atau audio) sebagai giliran `user`
terakhir. Riwayat dibersihkan dulu (`ai_chat.history_turns`): pesan kosong
dan pertanyaan suara tanpa transkrip (beserta jawabannya) dibuang, pesan
berurutan dengan role sama digabung, pertanyaan tanpa jawaban di akhir
dibuang, paling banyak 10 pesan terakhir, dan selalu diawali `user`.
Pertanyaan yang gagal tidak disimpan ke `chat_history`.

Alasan gagal dicatat di log server dengan awalan `CHAT_GAGAL` (jalur teks
atau suara, jenis error, kode, status, model, jenis dan ukuran audio, pesan
singkat dari Gemini). Isi audio, pertanyaan, dan kunci tidak dicatat.
Rekaman yang ditolak sebelum Gemini: `CHAT_SUARA_DITOLAK` (alasan pendek atau
hening); Gemini tidak menangkap pertanyaan: `CHAT_SUARA_TIDAK_TERDENGAR`;
hitungan jatah yang belum memuat pertanyaan baru: `CHAT_HITUNG_TIDAK_COCOK`.

#### GET `/student/materials/{material_id}/chat`

Riwayat chat siswa ini untuk satu materi, urut lama ke baru (paling banyak 50
pesan terakhir), untuk tab Tanya AI. Aturan akses sama dengan chat-text.

```json
{
  "messages": [
    { "id": "...", "role": "user", "content": "Apa itu sandi?",
      "blocked": false, "is_voice": false, "created_at": "..." },
    { "id": "...", "role": "assistant", "content": "...", "blocked": false,
      "is_voice": false, "created_at": "..." }
  ],
  "remaining_today": 28,
  "daily_limit": 30
}
```

Pertanyaan suara tanpa transkrip tampil sebagai `"Pertanyaan suara"`.
Urutan memakai waktu `created_at` (bukan urutan teks).

`chat_history` menyimpan dua baris per tanya jawab (`role` `user` dan
`assistant`) dengan `subject_id`, `is_voice`, dan `blocked`. Pertanyaan suara
tanpa transkrip disimpan sebagai `[Pertanyaan suara]`.

### Insight AI (guru)

Ringkasan progres satu kelas, atau satu siswa kalau `student_id` diisi,
dibuat Gemini (`backend/ai_insight.py`) di background job. Data yang dikirim
ke Gemini: nilai pre-test (percobaan pertama) dan post-test (percobaan
terakhir) per materi, tiga soal yang paling banyak salah per materi, rekap
presensi, dan pertanyaan siswa ke chat AI yang paling sering (dari
`chat_history`, tanpa nama penanya dan tanpa jawaban AI).
Siswa disebut dengan kode (`S1`, `S2`, ...) dan nama depan saja, tanpa email
atau id.

Jawaban Gemini divalidasi skema, lalu setiap rujukan dicek: kode siswa, nomor
materi, halaman, dan nomor soal yang tidak ada di data dibuang. Kenaikan nilai
(`average_gain`) diambil dari database, bukan dari AI. Kurang dari dua saran
tindakan atau ringkasan kosong dianggap gagal. Setiap "Buat ulang" menambah
baris baru di `ai_insights`; yang ditampilkan selalu yang terbaru. Angka asli
tetap di layar Progres siswa.

#### POST `/teacher/subjects/{subject_id}/insight` (202)

Guru pemilik kelas. Body `{}` untuk insight kelas, atau
`{ "student_id": "..." }` untuk satu siswa (harus anggota kelas, kalau tidak
404). Kalau job untuk kelas/siswa yang sama sedang berjalan, tidak dibuat job
kedua.

Error: 404 kelas bukan milik guru atau sudah dihapus, 409 belum ada pre-test
atau post-test yang dikumpulkan, 503 kunci Gemini belum diatur atau migrasi
011 belum dijalankan.

Jawaban sama dengan GET, dengan `job.status` `"running"`.

#### GET `/teacher/subjects/{subject_id}/insight?student_id=`

```json
{
  "job": { "status": "idle", "error": null },
  "insight": {
    "id": "...",
    "created_at": "2026-12-03T10:00:00+07:00",
    "ai_generated": true,
    "scope": "class",
    "summary": "2 sampai 4 kalimat.",
    "reteach": [
      {
        "material_id": "m2", "material_title": "Fotosintesis",
        "topic": "...", "reason": "...", "pages": [1],
        "questions": [ { "kind": "post", "number": 1, "text": "..." } ]
      }
    ],
    "attention": [ { "student_id": "...", "name": "Citra", "reason": "..." } ],
    "top_improvers": [
      { "student_id": "...", "name": "Andi", "reason": "...", "average_gain": 7.5 }
    ],
    "strengths": ["..."],
    "actions": ["tindakan 1", "tindakan 2"]
  }
}
```

`job.status`: `idle` (tidak ada job), `running`, atau `failed` dengan `error`
berbahasa Indonesia (misalnya batas pemakaian Gemini). `insight` `null` kalau
belum pernah dibuat. Untuk insight satu siswa, `attention` dan
`top_improvers` selalu kosong. Status job disimpan di memori server; kalau
server dimulai ulang saat job berjalan, statusnya kembali `idle` dan guru bisa
menekan Buat insight lagi.

## Kurikulum dan bank materi

Semua endpoint di bagian ini hanya untuk guru (`403` untuk siswa). Migrasi
`010_bank_materi.sql` wajib sebelum deploy: tanpa migrasi itu, membuat materi
dari kurikulum dan semua endpoint bank menjawab `503` dengan pesan yang
menyebut migrasi 010.

### Data Capaian Pembelajaran

CP Kurikulum Merdeka disimpan di `backend/curriculum/cp/<mapel>.json`, satu
file per mata pelajaran, dibuat dari PDF resmi Keputusan Kepala BSKAP Nomor
046/H/KR/2025 oleh `tool/cp_extract.py`. Isinya: Pendidikan Pancasila,
Bahasa Indonesia, Matematika, Bahasa Inggris (Fase B–F), IPAS (Fase B–C), IPA
(Fase D–E), dan IPS (Fase D–E), 103 CP. Kode CP buatan APREVO, misalnya
`MAT.D.ALJ` (Matematika, Fase D, Aljabar), karena CP resmi tidak punya kode
per elemen. Kode yang sudah dipakai materi jangan diubah. Perbedaan kecil
dari dokumen (kelas yang salah ketik, contoh bergambar) ada di `catatan`.

### GET `/curriculum/subjects`

```json
{
  "subjects": [
    {
      "mapel": "matematika",
      "nama": "Matematika",
      "fase": [ { "fase": "D", "kelas": [7, 8, 9] }, { "fase": "E", "kelas": [10, 11] } ],
      "kelas": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
    }
  ]
}
```

### GET `/curriculum/cp?mapel=<mapel>&fase=<A-F>&kelas=<1-12>`

`fase` dan `kelas` boleh dikosongkan. Satu kelas bisa punya CP dari dua fase
kalau dokumennya begitu (Matematika kelas 11: Fase E dan F).

```json
{
  "mapel": "matematika",
  "nama": "Matematika",
  "sumber": { "dokumen": "...", "nomor": "046/H/KR/2025", "url": "https://...", "bab": "IV.1", "halaman_pdf": [106, 120], "sha256": "..." },
  "cp": [
    {
      "kode": "MAT.D.ALJ", "mapel": "matematika", "mapel_nama": "Matematika",
      "fase": "D", "kelas": [7, 8, 9], "elemen": "Aljabar",
      "deskripsi": "...", "halaman_pdf": [116, 117]
    }
  ]
}
```

CP Bahasa Inggris juga punya `deskripsi_inggris`. Error: `404` mapel tidak
ada; `422` fase atau kelas tidak valid.

### GET `/curriculum/cp/{kode}`

`{"cp": {...}, "sumber": {...}}`, atau `404`.

### GET `/curriculum/books?mapel=<mapel>&kelas=<1-12>`

Tautan buku teks resmi di SIBI (`buku.kemendikdasmen.go.id`; alamat lama
`buku.kemdikbud.go.id` sudah tidak aktif). Data di
`backend/curriculum/buku.json`. Server tidak mengunduh atau menyimpan buku.

```json
{
  "mapel": "matematika", "nama": "Matematika", "kelas": 7,
  "sumber": "SIBI (Sistem Informasi Perbukuan Indonesia)",
  "tautan": [
    { "judul": "Buku teks Matematika kelas 7 di SIBI", "url": "https://buku.kemendikdasmen.go.id/pencarian?q=Matematika+Kelas+VII&jenis=kurmer", "kata_kunci": "Matematika Kelas VII" },
    { "judul": "Semua Buku Teks Kurikulum Merdeka di SIBI", "url": "https://buku.kemendikdasmen.go.id/katalog/buku-kurikulum-merdeka", "kata_kunci": null }
  ]
}
```

Error: `404` mapel tidak ada atau kelas itu tidak punya CP; `422` kelas di
luar 1–12.

### POST `/teacher/materials/curriculum`

Gemini menyusun materi baru dari satu CP di latar belakang
(`backend/ai_materi.py`). Hanya guru pemilik kelas.

Body:

```json
{ "subject_id": "...", "cp_kode": "MAT.D.ALJ", "panjang": "sedang", "topik": "persamaan linear", "judul": "" }
```

`panjang`: `singkat` (2–3 halaman), `sedang` (4–6, bawaan), atau `lengkap`
(7–10), termasuk halaman ringkasan. `topik` (maks. 200 huruf) dan `judul`
boleh kosong; tanpa judul, judul dari AI dipakai.

Jawaban `202`, sama dengan unggah file:

```json
{
  "material": { "id": "...", "title": "Matematika Fase D: Aljabar", "is_published": false, "source_type": "curriculum", "ai_generated": true, "curriculum_cp_kode": "MAT.D.ALJ", "section_count": 0 },
  "conversion": { "material_id": "...", "source_type": "curriculum", "status": "processing", "step": "Menunggu giliran diproses.", "error": null }
}
```

Pantau dengan `GET /teacher/materials/{id}/conversion`. Selesai:
`status: "ready"`, `step: "Selesai: 4 halaman."`, judul diganti judul dari AI.
Gagal: `status: "failed"` dengan `error` untuk guru, misalnya "Halaman
terakhir dari AI bukan ringkasan. Coba buat lagi." Hasil ditolak kalau masih
merujuk gambar ("perhatikan gambar berikut"), jumlah halamannya tidak sesuai,
tanpa ringkasan, tabelnya tidak lengkap, atau JSON-nya rusak.

Prompt meminta bahasa sesuai usia fase, halaman dengan judul, penjelasan,
contoh, daftar, dan tabel kalau perlu, `MATH_FORMAT_RULES`, tanpa bergantung
pada gambar atau warna (konsep visual dijelaskan lewat suara, sentuhan, dan
perumpamaan), dan tanpa menyalin buku atau situs. Gemini hanya menerima teks
CP, tanpa pencarian web.

Error: `404` kelas bukan milik guru atau kode CP tidak ada; `422` panjang tidak
valid; `503` kunci Gemini belum diatur atau migrasi 010 belum dijalankan.

Daftar materi guru juga berisi `ai_generated` dan `curriculum_cp_kode`.
Editor menampilkan "Dibuat AI berdasarkan CP <kode>, periksa kembali sebelum
terbit" untuk materi ini. Siswa tidak melihat tanda itu.

### Bank materi

Entri bank adalah salinan (snapshot) materi terbit: halaman, gambar (bucket
`material-images`, folder `bank/<entry_id>/images/`), dan file audio/video
(bucket `material-files`, `bank/<entry_id>/source.<ext>`). Mengubah materi
asal tidak mengubah bank, kecuali pembuat memakai "Perbarui isi". Menyalin
ke kelas membuat materi draf baru dengan berkasnya sendiri.

Satu entri di hasil pencarian dan detail:

```json
{
  "id": "...", "title": "Persamaan Linear", "description": "Untuk pemula",
  "mapel": "matematika", "mapel_nama": "Matematika", "kelas": 7,
  "cp_kode": "MAT.D.ALJ", "elemen": "Aljabar",
  "owner_name": "Bu Rina", "is_mine": false,
  "use_count": 3, "page_count": 5, "source_type": "pdf", "ai_generated": false,
  "created_at": "...", "updated_at": "..."
}
```

`owner_name` hanya nama, tidak pernah email; nama yang berupa alamat email
diganti "Guru APREVO". `use_count` naik setiap kali entri disalin ke kelas.

### POST `/teacher/bank`

Membagikan materi sendiri ke bank. Body:
`{"material_id": "...", "cp_kode": "MAT.D.ALJ", "kelas": 7, "title": "...", "description": "..."}`
(`title` kosong memakai judul materi, `description` maks. 1000 huruf).
Jawaban `201`: `{"entry": {...}}`.

Error: `404` materi bukan milik guru, atau kode CP tidak ada; `409` materi
masih draf, belum selesai diproses, belum punya halaman, atau sudah ada di
bank (satu entri aktif per materi); `422` CP bukan untuk kelas itu; `500`
berkas gagal disalin (tidak ada entri setengah jadi).

### GET `/teacher/bank?mapel=&kelas=&elemen=&q=&mine=true`

Semua saringan boleh kosong. `elemen` dicocokkan dengan nama elemen (tanpa
beda huruf besar kecil). `q`: semua kata harus ada di judul, deskripsi,
mata pelajaran, elemen, kode CP, judul halaman, atau awal isi materi.
`mine=true` hanya entri sendiri. Entri yang sudah ditarik tidak ikut.
Urut dari `use_count` terbesar, lalu yang terbaru. Paling banyak 50 entri.

```json
{ "total": 12, "entries": [ { "...": "..." } ] }
```

### GET `/teacher/bank/{entry_id}`

`{"entry": {...}, "sections": [{"id", "position", "title", "content", "image_count"}], "images": [{"id", "image_key", "page_number", "description", "is_decorative", "needs_description"}]}`.
Tanpa alamat gambar. `404` kalau tidak ada atau sudah ditarik.

### PATCH `/teacher/bank/{entry_id}`

Hanya pembuat (`403` untuk guru lain). Body (semua opsional):
`{"title": "...", "description": "...", "cp_kode": "...", "kelas": 8}`.
`422` kalau CP bukan untuk kelas itu.

### POST `/teacher/bank/{entry_id}/refresh`

Hanya pembuat. Mengganti isi entri dengan isi terbaru materi asal. `409`
kalau materi asal sudah dihapus atau tidak lagi terbit.

### DELETE `/teacher/bank/{entry_id}`

Hanya pembuat. Menarik entri: `withdrawn_at` diisi, isi snapshot dan
berkasnya dihapus. Materi asal dan salinan guru lain tidak berubah. Materi
yang sama boleh dibagikan lagi setelahnya.
`{"message": "Materi ditarik dari bank", "entry_id": "...", "title": "..."}`.

### POST `/teacher/bank/{entry_id}/copy`

Body `{"subject_id": "..."}`, kelas milik guru sendiri (`404` kalau bukan).
Jawaban `201`:

```json
{ "material": { "id": "...", "title": "...", "is_published": false, "copied_from_bank_id": "...", "section_count": 5, "conversion": { "status": "ready" } }, "entry_id": "..." }
```

Salinan menyimpan `curriculum_cp_kode` dan `ai_generated` dari entri. `500`
kalau berkas gagal disalin; tidak ada materi setengah jadi.

### Tabel dan RLS (migrasi 010)

- `materials`: kolom `curriculum_cp_kode`, `ai_generated`,
  `copied_from_bank_id`, dan `source_type` `'curriculum'`.
- `material_bank_entries`, `material_bank_sections`, `material_bank_images`.
- RLS aktif tanpa policy, dan hak `anon`/`authenticated` dicabut: hanya
  backend (service role) yang bisa membaca dan menulis. Backend memeriksa
  peran guru, pemilik entri, dan pemilik kelas.
