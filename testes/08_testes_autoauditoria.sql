-- Testes da v1.5: autoauditoria pelo Painel Publico, prevalencia da Auditoria do Mes,
-- consolidacao do Departamento Tecnico e ajuste de nota com historico (migration 13).
\set ON_ERROR_STOP 1
\i testes/apoio_usuarios.sql
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000d1', 'Mestre', 'mestre', null, 'admin');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000d2', 'Auditor Matriz', 'audmatriz', null, 'auditor');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000d3', 'Analista Excluir', 'analistax', null, 'admin_local');
insert into usuarios_unidades values ('00000000-0000-0000-0000-0000000000d2', 1), ('00000000-0000-0000-0000-0000000000d3', 1);
insert into auditores (nome, usuario_id) values ('Auditor Matriz', '00000000-0000-0000-0000-0000000000d2');
insert into auditores_unidades select id, 1 from auditores where nome = 'Auditor Matriz';

create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, false); end $$;
grant execute on function pg_temp.como(text) to authenticated, anon;
create or replace function pg_temp.setor(n text, u int default 1) returns int language sql security definer as $$
  select id from public.setores where unidade_id = u and nome = n $$;
create or replace function pg_temp.mes() returns date language sql as $$ select date_trunc('month', now() at time zone 'America/Sao_Paulo')::date $$;
-- respostas: p_nc primeiras NC (com observacao), resto C
create or replace function pg_temp.respostas(p_setor int, p_nc int default 0) returns jsonb language sql security definer as $$
  select jsonb_agg(jsonb_build_object('pergunta_id', p.id, 'resultado', case when p.ordem <= p_nc then 'NC' else 'C' end,
         'observacao', case when p.ordem <= p_nc then 'sujo' end, 'imagens', '[]'::jsonb) order by p.ordem)
  from public.setores s join public.perguntas p on p.checklist = s.checklist and p.ativo where s.id = p_setor $$;
create or replace function pg_temp.oficial(p_setor int, p_nc int default 0) returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid(); quem text := current_setting('request.jwt.claims', true); begin
  -- o Mestre programa no cronograma; o auditor realiza (regra da v1.3)
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000d1', 'role', 'authenticated')::text, false);
  insert into public.cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id, tipo_auditoria)
  values ((select unidade_id from public.setores where id = p_setor), pg_temp.mes(), p_setor, pg_temp.mes() + 2,
          (select id from public.auditores where nome = 'Auditor Matriz'), 'Auditoria do Mês');
  perform set_config('request.jwt.claims', quem, false);
  perform public.registrar_auditoria(jsonb_build_object('id', v, 'unidade_id', (select unidade_id from public.setores where id = p_setor),
    'setor_id', p_setor, 'tipo_auditoria', 'Auditoria do Mês', 'responsavel', 'Resp', 'respostas', pg_temp.respostas(p_setor, p_nc)));
  return v; end $$;
create or replace function pg_temp.auto(p_setor int, p_nc int default 0, p_nome text default 'Colaborador Teste') returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid(); begin
  perform public.registrar_autoauditoria_publica(jsonb_build_object('id', v, 'setor_id', p_setor, 'colaborador', p_nome,
    'respostas', pg_temp.respostas(p_setor, p_nc)));
  return v; end $$;
create or replace function pg_temp.a(p uuid) returns public.auditorias language sql security definer as $$ select * from public.auditorias where id = p $$;
grant execute on all functions in schema pg_temp to anon, authenticated;
select set_config('t.ti', pg_temp.setor('TI')::text, false), set_config('t.rh', pg_temp.setor('RH')::text, false),
       set_config('t.exp', pg_temp.setor('Expedição')::text, false), set_config('t.vm', pg_temp.setor('Vestiário Masculino')::text, false);
create or replace function pg_temp.s(n text) returns int language sql as $$ select current_setting('t.' || n)::int $$;
grant execute on function pg_temp.s(text) to anon, authenticated;

\echo 1. Painel Publico (sem login): setores e formulario da autoauditoria
set role anon;
do $$ begin
  if (select count(*) from publico_setores_autoauditoria()) = 0 then raise exception 'FALHA 1a'; end if;
  if (select count(*) from publico_formulario_autoauditoria(pg_temp.s('ti'))) = 0 then raise exception 'FALHA 1b: formulario do setor'; end if;
  if (select count(*) from publico_formulario_autoauditoria(pg_temp.s('exp'))) <> 0 then raise exception 'FALHA 1c: area operacional'; end if;
  begin perform 1 from auditorias; raise exception 'FALHA 1d'; exception when insufficient_privilege then null; end;
  begin perform 1 from perguntas; raise exception 'FALHA 1e'; exception when insufficient_privilege then null; end;
