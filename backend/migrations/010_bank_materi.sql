-- Bank materi sesuai Kurikulum Merdeka.
-- Jalankan sekali di Supabase > SQL Editor, setelah 009. Aman dijalankan ulang.

-- 1. Materi dari kurikulum (AI) ------------------------------------------------
-- Materi yang disusun Gemini dari satu Capaian Pembelajaran. Kode CP buatan
-- APREVO (backend/curriculum/cp/*.json), misalnya 'MAT.D.ALJ'. Data CP ada di
-- backend, bukan di database, jadi kolom ini teks biasa tanpa foreign key.

alter table public.materials
  add column if not exists curriculum_cp_kode text,
  add column if not exists ai_generated boolean not null default false;

alter table public.materials
  drop constraint if exists materials_source_type_check,
  add constraint materials_source_type_check check (
    source_type in (
      'pdf', 'docx', 'pptx', 'xlsx', 'csv', 'txt', 'md', 'image', 'audio',
      'video', 'text', 'curriculum'
    )
  );

-- Segarkan cache skema PostgREST ------------------------------------------------
notify pgrst, 'reload schema';
