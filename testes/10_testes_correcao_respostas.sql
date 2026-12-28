-- Testes da v1.7 (migration 15): correcao de respostas com recalculo da nota,
-- da penalizacao e das premiacoes; permissoes de conferencia; autoauditoria
-- igual a auditoria oficial. Banco novo: migrations + seed.
\set ON_ERROR_STOP 1

insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000f1', 'mestre@login.5s'),
 ('00000000-0000-0000-0000-0000000000f2', 'auditor@login.5s'),
 ('00000000-0000-0000-0000-0000000000f3', 'semnada@login.5s'),
 ('00000000-0000-0000-0000-0000000000f4', 'consulta@login.5s'),
 ('00000000-0000-0000-0000-0000000000f5', 'respostas@login.5s'),
 ('00000000-0000-0000-0000-0000000000f6', 'historico@login.5s'),
 ('00000000-0000-0000-0000-0000000000f7', 'combinado@login.5s'),
 ('00000000-0000-0000-0000-0000000000f8', 'gestor@login.5s');
\i testes/apoio_usuarios.sql
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000f1', 'Mestre', 'mestre', null, 'admin');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000f2', 'Auditor Matriz', 'auditor', null, 'auditor');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000f3', 'Analista Sem Nada', 'semnada', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000f4', 'Analista Consulta', 'consulta', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000f5', 'Analista Respostas', 'respostas', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000f6', 'Analista Historico', 'historico', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000f7', 'Analista Combinado', 'combinado', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000f8', 'Analista Gestor', 'gestor', null, 'consulta');
insert into usuarios_unidades select u, 1 from unnest(array['00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000f3',
  '00000000-0000-0000-0000-0000000000f4', '00000000-0000-0000-0000-0000000000f5', '00000000-0000-0000-0000-0000000000f6',
  '00000000-0000-0000-0000-0000000000f7', '00000000-0000-0000-0000-0000000000f8']::uuid[]) u on conflict do nothing;
-- comeca sem nada: nenhuma permissao vem do tipo Analista
delete from usuarios_permissoes where usuario_id in ('00000000-0000-0000-0000-0000000000f3', '00000000-0000-0000-0000-0000000000f4',
  '00000000-0000-0000-0000-0000000000f5', '00000000-0000-0000-0000-0000000000f6', '00000000-0000-0000-0000-0000000000f7', '00000000-0000-0000-0000-0000000000f8');
insert into usuarios_permissoes (usuario_id, permissao, nivel) values
  ('00000000-0000-0000-0000-0000000000f4', 'auditorias', 'consultar'),
  ('00000000-0000-0000-0000-0000000000f5', 'auditorias', 'consultar'),
  ('00000000-0000-0000-0000-0000000000f5', 'respostas', 'editar'),
  ('00000000-0000-0000-0000-0000000000f6', 'historico_alteracoes', 'visualizar'),
  ('00000000-0000-0000-0000-0000000000f7', 'auditorias', 'consultar'),
  ('00000000-0000-0000-0000-0000000000f7', 'respostas', 'editar'),
  ('00000000-0000-0000-0000-0000000000f7', 'historico_alteracoes', 'visualizar'),
  ('00000000-0000-0000-0000-0000000000f8', 'usuarios', 'administrar'),
  ('00000000-0000-0000-0000-0000000000f8', 'auditorias', 'consultar');
insert into auditores (nome, usuario_id) values ('Auditor Matriz', '00000000-0000-0000-0000-0000000000f2');

