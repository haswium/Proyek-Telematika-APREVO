-- Materi video (MP4, MOV, WEBM). Suaranya ditranskrip Gemini, video aslinya
-- disimpan di bucket material-files dan diputar siswa lewat signed URL.
-- Jalankan sekali di Supabase > SQL Editor, setelah 008. Aman dijalankan ulang.

-- 1. source_type boleh 'video' ------------------------------------------------
-- Durasi video disimpan di kolom audio_duration_seconds (maks. 900 detik,
-- constraint dari 008 tetap berlaku).

alter table public.materials
  drop constraint if exists materials_source_type_check,
  add constraint materials_source_type_check check (
    source_type in (
      'pdf', 'docx', 'pptx', 'xlsx', 'csv', 'txt', 'md', 'image', 'audio',
      'video', 'text'
    )
  );

-- 2. Bucket material-files: 50 MB dan jenis video -----------------------------
-- 50 MB adalah batas file tunggal Supabase paket gratis.

do $$
begin
  update storage.buckets
    set file_size_limit = 52428800, -- 50 MB, sama dengan batas video di backend
        allowed_mime_types = array[
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          'text/csv',
          'text/plain',
          'text/markdown',
          'image/jpeg',
          'image/png',
          'audio/mpeg',
          'audio/mp4',
          'audio/wav',
          'audio/ogg',
          'video/mp4',
          'video/quicktime',
          'video/webm'
        ]
    where id = 'material-files';
exception when insufficient_privilege then
  raise notice 'Bucket material-files tidak bisa diubah lewat SQL (izin). Ubah manual di Storage: batas 50 MB, tambahkan video/mp4, video/quicktime, video/webm.';
end
$$;

-- 3. Segarkan cache skema PostgREST --------------------------------------------
notify pgrst, 'reload schema';
