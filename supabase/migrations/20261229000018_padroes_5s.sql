-- =====================================================================
-- 18. PADROES 5S, DOCUMENTO DA AUDITORIA E LIBERACAO DA IMPRESSAO (v1.10.0)
--  * Foto Padrao e Etiqueta Padrao de Identificacao: cadastro no Admin
--    (permissao nova padroes.editar, administrativa: so o Administrador
--    Mestre concede), consulta sem login apenas dos itens ATIVOS.
--  * Toda gravacao gera uma versao nova; a anterior fica no historico.
--    Nada e apagado: retirar = desativar.
--  * Arquivos no bucket privado "padroes". Sem login so se le a imagem
--    de um padrao ativo. O arquivo original da etiqueta so quem gerencia.
--    Sem politica de UPDATE nem DELETE: arquivo enviado nao muda.
--  * Painel Publico: documento da auditoria e liberacao da impressao e da
--    exportacao (todas as avaliacoes previstas do mes concluidas e o
--    resultado do mes liberado pela administracao).
--    Sem login o documento sai sem nomes de pessoas e sem observacoes.
-- So acrescenta: nenhuma tabela existente muda; a visao publica do
-- historico ganha uma coluna no fim (id da auditoria), sem tirar nada.
-- =====================================================================

insert into public.permissoes (codigo, grupo, nome, descricao, niveis, rotulos_niveis, administrativa, exclusiva, nivel_maximo_agente, ordem) values
  ('padroes', 'Administração', 'Padrões 5S: gerenciar',
   'Cadastrar, editar, ativar e desativar as fotos padrão e as etiquetas padrão de identificação (Admin › Padrões 5S).',
   array['editar'], '{"editar": "gerenciar os Padrões 5S (Admin › Padrões 5S)"}', true, false, null, 54);

-- ---------------------------------------------------------------------
-- 1. TABELAS
-- ---------------------------------------------------------------------
create table public.padroes_fotos (
  id                   uuid primary key,
  nome                 text not null check (char_length(btrim(nome)) between 2 and 120),
  descricao            text check (char_length(descricao) <= 1000),
  categoria            text not null check (char_length(btrim(categoria)) between 2 and 60),
  unidade_id           smallint references public.unidades (id),
  setor_id             integer references public.setores (id),
  imagens              jsonb not null check (jsonb_typeof(imagens) = 'array' and jsonb_array_length(imagens) between 1 and 6),
  permite_foto_usuario boolean not null default false,
  situacao             text not null default 'ativo' check (situacao in ('ativo', 'inativo')),
  versao               integer not null default 1 check (versao >= 1),
  incluido_em          timestamptz not null default now(),
  incluido_por         uuid references public.usuarios (id),
  atualizado_em        timestamptz not null default now(),
  atualizado_por       uuid references public.usuarios (id)
);
comment on table public.padroes_fotos is 'Fotos padrao oficiais (Padroes 5S). Consulta publica so das ativas. Cada gravacao = versao nova.';

create table public.padroes_etiquetas (
  id               uuid primary key,
  nome             text not null check (char_length(btrim(nome)) between 2 and 120),
  descricao        text check (char_length(descricao) <= 1000),
  categoria        text not null check (char_length(btrim(categoria)) between 2 and 60),
  unidade_id       smallint references public.unidades (id),
  setor_id         integer references public.setores (id),
  largura_mm       numeric(7,2) not null check (largura_mm between 5 and 1200),
  altura_mm        numeric(7,2) not null check (altura_mm between 5 and 1200),
  unidade_medida   text not null default 'cm' check (unidade_medida in ('cm', 'mm')),
  orientacao       text not null check (orientacao in ('retrato', 'paisagem')),
  copias_folha     smallint not null default 1 check (copias_folha between 1 and 60),
  arquivo_caminho  text not null,
  arquivo_nome     text not null check (char_length(arquivo_nome) between 1 and 200),
  arquivo_tipo     text not null check (arquivo_tipo in ('xlsx', 'pptx', 'docx', 'pdf')),
  arquivo_tamanho  integer not null check (arquivo_tamanho between 1 and 10485760),
  modelo           jsonb check (modelo is null or jsonb_typeof(modelo) = 'object'),
  campos           jsonb not null default '[]'::jsonb check (jsonb_typeof(campos) = 'array'),
  leitura          jsonb not null check (jsonb_typeof(leitura) = 'object'),
  orientacoes      text check (char_length(orientacoes) <= 1500),
  situacao         text not null default 'rascunho' check (situacao in ('rascunho', 'ativo', 'inativo')),
  versao           integer not null default 1 check (versao >= 1),
  incluido_em      timestamptz not null default now(),
  incluido_por     uuid references public.usuarios (id),
  atualizado_em    timestamptz not null default now(),
  atualizado_por   uuid references public.usuarios (id),
  -- so fica disponivel o modelo que o app conseguiu interpretar
  constraint padroes_etiquetas_ativo_interpretado_ck check (situacao <> 'ativo' or (modelo is not null and leitura ->> 'status' = 'interpretado'))
);
comment on table public.padroes_etiquetas is
  'Etiquetas padrao de identificacao. Modelo interpretado do arquivo original (protegido). So os campos liberados mudam.';