create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', case when p_id is null then '{"role":"anon"}' else json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p_id, 'role', 'authenticated')::text end, false); end $$;
create temporary table t_s (k text primary key, id int);
insert into t_s select 'op' || row_number() over (order by id), id from setores where unidade_id = 1 and classificacao = 'Áreas Operacionais' order by id limit 3;
insert into t_s select 'comum1', setor_id from areas_comuns ac join setores s on s.id = ac.setor_id where s.unidade_id = 1 and ac.ativo order by setor_id limit 1;
insert into t_s select 'sup', id from setores where unidade_id = 1 and classificacao = 'Áreas de Suporte' and nome = 'TI';
create or replace function pg_temp.s(k text) returns int language sql security definer as $$ select id from pg_temp.t_s where t_s.k = $1 $$;
-- auditoria com respostas reais: as p_nc primeiras perguntas NC (com observacao), as p_na seguintes N/A, o resto C
create or replace function pg_temp.aud(p_setor int, p_comp date, p_nc int, p_na int default 0, p_tipo text default 'Auditoria do Mês')
returns uuid language plpgsql security definer as $$
declare v uuid := gen_random_uuid(); s public.setores; v_c int; v_nc int; v_na int; begin
  select * into s from public.setores where id = p_setor;
  perform public.garantir_competencia(s.unidade_id, p_comp);
  insert into public.auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel,
    data_auditoria, competencia, qtd_conforme, qtd_nao_conforme, qtd_na, nota, nota_final)
  values (v, s.unidade_id, s.id, s.checklist, p_tipo, '00000000-0000-0000-0000-0000000000f2',
          (select id from public.auditores where nome = 'Auditor Matriz'), 'Responsavel', p_comp + 10, p_comp, 0, 0, 0, null, null);
  insert into public.respostas (auditoria_id, pergunta_id, resultado, observacao)
  select v, p.id, case when rn <= p_nc then 'NC' when rn <= p_nc + p_na then 'NA' else 'C' end,
         case when rn <= p_nc then 'Nao conformidade de teste ' || rn end
  from (select p.*, row_number() over (order by p.ordem) rn from public.perguntas p where p.checklist = s.checklist and p.ativo) p;
  select count(*) filter (where resultado = 'C'), count(*) filter (where resultado = 'NC'), count(*) filter (where resultado = 'NA')
    into v_c, v_nc, v_na from public.respostas where auditoria_id = v;
  update public.auditorias set qtd_conforme = v_c, qtd_nao_conforme = v_nc, qtd_na = v_na,
         nota = round(v_c::numeric / nullif(v_c + v_nc, 0) * 10, 3), nota_final = round(v_c::numeric / nullif(v_c + v_nc, 0) * 10, 3) where id = v;
  perform public.recalcular_penalizacao_unidade(s.unidade_id, p_comp);
  return v; end $$;
create or replace function pg_temp.perg(p_aud uuid, p_n int) returns int language sql security definer as $$
  select r.pergunta_id from public.respostas r join public.perguntas p on p.id = r.pergunta_id where r.auditoria_id = p_aud order by p.ordem offset p_n - 1 limit 1 $$;
create or replace function pg_temp.a(p_aud uuid) returns public.auditorias language sql security definer as $$ select * from public.auditorias where id = p_aud $$;
create or replace function pg_temp.npergs(p_setor int) returns int language sql security definer as $$
  select count(*)::int from public.perguntas p join public.setores s on s.checklist = p.checklist where s.id = p_setor and p.ativo $$;
create or replace function pg_temp.corrigir(p_quem text, p_aud uuid, p_n int, p_res text, p_motivo text, p_obs text default null)
returns text language plpgsql as $$
begin
  perform pg_temp.como(p_quem);
  perform corrigir_resposta_auditoria(p_aud, pg_temp.perg(p_aud, p_n), p_res, p_motivo, p_obs);
  return 'ok';
exception when insufficient_privilege then return 'negado'; when invalid_parameter_value then return 'invalido: ' || sqlerrm;
end $$;
grant execute on all functions in schema pg_temp to anon, authenticated;
grant select on pg_temp.t_s to anon, authenticated;

-- mes aberto para as auditorias de teste
select set_config('t.mes', '2027-01-01', false);

-- =====================================================================
\echo 1. Autoauditoria: mesmo formulario da auditoria oficial (perguntas, alternativas, instrucoes)
-- =====================================================================
update perguntas set instrucao = 'Instrucao de teste do item' where id = (select p.id from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo order by p.ordem limit 1);
do $$ declare v_dif int; begin
  select count(*) into v_dif from (
    (select p.id, p.ordem::smallint, p.secao, p.texto, p.instrucao from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo
     except select pergunta_id, ordem, secao, texto, instrucao from publico_formulario_autoauditoria(pg_temp.s('sup')))
    union all
    (select pergunta_id, ordem, secao, texto, instrucao from publico_formulario_autoauditoria(pg_temp.s('sup'))
     except select p.id, p.ordem::smallint, p.secao, p.texto, p.instrucao from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo)) x;
  if v_dif <> 0 then raise exception 'FALHA 1a: formulario diferente (% linhas)', v_dif; end if;
  if not exists (select 1 from publico_formulario_autoauditoria(pg_temp.s('sup')) where instrucao = 'Instrucao de teste do item') then raise exception 'FALHA 1b: instrucao'; end if;
