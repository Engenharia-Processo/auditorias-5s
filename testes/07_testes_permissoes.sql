-- Testes do modulo de usuarios, autenticacao e permissoes individuais (migration 12, v1.4.0).
-- Banco novo: migrations + seed. Cada bloco falha (raise) se algo estiver errado.
\set ON_ERROR_STOP 1
\i testes/apoio_usuarios.sql

-- P  = administrador principal
-- A1 = analista da Matriz, so com Relatorios
-- A2 = analista da Matriz que recebera algumas permissoes administrativas
-- AU = auditor da Matriz
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000c1', 'Edison Principal', 'edison', null, 'admin');
insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000c2', 'a1@login.5s'), ('00000000-0000-0000-0000-0000000000c3', 'a2@login.5s'),
 ('00000000-0000-0000-0000-0000000000c4', 'au@login.5s');
insert into usuarios (id, nome, login, perfil) values
 ('00000000-0000-0000-0000-0000000000c2', 'Analista Um', 'analista1', 'analista'),
 ('00000000-0000-0000-0000-0000000000c3', 'Analista Dois', 'analista2', 'analista'),
 ('00000000-0000-0000-0000-0000000000c4', 'Auditor Tres', 'auditor3', 'auditor');
insert into auditores (nome, usuario_id) values ('Auditor Tres', '00000000-0000-0000-0000-0000000000c4');

create or replace function pg_temp.como(p_id uuid) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, false); end $$;
grant execute on function pg_temp.como(uuid) to authenticated, anon;
create or replace function pg_temp.id(k text) returns uuid language sql immutable as $$
  select case k when 'P' then '00000000-0000-0000-0000-0000000000c1' when 'A1' then '00000000-0000-0000-0000-0000000000c2'
                when 'A2' then '00000000-0000-0000-0000-0000000000c3' when 'AU' then '00000000-0000-0000-0000-0000000000c4' end::uuid $$;
grant execute on function pg_temp.id(text) to authenticated, anon;
-- leitura direta (como dono) para conferir o que ficou gravado
create or replace function pg_temp.perms(k text) returns text[] language sql security definer as $$
  select coalesce(array_agg(permissao order by permissao), '{}') from public.usuarios_permissoes where usuario_id = pg_temp.id(k) $$;
create or replace function pg_temp.unids(k text) returns smallint[] language sql security definer as $$
  select coalesce(array_agg(unidade_id order by unidade_id), '{}') from public.usuarios_unidades where usuario_id = pg_temp.id(k) $$;
create or replace function pg_temp.banido(k text) returns boolean language sql security definer as $$
  select banned_until is not null from auth.users where id = pg_temp.id(k) $$;
grant execute on function pg_temp.perms(text), pg_temp.unids(text), pg_temp.banido(text) to authenticated;
-- salvar usuario mantendo nome/situacao/auditor e mudando so o que for passado
create or replace function pg_temp.salvar(k text, p_perfil text, p_unid smallint[], p_perm text[], p_ativo boolean default true, p_bloq boolean default false)
returns void language sql as $$
  select public.admin_salvar_usuario(pg_temp.id(k), (select nome from public.usuarios where id = pg_temp.id(k)), p_perfil, p_ativo, p_bloq,
    p_unid, (select id from public.auditores where usuario_id = pg_temp.id(k)), p_perm) $$;
grant execute on function pg_temp.salvar(text, text, smallint[], text[], boolean, boolean) to authenticated;

set role authenticated;

\echo 0. Novos usuarios comecam sem permissoes e sem acesso a dados
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if cardinality(public.minhas_permissoes()) <> 0 or (select count(*) from setores) <> 0 or (select count(*) from unidades) <> 0 then
    raise exception 'FALHA 0: usuario sem permissoes enxergou dados'; end if;
end $$;
\echo    OK

