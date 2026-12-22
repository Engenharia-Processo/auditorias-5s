-- Testes do modulo de usuarios, autenticacao e permissoes individuais (migration 12, v1.4.0).
-- Banco novo: migrations + seed. Cada bloco falha (raise) se algo estiver errado.
\set ON_ERROR_STOP 1
\i testes/apoio_usuarios.sql

-- P  = Administrador Mestre
-- A1 = analista da Matriz, so com Relatorios
-- A2 = analista da Matriz que recebera algumas permissoes administrativas
-- AU = auditor da Matriz
-- AG = Agente 5S da Matriz
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000c1', 'Edison Mestre', 'edison', null, 'admin');
insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000c2', 'a1@login.5s'), ('00000000-0000-0000-0000-0000000000c3', 'a2@login.5s'),
 ('00000000-0000-0000-0000-0000000000c4', 'au@login.5s'), ('00000000-0000-0000-0000-0000000000c5', 'ag@login.5s');
insert into usuarios (id, nome, login, perfil, unidade_trabalho_id, setor_trabalho_id) values
 ('00000000-0000-0000-0000-0000000000c2', 'Analista Um', 'analista1', 'analista', null, null),
 ('00000000-0000-0000-0000-0000000000c3', 'Analista Dois', 'analista2', 'analista', null, null),
 ('00000000-0000-0000-0000-0000000000c4', 'Auditor Tres', 'auditor3', 'auditor', 1, (select id from setores where unidade_id = 1 order by id limit 1)),
 ('00000000-0000-0000-0000-0000000000c5', 'Agente Quatro', 'agente4', 'agente', 1, (select id from setores where unidade_id = 1 order by id offset 1 limit 1));
insert into auditores (nome, usuario_id) values ('Auditor Tres', '00000000-0000-0000-0000-0000000000c4');

create or replace function pg_temp.como(p_id uuid) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, false); end $$;
grant execute on function pg_temp.como(uuid) to authenticated, anon;
create or replace function pg_temp.id(k text) returns uuid language sql immutable as $$
  select case k when 'P' then '00000000-0000-0000-0000-0000000000c1' when 'A1' then '00000000-0000-0000-0000-0000000000c2'
                when 'A2' then '00000000-0000-0000-0000-0000000000c3' when 'AU' then '00000000-0000-0000-0000-0000000000c4'
                when 'AG' then '00000000-0000-0000-0000-0000000000c5' end::uuid $$;
grant execute on function pg_temp.id(text) to authenticated, anon;
-- leitura direta (como dono) para conferir o que ficou gravado
create or replace function pg_temp.perms(k text) returns text[] language sql security definer as $$
  select coalesce(array_agg(permissao || ':' || nivel || case when ativa then '' else ':suspensa' end order by permissao), '{}')
  from public.usuarios_permissoes where usuario_id = pg_temp.id(k) $$;
create or replace function pg_temp.unids(k text) returns smallint[] language sql security definer as $$
  select coalesce(array_agg(unidade_id order by unidade_id), '{}') from public.usuarios_unidades where usuario_id = pg_temp.id(k) $$;
create or replace function pg_temp.banido(k text) returns boolean language sql security definer as $$
  select banned_until is not null from auth.users where id = pg_temp.id(k) $$;
grant execute on function pg_temp.perms(text), pg_temp.unids(text), pg_temp.banido(text) to authenticated;
create or replace function pg_temp.dado(k text, c text) returns text language plpgsql security definer as $$
declare v text; begin execute format('select %I::text from public.usuarios where id = $1', c) into v using pg_temp.id(k); return v; end $$;
grant execute on function pg_temp.dado(text, text) to authenticated;
-- salvar usuario mantendo nome/auditor/setor e unidade de trabalho; permissoes como 'funcionalidade:tipo[:suspensa]'
create or replace function pg_temp.salvar(k text, p_perfil text, p_unid smallint[], p_perm text[], p_ativo boolean default true, p_bloq boolean default false)
returns void language sql as $$
  select public.admin_salvar_usuario(pg_temp.id(k), pg_temp.dado(k, 'nome'), p_perfil, p_ativo, p_bloq,
    p_unid, (select id from public.auditores where usuario_id = pg_temp.id(k)),
    pg_temp.dado(k, 'unidade_trabalho_id')::smallint, pg_temp.dado(k, 'setor_trabalho_id')::integer,
    coalesce((select jsonb_agg(jsonb_build_object('permissao', split_part(x, ':', 1), 'nivel', split_part(x, ':', 2), 'ativa', split_part(x, ':', 3) <> 'suspensa'))
              from unnest(p_perm) x), '[]'::jsonb)) $$;