end $$;
\echo    OK

-- =====================================================================
\echo 2. Autoauditoria: observacao por pergunta e Nao conforme com observacao OU foto
-- =====================================================================
select pg_temp.como(null);
set role anon;
select set_config('t.envio', iniciar_autoauditoria_publica(pg_temp.s('sup'))::text, false);
reset role;
select set_config('t.p1', (select p.id::text from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo order by p.ordem limit 1), false),
       set_config('t.p2', (select p.id::text from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo order by p.ordem offset 1 limit 1), false),
       set_config('t.p3', (select p.id::text from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo order by p.ordem offset 2 limit 1), false);
select set_config('t.foto', '1/' || current_setting('t.envio') || '/' || current_setting('t.p1') || '/' || gen_random_uuid() || '.jpg', false);
set role anon;
insert into storage.objects (bucket_id, name) values ('fotos', current_setting('t.foto'));
reset role;
-- p1: NC so com foto; p2: NC sem nada (recusado); p3: C com observacao
create or replace function pg_temp.resp_auto(p_p2_obs text) returns jsonb language sql security definer as $$
  select jsonb_agg(jsonb_build_object('pergunta_id', p.id,
           'resultado', case when p.id in (current_setting('t.p1')::int, current_setting('t.p2')::int) then 'NC' else 'C' end,
           'observacao', case when p.id = current_setting('t.p2')::int then p_p2_obs when p.id = current_setting('t.p3')::int then 'Observacao num item conforme' end,
           'imagens', case when p.id = current_setting('t.p1')::int then jsonb_build_array(jsonb_build_object('caminho', current_setting('t.foto'), 'nome_arquivo', 'f.jpg')) else '[]'::jsonb end)
         order by p.ordem)
  from public.perguntas p join public.setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo $$;
grant execute on function pg_temp.resp_auto(text) to anon;
set role anon;
do $$ begin
  begin perform registrar_autoauditoria_publica(jsonb_build_object('id', current_setting('t.envio'), 'setor_id', pg_temp.s('sup'), 'colaborador', 'Joana Teste',
          'respostas', pg_temp.resp_auto(null))); raise exception 'FALHA 2a: NC sem observacao nem foto';
  exception when invalid_parameter_value then if sqlerrm not like '%sem observação nem foto%' then raise exception 'FALHA 2a: %', sqlerrm; end if; end;
  perform registrar_autoauditoria_publica(jsonb_build_object('id', current_setting('t.envio'), 'setor_id', pg_temp.s('sup'), 'colaborador', 'Joana Teste',
          'respostas', pg_temp.resp_auto('Descricao do problema')));
end $$;
reset role;
do $$ begin
  if (select observacao from respostas where auditoria_id = current_setting('t.envio')::uuid and pergunta_id = current_setting('t.p1')::int) is not null then raise exception 'FALHA 2b'; end if;
  if (select observacao from respostas where auditoria_id = current_setting('t.envio')::uuid and pergunta_id = current_setting('t.p3')::int) <> 'Observacao num item conforme' then raise exception 'FALHA 2c: observacao do item C'; end if;
  if (select count(*) from imagens where auditoria_id = current_setting('t.envio')::uuid and pergunta_id = current_setting('t.p1')::int) <> 1 then raise exception 'FALHA 2d'; end if;
end $$;
\echo    OK

-- =====================================================================
\echo 3. Permissoes: catalogo, concessao so pelo Mestre e nada automatico
-- =====================================================================
do $$ begin
  if (select niveis from permissoes where codigo = 'auditorias') <> array['consultar', 'cadastrar', 'excluir'] then raise exception 'FALHA 3a'; end if;
  if not (select administrativa from permissoes where codigo = 'respostas') or not (select administrativa from permissoes where codigo = 'historico_alteracoes') then raise exception 'FALHA 3b'; end if;
  if has_function_privilege('authenticated', 'public.ajustar_nota_auditoria(uuid, numeric, text)', 'execute') then raise exception 'FALHA 3c: ajuste manual ainda liberado'; end if;
  if has_function_privilege('anon', 'public.corrigir_resposta_auditoria(uuid, integer, text, text, text)', 'execute') then raise exception 'FALHA 3d: anon corrige'; end if;
