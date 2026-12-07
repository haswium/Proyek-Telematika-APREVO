-- Tanya Odi (tutor AI siswa) dan insight AI untuk guru.
-- Jalankan sekali di Supabase > SQL Editor, setelah 010. Aman dijalankan ulang.

-- 1. Tanya Odi ------------------------------------------------------------------
-- Satu baris per pertanyaan siswa tentang satu materi, beserta jawaban Odi.
-- `blocked` = jawaban ditahan karena mirip soal kuis yang tenggatnya belum
-- lewat. Batas harian dihitung dari created_at (WIB).

create table if not exists public.odi_questions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.users(id) on delete cascade,
  material_id uuid not null references public.materials(id) on delete cascade,
  subject_id uuid references public.subjects(id) on delete cascade,
  section_id uuid references public.material_sections(id) on delete set null,
  page_position integer,
  question text not null check (char_length(question) between 1 and 500),
  answer text not null default '',
  blocked boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists odi_questions_student_day
  on public.odi_questions (student_id, created_at);

create index if not exists odi_questions_material
  on public.odi_questions (material_id, created_at);

alter table public.odi_questions enable row level security;
revoke all on public.odi_questions from anon, authenticated;

-- 2. Insight AI untuk guru -------------------------------------------------------
-- Insight kelas (student_id kosong) atau satu siswa, dibuat Gemini dari nilai,
-- soal yang paling banyak salah, presensi, dan pertanyaan Tanya Odi. `data`
-- berisi hasil yang sudah dicek backend (ringkasan, materi atau soal yang
-- perlu dijelaskan ulang, siswa yang perlu perhatian, siswa yang naik paling
-- banyak, kekuatan, dan saran tindakan). Setiap "Buat ulang" menambah baris
-- baru; aplikasi menampilkan yang terbaru.

create table if not exists public.ai_insights (
  id uuid primary key default gen_random_uuid(),
  subject_id uuid not null references public.subjects(id) on delete cascade,
  student_id uuid references public.users(id) on delete cascade,
  created_by uuid references public.users(id) on delete set null,
  scope text not null check (scope in ('class', 'student')),
  data jsonb not null,
  created_at timestamptz not null default now()
);

create index if not exists ai_insights_subject
  on public.ai_insights (subject_id, student_id, created_at desc);

alter table public.ai_insights enable row level security;
revoke all on public.ai_insights from anon, authenticated;

-- Segarkan cache skema PostgREST ------------------------------------------------
notify pgrst, 'reload schema';
