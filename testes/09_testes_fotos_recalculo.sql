-- Testes da v1.6 (migration 14): fotos na autoauditoria publica e recalculo
-- automatico das premiacoes. Banco novo: migrations + seed.
\set ON_ERROR_STOP 1

insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000e1', 'mestre@login.5s'),
 ('00000000-0000-0000-0000-0000000000e2', 'auditor@login.5s'),
 ('00000000-0000-0000-0000-0000000000e3', 'analista@login.5s');
\i testes/apoio_usuarios.sql
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000e1', 'Mestre', 'mestre', null, 'admin');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000e2', 'Auditor Matriz', 'auditor', null, 'auditor');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000e3', 'Analista Leitora', 'analista', null, 'admin_local');
insert into usuarios_unidades values ('00000000-0000-0000-0000-0000000000e2', 1), ('00000000-0000-0000-0000-0000000000e3', 1);
insert into auditores (nome, usuario_id) values ('Auditor Matriz', '00000000-0000-0000-0000-0000000000e2');

create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', case when p_id is null then '{"role":"anon"}' else json_build_object('sub', p_id, 'role', 'authenticated')::text end, false); end $$;
create temporary table t_s (k text primary key, id int);
insert into t_s select 'op' || row_number() over (order by id), id from setores where unidade_id = 1 and classificacao = 'Áreas Operacionais' order by id limit 3;
insert into t_s select 'adm' || row_number() over (order by id), id from setores where unidade_id = 1 and checklist = 'areas_administrativas' order by id limit 1;
insert into t_s select 'comum1', setor_id from areas_comuns ac join setores s on s.id = ac.setor_id where s.unidade_id = 1 and ac.ativo order by setor_id limit 1;
insert into t_s select 'sup', id from setores where unidade_id = 1 and classificacao = 'Áreas de Suporte' and nome = 'TI';
insert into t_s select 'fab', id from setores where unidade_id = 2 and classificacao = 'Áreas Operacionais' order by id limit 1;
create or replace function pg_temp.s(k text) returns int language sql security definer as $$ select id from pg_temp.t_s where t_s.k = $1 $$;
create or replace function pg_temp.aud(p_setor int, p_comp date, p_nota numeric, p_tipo text default 'Auditoria do Mês')
returns uuid language plpgsql security definer as $$
declare v uuid := gen_random_uuid(); begin
  insert into public.auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel,
    data_auditoria, competencia, qtd_conforme, qtd_nao_conforme, qtd_na, nota, nota_final)
  select v, s.unidade_id, s.id, s.checklist, p_tipo, '00000000-0000-0000-0000-0000000000e2',
         (select id from public.auditores where nome = 'Auditor Matriz'), 'Responsavel', p_comp + 10, p_comp, 10, 0, 0, p_nota, p_nota
  from public.setores s where s.id = p_setor;
  return v; end $$;
create or replace function pg_temp.hp(p_setor int, p_mod text, p_comp date) returns public.historico_premiacoes language sql security definer as $$
  select * from public.historico_premiacoes where setor_id = p_setor and modalidade = p_mod and competencia = p_comp $$;
create or replace function pg_temp.st(p_setor int, p_mod text, p_comp date) returns text language sql security definer as $$
  select status from public.historico_premiacoes where setor_id = p_setor and modalidade = p_mod and competencia = p_comp $$;
create or replace function pg_temp.nrec() returns bigint language sql security definer as $$ select count(*) from public.historico_recalculos_premiacoes $$;
create or replace function pg_temp.mes() returns date language sql as $$ select date_trunc('month', now() at time zone 'America/Sao_Paulo')::date $$;
grant execute on all functions in schema pg_temp to anon, authenticated;
grant select on pg_temp.t_s to anon, authenticated;

-- =====================================================================
\echo 1. Autoauditoria publica: abrir e enviar fotos sem login
-- =====================================================================
select pg_temp.como(null);
set role anon;
select set_config('t.envio', iniciar_autoauditoria_publica(pg_temp.s('sup'))::text, false);
do $$ declare v_p int; v_p2 int; begin
  begin perform iniciar_autoauditoria_publica(pg_temp.s('op1')); raise exception 'FALHA 1a: abriu area operacional'; exception when invalid_parameter_value then null; end;
  select p.id into v_p from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo order by p.ordem limit 1;
  exception when insufficient_privilege then null;   -- anon nao le perguntas: buscamos abaixo como dono
