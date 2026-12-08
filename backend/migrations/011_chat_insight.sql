-- Chat AI siswa (teks dan suara) dan insight AI untuk guru.
-- Jalankan sekali di Supabase > SQL Editor, setelah 010. Aman dijalankan ulang,
-- juga kalau tabel chat_history sudah pernah dibuat manual.

-- 1. Chat AI siswa ---------------------------------------------------------------
-- Dua baris per tanya jawab: role 'user' (pertanyaan; untuk pertanyaan suara
-- berisi transkrip dari Gemini) dan role 'assistant' (jawaban). `blocked` =
-- jawaban ditahan karena mirip soal kuis yang tenggatnya belum lewat. Batas
-- harian dihitung dari baris 'user' sejak 00.00 WIB.

create table if not exists public.chat_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  material_id uuid not null references public.materials(id) on delete cascade,
  role text not null,
  content text not null default '',
  created_at timestamptz not null default now()
);

alter table public.chat_history
  add column if not exists subject_id uuid references public.subjects(id) on delete cascade,
  add column if not exists is_voice boolean not null default false,
  add column if not exists blocked boolean not null default false;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'chat_history_role_check'
  ) then
    alter table public.chat_history
      add constraint chat_history_role_check check (role in ('user', 'assistant'));
  end if;
end $$;

create index if not exists chat_history_user_day
  on public.chat_history (user_id, role, created_at);

create index if not exists chat_history_material
  on public.chat_history (material_id, user_id, created_at);

alter table public.chat_history enable row level security;
revoke all on public.chat_history from anon, authenticated;

-- 2. Insight AI untuk guru -------------------------------------------------------
-- Insight kelas (student_id kosong) atau satu siswa, dibuat Gemini dari nilai,
-- soal yang paling banyak salah, presensi, dan pertanyaan siswa ke chat AI.
-- `data` berisi hasil yang sudah dicek backend (ringkasan, materi atau soal
-- yang perlu dijelaskan ulang, siswa yang perlu perhatian, siswa yang naik
-- paling banyak, kekuatan, dan saran tindakan). Setiap "Buat ulang" menambah
-- baris baru; aplikasi menampilkan yang terbaru.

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
