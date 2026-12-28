-- Simula o minimo do Supabase para testar as migrations num Postgres local.
-- (Nao rode isto no Supabase de verdade.)
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create role dono login nosuperuser;          -- faz o papel do "postgres" do Supabase
grant anon, authenticated to dono;

create schema auth authorization dono;
create schema storage authorization dono;
grant usage on schema public, auth, storage to anon, authenticated;
grant create on schema public to dono;
grant create on database testes to dono;

-- Supabase concede tudo por padrao a anon/authenticated nas tabelas novas do public:
alter default privileges for role dono in schema public grant all on tables to anon, authenticated;
alter default privileges for role dono in schema public grant all on functions to anon, authenticated;

set role dono;
create table auth.users (
  id uuid primary key, email text, raw_app_meta_data jsonb default '{}', raw_user_meta_data jsonb default '{}',
  last_sign_in_at timestamptz, created_at timestamptz default now(), updated_at timestamptz,
  encrypted_password text, banned_until timestamptz);
create function auth.jwt() returns jsonb language sql stable as
  $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
create function auth.uid() returns uuid language sql stable as
  $$ select nullif(auth.jwt() ->> 'sub', '')::uuid $$;
grant execute on function auth.jwt(), auth.uid() to anon, authenticated;

create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
create table storage.objects (id uuid default gen_random_uuid() primary key, bucket_id text, name text, owner uuid, metadata jsonb default '{"size": 150000}');
create unique index if not exists objects_bucket_nome_uk on storage.objects (bucket_id, name);  -- como no Supabase
alter table storage.objects enable row level security;
grant select, insert, update, delete on storage.objects to authenticated;
grant select, insert on storage.objects to anon;   -- como no Supabase: o RLS decide
reset role;