grant execute on function pg_temp.salvar(text, text, smallint[], text[], boolean, boolean) to authenticated;

create or replace function pg_temp.setor(u int, n int default 0) returns int language sql security definer as $$
  select id from public.setores where unidade_id = u order by id offset n limit 1 $$;
grant execute on function pg_temp.setor(int, int) to authenticated;

set role authenticated;

\echo 0. Novos usuarios comecam sem permissoes e sem acesso a dados
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if cardinality(public.minhas_permissoes()) <> 0 or (select count(*) from setores) <> 0 or (select count(*) from unidades) <> 0 then
    raise exception 'FALHA 0: usuario sem permissoes enxergou dados'; end if;
end $$;
\echo    OK

\echo 1. Administrador Mestre: login e todas as funcionalidades administrativas
select pg_temp.como(pg_temp.id('P'));
do $$ declare c text; begin
  if not public.e_mestre() then raise exception 'FALHA 1a: mestre nao reconhecido'; end if;
  for c in select p.codigo || '.' || n from permissoes p cross join unnest(p.niveis) n loop
    if not public.tem_permissao(c) then raise exception 'FALHA 1b: mestre sem %', c; end if;
  end loop;
  if (select count(*) from admin_listar_usuarios()) <> 5 then raise exception 'FALHA 1c: lista de usuarios'; end if;
  if not (public.pode_gerenciar_usuario('criar', null, '{1,2}') and public.pode_gerenciar_usuario('redefinir_senha', pg_temp.id('A1'))) then
    raise exception 'FALHA 1d'; end if;
  if (select count(*) from unidades) <> (select count(*) from public.unidades) then raise exception 'FALHA 1e'; end if;
  perform salvar_configuracao_backup(true, 1::smallint, 3::smallint, 3::smallint, null, null);
  perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar']);
  perform pg_temp.salvar('A2', 'analista', '{1}', array['relatorios:visualizar', 'usuarios:administrar']);
  perform pg_temp.salvar('AU', 'auditor', '{1}', array['auditorias:cadastrar', 'relatorios:visualizar']);
  perform pg_temp.salvar('AG', 'agente', '{1}', array['gestao:visualizar', 'auditorias:consultar']);
  if pg_temp.perms('A2') <> array['relatorios:visualizar', 'usuarios:administrar'] then raise exception 'FALHA 1f: %', pg_temp.perms('A2'); end if;
end $$;
\echo    OK

