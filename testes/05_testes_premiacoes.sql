-- Testes das premiacoes (migration 10). Banco novo: migrations + seed.
-- Cenario em 2025 na Matriz (unidade 1): jan-mar FECHADOS, abr-jun abertos.
\set ON_ERROR_STOP 1

insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000a1', 'admin@login.5s'),
 ('00000000-0000-0000-0000-0000000000a2', 'auditor@login.5s'),
 ('00000000-0000-0000-0000-0000000000a3', 'leitor2@login.5s'),
 ('00000000-0000-0000-0000-0000000000a4', 'local2@login.5s');
\i testes/apoio_usuarios.sql
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000a1', 'Admin Geral', 'admin', null, 'admin');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000a2', 'Auditor Matriz', 'auditor', null, 'auditor');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000a3', 'Leitor Fabril', 'leitor2', null, 'leitor');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000a4', 'Admin Fabril', 'local2', null, 'admin_local');
insert into usuarios_unidades values ('00000000-0000-0000-0000-0000000000a2', 1), ('00000000-0000-0000-0000-0000000000a3', 2),
  ('00000000-0000-0000-0000-0000000000a4', 2);
insert into auditores (nome, usuario_id) values ('Auditor Matriz', '00000000-0000-0000-0000-0000000000a2');

create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, false); end $$;
grant execute on function pg_temp.como(text) to authenticated, anon;

-- Setores da Matriz usados no teste
create temporary table t_s (k text primary key, id int);
grant select on t_s to authenticated, anon;
insert into t_s select 'op' || row_number() over (order by id), id from setores where unidade_id = 1 and classificacao = 'Áreas Operacionais' order by id limit 3;
insert into t_s select 'adm' || row_number() over (order by id), id from setores where unidade_id = 1 and checklist = 'areas_administrativas' order by id limit 3;
insert into t_s select 'comum' || row_number() over (order by id), id from setores where unidade_id = 1 and classificacao = 'Áreas Comuns' order by id limit 2;
insert into t_s select 'fab', id from setores where unidade_id = 2 and classificacao = 'Áreas Operacionais' order by id limit 1;
create or replace function pg_temp.s(k text) returns int language sql security definer as $$ select id from pg_temp.t_s where t_s.k = $1 $$;
grant execute on function pg_temp.s(text) to authenticated, anon;

-- Auditoria direta (nota controlada; sem penalizacao)
create or replace function pg_temp.aud(p_setor int, p_comp date, p_nota numeric, p_tipo text default 'Auditoria do Mês')
returns void language sql security definer as $$
  insert into public.auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel,
    data_auditoria, competencia, qtd_conforme, qtd_nao_conforme, qtd_na, nota, nota_final)
  select gen_random_uuid(), s.unidade_id, s.id, s.checklist, p_tipo, '00000000-0000-0000-0000-0000000000a2',
         (select id from public.auditores where nome = 'Auditor Matriz'), 'Responsavel', p_comp + 10, p_comp, 10, 0, 0, p_nota, p_nota
  from public.setores s where s.id = p_setor
$$;
create or replace function pg_temp.st(p_setor int, p_mod text, p_comp date) returns text language sql security definer as $$
  select status from public.historico_premiacoes where setor_id = p_setor and modalidade = p_mod and competencia = p_comp $$;
create or replace function pg_temp.hp(p_setor int, p_mod text, p_comp date) returns public.historico_premiacoes language sql security definer as $$
  select * from public.historico_premiacoes where setor_id = p_setor and modalidade = p_mod and competencia = p_comp $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

-- Notas
select pg_temp.aud(pg_temp.s('op1'), '2025-01-01', 10), pg_temp.aud(pg_temp.s('op2'), '2025-01-01', 9), pg_temp.aud(pg_temp.s('op3'), '2025-01-01', 7.5),
       pg_temp.aud(pg_temp.s('adm1'), '2025-01-01', 9),
       pg_temp.aud(pg_temp.s('op1'), '2025-02-01', 9.5), pg_temp.aud(pg_temp.s('op2'), '2025-02-01', 9.5), pg_temp.aud(pg_temp.s('op3'), '2025-02-01', 8),
       pg_temp.aud(pg_temp.s('op1'), '2025-03-01', 10), pg_temp.aud(pg_temp.s('op2'), '2025-03-01', 8.2);