end $$;
reset role;
select set_config('t.p1', (select p.id::text from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo order by p.ordem limit 1), false),
       set_config('t.p2', (select p.id::text from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo order by p.ordem offset 1 limit 1), false),
       set_config('t.pop', (select p.id::text from perguntas p join setores s on s.checklist = p.checklist where s.id = pg_temp.s('op1') and p.ativo
                              and p.checklist <> (select checklist from setores where id = pg_temp.s('sup')) limit 1), false);
create or replace function pg_temp.cam(p_envio text, p_perg text, p_un int default 1) returns text language sql as $$
  select p_un || '/' || p_envio || '/' || p_perg || '/' || gen_random_uuid() || '.jpg' $$;
grant execute on function pg_temp.cam(text, text, int) to anon;
set role anon;
do $$ declare c text; begin
  -- foto valida
  insert into storage.objects (bucket_id, name) values ('fotos', pg_temp.cam(current_setting('t.envio'), current_setting('t.p1')));
  -- pasta de autoauditoria que nao foi aberta
  begin insert into storage.objects (bucket_id, name) values ('fotos', pg_temp.cam(gen_random_uuid()::text, current_setting('t.p1')));
        raise exception 'FALHA 1b: pasta nao aberta'; exception when insufficient_privilege then null; end;
  -- outra unidade
  begin insert into storage.objects (bucket_id, name) values ('fotos', pg_temp.cam(current_setting('t.envio'), current_setting('t.p1'), 2));
        raise exception 'FALHA 1c: outra unidade'; exception when insufficient_privilege then null; end;
  -- pergunta de outro formulario
  begin insert into storage.objects (bucket_id, name) values ('fotos', pg_temp.cam(current_setting('t.envio'), current_setting('t.pop')));
        raise exception 'FALHA 1d: pergunta de outro formulario'; exception when insufficient_privilege then null; end;
  -- caminho fora do padrao
  begin insert into storage.objects (bucket_id, name) values ('fotos', '1/' || current_setting('t.envio') || '/qualquer.png');
        raise exception 'FALHA 1e: caminho fora do padrao'; exception when insufficient_privilege then null; end;
  -- ate 20 fotos por pergunta: 19 a mais = 20; a 21a e recusada
  for i in 1..19 loop insert into storage.objects (bucket_id, name) values ('fotos', pg_temp.cam(current_setting('t.envio'), current_setting('t.p1'))); end loop;
  begin insert into storage.objects (bucket_id, name) values ('fotos', pg_temp.cam(current_setting('t.envio'), current_setting('t.p1')));
        raise exception 'FALHA 1f: 21a foto'; exception when insufficient_privilege then null; end;
  insert into storage.objects (bucket_id, name) values ('fotos', pg_temp.cam(current_setting('t.envio'), current_setting('t.p2')));
  -- anonimo nao le nem apaga fotos
  -- (como no Supabase, o anonimo tem acesso a tabela e o RLS decide: nao ve nenhuma foto)
  begin if exists (select 1 from storage.objects where bucket_id = 'fotos') then raise exception 'FALHA 1g: anon leu fotos'; end if; exception when insufficient_privilege then null; end;
  begin delete from storage.objects; raise exception 'FALHA 1h: anon apagou'; exception when insufficient_privilege then null; end;
  begin perform 1 from autoauditorias_publicas_envios; raise exception 'FALHA 1i'; exception when insufficient_privilege then null; end;
end $$;
reset role;
\echo    OK

-- =====================================================================
\echo 2. Registro com fotos: validacao, vinculos e fotos preservadas
-- =====================================================================
create or replace function pg_temp.respostas(p_envio text, p_fotos_p1 int, p_fotos_p2 int, p_extra text default null)
returns jsonb language sql security definer as $$
  select jsonb_agg(jsonb_build_object('pergunta_id', p.id,
           'resultado', case when p.id = current_setting('t.p1')::int then 'NC' else 'C' end,
           'observacao', case when p.id = current_setting('t.p1')::int then 'Cabos soltos' end,
           'imagens', coalesce((select jsonb_agg(jsonb_build_object('caminho', x.name, 'nome_arquivo', 'foto.jpg', 'legenda', 'evidência'))
                                from (select o.name from storage.objects o
                                      where o.name like '1/' || p_envio || '/' || p.id || '/%'
                                      order by o.name limit case when p.id = current_setting('t.p1')::int then p_fotos_p1
                                                                 when p.id = current_setting('t.p2')::int then p_fotos_p2 else 0 end) x), '[]'::jsonb)
             || case when p_extra is not null and p.id = current_setting('t.p2')::int then jsonb_build_array(jsonb_build_object('caminho', p_extra)) else '[]'::jsonb end)
         order by p.ordem)
  from public.perguntas p join public.setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo $$;