\echo 1. O administrador principal acessa todas as funcionalidades administrativas
select pg_temp.como(pg_temp.id('P'));
do $$ declare c text; begin
  if not public.e_principal() then raise exception 'FALHA 1a: principal nao reconhecido'; end if;
  for c in select codigo from permissoes loop
    if not public.tem_permissao(c) then raise exception 'FALHA 1b: principal sem %', c; end if;
  end loop;
  if (select count(*) from admin_listar_usuarios()) <> 4 then raise exception 'FALHA 1c: lista de usuarios'; end if;
  if not (public.pode_gerenciar_usuario('criar', null, '{1,2}') and public.pode_gerenciar_usuario('redefinir_senha', pg_temp.id('A1'))) then
    raise exception 'FALHA 1d: criar/redefinir senha'; end if;
  if (select count(*) from unidades) <> (select count(*) from public.unidades) or (select count(*) from setores) = 0 then raise exception 'FALHA 1e'; end if;
  perform salvar_configuracao_backup(true, 1::smallint, 3::smallint, 3::smallint, null, null);
  -- define os acessos iniciais
  perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios.consultar']);
  perform pg_temp.salvar('A2', 'analista', '{1}', array['relatorios.consultar', 'usuarios.permissoes', 'usuarios.unidades']);
  perform pg_temp.salvar('AU', 'auditor', '{1}', array['auditorias.realizar', 'relatorios.consultar']);
  if pg_temp.perms('A2') <> array['relatorios.consultar', 'usuarios.permissoes', 'usuarios.unidades'] then raise exception 'FALHA 1f'; end if;
end $$;
\echo    OK

\echo 2. Analista nao acessa o gerenciamento de usuarios sem autorizacao
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  begin perform 1 from admin_listar_usuarios(); raise exception 'FALHA 2a'; exception when insufficient_privilege then null; end;
  begin perform pg_temp.salvar('AU', 'auditor', '{1}', array['auditorias.realizar']); raise exception 'FALHA 2b';
  exception when insufficient_privilege then null; end;
  if public.pode_gerenciar_usuario('criar') or public.pode_gerenciar_usuario('redefinir_senha', pg_temp.id('AU')) then raise exception 'FALHA 2c'; end if;
  if (select count(*) from usuarios) <> 1 then raise exception 'FALHA 2d: viu outros usuarios'; end if;
  begin perform 1 from historico_backups; if (select count(*) from configuracao_backup) <> 0 then raise exception 'FALHA 2e'; end if; end;
  begin perform salvar_configuracao_backup(true, 2::smallint, 3::smallint, 3::smallint, null, null); raise exception 'FALHA 2f';
  exception when insufficient_privilege then null; end;
  if (select count(*) from registro_acoes) <> 0 then raise exception 'FALHA 2g: viu o registro de acoes'; end if;
end $$;
\echo    OK

\echo 3. Auditor nao acessa funcionalidades administrativas sem autorizacao
select pg_temp.como(pg_temp.id('AU'));
do $$ begin
  begin perform 1 from admin_listar_usuarios(); raise exception 'FALHA 3a'; exception when insufficient_privilege then null; end;
  begin insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id)
    values (1, date_trunc('month', now())::date, (select id from setores where unidade_id = 1 limit 1), date_trunc('month', now())::date + 3,
            (select id from auditores where usuario_id = pg_temp.id('AU')));
    raise exception 'FALHA 3b: auditor programou o cronograma'; exception when insufficient_privilege then null; end;
  begin perform fechar_competencia(1::smallint, date_trunc('month', now())::date, true); raise exception 'FALHA 3c';
  exception when insufficient_privilege then null; end;
  begin perform apurar_premiacoes(1::smallint, 2026); raise exception 'FALHA 3d'; exception when insufficient_privilege then null; end;
  begin update setores set nome = nome where unidade_id = 1; if found then raise exception 'FALHA 3e: alterou setor'; end if;
  exception when insufficient_privilege then null; end;
  begin insert into unidades (codigo, nome) values ('X1', 'X'); raise exception 'FALHA 3f'; exception when insufficient_privilege then null; end;
  if public.pode_ver_premiacoes(1::smallint) then raise exception 'FALHA 3g'; end if;
end $$;
\echo    OK

\echo 4. Analista nao modifica as proprias permissoes
select pg_temp.como(pg_temp.id('A2'));
do $$ begin
  begin perform pg_temp.salvar('A2', 'analista', '{1,2}', array['relatorios.consultar', 'usuarios.permissoes', 'usuarios.unidades', 'gestao.consultar', 'usuarios.criar']);
    raise exception 'FALHA 4a'; exception when insufficient_privilege then null; end;
  begin insert into usuarios_permissoes (usuario_id, permissao) values (pg_temp.id('A2'), 'usuarios.criar'); raise exception 'FALHA 4b';
  exception when insufficient_privilege then null; end;
  begin update usuarios set perfil = 'admin' where id = pg_temp.id('A2'); raise exception 'FALHA 4c';
  exception when insufficient_privilege then null; end;
  begin insert into usuarios_unidades values (pg_temp.id('A2'), 2); raise exception 'FALHA 4d'; exception when insufficient_privilege then null; end;
  if pg_temp.perms('A2') <> array['relatorios.consultar', 'usuarios.permissoes', 'usuarios.unidades'] or pg_temp.unids('A2') <> '{1}' then
    raise exception 'FALHA 4e: permissoes mudaram'; end if;
