-- =====================================================================
-- 13. AUTOAUDITORIA PELO PAINEL PUBLICO, CONSOLIDACAO DO DEPARTAMENTO
--     TECNICO E AJUSTE DE NOTA COM HISTORICO (v1.5.0)
--
--  * Autoauditoria pelo Painel Publico, sem login: tipo "Auto Auditoria",
--    origem "painel_publico". So areas de suporte; nome do colaborador
--    obrigatorio; sem fotos; limite de envios. Mesmo formulario do setor.
--  * A autoauditoria nunca entra no resultado oficial (que ja usa so a
--    Auditoria do Mes). No Painel Publico ela aparece como resultado
--    provisorio do mes ate existir a Auditoria do Mes do mesmo setor,
--    unidade e mes. Nada e apagado.
--  * Consolidacao "Departamento Tecnico": media das notas finais da
--    Auditoria do Mes dos setores da consolidacao; definitiva so quando
--    todos tem nota no mes.
--  * Ajuste de nota (Auditorias > Administrar): justificativa obrigatoria,
--    historico completo, nota registrada preservada; vale tambem em mes
--    fechado, recalculando a penalizacao da unidade naquele mes.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. AUDITORIAS: origem, colaborador, nota registrada e ajuste
-- ---------------------------------------------------------------------
alter table public.auditorias add column origem text not null default 'app' check (origem in ('app', 'painel_publico'));
alter table public.auditorias add column colaborador_nome text check (char_length(colaborador_nome) <= 120);
alter table public.auditorias add column nota_registrada numeric(6,3) check (nota_registrada between 0 and 10);
alter table public.auditorias add column nota_ajustada boolean not null default false;
comment on column public.auditorias.origem is 'app = registrada no app por usuario logado; painel_publico = autoauditoria feita pelo Painel Publico.';
comment on column public.auditorias.colaborador_nome is 'Autoauditoria pelo Painel Publico: nome informado pelo colaborador.';
comment on column public.auditorias.nota_registrada is 'Nota calculada no envio do formulario. Nunca muda (o ajuste altera a nota e fica no historico).';
update public.auditorias set nota_registrada = nota where nota_registrada is null;

alter table public.auditorias alter column usuario_id drop not null;
alter table public.auditorias alter column auditor_id drop not null;
alter table public.auditorias add constraint auditorias_origem_ck check (
  (origem = 'app' and usuario_id is not null and auditor_id is not null)
  or (origem = 'painel_publico' and tipo_auditoria = 'Auto Auditoria' and usuario_id is null and auditor_id is null
      and char_length(btrim(coalesce(colaborador_nome, ''))) >= 3));

-- registrar_auditoria (app) passa a gravar tambem a nota registrada
create or replace function public.tg_auditorias_nota_registrada()
returns trigger language plpgsql set search_path = ''
as $$ begin new.nota_registrada := coalesce(new.nota_registrada, new.nota); return new; end $$;
create trigger auditorias_nota_registrada before insert on public.auditorias
  for each row execute function public.tg_auditorias_nota_registrada();

-- ---------------------------------------------------------------------
-- 2. AUTOAUDITORIA PELO PAINEL PUBLICO (sem login)
-- ---------------------------------------------------------------------
-- Setores que fazem autoauditoria (areas de suporte ativas de unidades ativas)
create or replace function public.publico_setores_autoauditoria()
returns table (unidade_id smallint, unidade text, setor_id integer, setor text)
language sql stable security definer set search_path = ''
as $$
  select u.id, u.nome, s.id, s.nome from public.setores s join public.unidades u on u.id = s.unidade_id
  where s.ativo and u.ativo and s.classificacao = 'Áreas de Suporte'
  order by u.nome, s.nome
$$;

-- Perguntas do formulario do setor (as mesmas da auditoria oficial)
create or replace function public.publico_formulario_autoauditoria(p_setor integer)
returns table (pergunta_id integer, ordem smallint, secao text, texto text, checklist_nome text)
language sql stable security definer set search_path = ''
as $$
  select p.id, p.ordem::smallint, p.secao, p.texto, p.checklist_nome from public.perguntas p
  join public.setores s on s.checklist = p.checklist
  join public.unidades u on u.id = s.unidade_id
  where s.id = p_setor and s.ativo and u.ativo and s.classificacao = 'Áreas de Suporte' and p.ativo
  order by p.ordem
