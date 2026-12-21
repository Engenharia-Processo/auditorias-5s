-- =====================================================================
-- 07. Plataforma de gestao: classificacao das areas, parametros de
--     penalizacao, penalizacao COLETIVA por unidade, fechamento mensal
--     (competencias), cronograma de auditorias, administrador local,
--     auditores por unidade e painel publico (sem login).
--
-- Preserva os dados existentes. As penalizacoes da regra anterior
-- (setor padrinho) sao recalculadas pela regra nova nos meses abertos.
-- =====================================================================

drop view if exists public.vw_auditorias;
drop view if exists public.vw_conformidade_perguntas;
drop view if exists public.vw_penalizacoes;

-- ---------------------------------------------------------------------
-- PERFIS: + administrador local (acesso total a sua unidade)
-- ---------------------------------------------------------------------
alter table public.usuarios drop constraint if exists usuarios_perfil_check;
alter table public.usuarios add constraint usuarios_perfil_check
  check (perfil in ('admin', 'admin_local', 'gestor', 'auditor', 'leitor', 'consulta'));

create or replace function public.e_admin()
returns boolean language sql stable set search_path = ''
as $$ select public.meu_papel() = 'admin' $$;

-- Administra a unidade: admin geral ou admin local daquela unidade
create or replace function public.e_admin_unidade(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$
  select public.meu_papel() = 'admin'
      or (public.meu_papel() = 'admin_local' and p_unidade = any (public.minhas_unidades()))
$$;

create or replace function public.e_algum_admin()
returns boolean language sql stable set search_path = ''
as $$ select public.meu_papel() in ('admin', 'admin_local') $$;

create or replace function public.pode_ver_unidade(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$
  select public.meu_papel() = 'admin'
      or (public.meu_papel() in ('admin_local', 'gestor', 'auditor', 'leitor')
          and p_unidade = any (public.minhas_unidades()))
$$;

create or replace function public.pode_registrar(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$
  select public.meu_papel() = 'admin'
      or (public.meu_papel() in ('admin_local', 'gestor', 'auditor')
          and p_unidade = any (public.minhas_unidades()))
$$;

-- ---------------------------------------------------------------------
-- CLASSIFICACAO DAS AREAS
-- ---------------------------------------------------------------------
create or replace function public.classificacoes_area()
returns text[] language sql immutable set search_path = ''
as $$ select array['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais']::text[] $$;

alter table public.setores add column classificacao text;
update public.setores s
   set classificacao = case
     when exists (select 1 from public.areas_comuns ac where ac.setor_id = s.id) then 'Áreas Comuns'
     when s.checklist in ('banheiros_e_vestiarios', 'copas_refeitorios_e_descanso', 'salas_de_reuniao_e_treinamento') then 'Áreas Comuns'
     when s.checklist = 'areas_administrativas' then 'Áreas de Suporte'
     else 'Áreas Operacionais' end;
alter table public.setores alter column classificacao set default 'Áreas Operacionais';
alter table public.setores alter column classificacao set not null;
alter table public.setores add constraint setores_classificacao_ck check (classificacao = any (public.classificacoes_area()));
create index setores_unidade_classif_idx on public.setores (unidade_id, classificacao) where ativo;

-- ---------------------------------------------------------------------
-- AREAS COMUNS: identificacao + nota minima propria (opcional) + historico
-- (a regra do setor padrinho deixa de existir)
-- ---------------------------------------------------------------------
drop trigger if exists areas_comuns_mesma_unidade on public.areas_comuns;
drop function if exists public.tg_areas_comuns_mesma_unidade();
drop index if exists public.areas_comuns_padrinho_idx;

-- as penalizacoes antigas dependem de areas_comuns: recriadas mais abaixo
drop table if exists public.penalizacoes;
drop function if exists public.aplicar_regra_penalizacao(uuid);
drop function if exists public.recalcular_penalizacoes(integer, date);

alter table public.areas_comuns drop column setor_padrinho_id;
alter table public.areas_comuns drop column pontos_penalizacao;
alter table public.areas_comuns rename column limite_nota to nota_minima;
alter table public.areas_comuns alter column nota_minima drop not null;
alter table public.areas_comuns alter column nota_minima drop default;
update public.areas_comuns set nota_minima = null where nota_minima = 8;  -- 8 passa a vir do parametro da unidade
alter table public.areas_comuns add column unidade_id smallint references public.unidades (id);
alter table public.areas_comuns add column desativado_em timestamptz;
update public.areas_comuns ac set unidade_id = s.unidade_id from public.setores s where s.id = ac.setor_id;
alter table public.areas_comuns alter column unidade_id set not null;
comment on table public.areas_comuns is
  'Areas comuns que participam da regra de penalizacao. nota_minima vazia = usa o parametro da unidade.';
comment on column public.areas_comuns.nota_minima is 'Nota minima propria da area (opcional). Vazio = parametro da unidade.';

insert into public.areas_comuns (setor_id, unidade_id)
select s.id, s.unidade_id from public.setores s
where s.classificacao = 'Áreas Comuns'
on conflict (setor_id) do nothing;

-- Mantem setores e areas comuns coerentes
create or replace function public.tg_areas_comuns_valida()
returns trigger language plpgsql set search_path = ''
as $$
declare v_unid smallint; v_classif text;
begin
  select s.unidade_id, s.classificacao into v_unid, v_classif from public.setores s where s.id = new.setor_id;
  if new.ativo and v_classif is distinct from 'Áreas Comuns' then
    raise exception 'O setor precisa estar classificado como Áreas Comuns.' using errcode = '23514';
  end if;
  new.unidade_id := v_unid;
  new.desativado_em := case when new.ativo then null else coalesce(new.desativado_em, now()) end;
  return new;
end $$;
create trigger areas_comuns_valida before insert or update on public.areas_comuns
  for each row execute function public.tg_areas_comuns_valida();

create or replace function public.tg_setores_sincroniza_area_comum()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.classificacao = 'Áreas Comuns' then
    insert into public.areas_comuns (setor_id, unidade_id) values (new.id, new.unidade_id)
    on conflict (setor_id) do update set ativo = true;
  else
    update public.areas_comuns set ativo = false where setor_id = new.id and ativo;
  end if;
  return new;
end $$;
create trigger setores_sincroniza_area_comum after insert or update of classificacao on public.setores
  for each row execute function public.tg_setores_sincroniza_area_comum();

-- ---------------------------------------------------------------------
-- PARAMETROS DE PENALIZACAO (por unidade e classificacao gatilho)
-- ---------------------------------------------------------------------
create table public.parametros_penalizacao (
  id               integer generated always as identity primary key,
  unidade_id       smallint not null references public.unidades (id),
  classificacao    text not null default 'Áreas Comuns' check (classificacao = any (public.classificacoes_area())),
  nota_minima      numeric(5,3) not null default 8 check (nota_minima between 0 and 10),
  pontos           numeric(5,3) not null default 1 check (pontos between 0 and 10),
  vigencia_inicio  date not null check (extract(day from vigencia_inicio) = 1),
  vigencia_fim     date check (vigencia_fim is null or extract(day from vigencia_fim) = 1),
  ativo            boolean not null default true,
  criado_em        timestamptz not null default now(),
  constraint parametros_vigencia_ck check (vigencia_fim is null or vigencia_fim >= vigencia_inicio)
);
create index parametros_unidade_idx on public.parametros_penalizacao (unidade_id, classificacao, vigencia_inicio desc) where ativo;
comment on table public.parametros_penalizacao is
  'Regra: se ao menos uma area da classificacao ficar abaixo da nota minima na Auditoria do Mes, todas as demais areas da unidade perdem os pontos (uma vez). Vale a partir da competencia de vigencia_inicio.';

insert into public.parametros_penalizacao (unidade_id, classificacao, nota_minima, pontos, vigencia_inicio)
select u.id, 'Áreas Comuns', 8, 1, date '2026-01-01' from public.unidades u;

-- Nova unidade ja nasce com a regra padrao (8 / 1 ponto)
create or replace function public.tg_unidades_parametro_padrao()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.parametros_penalizacao (unidade_id, classificacao, nota_minima, pontos, vigencia_inicio)
  values (new.id, 'Áreas Comuns', 8, 1, date_trunc('month', now() at time zone 'America/Sao_Paulo')::date);
  return new;
end $$;
create trigger unidades_parametro_padrao after insert on public.unidades
  for each row execute function public.tg_unidades_parametro_padrao();

-- ---------------------------------------------------------------------
-- AUDITORES POR UNIDADE
-- ---------------------------------------------------------------------
create table public.auditores_unidades (
  auditor_id  integer not null references public.auditores (id) on delete cascade,
  unidade_id  smallint not null references public.unidades (id),
  primary key (auditor_id, unidade_id)
);
comment on table public.auditores_unidades is 'Unidades em que cada auditor pode ser escalado e auditar.';

insert into public.auditores_unidades (auditor_id, unidade_id)
select a.id, uu.unidade_id from public.auditores a join public.usuarios_unidades uu on uu.usuario_id = a.usuario_id
union
select distinct au.auditor_id, au.unidade_id from public.auditorias au
union
select a.id, un.id from public.auditores a join public.usuarios u on u.id = a.usuario_id and u.perfil = 'admin'
cross join public.unidades un
on conflict do nothing;

-- ---------------------------------------------------------------------
-- COMPETENCIAS (fechamento mensal por unidade)
-- ---------------------------------------------------------------------
create table public.competencias (
  id                     integer generated always as identity primary key,
  unidade_id             smallint not null references public.unidades (id),
  competencia            date not null check (extract(day from competencia) = 1),
  status                 text not null default 'aberta' check (status in ('aberta', 'fechada')),
  resultados_publicados  boolean not null default false,
  fechada_em             timestamptz,
  fechada_por            uuid references public.usuarios (id),
  publicada_em           timestamptz,
  criado_em              timestamptz not null default now(),
  constraint competencias_uk unique (unidade_id, competencia)
);
comment on table public.competencias is
  'Mes de referencia de cada unidade. Fechada = notas e penalizacoes congeladas. Publicada = notas visiveis no painel publico.';

create or replace function public.garantir_competencia(p_unidade smallint, p_competencia date)
returns text language plpgsql security definer set search_path = ''
as $$
declare v_status text;
begin
  insert into public.competencias (unidade_id, competencia)
  values (p_unidade, date_trunc('month', p_competencia)::date)
  on conflict (unidade_id, competencia) do nothing;
  select status into v_status from public.competencias
   where unidade_id = p_unidade and competencia = date_trunc('month', p_competencia)::date;
  return v_status;
end $$;

-- ---------------------------------------------------------------------
-- AUDITORIAS: competencia, vinculo com cronograma e status
-- ---------------------------------------------------------------------
alter table public.auditorias add column competencia date;
update public.auditorias set competencia = date_trunc('month', data_auditoria)::date;
alter table public.auditorias alter column competencia set not null;
alter table public.auditorias add constraint auditorias_competencia_ck check (extract(day from competencia) = 1);
alter table public.auditorias add column status text generated always as
  (case when cancelada_em is null then 'Concluída' else 'Cancelada' end) stored;
create index auditorias_unidade_comp_idx on public.auditorias (unidade_id, competencia, tipo_auditoria) where cancelada_em is null;

insert into public.competencias (unidade_id, competencia)
select distinct unidade_id, competencia from public.auditorias on conflict do nothing;

-- ---------------------------------------------------------------------
-- CRONOGRAMA DE AUDITORIAS
-- ---------------------------------------------------------------------
create table public.cronograma (
  id               integer generated always as identity primary key,
  unidade_id       smallint not null references public.unidades (id),
  competencia      date not null check (extract(day from competencia) = 1),
  ano              smallint generated always as (extract(year from competencia)::smallint) stored,
  mes              smallint generated always as (extract(month from competencia)::smallint) stored,
  setor_id         integer not null,
  classificacao    text not null,
  data_programada  date not null,
  auditor_id       integer not null references public.auditores (id),
  tipo_auditoria   text not null default 'Auditoria do Mês' check (tipo_auditoria = any (public.tipos_auditoria())),
  status           text not null default 'agendada' check (status in ('agendada', 'em_andamento', 'realizada', 'cancelada')),
  data_realizacao  date,
  auditoria_id     uuid unique references public.auditorias (id),
  observacoes      text check (char_length(observacoes) <= 1000),
  reagendamentos   smallint not null default 0,
  criado_em        timestamptz not null default now(),
  atualizado_em    timestamptz not null default now(),
  constraint cronograma_setor_unidade_fk foreign key (setor_id, unidade_id) references public.setores (id, unidade_id),
  constraint cronograma_data_no_mes_ck check (date_trunc('month', data_programada)::date = competencia),
  constraint cronograma_realizada_ck check ((status = 'realizada') = (auditoria_id is not null))
);
create unique index cronograma_setor_mes_uk on public.cronograma (setor_id, competencia, tipo_auditoria) where status <> 'cancelada';
create index cronograma_unidade_comp_idx on public.cronograma (unidade_id, competencia);
create index cronograma_auditor_idx on public.cronograma (auditor_id, competencia);
comment on table public.cronograma is
  'Planejamento mensal das auditorias por unidade. Cada mes tem suas linhas: trocar o auditor de um mes nao altera os anteriores.';

alter table public.auditorias add column cronograma_id integer references public.cronograma (id);

create or replace function public.tg_cronograma_valida()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and old.status = 'realizada' and current_setting('app.sistema', true) is distinct from 'sim'
     and (new.setor_id, new.competencia, new.auditor_id, new.tipo_auditoria, new.data_programada, new.status)
         is distinct from (old.setor_id, old.competencia, old.auditor_id, old.tipo_auditoria, old.data_programada, old.status) then
    raise exception 'Agendamento ja realizado: so as observacoes podem ser alteradas.' using errcode = '23514';
  end if;
  if (select c.status from public.competencias c where c.unidade_id = new.unidade_id and c.competencia = new.competencia) = 'fechada'
     and current_setting('app.sistema', true) is distinct from 'sim' then
    raise exception 'O mes desta unidade esta fechado.' using errcode = '23514';
  end if;
  if tg_op = 'INSERT' or new.auditor_id is distinct from old.auditor_id then
    if not exists (select 1 from public.auditores a join public.auditores_unidades au on au.auditor_id = a.id
                   where a.id = new.auditor_id and a.ativo and au.unidade_id = new.unidade_id) then
      raise exception 'O auditor precisa estar ativo e autorizado nesta unidade.' using errcode = '23514';
    end if;
  end if;
  if tg_op = 'INSERT' or new.setor_id is distinct from old.setor_id then
    select s.classificacao into new.classificacao from public.setores s where s.id = new.setor_id;
  end if;
  if tg_op = 'UPDATE' and new.data_programada is distinct from old.data_programada then
    new.reagendamentos := old.reagendamentos + 1;
  end if;
  new.atualizado_em := now();
  perform public.garantir_competencia(new.unidade_id, new.competencia);
  return new;
end $$;
create trigger cronograma_valida before insert or update on public.cronograma
  for each row execute function public.tg_cronograma_valida();

-- ---------------------------------------------------------------------
-- PENALIZACAO COLETIVA POR UNIDADE
--   ocorrencias: areas da classificacao gatilho que ficaram abaixo da
--                nota minima (causas), por unidade e competencia
--   penalizacoes: desconto aplicado em cada uma das DEMAIS areas
-- ---------------------------------------------------------------------
create table public.penalizacao_ocorrencias (
  id            integer generated always as identity primary key,
  unidade_id    smallint not null references public.unidades (id),
  competencia   date not null,
  parametro_id  integer not null references public.parametros_penalizacao (id),
  setor_id      integer not null references public.setores (id),
  auditoria_id  uuid not null references public.auditorias (id),
  nota          numeric(6,3) not null,
  nota_minima   numeric(5,3) not null,
  calculado_em  timestamptz not null default now(),
  constraint penalizacao_ocorrencias_uk unique (unidade_id, competencia, parametro_id, setor_id)
);
comment on table public.penalizacao_ocorrencias is 'Areas que ficaram abaixo da nota minima e causaram a penalizacao da unidade no mes.';

create table public.penalizacoes (
  id            integer generated always as identity primary key,
  auditoria_id  uuid not null references public.auditorias (id) on delete cascade,
  unidade_id    smallint not null references public.unidades (id),
  competencia   date not null,
  parametro_id  integer not null references public.parametros_penalizacao (id),
  pontos        numeric(5,3) not null,
  calculado_em  timestamptz not null default now(),
  constraint penalizacoes_uk unique (auditoria_id, parametro_id)
);
create index penalizacoes_unidade_comp_idx on public.penalizacoes (unidade_id, competencia);
comment on table public.penalizacoes is 'Desconto aplicado em cada area da unidade (uma vez por regra, nunca multiplicado).';

-- Recalcula uma unidade num mes. Mes fechado nunca e recalculado.
create or replace function public.recalcular_penalizacao_unidade(p_unidade smallint, p_competencia date)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  v_comp date := date_trunc('month', p_competencia)::date;
  v_param record;
begin
  if (select status from public.competencias where unidade_id = p_unidade and competencia = v_comp) = 'fechada' then
    return;
  end if;

  delete from public.penalizacoes where unidade_id = p_unidade and competencia = v_comp;
  delete from public.penalizacao_ocorrencias where unidade_id = p_unidade and competencia = v_comp;

  -- uma regra vigente por classificacao gatilho
  for v_param in
    select distinct on (p.classificacao) p.*
    from public.parametros_penalizacao p
    where p.unidade_id = p_unidade and p.ativo and p.vigencia_inicio <= v_comp
      and (p.vigencia_fim is null or p.vigencia_fim >= v_comp)
    order by p.classificacao, p.vigencia_inicio desc, p.id desc
  loop
    -- causas: ultima Auditoria do Mes de cada area da classificacao abaixo da nota minima
    insert into public.penalizacao_ocorrencias (unidade_id, competencia, parametro_id, setor_id, auditoria_id, nota, nota_minima)
    select p_unidade, v_comp, v_param.id, s.id, ult.id, ult.nota, coalesce(ac.nota_minima, v_param.nota_minima)
    from public.setores s
    left join public.areas_comuns ac on ac.setor_id = s.id
    cross join lateral (
      select a.id, a.nota from public.auditorias a
      where a.setor_id = s.id and a.tipo_auditoria = 'Auditoria do Mês' and a.cancelada_em is null
        and a.competencia = v_comp and a.nota is not null
      order by a.data_auditoria desc, a.criado_em desc limit 1) ult
    where s.unidade_id = p_unidade and s.classificacao = v_param.classificacao
      and (v_param.classificacao <> 'Áreas Comuns' or coalesce(ac.ativo, false))
      and ult.nota < coalesce(ac.nota_minima, v_param.nota_minima);

    -- se houve ao menos uma causa: UMA penalizacao para cada uma das demais areas da unidade
    if found then
      insert into public.penalizacoes (auditoria_id, unidade_id, competencia, parametro_id, pontos)
      select a.id, p_unidade, v_comp, v_param.id, v_param.pontos
      from public.auditorias a
      join public.setores s on s.id = a.setor_id
      where a.unidade_id = p_unidade and a.competencia = v_comp and a.tipo_auditoria = 'Auditoria do Mês'
        and a.cancelada_em is null and s.participa_penalizacao
        and not exists (select 1 from public.penalizacao_ocorrencias o
                        where o.unidade_id = p_unidade and o.competencia = v_comp
                          and o.parametro_id = v_param.id and o.setor_id = a.setor_id);
    end if;
  end loop;

  update public.auditorias a
     set penalizacao = coalesce(x.total, 0),
         nota_final = case when a.nota is null then null else greatest(0, a.nota - coalesce(x.total, 0)) end
  from (select a2.id, (select sum(p.pontos) from public.penalizacoes p where p.auditoria_id = a2.id) as total
        from public.auditorias a2 where a2.unidade_id = p_unidade and a2.competencia = v_comp) x
  where a.id = x.id;
end $$;

-- Recalcula os meses ABERTOS de uma unidade (apos mudar parametros/areas)
create or replace function public.recalcular_meses_abertos(p_unidade smallint)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_comp date;
begin
  for v_comp in select c.competencia from public.competencias c where c.unidade_id = p_unidade and c.status = 'aberta' loop
    perform public.recalcular_penalizacao_unidade(p_unidade, v_comp);
  end loop;
end $$;

create or replace function public.tg_recalcular_por_cadastro()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  perform public.recalcular_meses_abertos(coalesce(new.unidade_id, old.unidade_id));
  return null;
end $$;
create trigger parametros_recalcular after insert or update or delete on public.parametros_penalizacao
  for each row execute function public.tg_recalcular_por_cadastro();
create trigger areas_comuns_recalcular after insert or update on public.areas_comuns
  for each row execute function public.tg_recalcular_por_cadastro();
create trigger setores_recalcular after update of classificacao, participa_penalizacao on public.setores
  for each row execute function public.tg_recalcular_por_cadastro();

-- ---------------------------------------------------------------------
-- FECHAMENTO, REABERTURA E PUBLICACAO
-- ---------------------------------------------------------------------
create or replace function public.fechar_competencia(p_unidade smallint, p_competencia date, p_publicar boolean default true)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_comp date := date_trunc('month', p_competencia)::date;
begin
  if not public.e_admin_unidade(p_unidade) then
    raise exception 'Somente o administrador da unidade pode fechar o mes.' using errcode = '42501';
  end if;
  if public.garantir_competencia(p_unidade, v_comp) = 'fechada' then
    raise exception 'Este mes ja esta fechado.' using errcode = '22023';
  end if;
  perform public.recalcular_penalizacao_unidade(p_unidade, v_comp);
  update public.competencias
     set status = 'fechada', fechada_em = now(), fechada_por = auth.uid(),
         resultados_publicados = resultados_publicados or coalesce(p_publicar, false),
         publicada_em = case when coalesce(p_publicar, false) then coalesce(publicada_em, now()) else publicada_em end
   where unidade_id = p_unidade and competencia = v_comp;
  perform public.registrar_acao('fechou o mes', 'competencias', p_unidade || ':' || v_comp, jsonb_build_object('publicar', p_publicar));
end $$;

create or replace function public.reabrir_competencia(p_unidade smallint, p_competencia date, p_motivo text)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_comp date := date_trunc('month', p_competencia)::date;
begin
  if not public.e_admin() then
    raise exception 'Somente o administrador geral pode reabrir um mes.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_motivo, ''))) < 5 then
    raise exception 'Informe o motivo da reabertura.' using errcode = '22023';
  end if;
  update public.competencias set status = 'aberta', fechada_em = null, fechada_por = null
   where unidade_id = p_unidade and competencia = v_comp and status = 'fechada';
  if not found then raise exception 'Mes nao esta fechado.' using errcode = '22023'; end if;
  perform public.recalcular_penalizacao_unidade(p_unidade, v_comp);
  perform public.registrar_acao('reabriu o mes', 'competencias', p_unidade || ':' || v_comp, jsonb_build_object('motivo', p_motivo));
end $$;

create or replace function public.publicar_resultados(p_unidade smallint, p_competencia date, p_publicar boolean)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_comp date := date_trunc('month', p_competencia)::date;
begin
  if not public.e_admin_unidade(p_unidade) then
    raise exception 'Somente o administrador da unidade pode liberar resultados.' using errcode = '42501';
  end if;
  perform public.garantir_competencia(p_unidade, v_comp);
  update public.competencias
     set resultados_publicados = p_publicar, publicada_em = case when p_publicar then now() else null end
   where unidade_id = p_unidade and competencia = v_comp;
  perform public.registrar_acao(case when p_publicar then 'publicou resultados' else 'retirou publicacao' end,
    'competencias', p_unidade || ':' || v_comp, null);
end $$;

-- Marca o agendamento como "em andamento" quando o auditor abre o formulario
create or replace function public.iniciar_agendamento(p_cronograma integer)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_unid smallint;
begin
  select unidade_id into v_unid from public.cronograma where id = p_cronograma and status = 'agendada';
  if v_unid is null then return; end if;
  if not public.pode_registrar(v_unid) then
    raise exception 'Sem permissao nesta unidade.' using errcode = '42501';
  end if;
  update public.cronograma set status = 'em_andamento' where id = p_cronograma;
end $$;

-- =====================================================================
-- REGISTRAR AUDITORIA (versao com competencia e cronograma)
-- =====================================================================
drop function if exists public.registrar_auditoria(jsonb);
create or replace function public.registrar_auditoria(dados jsonb)
returns table (auditoria_id uuid, numero bigint, unidade text, setor text, tipo_auditoria text,
               auditor text, data_auditoria date, competencia date, competencia_status text,
               nota numeric, penalizacao numeric, nota_final numeric,
               qtd_conforme int, qtd_nao_conforme int, qtd_na int, qtd_imagens int)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id        uuid;
  v_unidade   smallint;
  v_setor     integer;
  v_crono     integer;
  v_comp      date;
  v_checklist text;
  v_tipo      text := btrim(coalesce(dados ->> 'tipo_auditoria', ''));
  v_resp      text := btrim(coalesce(dados ->> 'responsavel', ''));
  v_obs       text := nullif(btrim(coalesce(dados ->> 'observacoes', '')), '');
  v_uid       uuid := auth.uid();
  v_hoje      date := (now() at time zone 'America/Sao_Paulo')::date;
  v_auditor   integer;
  v_c int; v_nc int; v_na int; v_img int;
  v_lista     text;
  v_nota      numeric(6,3);
  v_numero    bigint;
  v_cr        record;
begin
  if v_uid is null then
    raise exception 'Sessao expirada. Entre novamente.' using errcode = '42501';
  end if;
  if jsonb_typeof(dados) is distinct from 'object' or jsonb_typeof(dados -> 'respostas') is distinct from 'array' then
    raise exception 'Dados da auditoria invalidos.' using errcode = '22023';
  end if;
  begin
    v_id      := (dados ->> 'id')::uuid;
    v_unidade := (dados ->> 'unidade_id')::smallint;
    v_setor   := (dados ->> 'setor_id')::integer;
    v_crono   := nullif(dados ->> 'cronograma_id', '')::integer;
  exception when others then
    raise exception 'Identificadores invalidos.' using errcode = '22023';
  end;
  if v_id is null or v_unidade is null or v_setor is null then
    raise exception 'Unidade, setor e identificador sao obrigatorios.' using errcode = '22023';
  end if;
  if not public.pode_registrar(v_unidade) then
    raise exception 'Voce nao tem permissao para registrar auditorias nesta unidade.' using errcode = '42501';
  end if;
  v_auditor := public.meu_auditor();
  if v_auditor is null then
    raise exception 'Seu usuario nao esta vinculado a um auditor ativo. Fale com o administrador do 5S.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.auditores_unidades au where au.auditor_id = v_auditor and au.unidade_id = v_unidade) then
    raise exception 'Seu cadastro de auditor nao esta autorizado nesta unidade.' using errcode = '42501';
  end if;

  select s.checklist into v_checklist
  from public.setores s join public.unidades u on u.id = s.unidade_id
  where s.id = v_setor and s.unidade_id = v_unidade and s.ativo and u.ativo;
  if v_checklist is null then
    raise exception 'Setor nao encontrado nesta unidade ou inativo.' using errcode = '22023';
  end if;
  if v_tipo = '' or not (v_tipo = any (public.tipos_auditoria())) then
    raise exception 'Selecione o Tipo de Auditoria.' using errcode = '22023';
  end if;
  if char_length(v_resp) < 2 then
    raise exception 'O campo Responsavel e obrigatorio.' using errcode = '22023';
  end if;
  if exists (select 1 from public.auditorias a where a.id = v_id) then
    raise exception 'Esta auditoria ja foi enviada.' using errcode = '23505';
  end if;

  -- Agendamento: o informado ou o aberto do mesmo setor/tipo no mes atual
  if v_crono is not null then
    select * into v_cr from public.cronograma c where c.id = v_crono;
    if v_cr.id is null or v_cr.unidade_id <> v_unidade or v_cr.setor_id <> v_setor then
      raise exception 'Agendamento invalido para este setor.' using errcode = '22023';
    end if;
    if v_cr.status in ('realizada', 'cancelada') then
      raise exception 'Este agendamento ja foi realizado ou cancelado.' using errcode = '22023';
    end if;
    if v_cr.tipo_auditoria <> v_tipo then
      raise exception 'O agendamento e de %.', v_cr.tipo_auditoria using errcode = '22023';
    end if;
    v_comp := v_cr.competencia;
  else
    v_comp := date_trunc('month', v_hoje)::date;
    select c.id into v_crono from public.cronograma c
     where c.setor_id = v_setor and c.competencia = v_comp and c.tipo_auditoria = v_tipo
       and c.status in ('agendada', 'em_andamento')
     order by c.data_programada limit 1;
  end if;
  if public.garantir_competencia(v_unidade, v_comp) = 'fechada' then
    raise exception 'O mes %/% desta unidade ja foi fechado.', extract(month from v_comp), extract(year from v_comp) using errcode = '22023';
  end if;

  -- Respostas e imagens
  create temporary table if not exists pg_temp.tmp_resp (pergunta_id integer, resultado text, observacao text, imagens jsonb) on commit drop;
  create temporary table if not exists pg_temp.tmp_img (pergunta_id integer, caminho text, nome_arquivo text, legenda text) on commit drop;
  truncate pg_temp.tmp_resp; truncate pg_temp.tmp_img;
  begin
    insert into pg_temp.tmp_resp
    select (r ->> 'pergunta_id')::integer, upper(btrim(r ->> 'resultado')),
           nullif(btrim(coalesce(r ->> 'observacao', '')), ''),
           case when jsonb_typeof(r -> 'imagens') = 'array' then r -> 'imagens' else '[]'::jsonb end
    from jsonb_array_elements(dados -> 'respostas') r;
    insert into pg_temp.tmp_img
    select t.pergunta_id, btrim(i ->> 'caminho'), left(coalesce(nullif(btrim(i ->> 'nome_arquivo'), ''), 'foto.jpg'), 200),
           nullif(btrim(coalesce(i ->> 'legenda', '')), '')
    from pg_temp.tmp_resp t cross join jsonb_array_elements(t.imagens) i;
  exception when others then
    raise exception 'Respostas em formato invalido.' using errcode = '22023';
  end;

  if exists (select pergunta_id from pg_temp.tmp_resp group by pergunta_id having count(*) > 1) then
    raise exception 'Ha perguntas repetidas no envio.' using errcode = '22023';
  end if;
  if exists (select 1 from pg_temp.tmp_resp t
             left join public.perguntas p on p.id = t.pergunta_id and p.checklist = v_checklist and p.ativo
             where p.id is null) then
    raise exception 'O formulario esta desatualizado. Recarregue a pagina e preencha de novo.' using errcode = '22023';
  end if;
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_lista
  from public.perguntas p
  left join pg_temp.tmp_resp t on t.pergunta_id = p.id and t.resultado in ('C', 'NC', 'NA')
  where p.checklist = v_checklist and p.ativo and t.pergunta_id is null;
  if v_lista is not null then
    raise exception 'Falta responder a(s) pergunta(s) no: %.', v_lista using errcode = '22023';
  end if;
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_lista
  from pg_temp.tmp_resp t join public.perguntas p on p.id = t.pergunta_id
  where t.resultado = 'NC' and t.observacao is null
    and not exists (select 1 from pg_temp.tmp_img i where i.pergunta_id = t.pergunta_id);
  if v_lista is not null then
    raise exception 'Itens Nao conforme sem observacao nem foto: %.', v_lista using errcode = '22023';
  end if;
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_lista
  from (select pergunta_id from pg_temp.tmp_img group by pergunta_id having count(*) > 20) x
  join public.perguntas p on p.id = x.pergunta_id;
  if v_lista is not null then
    raise exception 'Mais de 20 fotos nas perguntas: %.', v_lista using errcode = '22023';
  end if;
  if exists (select caminho from pg_temp.tmp_img group by caminho having count(*) > 1) then
    raise exception 'Foto repetida no envio.' using errcode = '22023';
  end if;
  select string_agg(distinct p.ordem::text, ', ') into v_lista
  from pg_temp.tmp_img i join public.perguntas p on p.id = i.pergunta_id
  where i.caminho is null
     or i.caminho !~ ('^' || v_unidade || '/' || v_id || '/' || i.pergunta_id || '/[0-9a-f-]{36}\.(jpg|webp)$')
     or not exists (select 1 from storage.objects o where o.bucket_id = 'fotos' and o.name = i.caminho);
  if v_lista is not null then
    raise exception 'Foto invalida ou nao enviada nas perguntas: %.', v_lista using errcode = '22023';
  end if;
  if exists (select 1 from pg_temp.tmp_resp where char_length(observacao) > 1000) then
    raise exception 'Observacao de pergunta maior que 1000 caracteres.' using errcode = '22023';
  end if;
  if exists (select 1 from pg_temp.tmp_img where char_length(legenda) > 300) then
    raise exception 'Legenda de foto maior que 300 caracteres.' using errcode = '22023';
  end if;
  if char_length(v_obs) > 2000 then
    raise exception 'Observacoes maiores que 2000 caracteres.' using errcode = '22023';
  end if;

  select count(*) filter (where resultado = 'C'), count(*) filter (where resultado = 'NC'), count(*) filter (where resultado = 'NA')
    into v_c, v_nc, v_na from pg_temp.tmp_resp;
  select count(*) into v_img from pg_temp.tmp_img;
  v_nota := case when v_c + v_nc > 0 then round(v_c::numeric / (v_c + v_nc) * 10, 3) end;

  insert into public.auditorias (
    id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel, data_auditoria, competencia,
    cronograma_id, qtd_conforme, qtd_nao_conforme, qtd_na, nota, penalizacao, nota_final, observacoes)
  values (
    v_id, v_unidade, v_setor, v_checklist, v_tipo, v_uid, v_auditor, v_resp, v_hoje, v_comp,
    v_crono, v_c, v_nc, v_na, v_nota, 0, v_nota, v_obs)
  returning auditorias.numero into v_numero;

  insert into public.respostas (auditoria_id, pergunta_id, resultado, observacao)
  select v_id, t.pergunta_id, t.resultado, t.observacao from pg_temp.tmp_resp t;

  insert into public.imagens (auditoria_id, pergunta_id, setor_id, usuario_id, nome_arquivo, caminho, tamanho_bytes, legenda)
  select v_id, i.pergunta_id, v_setor, v_uid, i.nome_arquivo, i.caminho,
         (select (o.metadata ->> 'size')::integer from storage.objects o where o.bucket_id = 'fotos' and o.name = i.caminho),
         i.legenda
  from pg_temp.tmp_img i;

  if v_crono is not null then
    update public.cronograma set status = 'realizada', data_realizacao = v_hoje, auditoria_id = v_id where id = v_crono;
  end if;

  if v_tipo = 'Auditoria do Mês' then
    perform public.recalcular_penalizacao_unidade(v_unidade, v_comp);
  end if;
  perform public.registrar_acao('registrou auditoria', 'auditorias', v_id::text,
    jsonb_build_object('numero', v_numero, 'setor_id', v_setor, 'tipo', v_tipo, 'cronograma_id', v_crono));

  return query
  select a.id, a.numero, u.nome, s.nome, a.tipo_auditoria, au.nome, a.data_auditoria, a.competencia,
         (select c.status from public.competencias c where c.unidade_id = a.unidade_id and c.competencia = a.competencia),
         a.nota, a.penalizacao, a.nota_final, a.qtd_conforme::int, a.qtd_nao_conforme::int, a.qtd_na::int, v_img
  from public.auditorias a
  join public.unidades u on u.id = a.unidade_id
  join public.setores s on s.id = a.setor_id
  join public.auditores au on au.id = a.auditor_id
  where a.id = v_id;
end $$;

-- Cancelamento: admin da unidade, mes aberto; libera o agendamento e recalcula
create or replace function public.cancelar_auditoria(p_id uuid, p_motivo text)
returns void language plpgsql security definer set search_path = ''
as $$
declare v record;
begin
  select a.unidade_id, a.competencia, a.tipo_auditoria, a.cronograma_id into v
  from public.auditorias a where a.id = p_id and a.cancelada_em is null;
  if v.unidade_id is null then
    raise exception 'Auditoria nao encontrada ou ja cancelada.' using errcode = '22023';
  end if;
  if not public.e_admin_unidade(v.unidade_id) then
    raise exception 'Somente o administrador da unidade pode cancelar auditorias.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_motivo, ''))) < 5 then
    raise exception 'Informe o motivo do cancelamento.' using errcode = '22023';
  end if;
  if (select status from public.competencias where unidade_id = v.unidade_id and competencia = v.competencia) = 'fechada' then
    raise exception 'O mes desta auditoria esta fechado. Peca a reabertura ao administrador geral.' using errcode = '22023';
  end if;
  update public.auditorias
     set cancelada_em = now(),
         cancelada_por = (select coalesce(u.login, u.email, u.nome) from public.usuarios u where u.id = auth.uid()),
         motivo_cancelamento = left(btrim(p_motivo), 500),
         penalizacao = 0, nota_final = nota
   where id = p_id;
  if v.cronograma_id is not null then
    perform set_config('app.sistema', 'sim', true);
    update public.cronograma set status = 'agendada', data_realizacao = null, auditoria_id = null
     where id = v.cronograma_id and auditoria_id = p_id;
    perform set_config('app.sistema', '', true);
  end if;
  perform public.recalcular_penalizacao_unidade(v.unidade_id, v.competencia);
  perform public.registrar_acao('cancelou auditoria', 'auditorias', p_id::text, jsonb_build_object('motivo', p_motivo));
end $$;

-- =====================================================================
-- USUARIOS: administrador local gerencia usuarios da propria unidade
-- =====================================================================
create or replace function public.admin_listar_usuarios()
returns table (id uuid, nome text, login text, email text, perfil text, ativo boolean, trocar_senha boolean,
               unidades smallint[], auditor_id integer, auditor text, ultimo_acesso timestamptz, criado_em timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.e_algum_admin() then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;
  return query
  select u.id, u.nome, u.login, u.email, u.perfil, u.ativo, u.trocar_senha,
         coalesce(array(select uu.unidade_id from public.usuarios_unidades uu where uu.usuario_id = u.id order by 1), '{}'),
         a.id, a.nome, au.last_sign_in_at, u.criado_em
  from public.usuarios u
  left join public.auditores a on a.usuario_id = u.id
  left join auth.users au on au.id = u.id
  where public.e_admin()
     or (u.perfil not in ('admin', 'consulta') and exists (
           select 1 from public.usuarios_unidades uu where uu.usuario_id = u.id and uu.unidade_id = any (public.minhas_unidades())))
  order by u.ativo desc, u.nome;
end $$;

create or replace function public.admin_salvar_usuario(p_id uuid, p_nome text, p_perfil text, p_ativo boolean,
                                                      p_unidades smallint[], p_auditor_id integer)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  v_unid smallint[] := coalesce(p_unidades, '{}');
  v_atual text;
begin
  if not public.e_algum_admin() then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;
  if p_perfil not in ('admin', 'admin_local', 'gestor', 'auditor', 'leitor', 'consulta') then
    raise exception 'Perfil invalido.' using errcode = '22023';
  end if;
  select perfil into v_atual from public.usuarios where id = p_id;
  if v_atual is null then raise exception 'Usuario nao encontrado.' using errcode = '22023'; end if;

  -- Administrador local: so usuarios das suas unidades, sem criar admins nem consulta geral
  if not public.e_admin() then
    if p_perfil in ('admin', 'consulta') or v_atual in ('admin', 'consulta') then
      raise exception 'Somente o administrador geral altera este perfil.' using errcode = '42501';
    end if;
    if exists (select 1 from unnest(v_unid) x where not (x = any (public.minhas_unidades())))
       or exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = p_id
                    and not (uu.unidade_id = any (public.minhas_unidades()))) then
      raise exception 'Voce so administra usuarios das suas unidades.' using errcode = '42501';
    end if;
  end if;

  if p_perfil in ('admin_local', 'gestor', 'auditor', 'leitor') and cardinality(v_unid) = 0 then
    raise exception 'Escolha ao menos uma unidade para este perfil.' using errcode = '22023';
  end if;
  if p_id = auth.uid() and (p_perfil is distinct from v_atual or not p_ativo) then
    raise exception 'Voce nao pode alterar o seu proprio perfil ou se desativar.' using errcode = '22023';
  end if;
  if (p_perfil <> 'admin' or not p_ativo) and v_atual = 'admin'
     and (select count(*) from public.usuarios where perfil = 'admin' and ativo) <= 1 then
    raise exception 'Este e o ultimo administrador geral ativo. Defina outro antes.' using errcode = '22023';
  end if;
  if p_auditor_id is not null and exists (
       select 1 from public.auditores where id = p_auditor_id and usuario_id is not null and usuario_id <> p_id) then
    raise exception 'Este auditor ja esta vinculado a outro usuario.' using errcode = '22023';
  end if;

  update public.usuarios
     set nome = btrim(p_nome), perfil = p_perfil, ativo = p_ativo,
         desativado_em = case when p_ativo then null else coalesce(desativado_em, now()) end
   where id = p_id;
  delete from public.usuarios_unidades
   where usuario_id = p_id and (p_perfil in ('admin', 'consulta') or not (unidade_id = any (v_unid)));
  if p_perfil not in ('admin', 'consulta') then
    insert into public.usuarios_unidades (usuario_id, unidade_id) select p_id, x from unnest(v_unid) x on conflict do nothing;
  end if;
  update public.auditores set usuario_id = null where usuario_id = p_id and id is distinct from p_auditor_id;
  if p_auditor_id is not null then
    update public.auditores set usuario_id = p_id where id = p_auditor_id;
    insert into public.auditores_unidades (auditor_id, unidade_id) select p_auditor_id, x from unnest(v_unid) x on conflict do nothing;
  end if;
end $$;

-- =====================================================================
-- RLS das tabelas novas e ajustes para o administrador local
-- =====================================================================
alter table public.parametros_penalizacao  enable row level security;
alter table public.auditores_unidades      enable row level security;
alter table public.competencias            enable row level security;
alter table public.cronograma              enable row level security;
alter table public.penalizacao_ocorrencias enable row level security;
alter table public.penalizacoes            enable row level security;

revoke all on public.parametros_penalizacao, public.auditores_unidades, public.competencias, public.cronograma,
              public.penalizacao_ocorrencias, public.penalizacoes from anon, authenticated;
grant select on public.parametros_penalizacao, public.auditores_unidades, public.competencias, public.cronograma,
               public.penalizacao_ocorrencias, public.penalizacoes to authenticated;
grant insert, update on public.parametros_penalizacao, public.cronograma to authenticated;
grant insert, delete on public.auditores_unidades to authenticated;

create policy parametros_ler on public.parametros_penalizacao for select to authenticated using (public.pode_consultar(unidade_id));
create policy parametros_inserir on public.parametros_penalizacao for insert to authenticated with check (public.e_admin_unidade(unidade_id));
create policy parametros_alterar on public.parametros_penalizacao for update to authenticated
  using (public.e_admin_unidade(unidade_id)) with check (public.e_admin_unidade(unidade_id));

create policy auditores_unidades_ler on public.auditores_unidades for select to authenticated using (public.meu_papel() <> '');
create policy auditores_unidades_inserir on public.auditores_unidades for insert to authenticated with check (public.e_admin_unidade(unidade_id));
create policy auditores_unidades_excluir on public.auditores_unidades for delete to authenticated using (public.e_admin_unidade(unidade_id));

create policy competencias_ler on public.competencias for select to authenticated using (public.pode_consultar(unidade_id));

create policy cronograma_ler on public.cronograma for select to authenticated using (public.pode_ver_unidade(unidade_id));
create policy cronograma_inserir on public.cronograma for insert to authenticated with check (public.e_admin_unidade(unidade_id));
create policy cronograma_alterar on public.cronograma for update to authenticated
  using (public.e_admin_unidade(unidade_id)) with check (public.e_admin_unidade(unidade_id));

create policy ocorrencias_ler on public.penalizacao_ocorrencias for select to authenticated using (public.pode_ver_unidade(unidade_id));
create policy penalizacoes_ler on public.penalizacoes for select to authenticated using (public.pode_ver_unidade(unidade_id));

-- Cadastros: administrador local mantem os da sua unidade
drop policy if exists setores_admin_inserir on public.setores;
drop policy if exists setores_admin_alterar on public.setores;
create policy setores_admin_inserir on public.setores for insert to authenticated with check (public.e_admin_unidade(unidade_id));
create policy setores_admin_alterar on public.setores for update to authenticated
  using (public.e_admin_unidade(unidade_id)) with check (public.e_admin_unidade(unidade_id));

drop policy if exists areas_comuns_admin_inserir on public.areas_comuns;
drop policy if exists areas_comuns_admin_alterar on public.areas_comuns;
drop policy if exists areas_comuns_ler on public.areas_comuns;
create policy areas_comuns_ler on public.areas_comuns for select to authenticated using (public.pode_consultar(unidade_id));
create policy areas_comuns_admin_inserir on public.areas_comuns for insert to authenticated
  with check (public.e_admin_unidade((select s.unidade_id from public.setores s where s.id = setor_id)));
create policy areas_comuns_admin_alterar on public.areas_comuns for update to authenticated
  using (public.e_admin_unidade(unidade_id)) with check (public.e_admin_unidade(unidade_id));

drop policy if exists auditores_admin_inserir on public.auditores;
drop policy if exists auditores_admin_alterar on public.auditores;
create policy auditores_admin_inserir on public.auditores for insert to authenticated with check (public.e_algum_admin());
create policy auditores_admin_alterar on public.auditores for update to authenticated
  using (public.e_admin() or (public.meu_papel() = 'admin_local' and exists (
           select 1 from public.auditores_unidades au where au.auditor_id = auditores.id and au.unidade_id = any (public.minhas_unidades()))))
  with check (public.e_algum_admin());

drop policy if exists usuarios_ler on public.usuarios;
create policy usuarios_ler on public.usuarios for select to authenticated
  using (id = auth.uid() or public.e_admin()
         or (public.meu_papel() = 'admin_local' and exists (
               select 1 from public.usuarios_unidades uu where uu.usuario_id = usuarios.id and uu.unidade_id = any (public.minhas_unidades()))));
drop policy if exists usuarios_unidades_ler on public.usuarios_unidades;
create policy usuarios_unidades_ler on public.usuarios_unidades for select to authenticated
  using (usuario_id = auth.uid() or public.e_admin() or (public.meu_papel() = 'admin_local' and unidade_id = any (public.minhas_unidades())));

drop policy if exists registro_acoes_ler on public.registro_acoes;
create policy registro_acoes_ler on public.registro_acoes for select to authenticated using (public.e_algum_admin());

-- Funcoes: internas fechadas; as de uso do app liberadas a usuarios logados
revoke execute on function public.recalcular_penalizacao_unidade(smallint, date), public.recalcular_meses_abertos(smallint),
  public.garantir_competencia(smallint, date), public.tg_recalcular_por_cadastro(), public.tg_cronograma_valida(),
  public.tg_areas_comuns_valida(), public.tg_setores_sincroniza_area_comum(), public.tg_unidades_parametro_padrao()
  from public, anon, authenticated;
revoke execute on function public.registrar_auditoria(jsonb), public.cancelar_auditoria(uuid, text),
  public.fechar_competencia(smallint, date, boolean), public.reabrir_competencia(smallint, date, text),
  public.publicar_resultados(smallint, date, boolean), public.iniciar_agendamento(integer),
  public.e_admin_unidade(smallint), public.e_algum_admin(), public.classificacoes_area(),
  public.admin_listar_usuarios(), public.admin_salvar_usuario(uuid, text, text, boolean, smallint[], integer)
  from public, anon;
grant execute on function public.registrar_auditoria(jsonb), public.cancelar_auditoria(uuid, text),
  public.fechar_competencia(smallint, date, boolean), public.reabrir_competencia(smallint, date, text),
  public.publicar_resultados(smallint, date, boolean), public.iniciar_agendamento(integer),
  public.e_admin_unidade(smallint), public.e_algum_admin(), public.classificacoes_area(),
  public.admin_listar_usuarios(), public.admin_salvar_usuario(uuid, text, text, boolean, smallint[], integer)
  to authenticated;

-- Recalcula os meses abertos pela regra coletiva
do $$
declare r record;
begin
  for r in select distinct unidade_id, competencia from public.auditorias loop
    perform public.recalcular_penalizacao_unidade(r.unidade_id, r.competencia);
  end loop;
end $$;

-- =====================================================================
-- VIEWS DE GESTAO (usuarios logados, filtradas por permissao)
-- =====================================================================
create or replace view public.vw_auditorias
with (security_invoker = false, security_barrier = true)
as
select a.id, a.numero,
       a.unidade_id, u.nome as unidade,
       a.setor_id, s.nome as setor, s.classificacao,
       a.checklist,
       (select p.checklist_nome from public.perguntas p where p.checklist = a.checklist order by p.ativo desc, p.id limit 1) as checklist_nome,
       a.tipo_auditoria, a.auditor_id, au.nome as auditor,
       a.responsavel, a.data_auditoria, a.competencia,
       a.competencia as mes,
       extract(year from a.competencia)::int as ano,
       case when extract(month from a.competencia) <= 6 then 1 else 2 end as semestre,
       a.status, a.cronograma_id,
       a.qtd_conforme, a.qtd_nao_conforme, a.qtd_na,
       a.nota, a.penalizacao, a.nota_final,
       c.status as competencia_status, c.resultados_publicados,
       a.criado_em
from public.auditorias a
join public.unidades u on u.id = a.unidade_id
join public.setores s on s.id = a.setor_id
join public.auditores au on au.id = a.auditor_id
left join public.competencias c on c.unidade_id = a.unidade_id and c.competencia = a.competencia
where a.cancelada_em is null and public.pode_consultar(a.unidade_id);

create or replace view public.vw_conformidade_perguntas
with (security_invoker = false, security_barrier = true)
as
select a.unidade_id, u.nome as unidade, a.setor_id, s.nome as setor, s.classificacao,
       a.checklist, a.tipo_auditoria, a.auditor_id, a.competencia, a.competencia as mes,
       p.id as pergunta_id, p.ordem, p.secao, p.texto as pergunta,
       count(*) filter (where r.resultado = 'C')  as qtd_conforme,
       count(*) filter (where r.resultado = 'NC') as qtd_nao_conforme,
       count(*) filter (where r.resultado = 'NA') as qtd_na
from public.respostas r
join public.auditorias a on a.id = r.auditoria_id
join public.perguntas p on p.id = r.pergunta_id
join public.unidades u on u.id = a.unidade_id
join public.setores s on s.id = a.setor_id
where a.cancelada_em is null and public.pode_consultar(a.unidade_id)
group by a.unidade_id, u.nome, a.setor_id, s.nome, s.classificacao, a.checklist, a.tipo_auditoria, a.auditor_id,
         a.competencia, p.id, p.ordem, p.secao, p.texto;

-- Areas penalizadas (nota original e final) com as causas da unidade no mes
create or replace view public.vw_penalizacoes
with (security_invoker = false, security_barrier = true)
as
select pe.id, pe.auditoria_id, a.numero, pe.unidade_id, u.nome as unidade, pe.competencia,
       a.setor_id, s.nome as setor, s.classificacao,
       a.nota as nota_original, pe.pontos, a.nota_final,
       pp.classificacao as classificacao_gatilho, pp.nota_minima as nota_minima_regra,
       (select string_agg(so.nome || ' (' || replace(trim(to_char(o.nota, '990D000')), '.', ',') || ')', ', ' order by o.nota)
          from public.penalizacao_ocorrencias o join public.setores so on so.id = o.setor_id
         where o.unidade_id = pe.unidade_id and o.competencia = pe.competencia and o.parametro_id = pe.parametro_id) as causas,
       c.status as competencia_status
from public.penalizacoes pe
join public.auditorias a on a.id = pe.auditoria_id
join public.setores s on s.id = a.setor_id
join public.unidades u on u.id = pe.unidade_id
join public.parametros_penalizacao pp on pp.id = pe.parametro_id
left join public.competencias c on c.unidade_id = pe.unidade_id and c.competencia = pe.competencia
where a.cancelada_em is null and public.pode_consultar(pe.unidade_id);

-- Areas que causaram penalizacao
create or replace view public.vw_penalizacao_ocorrencias
with (security_invoker = false, security_barrier = true)
as
select o.id, o.unidade_id, u.nome as unidade, o.competencia, o.setor_id, s.nome as setor, s.classificacao,
       o.auditoria_id, a.numero, o.nota, o.nota_minima,
       (select count(*) from public.penalizacoes p where p.unidade_id = o.unidade_id and p.competencia = o.competencia
          and p.parametro_id = o.parametro_id) as areas_penalizadas,
       c.status as competencia_status
from public.penalizacao_ocorrencias o
join public.unidades u on u.id = o.unidade_id
join public.setores s on s.id = o.setor_id
join public.auditorias a on a.id = o.auditoria_id
left join public.competencias c on c.unidade_id = o.unidade_id and c.competencia = o.competencia
where public.pode_consultar(o.unidade_id);

-- Cronograma com situacao calculada (programada, realizada, pendente, atrasada)
create or replace view public.vw_cronograma
with (security_invoker = false, security_barrier = true)
as
select c.id, c.unidade_id, u.nome as unidade, c.competencia, c.ano, c.mes,
       c.setor_id, s.nome as setor, c.classificacao, c.data_programada,
       c.auditor_id, au.nome as auditor, c.tipo_auditoria, c.status,
       case
         when c.status = 'realizada' then 'Realizada'
         when c.status = 'cancelada' then 'Cancelada'
         when c.status = 'em_andamento' then 'Em andamento'
         when c.data_programada < (now() at time zone 'America/Sao_Paulo')::date then 'Atrasada'
         else 'Pendente'
       end as situacao,
       c.data_realizacao, c.auditoria_id, c.observacoes, c.reagendamentos,
       a.nota, a.nota_final
from public.cronograma c
join public.unidades u on u.id = c.unidade_id
join public.setores s on s.id = c.setor_id
join public.auditores au on au.id = c.auditor_id
left join public.auditorias a on a.id = c.auditoria_id
where public.pode_ver_unidade(c.unidade_id);

revoke all on public.vw_auditorias, public.vw_conformidade_perguntas, public.vw_penalizacoes,
              public.vw_penalizacao_ocorrencias, public.vw_cronograma from anon, public;
grant select on public.vw_auditorias, public.vw_conformidade_perguntas, public.vw_penalizacoes,
               public.vw_penalizacao_ocorrencias, public.vw_cronograma to authenticated;

-- =====================================================================
-- PAINEL PUBLICO (sem login, somente leitura)
-- Somente: unidades, setores, classificacao, andamento do programa
-- (Auditoria do Mes), datas e - quando o mes foi PUBLICADO - notas e
-- contagens. Nunca: nomes de pessoas, observacoes, fotos, e-mails.
-- =====================================================================
create or replace view public.vw_publico_unidades
with (security_invoker = false)
as
select u.id, u.nome from public.unidades u where u.ativo;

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
       c.status as competencia_status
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
where s.ativo or a.id is not null or cr.id is not null;

comment on view public.vw_publico_setores is 'Painel publico: andamento por setor e mes. Notas so de meses publicados.';

revoke all on public.vw_publico_unidades, public.vw_publico_setores from public;
grant select on public.vw_publico_unidades, public.vw_publico_setores to anon, authenticated;

-- Novas acoes de cadastro tambem ficam registradas
create trigger registrar_parametros  after insert or update or delete on public.parametros_penalizacao for each row execute function public.tg_registrar_alteracao();
create trigger registrar_cronograma  after insert or update or delete on public.cronograma             for each row execute function public.tg_registrar_alteracao();
create trigger registrar_aud_unid    after insert or update or delete on public.auditores_unidades     for each row execute function public.tg_registrar_alteracao();
