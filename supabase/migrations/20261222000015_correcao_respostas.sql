-- =====================================================================
-- 15. CORRECAO DE RESPOSTAS COM RECALCULO, PERMISSOES DE CONFERENCIA E
--     AUTOAUDITORIA IGUAL A AUDITORIA OFICIAL (v1.7.0)
--
--  * O ajuste manual da nota deixa de existir (decisao do Administrador
--    Mestre): a nota passa a vir sempre das respostas. O historico de
--    ajustes ja feitos continua guardado e consultavel.
--  * "Corrigir resposta": troca a alternativa de uma pergunta (so C, NC
--    ou N/A), com justificativa obrigatoria. O servidor recalcula a nota
--    pela mesma formula do registro, a penalizacao coletiva da unidade
--    (regra atual, sem duplicar) e, pela fila da v1.6, as premiacoes.
--    Vale em mes aberto ou fechado. Tudo vai para historico_respostas.
--  * Permissoes novas, so o Administrador Mestre concede:
--      respostas.editar               Alterar alternativas das respostas
--      historico_alteracoes.visualizar Consultar historico de alteracoes
--    "Visualizar auditorias para conferencia" = Auditorias: Consultar.
--  * Autoauditoria: instrucao das perguntas e regra do Nao conforme
--    iguais as da auditoria oficial (observacao OU foto).
-- So acrescenta ou ajusta: nenhuma tabela e apagada.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. PERMISSOES
-- ---------------------------------------------------------------------
-- Ajuste manual de nota sai de "Auditorias" (quem tinha Administrar fica com Excluir)
update public.usuarios_permissoes set nivel = 'excluir', alterada_em = now()
 where permissao = 'auditorias' and nivel = 'administrar';
update public.permissoes
   set niveis = array['consultar', 'cadastrar', 'excluir'],
       rotulos_niveis = (rotulos_niveis - 'administrar')
                        || '{"consultar": "visualizar as auditorias para conferência (respostas, observações e fotos)"}',
       descricao = 'Resultados das auditorias em detalhe para conferência (respostas, observações e fotos), realização e cancelamento.'
 where codigo = 'auditorias';

insert into public.permissoes (codigo, grupo, nome, descricao, niveis, rotulos_niveis, administrativa, exclusiva, nivel_maximo_agente, ordem) values
  ('respostas', 'Auditorias', 'Alterar alternativas das respostas',
   'Corrigir a alternativa de uma pergunta de uma auditoria já registrada (Conforme, Não conforme ou N/A), com justificativa; a nota e a penalização são recalculadas. Para abrir a auditoria é preciso também Auditorias: Consultar.',
   array['editar'], '{"editar": "corrigir respostas (a nota e as penalizações são recalculadas)"}', true, false, null, 21),
  ('historico_alteracoes', 'Auditorias', 'Consultar histórico de alterações',
   'Ver as correções feitas nas auditorias: o que mudou, justificativa, responsável e data.',
   array['visualizar'], '{"visualizar": "consultar o histórico de correções das auditorias"}', true, false, null, 22);

-- Ajuste manual de nota: ninguem mais executa pelo app (funcao e historico preservados)
revoke execute on function public.ajustar_nota_auditoria(uuid, numeric, text) from public, anon, authenticated;
comment on function public.ajustar_nota_auditoria(uuid, numeric, text) is
  'DESATIVADA na v1.7.0: a nota vem sempre das respostas (use corrigir_resposta_auditoria). Mantida so para o historico.';

-- ---------------------------------------------------------------------
-- 2. HISTORICO DE CORRECOES DE RESPOSTA (nunca alterado nem apagado)
-- ---------------------------------------------------------------------
create table public.historico_respostas (
  id                    bigint generated always as identity primary key,
  auditoria_id          uuid not null references public.auditorias (id),
  unidade_id            smallint not null references public.unidades (id),
  setor_id              integer not null references public.setores (id),
  competencia           date not null,
  pergunta_id           integer not null references public.perguntas (id),
  resultado_anterior    text not null check (resultado_anterior in ('C', 'NC', 'NA')),
  resultado_novo        text not null check (resultado_novo in ('C', 'NC', 'NA')),
  observacao_anterior   text,
  observacao_nova       text,
  nota_anterior         numeric(6,3),
  nota_nova             numeric(6,3),
  penalizacao_anterior  numeric(6,3),
  penalizacao_nova      numeric(6,3),
  nota_final_anterior   numeric(6,3),
  nota_final_nova       numeric(6,3),
  setores_afetados      jsonb not null default '[]',
  motivo                text not null check (char_length(btrim(motivo)) between 10 and 1000),
  mes_fechado           boolean not null,
  usuario_id            uuid not null references public.usuarios (id),
  criado_em             timestamptz not null default now()
);
create index historico_respostas_auditoria_idx on public.historico_respostas (auditoria_id, criado_em, id);
create index historico_respostas_unidade_idx on public.historico_respostas (unidade_id, competencia);
alter table public.historico_respostas enable row level security;
revoke all on public.historico_respostas from anon, authenticated;
comment on table public.historico_respostas is
  'Correcoes de resposta: alternativa, nota, penalizacao e nota final antes e depois, setores cuja penalizacao mudou, justificativa, responsavel e data.';