\echo 2. Cadastro: campos obrigatorios, setor e unidade de trabalho, data de inclusao, Agente 5S independente
do $$ begin
  -- auditor e agente exigem unidade e setor de trabalho
  begin perform admin_salvar_usuario(pg_temp.id('AU'), 'Auditor Tres', 'auditor', true, false, '{1}', null, null, null, '[]'); raise exception 'FALHA 2a';
  exception when invalid_parameter_value then null; end;
  -- setor precisa ser da unidade de trabalho
  begin perform admin_salvar_usuario(pg_temp.id('AU'), 'Auditor Tres', 'auditor', true, false, '{1}', null, 1::smallint, pg_temp.setor(2), '[]'); raise exception 'FALHA 2b';
  exception when invalid_parameter_value then null; end;
  -- nome obrigatorio
  begin perform admin_salvar_usuario(pg_temp.id('A1'), ' ', 'analista', true, false, '{1}', null, null, null, '[]'); raise exception 'FALHA 2c';
  exception when invalid_parameter_value then null; end;
  -- Agente 5S nao realiza auditorias nem e vinculado a auditor do cronograma
  begin perform pg_temp.salvar('AG', 'agente', '{1}', array['auditorias:cadastrar']); raise exception 'FALHA 2d';
  exception when insufficient_privilege then null; end;
  begin perform admin_salvar_usuario(pg_temp.id('AG'), 'Agente Quatro', 'agente', true, false, '{1}', (select id from auditores limit 1),
    pg_temp.dado('AG', 'unidade_trabalho_id')::smallint, pg_temp.dado('AG', 'setor_trabalho_id')::int, '[]'); raise exception 'FALHA 2e';
  exception when invalid_parameter_value then null; end;
  -- alteracao do setor e da unidade de trabalho
  perform admin_salvar_usuario(pg_temp.id('AU'), 'Auditor Tres Silva', 'auditor', true, false, '{1}', (select id from auditores where usuario_id = pg_temp.id('AU')),
    2::smallint, pg_temp.setor(2, 3), '[{"permissao": "auditorias", "nivel": "cadastrar"}, {"permissao": "relatorios", "nivel": "visualizar"}]');
  if pg_temp.dado('AU', 'unidade_trabalho_id') <> '2' or pg_temp.dado('AU', 'setor_trabalho_id')::int <> pg_temp.setor(2, 3)
     or pg_temp.dado('AU', 'nome') <> 'Auditor Tres Silva' then raise exception 'FALHA 2f: alteracao'; end if;
  if (select criado_em from admin_listar_usuarios() where id = pg_temp.id('AG')) is null then raise exception 'FALHA 2g: data de inclusao'; end if;
  if (select perfil from admin_listar_usuarios() where id = pg_temp.id('AG')) <> 'agente'
     or (select setor_trabalho from admin_listar_usuarios() where id = pg_temp.id('AG')) is null then raise exception 'FALHA 2h: agente'; end if;
  -- tipo de acesso precisa existir na funcionalidade
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['gestao:excluir']); raise exception 'FALHA 2i';
  exception when invalid_parameter_value then null; end;
end $$;
\echo    OK

\echo 3. Analista nao acessa o gerenciamento de usuarios sem autorizacao
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  begin perform 1 from admin_listar_usuarios(); raise exception 'FALHA 3a'; exception when insufficient_privilege then null; end;
  begin perform pg_temp.salvar('AU', 'auditor', '{1}', array['auditorias:cadastrar']); raise exception 'FALHA 3b';
  exception when insufficient_privilege then null; end;
  if public.pode_gerenciar_usuario('criar') or public.pode_gerenciar_usuario('redefinir_senha', pg_temp.id('AU')) then raise exception 'FALHA 3c'; end if;
  if (select count(*) from usuarios) <> 1 then raise exception 'FALHA 3d: viu outros usuarios'; end if;
  if (select count(*) from configuracao_backup) <> 0 or (select count(*) from registro_acoes) <> 0 then raise exception 'FALHA 3e'; end if;
  begin perform salvar_configuracao_backup(true, 2::smallint, 3::smallint, 3::smallint, null, null); raise exception 'FALHA 3f';
  exception when insufficient_privilege then null; end;
end $$;
\echo    OK

\echo 4. Auditor e Agente 5S nao acessam funcionalidades administrativas sem autorizacao
select pg_temp.como(pg_temp.id('AU'));
do $$ begin
  begin perform 1 from admin_listar_usuarios(); raise exception 'FALHA 4a'; exception when insufficient_privilege then null; end;
  begin insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id)
    values (1, date_trunc('month', now())::date, pg_temp.setor(1), date_trunc('month', now())::date + 3, (select id from auditores where usuario_id = pg_temp.id('AU')));
    raise exception 'FALHA 4b: auditor programou o cronograma'; exception when insufficient_privilege then null; end;
  begin perform fechar_competencia(1::smallint, date_trunc('month', now())::date, true); raise exception 'FALHA 4c';
  exception when insufficient_privilege then null; end;
  begin perform apurar_premiacoes(1::smallint, 2026); raise exception 'FALHA 4d'; exception when insufficient_privilege then null; end;
  begin insert into unidades (codigo, nome) values ('X1', 'X'); raise exception 'FALHA 4e'; exception when insufficient_privilege then null; end;
