-- =====================================================================
-- 10. PREMIACOES DO PROGRAMA 5S + CONTROLE DE VERSOES
--
-- So acrescenta: nenhuma tabela, funcao ou regra existente e alterada.
--
-- Modalidades (regras do programa, item 21 - Premiacao):
--   trofeu_rotativo           mensal     nao financeira  concorrem as areas com nota >= 8; maior nota fica
--                                                         com o trofeu; empate -> sorteio registrado
--   operacional_mensal        mensal     R$ 50,00        areas produtivas/operacionais com nota 10 no mes
--   administrativa_trimestral trimestral R$ 100,00       nota 10 na auditoria oficial do trimestre E nenhuma
--                                                         area comum abaixo de 8 no ultimo mes do trimestre E
--                                                         autoauditorias mensais (parametro, ver abaixo)
--   suporte_trimestral        trimestral parametrizavel  valor e nota exigida definidos pelo administrador
--
-- Os setores participantes NAO ficam no codigo: o administrador escolhe em
-- configuracao_premiacoes ("Configuracao_Premiacoes"), por unidade.
-- O resultado de cada periodo fica em historico_premiacoes ("Historico_Premiacoes").
-- Periodos fechados (todos os meses fechados no Fechamento do mes) e premiacoes ja
-- validadas nunca sao recalculados.
--
-- Nota considerada: nota FINAL (apos penalizacao) da ultima Auditoria do Mes
-- valida do setor no periodo. Area comum (condicao administrativa): nota ORIGINAL,
-- a mesma usada pela regra de penalizacao coletiva.
-- =====================================================================

-- ---------------------------------------------------------------------
-- MODALIDADES (catalogo das regras; valores padrao editaveis por configuracao)
-- ---------------------------------------------------------------------
create table public.modalidades_premiacao (
  codigo                text primary key,
  nome                  text not null,
  periodicidade         text not null check (periodicidade in ('mensal', 'trimestral')),
  tipo_premio           text not null check (tipo_premio in ('financeiro', 'trofeu')),
  valor_padrao          numeric(10,2) check (valor_padrao >= 0),
  nota_minima_padrao    numeric(5,3) check (nota_minima_padrao between 0 and 10),
  nota_exigida_padrao   numeric(5,3) check (nota_exigida_padrao between 0 and 10),
  exige_autoauditorias_padrao boolean not null default false,
  descricao             text not null,
  rotulo_nota_minima    text,
  rotulo_nota_exigida   text,
  ordem                 smallint not null
);
comment on table public.modalidades_premiacao is 'Modalidades de premiacao do Programa 5S e seus valores padrao.';

insert into public.modalidades_premiacao
  (codigo, nome, periodicidade, tipo_premio, valor_padrao, nota_minima_padrao, nota_exigida_padrao, exige_autoauditorias_padrao, descricao, rotulo_nota_minima, rotulo_nota_exigida, ordem)
values
  ('trofeu_rotativo', 'Troféu Rotativo 5S', 'mensal', 'trofeu', null, 8, null, false,
   'Concorrem as áreas que no mês atingirem no mínimo a nota mínima. A maior nota fica com a tutela mensal do troféu. Havendo empate, é feito sorteio entre as áreas empatadas.',
   'Nota mínima para concorrer', null, 1),
  ('operacional_mensal', 'Mensal · Áreas produtivas/operacionais', 'mensal', 'financeiro', 50.00, null, 10, false,
   'Recebem as áreas produtivas/operacionais que no mês de análise atingirem a nota exigida.',
   null, 'Nota exigida no mês', 2),
  ('administrativa_trimestral', 'Trimestral · Áreas administrativas', 'trimestral', 'financeiro', 100.00, 8, 10, true,
   'Recebem as áreas administrativas que na auditoria oficial do trimestre atingirem a nota exigida, desde que não haja área comum abaixo da nota mínima no último mês do trimestre e que a área tenha feito as autoauditorias mensais.',
   'Nota mínima das áreas comuns (último mês)', 'Nota exigida na auditoria oficial', 3),
  ('suporte_trimestral', 'Trimestral · Áreas de suporte', 'trimestral', 'financeiro', null, null, null, false,
   'Regra a confirmar: valor e nota exigida são definidos pelo administrador em cada participação. Não segue automaticamente a regra das áreas administrativas.',
   null, 'Nota exigida na auditoria oficial', 4);

