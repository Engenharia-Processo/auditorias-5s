-- =====================================================================
-- Teste funcional no banco RESTAURADO (nunca em producao):
-- um auditor ativo registra uma auditoria completa pela funcao oficial;
-- confere nota, gravacao, respostas e recalculo. Tudo dentro de uma
-- transacao desfeita no final.
-- Saida: uma linha "FUNCIONAL_OK|..." ou erro.
-- =====================================================================
begin;
create temp table _alvo on commit drop as
select u.id as usuario_id, s.id as setor_id, s.unidade_id, s.checklist
from public.usuarios u
join public.auditores a on a.usuario_id = u.id and a.ativo
join public.auditores_unidades au on au.auditor_id = a.id
join public.setores s on s.unidade_id = au.unidade_id and s.ativo
where u.ativo and u.perfil in ('admin', 'admin_local', 'gestor', 'auditor')
  and exists (select 1 from public.perguntas p where p.checklist = s.checklist and p.ativo)
  and not exists (select 1 from public.competencias c where c.unidade_id = s.unidade_id
                  and c.competencia = date_trunc('month', now() at time zone 'America/Sao_Paulo')::date and c.status = 'fechada')
order by u.perfil = 'admin' desc, s.id limit 1;

do $$ begin
  if not exists (select 1 from _alvo) then raise exception 'teste funcional: nenhum auditor ativo com setor e checklist no banco restaurado'; end if;
end $$;

select set_config('request.jwt.claims', json_build_object('sub', usuario_id, 'role', 'authenticated')::text, true) from _alvo;
create temp table _resultado on commit drop as
select to_jsonb(x) as r from _alvo a, lateral public.registrar_auditoria(jsonb_build_object(
  'id', gen_random_uuid(), 'unidade_id', a.unidade_id, 'setor_id', a.setor_id, 'tipo_auditoria', 'Auto Auditoria',
  'responsavel', 'Teste de restauracao', 'observacoes', 'gerado e desfeito pelo teste de restauracao',
  'respostas', (select jsonb_agg(jsonb_build_object('pergunta_id', p.id, 'resultado', case when p.ordem = 1 then 'NC' else 'C' end,
                                                     'observacao', case when p.ordem = 1 then 'teste' end, 'imagens', '[]'::jsonb))
                from public.perguntas p where p.checklist = a.checklist and p.ativo))) x;

do $$
declare v jsonb := (select r from _resultado); v_qtd int;
begin
  if v is null then raise exception 'teste funcional: registrar_auditoria nao retornou resultado'; end if;
  select count(*) into v_qtd from public.perguntas p join _alvo a on p.checklist = a.checklist where p.ativo;
  if (v ->> 'nota')::numeric <> round((v_qtd - 1)::numeric / v_qtd * 10, 3) then
    raise exception 'teste funcional: nota % diferente do esperado', v ->> 'nota';
  end if;
  if not exists (select 1 from public.auditorias where id = (v ->> 'auditoria_id')::uuid) then
    raise exception 'teste funcional: auditoria nao gravada';
  end if;
  if (select count(*) from public.respostas where auditoria_id = (v ->> 'auditoria_id')::uuid) <> v_qtd then
    raise exception 'teste funcional: respostas incompletas';
  end if;
end $$;
select 'FUNCIONAL_OK|nota ' || (r ->> 'nota') || '|' || (select count(*) from public.respostas where auditoria_id = (r ->> 'auditoria_id')::uuid) || ' respostas' from _resultado;
rollback;
