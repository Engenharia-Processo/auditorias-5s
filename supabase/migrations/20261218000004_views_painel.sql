-- =====================================================================
-- 04. Views do painel de resultados
--
-- Estas views mostram SO dados nao sensiveis (sem fotos, comentarios,
-- observacoes ou e-mails) e filtram as unidades com pode_consultar().
-- Por isso rodam com os direitos do dono (security_invoker = false):
-- e assim que o usuario "consulta" enxerga as notas de todas as unidades
-- sem ter acesso as tabelas. O filtro de permissao esta no WHERE de cada uma.
-- =====================================================================

create or replace view public.vw_auditorias
with (security_invoker = false, security_barrier = true)
as
select a.id,
       a.numero,
       a.unidade_id,
       u.nome                                   as unidade,
       a.setor_id,
       s.nome                                   as setor,
       a.checklist,
       (select p.checklist_nome from public.perguntas p
         where p.checklist = a.checklist order by p.ativo desc, p.id limit 1) as checklist_nome,
       a.tipo_auditoria,
       a.auditor_nome,
       a.responsavel,
       a.data_auditoria,
       date_trunc('month', a.data_auditoria)::date as mes,
       a.qtd_conforme,
       a.qtd_nao_conforme,
       a.qtd_na,
       a.nota,
       a.criado_em
from public.auditorias a
join public.unidades u on u.id = a.unidade_id
join public.setores  s on s.id = a.setor_id
where a.cancelada_em is null
  and public.pode_consultar(a.unidade_id);

comment on view public.vw_auditorias is
  'Auditorias validas, sem dados sensiveis. Filtrada por permissao do usuario.';

-- Conformidade por pergunta e mes (para "perguntas que mais falham")
create or replace view public.vw_conformidade_perguntas
with (security_invoker = false, security_barrier = true)
as
select a.unidade_id,
       u.nome                                  as unidade,
       a.setor_id,
       s.nome                                  as setor,
       a.checklist,
       a.tipo_auditoria,
       date_trunc('month', a.data_auditoria)::date as mes,
       p.id                                    as pergunta_id,
       p.ordem,
       p.secao,
       p.texto                                 as pergunta,
       count(*) filter (where r.resultado = 'C')  as qtd_conforme,
       count(*) filter (where r.resultado = 'NC') as qtd_nao_conforme,
       count(*) filter (where r.resultado = 'NA') as qtd_na
from public.respostas r
join public.auditorias a on a.id = r.auditoria_id
join public.perguntas  p on p.id = r.pergunta_id
join public.unidades   u on u.id = a.unidade_id
join public.setores    s on s.id = a.setor_id
where a.cancelada_em is null
  and public.pode_consultar(a.unidade_id)
group by a.unidade_id, u.nome, a.setor_id, s.nome, a.checklist, a.tipo_auditoria,
         date_trunc('month', a.data_auditoria), p.id, p.ordem, p.secao, p.texto;

comment on view public.vw_conformidade_perguntas is
  'Contagem de respostas por pergunta, setor e mes. Filtrada por permissao.';

revoke all on public.vw_auditorias, public.vw_conformidade_perguntas from anon, public;
grant select on public.vw_auditorias, public.vw_conformidade_perguntas to authenticated;
