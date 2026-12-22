-- =====================================================================
-- 14. AJUSTES CORRETIVOS (v1.6.0)
--   A. Fotos na autoauditoria do Painel Publico (mesma estrutura de fotos da
--      Auditoria do Mes: bucket "fotos", tabela imagens, ate 20 por pergunta)
--   B. Recalculo automatico das premiacoes quando uma nota muda, inclusive em
--      periodo fechado e em premiacao validada ou paga, com historico,
--      regularizacao financeira e sem duplicidade.
-- So acrescenta: tabelas e regras existentes nao sao apagadas nem recriadas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- A1. AUTOAUDITORIA PUBLICA "ABERTA" (libera o envio de fotos sem login)
-- O identificador e o da futura auditoria. Vale 2 horas e uma vez so.
-- Sem politicas: so as funcoes abaixo leem e gravam.
-- ---------------------------------------------------------------------
create table public.autoauditorias_publicas_envios (
  id          uuid primary key,
  unidade_id  smallint not null references public.unidades (id),
  setor_id    integer  not null references public.setores (id),
  criado_em   timestamptz not null default now(),
  expira_em   timestamptz not null default now() + interval '2 hours',
  usado_em    timestamptz
);
create index autoauditorias_publicas_envios_idx on public.autoauditorias_publicas_envios (setor_id, criado_em);
alter table public.autoauditorias_publicas_envios enable row level security;
comment on table public.autoauditorias_publicas_envios is
  'Autoauditorias abertas pelo Painel Publico: libera o envio anonimo de fotos so para a pasta desta autoauditoria, por 2 horas.';

-- Compatibilidade do provedor: quantas fotos ja existem numa pasta
create or replace function public.qtd_arquivos(p_prefixo text)
returns integer language sql stable security definer set search_path = ''
as $$ select count(*)::integer from storage.objects o where o.bucket_id = public.bucket_fotos() and o.name like p_prefixo || '%' $$;
comment on function public.qtd_arquivos(text) is
  'COMPATIBILIDADE DO PROVEDOR: quantos arquivos existem com este prefixo. Supabase: storage.objects.';
revoke all on function public.qtd_arquivos(text) from public, anon, authenticated;

-- Abre a autoauditoria (antes do formulario). Limites contra abuso:
-- 10 aberturas por setor por dia e 60 por unidade por hora.
create or replace function public.iniciar_autoauditoria_publica(p_setor integer)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare v_unidade smallint; v_id uuid := gen_random_uuid();
  v_comp date := date_trunc('month', (now() at time zone 'America/Sao_Paulo'))::date;