end $$;
-- Analista com "Usuarios: Administrar" nao concede as permissoes novas (nem a si mesmo)
select pg_temp.como('f8');
set role authenticated;
do $$ begin
  begin perform admin_salvar_usuario('00000000-0000-0000-0000-0000000000f4', 'Analista Consulta', 'analista', true, false, array[1]::smallint[], null, null, null,
          '[{"permissao":"auditorias","nivel":"consultar","ativa":true},{"permissao":"respostas","nivel":"editar","ativa":true}]');
        raise exception 'FALHA 3e: analista concedeu Alterar respostas'; exception when insufficient_privilege then null; end;
  begin perform admin_salvar_usuario('00000000-0000-0000-0000-0000000000f8', 'Analista Gestor', 'analista', true, false, array[1]::smallint[], null, null, null,
          '[{"permissao":"usuarios","nivel":"administrar","ativa":true},{"permissao":"historico_alteracoes","nivel":"visualizar","ativa":true}]');
        raise exception 'FALHA 3f: analista concedeu a si mesmo'; exception when insufficient_privilege then null; end;
end $$;
reset role;
-- o Mestre concede e revoga
select pg_temp.como('f1');
set role authenticated;
select admin_salvar_usuario('00000000-0000-0000-0000-0000000000f4', 'Analista Consulta', 'analista', true, false, array[1]::smallint[], null, null, null,
  '[{"permissao":"auditorias","nivel":"consultar","ativa":true},{"permissao":"historico_alteracoes","nivel":"visualizar","ativa":true}]');
select admin_salvar_usuario('00000000-0000-0000-0000-0000000000f4', 'Analista Consulta', 'analista', true, false, array[1]::smallint[], null, null, null,
  '[{"permissao":"auditorias","nivel":"consultar","ativa":true}]');
reset role;
do $$ begin
  if (select array_agg(permissao || '.' || nivel order by permissao) from usuarios_permissoes where usuario_id = '00000000-0000-0000-0000-0000000000f4') <> array['auditorias.consultar'] then raise exception 'FALHA 3g'; end if;
end $$;
\echo    OK

-- =====================================================================
\echo 4. Correcao: permissoes, justificativa obrigatoria e alternativas validas
-- =====================================================================
select set_config('t.a1', pg_temp.aud(pg_temp.s('op1'), current_setting('t.mes')::date, 3, 1)::text, false);
do $$ declare v uuid := current_setting('t.a1')::uuid; x text; begin
  -- 19/20/26: sem permissao (sem nada, so consulta, so historico, auditor)
  foreach x in array array['f3', 'f4', 'f6', 'f2'] loop
    if pg_temp.corrigir(x, v, 1, 'C', 'Motivo valido para corrigir') <> 'negado' then raise exception 'FALHA 4a: % corrigiu', x; end if;
  end loop;
  if pg_temp.corrigir(null, v, 1, 'C', 'Motivo valido para corrigir') <> 'negado' then raise exception 'FALHA 4b: anonimo corrigiu'; end if;
  -- 11: justificativa obrigatoria
  if pg_temp.corrigir('f1', v, 1, 'C', '') not like 'invalido: O motivo da alteração é obrigatório%' then raise exception 'FALHA 4c'; end if;
  if pg_temp.corrigir('f1', v, 1, 'C', 'curto') not like 'invalido: O motivo%' then raise exception 'FALHA 4d'; end if;
  -- so as alternativas originais; nao repete a mesma
  if pg_temp.corrigir('f1', v, 1, 'X', 'Motivo valido para corrigir') not like 'invalido: Alternativa inválida%' then raise exception 'FALHA 4e'; end if;
  if pg_temp.corrigir('f1', v, 1, 'NC', 'Motivo valido para corrigir') not like 'invalido: A nova alternativa é igual%' then raise exception 'FALHA 4f'; end if;
  -- C -> NC sem observacao nem foto: recusado (mesma regra do registro)
  if pg_temp.corrigir('f1', v, 10, 'NC', 'Motivo valido para corrigir') not like 'invalido: Para marcar Não conforme%' then raise exception 'FALHA 4g'; end if;
  if (select count(*) from historico_respostas) <> 0 then raise exception 'FALHA 4h: gravou historico de tentativa'; end if;
end $$;
\echo    OK