-- Q1 administrativas: adm1 nota 10 em mar + autoauditorias jan, fev, mar; adm2 nota 10 sem auto em fev
select pg_temp.aud(pg_temp.s('adm1'), '2025-03-01', 10),
       pg_temp.aud(pg_temp.s('adm1'), '2025-01-01', 9.1, 'Auto Auditoria'), pg_temp.aud(pg_temp.s('adm1'), '2025-02-01', 9.3, 'Auto Auditoria'),
       pg_temp.aud(pg_temp.s('adm1'), '2025-03-01', 9.8, 'Auto Auditoria'),
       pg_temp.aud(pg_temp.s('adm2'), '2025-03-01', 10),
       pg_temp.aud(pg_temp.s('adm2'), '2025-01-01', 9, 'Auto Auditoria'), pg_temp.aud(pg_temp.s('adm2'), '2025-03-01', 9, 'Auto Auditoria'),
       pg_temp.aud(pg_temp.s('comum1'), '2025-03-01', 8.5), pg_temp.aud(pg_temp.s('comum2'), '2025-03-01', 9),
       pg_temp.aud(pg_temp.s('adm3'), '2025-02-01', 10);
-- Q2: area comum abaixo de 8 em junho; adm1 com nota 10 e todas as autos; suporte (adm3) com 9,2 em maio
select pg_temp.aud(pg_temp.s('adm1'), '2025-06-01', 10),
       pg_temp.aud(pg_temp.s('adm1'), '2025-04-01', 9, 'Auto Auditoria'), pg_temp.aud(pg_temp.s('adm1'), '2025-05-01', 9, 'Auto Auditoria'),
       pg_temp.aud(pg_temp.s('adm1'), '2025-06-01', 9, 'Auto Auditoria'),
       pg_temp.aud(pg_temp.s('comum1'), '2025-06-01', 7.5), pg_temp.aud(pg_temp.s('adm3'), '2025-05-01', 9.2),
       pg_temp.aud(pg_temp.s('op1'), '2025-04-01', 10);
insert into competencias (unidade_id, competencia, status) values (1, '2025-01-01', 'fechada'), (1, '2025-02-01', 'fechada'), (1, '2025-03-01', 'fechada')
  on conflict (unidade_id, competencia) do update set status = 'fechada';

-- ---------------------------------------------------------------------
\echo '1. Permissoes e configuracao'
-- ---------------------------------------------------------------------
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000a2');     -- auditor
do $$ begin
  begin perform public.apurar_premiacoes(1::smallint, 2025); raise exception 'FALHA: auditor apurou';
  exception when insufficient_privilege then null; end;
  begin insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
        values (1, pg_temp.s('op1'), 'trofeu_rotativo', '2025-01-01'); raise exception 'FALHA: auditor configurou';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000a4');     -- admin local da Fabril
do $$ begin
  begin insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
        values (1, pg_temp.s('op1'), 'trofeu_rotativo', '2025-01-01'); raise exception 'FALHA: admin local configurou outra unidade';
  exception when insufficient_privilege then null; end;
  begin perform public.apurar_premiacoes(1::smallint, 2025); raise exception 'FALHA: admin local apurou outra unidade';
  exception when insufficient_privilege then null; end;
end $$;

