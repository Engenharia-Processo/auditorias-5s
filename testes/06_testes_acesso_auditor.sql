-- Testes do acesso individual dos auditores e das Areas Padrinho (migration 11).
-- Roda no banco "premiacoes" depois de 05_testes_premiacoes.sql.
\set ON_ERROR_STOP 1

insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000b1', 'ana@login.5s'),
 ('00000000-0000-0000-0000-0000000000b2', 'bruno@login.5s'),
 ('00000000-0000-0000-0000-0000000000b3', 'carla@login.5s');
\i testes/apoio_usuarios.sql
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000b1', 'Ana Auditora', 'ana', null, 'auditor');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000b2', 'Bruno Auditor', 'bruno', null, 'auditor');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000b3', 'Carla Sem Agenda', 'carla', null, 'auditor');
-- Ana atua na Matriz (1) e na Fabril (2); Bruno e Carla na Matriz
insert into usuarios_unidades values ('00000000-0000-0000-0000-0000000000b1', 1), ('00000000-0000-0000-0000-0000000000b1', 2),
  ('00000000-0000-0000-0000-0000000000b2', 1), ('00000000-0000-0000-0000-0000000000b3', 1);
insert into auditores (nome, usuario_id) values
 ('Ana Auditora', '00000000-0000-0000-0000-0000000000b1'), ('Bruno Auditor', '00000000-0000-0000-0000-0000000000b2'),
 ('Carla Sem Agenda', '00000000-0000-0000-0000-0000000000b3');
-- Homonimo sem usuario: o vinculo e pelo ID, nunca pelo nome
insert into auditores (nome) values ('Ana Auditora');
insert into auditores_unidades select a.id, u from auditores a cross join unnest(array[1, 2]) u where a.usuario_id = '00000000-0000-0000-0000-0000000000b1';
insert into auditores_unidades select a.id, 1 from auditores a where a.usuario_id in ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000b3');

create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, false); end $$;
create or replace function pg_temp.aid(p_usuario text) returns int language sql security definer as $$ select id from public.auditores where usuario_id = p_usuario::uuid $$;
create or replace function pg_temp.setor(p_un int, p_n int) returns int language sql security definer as $$
  select id from public.setores where unidade_id = p_un and ativo order by id offset p_n limit 1 $$;
create or replace function pg_temp.mes() returns date language sql as $$ select date_trunc('month', now() at time zone 'America/Sao_Paulo')::date $$;
create or replace function pg_temp.montar(p_id uuid, p_setor int, p_tipo text default 'Auditoria do Mês', p_crono int default null)
returns jsonb language sql security definer as $$
  select jsonb_build_object('id', p_id, 'unidade_id', s.unidade_id, 'setor_id', s.id, 'cronograma_id', p_crono,
    'tipo_auditoria', p_tipo, 'responsavel', 'Responsavel Teste',
    'respostas', jsonb_agg(jsonb_build_object('pergunta_id', p.id, 'resultado', 'C', 'imagens', '[]'::jsonb) order by p.ordem))
  from public.setores s join public.perguntas p on p.checklist = s.checklist and p.ativo
  where s.id = p_setor group by s.id, s.unidade_id
$$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- Agenda do mes: Ana 2 na Matriz + 1 na Fabril; Bruno 1 na Matriz; Carla nada
select set_config('app.sistema', 'sim', false);
insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id, tipo_auditoria) values
 (1, pg_temp.mes(), pg_temp.setor(1, 10), pg_temp.mes() + 5, pg_temp.aid('00000000-0000-0000-0000-0000000000b1'), 'Auditoria do Mês'),
 (1, pg_temp.mes(), pg_temp.setor(1, 11), pg_temp.mes() + 6, pg_temp.aid('00000000-0000-0000-0000-0000000000b1'), 'Auditoria do Mês'),
 (2, pg_temp.mes(), pg_temp.setor(2, 10), pg_temp.mes() + 7, pg_temp.aid('00000000-0000-0000-0000-0000000000b1'), 'Auditoria do Mês'),
 (1, pg_temp.mes(), pg_temp.setor(1, 12), pg_temp.mes() + 8, pg_temp.aid('00000000-0000-0000-0000-0000000000b2'), 'Auditoria do Mês');
select set_config('app.sistema', '', false);

