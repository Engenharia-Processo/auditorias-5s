-- =====================================================================
-- 06. Cadastros dinamicos, usuarios, auditores, areas comuns,
--     banco de imagens, penalizacao e registro de acoes.
--
-- Roda por cima das migrations 01-05 e PRESERVA os dados existentes:
--   - perfis gravados no login (app_metadata) viram linhas em "usuarios"
--   - quem ja registrou auditoria vira um "auditor" vinculado ao usuario
--   - setor padrinho vira cadastro em "areas_comuns"
--   - fotos antigas (respostas.foto_path) viram linhas em "imagens"
--   - tipos antigos: Oficial -> Auditoria do Mes; Autoauditoria -> Auto Auditoria
--
-- Tabelas apos esta migration:
--   unidades, setores, areas_comuns, auditores, usuarios, usuarios_unidades,
--   perguntas, auditorias, respostas, imagens, penalizacoes, registro_acoes
-- =====================================================================

-- Views antigas dependem de colunas que mudam: recriadas no fim
drop view if exists public.vw_auditorias;
drop view if exists public.vw_conformidade_perguntas;

-- ---------------------------------------------------------------------
-- Tipos de auditoria (requisito: Auto Auditoria e Auditoria do Mes)
-- ---------------------------------------------------------------------
alter table public.auditorias drop constraint if exists auditorias_tipo_auditoria_check;
create or replace function public.tipos_auditoria()
returns text[]
language sql immutable
set search_path = ''
as $$ select array['Auto Auditoria', 'Auditoria do Mês']::text[] $$;
update public.auditorias
   set tipo_auditoria = case tipo_auditoria
                          when 'Oficial' then 'Auditoria do Mês'
                          when 'Autoauditoria' then 'Auto Auditoria'
                          else tipo_auditoria end;
alter table public.auditorias
  add constraint auditorias_tipo_auditoria_check check (tipo_auditoria = any (public.tipos_auditoria()));

-- ---------------------------------------------------------------------
-- USUARIOS (controle de acesso). Senhas ficam so no Supabase Auth,
-- criptografadas; esta tabela nunca guarda senha.
-- ---------------------------------------------------------------------
create table public.usuarios (
  id             uuid primary key references auth.users (id) on delete restrict,
  nome           text not null check (char_length(btrim(nome)) between 2 and 120),
  login          text unique check (login ~ '^[a-z0-9][a-z0-9._-]{2,39}$'),
  email          text check (char_length(email) <= 200),
  perfil         text not null check (perfil in ('admin', 'gestor', 'auditor', 'leitor', 'consulta')),
  ativo          boolean not null default true,
  trocar_senha   boolean not null default false,
  criado_em      timestamptz not null default now(),
  desativado_em  timestamptz,
  constraint usuarios_login_ou_email_ck check (login is not null or email is not null)
);
comment on table public.usuarios is 'Usuarios do app e seus perfis. Inativo = sem acesso a nenhum dado.';

create table public.usuarios_unidades (
  usuario_id  uuid not null references public.usuarios (id) on delete cascade,
  unidade_id  smallint not null references public.unidades (id),
  primary key (usuario_id, unidade_id)
);
comment on table public.usuarios_unidades is 'Unidades liberadas para cada usuario (gestor, auditor, leitor).';

-- ---------------------------------------------------------------------
-- AUDITORES
-- ---------------------------------------------------------------------
create table public.auditores (
  id          integer generated always as identity primary key,
  nome        text not null check (char_length(btrim(nome)) between 2 and 120),
  usuario_id  uuid unique references public.usuarios (id),
  ativo       boolean not null default true,
  criado_em   timestamptz not null default now()
);
comment on table public.auditores is 'Cadastro de auditores. Desativar preserva o historico.';

-- ---------------------------------------------------------------------
-- SETORES: participacao na regra de penalizacao
-- ---------------------------------------------------------------------
alter table public.setores add column participa_penalizacao boolean not null default true;
comment on column public.setores.participa_penalizacao is
  'Se o setor (como padrinho de areas comuns) participa da regra de penalizacao.';

-- ---------------------------------------------------------------------
-- AREAS COMUNS (parametrizacao da penalizacao)
-- A area comum e auditada como um setor; aqui fica a qual setor padrinho
-- ela pertence e os parametros da regra.
-- ---------------------------------------------------------------------
create table public.areas_comuns (
  id                  integer generated always as identity primary key,
  setor_id            integer not null unique references public.setores (id),
  setor_padrinho_id   integer not null references public.setores (id),
  limite_nota         numeric(5,3) not null default 8 check (limite_nota between 0 and 10),
  pontos_penalizacao  numeric(5,3) not null default 1 check (pontos_penalizacao between 0 and 10),
  ativo               boolean not null default true,
  criado_em           timestamptz not null default now(),
  constraint areas_comuns_padrinho_diferente_ck check (setor_id <> setor_padrinho_id)
);
create index areas_comuns_padrinho_idx on public.areas_comuns (setor_padrinho_id) where ativo;
comment on table public.areas_comuns is
  'Areas comuns: abaixo de limite_nota na Auditoria do Mes, o setor padrinho perde pontos_penalizacao na sua Auditoria do Mes.';