create table public.padroes_versoes (
  tipo           text not null check (tipo in ('foto', 'etiqueta')),
  padrao_id      uuid not null,
  versao         integer not null,
  dados          jsonb not null,
  motivo         text not null,
  registrado_em  timestamptz not null default now(),
  registrado_por uuid references public.usuarios (id),
  primary key (tipo, padrao_id, versao)
);
comment on table public.padroes_versoes is 'Historico de versoes dos Padroes 5S (copia de cada versao gravada). Nunca apagado.';

create table public.padroes_uso (
  dia       date not null,
  tipo      text not null check (tipo in ('foto', 'etiqueta')),
  padrao_id uuid not null,
  acao      text not null check (acao in ('ver', 'imprimir', 'exportar')),
  qtd       integer not null default 0,
  primary key (dia, tipo, padrao_id, acao)
);
comment on table public.padroes_uso is 'Contagem diaria de consultas, impressoes e exportacoes dos Padroes 5S (sem dados de quem usou).';

alter table public.padroes_fotos enable row level security;
alter table public.padroes_etiquetas enable row level security;
alter table public.padroes_versoes enable row level security;
alter table public.padroes_uso enable row level security;
revoke all on public.padroes_fotos, public.padroes_etiquetas, public.padroes_versoes, public.padroes_uso from anon, authenticated;
grant select on public.padroes_fotos, public.padroes_etiquetas, public.padroes_versoes, public.padroes_uso to authenticated;
create policy padroes_fotos_gerenciar on public.padroes_fotos for select to authenticated using (public.tem_permissao('padroes.editar'));
create policy padroes_etiquetas_gerenciar on public.padroes_etiquetas for select to authenticated using (public.tem_permissao('padroes.editar'));
create policy padroes_versoes_gerenciar on public.padroes_versoes for select to authenticated using (public.tem_permissao('padroes.editar'));
create policy padroes_uso_gerenciar on public.padroes_uso for select to authenticated using (public.tem_permissao('padroes.editar'));

create trigger registrar_padroes_fotos after insert or update or delete on public.padroes_fotos
  for each row execute function public.tg_registrar_alteracao();
create trigger registrar_padroes_etiquetas after insert or update or delete on public.padroes_etiquetas
  for each row execute function public.tg_registrar_alteracao();

-- Historico e versao: ninguem apaga nem troca o que ja foi gravado
create or replace function public.tg_padroes_sem_apagar()
returns trigger language plpgsql set search_path = ''
as $$
begin
  raise exception 'Os Padrões 5S não são apagados: desative o item para retirá-lo de circulação.' using errcode = '42501';
end $$;
create trigger padroes_fotos_sem_apagar before delete on public.padroes_fotos for each row execute function public.tg_padroes_sem_apagar();
create trigger padroes_etiquetas_sem_apagar before delete on public.padroes_etiquetas for each row execute function public.tg_padroes_sem_apagar();
create trigger padroes_versoes_sem_mudar before update or delete on public.padroes_versoes for each row execute function public.tg_padroes_sem_apagar();