end $$;
select pg_temp.como(pg_temp.id('AG'));
do $$ begin
  begin perform 1 from admin_listar_usuarios(); raise exception 'FALHA 4f'; exception when insufficient_privilege then null; end;
  if public.pode_registrar(1::smallint) then raise exception 'FALHA 4g: agente pode auditar'; end if;
  if (select count(*) from setores where unidade_id = 1) = 0 then raise exception 'FALHA 4h: agente sem consulta'; end if;
  begin perform registrar_auditoria('{"unidade_id": 1}'); raise exception 'FALHA 4i'; exception when insufficient_privilege or invalid_parameter_value then null; end;
end $$;
\echo    OK

\echo 5. Usuarios comuns nao modificam as proprias permissoes
select pg_temp.como(pg_temp.id('A2'));
do $$ begin
  begin perform pg_temp.salvar('A2', 'analista', '{1,2}', array['relatorios:visualizar', 'usuarios:administrar', 'gestao:visualizar']);
    raise exception 'FALHA 5a'; exception when insufficient_privilege then null; end;
  begin insert into usuarios_permissoes (usuario_id, permissao, nivel) values (pg_temp.id('A2'), 'gestao', 'visualizar'); raise exception 'FALHA 5b';
  exception when insufficient_privilege then null; end;
  begin update usuarios_permissoes set nivel = 'administrar' where usuario_id = pg_temp.id('A2'); raise exception 'FALHA 5c';
  exception when insufficient_privilege then null; end;
  begin update usuarios set perfil = 'admin' where id = pg_temp.id('A2'); raise exception 'FALHA 5d'; exception when insufficient_privilege then null; end;
  begin insert into usuarios_unidades values (pg_temp.id('A2'), 2); raise exception 'FALHA 5e'; exception when insufficient_privilege then null; end;
end $$;
select pg_temp.como(pg_temp.id('AU'));
do $$ begin
  begin perform pg_temp.salvar('AU', 'analista', '{1,2}', array['auditorias:excluir']); raise exception 'FALHA 5f';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.como(pg_temp.id('AG'));
do $$ begin
  begin perform pg_temp.salvar('AG', 'agente', '{1,2}', array['gestao:visualizar', 'relatorios:visualizar']); raise exception 'FALHA 5g';
  exception when insufficient_privilege then null; end;
  if pg_temp.perms('A2') <> array['relatorios:visualizar', 'usuarios:administrar'] or pg_temp.unids('A2') <> '{1}'
     or pg_temp.perms('AG') <> array['auditorias:consultar', 'gestao:visualizar'] then raise exception 'FALHA 5h: permissoes mudaram'; end if;
end $$;
\echo    OK

\echo 6. So o Administrador Mestre controla os acessos administrativos (salvo o que ele concedeu)
select pg_temp.como(pg_temp.id('A2'));   -- tem Usuarios > Administrar e Relatorios, so na Matriz
do $$ begin
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar', 'gestao:visualizar']); raise exception 'FALHA 6a: concedeu o que nao tem';
  exception when insufficient_privilege then null; end;
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar', 'usuarios:visualizar']); raise exception 'FALHA 6b: concedeu administrativa';
  exception when insufficient_privilege then null; end;
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar', 'concessao:administrar']); raise exception 'FALHA 6c';
  exception when insufficient_privilege then null; end;
  begin perform pg_temp.salvar('A1', 'analista', '{1,2}', array['relatorios:visualizar']); raise exception 'FALHA 6d: unidade que nao tem';
  exception when insufficient_privilege then null; end;
  begin perform pg_temp.salvar('A1', 'admin', '{1}', array['relatorios:visualizar']); raise exception 'FALHA 6f';
  exception when invalid_parameter_value then null; end;
  begin perform admin_salvar_usuario(pg_temp.id('P'), 'X', 'analista', false, false, '{}', null, null, null, '[]'); raise exception 'FALHA 6g';
  exception when insufficient_privilege then null; end;
  if public.pode_gerenciar_usuario('redefinir_senha', pg_temp.id('P')) then raise exception 'FALHA 6h'; end if;
  if exists (select 1 from admin_listar_usuarios() where mestre) then raise exception 'FALHA 6i: delegado viu o mestre'; end if;
  -- o que ele tem, ele concede (mesmo tipo e suspensao)
  perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar:suspensa']);
  if pg_temp.perms('A1') <> array['relatorios:visualizar:suspensa'] then raise exception 'FALHA 6j'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