-- =====================================================================
\echo 5. Recalculo da nota: NC->C, NC->N/A, C->NC (mesma formula do registro)
-- =====================================================================
do $$ declare v uuid := current_setting('t.a1')::uuid; n int := pg_temp.npergs(pg_temp.s('op1')); ant public.auditorias; dep public.auditorias; begin
  ant := pg_temp.a(v);   -- 3 NC, 1 NA
  if ant.nota <> round((n - 4)::numeric / (n - 1) * 10, 3) then raise exception 'FALHA 5a: base %', ant.nota; end if;
  -- 8: NC -> C (Analista com permissao de alterar respostas)
  if pg_temp.corrigir('f5', v, 1, 'C', 'Item 1 estava conforme na foto') <> 'ok' then raise exception 'FALHA 5b'; end if;
  dep := pg_temp.a(v);
  if dep.qtd_conforme <> n - 3 or dep.qtd_nao_conforme <> 2 or dep.qtd_na <> 1 or dep.nota <> round((n - 3)::numeric / (n - 1) * 10, 3) then raise exception 'FALHA 5c: %', row_to_json(dep); end if;
  -- 9: NC -> N/A (N/A sai do calculo)
  if pg_temp.corrigir('f7', v, 2, 'NA', 'Item 2 nao se aplica ao setor') <> 'ok' then raise exception 'FALHA 5d'; end if;
  dep := pg_temp.a(v);
  if dep.qtd_nao_conforme <> 1 or dep.qtd_na <> 2 or dep.nota <> round((n - 3)::numeric / (n - 2) * 10, 3) then raise exception 'FALHA 5e: %', row_to_json(dep); end if;
  -- 10: C -> NC com observacao do item
  if pg_temp.corrigir('f1', v, 10, 'NC', 'Item 10 tinha material fora do lugar', 'Material fora do lugar') <> 'ok' then raise exception 'FALHA 5f'; end if;
  dep := pg_temp.a(v);
  if dep.qtd_nao_conforme <> 2 or dep.nota <> round((n - 4)::numeric / (n - 2) * 10, 3) or dep.nota_final <> dep.nota then raise exception 'FALHA 5g: %', row_to_json(dep); end if;
  if (select observacao from respostas where auditoria_id = v and pergunta_id = pg_temp.perg(v, 10)) <> 'Material fora do lugar' then raise exception 'FALHA 5h'; end if;
  -- 18: nota do envio original continua rastreavel
  if dep.nota_registrada <> ant.nota then raise exception 'FALHA 5i: nota registrada %', dep.nota_registrada; end if;
end $$;
\echo    OK

-- =====================================================================
\echo 6. Penalizacao de 1 ponto por area comum: some, volta e nunca duplica
-- =====================================================================
-- area comum com nota abaixo de 8 por UMA nao conformidade a mais
select set_config('t.nc_comum', (floor(pg_temp.npergs(pg_temp.s('comum1')) * 0.2)::int + 1)::text, false);
select set_config('t.vc', pg_temp.aud(pg_temp.s('comum1'), current_setting('t.mes')::date, current_setting('t.nc_comum')::int)::text, false);
select set_config('t.o2', pg_temp.aud(pg_temp.s('op2'), current_setting('t.mes')::date, 0)::text, false);
select set_config('t.o3', pg_temp.aud(pg_temp.s('op3'), current_setting('t.mes')::date, 1)::text, false);
do $$ declare vc uuid := current_setting('t.vc')::uuid; o2 public.auditorias; h record; begin
  o2 := pg_temp.a(current_setting('t.o2')::uuid);
  if (pg_temp.a(vc)).nota >= 8 then raise exception 'FALHA 6a: area comum nao ficou abaixo de 8 (%)', (pg_temp.a(vc)).nota; end if;
  if o2.penalizacao <> 1 or o2.nota_final <> 9 then raise exception 'FALHA 6b: base %', row_to_json(o2); end if;
  if (pg_temp.a(current_setting('t.a1')::uuid)).penalizacao <> 1 then raise exception 'FALHA 6c'; end if;
  -- 13/14: corrige o item da area comum -> nota >= 8 -> penalizacao some de todos
  if pg_temp.corrigir('f1', vc, 1, 'C', 'Item da area comum estava conforme') <> 'ok' then raise exception 'FALHA 6d'; end if;
  if (pg_temp.a(vc)).nota < 8 then raise exception 'FALHA 6e'; end if;
  o2 := pg_temp.a(current_setting('t.o2')::uuid);
  if o2.penalizacao <> 0 or o2.nota_final <> 10 then raise exception 'FALHA 6f: desconto antigo mantido %', row_to_json(o2); end if;
  if exists (select 1 from penalizacoes where unidade_id = 1 and competencia = current_setting('t.mes')::date) then raise exception 'FALHA 6g'; end if;
  select * into h from historico_respostas where auditoria_id = vc order by id desc limit 1;
  if jsonb_array_length(h.setores_afetados) < 3 or h.penalizacao_anterior <> 0 then raise exception 'FALHA 6h: %', row_to_json(h); end if;
  -- volta para NC: a penalizacao volta UMA vez so (15)
  if pg_temp.corrigir('f1', vc, 1, 'NC', 'Revisao: item estava mesmo nao conforme') <> 'ok' then raise exception 'FALHA 6i'; end if;
  if (select count(*) from penalizacoes p where p.auditoria_id = current_setting('t.o2')::uuid) <> 1 then raise exception 'FALHA 6j: duplicou'; end if;
  if (pg_temp.a(current_setting('t.o2')::uuid)).nota_final <> 9 then raise exception 'FALHA 6k'; end if;
  -- e a propria area comum nao se penaliza
  if (pg_temp.a(vc)).penalizacao <> 0 then raise exception 'FALHA 6l'; end if;