-- ---------------------------------------------------------------------
-- CONFIGURACAO_PREMIACOES: setores participantes por unidade e modalidade
-- ---------------------------------------------------------------------
create table public.configuracao_premiacoes (
  id                    integer generated always as identity primary key,
  unidade_id            smallint not null references public.unidades (id),
  setor_id              integer not null,
  classificacao         text not null,
  modalidade            text not null references public.modalidades_premiacao (codigo),
  periodicidade         text not null,
  valor                 numeric(10,2) check (valor >= 0),
  nota_minima           numeric(5,3) check (nota_minima between 0 and 10),
  nota_exigida          numeric(5,3) check (nota_exigida between 0 and 10),
  exige_autoauditorias  boolean not null,             -- sem valor: usa o padrao da modalidade
  ativo                 boolean not null default true,
  vigencia_inicio       date not null check (extract(day from vigencia_inicio) = 1),
  vigencia_fim          date check (vigencia_fim is null or extract(day from vigencia_fim) = 1),
  observacoes           text check (char_length(observacoes) <= 500),
  criado_em             timestamptz not null default now(),
  criado_por            uuid references public.usuarios (id),
  atualizado_em         timestamptz not null default now(),
  constraint configuracao_premiacoes_setor_fk foreign key (setor_id, unidade_id) references public.setores (id, unidade_id),
  constraint configuracao_premiacoes_vigencia_ck check (vigencia_fim is null or vigencia_fim >= vigencia_inicio)
);
create unique index configuracao_premiacoes_vigente_uk on public.configuracao_premiacoes (setor_id, modalidade)
  where ativo and vigencia_fim is null;
create index configuracao_premiacoes_unidade_idx on public.configuracao_premiacoes (unidade_id, modalidade);
comment on table public.configuracao_premiacoes is
  'Configuracao_Premiacoes: setores participantes de cada modalidade, por unidade. vigencia_fim = ultimo mes em que participa (inclusive).';

create or replace function public.tg_configuracao_premiacoes_valida()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare m public.modalidades_premiacao;
begin
  select * into m from public.modalidades_premiacao where codigo = new.modalidade;
  select s.classificacao into new.classificacao from public.setores s where s.id = new.setor_id;
  new.periodicidade := m.periodicidade;
  if tg_op = 'INSERT' then
    new.valor := coalesce(new.valor, m.valor_padrao);
    new.nota_minima := coalesce(new.nota_minima, m.nota_minima_padrao);
    new.nota_exigida := coalesce(new.nota_exigida, m.nota_exigida_padrao);
    new.criado_por := coalesce(new.criado_por, public.usuario_atual());
    new.exige_autoauditorias := coalesce(new.exige_autoauditorias, m.exige_autoauditorias_padrao);
  end if;
  if m.tipo_premio = 'trofeu' then new.valor := null; end if;
  if m.periodicidade = 'trimestral' and extract(month from new.vigencia_inicio)::int % 3 <> 1 then
    -- trimestral comeca no primeiro mes de um trimestre
    new.vigencia_inicio := make_date(extract(year from new.vigencia_inicio)::int, ((extract(month from new.vigencia_inicio)::int - 1) / 3) * 3 + 1, 1);
  end if;
  new.atualizado_em := now();
  return new;
end $$;
create trigger configuracao_premiacoes_valida before insert or update on public.configuracao_premiacoes
  for each row execute function public.tg_configuracao_premiacoes_valida();

-- ---------------------------------------------------------------------
-- HISTORICO_PREMIACOES: resultado de cada setor participante em cada periodo
-- ---------------------------------------------------------------------
create table public.historico_premiacoes (
  id                      bigint generated always as identity primary key,
  unidade_id              smallint not null references public.unidades (id),
  setor_id                integer not null references public.setores (id),
  configuracao_id         integer references public.configuracao_premiacoes (id) on delete set null,
  modalidade              text not null references public.modalidades_premiacao (codigo),
  periodicidade           text not null check (periodicidade in ('mensal', 'trimestral')),
  competencia             date not null check (extract(day from competencia) = 1),
  periodo_fim             date not null check (extract(day from periodo_fim) = 1),
  auditoria_id            uuid references public.auditorias (id),
  nota                    numeric(6,3),
  criterios_atendidos     text[] not null default '{}',
  criterios_nao_atendidos text[] not null default '{}',
  criterios_pendentes     text[] not null default '{}',
  valor                   numeric(10,2),
  status                  text not null default 'aguardando_avaliacao' check (status in
                            ('aguardando_avaliacao', 'elegivel', 'nao_elegivel', 'aprovada', 'pagamento_pendente', 'pago')),
  apurado_em              timestamptz not null default now(),
  validado_por            uuid references public.usuarios (id),
  validado_em             timestamptz,
  pago_em                 date,
  pagamento_registrado_por uuid references public.usuarios (id),
  observacoes             text check (char_length(observacoes) <= 1000),
  constraint historico_premiacoes_uk unique (setor_id, modalidade, competencia),
  constraint historico_premiacoes_pago_ck check (status <> 'pago' or pago_em is not null)
);
create index historico_premiacoes_unidade_idx on public.historico_premiacoes (unidade_id, competencia);
comment on table public.historico_premiacoes is
  'Historico_Premiacoes: apuracao de cada setor participante por periodo (mes ou trimestre). Preservado mesmo que o setor saia da modalidade.';