grant execute on function pg_temp.respostas(text, int, int, text) to anon;
select set_config('t.resp_ok', pg_temp.respostas(current_setting('t.envio'), 20, 1)::text, false),
       set_config('t.resp_falsa', pg_temp.respostas(current_setting('t.envio'), 1, 1, pg_temp.cam(current_setting('t.envio'), current_setting('t.p2')))::text, false),
       set_config('t.resp_21', jsonb_set(pg_temp.respostas(current_setting('t.envio'), 20, 1), '{0,imagens}',
         (pg_temp.respostas(current_setting('t.envio'), 20, 1) -> 0 -> 'imagens') || jsonb_build_array(jsonb_build_object('caminho', pg_temp.cam(current_setting('t.envio'), current_setting('t.p1')))))::text, false);
set role anon;
do $$ begin
  -- foto que nao foi enviada
  begin perform registrar_autoauditoria_publica(jsonb_build_object('id', current_setting('t.envio'), 'setor_id', pg_temp.s('sup'), 'colaborador', 'Maria Teste',
          'respostas', current_setting('t.resp_falsa')::jsonb)); raise exception 'FALHA 2a: foto nao enviada'; exception when invalid_parameter_value then null; end;
  -- 21 fotos numa pergunta
  begin perform registrar_autoauditoria_publica(jsonb_build_object('id', current_setting('t.envio'), 'setor_id', pg_temp.s('sup'), 'colaborador', 'Maria Teste',
          'respostas', current_setting('t.resp_21')::jsonb)); raise exception 'FALHA 2b: 21 fotos'; exception when invalid_parameter_value then null; end;
  -- fotos de uma autoauditoria em outra (id diferente da pasta)
  begin perform registrar_autoauditoria_publica(jsonb_build_object('id', gen_random_uuid(), 'setor_id', pg_temp.s('sup'), 'colaborador', 'Maria Teste',
          'respostas', current_setting('t.resp_ok')::jsonb)); raise exception 'FALHA 2c: fotos de outra pasta'; exception when invalid_parameter_value then null; end;
  perform registrar_autoauditoria_publica(jsonb_build_object('id', current_setting('t.envio'), 'setor_id', pg_temp.s('sup'), 'colaborador', 'Maria Teste',
          'respostas', current_setting('t.resp_ok')::jsonb));
  -- depois de registrada, a pasta fecha para novos envios
  begin insert into storage.objects (bucket_id, name) values ('fotos', pg_temp.cam(current_setting('t.envio'), current_setting('t.p2')));
        raise exception 'FALHA 2d: pasta continua aberta'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ declare a public.auditorias; begin
  select * into a from auditorias where id = current_setting('t.envio')::uuid;
  if a.tipo_auditoria <> 'Auto Auditoria' or a.origem <> 'painel_publico' then raise exception 'FALHA 2e: %', a; end if;
  if (select count(*) from imagens i where i.auditoria_id = a.id and i.pergunta_id = current_setting('t.p1')::int and i.setor_id = a.setor_id) <> 20
     or (select count(*) from imagens i where i.auditoria_id = a.id and i.pergunta_id = current_setting('t.p2')::int) <> 1 then raise exception 'FALHA 2f: vinculos'; end if;
  if exists (select 1 from imagens i where i.auditoria_id = a.id and (i.usuario_id is not null or i.legenda <> 'evidência' or i.tamanho_bytes is null)) then raise exception 'FALHA 2g'; end if;
  if (select usado_em from autoauditorias_publicas_envios where id = a.id) is null then raise exception 'FALHA 2h: envio nao marcado'; end if;