$$;

-- dados: {id, setor_id, colaborador, observacoes, respostas: [{pergunta_id, resultado, observacao}]}
create or replace function public.registrar_autoauditoria_publica(dados jsonb)
returns table (auditoria_id uuid, numero bigint, unidade text, setor text, data_auditoria date, competencia date,
               nota numeric, qtd_conforme int, qtd_nao_conforme int, qtd_na int)
language plpgsql security definer set search_path = ''
as $$
declare
  v_id uuid; v_setor integer; v_unidade smallint; v_checklist text;
  v_nome text := btrim(coalesce(dados ->> 'colaborador', ''));
  v_obs  text := nullif(btrim(coalesce(dados ->> 'observacoes', '')), '');
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_comp date := date_trunc('month', (now() at time zone 'America/Sao_Paulo'))::date;
  v_lista text; v_c int; v_nc int; v_na int; v_nota numeric(6,3); v_numero bigint;
begin
  if jsonb_typeof(dados) is distinct from 'object' or jsonb_typeof(dados -> 'respostas') is distinct from 'array' then
    raise exception 'Dados da autoauditoria inválidos.' using errcode = '22023';
  end if;
  begin
    v_id := (dados ->> 'id')::uuid;
    v_setor := (dados ->> 'setor_id')::integer;
  exception when others then raise exception 'Identificadores inválidos.' using errcode = '22023';
  end;
  if v_id is null or v_setor is null then raise exception 'Escolha a unidade e o setor.' using errcode = '22023'; end if;
  if char_length(v_nome) not between 3 and 120 then raise exception 'Informe o seu nome (3 a 120 letras).' using errcode = '22023'; end if;
  if char_length(v_obs) > 1000 then raise exception 'Observações maiores que 1000 caracteres.' using errcode = '22023'; end if;

  select s.unidade_id, s.checklist into v_unidade, v_checklist
  from public.setores s join public.unidades u on u.id = s.unidade_id
  where s.id = v_setor and s.ativo and u.ativo and s.classificacao = 'Áreas de Suporte';
  if v_checklist is null then
    raise exception 'A autoauditoria pelo Painel Público é só para as áreas de suporte ativas.' using errcode = '22023';
  end if;
  if exists (select 1 from public.auditorias a where a.id = v_id) then
    raise exception 'Esta autoauditoria já foi enviada.' using errcode = '23505';
  end if;
  -- limites contra envios em excesso (registro aberto, sem login)
  if (select count(*) from public.auditorias a where a.setor_id = v_setor and a.origem = 'painel_publico' and a.data_auditoria = v_hoje) >= 3 then
    raise exception 'Este setor já enviou 3 autoauditorias hoje. Tente amanhã.' using errcode = '54000';
  end if;
  if (select count(*) from public.auditorias a where a.unidade_id = v_unidade and a.origem = 'painel_publico' and a.criado_em > now() - interval '1 hour') >= 30 then
    raise exception 'Muitas autoauditorias nesta unidade na última hora. Tente mais tarde.' using errcode = '54000';
  end if;
  if public.garantir_competencia(v_unidade, v_comp) = 'fechada' then
    raise exception 'O mês desta unidade já foi fechado.' using errcode = '22023';
  end if;

  create temporary table if not exists pg_temp.tmp_resp_pub (pergunta_id integer, resultado text, observacao text) on commit drop;
  truncate pg_temp.tmp_resp_pub;
  begin
    insert into pg_temp.tmp_resp_pub
    select (r ->> 'pergunta_id')::integer, upper(btrim(r ->> 'resultado')), nullif(btrim(coalesce(r ->> 'observacao', '')), '')
    from jsonb_array_elements(dados -> 'respostas') r;
  exception when others then raise exception 'Respostas em formato inválido.' using errcode = '22023';
  end;
  if exists (select pergunta_id from pg_temp.tmp_resp_pub group by pergunta_id having count(*) > 1) then
    raise exception 'Há perguntas repetidas no envio.' using errcode = '22023';
  end if;
  if exists (select 1 from pg_temp.tmp_resp_pub t left join public.perguntas p on p.id = t.pergunta_id and p.checklist = v_checklist and p.ativo where p.id is null) then
    raise exception 'O formulário está desatualizado. Recarregue a página.' using errcode = '22023';
  end if;
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_lista from public.perguntas p
  left join pg_temp.tmp_resp_pub t on t.pergunta_id = p.id and t.resultado in ('C', 'NC', 'NA')
  where p.checklist = v_checklist and p.ativo and t.pergunta_id is null;
  if v_lista is not null then raise exception 'Falta responder a(s) pergunta(s) nº: %.', v_lista using errcode = '22023'; end if;
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_lista
  from pg_temp.tmp_resp_pub t join public.perguntas p on p.id = t.pergunta_id where t.resultado = 'NC' and t.observacao is null;
  if v_lista is not null then raise exception 'Descreva a não conformidade nos itens: %.', v_lista using errcode = '22023'; end if;
  if exists (select 1 from pg_temp.tmp_resp_pub where char_length(observacao) > 1000) then
    raise exception 'Observação de pergunta maior que 1000 caracteres.' using errcode = '22023';
  end if;

  select count(*) filter (where resultado = 'C'), count(*) filter (where resultado = 'NC'), count(*) filter (where resultado = 'NA')
    into v_c, v_nc, v_na from pg_temp.tmp_resp_pub;
  v_nota := case when v_c + v_nc > 0 then round(v_c::numeric / (v_c + v_nc) * 10, 3) end;   -- mesma formula da auditoria

  insert into public.auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel, data_auditoria,
                                 competencia, qtd_conforme, qtd_nao_conforme, qtd_na, nota, penalizacao, nota_final, observacoes,
                                 origem, colaborador_nome)
  values (v_id, v_unidade, v_setor, v_checklist, 'Auto Auditoria', null, null, v_nome, v_hoje,
          v_comp, v_c, v_nc, v_na, v_nota, 0, v_nota, v_obs, 'painel_publico', v_nome)
  returning auditorias.numero into v_numero;
  insert into public.respostas (auditoria_id, pergunta_id, resultado, observacao)
  select v_id, t.pergunta_id, t.resultado, t.observacao from pg_temp.tmp_resp_pub t;
  perform public.registrar_acao('registrou autoauditoria pelo Painel Público', 'auditorias', v_id::text,
    jsonb_build_object('numero', v_numero, 'setor_id', v_setor, 'colaborador', v_nome));

  return query
  select a.id, a.numero, u.nome, s.nome, a.data_auditoria, a.competencia, a.nota, a.qtd_conforme::int, a.qtd_nao_conforme::int, a.qtd_na::int
  from public.auditorias a join public.unidades u on u.id = a.unidade_id join public.setores s on s.id = a.setor_id where a.id = v_id;
