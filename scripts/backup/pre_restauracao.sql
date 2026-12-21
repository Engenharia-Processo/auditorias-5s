-- =====================================================================
-- Pre-requisitos para restaurar o backup num PostgreSQL que NAO e o Supabase
-- (servidor da empresa, ambiente de teste de restauracao).
-- Idempotente. Rodar no banco de destino ANTES do pg_restore.
--   - papeis usados nas permissoes (anon, authenticated, service_role)
--   - esquemas auth/storage minimos para o modulo de compatibilidade
--     (no servidor definitivo, reescreva as 6 funcoes do modulo: docs/MIGRACAO.md)
-- =====================================================================
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema if not exists auth;
create schema if not exists storage;
grant usage on schema auth, storage to anon, authenticated;

create table if not exists auth.users (
  id uuid primary key, email text, encrypted_password text, raw_app_meta_data jsonb default '{}', raw_user_meta_data jsonb default '{}',
  last_sign_in_at timestamptz, created_at timestamptz default now(), updated_at timestamptz);
create or replace function auth.jwt() returns jsonb language sql stable as
  $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
create or replace function auth.uid() returns uuid language sql stable as
  $$ select nullif(auth.jwt() ->> 'sub', '')::uuid $$;
grant execute on function auth.jwt(), auth.uid() to anon, authenticated;

create table if not exists storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
create table if not exists storage.objects (id uuid default gen_random_uuid() primary key, bucket_id text, name text, owner uuid,
  metadata jsonb default '{}', created_at timestamptz default now(), updated_at timestamptz default now());
create or replace function storage.foldername(name text) returns text[] language sql immutable as $$ select string_to_array(name, '/') $$;
create unique index if not exists objects_bucket_nome_uk on storage.objects (bucket_id, name);
grant select, insert, update, delete on storage.objects to authenticated;