-- ---------------------------------------------------------------------
-- 3. CORRIGIR RESPOSTA
-- p_observacao: opcional; se informada, substitui a observacao do item.
-- Mesma regra do registro: Nao conforme precisa de observacao ou foto.
-- ---------------------------------------------------------------------
create or replace function public.corrigir_resposta_auditoria(p_auditoria uuid, p_pergunta integer, p_resultado text, p_motivo text,
                                                              p_observacao text default null)
returns table (nota numeric, penalizacao numeric, nota_final numeric, qtd_conforme int, qtd_nao_conforme int, qtd_na int)
language plpgsql security definer set search_path = ''
as $$
declare
  a public.auditorias; r public.respostas;
  v_novo text := upper(btrim(coalesce(p_resultado, '')));
  v_obs_nova text; v_fechado boolean; v_c int; v_nc int; v_na int; v_nota numeric(6,3);
  v_depois public.auditorias; v_afetados jsonb; v_hist bigint;
begin
  select * into a from public.auditorias x where x.id = p_auditoria for update;
  if a.id is null or a.cancelada_em is not null then raise exception 'Auditoria não encontrada ou cancelada.' using errcode = '22023'; end if;
  if not public.tem_permissao_unidade('respostas.editar', a.unidade_id) then
    raise exception 'Sem permissão para alterar respostas. Somente o Administrador Mestre ou quem recebeu "Alterar alternativas das respostas".' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_motivo, ''))) < 10 then
    raise exception 'O motivo da alteração é obrigatório (no mínimo 10 caracteres).' using errcode = '22023';
  end if;
  if char_length(btrim(p_motivo)) > 1000 then raise exception 'Motivo maior que 1000 caracteres.' using errcode = '22023'; end if;
  if v_novo not in ('C', 'NC', 'NA') then
    raise exception 'Alternativa inválida: use Conforme, Não conforme ou N/A.' using errcode = '22023';
  end if;
  select * into r from public.respostas x where x.auditoria_id = p_auditoria and x.pergunta_id = p_pergunta for update;
  if r.auditoria_id is null then raise exception 'Esta pergunta não faz parte da auditoria.' using errcode = '22023'; end if;
  v_obs_nova := coalesce(nullif(btrim(coalesce(p_observacao, '')), ''), r.observacao);
  if char_length(v_obs_nova) > 1000 then raise exception 'Observação maior que 1000 caracteres.' using errcode = '22023'; end if;
  if v_novo = r.resultado and v_obs_nova is not distinct from r.observacao then
    raise exception 'A nova alternativa é igual à atual.' using errcode = '22023';
  end if;
  if v_novo = 'NC' and v_obs_nova is null
     and not exists (select 1 from public.imagens i where i.auditoria_id = p_auditoria and i.pergunta_id = p_pergunta) then
    raise exception 'Para marcar Não conforme, descreva a não conformidade na observação do item (ou o item precisa ter foto).' using errcode = '22023';
  end if;
  v_fechado := coalesce((select c.status = 'fechada' from public.competencias c where c.unidade_id = a.unidade_id and c.competencia = a.competencia), false);

  -- penalizacoes da unidade no mes, antes
  create temporary table if not exists pg_temp.tmp_pen_antes (auditoria_id uuid, setor_id integer, penalizacao numeric, nota_final numeric) on commit drop;
  truncate pg_temp.tmp_pen_antes;
  insert into pg_temp.tmp_pen_antes select x.id, x.setor_id, x.penalizacao, x.nota_final from public.auditorias x
   where x.unidade_id = a.unidade_id and x.competencia = a.competencia and x.cancelada_em is null;

  update public.respostas x set resultado = v_novo, observacao = v_obs_nova where x.auditoria_id = p_auditoria and x.pergunta_id = p_pergunta;

  -- mesma formula do registro da auditoria
  select count(*) filter (where x.resultado = 'C'), count(*) filter (where x.resultado = 'NC'), count(*) filter (where x.resultado = 'NA')
    into v_c, v_nc, v_na from public.respostas x where x.auditoria_id = p_auditoria;
  v_nota := case when v_c + v_nc > 0 then round(v_c::numeric / (v_c + v_nc) * 10, 3) end;
  update public.auditorias x set qtd_conforme = v_c, qtd_nao_conforme = v_nc, qtd_na = v_na, nota = v_nota,
         nota_final = case when x.nota is not distinct from v_nota then x.nota_final
                           when v_nota is null then null else greatest(0, v_nota - coalesce(x.penalizacao, 0)) end
   where x.id = p_auditoria;

  -- penalizacao coletiva (regra atual; inclusive em mes fechado)
  perform set_config('app.ajuste_nota', 'sim', true);
  perform public.recalcular_penalizacao_unidade(a.unidade_id, a.competencia);
  perform set_config('app.ajuste_nota', '', true);

  select * into v_depois from public.auditorias x where x.id = p_auditoria;
  select coalesce(jsonb_agg(jsonb_build_object('auditoria_id', x.id, 'numero', x.numero, 'setor', s.nome,
                                               'penalizacao_anterior', b.penalizacao, 'penalizacao_nova', x.penalizacao,
                                               'nota_final_anterior', b.nota_final, 'nota_final_nova', x.nota_final) order by s.nome), '[]'::jsonb)
    into v_afetados
    from public.auditorias x join pg_temp.tmp_pen_antes b on b.auditoria_id = x.id join public.setores s on s.id = x.setor_id
   where x.id <> p_auditoria and (x.penalizacao is distinct from b.penalizacao or x.nota_final is distinct from b.nota_final);

  insert into public.historico_respostas (auditoria_id, unidade_id, setor_id, competencia, pergunta_id, resultado_anterior, resultado_novo,
      observacao_anterior, observacao_nova, nota_anterior, nota_nova, penalizacao_anterior, penalizacao_nova,
      nota_final_anterior, nota_final_nova, setores_afetados, motivo, mes_fechado, usuario_id)
  values (p_auditoria, a.unidade_id, a.setor_id, a.competencia, p_pergunta, r.resultado, v_novo,
      r.observacao, v_obs_nova, a.nota, v_depois.nota, a.penalizacao, v_depois.penalizacao,
      a.nota_final, v_depois.nota_final, v_afetados, btrim(p_motivo), v_fechado, public.usuario_atual())
  returning id into v_hist;
  perform public.registrar_acao('corrigiu resposta da auditoria', 'auditorias', p_auditoria::text, jsonb_build_object(
    'numero', a.numero, 'pergunta_id', p_pergunta, 'resultado_anterior', r.resultado, 'resultado_novo', v_novo,
    'nota_anterior', a.nota, 'nota_nova', v_depois.nota, 'nota_final_anterior', a.nota_final, 'nota_final_nova', v_depois.nota_final,
    'setores_afetados', jsonb_array_length(v_afetados), 'mes_fechado', v_fechado, 'motivo', btrim(p_motivo), 'historico_id', v_hist));

  return query select v_depois.nota, v_depois.penalizacao, v_depois.nota_final, v_depois.qtd_conforme::int, v_depois.qtd_nao_conforme::int, v_depois.qtd_na::int;