end $$;

revoke all on function public.publico_setores_autoauditoria(), public.publico_formulario_autoauditoria(integer),
  public.registrar_autoauditoria_publica(jsonb) from public;
grant execute on function public.publico_setores_autoauditoria(), public.publico_formulario_autoauditoria(integer),
  public.registrar_autoauditoria_publica(jsonb) to anon, authenticated;
revoke execute on function public.tg_auditorias_nota_registrada() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3. VIEWS INTERNAS: autoauditoria publica (sem auditor) e identificacao
-- ---------------------------------------------------------------------
create or replace view public.vw_auditorias
with (security_invoker = false, security_barrier = true)
as
select a.id, a.numero,
       a.unidade_id, u.nome as unidade,
       a.setor_id, s.nome as setor, s.classificacao,
       a.checklist,
       (select p.checklist_nome from public.perguntas p where p.checklist = a.checklist order by p.ativo desc, p.id limit 1) as checklist_nome,
       a.tipo_auditoria, a.auditor_id,
       coalesce(au.nome, a.colaborador_nome || ' (Painel Público)') as auditor,
       a.responsavel, a.data_auditoria, a.competencia,
       a.competencia as mes,
       extract(year from a.competencia)::int as ano,
       case when extract(month from a.competencia) <= 6 then 1 else 2 end as semestre,
       a.status, a.cronograma_id,
       a.qtd_conforme, a.qtd_nao_conforme, a.qtd_na,
       a.nota, a.penalizacao, a.nota_final,
       c.status as competencia_status, c.resultados_publicados,
       a.criado_em,
       a.origem, a.nota_registrada, a.nota_ajustada,
       case when a.tipo_auditoria = 'Auditoria do Mês' then 'Auditoria oficial do mês' else 'Autoauditoria' end as identificacao