end $$;
\echo    OK

\echo 2. Registro da autoauditoria: validacoes, armazenamento e identificacao
do $$ declare v uuid; r public.auditorias; begin
  v := pg_temp.auto(pg_temp.s('ti'), 2);
  r := pg_temp.a(v);
  if r.tipo_auditoria <> 'Auto Auditoria' or r.origem <> 'painel_publico' or r.usuario_id is not null or r.auditor_id is not null
     or r.colaborador_nome <> 'Colaborador Teste' or r.competencia <> pg_temp.mes() or r.unidade_id <> 1 or r.setor_id <> pg_temp.s('ti')
     or r.data_auditoria <> (now() at time zone 'America/Sao_Paulo')::date then raise exception 'FALHA 2a: %', row_to_json(r); end if;
  if r.nota <> round((r.qtd_conforme::numeric / (r.qtd_conforme + r.qtd_nao_conforme)) * 10, 3) or r.qtd_nao_conforme <> 2 or r.nota_final <> r.nota or r.nota_registrada <> r.nota then
    raise exception 'FALHA 2b: nota'; end if;
  begin perform pg_temp.auto(pg_temp.s('exp')); raise exception 'FALHA 2c: area operacional'; exception when invalid_parameter_value then null; end;
  begin perform pg_temp.auto(pg_temp.s('ti'), 0, 'X'); raise exception 'FALHA 2d: sem nome'; exception when invalid_parameter_value then null; end;
  begin perform registrar_autoauditoria_publica(jsonb_build_object('id', gen_random_uuid(), 'setor_id', pg_temp.s('ti'), 'colaborador', 'Fulano',
        'respostas', pg_temp.respostas(pg_temp.s('ti')) - 0)); raise exception 'FALHA 2e: faltou pergunta'; exception when invalid_parameter_value then null; end;
  begin perform registrar_autoauditoria_publica(jsonb_build_object('id', gen_random_uuid(), 'setor_id', pg_temp.s('ti'), 'colaborador', 'Fulano',
        'respostas', jsonb_set(pg_temp.respostas(pg_temp.s('ti'), 1), '{0,observacao}', 'null'))); raise exception 'FALHA 2f: NC sem descricao';
  exception when invalid_parameter_value then null; end;
  perform pg_temp.auto(pg_temp.s('ti'));
  perform pg_temp.auto(pg_temp.s('ti'));
  begin perform pg_temp.auto(pg_temp.s('ti')); raise exception 'FALHA 2g: limite diario'; exception when program_limit_exceeded then null; end;
end $$;
\echo    OK

\echo 3. Consulta posterior e diferenciacao no Painel Publico (sem dados pessoais)
do $$ begin
  if (select origem_resultado from vw_publico_setores where setor_id = pg_temp.s('ti') and competencia = pg_temp.mes()) <> 'Autoauditoria'
     or (select qtd_auto from vw_publico_setores where setor_id = pg_temp.s('ti') and competencia = pg_temp.mes()) <> 3
     or (select nota_auto from vw_publico_setores where setor_id = pg_temp.s('ti') and competencia = pg_temp.mes()) <> 10 then
    raise exception 'FALHA 3a: %', (select row_to_json(x) from vw_publico_setores x where setor_id = pg_temp.s('ti') and competencia = pg_temp.mes()); end if;
  if (select count(*) from vw_publico_historico where setor_id = pg_temp.s('ti') and identificacao = 'Autoauditoria') <> 3 then raise exception 'FALHA 3b'; end if;
  if exists (select 1 from information_schema.columns where table_name in ('vw_publico_setores', 'vw_publico_historico')
             and column_name ~ '(auditor|responsavel|colaborador|observ|email|foto|caminho|usuario)') then raise exception 'FALHA 3c: dado pessoal'; end if;
end $$;
reset role;
\echo    OK

\echo 4. Auditoria oficial do mes prevalece; historico da autoauditoria preservado
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000d2');
select pg_temp.oficial(pg_temp.s('ti'), 1) \gset
select pg_temp.como('00000000-0000-0000-0000-0000000000d1');
select publicar_resultados(1::smallint, pg_temp.mes(), true);
reset role;
set role anon;
do $$ declare r record; begin
  select * into r from vw_publico_setores where setor_id = pg_temp.s('ti') and competencia = pg_temp.mes();
  if r.origem_resultado <> 'Auditoria oficial do mês' or r.nota_final is null or r.nota_final = r.nota_auto then raise exception 'FALHA 4a: %', row_to_json(r); end if;
  if (select count(*) from vw_publico_historico where setor_id = pg_temp.s('ti')) <> 4 then raise exception 'FALHA 4b: historico'; end if;
  -- outro setor continua so com a autoauditoria; nada substitui indevidamente
  perform pg_temp.auto(pg_temp.s('rh'));
  if (select origem_resultado from vw_publico_setores where setor_id = pg_temp.s('rh') and competencia = pg_temp.mes()) <> 'Autoauditoria' then raise exception 'FALHA 4c'; end if;