select pg_temp.como('00000000-0000-0000-0000-0000000000a1');     -- admin geral
insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
select 1, pg_temp.s(k), 'trofeu_rotativo', '2025-01-01' from unnest(array['op1', 'op2', 'op3', 'adm1']) k;
insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
select 1, pg_temp.s(k), 'operacional_mensal', '2025-01-01' from unnest(array['op1', 'op2', 'op3']) k;
insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
select 1, pg_temp.s(k), 'administrativa_trimestral', '2025-02-01' from unnest(array['adm1', 'adm2']) k;    -- fev vira jan (inicio do trimestre)
insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio) values (1, pg_temp.s('adm3'), 'suporte_trimestral', '2025-01-01');
do $$ begin
  -- setor de outra unidade
  begin insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio) values (1, pg_temp.s('fab'), 'trofeu_rotativo', '2025-01-01');
        raise exception 'FALHA: setor de outra unidade'; exception when foreign_key_violation then null; end;
  -- mesma modalidade duas vezes
  begin insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio) values (1, pg_temp.s('op1'), 'trofeu_rotativo', '2025-05-01');
        raise exception 'FALHA: participacao duplicada'; exception when unique_violation then null; end;
  if (select valor from public.configuracao_premiacoes where setor_id = pg_temp.s('op1') and modalidade = 'operacional_mensal') <> 50 then raise exception 'FALHA: valor padrao 50'; end if;
  if (select valor from public.configuracao_premiacoes where setor_id = pg_temp.s('adm1') and modalidade = 'administrativa_trimestral') <> 100 then raise exception 'FALHA: valor padrao 100'; end if;
  if (select vigencia_inicio from public.configuracao_premiacoes where setor_id = pg_temp.s('adm1') and modalidade = 'administrativa_trimestral') <> '2025-01-01' then raise exception 'FALHA: inicio do trimestre'; end if;
  if (select valor from public.configuracao_premiacoes where setor_id = pg_temp.s('op1') and modalidade = 'trofeu_rotativo') is not null then raise exception 'FALHA: trofeu sem valor'; end if;
  if (select nota_exigida from public.configuracao_premiacoes where modalidade = 'suporte_trimestral') is not null then raise exception 'FALHA: suporte sem criterio presumido'; end if;
  perform public.apurar_premiacoes(1::smallint, 2025);
end $$;
\echo '   OK'