from public.auditorias a
join public.unidades u on u.id = a.unidade_id
join public.setores s on s.id = a.setor_id
left join public.auditores au on au.id = a.auditor_id
left join public.competencias c on c.unidade_id = a.unidade_id and c.competencia = a.competencia
where a.cancelada_em is null
  and a.unidade_id = any (coalesce((select public.unidades_visiveis()), '{}'::smallint[]))
  and ((select public.auditor_restrito()) is null or a.auditor_id = (select public.auditor_restrito()));

-- ---------------------------------------------------------------------
-- 4. PAINEL PUBLICO: origem do resultado, autoauditorias e historico
-- ---------------------------------------------------------------------
create or replace view public.vw_publico_setores
with (security_invoker = false, security_barrier = true)
as
select c.unidade_id, u.nome as unidade, c.competencia,
       extract(year from c.competencia)::int as ano, extract(month from c.competencia)::int as mes,
       s.id as setor_id, s.nome as setor, s.classificacao,
       case
         when a.id is not null then 'Concluído'
         when cr.status = 'em_andamento' then 'Em andamento'
         when cr.id is not null then 'Agendado'
         else 'Não auditado'
       end as status,
       cr.data_programada,
       a.data_auditoria as data_realizacao,
       c.resultados_publicados,
       case when c.resultados_publicados then a.nota end as nota,
       case when c.resultados_publicados then a.penalizacao end as penalizacao,
       case when c.resultados_publicados then a.nota_final end as nota_final,
       case when c.resultados_publicados then a.qtd_conforme end as qtd_conforme,
       case when c.resultados_publicados then a.qtd_nao_conforme end as qtd_nao_conforme,
       case when not c.resultados_publicados or a.nota_final is null then null
            when a.nota_final >= 9 then 'Excelente'
            when a.nota_final >= 8 then 'Bom'
            when a.nota_final >= 7 then 'Regular'
            else 'Precisa melhorar' end as desempenho,
       c.status as competencia_status,
       -- v1.5: autoauditorias do mes e origem do resultado (a Auditoria do Mes prevalece)
       coalesce(au.qtd, 0)::int as qtd_auto,
       au.ultima_data as data_auto,
       au.ultima_nota as nota_auto,
       case when a.id is not null then 'Auditoria oficial do mês' when au.qtd > 0 then 'Autoauditoria' end as origem_resultado
from public.competencias c
join public.unidades u on u.id = c.unidade_id and u.ativo
join public.setores s on s.unidade_id = c.unidade_id
left join lateral (
  select x.id, x.status, x.data_programada from public.cronograma x
  where x.setor_id = s.id and x.competencia = c.competencia and x.tipo_auditoria = 'Auditoria do Mês' and x.status <> 'cancelada'
  order by x.data_programada limit 1) cr on true
left join lateral (
  select y.id, y.data_auditoria, y.nota, y.penalizacao, y.nota_final, y.qtd_conforme, y.qtd_nao_conforme
  from public.auditorias y
  where y.setor_id = s.id and y.competencia = c.competencia and y.tipo_auditoria = 'Auditoria do Mês' and y.cancelada_em is null
  order by y.data_auditoria desc, y.criado_em desc limit 1) a on true
left join lateral (
  -- autoauditoria usada no acompanhamento: a mais recente do mes
  select count(*) over () as qtd, z.data_auditoria as ultima_data, z.nota as ultima_nota
  from public.auditorias z
  where z.setor_id = s.id and z.competencia = c.competencia and z.tipo_auditoria = 'Auto Auditoria' and z.cancelada_em is null
  order by z.data_auditoria desc, z.criado_em desc, z.numero desc limit 1) au on true
where s.ativo or a.id is not null or cr.id is not null or au.qtd > 0;
comment on view public.vw_publico_setores is
  'Painel publico: andamento por setor e mes. Notas oficiais so de meses publicados. Autoauditoria (provisoria) ate existir a Auditoria do Mes.';

-- Historico publico: cada autoauditoria e cada Auditoria do Mes (sem dados pessoais)
create or replace view public.vw_publico_historico
with (security_invoker = false, security_barrier = true)
as
select a.unidade_id, u.nome as unidade, a.setor_id, s.nome as setor, s.classificacao, a.competencia,
       extract(year from a.competencia)::int as ano, extract(month from a.competencia)::int as mes,
       a.data_auditoria as data_realizacao,
       case when a.tipo_auditoria = 'Auditoria do Mês' then 'Auditoria oficial do mês' else 'Autoauditoria' end as identificacao,
       case when a.tipo_auditoria = 'Auto Auditoria' then a.nota when c.resultados_publicados then a.nota_final end as nota,
       (a.tipo_auditoria = 'Auditoria do Mês' and not coalesce(c.resultados_publicados, false)) as nota_a_liberar