do $$ begin
  begin perform pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar', 'concessao:administrar']); raise exception 'FALHA 6k: concedeu exclusiva';
  exception when insufficient_privilege then null; end;
end $$;
\echo    OK

\echo 7. Permissoes individuais: tipo de acesso e status (ativa/suspensa)
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if public.tem_permissao('relatorios.visualizar') then raise exception 'FALHA 7a: permissao suspensa valeu'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar', 'cronograma:cadastrar', 'premiacoes:visualizar', 'setores:cadastrar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ declare v_id int; begin
  if not public.tem_permissao('cronograma.cadastrar') or public.tem_permissao('cronograma.editar') then raise exception 'FALHA 7b: tipo'; end if;
  if not public.pode_ver_premiacoes(1::smallint) or public.tem_permissao('premiacoes.administrar') then raise exception 'FALHA 7c'; end if;
  insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id)
  values (1, date_trunc('month', now() at time zone 'America/Sao_Paulo')::date, pg_temp.setor(1),
          date_trunc('month', now() at time zone 'America/Sao_Paulo')::date + 5, (select id from auditores where usuario_id = pg_temp.id('AU')))
  returning id into v_id;
  -- Cadastrar nao inclui Editar
  update cronograma set observacoes = 'x' where id = v_id;
  if (select observacoes from cronograma where id = v_id) is not null then raise exception 'FALHA 7d: editou sem Editar'; end if;
  insert into setores (unidade_id, nome, checklist, classificacao) values (1, 'Setor Teste Cadastro', 'copas_refeitorios_e_descanso', 'Áreas de Suporte');
  update setores set nome = 'Setor Teste Editado' where nome = 'Setor Teste Cadastro';
  if exists (select 1 from setores where nome = 'Setor Teste Editado') then raise exception 'FALHA 7e: editou setor sem Editar'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar', 'cronograma:editar', 'setores:editar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  -- Editar inclui Cadastrar
  if not (public.tem_permissao('cronograma.cadastrar') and public.tem_permissao('cronograma.editar')) then raise exception 'FALHA 7f'; end if;
  update cronograma set observacoes = 'ok' where unidade_id = 1;
  if not exists (select 1 from cronograma where observacoes = 'ok') then raise exception 'FALHA 7g: Editar nao valeu'; end if;
  if public.pode_ver_premiacoes(1::smallint) then raise exception 'FALHA 7h: permissao retirada continuou'; end if;
end $$;
-- suspender sem retirar
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{1}', array['relatorios:visualizar', 'cronograma:editar:suspensa', 'setores:editar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if public.tem_permissao('cronograma.cadastrar') then raise exception 'FALHA 7i: suspensa valeu'; end if;
  if pg_temp.perms('A1') <> array['cronograma:editar:suspensa', 'relatorios:visualizar', 'setores:editar'] then raise exception 'FALHA 7j: %', pg_temp.perms('A1'); end if;
end $$;
\echo    OK

\echo 8. Liberacao de uma unidade, de varias unidades e bloqueio das nao autorizadas
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if exists (select 1 from setores where unidade_id <> 1) or public.pode_ver_unidade(2::smallint) then raise exception 'FALHA 8a: viu unidade nao liberada'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{1,2,3}', array['relatorios:visualizar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if (select count(distinct unidade_id) from setores) <> 3 then raise exception 'FALHA 8b: varias unidades'; end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios:visualizar']);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin
  if exists (select 1 from setores where unidade_id <> 2) or not exists (select 1 from setores where unidade_id = 2) then raise exception 'FALHA 8c'; end if;
  if exists (select 1 from vw_cronograma where unidade_id <> 2) or exists (select 1 from vw_auditorias where unidade_id <> 2) then raise exception 'FALHA 8d'; end if;