end $$;
\echo    OK

\echo 5. Auditor nao modifica as proprias permissoes
select pg_temp.como(pg_temp.id('AU'));
do $$ begin
  begin perform pg_temp.salvar('AU', 'analista', '{1,2}', array['auditorias.realizar', 'gestao.consultar']); raise exception 'FALHA 5a';
  exception when insufficient_privilege then null; end;
  begin insert into usuarios_permissoes (usuario_id, permissao) values (pg_temp.id('AU'), 'gestao.consultar'); raise exception 'FALHA 5b';
  exception when insufficient_privilege then null; end;
  begin delete from usuarios_permissoes where usuario_id = pg_temp.id('AU'); raise exception 'FALHA 5c';
  exception when insufficient_privilege then null; end;
  begin perform confirmar_troca_senha(); exception when others then null; end;
  if pg_temp.perms('AU') <> array['auditorias.realizar', 'relatorios.consultar'] then raise exception 'FALHA 5d'; end if;
end $$;
\echo    OK

\echo 6. Ninguem concede permissoes a outro usuario sem autorizacao
select pg_temp.como(pg_temp.id('A2'));   -- tem usuarios.permissoes e usuarios.unidades, so na Matriz
do $$ begin
  -- permissao que ele nao tem
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios.consultar', 'gestao.consultar']); raise exception 'FALHA 6a';
  exception when insufficient_privilege then null; end;
  -- permissao administrativa (mesmo tendo)
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios.consultar', 'usuarios.permissoes']); raise exception 'FALHA 6b';
  exception when insufficient_privilege then null; end;
  -- permissao exclusiva
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios.consultar', 'permissoes.conceder']); raise exception 'FALHA 6c';
  exception when insufficient_privilege then null; end;
  -- unidade que ele nao tem
  begin perform pg_temp.salvar('A1', 'analista', '{1,2}', array['relatorios.consultar']); raise exception 'FALHA 6d';
  exception when insufficient_privilege then null; end;
  -- editar, ativar ou bloquear sem usuarios.editar
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios.consultar'], true, true); raise exception 'FALHA 6e';
  exception when insufficient_privilege then null; end;
  -- tornar alguem administrador
  begin perform pg_temp.salvar('A1', 'admin', '{1}', array['relatorios.consultar']); raise exception 'FALHA 6f';
  exception when invalid_parameter_value then null; end;
  -- mexer no administrador principal
  begin perform admin_salvar_usuario(pg_temp.id('P'), 'X', 'analista', false, false, '{}', null, '{}'); raise exception 'FALHA 6g';
  exception when insufficient_privilege then null; end;
  if public.pode_gerenciar_usuario('redefinir_senha', pg_temp.id('P')) then raise exception 'FALHA 6h'; end if;
  if exists (select 1 from admin_listar_usuarios() where principal) then raise exception 'FALHA 6i: delegado viu o principal'; end if;
  if pg_temp.perms('A1') <> array['relatorios.consultar'] or pg_temp.unids('A1') <> '{1}' then raise exception 'FALHA 6j'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
do $$ begin
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios.consultar', 'permissoes.conceder']); raise exception 'FALHA 6k: concedeu exclusiva';
  exception when insufficient_privilege then null; end;
end $$;
\echo    OK

\echo 7. O administrador principal altera qualquer permissao individual
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{1}', array['relatorios.consultar', 'cronograma.gerenciar', 'premiacoes.consultar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if not public.tem_permissao('cronograma.gerenciar') or not public.pode_ver_premiacoes(1::smallint) then raise exception 'FALHA 7a'; end if;
  insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id)
  values (1, date_trunc('month', now() at time zone 'America/Sao_Paulo')::date,
          (select id from setores where unidade_id = 1 and ativo order by id limit 1),
          date_trunc('month', now() at time zone 'America/Sao_Paulo')::date + 5, (select id from auditores where usuario_id = pg_temp.id('AU')));
