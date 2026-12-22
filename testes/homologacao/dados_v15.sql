-- Dados de homologacao da v1.5: vincula as Auditorias do Mes ao cronograma (como em
-- producao, onde a auditoria oficial nasce do agendamento), deixando uma de fora para
-- conferir que auditoria sem agendamento nao entra no ranking.
set session_replication_role = replica;
insert into public.cronograma (unidade_id, competencia, setor_id, classificacao, data_programada, auditor_id, tipo_auditoria, status, data_realizacao, auditoria_id)
select a.unidade_id, a.competencia, a.setor_id, s.classificacao, a.data_auditoria, a.auditor_id, a.tipo_auditoria, 'realizada', a.data_auditoria, a.id
from public.auditorias a join public.setores s on s.id = a.setor_id
where a.tipo_auditoria = 'Auditoria do Mês' and a.cronograma_id is null and a.cancelada_em is null
  and a.id <> (select id from public.auditorias where tipo_auditoria = 'Auditoria do Mês' order by numero limit 1)
  and not exists (select 1 from public.cronograma c where c.setor_id = a.setor_id and c.competencia = a.competencia and c.tipo_auditoria = a.tipo_auditoria);
-- novembro (mes fechado): Auditoria do Mes nos 4 setores tecnicos da Matriz, para a consolidacao definitiva
insert into public.auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel, data_auditoria, competencia,
                               qtd_conforme, qtd_nao_conforme, qtd_na, nota, penalizacao, nota_final, origem, nota_registrada)
select gen_random_uuid(), 1, s.id, s.checklist, 'Auditoria do Mês', u.id, au.id, 'Resp ' || s.nome, date '2026-11-20', date '2026-11-01',
       c, 34 - c, 0, round(c::numeric / 34 * 10, 3), 0, round(c::numeric / 34 * 10, 3), 'app', round(c::numeric / 34 * 10, 3)
from (values ('CQ Depto. Técnico', 33), ('Depto. Técnico Interno', 30), ('Depto. Técnico Externo', 31), ('Retrabalho Depto. Técnico', 28)) v(nome, c)
join public.setores s on s.unidade_id = 1 and s.nome = v.nome
join public.auditores au on au.nome = 'Bruno Auditor' join public.usuarios u on u.id = au.usuario_id
where not exists (select 1 from public.auditorias x where x.setor_id = s.id and x.competencia = date '2026-11-01' and x.tipo_auditoria = 'Auditoria do Mês');
insert into public.cronograma (unidade_id, competencia, setor_id, classificacao, data_programada, auditor_id, tipo_auditoria, status, data_realizacao, auditoria_id)
select a.unidade_id, a.competencia, a.setor_id, s.classificacao, a.data_auditoria, a.auditor_id, a.tipo_auditoria, 'realizada', a.data_auditoria, a.id
from public.auditorias a join public.setores s on s.id = a.setor_id
where a.competencia = date '2026-11-01' and a.cronograma_id is null and a.tipo_auditoria = 'Auditoria do Mês'
  and s.nome in ('CQ Depto. Técnico', 'Depto. Técnico Interno', 'Depto. Técnico Externo', 'Retrabalho Depto. Técnico')
  and not exists (select 1 from public.cronograma c where c.setor_id = a.setor_id and c.competencia = a.competencia and c.tipo_auditoria = a.tipo_auditoria);
update public.auditorias a set cronograma_id = c.id from public.cronograma c where c.auditoria_id = a.id and a.cronograma_id is null;
set session_replication_role = origin;
select 'Dados da v1.5: ' || count(*) || ' auditorias oficiais vinculadas ao cronograma' from public.auditorias where cronograma_id is not null;