-- ---------------------------------------------------------------------
\echo '2. Trofeu rotativo: elegibilidade, maior nota, empate e sorteio'
-- ---------------------------------------------------------------------
do $$ begin
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-01-01') <> 'elegivel' then raise exception 'FALHA jan: op1 maior nota'; end if;
  if pg_temp.st(pg_temp.s('op2'), 'trofeu_rotativo', '2025-01-01') <> 'nao_elegivel' then raise exception 'FALHA jan: op2'; end if;
  if pg_temp.st(pg_temp.s('op3'), 'trofeu_rotativo', '2025-01-01') <> 'nao_elegivel'
     or (pg_temp.hp(pg_temp.s('op3'), 'trofeu_rotativo', '2025-01-01')).criterios_nao_atendidos[1] <> 'Nota abaixo de 8' then raise exception 'FALHA jan: op3 abaixo de 8'; end if;
  if pg_temp.st(pg_temp.s('adm1'), 'trofeu_rotativo', '2025-01-01') <> 'nao_elegivel' then raise exception 'FALHA jan: adm1'; end if;
  -- fevereiro: empate 9,5 entre op1 e op2; op3 com 8 concorre mas nao vence
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-02-01') <> 'aguardando_avaliacao'
     or pg_temp.st(pg_temp.s('op2'), 'trofeu_rotativo', '2025-02-01') <> 'aguardando_avaliacao' then raise exception 'FALHA fev: empate'; end if;
  if pg_temp.st(pg_temp.s('op3'), 'trofeu_rotativo', '2025-02-01') <> 'nao_elegivel' then raise exception 'FALHA fev: op3'; end if;
  -- sorteio manual: escolher area fora do empate e recusado
  begin perform public.registrar_sorteio_trofeu(1::smallint, '2025-02-01', 'manual', pg_temp.s('op3'));
        raise exception 'FALHA: sorteio com area fora do empate'; exception when invalid_parameter_value then null; end;
  if public.registrar_sorteio_trofeu(1::smallint, '2025-02-01', 'manual', pg_temp.s('op2'), 'Sorteio na reunião') <> pg_temp.s('op2') then raise exception 'FALHA: vencedor'; end if;
  if pg_temp.st(pg_temp.s('op2'), 'trofeu_rotativo', '2025-02-01') <> 'elegivel'
     or pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-02-01') <> 'nao_elegivel' then raise exception 'FALHA: resultado do sorteio (mes fechado)'; end if;
  if not exists (select 1 from public.vw_sorteios_premiacao where competencia = '2025-02-01' and qtd_participantes = 2 and realizado_por = 'Admin Geral'
                 and vencedor_setor_id = pg_temp.s('op2') and metodo = 'manual') then raise exception 'FALHA: registro do sorteio'; end if;
  begin perform public.registrar_sorteio_trofeu(1::smallint, '2025-02-01', 'eletronico');
        raise exception 'FALHA: segundo sorteio'; exception when invalid_parameter_value then null; end;
  -- marco: op1 e adm1 empatados com 10 -> sorteio eletronico entre os dois
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-03-01') <> 'aguardando_avaliacao'
     or pg_temp.st(pg_temp.s('adm1'), 'trofeu_rotativo', '2025-03-01') <> 'aguardando_avaliacao' then raise exception 'FALHA mar: empate'; end if;
  if not (public.registrar_sorteio_trofeu(1::smallint, '2025-03-01', 'eletronico') in (pg_temp.s('op1'), pg_temp.s('adm1'))) then raise exception 'FALHA: sorteio eletronico'; end if;
  if (select count(*) from public.historico_premiacoes where modalidade = 'trofeu_rotativo' and competencia = '2025-03-01' and status = 'elegivel') <> 1 then raise exception 'FALHA mar: um vencedor'; end if;
  if pg_temp.st(pg_temp.s('op3'), 'trofeu_rotativo', '2025-03-01') <> 'nao_elegivel'
     or (pg_temp.hp(pg_temp.s('op3'), 'trofeu_rotativo', '2025-03-01')).criterios_nao_atendidos[1] <> 'Sem Auditoria do Mês no período' then raise exception 'FALHA mar: sem auditoria'; end if;
  if (select count(*) from public.historico_premiacoes where modalidade = 'trofeu_rotativo' and competencia = '2025-01-01' and status = 'elegivel') <> 1 then raise exception 'FALHA: um vencedor por mes'; end if;
end $$;
\echo '   OK'

-- ---------------------------------------------------------------------
\echo '3. Mensal operacional R$ 50 (nota 10)'
-- ---------------------------------------------------------------------
do $$ begin
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-01-01') <> 'elegivel' or (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-01-01')).valor <> 50 then raise exception 'FALHA: op1 jan 50'; end if;
  if pg_temp.st(pg_temp.s('op2'), 'operacional_mensal', '2025-01-01') <> 'nao_elegivel' then raise exception 'FALHA: op2 jan 9'; end if;
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-02-01') <> 'nao_elegivel' then raise exception 'FALHA: op1 fev 9,5'; end if;
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-03-01') <> 'elegivel' then raise exception 'FALHA: op1 mar'; end if;
  -- abril aberto: op1 10 elegivel (provisorio), op2 sem auditoria = aguardando
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-04-01') <> 'elegivel' then raise exception 'FALHA: op1 abr'; end if;
  if pg_temp.st(pg_temp.s('op2'), 'operacional_mensal', '2025-04-01') <> 'aguardando_avaliacao' then raise exception 'FALHA: op2 abr aguardando'; end if;
  if (select count(*) from public.historico_premiacoes where modalidade = 'operacional_mensal' and competencia = '2025-01-01') <> 3 then raise exception 'FALHA: participantes'; end if;
end $$;
\echo '   OK'