end $$;
select pg_temp.como(pg_temp.id('A2'));
do $$ begin
  begin perform pg_temp.salvar('A1', 'analista', '{1,2}', array['relatorios:visualizar']); raise exception 'FALHA 8e';
  exception when insufficient_privilege then null; end;
end $$;
\echo    OK

\echo 9. Alteracoes administrativas ficam registradas (quem, o que, quando)
reset role;
do $$ declare r record; begin
  select * into r from registro_acoes where acao = 'alterou acesso do usuário' and registro_id = pg_temp.id('A1')::text order by id desc limit 1;
  if r.usuario_id is distinct from pg_temp.id('P') or r.criado_em is null then raise exception 'FALHA 9a: responsavel/data'; end if;
  if r.detalhes -> 'antes' ->> 'unidades' <> '[1, 2, 3]' or r.detalhes -> 'depois' ->> 'unidades' <> '[2]' then raise exception 'FALHA 9b: %', r.detalhes; end if;
  if not exists (select 1 from registro_acoes where tabela = 'usuarios_permissoes' and acao = 'excluiu' and usuario_id = pg_temp.id('P')
                   and detalhes ->> 'permissao' = 'setores') then raise exception 'FALHA 9c: retirada de permissao'; end if;
  if not exists (select 1 from registro_acoes where tabela = 'usuarios_permissoes' and acao = 'alterou' and detalhes ? 'ativa') then
    raise exception 'FALHA 9d: suspensao'; end if;
end $$;
set role authenticated;
\echo    OK

\echo 10. As permissoes continuam valendo apos novo login
select pg_temp.como(null::uuid);
select pg_temp.como(pg_temp.id('A1'));
do $$ declare p record; begin
  select * into p from meu_perfil();
  if p.permissoes <> array['relatorios.visualizar'] or p.unidades <> '{2}' or p.mestre then raise exception 'FALHA 10a: %', row_to_json(p); end if;
end $$;
select pg_temp.como(pg_temp.id('P'));
do $$ declare p record; begin
  select * into p from meu_perfil();
  if not p.mestre or cardinality(p.permissoes) <> (select sum(cardinality(niveis)) from permissoes) then raise exception 'FALHA 10b'; end if;
end $$;
\echo    OK

\echo 11. Ativacao, desativacao e bloqueio: inativo e bloqueado nao entram nem leem
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios:visualizar'], false, false);
do $$ begin if not pg_temp.banido('A1') then raise exception 'FALHA 11a'; end if; end $$;
select pg_temp.como(pg_temp.id('A1'));
do $$ begin if (select count(*) from setores) <> 0 or public.meu_papel() <> '' then raise exception 'FALHA 11b'; end if; end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios:visualizar'], true, false);
do $$ begin if pg_temp.banido('A1') then raise exception 'FALHA 11c'; end if; end $$;
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios:visualizar'], true, true);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin if (select count(*) from setores) <> 0 or not pg_temp.banido('A1') then raise exception 'FALHA 11d'; end if; end $$;
select pg_temp.como(pg_temp.id('P'));
select pg_temp.salvar('A1', 'analista', '{2}', array['relatorios:visualizar'], true, false);
select pg_temp.como(pg_temp.id('A1'));
do $$ begin if (select count(*) from setores) = 0 or pg_temp.banido('A1') then raise exception 'FALHA 11e'; end if;
  if pg_temp.perms('A1') <> array['relatorios:visualizar'] or pg_temp.unids('A1') <> '{2}' then raise exception 'FALHA 11f'; end if;
end $$;
\echo    OK