set role authenticated;
\echo '8. Auditor ve so a propria agenda, em todas as unidades'
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  if (select count(*) from public.cronograma where competencia = pg_temp.mes()) <> 3 then raise exception 'FALHA: Ana deveria ver 3 (tabela)'; end if;
  if (select count(*) from public.vw_cronograma where competencia = pg_temp.mes()) <> 3 then raise exception 'FALHA: Ana deveria ver 3 (view)'; end if;
  if (select count(distinct unidade_id) from public.vw_cronograma) <> 2 then raise exception 'FALHA: Ana em duas unidades'; end if;
  if exists (select 1 from public.vw_cronograma where auditor_id <> pg_temp.aid('00000000-0000-0000-0000-0000000000b1')) then raise exception 'FALHA: agenda de outro'; end if;
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000b2');
do $$ begin
  if (select count(*) from public.vw_cronograma) <> 1 then raise exception 'FALHA: Bruno deveria ver 1'; end if;
  if exists (select 1 from public.auditorias) then raise exception 'FALHA: Bruno ve auditorias de outros'; end if;
  if exists (select 1 from public.vw_auditorias) then raise exception 'FALHA: Bruno ve auditorias de outros (view)'; end if;
  if exists (select 1 from public.respostas) or exists (select 1 from public.vw_conformidade_perguntas) then raise exception 'FALHA: respostas de outros'; end if;
end $$;
\echo '   OK'

\echo '9. Auditor so realiza o que e dele'
select pg_temp.como('00000000-0000-0000-0000-0000000000b2');     -- Bruno tenta a agenda da Ana
do $$ declare v_c int; begin
  select id into v_c from public.cronograma where setor_id = pg_temp.setor(1, 10) and competencia = pg_temp.mes();
  if v_c is not null then raise exception 'FALHA: Bruno enxerga o agendamento da Ana'; end if;
  -- realizar a Auditoria do Mes do setor da Ana: recusado
  begin perform public.registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.setor(1, 10)));
        raise exception 'FALHA: Bruno fez auditoria programada para a Ana';
  exception when insufficient_privilege then null; end;
  -- Auditoria do Mes sem agendamento: recusada
  begin perform public.registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.setor(1, 20)));
        raise exception 'FALHA: Auditoria do Mes sem agendamento';
  exception when insufficient_privilege then null; end;
  -- Auto Auditoria sem agendamento: permitida
  perform public.registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.setor(1, 20), 'Auto Auditoria'));
  -- a propria: permitida e o agendamento vira Realizada
  perform public.registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.setor(1, 12)));
  if (select situacao from public.vw_cronograma where setor_id = pg_temp.setor(1, 12)) <> 'Realizada' then raise exception 'FALHA: status apos concluir'; end if;
  if (select count(*) from public.vw_auditorias) <> 2 then raise exception 'FALHA: Bruno ve as proprias 2'; end if;
end $$;
-- id do agendamento da Ana, chamado direto pelo Bruno: bloqueado no servidor
reset role;
select id as crono_ana from cronograma where setor_id = pg_temp.setor(1, 10) and competencia = pg_temp.mes() \gset
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000b2');
select set_config('t.crono', :'crono_ana', false);
do $$ begin
  begin perform public.iniciar_agendamento(current_setting('t.crono')::int); raise exception 'FALHA: Bruno iniciou agendamento da Ana';
  exception when insufficient_privilege then null; end;
  begin perform public.registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.setor(1, 10), 'Auditoria do Mês', current_setting('t.crono')::int));
        raise exception 'FALHA: Bruno usou o id do agendamento da Ana';
  exception when insufficient_privilege or invalid_parameter_value then null; end;
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');     -- Ana faz a dela na Fabril
do $$ begin
  perform public.iniciar_agendamento((select id from public.cronograma where unidade_id = 2));
  if (select situacao from public.vw_cronograma where unidade_id = 2) <> 'Em andamento' then raise exception 'FALHA: em andamento'; end if;
  perform public.registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.setor(2, 10)));
  if (select situacao from public.vw_cronograma where unidade_id = 2) <> 'Realizada' then raise exception 'FALHA: Ana Fabril realizada'; end if;
  if exists (select 1 from public.vw_auditorias where auditor = 'Bruno Auditor') then raise exception 'FALHA: Ana ve auditoria do Bruno'; end if;