end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{1}', array['relatorios.consultar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if public.tem_permissao('cronograma.gerenciar') or public.pode_ver_premiacoes(1::smallint) then raise exception 'FALHA 7b: permissao retirada continuou'; end if;
  begin update cronograma set observacoes = 'x' where unidade_id = 1; if found then raise exception 'FALHA 7c'; end if;
  exception when insufficient_privilege then null; end;
end $$;
-- delegado (A2) concede so o que ele tem, dentro das suas unidades
select pg_temp.como(pg_temp.id('A2'));
select pg_temp.salvar('AU', 'auditor', '{1}', array['auditorias.realizar']);
do $$ begin if pg_temp.perms('AU') <> array['auditorias.realizar'] then raise exception 'FALHA 7d'; end if; end $$;
\echo    OK

\echo 8. O administrador principal libera e bloqueia unidades
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if exists (select 1 from setores where unidade_id <> 1) or public.pode_ver_unidade(2::smallint) then raise exception 'FALHA 8a: viu unidade nao liberada'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{1,2}', array['relatorios.consultar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if not exists (select 1 from setores where unidade_id = 2) then raise exception 'FALHA 8b: unidade liberada nao apareceu'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios.consultar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if exists (select 1 from setores where unidade_id = 1) or not exists (select 1 from setores where unidade_id = 2) then raise exception 'FALHA 8c'; end if;
end $$;
-- A2 nao gerencia mais A1 (A1 so na Fabril, A2 so na Matriz)
select pg_temp.como(pg_temp.id('A2'));
do $$ begin
  begin perform pg_temp.salvar('A1', 'analista', '{1,2}', array['relatorios.consultar']); raise exception 'FALHA 8d';
  exception when insufficient_privilege then null; end;
end $$;
\echo    OK

\echo 9. Alteracoes administrativas ficam registradas (quem, o que, quando)
reset role;
do $$ declare r record; begin
  select * into r from registro_acoes where acao = 'alterou acesso do usuário' and registro_id = pg_temp.id('A1')::text order by id desc limit 1;
  if r.usuario_id is distinct from pg_temp.id('P') or r.criado_em is null then raise exception 'FALHA 9a: responsavel/data'; end if;
  if r.detalhes -> 'antes' ->> 'unidades' <> '[1, 2]' or r.detalhes -> 'depois' ->> 'unidades' <> '[2]' then raise exception 'FALHA 9b: %', r.detalhes; end if;
  if not exists (select 1 from registro_acoes where tabela = 'usuarios_permissoes' and acao = 'excluiu' and usuario_id = pg_temp.id('P')
                   and detalhes ->> 'permissao' = 'cronograma.gerenciar') then raise exception 'FALHA 9c: retirada de permissao'; end if;
  if not exists (select 1 from registro_acoes where tabela = 'usuarios_permissoes' and acao = 'excluiu' and usuario_id = pg_temp.id('A2')) then
    raise exception 'FALHA 9d: alteracao do delegado'; end if;
end $$;
set role authenticated;
\echo    OK

\echo 10. As permissoes continuam valendo apos novo login
select pg_temp.como(null::uuid);
select pg_temp.como(pg_temp.id('A1'));   -- nova sessao (novo token)
do $$ declare p record; begin
  select * into p from meu_perfil();
  if p.permissoes <> array['relatorios.consultar'] or p.unidades <> '{2}' or p.principal then raise exception 'FALHA 10a: %', row_to_json(p); end if;
  if public.tem_permissao('cronograma.gerenciar') or not public.tem_permissao('relatorios.consultar') then raise exception 'FALHA 10b'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
do $$ declare p record; begin
  select * into p from meu_perfil();
  if not p.principal or cardinality(p.permissoes) <> (select count(*) from permissoes) then raise exception 'FALHA 10c'; end if;
end $$;
\echo    OK

\echo 11. Usuario inativo ou bloqueado nao entra e nao le nada
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios.consultar'], false, false);
do $$ begin if not pg_temp.banido('A1') then raise exception 'FALHA 11a: login de inativo continuou liberado'; end if; end $$;
select pg_temp.como(pg_temp.id('A1'));
do $$ begin if (select count(*) from setores) <> 0 or public.meu_papel() <> '' then raise exception 'FALHA 11b'; end if; end $$;
select pg_temp.como(pg_temp.id('P'));
-- reativar exige usuarios.editar: o principal tem
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios.consultar'], true, false);
do $$ begin if pg_temp.banido('A1') then raise exception 'FALHA 11c: reativado continuou bloqueado'; end if; end $$;
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios.consultar'], true, true);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin if (select count(*) from setores) <> 0 or not pg_temp.banido('A1') then raise exception 'FALHA 11d: bloqueado'; end if; end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios.consultar'], true, false);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin if (select count(*) from setores) = 0 or pg_temp.banido('A1') then raise exception 'FALHA 11e: desbloqueio'; end if;
  -- permissoes e unidades mantidas apos bloqueio
  if pg_temp.perms('A1') <> array['relatorios.consultar'] or pg_temp.unids('A1') <> '{2}' then raise exception 'FALHA 11f'; end if;