end $$;
-- quem tem Auditorias: Consultar na unidade ve as fotos; o painel publico nao
select pg_temp.como('00000000-0000-0000-0000-0000000000e1');
set role authenticated;
do $$ begin
  if (select count(*) from storage.objects o where o.name like '1/' || current_setting('t.envio') || '/%') < 21 then raise exception 'FALHA 2i: mestre nao ve fotos'; end if;
end $$;
reset role;
select set_config('t.resp_sem', (select jsonb_agg(jsonb_build_object('pergunta_id', p.id, 'resultado', 'C')) from public.perguntas p
  join public.setores s on s.checklist = p.checklist where s.id = pg_temp.s('sup') and p.ativo)::text, false);
set role anon;
do $$ begin
  if exists (select 1 from information_schema.columns where table_name in ('vw_publico_setores', 'vw_publico_historico') and column_name ~ '(foto|caminho|imagem)') then raise exception 'FALHA 2j'; end if;
  -- sem fotos continua funcionando, mesmo sem abrir antes (compatibilidade)
  perform registrar_autoauditoria_publica(jsonb_build_object('id', gen_random_uuid(), 'setor_id', pg_temp.s('sup'), 'colaborador', 'Joao Teste',
          'respostas', current_setting('t.resp_sem')::jsonb));
end $$;
reset role;
\echo    OK

-- =====================================================================
-- Cenario das premiacoes: Matriz (1) e Fabril (2), 2025
-- =====================================================================
insert into configuracao_premiacoes (unidade_id, setor_id, classificacao, modalidade, periodicidade, valor, nota_minima, nota_exigida, exige_autoauditorias, vigencia_inicio)
select s.unidade_id, s.id, s.classificacao, m.codigo, m.periodicidade, m.valor_padrao, m.nota_minima_padrao, m.nota_exigida_padrao, m.exige_autoauditorias_padrao, '2025-01-01'
from setores s cross join modalidades_premiacao m
where (s.id in (pg_temp.s('op1'), pg_temp.s('op2'), pg_temp.s('op3'), pg_temp.s('fab')) and m.codigo in ('trofeu_rotativo', 'operacional_mensal'))
   or (s.id = pg_temp.s('adm1') and m.codigo = 'administrativa_trimestral');
select set_config('t.a_op1', pg_temp.aud(pg_temp.s('op1'), '2025-05-01', 10)::text, false),
       set_config('t.a_op2', pg_temp.aud(pg_temp.s('op2'), '2025-05-01', 10)::text, false),
       set_config('t.a_op3', pg_temp.aud(pg_temp.s('op3'), '2025-05-01', 9.5)::text, false),
       set_config('t.a_fab', pg_temp.aud(pg_temp.s('fab'), '2025-05-01', 10)::text, false),
       set_config('t.a_adm', pg_temp.aud(pg_temp.s('adm1'), '2025-06-01', 10)::text, false),
       set_config('t.a_comum', pg_temp.aud(pg_temp.s('comum1'), '2025-06-01', 9)::text, false);
select pg_temp.aud(pg_temp.s('adm1'), m, 9.5, 'Auto Auditoria') from (values (date '2025-04-01'), ('2025-05-01'), ('2025-06-01')) v(m);
select pg_temp.como('00000000-0000-0000-0000-0000000000e1');
select apurar_premiacoes(1::smallint, 2025), apurar_premiacoes(2::smallint, 2025);
insert into competencias (unidade_id, competencia, status) select u, m, 'fechada'
  from (values (1), (2)) x(u), (values (date '2025-04-01'), ('2025-05-01'), ('2025-06-01')) y(m)
  on conflict (unidade_id, competencia) do update set status = 'fechada';
select apurar_premiacoes(1::smallint, 2025);
create or replace function pg_temp.ajustar(p_aud text, p_nota numeric, p_motivo text default 'Reavaliação do item pela supervisão')
returns void language plpgsql as $$ begin perform public.ajustar_nota_auditoria(current_setting(p_aud)::uuid, p_nota, p_motivo); end $$;

