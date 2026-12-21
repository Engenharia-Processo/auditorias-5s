-- =====================================================================
-- 08 - ISOLAMENTO DO PROVEDOR (arquitetura modular)
--
-- Junta num unico modulo ("compatibilidade do provedor") tudo o que e
-- especifico do Supabase dentro do banco:
--   auth.uid()/auth.jwt()  -> quem esta logado
--   storage.objects        -> se uma foto foi enviada e o tamanho dela
-- O resto do banco (regras, funcoes, politicas) passa a chamar so estas
-- funcoes. Num banco novo, reescreve-se apenas este modulo
-- (ver docs/MIGRACAO.md, "Modulo de compatibilidade").
--
-- Nao altera tabelas, campos, dados nem regras: so troca, dentro das
-- funcoes e politicas, a chamada direta pela chamada ao modulo.
-- Pode ser rodada de novo sem efeito colateral.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Modulo de compatibilidade (UNICO lugar com auth.* e storage.*)
-- ---------------------------------------------------------------------
create or replace function public.usuario_atual()
returns uuid language sql stable set search_path = ''
as $$ select auth.uid() $$;
comment on function public.usuario_atual() is
  'COMPATIBILIDADE DO PROVEDOR: id do usuario logado. Supabase: auth.uid(). Em outro banco: ler da sessao/variavel de conexao definida pelo backend.';

create or replace function public.email_atual()
returns text language sql stable set search_path = ''
as $$ select lower(auth.jwt() ->> 'email') $$;
comment on function public.email_atual() is
  'COMPATIBILIDADE DO PROVEDOR: e-mail do usuario logado.';

create or replace function public.bucket_fotos()
returns text language sql immutable set search_path = ''
as $$ select 'fotos'::text $$;
comment on function public.bucket_fotos() is
  'COMPATIBILIDADE DO PROVEDOR: nome do repositorio de fotos. Deve ser igual a STORAGE_BUCKET.';

create or replace function public.arquivo_existe(p_caminho text)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from storage.objects o where o.bucket_id = public.bucket_fotos() and o.name = p_caminho) $$;
comment on function public.arquivo_existe(text) is
  'COMPATIBILIDADE DO PROVEDOR: a foto foi enviada ao armazenamento? Supabase: storage.objects. Em outro armazenamento: consultar o servico de arquivos ou uma tabela de controle.';

create or replace function public.tamanho_arquivo(p_caminho text)
returns integer language sql stable security definer set search_path = ''
as $$ select (o.metadata ->> 'size')::integer from storage.objects o where o.bucket_id = public.bucket_fotos() and o.name = p_caminho $$;
comment on function public.tamanho_arquivo(text) is
  'COMPATIBILIDADE DO PROVEDOR: tamanho em bytes da foto enviada.';

create or replace function public.ultimo_acesso_usuario(p_usuario uuid)
returns timestamptz language sql stable security definer set search_path = ''
as $$ select au.last_sign_in_at from auth.users au where au.id = p_usuario $$;
comment on function public.ultimo_acesso_usuario(uuid) is
  'COMPATIBILIDADE DO PROVEDOR: ultimo login do usuario. Em outro provedor: ler do servico de autenticacao ou de registro_acoes.';

revoke all on function public.arquivo_existe(text), public.tamanho_arquivo(text), public.ultimo_acesso_usuario(uuid) from public, anon;
grant execute on function public.usuario_atual(), public.email_atual(), public.bucket_fotos() to authenticated, anon;
grant execute on function public.arquivo_existe(text), public.tamanho_arquivo(text) to authenticated;
-- ultimo_acesso_usuario: so chamada de dentro de admin_listar_usuarios (security definer)

-- ---------------------------------------------------------------------
-- 2. Funcoes do sistema passam a usar o modulo
-- ---------------------------------------------------------------------
do $$
declare
  f record;
  def text;
  novo text;
begin
  for f in
    select p.oid, p.proname
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.prokind = 'f'
      and p.proname not in ('usuario_atual', 'email_atual', 'bucket_fotos', 'arquivo_existe', 'tamanho_arquivo', 'ultimo_acesso_usuario')
      and (p.prosrc like '%auth.uid()%' or p.prosrc like '%auth.jwt()%' or p.prosrc like '%storage.objects%' or p.prosrc like '%auth.users%')
  loop
    def := pg_get_functiondef(f.oid);
    novo := def;
    novo := replace(novo, 'lower(auth.jwt() ->> ''email'')', 'public.email_atual()');
    novo := replace(novo, 'auth.jwt() ->> ''email''', 'public.email_atual()');
    novo := replace(novo, 'auth.uid()', 'public.usuario_atual()');
    novo := replace(novo, 'not exists (select 1 from storage.objects o where o.bucket_id = ''fotos'' and o.name = i.caminho)',
                          'not public.arquivo_existe(i.caminho)');
    novo := replace(novo, '(select (o.metadata ->> ''size'')::integer from storage.objects o where o.bucket_id = ''fotos'' and o.name = i.caminho)',
                          'public.tamanho_arquivo(i.caminho)');
    novo := replace(novo, 'au.last_sign_in_at', 'public.ultimo_acesso_usuario(u.id)');
    novo := replace(novo, E'\n  left join auth.users au on au.id = u.id', '');
    if novo <> def then
      execute novo;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 3. Politicas de acesso das tabelas do sistema passam a usar o modulo
-- ---------------------------------------------------------------------
do $$
declare
  p record;
  cmd text;
begin
  for p in
    select schemaname, tablename, policyname, qual, with_check
    from pg_policies
    where schemaname = 'public'
      and (coalesce(qual, '') like '%auth.uid()%' or coalesce(with_check, '') like '%auth.uid()%')
  loop
    cmd := format('alter policy %I on %I.%I', p.policyname, p.schemaname, p.tablename);
    if p.qual is not null then
      cmd := cmd || ' using (' || replace(p.qual, 'auth.uid()', 'public.usuario_atual()') || ')';
    end if;
    if p.with_check is not null then
      cmd := cmd || ' with check (' || replace(p.with_check, 'auth.uid()', 'public.usuario_atual()') || ')';
    end if;
    execute cmd;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 4. Inventario: o que ainda depende do provedor (deve ser so o modulo)
-- ---------------------------------------------------------------------
create or replace view public.vw_dependencias_provedor
with (security_invoker = true) as
select 'funcao'::text as tipo, p.proname::text as nome,
       p.proname in ('usuario_atual', 'email_atual', 'bucket_fotos', 'arquivo_existe', 'tamanho_arquivo', 'ultimo_acesso_usuario') as modulo_compatibilidade
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and (p.prosrc like '%auth.%' or p.prosrc like '%storage.%')
union all
select 'politica', tablename || '.' || policyname, false
from pg_policies
where schemaname = 'public'
  and (coalesce(qual, '') ~ '\mauth\.' or coalesce(with_check, '') ~ '\mauth\.' or coalesce(qual, '') ~ '\mstorage\.');
comment on view public.vw_dependencias_provedor is
  'Inventario de dependencias do provedor no esquema public. Fora do modulo de compatibilidade deve estar vazio.';
revoke all on public.vw_dependencias_provedor from public, anon, authenticated;