end $$;
reset role;
-- mes anterior: autoauditoria antiga nao e substituida pela oficial deste mes
insert into competencias (unidade_id, competencia) values (1, (pg_temp.mes() - interval '1 month')::date) on conflict do nothing;
update competencias set resultados_publicados = true where unidade_id = 1 and competencia = (pg_temp.mes() - interval '1 month')::date;
insert into auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, responsavel, data_auditoria, competencia, qtd_conforme, qtd_nao_conforme, qtd_na,
                        nota, penalizacao, nota_final, origem, colaborador_nome)
select gen_random_uuid(), 1, s.id, s.checklist, 'Auto Auditoria', 'Antigo', (pg_temp.mes() - interval '20 days')::date, (pg_temp.mes() - interval '1 month')::date,
       9, 1, 0, 9, 0, 9, 'painel_publico', 'Colaborador Antigo' from setores s where s.id = pg_temp.s('ti');
do $$ begin
  if (select origem_resultado from vw_publico_setores where setor_id = pg_temp.s('ti') and competencia = (pg_temp.mes() - interval '1 month')::date) <> 'Autoauditoria' then
    raise exception 'FALHA 4d: substituicao em outro mes'; end if;
  if exists (select 1 from vw_publico_setores where unidade_id <> 1 and qtd_auto > 0) then raise exception 'FALHA 4e: outra unidade'; end if;
end $$;
\echo    OK

