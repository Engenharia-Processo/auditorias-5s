-- =====================================================================
-- 09 - BACKUP AUTOMATICO: configuracao do agendamento e historico
--
-- Somente tabelas NOVAS. Nenhuma tabela existente e alterada.
--   configuracao_backup  uma linha: dia do mes, hora, ativo, responsaveis
--   historico_backups    uma linha por arquivo gerado (dump, sql, imagens)
--                        e por teste de restauracao; "execucao_id" agrupa
--                        os arquivos de uma mesma execucao
-- Quem grava o historico e o robo de backup (conexao propria, fora do app).
-- O administrador geral consulta, ajusta o agendamento e pede nova tentativa.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Configuracao do agendamento (uma unica linha)
-- ---------------------------------------------------------------------
create table if not exists public.configuracao_backup (
  id              smallint primary key default 1 check (id = 1),
  ativo           boolean  not null default true,
  dia_do_mes      smallint not null default 1  check (dia_do_mes between 1 and 28),
  hora            smallint not null default 3  check (hora between 0 and 23),       -- horario de Sao Paulo
  fuso            text     not null default 'America/Sao_Paulo',
  max_tentativas  smallint not null default 3  check (max_tentativas between 1 and 10),
  responsaveis    text     check (char_length(responsaveis) <= 500),                 -- quem recebe os avisos (descricao/e-mails)
  destino_descricao text   check (char_length(destino_descricao) <= 300),            -- onde os arquivos ficam (informativo)
  solicitado_em   timestamptz,                                                         -- pedido de execucao manual / nova tentativa
  solicitado_por  uuid references public.usuarios (id),
  atualizado_em   timestamptz not null default now(),
  atualizado_por  uuid references public.usuarios (id)
);
comment on table public.configuracao_backup is 'Agendamento do backup automatico mensal (uma linha). Padrao: dia 1 as 03h (Sao Paulo).';
insert into public.configuracao_backup (id) values (1) on conflict (id) do nothing;

-- ---------------------------------------------------------------------
-- 2. Historico (tabela pedida como "Historico_Backups")
-- ---------------------------------------------------------------------
create table if not exists public.historico_backups (
  id                  bigint generated always as identity primary key,  -- ID do backup
  execucao_id         uuid        not null,                             -- agrupa os arquivos de uma execucao
  executado_em        timestamptz not null default now(),               -- data e horario de execucao
  concluido_em        timestamptz,
  tipo                text        not null check (tipo in ('banco_dump', 'banco_sql', 'imagens_zip', 'identidades', 'teste_restauracao')),
  origem_execucao     text        not null default 'automatico' check (origem_execucao in ('automatico', 'manual', 'teste')),
  provedor_origem     text        not null,                             -- ex.: supabase, postgresql-empresa
  ambiente            text        not null default 'producao',
  competencia         date        not null check (extract(day from competencia) = 1),
  versao_app          text,
  nome_arquivo        text        check (char_length(nome_arquivo) <= 300),
  caminho             text        check (char_length(caminho) <= 1000), -- endereco no destino de backup
  tamanho_bytes       bigint      check (tamanho_bytes >= 0),
  sha256              text        check (sha256 ~ '^[0-9a-f]{64}$'),
  status              text        not null default 'em_andamento' check (status in ('em_andamento', 'concluido', 'falhou')),
  resultado_validacao text        check (char_length(resultado_validacao) <= 4000),
  mensagem_erro       text        check (char_length(mensagem_erro) <= 4000),
  tentativa           smallint    not null default 1,
  constraint historico_concluido_ck check (status <> 'concluido' or (concluido_em is not null and mensagem_erro is null)),
  constraint historico_falha_ck     check (status <> 'falhou' or mensagem_erro is not null)
);
comment on table public.historico_backups is 'Historico de backups ("Historico_Backups"): um registro por arquivo gerado e por teste de restauracao.';
create index if not exists historico_backups_exec_idx on public.historico_backups (executado_em desc);
create index if not exists historico_backups_execucao_idx on public.historico_backups (execucao_id);