from public.auditorias a
join public.unidades u on u.id = a.unidade_id and u.ativo
join public.setores s on s.id = a.setor_id
left join public.competencias c on c.unidade_id = a.unidade_id and c.competencia = a.competencia
where a.cancelada_em is null and a.tipo_auditoria in ('Auditoria do Mês', 'Auto Auditoria');
comment on view public.vw_publico_historico is 'Painel publico: historico das autoauditorias e Auditorias do Mes, sem dados pessoais.';

-- ---------------------------------------------------------------------
-- 5. CONSOLIDACAO: DEPARTAMENTO TECNICO
-- ---------------------------------------------------------------------
create table public.consolidacoes (
  id          integer generated always as identity primary key,
  unidade_id  smallint not null references public.unidades (id),
  nome        text not null check (char_length(btrim(nome)) between 2 and 120),
  ativo       boolean not null default true,
  criado_em   timestamptz not null default now(),
  constraint consolidacoes_nome_uk unique (unidade_id, nome)
);
create table public.consolidacoes_setores (
  consolidacao_id integer not null references public.consolidacoes (id) on delete cascade,
  setor_id        integer not null references public.setores (id),
  primary key (consolidacao_id, setor_id)
);
comment on table public.consolidacoes is 'Resultados consolidados (ex.: Departamento Tecnico) = media das notas finais dos setores no mes.';
create trigger registrar_consolidacoes after insert or update or delete on public.consolidacoes
  for each row execute function public.tg_registrar_alteracao();

-- Departamento Tecnico da Matriz: os 4 setores tecnicos que existem (decisao do Administrador Mestre)
insert into public.consolidacoes (unidade_id, nome)
select u.id, 'Departamento Técnico' from public.unidades u
where exists (select 1 from public.setores s where s.unidade_id = u.id
              and s.nome in ('CQ Depto. Técnico', 'Depto. Técnico Interno', 'Depto. Técnico Externo', 'Retrabalho Depto. Técnico'))
on conflict do nothing;
insert into public.consolidacoes_setores (consolidacao_id, setor_id)
select c.id, s.id from public.consolidacoes c join public.setores s on s.unidade_id = c.unidade_id
where c.nome = 'Departamento Técnico'
  and s.nome in ('CQ Depto. Técnico', 'Depto. Técnico Interno', 'Depto. Técnico Externo', 'Retrabalho Depto. Técnico')
on conflict do nothing;

create or replace view public.vw_consolidacoes
with (security_invoker = false, security_barrier = true)
as
select co.id as consolidacao_id, co.nome, co.unidade_id, u.nome as unidade, m.competencia,
       (select count(*) from public.consolidacoes_setores cs where cs.consolidacao_id = co.id)::int as setores_total,
       count(o.nota_final)::int as setores_com_nota,
       round(avg(o.nota_final), 3) as nota_parcial,
       case when count(o.nota_final) = (select count(*) from public.consolidacoes_setores cs where cs.consolidacao_id = co.id)
            then round(avg(o.nota_final), 3) end as nota,
       case when count(o.nota_final) = (select count(*) from public.consolidacoes_setores cs where cs.consolidacao_id = co.id)
            then 'Definitiva' else 'Pendente' end as situacao,
       string_agg(s.nome || ': ' || coalesce(replace(trim(to_char(o.nota_final, '990D000')), '.', ','), 'pendente'), ' · ' order by s.nome) as composicao
from public.consolidacoes co
join public.unidades u on u.id = co.unidade_id
-- meses da unidade (competencias abertas ou fechadas): mostra "Pendente" mesmo antes de qualquer auditoria
join public.competencias m on m.unidade_id = co.unidade_id
join public.consolidacoes_setores cs on cs.consolidacao_id = co.id
join public.setores s on s.id = cs.setor_id
left join lateral (select a.nota_final from public.auditorias a
                   where a.setor_id = cs.setor_id and a.competencia = m.competencia and a.tipo_auditoria = 'Auditoria do Mês'
                     and a.cancelada_em is null and a.nota_final is not null
                   order by a.data_auditoria desc, a.criado_em desc limit 1) o on true
