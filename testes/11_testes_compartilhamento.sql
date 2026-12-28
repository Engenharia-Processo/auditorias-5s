-- Testes da v1.8 (migration 16): link oficial do aplicativo, so do Administrador Mestre.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000a1', 'mestre@login.5s'),
 ('00000000-0000-0000-0000-0000000000a2', 'analista@login.5s'),
 ('00000000-0000-0000-0000-0000000000a3', 'gestor@login.5s');
\i testes/apoio_usuarios.sql
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000a1', 'Mestre', 'mestre', null, 'admin');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000a2', 'Analista', 'analista', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000a3', 'Gestor Usuarios', 'gestor', null, 'consulta');
-- analista com tudo de Usuarios e Seguranca nao vira dono do link
insert into usuarios_permissoes (usuario_id, permissao, nivel) values
  ('00000000-0000-0000-0000-0000000000a3', 'usuarios', 'administrar'), ('00000000-0000-0000-0000-0000000000a3', 'seguranca', 'administrar')
  on conflict do nothing;
create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', case when p_id is null then '{"role":"anon"}' else json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p_id, 'role', 'authenticated')::text end, false); end $$;
create or replace function pg_temp.salvar(p_quem text, p_url text) returns text language plpgsql as $$
begin perform pg_temp.como(p_quem); set local role authenticated; perform salvar_link_aplicativo(p_url); reset role; return 'ok';
exception when insufficient_privilege then reset role; return 'negado'; when invalid_parameter_value then reset role; return 'invalido: ' || sqlerrm; end $$;
create or replace function pg_temp.ler(p_quem text) returns text language plpgsql as $$
declare v text; begin perform pg_temp.como(p_quem); set local role authenticated; select url_app into v from link_aplicativo(); reset role; return coalesce(v, '(vazio)');
exception when insufficient_privilege then reset role; return 'negado'; end $$;

\echo 1. Sem link cadastrado
do $$ begin if pg_temp.ler('a1') <> '(vazio)' then raise exception 'FALHA 1'; end if; end $$;
\echo    OK
\echo 2. Validacoes: vazio, formato invalido
do $$ declare x text; begin
  foreach x in array array['', '   ', 'abc', 'www.hennings.com.br', 'ftp://hennings.com.br', 'https://', 'https://com espaco.br', 'javascript:alert(1)', 'https://<script>'] loop
    if pg_temp.salvar('a1', x) not like 'invalido:%' then raise exception 'FALHA 2: aceitou %', x; end if;
  end loop;
  if exists (select 1 from configuracao_compartilhamento) then raise exception 'FALHA 2b: gravou'; end if;
end $$;
\echo    OK
\echo 3. Mestre cadastra, recupera e atualiza; historico no registro de acoes
do $$ begin
  if pg_temp.salvar('a1', 'https://engenharia-processo.github.io/auditorias-5s/') <> 'ok' then raise exception 'FALHA 3a'; end if;
  if pg_temp.ler('a1') <> 'https://engenharia-processo.github.io/auditorias-5s/' then raise exception 'FALHA 3b'; end if;
  if pg_temp.salvar('a1', '  https://auditorias.hennings.com.br  ') <> 'ok' then raise exception 'FALHA 3c'; end if;
  if pg_temp.ler('a1') <> 'https://auditorias.hennings.com.br' then raise exception 'FALHA 3d: %', pg_temp.ler('a1'); end if;
  if (select count(*) from configuracao_compartilhamento) <> 1 then raise exception 'FALHA 3e: mais de uma linha'; end if;
  if (select count(*) from registro_acoes where acao = 'salvou o link do aplicativo') <> 2 then raise exception 'FALHA 3f'; end if;
  if (select detalhes ->> 'antes' from registro_acoes where acao = 'salvou o link do aplicativo' order by id desc limit 1) <> 'https://engenharia-processo.github.io/auditorias-5s/' then raise exception 'FALHA 3g'; end if;
end $$;
\echo    OK
\echo 4. Somente o Mestre: analista, analista com Usuarios/Seguranca e anonimo nao leem nem alteram
do $$ begin
  if pg_temp.salvar('a2', 'https://outro.exemplo.com') <> 'negado' or pg_temp.salvar('a3', 'https://outro.exemplo.com') <> 'negado' then raise exception 'FALHA 4a'; end if;
  if pg_temp.ler('a2') <> 'negado' or pg_temp.ler('a3') <> 'negado' then raise exception 'FALHA 4b'; end if;
  if pg_temp.ler('a1') <> 'https://auditorias.hennings.com.br' then raise exception 'FALHA 4c: alterado'; end if;
end $$;
select pg_temp.como(null);
set role anon;
do $$ begin
  begin perform salvar_link_aplicativo('https://x.exemplo.com'); raise exception 'FALHA 4d'; exception when insufficient_privilege then null; end;
  begin perform 1 from configuracao_compartilhamento; raise exception 'FALHA 4e'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.como('a2');
set role authenticated;
do $$ begin
  begin update configuracao_compartilhamento set url_app = 'https://x.exemplo.com'; raise exception 'FALHA 4f'; exception when insufficient_privilege then null; end;
end $$;
reset role;
\echo    OK
\echo 5. Nada mais mudou: permissoes e perfis iguais
do $$ begin
  if (select count(*) from permissoes) <> 18 then raise exception 'FALHA 5a: catalogo mudou'; end if;
  if (select administrador_mestre from usuarios where id = '00000000-0000-0000-0000-0000000000a3') then raise exception 'FALHA 5b'; end if;
end $$;
\echo    OK
do $$ begin if public.versao_banco() <> '1.10.0' then raise exception 'FALHA: versao'; end if; end $$;
select 'TESTES DA V1.8 PASSARAM' as resultado;
