-- =====================================================================
-- App de Auditorias 5S - Multiunidades
-- 01. Tabelas (no maximo 5): unidades, setores, perguntas, auditorias, respostas
-- =====================================================================

-- gen_random_uuid() ja vem no Postgres 13+ (nao precisa de extensao).

-- ---------------------------------------------------------------------
-- Tipos de auditoria permitidos.
-- AJUSTE AQUI: as opcoes reais ficam hoje no SharePoint e nao vieram no
-- .msapp. Para trocar, altere a lista e rode a migration de novo.
-- ---------------------------------------------------------------------
create or replace function public.tipos_auditoria()
returns text[]
language sql immutable
set search_path = ''
as $$ select array['Oficial', 'Autoauditoria']::text[] $$;

-- ---------------------------------------------------------------------
-- 1. UNIDADES
-- ---------------------------------------------------------------------
create table public.unidades (
  id         smallint generated always as identity primary key,
  codigo     text not null unique check (codigo ~ '^[A-Z0-9_]{2,20}$'),
  nome       text not null unique check (char_length(nome) between 2 and 80),
  ativo      boolean not null default true,
  criado_em  timestamptz not null default now()
);
comment on table public.unidades is 'Unidades da empresa que usam o app.';

-- ---------------------------------------------------------------------
-- 3. PERGUNTAS (criada antes de setores por causa da validacao do checklist)
-- Uma pergunta nunca tem o texto alterado depois de respondida:
-- para mudar, desative e crie outra com versao maior.
-- ---------------------------------------------------------------------
create table public.perguntas (
  id              integer generated always as identity primary key,
  checklist       text not null check (checklist ~ '^[a-z0-9_]{2,40}$'),
  checklist_nome  text not null check (char_length(checklist_nome) between 2 and 80),
  secao           text not null check (char_length(secao) between 2 and 80),
  ordem           smallint not null check (ordem between 1 and 500),
  texto           text not null check (char_length(texto) between 5 and 600),
  instrucao       text check (char_length(instrucao) <= 300),
  versao          smallint not null default 1 check (versao >= 1),
  ativo           boolean not null default true,
  criado_em       timestamptz not null default now()
);
create unique index perguntas_ordem_ativa_uk on public.perguntas (checklist, ordem) where ativo;
create index perguntas_checklist_idx on public.perguntas (checklist) where ativo;
comment on table public.perguntas is 'Perguntas de cada checklist. checklist = codigo que liga ao setor.';

-- ---------------------------------------------------------------------
-- 2. SETORES
-- ---------------------------------------------------------------------
create table public.setores (
  id                  integer generated always as identity primary key,
  unidade_id          smallint not null references public.unidades (id),
  codigo              text check (char_length(codigo) <= 20),
  nome                text not null check (char_length(nome) between 2 and 80),
  checklist           text not null check (checklist ~ '^[a-z0-9_]{2,40}$'),
  responsavel_padrao  text check (char_length(responsavel_padrao) <= 120),
  setor_padrinho_id   integer references public.setores (id),
  ativo               boolean not null default true,
  criado_em           timestamptz not null default now(),
  constraint setores_nome_uk unique (unidade_id, nome),
  constraint setores_id_unidade_uk unique (id, unidade_id),
  constraint setores_padrinho_diferente check (setor_padrinho_id is distinct from id)
);
create index setores_unidade_idx on public.setores (unidade_id) where ativo;
comment on table public.setores is 'Setores e areas comuns de cada unidade. checklist define o formulario.';

-- O checklist do setor precisa existir (ter ao menos uma pergunta ativa).
create or replace function public.tg_setores_valida_checklist()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if not exists (select 1 from public.perguntas p
                 where p.checklist = new.checklist and p.ativo) then
    raise exception 'Checklist "%" nao existe ou nao tem perguntas ativas.', new.checklist
      using errcode = '23514';
  end if;
  if new.setor_padrinho_id is not null and not exists (
       select 1 from public.setores s
       where s.id = new.setor_padrinho_id and s.unidade_id = new.unidade_id) then
    raise exception 'O setor padrinho precisa ser da mesma unidade.' using errcode = '23514';
  end if;
  return new;