where co.ativo and co.unidade_id = any (coalesce((select public.unidades_visiveis()), '{}'::smallint[]))
group by co.id, co.nome, co.unidade_id, u.nome, m.competencia;

create or replace view public.vw_publico_consolidacoes
with (security_invoker = false, security_barrier = true)
as
select co.nome, co.unidade_id, u.nome as unidade, m.competencia,
       case when count(o.nota_final) = (select count(*) from public.consolidacoes_setores cs where cs.consolidacao_id = co.id)
            then round(avg(o.nota_final), 3) end as nota,
       case when count(o.nota_final) = (select count(*) from public.consolidacoes_setores cs where cs.consolidacao_id = co.id)
            then 'Definitiva' else 'Pendente' end as situacao
from public.consolidacoes co
join public.unidades u on u.id = co.unidade_id and u.ativo
join public.competencias m on m.unidade_id = co.unidade_id and m.resultados_publicados
join public.consolidacoes_setores cs on cs.consolidacao_id = co.id
left join lateral (select a.nota_final from public.auditorias a
                   where a.setor_id = cs.setor_id and a.competencia = m.competencia and a.tipo_auditoria = 'Auditoria do Mês'
                     and a.cancelada_em is null and a.nota_final is not null
                   order by a.data_auditoria desc, a.criado_em desc limit 1) o on true
where co.ativo
group by co.id, co.nome, co.unidade_id, u.nome, m.competencia;

alter table public.consolidacoes enable row level security;
alter table public.consolidacoes_setores enable row level security;
revoke all on public.consolidacoes, public.consolidacoes_setores from anon, authenticated;
grant select on public.consolidacoes, public.consolidacoes_setores to authenticated;
create policy consolidacoes_ler on public.consolidacoes for select to authenticated using (public.pode_consultar(unidade_id));
create policy consolidacoes_setores_ler on public.consolidacoes_setores for select to authenticated
  using (exists (select 1 from public.consolidacoes c where c.id = consolidacao_id and public.pode_consultar(c.unidade_id)));

-- ---------------------------------------------------------------------
-- 6. AJUSTE DE NOTA COM JUSTIFICATIVA E HISTORICO
-- ---------------------------------------------------------------------
update public.permissoes
   set niveis = array['consultar', 'cadastrar', 'excluir', 'administrar'],
       rotulos_niveis = rotulos_niveis || '{"administrar": "ajustar a nota de uma auditoria (com justificativa obrigatória)"}',
       descricao = 'Resultados das auditorias em detalhe (respostas, observações e fotos), realização, cancelamento e ajuste de nota.'
 where codigo = 'auditorias';

create table public.historico_notas (
  id                  bigint generated always as identity primary key,
  auditoria_id        uuid not null references public.auditorias (id),
  nota_anterior       numeric(6,3),
  nota_nova           numeric(6,3) not null check (nota_nova between 0 and 10),
  nota_final_anterior numeric(6,3),
  nota_final_nova     numeric(6,3),
  motivo              text not null check (char_length(btrim(motivo)) between 10 and 1000),
  mes_fechado         boolean not null,
  usuario_id          uuid not null references public.usuarios (id),
  criado_em           timestamptz not null default now()
);
create index historico_notas_auditoria_idx on public.historico_notas (auditoria_id, criado_em);
comment on table public.historico_notas is 'Historico de ajustes de nota: anterior, nova, justificativa, responsavel e data. Nunca e alterado.';

-- Recalculo da penalizacao: em mes fechado so dentro de um ajuste de nota autorizado
do $$
declare def text;
begin
  def := pg_get_functiondef('public.recalcular_penalizacao_unidade(smallint, date)'::regprocedure);
  def := replace(def, $x$= 'fechada' then
    return;$x$, $x$= 'fechada'
     and current_setting('app.ajuste_nota', true) is distinct from 'sim' then
    return;$x$);
  if def not like '%app.ajuste_nota%' then raise exception 'Nao foi possivel ajustar recalcular_penalizacao_unidade.'; end if;
  execute def;
end $$;