create or replace function public.tg_areas_comuns_mesma_unidade()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (select unidade_id from public.setores where id = new.setor_id)
     is distinct from (select unidade_id from public.setores where id = new.setor_padrinho_id) then
    raise exception 'A area comum e o setor padrinho precisam ser da mesma unidade.' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger areas_comuns_mesma_unidade
  before insert or update of setor_id, setor_padrinho_id on public.areas_comuns
  for each row execute function public.tg_areas_comuns_mesma_unidade();

-- Migra setor_padrinho_id antigo para areas_comuns e remove a coluna
insert into public.areas_comuns (setor_id, setor_padrinho_id)
select s.id, s.setor_padrinho_id from public.setores s where s.setor_padrinho_id is not null
on conflict (setor_id) do nothing;

drop trigger if exists setores_valida_checklist on public.setores;
alter table public.setores drop constraint if exists setores_padrinho_diferente;
alter table public.setores drop column setor_padrinho_id;

create or replace function public.tg_setores_valida_checklist()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not exists (select 1 from public.perguntas p where p.checklist = new.checklist and p.ativo) then
    raise exception 'Checklist "%" nao existe ou nao tem perguntas ativas.', new.checklist using errcode = '23514';
  end if;
  return new;
end $$;
create trigger setores_valida_checklist
  before insert or update of checklist on public.setores
  for each row execute function public.tg_setores_valida_checklist();

-- ---------------------------------------------------------------------
-- Migra perfis do login (app_metadata) para a tabela usuarios
-- ---------------------------------------------------------------------
insert into public.usuarios (id, nome, email, perfil)
select u.id,
       left(coalesce(nullif(btrim(u.raw_user_meta_data ->> 'full_name'), ''),
                     nullif(btrim(u.raw_user_meta_data ->> 'name'), ''), split_part(u.email, '@', 1), 'Usuario'), 120),
       u.email,
       u.raw_app_meta_data ->> 'papel_5s'
from auth.users u
where u.raw_app_meta_data ->> 'papel_5s' in ('admin', 'gestor', 'auditor', 'leitor', 'consulta')
on conflict (id) do nothing;

