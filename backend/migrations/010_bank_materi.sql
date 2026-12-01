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

-- 2. Bank materi bersama -------------------------------------------------------
-- Guru membagikan materi terbit ke bank sebagai salinan (snapshot): halaman,
-- gambar, dan file media disalin, jadi materi asli bisa terus diubah tanpa
-- mengubah isi bank. Guru lain menyalin entri bank ke kelasnya sebagai draf
-- baru yang juga berdiri sendiri. Menarik entri (withdrawn_at) menghapus isi
-- snapshot; salinan yang sudah dibuat guru lain tetap ada.

create table if not exists public.material_bank_entries (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.users(id) on delete cascade,
  -- Materi asal, untuk "Perbarui isi". Kosong kalau materinya sudah dihapus.
  source_material_id uuid references public.materials(id) on delete set null,
  title text not null check (char_length(title) between 1 and 200),
  description text not null default '' check (char_length(description) <= 1000),
  mapel text not null,
  kelas integer not null check (kelas between 1 and 12),
  cp_kode text not null,
  elemen text not null,
  source_type text not null default 'pdf',
  -- File audio atau video salinan di bucket material-files.
  source_path text,
  audio_duration_seconds integer,
  ai_generated boolean not null default false,
  page_count integer not null default 0,
  -- Teks huruf kecil untuk pencarian kata kunci.
  search_text text not null default '',
  use_count integer not null default 0 check (use_count >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  withdrawn_at timestamptz
);

create index if not exists material_bank_entries_filter
  on public.material_bank_entries (mapel, kelas)
  where withdrawn_at is null;

create index if not exists material_bank_entries_owner
  on public.material_bank_entries (owner_id);

-- Satu entri aktif per materi asal.
create unique index if not exists material_bank_entries_active_source
  on public.material_bank_entries (source_material_id)
  where withdrawn_at is null and source_material_id is not null;

create table if not exists public.material_bank_sections (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid not null references public.material_bank_entries(id) on delete cascade,
  position integer not null check (position >= 1),
  title text not null,
  content text not null default '',
  image_count integer not null default 0,
  unique (entry_id, position)
);

create table if not exists public.material_bank_images (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid not null references public.material_bank_entries(id) on delete cascade,
  image_key text not null,
  page_number integer,
  -- Salinan gambar di bucket material-images (bank/<entry_id>/images/...).
  image_url text not null,
  description text,
  is_decorative boolean not null default false,
  unique (entry_id, image_key)
);

-- Materi kelas yang disalin dari bank.
alter table public.materials
  add column if not exists copied_from_bank_id uuid
    references public.material_bank_entries(id) on delete set null;

-- RLS aktif tanpa policy: kunci anon dan authenticated tidak bisa membaca
-- atau menulis apa pun. Semua akses lewat backend (service role), yang
-- memeriksa peran guru, pemilik entri, dan pemilik kelas.
alter table public.material_bank_entries enable row level security;
alter table public.material_bank_sections enable row level security;
alter table public.material_bank_images enable row level security;

revoke all on public.material_bank_entries from anon, authenticated;
revoke all on public.material_bank_sections from anon, authenticated;
revoke all on public.material_bank_images from anon, authenticated;

-- Segarkan cache skema PostgREST ------------------------------------------------
notify pgrst, 'reload schema';
