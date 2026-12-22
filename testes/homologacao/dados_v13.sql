-- DADOS DE TESTE da homologacao v1.3.0 (somente ambiente local/homologacao; nunca em producao).
-- Auditorias do Mes de jan a dez/2026 numa amostra de setores, Auto Auditorias das areas
-- administrativas, meses de jan a nov fechados e publicados, participantes das premiacoes,
-- agenda de dezembro para auditores de teste e areas padrinho.
-- Logins de teste (senha inicial Homologa2026, como o administrador da homologacao):
--   ana.auditora (Matriz e Unidade Fabril) · bruno.auditor (Matriz) · carla.auditora (Matriz, sem agenda)
\set ON_ERROR_STOP 1
insert into auth.users (id, email, encrypted_password, created_at) values
 ('22222222-0000-0000-0000-000000000001', 'ana.auditora@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('22222222-0000-0000-0000-000000000002', 'bruno.auditor@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('22222222-0000-0000-0000-000000000003', 'carla.auditora@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now());
insert into usuarios (id, nome, login, perfil) values
 ('22222222-0000-0000-0000-000000000001', 'Ana Auditora', 'ana.auditora', 'auditor'),
 ('22222222-0000-0000-0000-000000000002', 'Bruno Auditor', 'bruno.auditor', 'auditor'),
 ('22222222-0000-0000-0000-000000000003', 'Carla Auditora', 'carla.auditora', 'auditor');
insert into usuarios_unidades select '22222222-0000-0000-0000-000000000001'::uuid, id from unidades where nome in ('Matriz', 'Unidade Fabril');
insert into usuarios_unidades select u, (select id from unidades where nome = 'Matriz') from unnest(array['22222222-0000-0000-0000-000000000002', '22222222-0000-0000-0000-000000000003']::uuid[]) u;
insert into auditores (nome, usuario_id) select nome, id from usuarios where login in ('ana.auditora', 'bruno.auditor', 'carla.auditora');
-- v1.4: permissoes individuais (as mesmas funcoes que o perfil Auditor tinha)
insert into usuarios_permissoes (usuario_id, permissao, nivel)
select u.id, split_part(p, ':', 1), split_part(p, ':', 2) from usuarios u cross join unnest(array['gestao:visualizar', 'relatorios:visualizar', 'auditorias:cadastrar']) p
where u.login in ('ana.auditora', 'bruno.auditor', 'carla.auditora');
-- unidade e setor de trabalho (cadastro do auditor)
update usuarios u set unidade_trabalho_id = (select id from unidades where nome = 'Matriz'),
  setor_trabalho_id = (select id from setores where unidade_id = (select id from unidades where nome = 'Matriz') and nome = 'Expedição')
where u.login in ('ana.auditora', 'bruno.auditor', 'carla.auditora');
insert into auditores_unidades select a.id, uu.unidade_id from auditores a join usuarios_unidades uu on uu.usuario_id = a.usuario_id
  where a.usuario_id::text like '22222222%';

-- Regra de penalizacao valendo desde janeiro (a carga inicial cria a regra a partir do mes atual)
update parametros_penalizacao set vigencia_inicio = date '2026-01-01';

-- Amostra: 9 setores por unidade (3 operacionais, 3 comuns, 3 administrativos/suporte)
create temporary table amostra as
select s.*, row_number() over (partition by s.unidade_id, grupo order by s.id) as n from (
  select s.*, case when s.classificacao = 'Áreas Operacionais' then 'op' when s.classificacao = 'Áreas Comuns' then 'comum' else 'adm' end as grupo
  from setores s where s.ativo) s;
delete from amostra where n > 3;

-- Auditores que fazem as auditorias (rodizio)
create temporary table aud_ids as select id, row_number() over (order by id) as k from auditores where usuario_id is not null;

-- Auditorias do Mes jan-dez (dezembro so parte), notas pseudoaleatorias entre 7 e 10
insert into auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel, data_auditoria, competencia,
                        qtd_conforme, qtd_nao_conforme, qtd_na, nota, nota_final)
select gen_random_uuid(), a.unidade_id, a.id, a.checklist, 'Auditoria do Mês', au.usuario_id, au.id, 'Responsável do setor',
       m + 9, m, c, nc, 1, round(c::numeric / (c + nc) * 10, 3), round(c::numeric / (c + nc) * 10, 3)
from amostra a
cross join generate_series(date '2026-01-01', date '2026-12-01', interval '1 month') g(mm)
cross join lateral (select g.mm::date as m) mx
cross join lateral (select (abs(hashtext(a.id || '-' || mx.m)) % 4) as nc0) r
cross join lateral (select 30 - r.nc0 * case when a.grupo = 'comum' and extract(month from mx.m) in (3, 8) and a.n = 1 then 3 else 1 end as c,
                           r.nc0 * case when a.grupo = 'comum' and extract(month from mx.m) in (3, 8) and a.n = 1 then 3 else 1 end as nc) q
cross join lateral (select * from aud_ids where k = 1 + abs(hashtext(a.id::text || mx.m)) % (select count(*) from aud_ids)) x
join auditores au on au.id = x.id
where mx.m < date '2026-12-01' or a.n = 1;
-- Notas 10 frequentes nas operacionais (premio mensal) e empate em junho para o trofeu
update auditorias set qtd_nao_conforme = 0, qtd_conforme = 30, nota = 10, nota_final = 10
 where tipo_auditoria = 'Auditoria do Mês' and setor_id in (select id from amostra where grupo = 'op' and n in (1, 2))
   and extract(month from competencia) in (2, 4, 6, 9, 10);
update auditorias set qtd_nao_conforme = 0, qtd_conforme = 30, nota = 10, nota_final = 10
 where tipo_auditoria = 'Auditoria do Mês' and setor_id in (select id from amostra where grupo = 'adm' and n in (1, 2))
   and extract(month from competencia) in (3, 6, 9, 11);
-- Auto Auditorias mensais das administrativas (o setor adm n=2 falha em maio)
insert into auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel, data_auditoria, competencia,
                        qtd_conforme, qtd_nao_conforme, qtd_na, nota, nota_final)