-- ---------------------------------------------------------------------
\echo '4. Trimestral administrativa R$ 100 (nota 10 + areas comuns + autoauditorias)'
-- ---------------------------------------------------------------------
do $$ declare r public.historico_premiacoes; begin
  r := pg_temp.hp(pg_temp.s('adm1'), 'administrativa_trimestral', '2025-01-01');
  if r.status <> 'elegivel' or r.valor <> 100 or r.periodo_fim <> '2025-03-01' or cardinality(r.criterios_atendidos) <> 5 then raise exception 'FALHA: adm1 Q1 %', r; end if;
  r := pg_temp.hp(pg_temp.s('adm2'), 'administrativa_trimestral', '2025-01-01');
  if r.status <> 'nao_elegivel' or not ('Sem Auto Auditoria em 02/2025' = any (r.criterios_nao_atendidos)) then raise exception 'FALHA: adm2 Q1 sem auto fev %', r; end if;
  r := pg_temp.hp(pg_temp.s('adm1'), 'administrativa_trimestral', '2025-04-01');
  if r.status <> 'nao_elegivel' or not ('Área comum abaixo de 8 no último mês do trimestre' = any (r.criterios_nao_atendidos)) then raise exception 'FALHA: adm1 Q2 area comum %', r; end if;
  -- desligar a exigencia de autoauditorias numa participacao vale so para periodos abertos
  update public.configuracao_premiacoes set exige_autoauditorias = false where setor_id = pg_temp.s('adm2') and modalidade = 'administrativa_trimestral';
  perform public.apurar_premiacoes(1::smallint, 2025);
  if pg_temp.st(pg_temp.s('adm2'), 'administrativa_trimestral', '2025-01-01') <> 'nao_elegivel' then raise exception 'FALHA: Q1 fechado mudou'; end if;
end $$;
\echo '   OK'

-- ---------------------------------------------------------------------
\echo '5. Suporte trimestral parametrizavel e periodos fechados congelados'
-- ---------------------------------------------------------------------
do $$ begin
  if pg_temp.st(pg_temp.s('adm3'), 'suporte_trimestral', '2025-01-01') <> 'aguardando_avaliacao' then raise exception 'FALHA: suporte sem criterio'; end if;
  update public.configuracao_premiacoes set nota_exigida = 9, valor = 80 where setor_id = pg_temp.s('adm3') and modalidade = 'suporte_trimestral';
  perform public.apurar_premiacoes(1::smallint, 2025);
  if pg_temp.st(pg_temp.s('adm3'), 'suporte_trimestral', '2025-01-01') <> 'aguardando_avaliacao' then raise exception 'FALHA: Q1 fechado recalculado'; end if;
  if pg_temp.st(pg_temp.s('adm3'), 'suporte_trimestral', '2025-04-01') <> 'elegivel'
     or (pg_temp.hp(pg_temp.s('adm3'), 'suporte_trimestral', '2025-04-01')).valor <> 80 then raise exception 'FALHA: suporte Q2'; end if;
end $$;
\echo '   OK'

