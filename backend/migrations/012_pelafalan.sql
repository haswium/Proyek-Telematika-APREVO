-- Kamus pelafalan singkatan per kelas, untuk screen reader.
--
-- Aplikasi punya daftar bawaan (lib/services/pronunciation.dart). Guru bisa
-- menambah singkatan khusus sekolahnya atau mengubah cara baca bawaan untuk
-- kelasnya. Hanya kata utuh yang ditulis persis seperti `term` yang diganti,
-- jadi `term` wajib memuat paling sedikit dua huruf besar.

create table if not exists public.subject_pronunciations (
  subject_id uuid not null references public.subjects(id) on delete cascade,
  term text not null check (
    term ~ '^[A-Z][A-Za-z0-9]{1,11}$'
    and length(regexp_replace(term, '[^A-Z]', '', 'g')) >= 2
  ),
  reading text not null check (
    reading ~ '^[A-Za-z'' -]+$' and length(btrim(reading)) between 1 and 60
  ),
  updated_by uuid not null references public.users(id),
  updated_at timestamptz not null default now(),
  primary key (subject_id, term)
);

-- Backend memakai service role. RLS tanpa policy menutup akses kunci anon dan
-- akun yang login langsung ke Supabase.
alter table public.subject_pronunciations enable row level security;