end $$;
revoke all on function public.corrigir_resposta_auditoria(uuid, integer, text, text, text) from public, anon;
grant execute on function public.corrigir_resposta_auditoria(uuid, integer, text, text, text) to authenticated;

-- Motivo do recalculo das premiacoes: a correcao de resposta vem antes do antigo ajuste
do $$
declare def text;
begin
  def := pg_get_functiondef('public.processar_fila_premiacoes()'::regprocedure);
  def := replace(def, $x$when 'nota' then coalesce('Ajuste de nota: ' ||$x$,
    $x$when 'nota' then coalesce('Correção de resposta: ' || (select hr.motivo from public.historico_respostas hr where hr.auditoria_id = o.auditoria_id order by hr.id desc limit 1), 'Ajuste de nota: ' ||$x$);
  if def not like '%Correção de resposta%' then raise exception 'Nao foi possivel ajustar processar_fila_premiacoes.'; end if;
  execute def;
end $$;

-- ---------------------------------------------------------------------
-- 4. VIEWS DO HISTORICO (permissao propria, independente da alteracao)
-- ---------------------------------------------------------------------
create or replace view public.vw_historico_respostas
with (security_invoker = false, security_barrier = true)
as
select h.id, h.auditoria_id, a.numero, h.unidade_id, u.nome as unidade, h.setor_id, s.nome as setor, h.competencia,
       h.pergunta_id, p.ordem as pergunta_ordem, p.texto as pergunta,
       h.resultado_anterior, h.resultado_novo, h.observacao_anterior, h.observacao_nova,
       h.nota_anterior, h.nota_nova, h.penalizacao_anterior, h.penalizacao_nova, h.nota_final_anterior, h.nota_final_nova,
       h.setores_afetados, h.motivo, h.mes_fechado, us.nome as responsavel, h.criado_em
from public.historico_respostas h
join public.auditorias a on a.id = h.auditoria_id
join public.unidades u on u.id = h.unidade_id
join public.setores s on s.id = h.setor_id
join public.perguntas p on p.id = h.pergunta_id
join public.usuarios us on us.id = h.usuario_id
where h.unidade_id = any (coalesce((select public.unidades_com_permissao('historico_alteracoes.visualizar')), '{}'::smallint[]));

create or replace view public.vw_historico_notas
with (security_invoker = false, security_barrier = true)
as
select h.id, h.auditoria_id, a.numero, a.unidade_id, a.setor_id, s.nome as setor, a.competencia,
       h.nota_anterior, h.nota_nova, h.nota_final_anterior, h.nota_final_nova, h.motivo, h.mes_fechado,
       us.nome as responsavel, h.criado_em
from public.historico_notas h
join public.auditorias a on a.id = h.auditoria_id
join public.setores s on s.id = a.setor_id
join public.usuarios us on us.id = h.usuario_id
where a.unidade_id = any (coalesce((select public.unidades_com_permissao('historico_alteracoes.visualizar')), '{}'::smallint[]));

revoke all on public.vw_historico_respostas, public.vw_historico_notas from public, anon;
grant select on public.vw_historico_respostas, public.vw_historico_notas to authenticated;

-- ---------------------------------------------------------------------
-- 5. AUTOAUDITORIA IGUAL A AUDITORIA OFICIAL
-- ---------------------------------------------------------------------
-- 5a. Formulario com a instrucao de cada pergunta (como na auditoria oficial)
drop function public.publico_formulario_autoauditoria(integer);
create function public.publico_formulario_autoauditoria(p_setor integer)
returns table (pergunta_id integer, ordem smallint, secao text, texto text, checklist_nome text, instrucao text)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.ordem::smallint, p.secao, p.texto, p.checklist_nome, p.instrucao from public.perguntas p
  join public.setores s on s.checklist = p.checklist
  join public.unidades u on u.id = s.unidade_id
  where s.id = p_setor and s.ativo and u.ativo and s.classificacao = 'Áreas de Suporte' and p.ativo
  order by p.ordem
$$;
revoke all on function public.publico_formulario_autoauditoria(integer) from public;
grant execute on function public.publico_formulario_autoauditoria(integer) to anon, authenticated;

-- 5b. Nao conforme: observacao OU foto (mesma regra da auditoria oficial)
do $$
declare def text;
begin
  def := pg_get_functiondef('public.registrar_autoauditoria_publica(jsonb)'::regprocedure);
  def := replace(def,
    $x$from pg_temp.tmp_resp_pub t join public.perguntas p on p.id = t.pergunta_id where t.resultado = 'NC' and t.observacao is null;
  if v_lista is not null then raise exception 'Descreva a não conformidade nos itens: %.', v_lista using errcode = '22023'; end if;$x$,
    $x$from pg_temp.tmp_resp_pub t join public.perguntas p on p.id = t.pergunta_id where t.resultado = 'NC' and t.observacao is null
    and not exists (select 1 from pg_temp.tmp_img_pub i where i.pergunta_id = t.pergunta_id);
  if v_lista is not null then raise exception 'Itens Não conforme sem observação nem foto: %.', v_lista using errcode = '22023'; end if;$x$);
  if def not like '%sem observação nem foto%' then raise exception 'Nao foi possivel ajustar registrar_autoauditoria_publica.'; end if;
  execute def;
end $$;

-- ---------------------------------------------------------------------
-- 6. VERSAO
-- ---------------------------------------------------------------------
insert into public.versoes_sistema (versao, lancada_em, descricao, migration) values
  ('1.7.0', date '2026-12-22', 'Correção das respostas das auditorias com justificativa, recálculo automático da nota, das penalizações e das '
   || 'premiações e histórico completo; fim do ajuste manual de nota; permissões "Alterar alternativas das respostas" e "Consultar '
   || 'histórico de alterações" concedidas só pelo Administrador Mestre; autoauditoria igual à auditoria oficial (instruções e regra do '
   || 'Não conforme); botão Limpar filtros em Relatórios, Premiações e Painel Público.', '20261222000015')
on conflict (versao) do nothing;