-- ---------------------------------------------------------------------
-- SORTEIOS DO TROFEU (empate na maior nota)
-- ---------------------------------------------------------------------
create table public.sorteios_premiacao (
  id                  integer generated always as identity primary key,
  unidade_id          smallint not null references public.unidades (id),
  competencia         date not null check (extract(day from competencia) = 1),
  modalidade          text not null default 'trofeu_rotativo' references public.modalidades_premiacao (codigo),
  participantes       integer[] not null check (cardinality(participantes) >= 2),
  nota_empate         numeric(6,3) not null,
  vencedor_setor_id   integer not null references public.setores (id),
  metodo              text not null check (metodo in ('eletronico', 'manual')),
  realizado_em        timestamptz not null default now(),
  realizado_por       uuid references public.usuarios (id),
  observacoes         text check (char_length(observacoes) <= 500),
  constraint sorteios_vencedor_ck check (vencedor_setor_id = any (participantes))
);
create index sorteios_premiacao_idx on public.sorteios_premiacao (unidade_id, competencia, modalidade, realizado_em desc);
comment on table public.sorteios_premiacao is 'Sorteios de desempate do Trofeu Rotativo: data, participantes, resultado e responsavel.';

-- ---------------------------------------------------------------------
-- FUNCOES DE APOIO
-- ---------------------------------------------------------------------
-- Numero em texto no padrao brasileiro (10 -> 10; 9.5 -> 9,5)
create or replace function public.fmt_num(p numeric)
returns text language sql immutable set search_path = ''
as $$ select replace(rtrim(rtrim(to_char(p, 'FM9990.000'), '0'), '.'), '.', ',') $$;

-- Todos os meses do periodo estao fechados na unidade?
create or replace function public.periodo_fechado(p_unidade smallint, p_de date, p_ate date)
returns boolean language sql stable set search_path = ''
as $$
  select not exists (
    select 1 from generate_series(p_de, p_ate, interval '1 month') g(m)
    where not exists (select 1 from public.competencias c
                      where c.unidade_id = p_unidade and c.competencia = g.m::date and c.status = 'fechada'))
$$;

-- Ultima Auditoria do Mes valida do setor no periodo
create or replace function public.auditoria_oficial(p_setor integer, p_de date, p_ate date)
returns table (auditoria_id uuid, nota numeric, nota_final numeric)
language sql stable set search_path = ''
as $$
  select a.id, a.nota, a.nota_final from public.auditorias a
  where a.setor_id = p_setor and a.tipo_auditoria = 'Auditoria do Mês' and a.cancelada_em is null
    and a.competencia between p_de and p_ate and a.nota_final is not null
  order by a.competencia desc, a.data_auditoria desc, a.criado_em desc limit 1
$$;

