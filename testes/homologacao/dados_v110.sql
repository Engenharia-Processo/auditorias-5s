-- Homologacao da v1.10: liberacao da impressao e exportacao no Painel Publico.
-- Autoauditorias das areas de suporte que faltavam:
--   * outubro/2026: todas as unidades  -> mes concluido (liberado)
--   * novembro/2026: Matriz e Unidade Fabril -> liberado nessas unidades; Centro de Montagem Sul continua bloqueado
-- Dezembro/2026 continua com avaliacoes pendentes e resultado nao liberado (bloqueado).
-- Cada autoauditoria tem as respostas do formulario do setor (1 NC com observacao, o resto C).
set session_replication_role = replica;
create temporary table t_novas as
select gen_random_uuid() as id, s.id as setor_id, s.unidade_id, s.checklist, c.competencia
from setores s
join (values (date '2026-10-01'), (date '2026-11-01')) c (competencia) on true
where s.ativo and s.classificacao = 'Áreas de Suporte'
  and not (c.competencia = date '2026-11-01' and s.unidade_id = 3)
  and not exists (select 1 from auditorias a where a.setor_id = s.id and a.competencia = c.competencia and a.cancelada_em is null);
insert into auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, origem, colaborador_nome, responsavel, data_auditoria, competencia,
                        qtd_conforme, qtd_nao_conforme, qtd_na, nota, nota_final, observacoes)
select n.id, n.unidade_id, n.setor_id, n.checklist, 'Auto Auditoria', 'painel_publico', 'Colaborador Homologação', 'Colaborador Homologação',
       n.competencia + 20, n.competencia, 0, 0, 0, null, null, 'Observação geral da autoauditoria (homologação)'
from t_novas n;
insert into respostas (auditoria_id, pergunta_id, resultado, observacao)
select n.id, p.id, case when p.rn = 1 then 'NC' else 'C' end, case when p.rn = 1 then 'Observação do item (homologação)' end
from t_novas n
join lateral (select p.id, row_number() over (order by p.ordem) rn from perguntas p where p.checklist = n.checklist and p.ativo) p on true;
update auditorias a set qtd_conforme = r.c, qtd_nao_conforme = r.nc, qtd_na = r.na,
       nota = round(r.c::numeric / nullif(r.c + r.nc, 0) * 10, 3), nota_final = round(r.c::numeric / nullif(r.c + r.nc, 0) * 10, 3)
from (select auditoria_id, count(*) filter (where resultado = 'C') c, count(*) filter (where resultado = 'NC') nc, count(*) filter (where resultado = 'NA') na
      from respostas where auditoria_id in (select id from t_novas) group by auditoria_id) r
where a.id = r.auditoria_id;
set session_replication_role = origin;
select format('Dados da v1.10: %s autoauditorias de áreas de suporte (out/2026 e nov/2026)', count(*)) from t_novas;