end $$;

create trigger setores_valida_checklist
  before insert or update of checklist, setor_padrinho_id, unidade_id on public.setores
  for each row execute function public.tg_setores_valida_checklist();

-- ---------------------------------------------------------------------
-- 4. AUDITORIAS (cabecalho; faz o papel da antiga tabela mestra)
-- Gravada somente pela funcao registrar_auditoria().
-- ---------------------------------------------------------------------
create table public.auditorias (
  id                uuid primary key,
  numero            bigint generated always as identity unique,
  unidade_id        smallint not null references public.unidades (id),
  setor_id          integer not null,
  checklist         text not null,
  tipo_auditoria    text not null check (tipo_auditoria = any (public.tipos_auditoria())),
  auditor_id        uuid not null,
  auditor_email     text not null,
  auditor_nome      text,
  responsavel       text not null check (char_length(btrim(responsavel)) between 2 and 120),
  data_auditoria    date not null,
  qtd_conforme      smallint not null check (qtd_conforme >= 0),
  qtd_nao_conforme  smallint not null check (qtd_nao_conforme >= 0),
  qtd_na            smallint not null check (qtd_na >= 0),
  nota              numeric(6,3) check (nota between 0 and 10),
  observacoes       text check (char_length(observacoes) <= 2000),
  criado_em         timestamptz not null default now(),
  -- cancelamento (exclusao logica, so administrador)
  cancelada_em      timestamptz,
  cancelada_por     text,
  motivo_cancelamento text check (char_length(motivo_cancelamento) <= 500),
  constraint auditorias_setor_da_unidade_fk
    foreign key (setor_id, unidade_id) references public.setores (id, unidade_id),
  constraint auditorias_cancelamento_ck
    check ((cancelada_em is null) = (motivo_cancelamento is null))
);
create index auditorias_unidade_data_idx on public.auditorias (unidade_id, data_auditoria desc);
create index auditorias_setor_data_idx on public.auditorias (setor_id, criado_em desc);
comment on table public.auditorias is 'Uma linha por auditoria enviada. Nota calculada no banco.';

-- ---------------------------------------------------------------------
-- 5. RESPOSTAS
-- ---------------------------------------------------------------------
create table public.respostas (
  auditoria_id  uuid not null references public.auditorias (id) on delete cascade,
  pergunta_id   integer not null references public.perguntas (id),
  resultado     text not null check (resultado in ('C', 'NC', 'NA')),
  comentario    text check (char_length(comentario) <= 500),
  foto_path     text check (char_length(foto_path) <= 200),
  primary key (auditoria_id, pergunta_id),
  constraint respostas_nc_evidencia_ck
    check (resultado <> 'NC' or nullif(btrim(comentario), '') is not null or foto_path is not null)
);
create index respostas_pergunta_idx on public.respostas (pergunta_id);
comment on table public.respostas is 'Uma linha por pergunta respondida em cada auditoria.';

-- Pergunta ja respondida nao pode ter o conteudo alterado (preserva o historico).
create or replace function public.tg_perguntas_protege_historico()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (new.texto, new.checklist, new.secao, new.ordem, new.checklist_nome)
       is distinct from (old.texto, old.checklist, old.secao, old.ordem, old.checklist_nome)
     and exists (select 1 from public.respostas r where r.pergunta_id = old.id) then
    raise exception 'Esta pergunta ja foi usada em auditorias. Desative-a e crie uma nova versao.'
      using errcode = '23514';
  end if;
  return new;
end $$;

create trigger perguntas_protege_historico
  before update on public.perguntas
  for each row execute function public.tg_perguntas_protege_historico();