end $$;
\echo '   OK'

\echo '10. Auditor sem agenda: nada de outros, painel publico liberado'
select pg_temp.como('00000000-0000-0000-0000-0000000000b3');
do $$ begin
  if exists (select 1 from public.vw_cronograma) or exists (select 1 from public.vw_auditorias) then raise exception 'FALHA: Carla ve dados de outros'; end if;
  perform 1 from public.vw_publico_setores limit 1;     -- leitura do painel publico funciona
  begin perform public.apurar_premiacoes(1::smallint, 2025); raise exception 'FALHA: Carla com permissao administrativa';
  exception when insufficient_privilege then null; end;
end $$;
-- Gestor/admin continuam vendo tudo da unidade
select pg_temp.como('00000000-0000-0000-0000-0000000000a1');
do $$ begin
  if (select count(*) from public.vw_cronograma where competencia = pg_temp.mes()) <> 4 then raise exception 'FALHA: admin ve toda a agenda'; end if;
end $$;
\echo '   OK'

\echo '11. Areas Padrinho'
select pg_temp.como('00000000-0000-0000-0000-0000000000a4');     -- admin local da Fabril
do $$ begin
  begin insert into public.areas_padrinho (unidade_id, nome) values (1, 'Padrinho Matriz'); raise exception 'FALHA: admin local em outra unidade';
  exception when insufficient_privilege then null; end;
  insert into public.areas_padrinho (unidade_id, nome, setor_id, descricao, responsavel) values (2, 'Padrinho Expedição', pg_temp.setor(2, 3), 'Apoia a expedição', 'Maria');
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000a1');     -- admin geral
do $$ declare v int; begin
  insert into public.areas_padrinho (unidade_id, nome, setor_id) values (1, 'Padrinho Produção', pg_temp.setor(1, 30)) returning id into v;
  insert into public.areas_padrinho (unidade_id, nome) values (1, 'Padrinho Administrativo');
  insert into public.areas_padrinho (unidade_id, nome) values (3, 'Padrinho Montagem');
  begin insert into public.areas_padrinho (unidade_id, nome) values (1, ' padrinho produção '); raise exception 'FALHA: nome repetido';
  exception when unique_violation then null; end;
  begin insert into public.areas_padrinho (unidade_id, nome, setor_id) values (1, 'Errado', pg_temp.setor(2, 1)); raise exception 'FALHA: setor de outra unidade';
  exception when foreign_key_violation then null; end;
  update public.areas_padrinho set descricao = 'Atualizada', responsavel = 'João' where id = v;
  update public.areas_padrinho set ativo = false where nome = 'Padrinho Administrativo';
  if (select desativado_em from public.areas_padrinho where nome = 'Padrinho Administrativo') is null then raise exception 'FALHA: data de desativacao'; end if;
  if (select count(*) from public.registro_acoes where tabela = 'areas_padrinho') < 5 then raise exception 'FALHA: historico de alteracoes'; end if;
  if (select count(*) from public.vw_areas_padrinho) <> 4 then raise exception 'FALHA: admin ve todas'; end if;
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');     -- Ana: Matriz e Fabril, so ativas
do $$ begin
  if (select string_agg(nome, ',' order by nome) from public.vw_areas_padrinho) <> 'Padrinho Expedição,Padrinho Produção' then
    raise exception 'FALHA: Ana deveria ver so ativas das suas unidades: %', (select string_agg(nome, ',') from public.vw_areas_padrinho); end if;
  if (select descricao from public.vw_areas_padrinho where nome = 'Padrinho Produção') <> 'Atualizada' then raise exception 'FALHA: consulta atualizada'; end if;
  begin update public.areas_padrinho set nome = 'x'; if found then raise exception 'FALHA: auditor alterou'; end if;
  exception when insufficient_privilege then null; end;
  begin delete from public.areas_padrinho; raise exception 'FALHA: auditor excluiu'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set role anon;
do $$ begin
  begin perform 1 from public.areas_padrinho; raise exception 'FALHA: anon'; exception when insufficient_privilege then null; end;
end $$;
reset role;
\echo '   OK'
\echo 'TESTES DE ACESSO DOS AUDITORES PASSARAM'