insert into public.usuarios_unidades (usuario_id, unidade_id)
select u.id, (x #>> '{}')::smallint
from auth.users u
join public.usuarios us on us.id = u.id
cross join lateral jsonb_array_elements(
  case when jsonb_typeof(u.raw_app_meta_data -> 'unidades_5s') = 'array'
       then u.raw_app_meta_data -> 'unidades_5s' else '[]'::jsonb end) x
where (x #>> '{}') ~ '^[0-9]{1,4}$'
  and exists (select 1 from public.unidades un where un.id = (x #>> '{}')::smallint)
on conflict do nothing;

-- ---------------------------------------------------------------------
-- AUDITORIAS: auditor cadastrado, usuario que registrou, penalizacao
-- ---------------------------------------------------------------------
alter table public.auditorias rename column auditor_id to usuario_id;
alter table public.auditorias add column auditor_id integer references public.auditores (id);
alter table public.auditorias add column penalizacao numeric(6,3) not null default 0 check (penalizacao >= 0);
alter table public.auditorias add column nota_final numeric(6,3) check (nota_final between 0 and 10);
alter table public.auditorias add constraint auditorias_id_setor_uk unique (id, setor_id);

-- Quem ja registrou auditoria vira auditor vinculado ao seu usuario
insert into public.usuarios (id, nome, email, perfil)
select distinct on (a.usuario_id) a.usuario_id, left(coalesce(a.auditor_nome, split_part(a.auditor_email, '@', 1)), 120),
       a.auditor_email, 'auditor'
from public.auditorias a
where exists (select 1 from auth.users u where u.id = a.usuario_id)
order by a.usuario_id, a.criado_em desc
on conflict (id) do nothing;

insert into public.auditores (nome, usuario_id)
select distinct on (a.usuario_id) us.nome, a.usuario_id
from public.auditorias a join public.usuarios us on us.id = a.usuario_id
order by a.usuario_id
on conflict (usuario_id) do nothing;

update public.auditorias a set auditor_id = au.id
from public.auditores au where au.usuario_id = a.usuario_id and a.auditor_id is null;

update public.auditorias set nota_final = nota where nota_final is null;

alter table public.auditorias add constraint auditorias_usuario_fk foreign key (usuario_id) references public.usuarios (id);
alter table public.auditorias alter column auditor_id set not null;
alter table public.auditorias drop column auditor_email;
alter table public.auditorias drop column auditor_nome;
alter table public.auditorias drop constraint if exists auditorias_cancelamento_ck;
alter table public.auditorias add constraint auditorias_cancelamento_ck
  check ((cancelada_em is null) = (motivo_cancelamento is null));
create index auditorias_auditor_idx on public.auditorias (auditor_id, data_auditoria desc);
create index auditorias_tipo_mes_idx on public.auditorias (setor_id, tipo_auditoria, data_auditoria) where cancelada_em is null;

comment on column public.auditorias.nota is 'Nota calculada pelas respostas (antes das penalizacoes).';
comment on column public.auditorias.nota_final is 'Nota apos penalizacoes. E a nota usada no painel e nos relatorios.';

-- ---------------------------------------------------------------------
-- RESPOSTAS: observacao em todas as perguntas; fotos vao para "imagens"
-- ---------------------------------------------------------------------
alter table public.respostas drop constraint if exists respostas_nc_evidencia_ck;
alter table public.respostas rename column comentario to observacao;

-- ---------------------------------------------------------------------
-- IMAGENS (banco de imagens). O arquivo fica no Storage; aqui ficam os
-- metadados e o caminho. Ate 20 por pergunta (validado no registro).
-- ---------------------------------------------------------------------
create table public.imagens (
  id             uuid primary key default gen_random_uuid(),
  auditoria_id   uuid not null,
  pergunta_id    integer not null,
  setor_id       integer not null,
  usuario_id     uuid references public.usuarios (id),
  nome_arquivo   text not null check (char_length(nome_arquivo) <= 200),
  caminho        text not null unique check (char_length(caminho) <= 300),
  tamanho_bytes  integer check (tamanho_bytes >= 0),
  legenda        text check (char_length(legenda) <= 300),
  criado_em      timestamptz not null default now(),
  constraint imagens_resposta_fk foreign key (auditoria_id, pergunta_id)
    references public.respostas (auditoria_id, pergunta_id) on delete cascade,
  constraint imagens_auditoria_setor_fk foreign key (auditoria_id, setor_id)
    references public.auditorias (id, setor_id) on delete cascade
);
create index imagens_auditoria_idx on public.imagens (auditoria_id, pergunta_id);
comment on table public.imagens is 'Evidencias fotograficas: uma linha por foto, ligada a auditoria, pergunta e setor.';

insert into public.imagens (auditoria_id, pergunta_id, setor_id, usuario_id, nome_arquivo, caminho)
select r.auditoria_id, r.pergunta_id, a.setor_id, a.usuario_id, split_part(r.foto_path, '/', 3), r.foto_path
from public.respostas r join public.auditorias a on a.id = r.auditoria_id
where r.foto_path is not null
on conflict (caminho) do nothing;
alter table public.respostas drop column foto_path;

-- ---------------------------------------------------------------------
-- PENALIZACOES (historico do que foi aplicado em cada auditoria)
-- ---------------------------------------------------------------------
create table public.penalizacoes (
  id                 integer generated always as identity primary key,
  auditoria_id       uuid not null references public.auditorias (id) on delete cascade,
  area_comum_id      integer not null references public.areas_comuns (id),
  auditoria_area_id  uuid not null references public.auditorias (id),
  nota_area          numeric(6,3) not null,
  limite_nota        numeric(5,3) not null,
  pontos             numeric(5,3) not null,
  calculado_em       timestamptz not null default now(),
  constraint penalizacoes_uk unique (auditoria_id, area_comum_id)
);
create index penalizacoes_area_idx on public.penalizacoes (auditoria_area_id);
comment on table public.penalizacoes is
  'Penalizacoes aplicadas na Auditoria do Mes do setor padrinho, com a nota da area comum que as causou.';

-- ---------------------------------------------------------------------
-- REGISTRO DE ACOES (acessos e alteracoes relevantes)
-- ---------------------------------------------------------------------
create table public.registro_acoes (
  id           bigint generated always as identity primary key,
  usuario_id   uuid references public.usuarios (id),
  acao         text not null check (char_length(acao) <= 60),
  tabela       text check (char_length(tabela) <= 60),
  registro_id  text check (char_length(registro_id) <= 80),
  detalhes     jsonb,
  criado_em    timestamptz not null default now()
);
create index registro_acoes_data_idx on public.registro_acoes (criado_em desc);
create index registro_acoes_usuario_idx on public.registro_acoes (usuario_id, criado_em desc);
comment on table public.registro_acoes is 'Historico de acessos e acoes. So o administrador le; ninguem altera.';

-- =====================================================================
-- PERMISSOES: agora lidas da tabela usuarios (efeito imediato ao desativar)
-- =====================================================================
create or replace function public.meu_papel()
returns text
language sql stable
security definer
set search_path = ''
as $$
  select coalesce((select u.perfil from public.usuarios u where u.id = auth.uid() and u.ativo), '')
$$;

create or replace function public.minhas_unidades()
returns smallint[]
language sql stable
security definer
set search_path = ''
as $$
  select coalesce(array(
    select uu.unidade_id from public.usuarios_unidades uu
    join public.usuarios u on u.id = uu.usuario_id
    where uu.usuario_id = auth.uid() and u.ativo
  ), '{}'::smallint[])
$$;

create or replace function public.meu_auditor()
returns integer
language sql stable
security definer
set search_path = ''
as $$
  select a.id from public.auditores a join public.usuarios u on u.id = a.usuario_id
  where a.usuario_id = auth.uid() and a.ativo and u.ativo
$$;

-- Registro de acoes: funcao interna
create or replace function public.registrar_acao(p_acao text, p_tabela text, p_registro text, p_detalhes jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.registro_acoes (usuario_id, acao, tabela, registro_id, detalhes)
  values ((select id from public.usuarios where id = auth.uid()), left(p_acao, 60), left(p_tabela, 60), left(p_registro, 80), p_detalhes)
$$;

-- Gatilho generico: toda inclusao/alteracao de cadastro fica registrada
create or replace function public.tg_registrar_alteracao()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id text;
begin
  if tg_op = 'DELETE' then
    v_id := coalesce(to_jsonb(old) ->> 'id', to_jsonb(old) ->> 'usuario_id');
    perform public.registrar_acao('excluiu', tg_table_name, v_id, to_jsonb(old));
    return old;
  end if;
  v_id := coalesce(to_jsonb(new) ->> 'id', to_jsonb(new) ->> 'usuario_id');
  perform public.registrar_acao(case tg_op when 'INSERT' then 'incluiu' else 'alterou' end, tg_table_name, v_id,
    case tg_op when 'INSERT' then to_jsonb(new)
               else (select jsonb_object_agg(n.key, n.value) from jsonb_each(to_jsonb(new)) n
                     where n.value is distinct from to_jsonb(old) -> n.key) end);
  return new;
end $$;

create trigger registrar_unidades     after insert or update or delete on public.unidades          for each row execute function public.tg_registrar_alteracao();
create trigger registrar_setores      after insert or update or delete on public.setores           for each row execute function public.tg_registrar_alteracao();
create trigger registrar_areas        after insert or update or delete on public.areas_comuns      for each row execute function public.tg_registrar_alteracao();
create trigger registrar_auditores    after insert or update or delete on public.auditores         for each row execute function public.tg_registrar_alteracao();
create trigger registrar_usuarios     after insert or update or delete on public.usuarios          for each row execute function public.tg_registrar_alteracao();
create trigger registrar_usu_unidades after insert or update or delete on public.usuarios_unidades for each row execute function public.tg_registrar_alteracao();
create trigger registrar_perguntas    after insert or update or delete on public.perguntas         for each row execute function public.tg_registrar_alteracao();

-- =====================================================================
-- REGRA DE PENALIZACAO
-- Para cada Auditoria do Mes do setor padrinho no mes: cada area comum
-- ativa dele cuja Auditoria do Mes mais recente no mesmo mes ficou abaixo
-- do limite gera uma penalizacao. A nota da area comum nao e alterada.
-- Recalculada sempre que entra (ou e cancelada) uma Auditoria do Mes do
-- padrinho ou de uma de suas areas comuns.
-- =====================================================================
create or replace function public.recalcular_penalizacoes(p_setor integer, p_mes date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_participa boolean;
  v_aud record;
  v_ini date := date_trunc('month', p_mes)::date;
  v_fim date := (date_trunc('month', p_mes) + interval '1 month')::date;
begin
  select s.participa_penalizacao into v_participa from public.setores s where s.id = p_setor;

  for v_aud in
    select a.id, a.nota from public.auditorias a
    where a.setor_id = p_setor and a.tipo_auditoria = 'Auditoria do Mês' and a.cancelada_em is null
      and a.data_auditoria >= v_ini and a.data_auditoria < v_fim
  loop
    delete from public.penalizacoes where auditoria_id = v_aud.id;

    if coalesce(v_participa, false) then
      insert into public.penalizacoes (auditoria_id, area_comum_id, auditoria_area_id, nota_area, limite_nota, pontos)
      select v_aud.id, ac.id, ult.id, ult.nota_area, ac.limite_nota, ac.pontos_penalizacao
      from public.areas_comuns ac
      join public.setores sa on sa.id = ac.setor_id and sa.ativo
      cross join lateral (
        select a2.id, a2.nota as nota_area from public.auditorias a2
        where a2.setor_id = ac.setor_id and a2.tipo_auditoria = 'Auditoria do Mês' and a2.cancelada_em is null
          and a2.nota is not null and a2.data_auditoria >= v_ini and a2.data_auditoria < v_fim
        order by a2.data_auditoria desc, a2.criado_em desc limit 1) ult
      where ac.setor_padrinho_id = p_setor and ac.ativo and ult.nota_area < ac.limite_nota;
    end if;

    update public.auditorias a
       set penalizacao = coalesce((select sum(p.pontos) from public.penalizacoes p where p.auditoria_id = a.id), 0),
           nota_final = case when a.nota is null then null
                             else greatest(0, a.nota - coalesce((select sum(p.pontos) from public.penalizacoes p where p.auditoria_id = a.id), 0)) end
     where a.id = v_aud.id;
  end loop;
end $$;

-- Chamada apos registrar/cancelar: recalcula o padrinho afetado
create or replace function public.aplicar_regra_penalizacao(p_auditoria uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_setor integer;
  v_mes date;
  v_tipo text;
  v_padrinho integer;
begin
  select a.setor_id, a.data_auditoria, a.tipo_auditoria into v_setor, v_mes, v_tipo
  from public.auditorias a where a.id = p_auditoria;
  if v_tipo is distinct from 'Auditoria do Mês' then return; end if;

  -- a propria auditoria (caso seja de um setor padrinho)
  perform public.recalcular_penalizacoes(v_setor, v_mes);
  -- o padrinho (caso esta seja de uma area comum)
  for v_padrinho in select ac.setor_padrinho_id from public.areas_comuns ac where ac.setor_id = v_setor loop
    perform public.recalcular_penalizacoes(v_padrinho, v_mes);
  end loop;
end $$;

-- Recalcula o que ja existe (dados migrados)
do $$
declare r record;
begin
  for r in select distinct a.setor_id, date_trunc('month', a.data_auditoria)::date as mes
           from public.auditorias a where a.tipo_auditoria = 'Auditoria do Mês' loop
    perform public.recalcular_penalizacoes(r.setor_id, r.mes);
  end loop;
end $$;

-- =====================================================================
-- REGISTRAR AUDITORIA (unico caminho de gravacao)
-- {
--   "id": uuid, "unidade_id": 1, "setor_id": 10,
--   "tipo_auditoria": "Auditoria do Mês", "responsavel": "...", "observacoes": "...",
--   "respostas": [ { "pergunta_id": 1, "resultado": "C|NC|NA", "observacao": "...",
--                    "imagens": [ { "caminho": "1/<auditoria>/<pergunta>/<uuid>.jpg",
--                                   "nome_arquivo": "IMG_001.jpg", "legenda": "..." } ] } ]
-- }
-- =====================================================================
drop function if exists public.registrar_auditoria(jsonb);
create or replace function public.registrar_auditoria(dados jsonb)
returns table (auditoria_id uuid, numero bigint, unidade text, setor text, tipo_auditoria text,
               auditor text, data_auditoria date, nota numeric, penalizacao numeric, nota_final numeric,
               qtd_conforme int, qtd_nao_conforme int, qtd_na int, qtd_imagens int)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id        uuid;
  v_unidade   smallint;
  v_setor     integer;
  v_checklist text;
  v_tipo      text := btrim(coalesce(dados ->> 'tipo_auditoria', ''));
  v_resp      text := btrim(coalesce(dados ->> 'responsavel', ''));
  v_obs       text := nullif(btrim(coalesce(dados ->> 'observacoes', '')), '');
  v_uid       uuid := auth.uid();
  v_auditor   integer;
  v_c int; v_nc int; v_na int; v_img int;
  v_lista     text;
  v_nota      numeric(6,3);
  v_numero    bigint;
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

  -- Respostas e imagens normalizadas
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

  -- Nao conforme exige observacao ou ao menos uma foto
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_lista
  from pg_temp.tmp_resp t join public.perguntas p on p.id = t.pergunta_id
  where t.resultado = 'NC' and t.observacao is null
    and not exists (select 1 from pg_temp.tmp_img i where i.pergunta_id = t.pergunta_id);
  if v_lista is not null then
    raise exception 'Itens Nao conforme sem observacao nem foto: %.', v_lista using errcode = '22023';
  end if;

  -- Fotos: ate 20 por pergunta
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_lista
  from (select pergunta_id from pg_temp.tmp_img group by pergunta_id having count(*) > 20) x
  join public.perguntas p on p.id = x.pergunta_id;
  if v_lista is not null then
    raise exception 'Mais de 20 fotos nas perguntas: %.', v_lista using errcode = '22023';
  end if;

  -- Fotos: caminho desta auditoria/pergunta, sem repeticao, ja enviadas ao Storage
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

  -- Nota = Conformes / (Conformes + Nao conformes) x 10. N/A fica fora.
  select count(*) filter (where resultado = 'C'), count(*) filter (where resultado = 'NC'), count(*) filter (where resultado = 'NA')
    into v_c, v_nc, v_na from pg_temp.tmp_resp;
  select count(*) into v_img from pg_temp.tmp_img;
  v_nota := case when v_c + v_nc > 0 then round(v_c::numeric / (v_c + v_nc) * 10, 3) end;

  insert into public.auditorias (
    id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel, data_auditoria,
    qtd_conforme, qtd_nao_conforme, qtd_na, nota, penalizacao, nota_final, observacoes)
  values (
    v_id, v_unidade, v_setor, v_checklist, v_tipo, v_uid, v_auditor, v_resp, (now() at time zone 'America/Sao_Paulo')::date,
    v_c, v_nc, v_na, v_nota, 0, v_nota, v_obs)
  returning auditorias.numero into v_numero;

  insert into public.respostas (auditoria_id, pergunta_id, resultado, observacao)
  select v_id, t.pergunta_id, t.resultado, t.observacao from pg_temp.tmp_resp t;

  insert into public.imagens (auditoria_id, pergunta_id, setor_id, usuario_id, nome_arquivo, caminho, tamanho_bytes, legenda)
  select v_id, i.pergunta_id, v_setor, v_uid, i.nome_arquivo, i.caminho,
         (select (o.metadata ->> 'size')::integer from storage.objects o where o.bucket_id = 'fotos' and o.name = i.caminho),
         i.legenda
  from pg_temp.tmp_img i;

  perform public.aplicar_regra_penalizacao(v_id);
  perform public.registrar_acao('registrou auditoria', 'auditorias', v_id::text,
    jsonb_build_object('numero', v_numero, 'setor_id', v_setor, 'tipo', v_tipo));

  return query
  select a.id, a.numero, u.nome, s.nome, a.tipo_auditoria, au.nome, a.data_auditoria,
         a.nota, a.penalizacao, a.nota_final, a.qtd_conforme::int, a.qtd_nao_conforme::int, a.qtd_na::int, v_img
  from public.auditorias a
  join public.unidades u on u.id = a.unidade_id
  join public.setores s on s.id = a.setor_id
  join public.auditores au on au.id = a.auditor_id
  where a.id = v_id;
end $$;

-- Cancelamento: tambem recalcula a penalizacao afetada
create or replace function public.cancelar_auditoria(p_id uuid, p_motivo text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_setor integer; v_mes date; v_padrinho integer;
begin
  if not public.e_admin() then
    raise exception 'Somente o administrador do 5S pode cancelar auditorias.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_motivo, ''))) < 5 then
    raise exception 'Informe o motivo do cancelamento.' using errcode = '22023';
  end if;
  update public.auditorias
     set cancelada_em = now(),
         cancelada_por = (select coalesce(u.login, u.email, u.nome) from public.usuarios u where u.id = auth.uid()),
         motivo_cancelamento = left(btrim(p_motivo), 500)
   where id = p_id and cancelada_em is null
  returning setor_id, data_auditoria into v_setor, v_mes;
  if not found then
    raise exception 'Auditoria nao encontrada ou ja cancelada.' using errcode = '22023';
  end if;
  delete from public.penalizacoes where auditoria_id = p_id;
  update public.auditorias set penalizacao = 0, nota_final = nota where id = p_id;
  for v_padrinho in select ac.setor_padrinho_id from public.areas_comuns ac where ac.setor_id = v_setor loop
    perform public.recalcular_penalizacoes(v_padrinho, v_mes);
  end loop;
  perform public.registrar_acao('cancelou auditoria', 'auditorias', p_id::text, jsonb_build_object('motivo', p_motivo));
end $$;

-- =====================================================================
-- GESTAO DE USUARIOS (a criacao do login fica na Edge Function
-- gerenciar-usuario, que usa a chave de servico no servidor)
-- =====================================================================
drop function if exists public.admin_listar_usuarios();
drop function if exists public.admin_definir_acesso(uuid, text, smallint[]);

create or replace function public.admin_listar_usuarios()
returns table (id uuid, nome text, login text, email text, perfil text, ativo boolean, trocar_senha boolean,
               unidades smallint[], auditor_id integer, auditor text, ultimo_acesso timestamptz, criado_em timestamptz)
language plpgsql stable
security definer
set search_path = ''
as $$
begin
  if not public.e_admin() then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;
  return query
  select u.id, u.nome, u.login, u.email, u.perfil, u.ativo, u.trocar_senha,
         coalesce(array(select uu.unidade_id from public.usuarios_unidades uu where uu.usuario_id = u.id order by 1), '{}'),
         a.id, a.nome, au.last_sign_in_at, u.criado_em
  from public.usuarios u
  left join public.auditores a on a.usuario_id = u.id
  left join auth.users au on au.id = u.id
  order by u.ativo desc, u.nome;
end $$;

create or replace function public.admin_salvar_usuario(p_id uuid, p_nome text, p_perfil text, p_ativo boolean,
                                                      p_unidades smallint[], p_auditor_id integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_unid smallint[] := coalesce(p_unidades, '{}');
begin
  if not public.e_admin() then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;
  if p_perfil not in ('admin', 'gestor', 'auditor', 'leitor', 'consulta') then
    raise exception 'Perfil invalido.' using errcode = '22023';
  end if;
  if p_perfil in ('gestor', 'auditor', 'leitor') and cardinality(v_unid) = 0 then
    raise exception 'Escolha ao menos uma unidade para este perfil.' using errcode = '22023';
  end if;
  if p_id = auth.uid() and (p_perfil <> 'admin' or not p_ativo) then
    raise exception 'Voce nao pode tirar o seu proprio acesso de administrador.' using errcode = '22023';
  end if;
  if (p_perfil <> 'admin' or not p_ativo)
     and exists (select 1 from public.usuarios where id = p_id and perfil = 'admin' and ativo)
     and (select count(*) from public.usuarios where perfil = 'admin' and ativo) <= 1 then
    raise exception 'Este e o ultimo administrador ativo. Defina outro antes.' using errcode = '22023';
  end if;
  if p_auditor_id is not null and exists (
       select 1 from public.auditores where id = p_auditor_id and usuario_id is not null and usuario_id <> p_id) then
    raise exception 'Este auditor ja esta vinculado a outro usuario.' using errcode = '22023';
  end if;

  update public.usuarios
     set nome = btrim(p_nome), perfil = p_perfil, ativo = p_ativo,
         desativado_em = case when p_ativo then null else coalesce(desativado_em, now()) end
   where id = p_id;
  if not found then
    raise exception 'Usuario nao encontrado.' using errcode = '22023';
  end if;

  delete from public.usuarios_unidades
   where usuario_id = p_id and (p_perfil in ('admin', 'consulta') or not (unidade_id = any (v_unid)));
  if p_perfil not in ('admin', 'consulta') then
    insert into public.usuarios_unidades (usuario_id, unidade_id)
    select p_id, x from unnest(v_unid) x on conflict do nothing;
  end if;

  update public.auditores set usuario_id = null where usuario_id = p_id and id is distinct from p_auditor_id;
  if p_auditor_id is not null then
    update public.auditores set usuario_id = p_id where id = p_auditor_id;
  end if;
end $$;

-- O proprio usuario confirma que trocou a senha temporaria
create or replace function public.confirmar_troca_senha()
returns void
language sql
security definer
set search_path = ''
as $$
  update public.usuarios set trocar_senha = false where id = auth.uid();
$$;

-- Registro de acesso (chamado pelo app ao entrar)
create or replace function public.registrar_acesso()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.usuarios where id = auth.uid()) then
    perform public.registrar_acao('entrou no sistema', 'usuarios', auth.uid()::text, null);
  end if;
end $$;

-- Meu perfil (o app usa para montar menus e telas)
create or replace function public.meu_perfil()
returns table (id uuid, nome text, login text, email text, perfil text, ativo boolean, trocar_senha boolean,
               unidades smallint[], auditor_id integer, auditor text)
language sql stable
security definer
set search_path = ''
as $$
  select u.id, u.nome, u.login, u.email, u.perfil, u.ativo, u.trocar_senha,
         coalesce(array(select uu.unidade_id from public.usuarios_unidades uu where uu.usuario_id = u.id order by 1), '{}'),
         a.id, a.nome
  from public.usuarios u
  left join public.auditores a on a.usuario_id = u.id and a.ativo
  where u.id = auth.uid()
$$;

-- =====================================================================
-- STORAGE: caminho novo <unidade>/<auditoria>/<pergunta>/<uuid>.jpg
-- (o formato antigo <unidade>/<auditoria>/<pergunta>.jpg continua aceito)
-- =====================================================================
create or replace function public.unidade_do_caminho(p_caminho text)
returns smallint
language sql immutable
set search_path = ''
as $$
  select case when p_caminho ~ '^[0-9]{1,4}/[0-9a-f-]{36}/[0-9]{1,9}/[0-9a-f-]{36}\.(jpg|webp)$'
                or p_caminho ~ '^[0-9]{1,4}/[0-9a-f-]{36}/[0-9]{1,9}\.(jpg|webp)$'
              then split_part(p_caminho, '/', 1)::smallint end
$$;

-- =====================================================================
-- RLS das tabelas novas
-- =====================================================================
alter table public.usuarios          enable row level security;
alter table public.usuarios_unidades enable row level security;
alter table public.auditores         enable row level security;
alter table public.areas_comuns      enable row level security;
alter table public.imagens           enable row level security;
alter table public.penalizacoes      enable row level security;
alter table public.registro_acoes    enable row level security;

revoke all on public.usuarios, public.usuarios_unidades, public.auditores, public.areas_comuns,
              public.imagens, public.penalizacoes, public.registro_acoes from anon, authenticated;
grant select on public.usuarios, public.usuarios_unidades, public.auditores, public.areas_comuns,
               public.imagens, public.penalizacoes, public.registro_acoes to authenticated;
grant insert, update on public.auditores, public.areas_comuns to authenticated;

-- usuarios: cada um ve o seu; admin ve todos. Alteracao so pelas funcoes.
create policy usuarios_ler on public.usuarios for select to authenticated
  using (id = auth.uid() or public.e_admin());
create policy usuarios_unidades_ler on public.usuarios_unidades for select to authenticated
  using (usuario_id = auth.uid() or public.e_admin());

-- auditores: quem tem perfil ve (filtros e relatorios); admin cadastra
create policy auditores_ler on public.auditores for select to authenticated
  using (public.meu_papel() <> '');
create policy auditores_admin_inserir on public.auditores for insert to authenticated
  with check (public.e_admin());
create policy auditores_admin_alterar on public.auditores for update to authenticated
  using (public.e_admin()) with check (public.e_admin());

-- areas comuns: quem tem perfil ve; admin cadastra
create policy areas_comuns_ler on public.areas_comuns for select to authenticated
  using (public.meu_papel() <> '');
create policy areas_comuns_admin_inserir on public.areas_comuns for insert to authenticated
  with check (public.e_admin());
create policy areas_comuns_admin_alterar on public.areas_comuns for update to authenticated
  using (public.e_admin()) with check (public.e_admin());

-- imagens e penalizacoes: quem ve o detalhe da unidade
create policy imagens_ler on public.imagens for select to authenticated
  using (exists (select 1 from public.auditorias a where a.id = auditoria_id and public.pode_ver_unidade(a.unidade_id)));
create policy penalizacoes_ler on public.penalizacoes for select to authenticated
  using (exists (select 1 from public.auditorias a where a.id = auditoria_id and public.pode_ver_unidade(a.unidade_id)));

-- registro de acoes: so administrador le; ninguem grava direto
create policy registro_acoes_ler on public.registro_acoes for select to authenticated
  using (public.e_admin());

-- Funcoes: so usuarios logados; internas ficam fechadas
revoke execute on function public.registrar_acao(text, text, text, jsonb), public.recalcular_penalizacoes(integer, date),
  public.aplicar_regra_penalizacao(uuid), public.tg_registrar_alteracao(), public.tg_areas_comuns_mesma_unidade()
  from public, anon, authenticated;
revoke execute on function public.registrar_auditoria(jsonb), public.cancelar_auditoria(uuid, text),
  public.admin_listar_usuarios(), public.admin_salvar_usuario(uuid, text, text, boolean, smallint[], integer),
  public.confirmar_troca_senha(), public.registrar_acesso(), public.meu_perfil(), public.meu_auditor(),
  public.unidade_do_caminho(text), public.tipos_auditoria(), public.meu_papel(), public.minhas_unidades()
  from public, anon;
grant execute on function public.registrar_auditoria(jsonb), public.cancelar_auditoria(uuid, text),
  public.admin_listar_usuarios(), public.admin_salvar_usuario(uuid, text, text, boolean, smallint[], integer),
  public.confirmar_troca_senha(), public.registrar_acesso(), public.meu_perfil(), public.meu_auditor(),
  public.unidade_do_caminho(text), public.tipos_auditoria(), public.meu_papel(), public.minhas_unidades()
  to authenticated;

-- =====================================================================
-- VIEWS DO PAINEL (sem fotos, observacoes ou e-mails)
-- =====================================================================
create or replace view public.vw_auditorias
with (security_invoker = false, security_barrier = true)
as
select a.id, a.numero,
       a.unidade_id, u.nome as unidade,
       a.setor_id, s.nome as setor,
       a.checklist,
       (select p.checklist_nome from public.perguntas p where p.checklist = a.checklist order by p.ativo desc, p.id limit 1) as checklist_nome,
       a.tipo_auditoria,
       a.auditor_id, au.nome as auditor,
       a.responsavel, a.data_auditoria,
       date_trunc('month', a.data_auditoria)::date as mes,
       a.qtd_conforme, a.qtd_nao_conforme, a.qtd_na,
       a.nota, a.penalizacao, a.nota_final,
       exists (select 1 from public.areas_comuns ac where ac.setor_id = a.setor_id and ac.ativo) as area_comum,
       a.criado_em
from public.auditorias a
join public.unidades u on u.id = a.unidade_id
join public.setores s on s.id = a.setor_id
join public.auditores au on au.id = a.auditor_id
where a.cancelada_em is null and public.pode_consultar(a.unidade_id);

create or replace view public.vw_conformidade_perguntas
with (security_invoker = false, security_barrier = true)
as
select a.unidade_id, u.nome as unidade, a.setor_id, s.nome as setor, a.checklist, a.tipo_auditoria, a.auditor_id,
       date_trunc('month', a.data_auditoria)::date as mes,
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
group by a.unidade_id, u.nome, a.setor_id, s.nome, a.checklist, a.tipo_auditoria, a.auditor_id,
         date_trunc('month', a.data_auditoria), p.id, p.ordem, p.secao, p.texto;

-- Penalizacoes detalhadas (painel e relatorio)
create or replace view public.vw_penalizacoes
with (security_invoker = false, security_barrier = true)
as
select pe.id, pe.auditoria_id, a.numero, a.unidade_id, u.nome as unidade,
       a.setor_id as setor_padrinho_id, sp.nome as setor_padrinho,
       ac.setor_id as area_comum_setor_id, sa.nome as area_comum,
       pe.auditoria_area_id, aa.numero as numero_auditoria_area,
       pe.nota_area, pe.limite_nota, pe.pontos,
       a.data_auditoria, date_trunc('month', a.data_auditoria)::date as mes
from public.penalizacoes pe
join public.auditorias a on a.id = pe.auditoria_id
join public.auditorias aa on aa.id = pe.auditoria_area_id
join public.areas_comuns ac on ac.id = pe.area_comum_id
join public.setores sp on sp.id = a.setor_id
join public.setores sa on sa.id = ac.setor_id
join public.unidades u on u.id = a.unidade_id
where a.cancelada_em is null and public.pode_consultar(a.unidade_id);

revoke all on public.vw_auditorias, public.vw_conformidade_perguntas, public.vw_penalizacoes from anon, public;
grant select on public.vw_auditorias, public.vw_conformidade_perguntas, public.vw_penalizacoes to authenticated;