\echo 5. Consolidacao do Departamento Tecnico (media dos 4 setores; pendente ate todos terem nota)
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000d2');
select pg_temp.oficial(pg_temp.setor('CQ Depto. Técnico'), 0), pg_temp.oficial(pg_temp.setor('Depto. Técnico Interno'), 2), pg_temp.oficial(pg_temp.setor('Depto. Técnico Externo'), 1);
select pg_temp.como('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  if (select situacao from vw_consolidacoes where nome = 'Departamento Técnico' and competencia = pg_temp.mes()) <> 'Pendente'
     or (select nota from vw_consolidacoes where nome = 'Departamento Técnico' and competencia = pg_temp.mes()) is not null
     or (select setores_total from vw_consolidacoes where nome = 'Departamento Técnico' and competencia = pg_temp.mes()) <> 4 then raise exception 'FALHA 5a'; end if;
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000d2');
select pg_temp.oficial(pg_temp.setor('Retrabalho Depto. Técnico'), 3);
select pg_temp.como('00000000-0000-0000-0000-0000000000d1');
do $$ declare esperado numeric; begin
  select round(avg(x.nota_final), 3) into esperado from (select distinct on (a.setor_id) a.nota_final from vw_auditorias a
    where a.competencia = pg_temp.mes() and a.tipo_auditoria = 'Auditoria do Mês'
      and a.setor in ('CQ Depto. Técnico', 'Depto. Técnico Interno', 'Depto. Técnico Externo', 'Retrabalho Depto. Técnico')
    order by a.setor_id, a.data_auditoria desc, a.criado_em desc) x;
  if (select situacao from vw_consolidacoes where nome = 'Departamento Técnico' and competencia = pg_temp.mes()) <> 'Definitiva'
     or (select nota from vw_consolidacoes where nome = 'Departamento Técnico' and competencia = pg_temp.mes()) <> esperado then raise exception 'FALHA 5b: %', esperado; end if;
end $$;
reset role;
set role anon;
do $$ begin
  if (select situacao from vw_publico_consolidacoes where nome = 'Departamento Técnico' and competencia = pg_temp.mes()) <> 'Definitiva' then raise exception 'FALHA 5c: publico'; end if;
end $$;
reset role;
\echo    OK

\echo 6. Ajuste de nota: permissao, justificativa obrigatoria, historico e nota registrada preservada
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000d3');   -- Analista com Auditorias: Excluir (sem Administrar)
do $$ begin
  begin perform ajustar_nota_auditoria(current_setting('t.oficial_ti', true)::uuid, 9, 'Motivo valido de teste'); exception when others then null; end;
end $$;
reset role;
select set_config('t.oficial', (select id::text from auditorias where setor_id = pg_temp.s('ti') and tipo_auditoria = 'Auditoria do Mês' limit 1), false);
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000d3');
do $$ begin
  begin perform ajustar_nota_auditoria(current_setting('t.oficial')::uuid, 9.5, 'Motivo valido de teste'); raise exception 'FALHA 6a: ajustou sem permissao';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000d1');
do $$ declare antes public.auditorias; r record; begin
  antes := pg_temp.a(current_setting('t.oficial')::uuid);
  begin perform ajustar_nota_auditoria(antes.id, 9.5, ''); raise exception 'FALHA 6b: sem justificativa'; exception when invalid_parameter_value then null; end;
  begin perform ajustar_nota_auditoria(antes.id, 11, 'Motivo valido de teste'); raise exception 'FALHA 6c: nota invalida'; exception when invalid_parameter_value then null; end;
  select * into r from ajustar_nota_auditoria(antes.id, 9.5, 'Item 3 avaliado errado pelo auditor');
  if r.nota <> 9.5 or (pg_temp.a(antes.id)).nota_registrada <> antes.nota or not (pg_temp.a(antes.id)).nota_ajustada then raise exception 'FALHA 6d'; end if;
  perform ajustar_nota_auditoria(antes.id, 9.25, 'Revisao da foto do item 5');
  if (select count(*) from vw_historico_notas where auditoria_id = antes.id) <> 2 then raise exception 'FALHA 6e: historico'; end if;
  if (select array_agg(nota_nova order by criado_em, id) from vw_historico_notas where auditoria_id = antes.id) <> array[9.5, 9.25]::numeric[]
     or (select nota_anterior from vw_historico_notas where auditoria_id = antes.id order by id limit 1) <> antes.nota
     or (select responsavel from vw_historico_notas where auditoria_id = antes.id order by id limit 1) <> 'Mestre'
     or (select motivo from vw_historico_notas where auditoria_id = antes.id order by id limit 1) <> 'Item 3 avaliado errado pelo auditor' then raise exception 'FALHA 6f'; end if;
  if (select nota from vw_auditorias where id = antes.id) <> 9.25 then raise exception 'FALHA 6g: indicadores'; end if;
end $$;
\echo    OK

\echo 7. Ajuste em mes fechado: penalizacao da unidade recalculada e registrada
select pg_temp.como('00000000-0000-0000-0000-0000000000d2');
select set_config('t.vm_aud', pg_temp.oficial(pg_temp.s('vm'), 0)::text, false);   -- area comum com nota 10: ninguem penalizado
select pg_temp.como('00000000-0000-0000-0000-0000000000d1');
do $$ declare v_ti numeric; begin
  if (select penalizacao from vw_auditorias where id = current_setting('t.oficial')::uuid) <> 0 then raise exception 'FALHA 7a'; end if;
  perform fechar_competencia(1::smallint, pg_temp.mes(), true);
  -- registrar continua bloqueado no mes fechado (regra existente)
  begin perform pg_temp.oficial(pg_temp.s('rh')); raise exception 'FALHA 7b'; exception when others then null; end;
  perform ajustar_nota_auditoria(current_setting('t.vm_aud')::uuid, 6.5, 'Vestiario reavaliado com a supervisao');
  if (select penalizacao from vw_auditorias where id = current_setting('t.oficial')::uuid) <= 0 then raise exception 'FALHA 7c: penalizacao nao recalculada'; end if;
  if not (select mes_fechado from vw_historico_notas where auditoria_id = current_setting('t.vm_aud')::uuid) then raise exception 'FALHA 7d'; end if;
  if not exists (select 1 from registro_acoes where acao = 'ajustou nota da auditoria' and (detalhes ->> 'mes_fechado')::boolean) then raise exception 'FALHA 7e'; end if;
  -- parametro novo continua sem recalcular mes fechado fora de um ajuste
  update parametros_penalizacao set pontos = 3 where unidade_id = 1 and ativo;
  if (select penalizacao from vw_auditorias where id = current_setting('t.oficial')::uuid) = 3 then raise exception 'FALHA 7f: mes fechado recalculado sem ajuste'; end if;
end $$;
\echo    OK

\echo 8. Seguranca: nada novo exposto
reset role;
do $$ begin
  if has_function_privilege('anon', 'public.ajustar_nota_auditoria(uuid, numeric, text)', 'execute')
     or has_table_privilege('anon', 'public.historico_notas', 'select') or has_table_privilege('authenticated', 'public.historico_notas', 'insert')
     or has_table_privilege('anon', 'public.vw_historico_notas', 'select') or has_table_privilege('anon', 'public.consolidacoes', 'select') then
    raise exception 'FALHA 8a'; end if;
end $$;
\echo    OK

select 'TESTES DA V1.5 PASSARAM' as resultado;