\echo 3. Nota 10 elegivel; 10 para 9 deixa de ser; 9 para 10 recupera (periodo fechado)
do $$ declare r record; begin
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01') <> 'elegivel' then raise exception 'FALHA 3a'; end if;
  if (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01')).criterios_pendentes <> '{}' then raise exception 'FALHA 3a2'; end if;
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000e1');
select pg_temp.ajustar('t.a_op1', 9, 'Item 4 reavaliado: estava fora do padrão');
do $$ declare r record; begin
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01') <> 'nao_elegivel' then raise exception 'FALHA 3b: %', pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01'); end if;
  select * into r from historico_recalculos_premiacoes where premiacao_id = (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01')).id order by id desc limit 1;
  if r.status_anterior <> 'elegivel' or r.status_novo <> 'nao_elegivel' or r.valor_anterior <> 50 or r.conquistado_anterior <> 50 or r.conquistado_novo <> 0
     or r.nota_auditoria_anterior <> 10 or r.nota_auditoria_nova <> 9 or r.nota_anterior <> 10 or r.nota_nova <> 9
     or r.auditoria_origem_id <> current_setting('t.a_op1')::uuid or r.tipo_auditoria_origem <> 'Auditoria do Mês'
     or r.motivo <> 'Ajuste de nota: Item 4 reavaliado: estava fora do padrão' or r.responsavel_id <> '00000000-0000-0000-0000-0000000000e1' then
    raise exception 'FALHA 3c: %', row_to_json(r); end if;
  if not exists (select 1 from registro_acoes where acao = 'recalculou premiações') then raise exception 'FALHA 3d: registro de acoes'; end if;
end $$;
select pg_temp.ajustar('t.a_op1', 10);
do $$ begin
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01') <> 'elegivel' then raise exception 'FALHA 3e: nao recuperou'; end if;
  if (select count(*) from historico_recalculos_premiacoes where premiacao_id = (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01')).id) <> 2 then raise exception 'FALHA 3f'; end if;
end $$;
\echo    OK

\echo 4. Trofeu rotativo: nova maior nota, empate e vencedor atualizados
do $$ begin
  -- op1 e op2 com 10: empate aguardando sorteio
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-05-01') <> 'aguardando_avaliacao' or pg_temp.st(pg_temp.s('op2'), 'trofeu_rotativo', '2025-05-01') <> 'aguardando_avaliacao' then raise exception 'FALHA 4a'; end if;
end $$;
select pg_temp.ajustar('t.a_op2', 9.8);
do $$ begin
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-05-01') <> 'elegivel' or pg_temp.st(pg_temp.s('op2'), 'trofeu_rotativo', '2025-05-01') <> 'nao_elegivel'
     or pg_temp.st(pg_temp.s('op3'), 'trofeu_rotativo', '2025-05-01') <> 'nao_elegivel' then raise exception 'FALHA 4b'; end if;
end $$;
select pg_temp.ajustar('t.a_op3', 10);
do $$ begin
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-05-01') <> 'aguardando_avaliacao' or pg_temp.st(pg_temp.s('op3'), 'trofeu_rotativo', '2025-05-01') <> 'aguardando_avaliacao' then raise exception 'FALHA 4c: novo empate'; end if;
end $$;
select pg_temp.ajustar('t.a_op3', 9.5);
\echo    OK

\echo 5. Area comum no ultimo mes do trimestre muda a administrativa trimestral
do $$ begin
  if pg_temp.st(pg_temp.s('adm1'), 'administrativa_trimestral', '2025-04-01') <> 'elegivel' then raise exception 'FALHA 5a: %', pg_temp.hp(pg_temp.s('adm1'), 'administrativa_trimestral', '2025-04-01'); end if;
end $$;
select pg_temp.ajustar('t.a_comum', 7);
do $$ declare r public.historico_premiacoes; begin
  r := pg_temp.hp(pg_temp.s('adm1'), 'administrativa_trimestral', '2025-04-01');
  if r.status <> 'nao_elegivel' or not ('Área comum abaixo de 8 no último mês do trimestre' = any (r.criterios_nao_atendidos)) then raise exception 'FALHA 5b: %', r; end if;
  if (select motivo from historico_recalculos_premiacoes where premiacao_id = r.id order by id desc limit 1) not like 'Ajuste de nota:%' then raise exception 'FALHA 5c'; end if;
end $$;
select pg_temp.ajustar('t.a_comum', 9);
do $$ begin
  if pg_temp.st(pg_temp.s('adm1'), 'administrativa_trimestral', '2025-04-01') <> 'elegivel' then raise exception 'FALHA 5d'; end if;
end $$;
\echo    OK

\echo 6. Outras unidades e outros periodos nao sao recalculados
do $$ begin
  if exists (select 1 from historico_recalculos_premiacoes where unidade_id = 2) then raise exception 'FALHA 6a: Fabril recalculada'; end if;
  if exists (select 1 from historico_recalculos_premiacoes where competencia not in ('2025-04-01', '2025-05-01', '2025-06-01')) then raise exception 'FALHA 6b: outro periodo'; end if;
  if pg_temp.st(pg_temp.s('fab'), 'operacional_mensal', '2025-05-01') <> 'elegivel' then raise exception 'FALHA 6c'; end if;
end $$;
\echo    OK

\echo 7. Validada e nao paga: validacao desfeita; paga: pagamento preservado e regularizacao
select pg_temp.como('00000000-0000-0000-0000-0000000000e1');
do $$ declare v bigint; r record; begin
  v := (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01')).id;
  perform atualizar_premiacao(v, 'aprovar');
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01') <> 'pagamento_pendente' then raise exception 'FALHA 7a'; end if;
end $$;
select pg_temp.ajustar('t.a_op1', 9.6);
do $$ declare h public.historico_premiacoes; r record; begin
  h := pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01');
  if h.status <> 'nao_elegivel' or h.validado_em is not null or h.observacoes not like '%Validação desfeita pelo recálculo%' then raise exception 'FALHA 7b: %', h; end if;
  select * into r from historico_recalculos_premiacoes where premiacao_id = h.id order by id desc limit 1;
  if r.status_anterior <> 'pagamento_pendente' or not r.validacao_desfeita then raise exception 'FALHA 7c'; end if;
end $$;
select pg_temp.ajustar('t.a_op1', 10);
do $$ declare v bigint; begin
  v := (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01')).id;
  perform atualizar_premiacao(v, 'aprovar');
  perform atualizar_premiacao(v, 'pagar', '2025-07-10', 'Carga Alelo');
end $$;
select pg_temp.ajustar('t.a_op1', 9);
do $$ declare h public.historico_premiacoes; g public.premiacoes_regularizacoes; begin
  h := pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01');
  if h.status <> 'pago' or h.pago_em <> '2025-07-10' or h.valor <> 50 or h.nota <> 10 then raise exception 'FALHA 7d: pagamento alterado %', h; end if;
  if h.recalculado_status <> 'nao_elegivel' or h.recalculado_nota <> 9 then raise exception 'FALHA 7e: %', h; end if;
  select * into g from premiacoes_regularizacoes where premiacao_id = h.id and situacao = 'pendente';
  if g.id is null or g.valor_pago <> 50 or g.valor_devido <> 0 or g.diferenca <> -50 or g.pago_em <> '2025-07-10' then raise exception 'FALHA 7f: %', g; end if;
  if (select regularizacao_id from historico_recalculos_premiacoes where premiacao_id = h.id order by id desc limit 1) <> g.id then raise exception 'FALHA 7g'; end if;
end $$;
-- voltou ao valor pago: a regularizacao se encerra sozinha
select pg_temp.ajustar('t.a_op1', 10);
do $$ begin
  if exists (select 1 from premiacoes_regularizacoes where premiacao_id = (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01')).id and situacao = 'pendente') then raise exception 'FALHA 7h'; end if;
  if not exists (select 1 from premiacoes_regularizacoes where situacao = 'sem_diferenca') then raise exception 'FALHA 7i'; end if;
end $$;
select pg_temp.ajustar('t.a_op1', 9);
do $$ declare g bigint; begin
  select id into g from premiacoes_regularizacoes where situacao = 'pendente';
  -- quem nao administra premiacoes nao resolve
  perform pg_temp.como('00000000-0000-0000-0000-0000000000e2');   -- auditor: nao administra premiacoes
  begin perform resolver_regularizacao_premiacao(g, 'regularizar', 'Desconto na próxima carga'); raise exception 'FALHA 7j'; exception when insufficient_privilege then null; end;
  perform pg_temp.como('00000000-0000-0000-0000-0000000000e1');
  begin perform resolver_regularizacao_premiacao(g, 'regularizar', ''); raise exception 'FALHA 7k: sem descricao'; exception when invalid_parameter_value then null; end;
  perform resolver_regularizacao_premiacao(g, 'regularizar', 'Desconto de R$ 50 na carga de agosto');
  if (select situacao || ':' || (resolvida_por = '00000000-0000-0000-0000-0000000000e1') from premiacoes_regularizacoes where id = g) <> 'regularizada:true' then raise exception 'FALHA 7l'; end if;
  if (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-05-01')).status <> 'pago' then raise exception 'FALHA 7m'; end if;
end $$;
\echo    OK

\echo 8. Recalculo idempotente: repetir nao duplica premiacao, historico nem regularizacao
select set_config('t.n', pg_temp.nrec()::text, false),
       set_config('t.g', (select count(*) from premiacoes_regularizacoes)::text, false),
       set_config('t.h', (select count(*) from historico_premiacoes)::text, false);
select pg_temp.como('00000000-0000-0000-0000-0000000000e1');
select apurar_premiacoes(1::smallint, 2025), apurar_premiacoes(1::smallint, 2025);
select apurar_periodo(1::smallint, 'operacional_mensal', '2025-05-01', true), apurar_periodo(1::smallint, 'trofeu_rotativo', '2025-05-01', true),
       apurar_periodo(1::smallint, 'administrativa_trimestral', '2025-04-01', true);
do $$ begin
  if pg_temp.nrec()::text <> current_setting('t.n') then raise exception 'FALHA 8a: historico duplicado'; end if;
  if (select count(*) from premiacoes_regularizacoes)::text <> current_setting('t.g') then raise exception 'FALHA 8b: regularizacao duplicada'; end if;
  if (select count(*) from historico_premiacoes)::text <> current_setting('t.h') then raise exception 'FALHA 8c: premiacao duplicada'; end if;
  if exists (select setor_id, modalidade, competencia from historico_premiacoes group by 1, 2, 3 having count(*) > 1) then raise exception 'FALHA 8d'; end if;
  if exists (select premiacao_id from premiacoes_regularizacoes where situacao = 'pendente' group by 1 having count(*) > 1) then raise exception 'FALHA 8e'; end if;
  if exists (select 1 from premiacoes_fila) then raise exception 'FALHA 8f: fila nao processada'; end if;
end $$;
\echo    OK

\echo 9. Cancelamento recalcula; historico completo e visivel so para quem pode
select pg_temp.como('00000000-0000-0000-0000-0000000000e1');
select set_config('t.a_jul', pg_temp.aud(pg_temp.s('op3'), '2025-07-01', 10)::text, false);   -- julho aberto
select apurar_premiacoes(1::smallint, 2025);
select cancelar_auditoria(current_setting('t.a_jul')::uuid, 'Auditoria registrada no setor errado');
do $$ declare r record; begin
  select * into r from historico_recalculos_premiacoes where premiacao_id = (pg_temp.hp(pg_temp.s('op3'), 'operacional_mensal', '2025-07-01')).id order by id desc limit 1;
  if r.motivo <> 'Auditoria cancelada: Auditoria registrada no setor errado' or r.status_anterior <> 'elegivel' or r.status_novo <> 'aguardando_avaliacao' then raise exception 'FALHA 9a: %', row_to_json(r); end if;
end $$;
set role authenticated;
do $$ begin
  if (select count(*) from vw_recalculos_premiacoes) <> (select count(*) from vw_recalculos_premiacoes where unidade_id = 1) or (select count(*) from vw_recalculos_premiacoes) < 10 then raise exception 'FALHA 9b'; end if;
  if (select responsavel from vw_recalculos_premiacoes order by id limit 1) <> 'Mestre' then raise exception 'FALHA 9c'; end if;
  if (select count(*) from vw_regularizacoes_premiacoes) <> 2 then raise exception 'FALHA 9d'; end if;
  if not exists (select 1 from vw_premiacoes where recalculado_status = 'nao_elegivel' and status = 'pago' and qtd_recalculos > 0) then raise exception 'FALHA 9e'; end if;
  begin perform 1 from historico_recalculos_premiacoes; raise exception 'FALHA 9f'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set role anon;
do $$ begin
  begin perform 1 from vw_recalculos_premiacoes; raise exception 'FALHA 9g'; exception when insufficient_privilege then null; end;
  begin perform resolver_regularizacao_premiacao(1, 'dispensar', 'teste anonimo'); raise exception 'FALHA 9h'; exception when insufficient_privilege then null; end;
end $$;
reset role;
\echo    OK

select 'TESTES DA V1.6 PASSARAM' as resultado;