end $$;
\echo    OK

\echo 12. Administrador principal protegido em qualquer caminho
select pg_temp.como(pg_temp.id('P'));
do $$ begin
  perform admin_salvar_usuario(pg_temp.id('P'), 'Edison Ferreira', 'analista', false, true, '{}', null, '{}');   -- so o nome muda
  if not public.e_principal() then raise exception 'FALHA 12a: principal perdeu o acesso'; end if;
end $$;
reset role;
do $$ begin
  if (select nome from usuarios where administrador_principal) <> 'Edison Ferreira' then raise exception 'FALHA 12b'; end if;
  begin update usuarios set ativo = false where administrador_principal; raise exception 'FALHA 12c'; exception when insufficient_privilege then null; end;
  begin update usuarios set administrador_principal = false, perfil = 'analista' where administrador_principal; raise exception 'FALHA 12d';
  exception when insufficient_privilege then null; end;
  begin delete from usuarios where administrador_principal; raise exception 'FALHA 12e'; exception when insufficient_privilege then null; end;
  begin update usuarios set perfil = 'admin', administrador_principal = true where id = pg_temp.id('A2'); raise exception 'FALHA 12f';
  exception when insufficient_privilege or unique_violation then null; end;
  begin insert into usuarios_permissoes (usuario_id, permissao) values (pg_temp.id('A2'), 'permissoes.conceder'); raise exception 'FALHA 12g';
  exception when insufficient_privilege then null; end;
end $$;
set role authenticated;
\echo    OK

\echo 13. Senha temporaria: sem acesso ate trocar de verdade
reset role;
update auth.users set encrypted_password = 'hash-temporario' where id = pg_temp.id('AU');
update usuarios set trocar_senha = true where id = pg_temp.id('AU');
set role authenticated;
select pg_temp.como(pg_temp.id('AU'));
do $$ begin
  if (select count(*) from setores) <> 0 or public.pode_registrar(1::smallint) then raise exception 'FALHA 13a: acessou antes de trocar'; end if;
  begin perform confirmar_troca_senha(); raise exception 'FALHA 13b: liberou sem trocar a senha';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
update auth.users set encrypted_password = 'hash-novo' where id = pg_temp.id('AU');
set role authenticated;
select pg_temp.como(pg_temp.id('AU'));
select confirmar_troca_senha();
do $$ begin
  if (select count(*) from setores) = 0 or not public.pode_registrar(1::smallint) then raise exception 'FALHA 13c'; end if;
end $$;
\echo    OK

\echo 14. Nada exposto ao acesso anonimo
reset role;
do $$ declare f text; begin
  foreach f in array array['public.tem_permissao(text)', 'public.admin_listar_usuarios()', 'public.meu_perfil()', 'public.minhas_permissoes()',
    'public.admin_salvar_usuario(uuid, text, text, boolean, boolean, smallint[], integer, text[])', 'public.pode_gerenciar_usuario(text, uuid, smallint[])'] loop
    if has_function_privilege('anon', f, 'execute') then raise exception 'FALHA 14a: % exposta', f; end if;
  end loop;
  foreach f in array array['public.definir_login_liberado(uuid, boolean)', 'public.marca_senha_atual(uuid)'] loop
    if has_function_privilege('authenticated', f, 'execute') then raise exception 'FALHA 14b: % exposta', f; end if;
  end loop;
  if has_table_privilege('anon', 'public.permissoes', 'select') or has_table_privilege('authenticated', 'public.trocas_senha_pendentes', 'select')
     or has_table_privilege('authenticated', 'public.usuarios_permissoes', 'insert') or has_table_privilege('authenticated', 'public.usuarios', 'update') then
    raise exception 'FALHA 14c'; end if;
  if (select count(*) from usuarios where administrador_principal) <> 1 then raise exception 'FALHA 14d'; end if;
end $$;
\echo    OK

select 'TESTES DE PERMISSOES PASSARAM' as resultado;