end $$;
\echo    OK

-- =====================================================================
\echo 7. Mes fechado: corrige e recalcula; indicadores e painel usam o resultado valido
-- =====================================================================
update competencias set status = 'fechada', resultados_publicados = true where unidade_id = 1 and competencia = current_setting('t.mes')::date;
do $$ declare vc uuid := current_setting('t.vc')::uuid; h record; begin
  if pg_temp.corrigir('f1', vc, 1, 'C', 'Correcao apos o fechamento do mes') <> 'ok' then raise exception 'FALHA 7a'; end if;
  if (pg_temp.a(current_setting('t.o2')::uuid)).nota_final <> 10 then raise exception 'FALHA 7b: mes fechado nao recalculou'; end if;
  select * into h from historico_respostas where auditoria_id = vc order by id desc limit 1;
  if not h.mes_fechado then raise exception 'FALHA 7c'; end if;
  -- 16: painel publico e gestao mostram a nota corrigida
  if (select nota_final from vw_publico_setores where setor_id = pg_temp.s('op2') and competencia = current_setting('t.mes')::date) <> 10 then raise exception 'FALHA 7d'; end if;
  if (select nota from vw_publico_setores where setor_id = pg_temp.s('comum1') and competencia = current_setting('t.mes')::date) <> (pg_temp.a(vc)).nota then raise exception 'FALHA 7e'; end if;
end $$;
\echo    OK

-- =====================================================================
\echo 8. Historico: completo, em ordem e visivel so com a permissao propria
-- =====================================================================
do $$ declare n int; begin
  select count(*) into n from historico_respostas;
  if n <> 6 then raise exception 'FALHA 8a: % registros', n; end if;
  if exists (select 1 from historico_respostas h where h.resultado_anterior = h.resultado_novo and h.observacao_anterior is not distinct from h.observacao_nova) then raise exception 'FALHA 8b'; end if;
  if (select array_agg(resultado_anterior || '>' || resultado_novo order by id) from historico_respostas where auditoria_id = current_setting('t.vc')::uuid) <> array['NC>C', 'C>NC', 'NC>C'] then raise exception 'FALHA 8c'; end if;
  if exists (select 1 from historico_respostas where usuario_id is null or char_length(motivo) < 10) then raise exception 'FALHA 8d'; end if;
end $$;
-- 23: so com historico; 20/21: consulta e alterar respostas nao dao historico
create or replace function pg_temp.qh(p_quem text) returns bigint language plpgsql as $$
declare n bigint; begin perform pg_temp.como(p_quem); set local role authenticated; select count(*) into n from vw_historico_respostas; reset role; return n; end $$;
do $$ begin
  if pg_temp.qh('f6') <> 6 or pg_temp.qh('f7') <> 6 or pg_temp.qh('f1') <> 6 then raise exception 'FALHA 8e: com permissao nao ve'; end if;
  if pg_temp.qh('f3') <> 0 or pg_temp.qh('f4') <> 0 or pg_temp.qh('f5') <> 0 or pg_temp.qh('f2') <> 0 then raise exception 'FALHA 8f: sem permissao ve'; end if;
end $$;
set role anon;
do $$ begin begin perform 1 from vw_historico_respostas; raise exception 'FALHA 8g'; exception when insufficient_privilege then null; end; end $$;
reset role;
set role authenticated;
do $$ begin begin perform 1 from historico_respostas; raise exception 'FALHA 8h'; exception when insufficient_privilege then null; end; end $$;
reset role;
\echo    OK