\echo 12. Administrador Mestre protegido em qualquer caminho
select pg_temp.como(pg_temp.id('P'));
do $$ begin
  perform admin_salvar_usuario(pg_temp.id('P'), 'Edison Ferreira', 'analista', false, true, '{}', null, null, null, '[]');
  if not public.e_mestre() then raise exception 'FALHA 12a'; end if;
end $$;
reset role;
do $$ begin
  if (select nome from usuarios where administrador_mestre) <> 'Edison Ferreira' then raise exception 'FALHA 12b'; end if;
  begin update usuarios set ativo = false where administrador_mestre; raise exception 'FALHA 12c'; exception when insufficient_privilege then null; end;
  begin update usuarios set administrador_mestre = false, perfil = 'analista' where administrador_mestre; raise exception 'FALHA 12d';
  exception when insufficient_privilege then null; end;
  begin delete from usuarios where administrador_mestre; raise exception 'FALHA 12e'; exception when insufficient_privilege then null; end;
  begin update usuarios set perfil = 'admin', administrador_mestre = true where id = pg_temp.id('A2'); raise exception 'FALHA 12f';
  exception when insufficient_privilege or unique_violation then null; end;
  begin insert into usuarios_permissoes (usuario_id, permissao, nivel) values (pg_temp.id('A2'), 'concessao', 'administrar'); raise exception 'FALHA 12g';
  exception when insufficient_privilege then null; end;
  begin insert into usuarios (id, nome, login, perfil) values (pg_temp.id('A2'), 'X', 'xmestre', 'admin'); raise exception 'FALHA 12h';
  exception when insufficient_privilege or unique_violation then null; end;
end $$;
set role authenticated;
\echo    OK

\echo 13. Primeiro acesso: sem acesso ate trocar a senha de verdade
reset role;
update auth.users set encrypted_password = 'hash-temporario' where id = pg_temp.id('AG');
update usuarios set trocar_senha = true where id = pg_temp.id('AG');
set role authenticated;
select pg_temp.como(pg_temp.id('AG'));
do $$ begin
  if (select count(*) from setores) <> 0 then raise exception 'FALHA 13a: acessou antes de trocar'; end if;
  begin perform confirmar_troca_senha(); raise exception 'FALHA 13b'; exception when insufficient_privilege then null; end;
end $$;
reset role;
update auth.users set encrypted_password = 'hash-novo' where id = pg_temp.id('AG');
set role authenticated;
select pg_temp.como(pg_temp.id('AG'));
select confirmar_troca_senha();
do $$ begin if (select count(*) from setores) = 0 then raise exception 'FALHA 13c'; end if; end $$;
\echo    OK

\echo 14. Nada exposto ao acesso anonimo
reset role;
do $$ declare f text; begin
  foreach f in array array['public.tem_permissao(text)', 'public.admin_listar_usuarios()', 'public.meu_perfil()', 'public.minhas_permissoes()',
    'public.admin_salvar_usuario(uuid, text, text, boolean, boolean, smallint[], integer, smallint, integer, jsonb)', 'public.pode_gerenciar_usuario(text, uuid, smallint[])'] loop
    if has_function_privilege('anon', f, 'execute') then raise exception 'FALHA 14a: % exposta', f; end if;
  end loop;
  foreach f in array array['public.definir_login_liberado(uuid, boolean)', 'public.marca_senha_atual(uuid)', 'public.permissoes_efetivas(uuid)'] loop
    if has_function_privilege('authenticated', f, 'execute') then raise exception 'FALHA 14b: % exposta', f; end if;
  end loop;
  if has_table_privilege('anon', 'public.permissoes', 'select') or has_table_privilege('authenticated', 'public.trocas_senha_pendentes', 'select')
     or has_table_privilege('authenticated', 'public.usuarios_permissoes', 'insert') or has_table_privilege('authenticated', 'public.usuarios', 'update') then
    raise exception 'FALHA 14c'; end if;
  if (select count(*) from usuarios where administrador_mestre) <> 1 then raise exception 'FALHA 14d'; end if;
end $$;
\echo    OK

select 'TESTES DE PERMISSOES PASSARAM' as resultado;