begin
  select s.unidade_id into v_unidade from public.setores s join public.unidades u on u.id = s.unidade_id
  where s.id = p_setor and s.ativo and u.ativo and s.classificacao = 'Áreas de Suporte';
  if v_unidade is null then
    raise exception 'A autoauditoria pelo Painel Público é só para as áreas de suporte ativas.' using errcode = '22023';
  end if;
  if exists (select 1 from public.competencias c where c.unidade_id = v_unidade and c.competencia = v_comp and c.status = 'fechada') then
    raise exception 'O mês desta unidade já foi fechado.' using errcode = '22023';
  end if;
  if (select count(*) from public.autoauditorias_publicas_envios e where e.setor_id = p_setor
        and e.criado_em > (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo')) >= 10 then
    raise exception 'Este setor já abriu muitas autoauditorias hoje. Tente amanhã.' using errcode = '54000';
  end if;
  if (select count(*) from public.autoauditorias_publicas_envios e where e.unidade_id = v_unidade and e.criado_em > now() - interval '1 hour') >= 60 then
    raise exception 'Muitas autoauditorias nesta unidade na última hora. Tente mais tarde.' using errcode = '54000';
  end if;
  insert into public.autoauditorias_publicas_envios (id, unidade_id, setor_id) values (v_id, v_unidade, p_setor);
  return v_id;
end $$;

-- A foto pode ser enviada sem login? Caminho <unidade>/<autoauditoria>/<pergunta>/<foto>.jpg
-- de uma autoauditoria aberta, nao usada e no prazo, pergunta do formulario do setor,
-- e no maximo 20 fotos por pergunta.
create or replace function public.pode_enviar_foto_publica(p_caminho text)
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare v_partes text[]; e public.autoauditorias_publicas_envios; v_pergunta integer;
begin
  if p_caminho is null or p_caminho !~ '^[0-9]{1,4}/[0-9a-f-]{36}/[0-9]{1,9}/[0-9a-f-]{36}\.(jpg|webp)$' then return false; end if;
  v_partes := string_to_array(p_caminho, '/');
  select * into e from public.autoauditorias_publicas_envios x where x.id = v_partes[2]::uuid;
  if e.id is null or e.usado_em is not null or e.expira_em < now() or e.unidade_id <> v_partes[1]::smallint then return false; end if;
  v_pergunta := v_partes[3]::integer;
  if not exists (select 1 from public.perguntas p join public.setores s on s.checklist = p.checklist
                 where s.id = e.setor_id and p.id = v_pergunta and p.ativo) then return false; end if;
  return public.qtd_arquivos(v_partes[1] || '/' || v_partes[2] || '/' || v_partes[3] || '/') < 20;
exception when others then return false;
end $$;

create policy fotos_enviar_autoauditoria_publica on storage.objects for insert to anon
  with check (bucket_id = 'fotos' and public.pode_enviar_foto_publica(name));

-- ---------------------------------------------------------------------
-- A2. REGISTRO DA AUTOAUDITORIA PUBLICA, AGORA COM FOTOS
-- dados: {id, setor_id, colaborador, observacoes,
--         respostas: [{pergunta_id, resultado, observacao, imagens: [{caminho, nome_arquivo, legenda}]}]}
-- Regras anteriores preservadas (NC exige descricao, limites, mes aberto).
-- Fotos: mesmas regras da Auditoria do Mes (ate 20 por pergunta, caminho da
-- propria autoauditoria, foto realmente enviada, sem repeticao).
-- ---------------------------------------------------------------------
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
  v_envio public.autoauditorias_publicas_envios;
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
  if (select count(*) from public.auditorias a where a.setor_id = v_setor and a.origem = 'painel_publico' and a.data_auditoria = v_hoje) >= 3 then
    raise exception 'Este setor já enviou 3 autoauditorias hoje. Tente amanhã.' using errcode = '54000';
  end if;
  if (select count(*) from public.auditorias a where a.unidade_id = v_unidade and a.origem = 'painel_publico' and a.criado_em > now() - interval '1 hour') >= 30 then
    raise exception 'Muitas autoauditorias nesta unidade na última hora. Tente mais tarde.' using errcode = '54000';
  end if;
  if public.garantir_competencia(v_unidade, v_comp) = 'fechada' then
    raise exception 'O mês desta unidade já foi fechado.' using errcode = '22023';
  end if;
  select * into v_envio from public.autoauditorias_publicas_envios e where e.id = v_id for update;

  create temporary table if not exists pg_temp.tmp_resp_pub (pergunta_id integer, resultado text, observacao text, imagens jsonb) on commit drop;
  create temporary table if not exists pg_temp.tmp_img_pub (pergunta_id integer, caminho text, nome_arquivo text, legenda text) on commit drop;
  truncate pg_temp.tmp_resp_pub; truncate pg_temp.tmp_img_pub;
  begin
    insert into pg_temp.tmp_resp_pub
    select (r ->> 'pergunta_id')::integer, upper(btrim(r ->> 'resultado')), nullif(btrim(coalesce(r ->> 'observacao', '')), ''),
           case when jsonb_typeof(r -> 'imagens') = 'array' then r -> 'imagens' else '[]'::jsonb end
    from jsonb_array_elements(dados -> 'respostas') r;
    insert into pg_temp.tmp_img_pub
    select t.pergunta_id, btrim(i ->> 'caminho'), left(coalesce(nullif(btrim(i ->> 'nome_arquivo'), ''), 'foto.jpg'), 200),
           nullif(btrim(coalesce(i ->> 'legenda', '')), '')
    from pg_temp.tmp_resp_pub t cross join jsonb_array_elements(t.imagens) i;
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

  -- Fotos
  if exists (select 1 from pg_temp.tmp_img_pub) then
    if v_envio.id is null or v_envio.usado_em is not null or v_envio.setor_id <> v_setor then
      raise exception 'As fotos desta autoauditoria não foram liberadas. Recarregue a página e comece de novo.' using errcode = '22023';
    end if;
    select string_agg(p.ordem::text, ', ' order by p.ordem) into v_lista
    from (select pergunta_id from pg_temp.tmp_img_pub group by pergunta_id having count(*) > 20) x join public.perguntas p on p.id = x.pergunta_id;
    if v_lista is not null then raise exception 'Mais de 20 fotos nas perguntas: %.', v_lista using errcode = '22023'; end if;
    if exists (select caminho from pg_temp.tmp_img_pub group by caminho having count(*) > 1) then
      raise exception 'Foto repetida no envio.' using errcode = '22023';
    end if;
    select string_agg(distinct p.ordem::text, ', ') into v_lista
    from pg_temp.tmp_img_pub i join public.perguntas p on p.id = i.pergunta_id
    where i.caminho is null
       or i.caminho !~ ('^' || v_unidade || '/' || v_id || '/' || i.pergunta_id || '/[0-9a-f-]{36}\.(jpg|webp)$')
       or not public.arquivo_existe(i.caminho);
    if v_lista is not null then raise exception 'Foto inválida ou não enviada nas perguntas: %.', v_lista using errcode = '22023'; end if;
    if exists (select 1 from pg_temp.tmp_img_pub where char_length(legenda) > 300) then
      raise exception 'Legenda de foto maior que 300 caracteres.' using errcode = '22023';
    end if;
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
  insert into public.imagens (auditoria_id, pergunta_id, setor_id, usuario_id, nome_arquivo, caminho, tamanho_bytes, legenda)
  select v_id, i.pergunta_id, v_setor, null, i.nome_arquivo, i.caminho, public.tamanho_arquivo(i.caminho), i.legenda from pg_temp.tmp_img_pub i;
  if v_envio.id is not null then update public.autoauditorias_publicas_envios set usado_em = now() where id = v_id; end if;
  perform public.registrar_acao('registrou autoauditoria pelo Painel Público', 'auditorias', v_id::text,
    jsonb_build_object('numero', v_numero, 'setor_id', v_setor, 'colaborador', v_nome, 'fotos', (select count(*) from pg_temp.tmp_img_pub)));

  return query
  select a.id, a.numero, u.nome, s.nome, a.data_auditoria, a.competencia, a.nota, a.qtd_conforme::int, a.qtd_nao_conforme::int, a.qtd_na::int
  from public.auditorias a join public.unidades u on u.id = a.unidade_id join public.setores s on s.id = a.setor_id where a.id = v_id;
end $$;

revoke all on function public.iniciar_autoauditoria_publica(integer), public.pode_enviar_foto_publica(text),
  public.registrar_autoauditoria_publica(jsonb) from public;
grant execute on function public.iniciar_autoauditoria_publica(integer), public.pode_enviar_foto_publica(text),
  public.registrar_autoauditoria_publica(jsonb) to anon, authenticated;

-- =====================================================================
-- B. RECALCULO AUTOMATICO DAS PREMIACOES
-- =====================================================================
-- Resultado recalculado de uma premiacao ja paga (o pagamento original fica intacto)
alter table public.historico_premiacoes
  add column recalculado_status    text check (recalculado_status in ('aguardando_avaliacao', 'elegivel', 'nao_elegivel')),
  add column recalculado_valor     numeric(10,2),
  add column recalculado_nota      numeric(6,3),
  add column recalculado_criterios jsonb,
  add column recalculado_em        timestamptz;
comment on column public.historico_premiacoes.recalculado_status is
  'So para premiacao paga: resultado do recalculo mais recente. Status, valor e data do pagamento original nao mudam.';

-- Historico de cada alteracao de resultado (nunca apagado)
create table public.historico_recalculos_premiacoes (
  id                    bigint generated always as identity primary key,
  recalculo_id          uuid not null,
  premiacao_id          bigint not null references public.historico_premiacoes (id),
  unidade_id            smallint not null references public.unidades (id),
  setor_id              integer not null references public.setores (id),
  modalidade            text not null references public.modalidades_premiacao (codigo),
  competencia           date not null,
  periodo_fim           date not null,
  auditoria_origem_id   uuid references public.auditorias (id),
  tipo_auditoria_origem text,
  nota_auditoria_anterior numeric(6,3),
  nota_auditoria_nova     numeric(6,3),
  nota_anterior         numeric(6,3),
  nota_nova             numeric(6,3),
  status_anterior       text not null,
  status_novo           text not null,
  valor_anterior        numeric(10,2),
  valor_novo            numeric(10,2),
  conquistado_anterior  numeric(10,2),
  conquistado_novo      numeric(10,2),
  criterios_anteriores  jsonb,
  criterios_novos       jsonb,
  premiacao_paga        boolean not null default false,
  validacao_desfeita    boolean not null default false,
  regularizacao_id      bigint,
  motivo                text not null,
  origens               jsonb,
  responsavel_id        uuid references public.usuarios (id),
  criado_em             timestamptz not null default now()
);
create index historico_recalculos_premiacoes_idx on public.historico_recalculos_premiacoes (premiacao_id, criado_em);
create index historico_recalculos_premiacoes_un_idx on public.historico_recalculos_premiacoes (unidade_id, competencia);
alter table public.historico_recalculos_premiacoes enable row level security;
comment on table public.historico_recalculos_premiacoes is
  'Cada mudanca no resultado de uma premiacao: nota, status e valor antes e depois, origem, motivo e responsavel.';

-- Regularizacao financeira de premiacao ja paga cujo resultado mudou
create table public.premiacoes_regularizacoes (
  id                 bigint generated always as identity primary key,
  premiacao_id       bigint not null references public.historico_premiacoes (id),
  recalculo_id       uuid not null,
  unidade_id         smallint not null references public.unidades (id),
  setor_id           integer not null references public.setores (id),
  modalidade         text not null references public.modalidades_premiacao (codigo),
  competencia        date not null,
  valor_pago         numeric(10,2),
  pago_em            date,
  status_recalculado text not null,
  valor_devido       numeric(10,2) not null,
  diferenca          numeric(10,2) not null,
  motivo             text not null,
  situacao           text not null default 'pendente' check (situacao in ('pendente', 'regularizada', 'dispensada', 'sem_diferenca')),
  criada_em          timestamptz not null default now(),
  atualizada_em      timestamptz not null default now(),
  resolvida_por      uuid references public.usuarios (id),
  resolvida_em       timestamptz,
  observacao         text check (char_length(observacao) <= 1000)
);
create unique index premiacoes_regularizacoes_pendente_uk on public.premiacoes_regularizacoes (premiacao_id) where situacao = 'pendente';
create index premiacoes_regularizacoes_un_idx on public.premiacoes_regularizacoes (unidade_id, competencia);
alter table public.premiacoes_regularizacoes enable row level security;
comment on table public.premiacoes_regularizacoes is
  'Premiacao paga cujo recalculo mudou o valor devido: pagamento original preservado e ajuste a regularizar (pagamento complementar ou devolucao).';
alter table public.historico_recalculos_premiacoes
  add constraint historico_recalculos_regularizacao_fk foreign key (regularizacao_id) references public.premiacoes_regularizacoes (id);

-- Fila da transacao: notas alteradas esperando o recalculo (processada no fim da transacao)
create table public.premiacoes_fila (
  id             bigint generated always as identity primary key,
  transacao      bigint not null default txid_current(),
  unidade_id     smallint not null,
  competencia    date not null,
  auditoria_id   uuid,
  tipo_auditoria text,
  nota_anterior  numeric(6,3),
  nota_nova      numeric(6,3),
  evento         text not null,
  responsavel_id uuid
);
alter table public.premiacoes_fila enable row level security;
comment on table public.premiacoes_fila is 'Uso interno: auditorias alteradas na transacao, para recalcular as premiacoes uma vez so, no fim.';

-- Valor efetivamente conquistado por um resultado
create or replace function public.valor_conquistado(p_status text, p_valor numeric)
returns numeric language sql immutable set search_path = ''
as $$ select case when p_status in ('elegivel', 'aprovada', 'pagamento_pendente', 'pago') then coalesce(p_valor, 0) else 0 end $$;

-- Registra uma linha de historico do recalculo (contexto vem do processamento da fila)
create or replace function public.registrar_recalculo_premiacao(
  h public.historico_premiacoes, p_nota_nova numeric, p_status_novo text, p_valor_novo numeric, p_criterios_novos jsonb,
  p_status_ant text, p_valor_ant numeric, p_nota_ant numeric, p_criterios_ant jsonb,
  p_paga boolean, p_desfeita boolean, p_regularizacao bigint)
returns void language plpgsql security definer set search_path = ''
as $$
declare o jsonb := nullif(current_setting('app.recalculo_origem', true), '')::jsonb;
begin
  insert into public.historico_recalculos_premiacoes
    (recalculo_id, premiacao_id, unidade_id, setor_id, modalidade, competencia, periodo_fim,
     auditoria_origem_id, tipo_auditoria_origem, nota_auditoria_anterior, nota_auditoria_nova,
     nota_anterior, nota_nova, status_anterior, status_novo, valor_anterior, valor_novo, conquistado_anterior, conquistado_novo,
     criterios_anteriores, criterios_novos, premiacao_paga, validacao_desfeita, regularizacao_id, motivo, origens, responsavel_id)
  values (coalesce(nullif(current_setting('app.recalculo_id', true), '')::uuid, gen_random_uuid()), h.id, h.unidade_id, h.setor_id,
          h.modalidade, h.competencia, h.periodo_fim,
          (o ->> 'auditoria_id')::uuid, o ->> 'tipo_auditoria', (o ->> 'nota_anterior')::numeric, (o ->> 'nota_nova')::numeric,
          p_nota_ant, p_nota_nova, p_status_ant, p_status_novo, p_valor_ant, p_valor_novo,
          case when p_paga then p_valor_ant else public.valor_conquistado(p_status_ant, p_valor_ant) end,
          public.valor_conquistado(p_status_novo, p_valor_novo),
          p_criterios_ant, p_criterios_novos, p_paga, p_desfeita, p_regularizacao,
          coalesce(o ->> 'motivo', 'Apuração das premiações'), o -> 'origens',
          coalesce((o ->> 'responsavel_id')::uuid, public.usuario_atual()));
end $$;

-- ---------------------------------------------------------------------
-- B1. GRAVAR O RESULTADO: so muda o que mudou, registra o historico.
--   - premiacao nova: grava (apuracao normal)
--   - resultado igual: nada muda (idempotente)
--   - nao validada: atualiza
--   - validada e nao paga (aprovada / pagamento pendente): continua validada
--     se continuar elegivel com o mesmo valor; senao a validacao e desfeita
--   - paga: o pagamento original NAO muda; o resultado recalculado fica ao
--     lado e, havendo diferenca de valor, abre uma regularizacao pendente
-- ---------------------------------------------------------------------
create or replace function public.gravar_premiacao(
  p_unidade smallint, p_setor integer, p_config integer, p_modalidade text, p_period text, p_de date, p_ate date,
  p_auditoria uuid, p_nota numeric, p_ok text[], p_falhou text[], p_pendente text[], p_valor numeric, p_status text)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  h public.historico_premiacoes;
  v_crit jsonb := jsonb_build_object('atendidos', coalesce(p_ok, '{}'), 'nao_atendidos', coalesce(p_falhou, '{}'), 'pendentes', coalesce(p_pendente, '{}'));
  v_crit_ant jsonb;
  v_devido numeric; v_dif numeric; v_reg public.premiacoes_regularizacoes; v_reg_id bigint;
  v_base_status text; v_base_valor numeric; v_base_nota numeric;
  v_recalc uuid := coalesce(nullif(current_setting('app.recalculo_id', true), '')::uuid, gen_random_uuid());
  v_motivo text := coalesce(nullif(current_setting('app.recalculo_origem', true), '')::jsonb ->> 'motivo', 'Apuração das premiações');
begin
  select * into h from public.historico_premiacoes x where x.setor_id = p_setor and x.modalidade = p_modalidade and x.competencia = p_de for update;
  if h.id is null then
    insert into public.historico_premiacoes
      (unidade_id, setor_id, configuracao_id, modalidade, periodicidade, competencia, periodo_fim, auditoria_id, nota,
       criterios_atendidos, criterios_nao_atendidos, criterios_pendentes, valor, status, apurado_em)
    values (p_unidade, p_setor, p_config, p_modalidade, p_period, p_de, p_ate, p_auditoria, p_nota,
            coalesce(p_ok, '{}'), coalesce(p_falhou, '{}'), coalesce(p_pendente, '{}'), p_valor, p_status, now())
    on conflict (setor_id, modalidade, competencia) do nothing;
    return;
  end if;
  v_crit_ant := jsonb_build_object('atendidos', h.criterios_atendidos, 'nao_atendidos', h.criterios_nao_atendidos, 'pendentes', h.criterios_pendentes);

  -- --------------------------------------------------------------- PAGA
  if h.status = 'pago' then
    v_base_status := coalesce(h.recalculado_status, 'elegivel');
    v_base_valor  := coalesce(h.recalculado_valor, h.valor);
    v_base_nota   := coalesce(h.recalculado_nota, h.nota);
    if v_base_status = p_status and v_base_valor is not distinct from p_valor and v_base_nota is not distinct from p_nota
       and coalesce(h.recalculado_criterios, v_crit_ant) = v_crit then
      return;                                                         -- nada novo
    end if;
    v_devido := public.valor_conquistado(p_status, p_valor);
    v_dif := v_devido - coalesce(h.valor, 0);
    select * into v_reg from public.premiacoes_regularizacoes r where r.premiacao_id = h.id and r.situacao = 'pendente' for update;
    if v_dif <> 0 then
      if v_reg.id is null then
        insert into public.premiacoes_regularizacoes (premiacao_id, recalculo_id, unidade_id, setor_id, modalidade, competencia,
          valor_pago, pago_em, status_recalculado, valor_devido, diferenca, motivo)
        values (h.id, v_recalc, h.unidade_id, h.setor_id, h.modalidade, h.competencia, h.valor, h.pago_em, p_status, v_devido, v_dif, v_motivo)
        returning id into v_reg_id;
      else
        update public.premiacoes_regularizacoes set status_recalculado = p_status, valor_devido = v_devido, diferenca = v_dif,
               recalculo_id = v_recalc, motivo = v_motivo, atualizada_em = now() where id = v_reg.id;
        v_reg_id := v_reg.id;
      end if;
    elsif v_reg.id is not null then                                   -- voltou a bater com o que foi pago
      update public.premiacoes_regularizacoes set situacao = 'sem_diferenca', status_recalculado = p_status, valor_devido = v_devido,
             diferenca = 0, recalculo_id = v_recalc, atualizada_em = now(), resolvida_em = now(),
             observacao = 'Encerrada automaticamente: o recálculo voltou ao valor pago.' where id = v_reg.id;
      v_reg_id := v_reg.id;
    end if;
    update public.historico_premiacoes set recalculado_status = p_status, recalculado_valor = p_valor, recalculado_nota = p_nota,
           recalculado_criterios = v_crit, recalculado_em = now() where id = h.id;
    perform public.registrar_recalculo_premiacao(h, p_nota, p_status, p_valor, v_crit, v_base_status, v_base_valor, v_base_nota,
      coalesce(h.recalculado_criterios, v_crit_ant), true, false, v_reg_id);
    return;
  end if;

  -- ------------------------------------------------- RESULTADO IGUAL
  if h.auditoria_id is not distinct from p_auditoria and h.nota is not distinct from p_nota and h.valor is not distinct from p_valor
     and h.criterios_atendidos = coalesce(p_ok, '{}') and h.criterios_nao_atendidos = coalesce(p_falhou, '{}')
     and h.criterios_pendentes = coalesce(p_pendente, '{}')
     and (h.status = p_status or (h.status in ('aprovada', 'pagamento_pendente') and p_status = 'elegivel')) then
    if h.configuracao_id is distinct from p_config then update public.historico_premiacoes set configuracao_id = p_config where id = h.id; end if;
    return;
  end if;

  -- --------------------------------------- VALIDADA E AINDA NAO PAGA
  if h.status in ('aprovada', 'pagamento_pendente') then
    if p_status = 'elegivel' and h.valor is not distinct from p_valor then   -- continua valendo: so atualiza a base
      update public.historico_premiacoes set configuracao_id = p_config, auditoria_id = p_auditoria, nota = p_nota,
             criterios_atendidos = coalesce(p_ok, '{}'), criterios_nao_atendidos = coalesce(p_falhou, '{}'),
             criterios_pendentes = coalesce(p_pendente, '{}'), apurado_em = now() where id = h.id;
      if h.nota is distinct from p_nota then
        perform public.registrar_recalculo_premiacao(h, p_nota, h.status, p_valor, v_crit, h.status, h.valor, h.nota, v_crit_ant, false, false, null);
      end if;
      return;
    end if;
    update public.historico_premiacoes set configuracao_id = p_config, auditoria_id = p_auditoria, nota = p_nota,
           criterios_atendidos = coalesce(p_ok, '{}'), criterios_nao_atendidos = coalesce(p_falhou, '{}'),
           criterios_pendentes = coalesce(p_pendente, '{}'), valor = p_valor, status = p_status, apurado_em = now(),
           validado_por = null, validado_em = null,
           observacoes = left(concat_ws(' · ', nullif(observacoes, ''), 'Validação desfeita pelo recálculo: ' || v_motivo), 1000)
     where id = h.id;
    perform public.registrar_recalculo_premiacao(h, p_nota, p_status, p_valor, v_crit, h.status, h.valor, h.nota, v_crit_ant, false, true, null);
    return;
  end if;

  -- ------------------------------------------------------- NAO VALIDADA
  update public.historico_premiacoes set configuracao_id = p_config, auditoria_id = p_auditoria, nota = p_nota,
         criterios_atendidos = coalesce(p_ok, '{}'), criterios_nao_atendidos = coalesce(p_falhou, '{}'),
         criterios_pendentes = coalesce(p_pendente, '{}'), valor = p_valor, status = p_status, apurado_em = now()
   where id = h.id;
  if h.status <> p_status or h.valor is distinct from p_valor or h.nota is distinct from p_nota then
    perform public.registrar_recalculo_premiacao(h, p_nota, p_status, p_valor, v_crit, h.status, h.valor, h.nota, v_crit_ant, false, false, null);
  end if;
end $$;

-- A limpeza de participantes que sairam da modalidade (apurar_periodo) so vale
-- para resultados nao validados; isso nao muda. Premiacoes pagas e validadas
-- continuam preservadas.

-- ---------------------------------------------------------------------
-- B2. FILA: toda mudanca de nota, cancelamento ou nova auditoria entra na fila
-- ---------------------------------------------------------------------
create or replace function public.tg_auditorias_fila_premiacoes()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare v_evento text;
begin
  if tg_op = 'INSERT' then
    v_evento := 'nova';
  elsif new.cancelada_em is not null and old.cancelada_em is null then
    v_evento := 'cancelada';
  elsif new.nota is distinct from old.nota then
    v_evento := 'nota';
  elsif new.nota_final is distinct from old.nota_final then
    v_evento := 'penalizacao';
  else
    return null;
  end if;
  insert into public.premiacoes_fila (unidade_id, competencia, auditoria_id, tipo_auditoria, nota_anterior, nota_nova, evento, responsavel_id)
  values (new.unidade_id, new.competencia, new.id, new.tipo_auditoria,
          case when tg_op = 'UPDATE' then case when v_evento = 'penalizacao' then old.nota_final else old.nota end end,
          case when v_evento = 'penalizacao' then new.nota_final else new.nota end,
          v_evento, public.usuario_atual());
  return null;
end $$;

create trigger auditorias_fila_premiacoes
  after insert or update of nota, nota_final, cancelada_em on public.auditorias
  for each row execute function public.tg_auditorias_fila_premiacoes();

-- No fim da transacao: recalcula uma vez por unidade e periodo, so as
-- premiacoes ja apuradas que podem ter sido afetadas.
create or replace function public.processar_fila_premiacoes()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare g record; o record; mo record; v_de date; v_motivo text; v_recalc uuid; v_antes bigint; v_mudou bigint;
begin
  for g in select f.unidade_id, f.competencia from public.premiacoes_fila f where f.transacao = txid_current()
           group by 1, 2 order by 2, 1 loop
    -- origem principal: ajuste/cancelamento/nova antes da penalizacao recalculada
    select f.* into o from public.premiacoes_fila f
     where f.transacao = txid_current() and f.unidade_id = g.unidade_id and f.competencia = g.competencia
     order by case f.evento when 'nota' then 1 when 'cancelada' then 2 when 'nova' then 3 else 4 end, f.id limit 1;
    v_motivo := case o.evento
      when 'nota' then coalesce('Ajuste de nota: ' || (select hn.motivo from public.historico_notas hn where hn.auditoria_id = o.auditoria_id order by hn.id desc limit 1), 'Nota da auditoria alterada')
      when 'cancelada' then coalesce('Auditoria cancelada: ' || (select a.motivo_cancelamento from public.auditorias a where a.id = o.auditoria_id), 'Auditoria cancelada')
      when 'nova' then 'Nova auditoria registrada'
      else 'Penalização coletiva recalculada' end;
    v_recalc := gen_random_uuid();
    perform set_config('app.recalculo_id', v_recalc::text, true);
    perform set_config('app.recalculo_origem', jsonb_build_object(
      'auditoria_id', o.auditoria_id, 'tipo_auditoria', o.tipo_auditoria, 'nota_anterior', o.nota_anterior, 'nota_nova', o.nota_nova,
      'motivo', v_motivo, 'responsavel_id', o.responsavel_id,
      'origens', (select jsonb_agg(jsonb_build_object('auditoria_id', f.auditoria_id, 'evento', f.evento, 'nota_anterior', f.nota_anterior, 'nota_nova', f.nota_nova) order by f.id)
                  from public.premiacoes_fila f where f.transacao = txid_current() and f.unidade_id = g.unidade_id and f.competencia = g.competencia)
    )::text, true);
    select count(*) into v_antes from public.historico_recalculos_premiacoes where recalculo_id = v_recalc;
    for mo in select * from public.modalidades_premiacao loop
      v_de := case when mo.periodicidade = 'mensal' then g.competencia else date_trunc('quarter', g.competencia)::date end;
      if exists (select 1 from public.historico_premiacoes h where h.unidade_id = g.unidade_id and h.modalidade = mo.codigo and h.competencia = v_de) then
        perform public.apurar_periodo(g.unidade_id, mo.codigo, v_de, true);
      end if;
    end loop;
    select count(*) into v_mudou from public.historico_recalculos_premiacoes where recalculo_id = v_recalc;
    if v_mudou > 0 then
      perform public.registrar_acao('recalculou premiações', 'historico_premiacoes', g.unidade_id || ':' || g.competencia,
        jsonb_build_object('recalculo_id', v_recalc, 'premiacoes_alteradas', v_mudou, 'motivo', v_motivo, 'auditoria_id', o.auditoria_id));
    end if;
  end loop;
  delete from public.premiacoes_fila f where f.transacao = txid_current();
  perform set_config('app.recalculo_id', '', true);
  perform set_config('app.recalculo_origem', '', true);
  return null;
end $$;

create constraint trigger premiacoes_fila_processar
  after insert on public.premiacoes_fila deferrable initially deferred
  for each row execute function public.processar_fila_premiacoes();

-- ---------------------------------------------------------------------
-- B3. REGULARIZACAO: o administrador registra o ajuste feito ou dispensa
-- ---------------------------------------------------------------------
create or replace function public.resolver_regularizacao_premiacao(p_id bigint, p_acao text, p_observacao text)
returns void language plpgsql security definer set search_path = ''
as $$
declare r public.premiacoes_regularizacoes;
begin
  select * into r from public.premiacoes_regularizacoes where id = p_id for update;
  if r.id is null then raise exception 'Regularização não encontrada.' using errcode = '22023'; end if;
  if not public.tem_permissao_unidade('premiacoes.administrar', r.unidade_id) then
    raise exception 'Somente quem administra as premiações da unidade resolve regularizações.' using errcode = '42501';
  end if;
  if r.situacao <> 'pendente' then raise exception 'Esta regularização já foi resolvida.' using errcode = '22023'; end if;
  if p_acao not in ('regularizar', 'dispensar') then raise exception 'Ação inválida.' using errcode = '22023'; end if;
  if char_length(btrim(coalesce(p_observacao, ''))) < 5 then
    raise exception 'Descreva o que foi feito (pagamento complementar, devolução ou motivo da dispensa).' using errcode = '22023';
  end if;
  update public.premiacoes_regularizacoes
     set situacao = case when p_acao = 'regularizar' then 'regularizada' else 'dispensada' end,
         resolvida_por = public.usuario_atual(), resolvida_em = now(), atualizada_em = now(), observacao = btrim(p_observacao)
   where id = p_id;
  perform public.registrar_acao(case when p_acao = 'regularizar' then 'regularizou premiação' else 'dispensou regularização de premiação' end,
    'premiacoes_regularizacoes', p_id::text,
    jsonb_build_object('premiacao_id', r.premiacao_id, 'diferenca', r.diferenca, 'observacao', btrim(p_observacao)));
end $$;

-- ---------------------------------------------------------------------
-- B4. VIEWS
-- ---------------------------------------------------------------------
create or replace view public.vw_premiacoes as
 select h.id, h.unidade_id, u.nome as unidade, h.setor_id, s.nome as setor, s.classificacao, h.modalidade, mo.nome as modalidade_nome,
        mo.tipo_premio, h.periodicidade, h.competencia, h.periodo_fim,
        extract(year from h.competencia)::integer as ano, extract(month from h.competencia)::integer as mes,
        (extract(month from h.competencia)::integer - 1) / 3 + 1 as trimestre,
        h.auditoria_id, a.numero as auditoria_numero, h.nota, h.criterios_atendidos, h.criterios_nao_atendidos, h.criterios_pendentes,
        h.valor, h.status, h.apurado_em, h.validado_em, vu.nome as validado_por, h.pago_em, h.observacoes,
        public.periodo_fechado(h.unidade_id, h.competencia, h.periodo_fim) as periodo_fechado,
        h.recalculado_status, h.recalculado_valor, h.recalculado_nota, h.recalculado_em,
        rg.id as regularizacao_id, rg.diferenca as regularizacao_diferenca,
        (select count(*)::integer from public.historico_recalculos_premiacoes x where x.premiacao_id = h.id) as qtd_recalculos
   from public.historico_premiacoes h
   join public.unidades u on u.id = h.unidade_id
   join public.setores s on s.id = h.setor_id
   join public.modalidades_premiacao mo on mo.codigo = h.modalidade
   left join public.auditorias a on a.id = h.auditoria_id
   left join public.usuarios vu on vu.id = h.validado_por
   left join public.premiacoes_regularizacoes rg on rg.premiacao_id = h.id and rg.situacao = 'pendente'
  where h.unidade_id = any (coalesce((select public.unidades_com_permissao('premiacoes.visualizar')), '{}'::smallint[]));

create or replace view public.vw_recalculos_premiacoes as
 select r.id, r.recalculo_id, r.premiacao_id, r.unidade_id, u.nome as unidade, r.setor_id, s.nome as setor, s.classificacao,
        r.modalidade, mo.nome as modalidade_nome, mo.tipo_premio, r.competencia, r.periodo_fim,
        r.auditoria_origem_id, ao.numero as auditoria_origem_numero, so.nome as auditoria_origem_setor, r.tipo_auditoria_origem,
        r.nota_auditoria_anterior, r.nota_auditoria_nova, r.nota_anterior, r.nota_nova, r.status_anterior, r.status_novo,
        r.valor_anterior, r.valor_novo, r.conquistado_anterior, r.conquistado_novo, r.criterios_anteriores, r.criterios_novos,
        r.premiacao_paga, r.validacao_desfeita, r.regularizacao_id, r.motivo, r.origens,
        coalesce(us.nome, case when ao.origem = 'painel_publico' then 'Painel Público' else 'Sistema' end) as responsavel, r.criado_em
   from public.historico_recalculos_premiacoes r
   join public.unidades u on u.id = r.unidade_id
   join public.setores s on s.id = r.setor_id
   join public.modalidades_premiacao mo on mo.codigo = r.modalidade
   left join public.auditorias ao on ao.id = r.auditoria_origem_id
   left join public.setores so on so.id = ao.setor_id
   left join public.usuarios us on us.id = r.responsavel_id
  where r.unidade_id = any (coalesce((select public.unidades_com_permissao('premiacoes.visualizar')), '{}'::smallint[]));

create or replace view public.vw_regularizacoes_premiacoes as
 select g.id, g.premiacao_id, g.recalculo_id, g.unidade_id, u.nome as unidade, g.setor_id, s.nome as setor, g.modalidade, mo.nome as modalidade_nome,
        g.competencia, h.periodicidade, h.periodo_fim, g.valor_pago, g.pago_em, g.status_recalculado, g.valor_devido, g.diferenca, g.motivo,
        g.situacao, g.criada_em, g.atualizada_em, rv.nome as resolvida_por, g.resolvida_em, g.observacao
   from public.premiacoes_regularizacoes g
   join public.historico_premiacoes h on h.id = g.premiacao_id
   join public.unidades u on u.id = g.unidade_id
   join public.setores s on s.id = g.setor_id
   join public.modalidades_premiacao mo on mo.codigo = g.modalidade
   left join public.usuarios rv on rv.id = g.resolvida_por
  where g.unidade_id = any (coalesce((select public.unidades_com_permissao('premiacoes.visualizar')), '{}'::smallint[]));

grant select on public.vw_premiacoes, public.vw_recalculos_premiacoes, public.vw_regularizacoes_premiacoes to authenticated;
revoke all on public.vw_recalculos_premiacoes, public.vw_regularizacoes_premiacoes from anon;
revoke all on public.historico_recalculos_premiacoes, public.premiacoes_regularizacoes, public.premiacoes_fila,
  public.autoauditorias_publicas_envios from anon, authenticated;

-- Funcoes internas
revoke all on function public.valor_conquistado(text, numeric),
  public.registrar_recalculo_premiacao(public.historico_premiacoes, numeric, text, numeric, jsonb, text, numeric, numeric, jsonb, boolean, boolean, bigint),
  public.gravar_premiacao(smallint, integer, integer, text, text, date, date, uuid, numeric, text[], text[], text[], numeric, text),
  public.tg_auditorias_fila_premiacoes(), public.processar_fila_premiacoes() from public, anon, authenticated;
revoke all on function public.resolver_regularizacao_premiacao(bigint, text, text) from public, anon;
grant execute on function public.resolver_regularizacao_premiacao(bigint, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- Dependencias do provedor: qtd_arquivos entra no modulo de compatibilidade
-- ---------------------------------------------------------------------
create or replace view public.vw_dependencias_provedor with (security_invoker = true) as
 select 'funcao'::text as tipo, p.proname::text as nome,
        p.proname = any (array['usuario_atual', 'email_atual', 'bucket_fotos', 'arquivo_existe', 'tamanho_arquivo', 'ultimo_acesso_usuario',
                               'definir_login_liberado', 'marca_senha_atual', 'qtd_arquivos']::name[]) as modulo_compatibilidade
   from pg_proc p
  where p.pronamespace = 'public'::regnamespace and (p.prosrc like '%auth.%' or p.prosrc like '%storage.%')
 union all
 select 'politica'::text, pg_policies.tablename::text || '.' || pg_policies.policyname::text, false
   from pg_policies
  where pg_policies.schemaname = 'public'
    and (coalesce(pg_policies.qual, '') ~ '\mauth\.' or coalesce(pg_policies.with_check, '') ~ '\mauth\.' or coalesce(pg_policies.qual, '') ~ '\mstorage\.');
revoke all on public.vw_dependencias_provedor from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- Versao
-- ---------------------------------------------------------------------
insert into public.versoes_sistema (versao, lancada_em, descricao, migration) values
  ('1.6.0', date '2026-12-22', 'Fotos na autoauditoria do Painel Público (câmera ou galeria, até 20 por pergunta, mesmo banco de imagens) e '
   || 'recálculo automático das premiações já apuradas quando uma nota muda, inclusive em período fechado, validado ou pago, '
   || 'com histórico, regularização financeira e sem duplicidade.', '20261222000014')
on conflict (versao) do nothing;