-- ---------------------------------------------------------------------
-- 3. Regras do agendamento
-- ---------------------------------------------------------------------
-- Ja existe execucao completa (dump + sql + imagens concluidos) no mes corrente?
create or replace function public.backup_concluido_no_mes()
returns boolean language sql stable set search_path = ''
as $$
  select exists (
    select 1 from public.historico_backups h
    where h.origem_execucao <> 'teste'
      and h.executado_em >= date_trunc('month', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo'
    group by h.execucao_id
    having count(*) filter (where h.tipo = 'banco_dump' and h.status = 'concluido') = 1
       and count(*) filter (where h.tipo = 'banco_sql' and h.status = 'concluido') = 1
       and count(*) filter (where h.tipo = 'imagens_zip' and h.status = 'concluido') = 1)
$$;

-- Proxima data/hora programada a partir de agora
create or replace function public.backup_proximo()
returns timestamptz language sql stable set search_path = ''
as $$
  with c as (select * from public.configuracao_backup where id = 1),
  agora as (select (now() at time zone (select fuso from c)) as local),
  deste_mes as (
    select (date_trunc('month', (select local from agora)) + ((select dia_do_mes from c) - 1) * interval '1 day'
            + (select hora from c) * interval '1 hour') as quando)
  select case when not (select ativo from c) then null
              when (select quando from deste_mes) > (select local from agora)
                   or not public.backup_concluido_no_mes()
                then greatest((select quando from deste_mes), (select local from agora)) at time zone (select fuso from c)
              else ((select quando from deste_mes) + interval '1 month') at time zone (select fuso from c) end
$$;

-- O robo pergunta a cada hora: devo executar agora? (e por que)
create or replace function public.backup_devido()
returns table (devido boolean, motivo text)
language plpgsql stable set search_path = ''
as $$
declare
  c public.configuracao_backup;
  v_local timestamp;
  v_programado timestamp;
  v_falhas int;
begin
  select * into c from public.configuracao_backup where id = 1;
  v_local := now() at time zone c.fuso;
  v_programado := date_trunc('month', v_local) + (c.dia_do_mes - 1) * interval '1 day' + c.hora * interval '1 hour';

  -- pedido manual do administrador vale sempre (se ainda nao atendido)
  if c.solicitado_em is not null and not exists (
       select 1 from public.historico_backups h where h.executado_em >= c.solicitado_em and h.tipo = 'banco_dump') then
    return query select true, 'execucao solicitada pelo administrador'; return;
  end if;
  if not c.ativo then return query select false, 'agendamento desativado'; return; end if;
  if v_local < v_programado then return query select false, 'ainda nao chegou a data programada'; return; end if;
  if public.backup_concluido_no_mes() then return query select false, 'backup do mes ja concluido'; return; end if;

  -- limite de tentativas automaticas por mes (depois disso, so com pedido manual)
  select count(distinct h.execucao_id) into v_falhas
  from public.historico_backups h
  where h.status = 'falhou' and h.origem_execucao = 'automatico' and h.tipo <> 'teste_restauracao'
    and h.executado_em >= v_programado at time zone c.fuso;
  if v_falhas >= c.max_tentativas then
    return query select false, format('%s tentativas falharam neste mes: aguardando nova tentativa manual', v_falhas); return;
  end if;
  return query select true, case when v_falhas > 0 then format('nova tentativa automatica (%s de %s)', v_falhas + 1, c.max_tentativas) else 'data programada' end;
end $$;

-- ---------------------------------------------------------------------
-- 4. Acoes do administrador geral
-- ---------------------------------------------------------------------
create or replace function public.salvar_configuracao_backup(
  p_ativo boolean, p_dia smallint, p_hora smallint, p_max_tentativas smallint, p_responsaveis text, p_destino text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.e_admin() then raise exception 'Somente o administrador geral altera o backup.' using errcode = '42501'; end if;
  update public.configuracao_backup
     set ativo = p_ativo, dia_do_mes = p_dia, hora = p_hora, max_tentativas = p_max_tentativas,
         responsaveis = nullif(trim(p_responsaveis), ''), destino_descricao = nullif(trim(p_destino), ''),
         atualizado_em = now(), atualizado_por = public.usuario_atual()
   where id = 1;
  perform public.registrar_acao('alterou agendamento do backup', 'configuracao_backup', '1',
    jsonb_build_object('ativo', p_ativo, 'dia', p_dia, 'hora', p_hora, 'max_tentativas', p_max_tentativas));
end $$;

create or replace function public.solicitar_backup()
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.e_admin() then raise exception 'Somente o administrador geral solicita backup.' using errcode = '42501'; end if;
  update public.configuracao_backup set solicitado_em = now(), solicitado_por = public.usuario_atual() where id = 1;
  perform public.registrar_acao('solicitou backup', 'configuracao_backup', '1', null);
end $$;

-- ---------------------------------------------------------------------
-- 5. Situacao para o painel administrativo
-- ---------------------------------------------------------------------
create or replace view public.vw_backup_execucoes
with (security_invoker = true) as
select h.execucao_id,
       min(h.executado_em) as executado_em,
       max(h.concluido_em) as concluido_em,
       min(h.competencia) as competencia,
       min(h.origem_execucao) as origem_execucao,
       min(h.provedor_origem) as provedor_origem,
       min(h.ambiente) as ambiente,
       min(h.versao_app) as versao_app,
       case when bool_or(h.status = 'falhou') then 'falhou'
            when bool_or(h.status = 'em_andamento') then 'em_andamento'
            else 'concluido' end as status,
       sum(h.tamanho_bytes) filter (where h.tipo <> 'teste_restauracao') as tamanho_total,
       count(*) filter (where h.tipo <> 'teste_restauracao') as arquivos,
       max(h.resultado_validacao) filter (where h.tipo = 'teste_restauracao') as teste_restauracao,
       max(h.status) filter (where h.tipo = 'teste_restauracao') as status_teste_restauracao,
       string_agg(h.mensagem_erro, ' | ') filter (where h.mensagem_erro is not null) as erros,
       min(h.caminho) filter (where h.tipo = 'banco_dump') as caminho_dump
from public.historico_backups h
group by h.execucao_id;

create or replace view public.vw_backup_situacao
with (security_invoker = true) as
select c.ativo, c.dia_do_mes, c.hora, c.max_tentativas, c.responsaveis, c.destino_descricao, c.solicitado_em,
       public.backup_proximo() as proximo_backup,
       (select max(e.concluido_em) from public.vw_backup_execucoes e where e.status = 'concluido' and e.origem_execucao <> 'teste') as ultimo_concluido,
       (select e.execucao_id from public.vw_backup_execucoes e where e.status = 'concluido' and e.origem_execucao <> 'teste' order by e.concluido_em desc limit 1) as ultima_execucao_ok,
       (select e.status from public.vw_backup_execucoes e where e.origem_execucao <> 'teste' order by e.executado_em desc limit 1) as status_ultima_execucao,
       (select e.erros from public.vw_backup_execucoes e where e.origem_execucao <> 'teste' order by e.executado_em desc limit 1) as erro_ultima_execucao,
       (select count(*) from public.vw_backup_execucoes e where e.status = 'falhou'
          and e.executado_em >= date_trunc('month', now())) as falhas_no_mes,
       public.backup_concluido_no_mes() as concluido_no_mes,
       -- atrasado: passou mais de 1 dia da data programada deste mes sem backup concluido
       (c.ativo and not public.backup_concluido_no_mes()
        and (now() at time zone c.fuso) > date_trunc('month', now() at time zone c.fuso)
              + (c.dia_do_mes - 1) * interval '1 day' + c.hora * interval '1 hour' + interval '1 day') as atrasado
from public.configuracao_backup c where c.id = 1;

-- ---------------------------------------------------------------------
-- 6. Seguranca: so o administrador geral le; ninguem do app grava direto
-- ---------------------------------------------------------------------
alter table public.configuracao_backup enable row level security;
alter table public.historico_backups enable row level security;
drop policy if exists configuracao_backup_ler on public.configuracao_backup;
create policy configuracao_backup_ler on public.configuracao_backup for select to authenticated using (public.e_admin());
drop policy if exists historico_backups_ler on public.historico_backups;
create policy historico_backups_ler on public.historico_backups for select to authenticated using (public.e_admin());

revoke all on public.configuracao_backup, public.historico_backups from anon, authenticated;
grant select on public.configuracao_backup, public.historico_backups to authenticated;
revoke all on public.vw_backup_execucoes, public.vw_backup_situacao from anon, authenticated;
grant select on public.vw_backup_execucoes, public.vw_backup_situacao to authenticated;

revoke all on function public.backup_devido() from public, anon, authenticated;
revoke all on function public.salvar_configuracao_backup(boolean, smallint, smallint, smallint, text, text), public.solicitar_backup() from public, anon;
grant execute on function public.salvar_configuracao_backup(boolean, smallint, smallint, smallint, text, text), public.solicitar_backup() to authenticated;
grant execute on function public.backup_proximo(), public.backup_concluido_no_mes() to authenticated;

-- Historico tambem fica no registro de acoes quando muda a configuracao
drop trigger if exists registrar_configuracao_backup on public.configuracao_backup;