-- ---------------------------------------------------------------------
-- 2. ARQUIVOS (bucket privado "padroes")
--   fotos/<id>/v<versao>/<n>.<jpg|png|webp>
--   etiquetas/<id>/v<versao>/original.<xlsx|pptx|docx|pdf>   (protegido)
--   etiquetas/<id>/v<versao>/img<n>.<png|jpg|...>            (imagens do modelo)
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('padroes', 'padroes', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'image/gif',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'application/pdf'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- A imagem pode ser vista sem login? So se faz parte de um padrao ATIVO, na versao em uso.
create or replace function public.padrao_arquivo_publico(p_caminho text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select p_caminho is not null and p_caminho !~ '/original\.' and (
    exists (select 1 from public.padroes_fotos f, jsonb_array_elements(f.imagens) i
            where f.situacao = 'ativo' and i ->> 'caminho' = p_caminho)
    or exists (select 1 from public.padroes_etiquetas e, jsonb_array_elements(coalesce(e.modelo -> 'imagens', '[]'::jsonb)) i
               where e.situacao = 'ativo' and i ->> 'caminho' = p_caminho))
$$;
-- O caminho enviado tem o formato aceito?
create or replace function public.padrao_caminho_valido(p_caminho text)
returns boolean language sql immutable set search_path = ''
as $$
  select coalesce(p_caminho ~ '^fotos/[0-9a-f-]{36}/v[0-9]{1,5}/[0-9]{1,2}\.(jpg|png|webp)$'
               or p_caminho ~ '^etiquetas/[0-9a-f-]{36}/v[0-9]{1,5}/(original\.(xlsx|pptx|docx|pdf)|img[0-9]{1,2}\.(png|jpg|jpeg|gif|webp))$', false)
$$;

create policy padroes_ver_publico on storage.objects for select to anon, authenticated
  using (bucket_id = 'padroes' and public.padrao_arquivo_publico(name));
create policy padroes_ver_gerenciar on storage.objects for select to authenticated
  using (bucket_id = 'padroes' and public.tem_permissao('padroes.editar'));
create policy padroes_enviar on storage.objects for insert to authenticated
  with check (bucket_id = 'padroes' and public.tem_permissao('padroes.editar') and public.padrao_caminho_valido(name));
-- Sem politica de UPDATE e DELETE no bucket padroes: o original e as versoes nao mudam.

-- ---------------------------------------------------------------------
-- 3. GRAVACAO (Admin › Padroes 5S)
-- ---------------------------------------------------------------------
create or replace function public.validar_local_padrao(p_unidade smallint, p_setor integer)
returns void language plpgsql stable set search_path = ''
as $$
begin
  if p_unidade is not null and not exists (select 1 from public.unidades u where u.id = p_unidade) then
    raise exception 'Unidade não encontrada.' using errcode = '22023';
  end if;
  if p_setor is not null and not exists (select 1 from public.setores s where s.id = p_setor and (p_unidade is null or s.unidade_id = p_unidade)) then
    raise exception 'O setor não pertence à unidade escolhida.' using errcode = '22023';
  end if;
end $$;

-- dados: {id, nome, descricao, categoria, unidade_id, setor_id, imagens:[{caminho, largura, altura}], permite_foto_usuario, versao, motivo}
-- "versao" = a versao nova que o app gravou nos caminhos (atual + 1; 1 para cadastro novo)
create or replace function public.salvar_padrao_foto(dados jsonb)
returns integer language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; v_antes public.padroes_fotos; v_versao integer; v_img jsonb; v_un smallint; v_setor integer; v_novo public.padroes_fotos;
begin
  if not public.tem_permissao('padroes.editar') then
    raise exception 'Sem permissão para gerenciar os Padrões 5S.' using errcode = '42501';
  end if;
  v_id := (dados ->> 'id')::uuid;
  v_versao := (dados ->> 'versao')::integer;
  v_un := nullif(dados ->> 'unidade_id', '')::smallint;
  v_setor := nullif(dados ->> 'setor_id', '')::integer;
  perform public.validar_local_padrao(v_un, v_setor);
  select * into v_antes from public.padroes_fotos f where f.id = v_id for update;
  if v_versao is distinct from coalesce(v_antes.versao, 0) + 1 then
    raise exception 'Este padrão foi alterado por outra pessoa. Abra de novo e repita.' using errcode = '40001';
  end if;
  if jsonb_typeof(dados -> 'imagens') <> 'array' or jsonb_array_length(dados -> 'imagens') not between 1 and 6 then
    raise exception 'Envie de 1 a 6 fotos para o padrão.' using errcode = '22023';
  end if;
  for v_img in select * from jsonb_array_elements(dados -> 'imagens') loop
    if not public.padrao_caminho_valido(v_img ->> 'caminho') or (v_img ->> 'caminho') not like 'fotos/' || v_id || '/v%' then
      raise exception 'Foto com endereço inválido.' using errcode = '22023';
    end if;
  end loop;
  if v_antes.id is null then
    insert into public.padroes_fotos (id, nome, descricao, categoria, unidade_id, setor_id, imagens, permite_foto_usuario, situacao, versao, incluido_por, atualizado_por)
    values (v_id, btrim(dados ->> 'nome'), nullif(btrim(coalesce(dados ->> 'descricao', '')), ''), btrim(dados ->> 'categoria'), v_un, v_setor,
            (select jsonb_agg(jsonb_build_object('caminho', i ->> 'caminho', 'largura', (i ->> 'largura')::int, 'altura', (i ->> 'altura')::int)) from jsonb_array_elements(dados -> 'imagens') i),
            coalesce((dados ->> 'permite_foto_usuario')::boolean, false), 'ativo', 1, public.usuario_atual(), public.usuario_atual())
    returning * into v_novo;
  else
    update public.padroes_fotos f
       set nome = btrim(dados ->> 'nome'), descricao = nullif(btrim(coalesce(dados ->> 'descricao', '')), ''), categoria = btrim(dados ->> 'categoria'),
           unidade_id = v_un, setor_id = v_setor,
           imagens = (select jsonb_agg(jsonb_build_object('caminho', i ->> 'caminho', 'largura', (i ->> 'largura')::int, 'altura', (i ->> 'altura')::int)) from jsonb_array_elements(dados -> 'imagens') i),
           permite_foto_usuario = coalesce((dados ->> 'permite_foto_usuario')::boolean, false),
           versao = v_versao, atualizado_em = now(), atualizado_por = public.usuario_atual()
     where f.id = v_id returning * into v_novo;
  end if;
  insert into public.padroes_versoes (tipo, padrao_id, versao, dados, motivo, registrado_por)
  values ('foto', v_id, v_versao, to_jsonb(v_novo), coalesce(nullif(btrim(dados ->> 'motivo'), ''), case when v_antes.id is null then 'Cadastro' else 'Edição' end), public.usuario_atual());
  perform public.registrar_acao(case when v_antes.id is null then 'cadastrou foto padrão' else 'editou foto padrão' end, 'padroes_fotos', v_id::text,
    jsonb_build_object('versao', v_versao, 'nome', v_novo.nome));
  return v_versao;
end $$;

-- dados: {id, nome, descricao, categoria, unidade_id, setor_id, largura_mm, altura_mm, unidade_medida, orientacao, copias_folha,
--         arquivo_caminho, arquivo_nome, arquivo_tipo, arquivo_tamanho, modelo, campos, leitura, orientacoes, versao, motivo}
create or replace function public.salvar_padrao_etiqueta(dados jsonb)
returns integer language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; v_antes public.padroes_etiquetas; v_versao integer; v_un smallint; v_setor integer; v_novo public.padroes_etiquetas;
  v_modelo jsonb; v_leitura jsonb; v_campos jsonb; c jsonb; i jsonb;
begin
  if not public.tem_permissao('padroes.editar') then
    raise exception 'Sem permissão para gerenciar os Padrões 5S.' using errcode = '42501';
  end if;
  v_id := (dados ->> 'id')::uuid;
  v_versao := (dados ->> 'versao')::integer;
  v_un := nullif(dados ->> 'unidade_id', '')::smallint;
  v_setor := nullif(dados ->> 'setor_id', '')::integer;
  perform public.validar_local_padrao(v_un, v_setor);
  select * into v_antes from public.padroes_etiquetas e where e.id = v_id for update;
  if v_versao is distinct from coalesce(v_antes.versao, 0) + 1 then
    raise exception 'Este modelo foi alterado por outra pessoa. Abra de novo e repita.' using errcode = '40001';
  end if;
  if not public.padrao_caminho_valido(dados ->> 'arquivo_caminho') or (dados ->> 'arquivo_caminho') not like 'etiquetas/' || v_id || '/v%/original.%' then
    raise exception 'Arquivo original com endereço inválido.' using errcode = '22023';
  end if;
  v_leitura := coalesce(dados -> 'leitura', '{}'::jsonb);
  if coalesce(v_leitura ->> 'status', '') not in ('interpretado', 'nao_interpretado') then
    raise exception 'Resultado da leitura do arquivo inválido.' using errcode = '22023';
  end if;
  v_modelo := case when v_leitura ->> 'status' = 'interpretado' then dados -> 'modelo' end;
  if v_leitura ->> 'status' = 'interpretado' and (v_modelo is null or jsonb_typeof(v_modelo -> 'elementos') <> 'array' or jsonb_array_length(v_modelo -> 'elementos') = 0) then
    raise exception 'O modelo interpretado está vazio.' using errcode = '22023';
  end if;
  for i in select * from jsonb_array_elements(coalesce(v_modelo -> 'imagens', '[]'::jsonb)) loop
    if not public.padrao_caminho_valido(i ->> 'caminho') or (i ->> 'caminho') not like 'etiquetas/' || v_id || '/v%/img%' then
      raise exception 'Imagem do modelo com endereço inválido.' using errcode = '22023';
    end if;
  end loop;
  -- campos liberados: so os que existem no modelo, com limite de caracteres
  v_campos := case when v_modelo is null then '[]'::jsonb else coalesce(dados -> 'campos', '[]'::jsonb) end;
  if jsonb_typeof(v_campos) <> 'array' or jsonb_array_length(v_campos) > 10 then
    raise exception 'Campos liberados inválidos (no máximo 10).' using errcode = '22023';
  end if;
  for c in select * from jsonb_array_elements(v_campos) loop
    if coalesce(c ->> 'id', '') = '' or not exists (select 1 from jsonb_array_elements(coalesce(v_modelo -> 'elementos', '[]'::jsonb)) el
                                                     where el ->> 'tipo' = 'texto' and el ->> 'id' = c ->> 'id') then
      raise exception 'Campo liberado que não existe no modelo.' using errcode = '22023';
    end if;
    if jsonb_typeof(c -> 'max') <> 'number' or (c ->> 'max')::int not between 1 and 200 or char_length(coalesce(c ->> 'rotulo', '')) not between 1 and 80 then
      raise exception 'Cada campo liberado precisa de nome e limite de caracteres (1 a 200).' using errcode = '22023';
    end if;
  end loop;
  if v_antes.id is null then
    insert into public.padroes_etiquetas (id, nome, descricao, categoria, unidade_id, setor_id, largura_mm, altura_mm, unidade_medida, orientacao, copias_folha,
      arquivo_caminho, arquivo_nome, arquivo_tipo, arquivo_tamanho, modelo, campos, leitura, orientacoes, situacao, versao, incluido_por, atualizado_por)
    values (v_id, btrim(dados ->> 'nome'), nullif(btrim(coalesce(dados ->> 'descricao', '')), ''), btrim(dados ->> 'categoria'), v_un, v_setor,
      (dados ->> 'largura_mm')::numeric, (dados ->> 'altura_mm')::numeric, coalesce(dados ->> 'unidade_medida', 'cm'), dados ->> 'orientacao',
      coalesce((dados ->> 'copias_folha')::smallint, 1), dados ->> 'arquivo_caminho', dados ->> 'arquivo_nome', dados ->> 'arquivo_tipo', (dados ->> 'arquivo_tamanho')::int,
      v_modelo, v_campos, v_leitura, nullif(btrim(coalesce(dados ->> 'orientacoes', '')), ''), 'rascunho', 1, public.usuario_atual(), public.usuario_atual())
    returning * into v_novo;
  else
    update public.padroes_etiquetas e
       set nome = btrim(dados ->> 'nome'), descricao = nullif(btrim(coalesce(dados ->> 'descricao', '')), ''), categoria = btrim(dados ->> 'categoria'),
           unidade_id = v_un, setor_id = v_setor, largura_mm = (dados ->> 'largura_mm')::numeric, altura_mm = (dados ->> 'altura_mm')::numeric,
           unidade_medida = coalesce(dados ->> 'unidade_medida', 'cm'), orientacao = dados ->> 'orientacao', copias_folha = coalesce((dados ->> 'copias_folha')::smallint, 1),
           arquivo_caminho = dados ->> 'arquivo_caminho', arquivo_nome = dados ->> 'arquivo_nome', arquivo_tipo = dados ->> 'arquivo_tipo',
           arquivo_tamanho = (dados ->> 'arquivo_tamanho')::int, modelo = v_modelo, campos = v_campos, leitura = v_leitura,
           orientacoes = nullif(btrim(coalesce(dados ->> 'orientacoes', '')), ''),
           -- modelo que deixou de ser legivel volta para rascunho; os demais mantem a situacao
           situacao = case when v_leitura ->> 'status' <> 'interpretado' and e.situacao = 'ativo' then 'rascunho' else e.situacao end,
           versao = v_versao, atualizado_em = now(), atualizado_por = public.usuario_atual()
     where e.id = v_id returning * into v_novo;
  end if;
  insert into public.padroes_versoes (tipo, padrao_id, versao, dados, motivo, registrado_por)
  values ('etiqueta', v_id, v_versao, to_jsonb(v_novo), coalesce(nullif(btrim(dados ->> 'motivo'), ''), case when v_antes.id is null then 'Cadastro' else 'Edição' end), public.usuario_atual());
  perform public.registrar_acao(case when v_antes.id is null then 'cadastrou etiqueta padrão' else 'editou etiqueta padrão' end, 'padroes_etiquetas', v_id::text,
    jsonb_build_object('versao', v_versao, 'nome', v_novo.nome, 'leitura', v_leitura ->> 'status'));
  return v_versao;
end $$;

-- Ativar / desativar (inativo some da consulta publica; o historico fica)
create or replace function public.definir_situacao_padrao(p_tipo text, p_id uuid, p_situacao text)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_antes text; v_leitura text;
begin
  if not public.tem_permissao('padroes.editar') then
    raise exception 'Sem permissão para gerenciar os Padrões 5S.' using errcode = '42501';
  end if;
  if p_situacao not in ('ativo', 'inativo') then raise exception 'Situação inválida.' using errcode = '22023'; end if;
  if p_tipo = 'foto' then
    select situacao into v_antes from public.padroes_fotos where id = p_id for update;
    if v_antes is null then raise exception 'Padrão não encontrado.' using errcode = '22023'; end if;
    update public.padroes_fotos set situacao = p_situacao, atualizado_em = now(), atualizado_por = public.usuario_atual() where id = p_id;
  elsif p_tipo = 'etiqueta' then
    select situacao, leitura ->> 'status' into v_antes, v_leitura from public.padroes_etiquetas where id = p_id for update;
    if v_antes is null then raise exception 'Modelo não encontrado.' using errcode = '22023'; end if;
    if p_situacao = 'ativo' and v_leitura <> 'interpretado' then
      raise exception 'Este arquivo não pôde ser interpretado com segurança e não pode ser disponibilizado.' using errcode = '22023';
    end if;
    update public.padroes_etiquetas set situacao = p_situacao, atualizado_em = now(), atualizado_por = public.usuario_atual() where id = p_id;
  else
    raise exception 'Tipo inválido.' using errcode = '22023';
  end if;
  perform public.registrar_acao(case when p_situacao = 'ativo' then 'ativou padrão 5S' else 'desativou padrão 5S' end,
    case when p_tipo = 'foto' then 'padroes_fotos' else 'padroes_etiquetas' end, p_id::text, jsonb_build_object('antes', v_antes, 'depois', p_situacao));
end $$;

-- ---------------------------------------------------------------------
-- 4. CONSULTA SEM LOGIN (so itens ativos)
-- ---------------------------------------------------------------------
create or replace function public.publico_padroes_fotos()
returns table (id uuid, nome text, descricao text, categoria text, unidade_id smallint, unidade text, setor_id integer, setor text,
               classificacao text, imagens jsonb, permite_foto_usuario boolean, versao integer, incluido_em timestamptz, atualizado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select f.id, f.nome, f.descricao, f.categoria, f.unidade_id, u.nome, f.setor_id, s.nome, s.classificacao,
         f.imagens, f.permite_foto_usuario, f.versao, f.incluido_em, f.atualizado_em
  from public.padroes_fotos f
  left join public.unidades u on u.id = f.unidade_id
  left join public.setores s on s.id = f.setor_id
  where f.situacao = 'ativo' and (f.unidade_id is null or u.ativo)
  order by f.nome
$$;

create or replace function public.publico_padroes_etiquetas()
returns table (id uuid, nome text, descricao text, categoria text, unidade_id smallint, unidade text, setor_id integer, setor text,
               largura_mm numeric, altura_mm numeric, unidade_medida text, orientacao text, copias_folha smallint,
               modelo jsonb, campos jsonb, orientacoes text, versao integer, atualizado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select e.id, e.nome, e.descricao, e.categoria, e.unidade_id, u.nome, e.setor_id, s.nome,
         e.largura_mm, e.altura_mm, e.unidade_medida, e.orientacao, e.copias_folha, e.modelo, e.campos, e.orientacoes, e.versao, e.atualizado_em
  from public.padroes_etiquetas e
  left join public.unidades u on u.id = e.unidade_id
  left join public.setores s on s.id = e.setor_id
  where e.situacao = 'ativo' and (e.unidade_id is null or u.ativo)
  order by e.nome
$$;

-- Contagem de uso (sem dados pessoais). So conta item ativo.
create or replace function public.registrar_uso_padrao(p_tipo text, p_id uuid, p_acao text)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if p_acao not in ('ver', 'imprimir', 'exportar') then return; end if;
  if (p_tipo = 'foto' and exists (select 1 from public.padroes_fotos where id = p_id and situacao = 'ativo'))
     or (p_tipo = 'etiqueta' and exists (select 1 from public.padroes_etiquetas where id = p_id and situacao = 'ativo')) then
    insert into public.padroes_uso as u (dia, tipo, padrao_id, acao, qtd)
    values ((now() at time zone 'America/Sao_Paulo')::date, p_tipo, p_id, p_acao, 1)
    on conflict (dia, tipo, padrao_id, acao) do update set qtd = u.qtd + 1;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 5. LIBERACAO DA IMPRESSAO E EXPORTACAO (Painel Publico)
-- Por unidade e mes. Previstas:
--   * auditorias oficiais programadas no cronograma (Auditoria do Mes, nao cancelada);
--   * autoauditoria obrigatoria de cada area de suporte ativa (a auditoria oficial
--     do mes tambem atende).
-- Conta como concluida a auditoria registrada e nao cancelada. Cancelada ou
-- incompleta (rascunho nao enviado) nao conta. Alem disso, o resultado do mes
-- precisa estar liberado pela administracao (regra atual, que nao muda).
-- ---------------------------------------------------------------------
create or replace function public.liberacao_impressao(p_unidade smallint, p_competencia date)
returns table (unidade_id smallint, competencia date, previstas integer, concluidas integer,
               faltam_oficiais integer, faltam_autoauditorias integer, resultados_publicados boolean, liberado boolean)
language sql stable security definer set search_path = ''
as $$
  with esperados as (
    select s.id as setor_id,
           exists (select 1 from public.cronograma x where x.setor_id = s.id and x.competencia = p_competencia
                     and x.tipo_auditoria = 'Auditoria do Mês' and x.status <> 'cancelada') as programado,
           (s.ativo and s.classificacao = 'Áreas de Suporte') as suporte,
           exists (select 1 from public.auditorias a where a.setor_id = s.id and a.competencia = p_competencia
                     and a.tipo_auditoria = 'Auditoria do Mês' and a.cancelada_em is null) as oficial,
           exists (select 1 from public.auditorias a where a.setor_id = s.id and a.competencia = p_competencia
                     and a.tipo_auditoria = 'Auto Auditoria' and a.cancelada_em is null) as auto
    from public.setores s
    where s.unidade_id = p_unidade
  ), e as (select * from esperados where programado or suporte)
  select p_unidade, p_competencia,
         (select count(*) from e)::int,
         (select count(*) from e where (not programado or oficial) and (not suporte or oficial or auto))::int,
         (select count(*) from e where programado and not oficial)::int,
         (select count(*) from e where suporte and not programado and not oficial and not auto)::int,
         coalesce(c.resultados_publicados, false),
         coalesce(c.resultados_publicados, false) and (select count(*) from e) > 0
           and not exists (select 1 from e where (programado and not oficial) or (suporte and not oficial and not auto))
  from (select 1) um
  left join public.competencias c on c.unidade_id = p_unidade and c.competencia = p_competencia
  where exists (select 1 from public.unidades u where u.id = p_unidade and u.ativo)
$$;

-- Varios meses e unidades de uma vez (filtros do Painel Publico)
create or replace function public.publico_liberacao_impressao(p_ano integer, p_unidade smallint default null, p_mes date default null)
returns table (unidade_id smallint, unidade text, competencia date, previstas integer, concluidas integer,
               faltam_oficiais integer, faltam_autoauditorias integer, resultados_publicados boolean, liberado boolean)
language sql stable security definer set search_path = ''
as $$
  select l.unidade_id, u.nome, l.competencia, l.previstas, l.concluidas, l.faltam_oficiais, l.faltam_autoauditorias, l.resultados_publicados, l.liberado
  from public.competencias c
  join public.unidades u on u.id = c.unidade_id and u.ativo
  cross join lateral public.liberacao_impressao(c.unidade_id, c.competencia) l
  where extract(year from c.competencia) = p_ano
    and (p_unidade is null or c.unidade_id = p_unidade)
    and (p_mes is null or c.competencia = p_mes)
  order by c.competencia, u.nome
$$;

-- ---------------------------------------------------------------------
-- 6. DOCUMENTO DA AUDITORIA (Imprimir / Exportar no Painel Publico)
-- Sem login: sem nomes de pessoas e sem observacoes.
-- Com login e permissao de consultar auditorias da unidade: completo.
-- Fotografias nunca entram no documento.
-- ---------------------------------------------------------------------
create or replace function public.publico_documento_auditoria(p_auditoria uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare a public.auditorias; v_unidade text; v_setor text; v_classif text; v_lib boolean; v_completo boolean := false;
  v_restrito integer; v_pub boolean;
begin
  select * into a from public.auditorias x where x.id = p_auditoria and x.cancelada_em is null
    and x.tipo_auditoria in ('Auditoria do Mês', 'Auto Auditoria');
  if a.id is null then raise exception 'Auditoria não encontrada.' using errcode = '22023'; end if;
  select u.nome, s.nome, s.classificacao into v_unidade, v_setor, v_classif
  from public.unidades u join public.setores s on s.id = a.setor_id where u.id = a.unidade_id and u.ativo;
  if v_unidade is null then raise exception 'Auditoria não encontrada.' using errcode = '22023'; end if;
  select l.liberado, l.resultados_publicados into v_lib, v_pub from public.liberacao_impressao(a.unidade_id, a.competencia) l;
  if not coalesce(v_lib, false) then
    raise exception 'A impressão e exportação estarão disponíveis após a conclusão de todas as auditorias previstas para o período.' using errcode = '42501';
  end if;
  if public.meu_papel() <> '' then
    v_restrito := public.auditor_restrito();
    v_completo := a.unidade_id = any (coalesce(public.unidades_com_permissao('auditorias.consultar'), '{}'::smallint[]))
                  and (v_restrito is null or a.auditor_id = v_restrito);
  end if;
  return jsonb_build_object(
    'id', a.id, 'numero', a.numero, 'completo', v_completo,
    'tipo', case when a.tipo_auditoria = 'Auditoria do Mês' then 'AUDITORIA OFICIAL DO MÊS' else 'AUTOAUDITORIA' end,
    'unidade', v_unidade, 'setor', v_setor, 'classificacao', v_classif, 'competencia', a.competencia, 'data', a.data_auditoria,
    'pessoa', case when v_completo then coalesce(a.colaborador_nome, a.responsavel) end,
    'rotulo_pessoa', case when a.tipo_auditoria = 'Auditoria do Mês' then 'Auditor' else 'Responsável' end,
    'checklist', (select p.checklist_nome from public.perguntas p where p.checklist = a.checklist limit 1),
    'qtd_conforme', a.qtd_conforme, 'qtd_nao_conforme', a.qtd_nao_conforme, 'qtd_na', a.qtd_na,
    'nota', a.nota, 'penalizacao', case when a.tipo_auditoria = 'Auditoria do Mês' then a.penalizacao end,
    'nota_final', case when a.tipo_auditoria = 'Auditoria do Mês' then a.nota_final else a.nota end,
    'observacoes', case when v_completo then a.observacoes end,
    'itens', coalesce((select jsonb_agg(jsonb_build_object('secao', p.secao, 'ordem', p.ordem, 'texto', p.texto, 'resultado', r.resultado,
                                                          'observacao', case when v_completo then r.observacao end) order by p.ordem)
                       from public.respostas r join public.perguntas p on p.id = r.pergunta_id where r.auditoria_id = a.id), '[]'::jsonb),
    'gerado_em', now());
end $$;

-- Historico publico: mesma visao, com o id da auditoria no fim (para o documento)
create or replace view public.vw_publico_historico
with (security_invoker = false, security_barrier = true)
as
select a.unidade_id, u.nome as unidade, a.setor_id, s.nome as setor, s.classificacao, a.competencia,
       extract(year from a.competencia)::int as ano, extract(month from a.competencia)::int as mes,
       a.data_auditoria as data_realizacao,
       case when a.tipo_auditoria = 'Auditoria do Mês' then 'Auditoria oficial do mês' else 'Autoauditoria' end as identificacao,
       case when a.tipo_auditoria = 'Auto Auditoria' then a.nota when c.resultados_publicados then a.nota_final end as nota,
       (a.tipo_auditoria = 'Auditoria do Mês' and not coalesce(c.resultados_publicados, false)) as nota_a_liberar,
       a.id as documento_id
from public.auditorias a
join public.unidades u on u.id = a.unidade_id and u.ativo
join public.setores s on s.id = a.setor_id
left join public.competencias c on c.unidade_id = a.unidade_id and c.competencia = a.competencia
where a.cancelada_em is null and a.tipo_auditoria in ('Auditoria do Mês', 'Auto Auditoria');
comment on view public.vw_publico_historico is 'Painel publico: historico das autoauditorias e Auditorias do Mes, sem dados pessoais.';
grant select on public.vw_publico_historico to anon, authenticated;

-- ---------------------------------------------------------------------
-- 7. PERMISSOES DE EXECUCAO
-- ---------------------------------------------------------------------
revoke all on function public.padrao_arquivo_publico(text), public.padrao_caminho_valido(text), public.validar_local_padrao(smallint, integer),
  public.tg_padroes_sem_apagar(), public.liberacao_impressao(smallint, date) from public, anon, authenticated;
grant execute on function public.padrao_arquivo_publico(text), public.padrao_caminho_valido(text) to anon, authenticated;
revoke all on function public.salvar_padrao_foto(jsonb), public.salvar_padrao_etiqueta(jsonb), public.definir_situacao_padrao(text, uuid, text) from public, anon;
grant execute on function public.salvar_padrao_foto(jsonb), public.salvar_padrao_etiqueta(jsonb), public.definir_situacao_padrao(text, uuid, text) to authenticated;
revoke all on function public.publico_padroes_fotos(), public.publico_padroes_etiquetas(), public.registrar_uso_padrao(text, uuid, text),
  public.publico_liberacao_impressao(integer, smallint, date), public.publico_documento_auditoria(uuid) from public;
grant execute on function public.publico_padroes_fotos(), public.publico_padroes_etiquetas(), public.registrar_uso_padrao(text, uuid, text),
  public.publico_liberacao_impressao(integer, smallint, date), public.publico_documento_auditoria(uuid) to anon, authenticated;

insert into public.versoes_sistema (versao, lancada_em, descricao, migration) values
  ('1.10.0', date '2026-12-29', 'Padrões 5S no Painel Público (Foto Padrão e Etiqueta Padrão de Identificação) e Admin › Padrões 5S; '
   || 'imprimir e exportar auditorias e indicadores no Painel Público, liberados quando o mês está concluído e o resultado liberado.', '20261229000018')
on conflict (versao) do nothing;