-- =====================================================================
\echo 9. Revogacao, permissao suspensa e consulta sem alteracao
-- =====================================================================
update usuarios_permissoes set ativa = false where usuario_id = '00000000-0000-0000-0000-0000000000f5' and permissao = 'respostas';
do $$ begin
  if pg_temp.corrigir('f5', current_setting('t.a1')::uuid, 3, 'C', 'Tentativa com permissao suspensa') <> 'negado' then raise exception 'FALHA 9a: suspensa'; end if;
end $$;
delete from usuarios_permissoes where usuario_id = '00000000-0000-0000-0000-0000000000f7' and permissao = 'respostas';
do $$ begin
  if pg_temp.corrigir('f7', current_setting('t.a1')::uuid, 3, 'C', 'Tentativa com permissao revogada') <> 'negado' then raise exception 'FALHA 9b: revogada'; end if;
end $$;
-- quem so consulta le as respostas da auditoria, mas nao altera
create or replace function pg_temp.qr(p_quem text) returns bigint language plpgsql as $$
declare n bigint; begin perform pg_temp.como(p_quem); set local role authenticated; select count(*) into n from respostas where auditoria_id = current_setting('t.a1')::uuid; reset role; return n; end $$;
do $$ begin
  if pg_temp.qr('f4') = 0 then raise exception 'FALHA 9c: consulta nao le'; end if;
  if pg_temp.qr('f3') <> 0 or pg_temp.qr('f6') <> 0 then raise exception 'FALHA 9d: sem consulta le'; end if;
end $$;
select pg_temp.como('f4');
set role authenticated;
do $$ begin
  begin update respostas set resultado = 'C' where auditoria_id = current_setting('t.a1')::uuid; if found then raise exception 'FALHA 9e: update direto'; end if;
  exception when insufficient_privilege then null; end;
  begin update auditorias set nota = 10 where id = current_setting('t.a1')::uuid; if found then raise exception 'FALHA 9f: update direto'; end if;
  exception when insufficient_privilege then null; end;
end $$;
reset role;
\echo    OK

-- =====================================================================
\echo 10. Premiacoes recalculadas a partir da correcao
-- =====================================================================
select set_config('t.mes2', '2025-06-01', false);
insert into configuracao_premiacoes (unidade_id, setor_id, classificacao, modalidade, periodicidade, valor, nota_minima, nota_exigida, exige_autoauditorias, vigencia_inicio)
select s.unidade_id, s.id, s.classificacao, m.codigo, m.periodicidade, m.valor_padrao, m.nota_minima_padrao, m.nota_exigida_padrao, m.exige_autoauditorias_padrao, '2025-01-01'
from setores s cross join modalidades_premiacao m where s.id = pg_temp.s('op1') and m.codigo in ('trofeu_rotativo', 'operacional_mensal');
select set_config('t.p_op', pg_temp.aud(pg_temp.s('op1'), current_setting('t.mes2')::date, 0)::text, false);
select pg_temp.como('f1');
select apurar_premiacoes(1::smallint, 2025);
select set_config('t.antes', (select count(*) from historico_recalculos_premiacoes)::text, false);
select set_config('t.r10', pg_temp.corrigir('f1', current_setting('t.p_op')::uuid, 1, 'NC', 'Item 1 tinha nao conformidade', 'Falta de identificacao'), false);
do $$ declare r record; begin
  if current_setting('t.r10') <> 'ok' then raise exception 'FALHA 10a'; end if;
  select * into r from historico_recalculos_premiacoes order by id desc limit 1;
  if (select count(*) from historico_recalculos_premiacoes) <= current_setting('t.antes')::bigint then raise exception 'FALHA 10b: premiacao nao recalculou'; end if;
  if r.motivo <> 'Correção de resposta: Item 1 tinha nao conformidade' then raise exception 'FALHA 10c: %', r.motivo; end if;
  if r.nota_nova <> (pg_temp.a(current_setting('t.p_op')::uuid)).nota then raise exception 'FALHA 10d'; end if;
end $$;
\echo    OK

do $$ begin if public.versao_banco() <> '1.10.0' then raise exception 'FALHA: versao'; end if; end $$;
select 'TESTES DA V1.7 PASSARAM' as resultado;
