-- Migración inicial para verificación de identidad y almacenamiento privado
-- Proyecto Supabase: rnwpbpcbwcqaiqrpjpoe

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'comprador' check (role in ('comprador', 'vendedor', 'admin')),
  full_name text not null default '',
  username text not null default '',
  phone text not null default '',
  email text not null default '',
  id_number text not null default '',
  department text not null default '',
  city text not null default '',
  lat double precision,
  lng double precision,
  identity_status text not null default 'pendiente_revision_manual'
    check (identity_status in ('pendiente_revision_manual', 'en_revision_facial', 'verificada', 'rechazada')),
  account_status text not null default 'activa',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.identity_checks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  id_number text not null,
  front_doc_path text not null,
  back_doc_path text not null,
  selfie_path text not null,
  face_detected boolean not null default false,
  liveness_passed boolean not null default false,
  biometric_consent_at timestamptz not null,
  provider text not null default 'mlkit-local-plus-supabase',
  status text not null default 'en_revision_facial'
    check (status in ('en_revision_facial', 'aprobada', 'rechazada')),
  reviewer_notes text not null default '',
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.identity_checks enable row level security;

create policy "profiles_select_own" on public.profiles
  for select using (auth.uid() = user_id);

create policy "profiles_upsert_own" on public.profiles
  for insert with check (auth.uid() = user_id);

create policy "profiles_update_own" on public.profiles
  for update using (auth.uid() = user_id);

create policy "identity_checks_select_own" on public.identity_checks
  for select using (auth.uid() = user_id);

create policy "identity_checks_insert_own" on public.identity_checks
  for insert with check (auth.uid() = user_id);

-- Bucket privado para cédula y selfie (nunca público)
insert into storage.buckets (id, name, public)
values ('identity-docs', 'identity-docs', false)
on conflict (id) do nothing;

create policy "identity_docs_insert_own" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'identity-docs'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "identity_docs_select_own" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'identity-docs'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