create or replace function public.ajustar_nota_auditoria(p_auditoria uuid, p_nota numeric, p_motivo text)
returns table (nota numeric, penalizacao numeric, nota_final numeric)
language plpgsql security definer set search_path = ''
as $$
declare a public.auditorias; v_fechado boolean; v_antes numeric; v_depois numeric;
begin
  select * into a from public.auditorias x where x.id = p_auditoria;
  if a.id is null or a.cancelada_em is not null then raise exception 'Auditoria não encontrada ou cancelada.' using errcode = '22023'; end if;
  if not public.tem_permissao_unidade('auditorias.administrar', a.unidade_id) then
    raise exception 'Somente o Administrador Mestre ou quem recebeu "Auditorias: Administrar" ajusta notas.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_motivo, ''))) < 10 then
    raise exception 'A justificativa é obrigatória (no mínimo 10 caracteres).' using errcode = '22023';
  end if;
  if p_nota is null or p_nota < 0 or p_nota > 10 then raise exception 'A nota deve estar entre 0 e 10.' using errcode = '22023'; end if;
  if round(p_nota, 3) = a.nota then raise exception 'A nova nota é igual à atual.' using errcode = '22023'; end if;
  v_fechado := coalesce((select c.status = 'fechada' from public.competencias c where c.unidade_id = a.unidade_id and c.competencia = a.competencia), false);
  v_antes := a.nota_final;

  update public.auditorias x set nota = round(p_nota, 3), nota_ajustada = true,
         nota_final = case when x.tipo_auditoria = 'Auditoria do Mês' then x.nota_final else round(p_nota, 3) end
   where x.id = p_auditoria;
  if a.tipo_auditoria = 'Auditoria do Mês' then
    perform set_config('app.ajuste_nota', 'sim', true);
    perform public.recalcular_penalizacao_unidade(a.unidade_id, a.competencia);
    perform set_config('app.ajuste_nota', '', true);
  end if;
  select x.nota_final into v_depois from public.auditorias x where x.id = p_auditoria;

  insert into public.historico_notas (auditoria_id, nota_anterior, nota_nova, nota_final_anterior, nota_final_nova, motivo, mes_fechado, usuario_id)
  values (p_auditoria, a.nota, round(p_nota, 3), v_antes, v_depois, btrim(p_motivo), v_fechado, public.usuario_atual());
  perform public.registrar_acao('ajustou nota da auditoria', 'auditorias', p_auditoria::text, jsonb_build_object(
    'numero', a.numero, 'nota_anterior', a.nota, 'nota_nova', round(p_nota, 3), 'nota_final_anterior', v_antes, 'nota_final_nova', v_depois,
    'mes_fechado', v_fechado, 'motivo', btrim(p_motivo)));
  return query select x.nota, x.penalizacao, x.nota_final from public.auditorias x where x.id = p_auditoria;
end $$;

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
where a.unidade_id = any (coalesce((select public.unidades_com_permissao('auditorias.consultar')), '{}'::smallint[]))
  and ((select public.auditor_restrito()) is null or a.auditor_id = (select public.auditor_restrito()));

alter table public.historico_notas enable row level security;
revoke all on public.historico_notas from anon, authenticated;

-- ---------------------------------------------------------------------
-- 7. PERMISSOES DE ACESSO
-- ---------------------------------------------------------------------
revoke all on public.vw_publico_historico, public.vw_publico_consolidacoes from public;
grant select on public.vw_publico_setores, public.vw_publico_historico, public.vw_publico_consolidacoes to anon, authenticated;
revoke all on public.vw_consolidacoes, public.vw_historico_notas from anon, public;
grant select on public.vw_consolidacoes, public.vw_historico_notas, public.vw_auditorias to authenticated;
revoke execute on function public.ajustar_nota_auditoria(uuid, numeric, text) from public, anon;
grant execute on function public.ajustar_nota_auditoria(uuid, numeric, text) to authenticated;

insert into public.versoes_sistema (versao, lancada_em, descricao, migration) values
  ('1.5.0', date '2026-12-22', 'Autoauditoria pelo Painel Público (áreas de suporte), identificação Autoauditoria x Auditoria oficial do mês, '
   || 'consolidação do Departamento Técnico, ranking de auditores (só oficiais do cronograma), não conformidades por item, '
   || 'consulta das auditorias no Fechamento do mês e ajuste de nota com justificativa e histórico.', '20261222000013')
on conflict (versao) do nothing;