select gen_random_uuid(), a.unidade_id, a.id, a.checklist, 'Auto Auditoria', au.usuario_id, au.id, 'Responsável do setor', g::date + 3, g::date, 28, 2, 0, 9.333, 9.333
from amostra a cross join generate_series(date '2026-01-01', date '2026-11-01', interval '1 month') g
join auditores au on au.id = (select id from aud_ids where k = 1)
where a.grupo = 'adm' and a.n in (1, 2) and not (a.n = 2 and extract(month from g) = 5);

-- Penalizacao coletiva calculada pela regra do banco e meses jan-nov fechados e publicados
do $$ declare r record; begin
  for r in select distinct unidade_id, competencia from auditorias loop
    perform public.garantir_competencia(r.unidade_id, r.competencia);
    perform public.recalcular_penalizacao_unidade(r.unidade_id, r.competencia);
  end loop;
end $$;
update competencias set status = 'fechada', fechada_em = competencia + interval '1 month 2 days', resultados_publicados = true, publicada_em = competencia + interval '1 month 2 days'
 where competencia < date '2026-12-01';

-- Participantes das premiacoes (escolha do administrador)
insert into configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
select unidade_id, id, 'trofeu_rotativo', date '2026-01-01' from amostra where grupo in ('op', 'comum');
insert into configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
select unidade_id, id, 'operacional_mensal', date '2026-01-01' from amostra where grupo = 'op';
insert into configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
select unidade_id, id, 'administrativa_trimestral', date '2026-01-01' from amostra where grupo = 'adm' and n in (1, 2);
insert into configuracao_premiacoes (unidade_id, setor_id, modalidade, vigencia_inicio)
select unidade_id, id, 'suporte_trimestral', date '2026-01-01' from amostra where grupo = 'adm' and n = 3;

-- Agenda de dezembro: Ana (Matriz e Fabril) e Bruno (Matriz); Carla sem agenda
select set_config('app.sistema', 'sim', false);
insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id, tipo_auditoria)
select s.unidade_id, date '2026-12-01', s.id, date '2026-12-01' + 14 + (row_number() over ())::int, (select id from auditores where nome = 'Ana Auditora'), 'Auditoria do Mês'
from (select * from setores where ativo and unidade_id in (select id from unidades where nome in ('Matriz', 'Unidade Fabril'))
        and id not in (select setor_id from auditorias where competencia = date '2026-12-01') order by unidade_id, id desc limit 4) s;
insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id, tipo_auditoria)
select s.unidade_id, date '2026-12-01', s.id, date '2026-12-22', (select id from auditores where nome = 'Bruno Auditor'), 'Auditoria do Mês'
from (select * from setores where ativo and unidade_id = (select id from unidades where nome = 'Matriz')
        and id not in (select setor_id from cronograma) and id not in (select setor_id from auditorias where competencia = date '2026-12-01') order by id desc limit 2) s;
update cronograma set data_programada = date '2026-12-10' where id = (select min(id) from cronograma where auditor_id = (select id from auditores where nome = 'Ana Auditora'));
select set_config('app.sistema', '', false);

-- Areas padrinho
insert into areas_padrinho (unidade_id, nome, setor_id, descricao, responsavel)
select a.unidade_id, 'Padrinho ' || a.nome, a.id, 'Área de referência para apoiar a organização e os padrões 5S do setor.', null
from amostra a where a.grupo = 'op' and a.n <= 2;
insert into areas_padrinho (unidade_id, nome, descricao, ativo)
select id, 'Padrinho Áreas Comuns', 'Acompanha banheiros, copas e salas de reunião da unidade.', true from unidades;
update areas_padrinho set ativo = false where id = (select max(id) from areas_padrinho);

-- Area comum abaixo de 8 em marco e agosto (penalizacao coletiva e condicao das administrativas)
update competencias set status = 'aberta' where competencia in (date '2026-03-01', date '2026-08-01');
update auditorias set qtd_conforme = 21, qtd_nao_conforme = 9, nota = 7, nota_final = 7
 where tipo_auditoria = 'Auditoria do Mês' and extract(month from competencia) in (3, 8)
   and setor_id in (select id from amostra where grupo = 'comum' and n = 1);
do $$ declare r record; begin
  for r in select distinct unidade_id, competencia from auditorias where competencia in (date '2026-03-01', date '2026-08-01') loop
    perform public.recalcular_penalizacao_unidade(r.unidade_id, r.competencia);
  end loop;
end $$;
update competencias set status = 'fechada' where competencia in (date '2026-03-01', date '2026-08-01');