-- ---------------------------------------------------------------------
\echo '6. Validacao, pagamento e preservacao do historico'
-- ---------------------------------------------------------------------
do $$ declare v_id bigint; begin
  v_id := (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-01-01')).id;
  perform public.atualizar_premiacao(v_id, 'aprovar');
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-01-01') <> 'pagamento_pendente' then raise exception 'FALHA: aprovar'; end if;
  begin perform public.atualizar_premiacao(v_id, 'aprovar'); raise exception 'FALHA: aprovar 2x'; exception when invalid_parameter_value then null; end;
  perform public.atualizar_premiacao(v_id, 'pagar', '2025-04-10', 'Carga Alelo');
  if (pg_temp.hp(pg_temp.s('op1'), 'operacional_mensal', '2025-01-01')).pago_em <> '2025-04-10' then raise exception 'FALHA: pagar'; end if;
  perform public.atualizar_premiacao((pg_temp.hp(pg_temp.s('op1'), 'trofeu_rotativo', '2025-01-01')).id, 'aprovar');
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-01-01') <> 'aprovada' then raise exception 'FALHA: trofeu aprovado'; end if;
  -- periodo aberto nao pode ser aprovado
  begin perform public.atualizar_premiacao((pg_temp.hp(pg_temp.s('adm3'), 'suporte_trimestral', '2025-04-01')).id, 'aprovar');
        raise exception 'FALHA: aprovou periodo aberto'; exception when invalid_parameter_value then null; end;
  -- retirar op1 do operacional a partir de abril: mantem jan-mar, some abril (aberto)
  update public.configuracao_premiacoes set vigencia_fim = '2025-03-01' where setor_id = pg_temp.s('op1') and modalidade = 'operacional_mensal';
  perform public.apurar_premiacoes(1::smallint, 2025);
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-04-01') is not null then raise exception 'FALHA: abril deveria sair'; end if;
  if pg_temp.st(pg_temp.s('op1'), 'operacional_mensal', '2025-01-01') <> 'pago' then raise exception 'FALHA: historico pago preservado'; end if;
  -- desativar a participacao nao apaga o que ja foi validado
  update public.configuracao_premiacoes set ativo = false where setor_id = pg_temp.s('op1') and modalidade = 'trofeu_rotativo';
  perform public.apurar_premiacoes(1::smallint, 2025);
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-01-01') <> 'aprovada' then raise exception 'FALHA: trofeu aprovado preservado'; end if;
  -- reabrir (admin geral) recalcula so aquela premiacao
  perform public.atualizar_premiacao((pg_temp.hp(pg_temp.s('op1'), 'trofeu_rotativo', '2025-01-01')).id, 'reabrir', null, 'Conferência da nota');
  if pg_temp.st(pg_temp.s('op1'), 'trofeu_rotativo', '2025-01-01') <> 'elegivel' then raise exception 'FALHA: reabrir'; end if;
  if (select count(*) from public.registro_acoes where tabela in ('historico_premiacoes', 'configuracao_premiacoes', 'sorteios_premiacao')) < 5 then raise exception 'FALHA: registro de acoes'; end if;
end $$;
\echo '   OK'

-- ---------------------------------------------------------------------
\echo '7. Unidades independentes e leitura restrita'
-- ---------------------------------------------------------------------
select pg_temp.como('00000000-0000-0000-0000-0000000000a4');     -- admin local da Fabril
do $$ begin
  insert into public.configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio) values (2, pg_temp.s('fab'), 'operacional_mensal', '2025-01-01');
  perform public.apurar_premiacoes(2::smallint, 2025);
  if (select count(*) from public.vw_premiacoes where unidade_id = 1) <> 0 then raise exception 'FALHA: admin local ve outra unidade'; end if;
  if (select count(*) from public.vw_premiacoes where unidade_id = 2) = 0 then raise exception 'FALHA: Fabril sem apuracao'; end if;
end $$;
select pg_temp.como('00000000-0000-0000-0000-0000000000a3');     -- leitor da Fabril
do $$ begin
  if (select count(*) from public.vw_premiacoes where unidade_id = 1) <> 0 then raise exception 'FALHA: leitor ve outra unidade'; end if;
  if (select count(*) from public.vw_configuracao_premiacoes where unidade_id = 2) <> 1 then raise exception 'FALHA: leitor ve config da sua unidade'; end if;
  begin perform public.atualizar_premiacao((select id from public.vw_premiacoes limit 1), 'aprovar');
        raise exception 'FALHA: leitor validou'; exception when insufficient_privilege then null; end;
  if public.versao_banco() <> '1.10.0' then raise exception 'FALHA: versao do banco'; end if;
end $$;
reset role;
set role anon;
do $$ begin
  begin perform 1 from public.historico_premiacoes; raise exception 'FALHA: anon'; exception when insufficient_privilege then null; end;
  begin perform 1 from public.vw_premiacoes; raise exception 'FALHA: anon view'; exception when insufficient_privilege then null; end;
  begin perform public.apurar_premiacoes(1::smallint, 2025); raise exception 'FALHA: anon rpc'; exception when insufficient_privilege then null; end;
end $$;
reset role;
\echo '   OK'
\echo 'TESTES DE PREMIACOES PASSARAM'