-- Grava o resultado de um setor num periodo (nunca mexe em validado/fechado)
create or replace function public.gravar_premiacao(
  p_unidade smallint, p_setor integer, p_config integer, p_modalidade text, p_period text, p_de date, p_ate date,
  p_auditoria uuid, p_nota numeric, p_ok text[], p_falhou text[], p_pendente text[], p_valor numeric, p_status text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.historico_premiacoes as h
    (unidade_id, setor_id, configuracao_id, modalidade, periodicidade, competencia, periodo_fim, auditoria_id, nota,
     criterios_atendidos, criterios_nao_atendidos, criterios_pendentes, valor, status, apurado_em)
  values (p_unidade, p_setor, p_config, p_modalidade, p_period, p_de, p_ate, p_auditoria, p_nota,
          coalesce(p_ok, '{}'), coalesce(p_falhou, '{}'), coalesce(p_pendente, '{}'), p_valor, p_status, now())
  on conflict (setor_id, modalidade, competencia) do update
     set configuracao_id = excluded.configuracao_id, auditoria_id = excluded.auditoria_id, nota = excluded.nota,
         criterios_atendidos = excluded.criterios_atendidos, criterios_nao_atendidos = excluded.criterios_nao_atendidos,
         criterios_pendentes = excluded.criterios_pendentes, valor = excluded.valor, status = excluded.status, apurado_em = now()
   where h.validado_em is null and h.status not in ('aprovada', 'pagamento_pendente', 'pago');
end $$;

-- Apura UMA unidade num periodo (mes ou trimestre) para uma modalidade.
-- Periodo fechado com resultado ja gravado nao e recalculado.
create or replace function public.apurar_periodo(p_unidade smallint, p_modalidade text, p_de date, p_forcar boolean default false)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  m       public.modalidades_premiacao;
  v_ate   date;
  v_hoje  date := date_trunc('month', now() at time zone 'America/Sao_Paulo')::date;
  v_fech  boolean;
  cfg     record;
  of      record;
  v_ok text[]; v_falhou text[]; v_pend text[];
  v_status text;
  v_max   numeric;
  v_vencedores integer[];
  v_sorteio_venc integer;
  v_mes   date;
  v_min_comum numeric;
  v_comum_pend boolean;
begin
  select * into m from public.modalidades_premiacao where codigo = p_modalidade;
  v_ate := case when m.periodicidade = 'mensal' then p_de else (p_de + interval '2 months')::date end;
  if p_de > v_hoje then return; end if;                       -- periodo ainda nao comecou
  v_fech := public.periodo_fechado(p_unidade, p_de, v_ate);
  if v_fech and not p_forcar and exists (select 1 from public.historico_premiacoes h
                        where h.unidade_id = p_unidade and h.modalidade = p_modalidade and h.competencia = p_de) then
    return;                                                    -- periodo fechado: congelado
  end if;

  -- Participantes do periodo (configuracao vigente no ultimo mes do periodo)
  if to_regclass('pg_temp.tmp_part') is null then
    create temporary table tmp_part (config_id integer, setor_id integer, valor numeric, nota_minima numeric,
      nota_exigida numeric, exige_auto boolean, auditoria_id uuid, nota numeric, nota_final numeric) on commit drop;
  end if;
  truncate pg_temp.tmp_part;
  insert into pg_temp.tmp_part
  select c.id, c.setor_id, c.valor, c.nota_minima, c.nota_exigida, c.exige_autoauditorias, o.auditoria_id, o.nota, o.nota_final
  from public.configuracao_premiacoes c
  left join lateral public.auditoria_oficial(c.setor_id, p_de, v_ate) o on true
  where c.unidade_id = p_unidade and c.modalidade = p_modalidade and c.ativo
    and c.vigencia_inicio <= v_ate and (c.vigencia_fim is null or c.vigencia_fim >= v_ate);

  -- Quem saiu da modalidade deixa de aparecer nos periodos abertos (o validado fica)
  delete from public.historico_premiacoes h
   where h.unidade_id = p_unidade and h.modalidade = p_modalidade and h.competencia = p_de
     and h.validado_em is null and h.status not in ('aprovada', 'pagamento_pendente', 'pago')
     and not exists (select 1 from pg_temp.tmp_part t where t.setor_id = h.setor_id);

  -- ------------------------------------------------------------- TROFEU
  if m.tipo_premio = 'trofeu' then
    select max(t.nota_final) into v_max from pg_temp.tmp_part t where t.nota_final >= coalesce(t.nota_minima, 8);
    select array_agg(t.setor_id order by t.setor_id) into v_vencedores
      from pg_temp.tmp_part t where v_max is not null and t.nota_final = v_max and t.nota_final >= coalesce(t.nota_minima, 8);
    v_sorteio_venc := null;
    if cardinality(v_vencedores) > 1 then
      select s.vencedor_setor_id into v_sorteio_venc from public.sorteios_premiacao s
       where s.unidade_id = p_unidade and s.competencia = p_de and s.modalidade = p_modalidade
         and (select array_agg(x order by x) from unnest(s.participantes) x) = v_vencedores
       order by s.realizado_em desc limit 1;
    end if;
    for cfg in select * from pg_temp.tmp_part loop
      v_ok := '{}'; v_falhou := '{}'; v_pend := '{}';
      if cfg.nota_final is null then
        if v_fech then v_falhou := array['Sem Auditoria do Mês no período']; v_status := 'nao_elegivel';
        else v_pend := array['Aguardando a Auditoria do Mês']; v_status := 'aguardando_avaliacao'; end if;
      elsif cfg.nota_final < coalesce(cfg.nota_minima, 8) then
        v_falhou := array[format('Nota abaixo de %s', public.fmt_num(coalesce(cfg.nota_minima, 8)))]; v_status := 'nao_elegivel';
      else
        v_ok := array[format('Nota igual ou acima de %s', public.fmt_num(coalesce(cfg.nota_minima, 8)))];
        if not (cfg.setor_id = any (v_vencedores)) then
          v_falhou := array['Não obteve a maior nota do mês']; v_status := 'nao_elegivel';
        elsif cardinality(v_vencedores) = 1 then
          v_ok := v_ok || 'Maior nota do mês'::text; v_status := 'elegivel';
        elsif v_sorteio_venc is null then
          v_pend := array[format('Empate na maior nota entre %s áreas: aguardando sorteio', cardinality(v_vencedores))]; v_status := 'aguardando_avaliacao';
        elsif v_sorteio_venc = cfg.setor_id then
          v_ok := v_ok || 'Empate na maior nota: vencedor do sorteio'::text; v_status := 'elegivel';
        else
          v_falhou := array['Empate na maior nota: não sorteado']; v_status := 'nao_elegivel';
        end if;
        if not v_fech and v_status = 'elegivel' then v_pend := array['Resultado provisório até o fechamento do mês']; end if;
      end if;
      perform public.gravar_premiacao(p_unidade, cfg.setor_id, cfg.config_id, p_modalidade, m.periodicidade, p_de, v_ate,
        cfg.auditoria_id, cfg.nota_final, v_ok, v_falhou, v_pend, null, v_status);
    end loop;
    return;
  end if;

  -- ------------------------------------------------------- FINANCEIRAS
  for cfg in select * from pg_temp.tmp_part loop
    v_ok := '{}'; v_falhou := '{}'; v_pend := '{}';

    -- 1. Nota exigida na auditoria oficial do periodo
    if cfg.nota_exigida is null then
      v_pend := v_pend || 'Critério de nota ainda não definido para esta modalidade'::text;
    elsif cfg.nota_final is null then
      if v_fech then v_falhou := v_falhou || 'Sem Auditoria do Mês no período'::text;
      else v_pend := v_pend || 'Aguardando a Auditoria do Mês'::text; end if;
    elsif cfg.nota_final >= cfg.nota_exigida then
      v_ok := v_ok || format('Nota %s (exigida %s)', public.fmt_num(cfg.nota_final), public.fmt_num(cfg.nota_exigida));
    else
      v_falhou := v_falhou || format('Nota %s abaixo da exigida (%s)', public.fmt_num(cfg.nota_final), public.fmt_num(cfg.nota_exigida));
    end if;

    if p_modalidade = 'administrativa_trimestral' then
      -- 2. Nenhuma area comum abaixo da nota minima no ultimo mes do trimestre (nota original)
      v_min_comum := coalesce(cfg.nota_minima, 8);
      if exists (select 1 from public.setores s
                 join public.areas_comuns ac on ac.setor_id = s.id and ac.ativo
                 cross join lateral public.auditoria_oficial(s.id, v_ate, v_ate) o
                 where s.unidade_id = p_unidade and s.classificacao = 'Áreas Comuns' and o.nota < v_min_comum) then
        v_falhou := v_falhou || format('Área comum abaixo de %s no último mês do trimestre', public.fmt_num(v_min_comum));
      else
        v_comum_pend := not public.periodo_fechado(p_unidade, v_ate, v_ate);
        if v_comum_pend then v_pend := v_pend || 'Áreas comuns do último mês ainda em apuração'::text;
        else v_ok := v_ok || format('Nenhuma área comum abaixo de %s no último mês', public.fmt_num(v_min_comum)); end if;
      end if;

      -- 3. Autoauditorias mensais (pelo menos uma Auto Auditoria em cada mes do trimestre)
      if cfg.exige_auto then
        for v_mes in select g::date from generate_series(p_de, v_ate, interval '1 month') g loop
          if exists (select 1 from public.auditorias a where a.setor_id = cfg.setor_id and a.tipo_auditoria = 'Auto Auditoria'
                       and a.cancelada_em is null and a.competencia = v_mes) then
            v_ok := v_ok || format('Auto Auditoria de %s realizada', to_char(v_mes, 'MM/YYYY'));
          elsif public.periodo_fechado(p_unidade, v_mes, v_mes) then
            v_falhou := v_falhou || format('Sem Auto Auditoria em %s', to_char(v_mes, 'MM/YYYY'));
          else
            v_pend := v_pend || format('Auto Auditoria de %s ainda não registrada', to_char(v_mes, 'MM/YYYY'));
          end if;
        end loop;
      end if;
    end if;

    v_status := case when cardinality(v_falhou) > 0 then 'nao_elegivel'
                     when cardinality(v_pend) > 0 then 'aguardando_avaliacao'
                     else 'elegivel' end;
    perform public.gravar_premiacao(p_unidade, cfg.setor_id, cfg.config_id, p_modalidade, m.periodicidade, p_de, v_ate,
      cfg.auditoria_id, cfg.nota_final, v_ok, v_falhou, v_pend, cfg.valor, v_status);
  end loop;
end $$;

-- Apura todas as modalidades de uma unidade num ano (meses e trimestres ja iniciados)
create or replace function public.apurar_premiacoes(p_unidade smallint, p_ano integer)
returns integer language plpgsql security definer set search_path = ''
as $$
declare mo record; v_m integer; n integer := 0;
begin
  if not public.e_admin_unidade(p_unidade) then
    raise exception 'Somente o administrador da unidade apura premiações.' using errcode = '42501';
  end if;
  if p_ano not between 2020 and 2100 then raise exception 'Ano inválido.' using errcode = '22023'; end if;
  for mo in select * from public.modalidades_premiacao loop
    for v_m in select x from generate_series(1, 12, case when mo.periodicidade = 'mensal' then 1 else 3 end) x loop
      perform public.apurar_periodo(p_unidade, mo.codigo, make_date(p_ano, v_m, 1));
      n := n + 1;
    end loop;
  end loop;
  return n;
end $$;

-- Sorteio de desempate do trofeu: eletronico (servidor) ou registro de sorteio presencial
create or replace function public.registrar_sorteio_trofeu(p_unidade smallint, p_competencia date, p_metodo text,
                                                           p_vencedor integer default null, p_observacoes text default null)
returns integer language plpgsql security definer set search_path = ''
as $$
declare
  v_comp date := date_trunc('month', p_competencia)::date;
  v_part integer[];
  v_nota numeric;
  v_venc integer;
begin
  if not public.e_admin_unidade(p_unidade) then
    raise exception 'Somente o administrador da unidade registra o sorteio.' using errcode = '42501';
  end if;
  if p_metodo not in ('eletronico', 'manual') then raise exception 'Método inválido.' using errcode = '22023'; end if;
  perform public.apurar_periodo(p_unidade, 'trofeu_rotativo', v_comp);
  select array_agg(h.setor_id order by h.setor_id), max(h.nota) into v_part, v_nota
    from public.historico_premiacoes h
   where h.unidade_id = p_unidade and h.modalidade = 'trofeu_rotativo' and h.competencia = v_comp
     and h.status = 'aguardando_avaliacao' and h.criterios_pendentes[1] like 'Empate na maior nota%';
  if coalesce(cardinality(v_part), 0) < 2 then
    raise exception 'Não há empate pendente de sorteio neste mês.' using errcode = '22023';
  end if;
  if p_metodo = 'manual' then
    if p_vencedor is null or not (p_vencedor = any (v_part)) then
      raise exception 'Escolha a área sorteada entre as empatadas.' using errcode = '22023';
    end if;
    v_venc := p_vencedor;
  else
    select x into v_venc from unnest(v_part) x order by gen_random_uuid() limit 1;
  end if;
  insert into public.sorteios_premiacao (unidade_id, competencia, participantes, nota_empate, vencedor_setor_id, metodo, realizado_por, observacoes)
  values (p_unidade, v_comp, v_part, v_nota, v_venc, p_metodo, public.usuario_atual(), nullif(btrim(coalesce(p_observacoes, '')), ''));
  perform public.apurar_periodo(p_unidade, 'trofeu_rotativo', v_comp, true);
  perform public.registrar_acao('registrou sorteio do troféu', 'sorteios_premiacao', p_unidade || ':' || v_comp,
    jsonb_build_object('participantes', v_part, 'vencedor', v_venc, 'metodo', p_metodo));
  return v_venc;
end $$;

-- Validacao e pagamento
--   aprovar    elegivel -> aprovada (trofeu) / pagamento_pendente (financeira). Exige periodo fechado.
--   pagar      pagamento_pendente -> pago (data do pagamento)
--   reabrir    volta para apuracao (somente administrador geral)
--   observacao so grava a observacao
create or replace function public.atualizar_premiacao(p_id bigint, p_acao text, p_data date default null, p_observacoes text default null)
returns void language plpgsql security definer set search_path = ''
as $$
declare h public.historico_premiacoes; m public.modalidades_premiacao;
begin
  select * into h from public.historico_premiacoes where id = p_id;
  if h.id is null then raise exception 'Premiação não encontrada.' using errcode = '22023'; end if;
  if not public.e_admin_unidade(h.unidade_id) then
    raise exception 'Somente o administrador da unidade valida premiações.' using errcode = '42501';
  end if;
  select * into m from public.modalidades_premiacao where codigo = h.modalidade;
  if p_acao = 'aprovar' then
    if h.status <> 'elegivel' then raise exception 'Só premiações elegíveis podem ser aprovadas.' using errcode = '22023'; end if;
    if not public.periodo_fechado(h.unidade_id, h.competencia, h.periodo_fim) then
      raise exception 'Feche o(s) mês(es) do período no Fechamento do mês antes de aprovar.' using errcode = '22023';
    end if;
    if m.tipo_premio = 'financeiro' and h.valor is null then
      raise exception 'Defina o valor da premiação na configuração antes de aprovar.' using errcode = '22023';
    end if;
    update public.historico_premiacoes
       set status = case when m.tipo_premio = 'trofeu' then 'aprovada' else 'pagamento_pendente' end,
           validado_por = public.usuario_atual(), validado_em = now(),
           observacoes = coalesce(nullif(btrim(coalesce(p_observacoes, '')), ''), observacoes)
     where id = p_id;
  elsif p_acao = 'pagar' then
    if h.status <> 'pagamento_pendente' then raise exception 'Só premiações aprovadas e pendentes de pagamento podem ser pagas.' using errcode = '22023'; end if;
    update public.historico_premiacoes
       set status = 'pago', pago_em = coalesce(p_data, (now() at time zone 'America/Sao_Paulo')::date), pagamento_registrado_por = public.usuario_atual(),
           observacoes = coalesce(nullif(btrim(coalesce(p_observacoes, '')), ''), observacoes)
     where id = p_id;
  elsif p_acao = 'reabrir' then
    if not public.e_admin() then raise exception 'Somente o administrador geral reabre uma premiação.' using errcode = '42501'; end if;
    if char_length(btrim(coalesce(p_observacoes, ''))) < 5 then raise exception 'Informe o motivo da reabertura.' using errcode = '22023'; end if;
    update public.historico_premiacoes
       set status = 'aguardando_avaliacao', validado_por = null, validado_em = null, pago_em = null, pagamento_registrado_por = null,
           observacoes = btrim(p_observacoes)
     where id = p_id;
    perform public.apurar_periodo(h.unidade_id, h.modalidade, h.competencia, true);   -- recalcula so o que nao esta validado
    update public.historico_premiacoes set observacoes = 'Reaberta: ' || btrim(p_observacoes) where id = p_id;
  elsif p_acao = 'observacao' then
    update public.historico_premiacoes set observacoes = nullif(btrim(coalesce(p_observacoes, '')), '') where id = p_id;
  else
    raise exception 'Ação inválida.' using errcode = '22023';
  end if;
  perform public.registrar_acao(p_acao || ' premiação', 'historico_premiacoes', p_id::text,
    jsonb_build_object('data', p_data, 'observacoes', p_observacoes));
end $$;

-- ---------------------------------------------------------------------
-- VIEWS
-- ---------------------------------------------------------------------
create or replace view public.vw_premiacoes
with (security_invoker = false, security_barrier = true)
as
select h.id, h.unidade_id, u.nome as unidade, h.setor_id, s.nome as setor, s.classificacao,
       h.modalidade, mo.nome as modalidade_nome, mo.tipo_premio, h.periodicidade,
       h.competencia, h.periodo_fim, extract(year from h.competencia)::int as ano,
       extract(month from h.competencia)::int as mes, ((extract(month from h.competencia)::int - 1) / 3 + 1) as trimestre,
       h.auditoria_id, a.numero as auditoria_numero, h.nota,
       h.criterios_atendidos, h.criterios_nao_atendidos, h.criterios_pendentes,
       h.valor, h.status, h.apurado_em, h.validado_em, vu.nome as validado_por, h.pago_em, h.observacoes,
       public.periodo_fechado(h.unidade_id, h.competencia, h.periodo_fim) as periodo_fechado
from public.historico_premiacoes h
join public.unidades u on u.id = h.unidade_id
join public.setores s on s.id = h.setor_id
join public.modalidades_premiacao mo on mo.codigo = h.modalidade
left join public.auditorias a on a.id = h.auditoria_id
left join public.usuarios vu on vu.id = h.validado_por
where public.pode_consultar(h.unidade_id);

create or replace view public.vw_configuracao_premiacoes
with (security_invoker = false, security_barrier = true)
as
select c.id, c.unidade_id, u.nome as unidade, c.setor_id, s.nome as setor, s.classificacao as classificacao_atual, c.classificacao,
       c.modalidade, mo.nome as modalidade_nome, mo.tipo_premio, c.periodicidade, c.valor, c.nota_minima, c.nota_exigida,
       c.exige_autoauditorias, c.ativo, c.vigencia_inicio, c.vigencia_fim, c.observacoes, c.criado_em, c.atualizado_em,
       (c.ativo and c.vigencia_inicio <= date_trunc('month', now() at time zone 'America/Sao_Paulo')::date
        and (c.vigencia_fim is null or c.vigencia_fim >= date_trunc('month', now() at time zone 'America/Sao_Paulo')::date)) as vigente
from public.configuracao_premiacoes c
join public.unidades u on u.id = c.unidade_id
join public.setores s on s.id = c.setor_id
join public.modalidades_premiacao mo on mo.codigo = c.modalidade
where public.pode_consultar(c.unidade_id);

create or replace view public.vw_sorteios_premiacao
with (security_invoker = false, security_barrier = true)
as
select so.id, so.unidade_id, u.nome as unidade, so.competencia, so.modalidade, so.nota_empate, so.metodo,
       so.vencedor_setor_id, sv.nome as vencedor,
       (select string_agg(s.nome, ', ' order by s.nome) from public.setores s where s.id = any (so.participantes)) as participantes,
       cardinality(so.participantes) as qtd_participantes,
       so.realizado_em, ru.nome as realizado_por, so.observacoes
from public.sorteios_premiacao so
join public.unidades u on u.id = so.unidade_id
join public.setores sv on sv.id = so.vencedor_setor_id
left join public.usuarios ru on ru.id = so.realizado_por
where public.pode_consultar(so.unidade_id);

-- ---------------------------------------------------------------------
-- CONTROLE DE VERSOES
-- ---------------------------------------------------------------------
create table public.versoes_sistema (
  versao        text primary key check (versao ~ '^[0-9]+\.[0-9]+\.[0-9]+$'),
  lancada_em    date not null,
  descricao     text not null,
  migration     text,
  registrada_em timestamptz not null default now()
);
comment on table public.versoes_sistema is 'Versoes do aplicativo/banco aplicadas neste ambiente (a ultima e a atual).';

insert into public.versoes_sistema (versao, lancada_em, descricao, migration) values
  ('1.0.0', date '2026-12-18', 'Versão estável: auditorias com fotos, cadastros dinâmicos, cronograma, penalização coletiva, painel público e relatórios.', '20261218000007'),
  ('1.1.0', date '2026-12-21', 'Banco de dados modular: camadas de dados, arquivos e autenticação; recursos do provedor isolados.', '20261218000008'),
  ('1.2.0', date '2026-12-21', 'Backup automático mensal (.dump, .sql e fotos) com teste de restauração e histórico.', '20261221000009'),
  ('1.3.0', date '2026-12-22', 'Filtro trimestral em Relatórios e Gestão, gráfico de auditorias por auditor, módulo Premiações, controle de versões e mascote Léo 5S.', '20261222000010')
on conflict (versao) do nothing;

create or replace function public.versao_banco()
returns text language sql stable set search_path = ''
as $$
  select v.versao from public.versoes_sistema v
  order by string_to_array(v.versao, '.')::int[] desc limit 1
$$;

-- ---------------------------------------------------------------------
-- SEGURANCA
-- ---------------------------------------------------------------------
alter table public.modalidades_premiacao   enable row level security;
alter table public.configuracao_premiacoes enable row level security;
alter table public.historico_premiacoes    enable row level security;
alter table public.sorteios_premiacao      enable row level security;
alter table public.versoes_sistema         enable row level security;

revoke all on public.modalidades_premiacao, public.configuracao_premiacoes, public.historico_premiacoes,
              public.sorteios_premiacao, public.versoes_sistema from anon, authenticated;
grant select on public.modalidades_premiacao, public.configuracao_premiacoes, public.historico_premiacoes,
               public.sorteios_premiacao, public.versoes_sistema to authenticated;
grant insert, update on public.configuracao_premiacoes to authenticated;

create policy modalidades_ler on public.modalidades_premiacao for select to authenticated using (public.meu_papel() <> '');
create policy versoes_ler on public.versoes_sistema for select to authenticated using (public.meu_papel() <> '');
create policy config_premiacoes_ler on public.configuracao_premiacoes for select to authenticated using (public.pode_consultar(unidade_id));
create policy config_premiacoes_inserir on public.configuracao_premiacoes for insert to authenticated with check (public.e_admin_unidade(unidade_id));
create policy config_premiacoes_alterar on public.configuracao_premiacoes for update to authenticated
  using (public.e_admin_unidade(unidade_id)) with check (public.e_admin_unidade(unidade_id));
create policy historico_premiacoes_ler on public.historico_premiacoes for select to authenticated using (public.pode_consultar(unidade_id));
create policy sorteios_ler on public.sorteios_premiacao for select to authenticated using (public.pode_consultar(unidade_id));

revoke all on public.vw_premiacoes, public.vw_configuracao_premiacoes, public.vw_sorteios_premiacao from anon, public;
grant select on public.vw_premiacoes, public.vw_configuracao_premiacoes, public.vw_sorteios_premiacao to authenticated;

-- Funcoes internas: so o proprio banco chama
revoke execute on function public.gravar_premiacao(smallint, integer, integer, text, text, date, date, uuid, numeric, text[], text[], text[], numeric, text),
  public.apurar_periodo(smallint, text, date, boolean), public.tg_configuracao_premiacoes_valida()
  from public, anon, authenticated;
revoke execute on function public.periodo_fechado(smallint, date, date), public.auditoria_oficial(integer, date, date), public.fmt_num(numeric) from public, anon;
grant execute on function public.periodo_fechado(smallint, date, date), public.auditoria_oficial(integer, date, date), public.fmt_num(numeric) to authenticated;
-- Acoes do app (cada funcao confere o perfil por dentro)
revoke execute on function public.apurar_premiacoes(smallint, integer), public.registrar_sorteio_trofeu(smallint, date, text, integer, text),
  public.atualizar_premiacao(bigint, text, date, text), public.versao_banco() from public, anon;
grant execute on function public.apurar_premiacoes(smallint, integer), public.registrar_sorteio_trofeu(smallint, date, text, integer, text),
  public.atualizar_premiacao(bigint, text, date, text), public.versao_banco() to authenticated;

-- Historico das configuracoes fica no Registro de acoes
create trigger registrar_config_premiacoes after insert or update or delete on public.configuracao_premiacoes
  for each row execute function public.tg_registrar_alteracao();
