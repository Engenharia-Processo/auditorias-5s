-- =====================================================================
-- 03. Funcoes de negocio (unico caminho de gravacao das auditorias)
-- =====================================================================

-- Unidade dona de um caminho de foto: "<unidade_id>/<auditoria_uuid>/<pergunta_id>.jpg"
create or replace function public.unidade_do_caminho(p_caminho text)
returns smallint
language sql immutable
set search_path = ''
as $$
  select case when p_caminho ~ '^[0-9]{1,4}/[0-9a-f-]{36}/[0-9]{1,9}\.(jpg|webp)$'
              then split_part(p_caminho, '/', 1)::smallint end
$$;

-- ---------------------------------------------------------------------
-- registrar_auditoria(dados jsonb)
-- Valida tudo, calcula a nota e grava cabecalho + respostas numa transacao.
-- Formato esperado:
-- {
--   "id": "uuid gerado no app (mesmo da pasta das fotos)",
--   "unidade_id": 1, "setor_id": 10,
--   "tipo_auditoria": "Oficial", "responsavel": "Fulano",
--   "observacoes": "texto opcional",
--   "respostas": [ {"pergunta_id": 1, "resultado": "C|NC|NA",
--                   "comentario": "...", "foto_path": "1/<uuid>/1.jpg"}, ... ]
-- }
-- ---------------------------------------------------------------------
create or replace function public.registrar_auditoria(dados jsonb)
returns table (auditoria_id uuid, numero bigint, nota numeric, qtd_conforme int, qtd_nao_conforme int, qtd_na int)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id          uuid;
  v_unidade     smallint;
  v_setor       integer;
  v_checklist   text;
  v_tipo        text  := btrim(coalesce(dados ->> 'tipo_auditoria', ''));
  v_resp        text  := btrim(coalesce(dados ->> 'responsavel', ''));
  v_obs         text  := nullif(btrim(coalesce(dados ->> 'observacoes', '')), '');
  v_uid         uuid  := auth.uid();
  v_email       text  := auth.jwt() ->> 'email';
  v_nome        text  := left(coalesce(auth.jwt() -> 'user_metadata' ->> 'full_name',
                                       auth.jwt() -> 'user_metadata' ->> 'name'), 120);
  v_c int; v_nc int; v_na int;
  v_faltando    text;
  v_erro        text;
  v_nota        numeric(6,3);
  v_numero      bigint;
begin
  if v_uid is null then
    raise exception 'Sessao expirada. Entre novamente.' using errcode = '42501';
  end if;
  if jsonb_typeof(dados) <> 'object' or jsonb_typeof(dados -> 'respostas') <> 'array' then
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

  -- Permissao na unidade
  if not public.pode_registrar(v_unidade) then
    raise exception 'Voce nao tem permissao para registrar auditorias nesta unidade.'
      using errcode = '42501';
  end if;

  -- Setor ativo e da unidade informada
  select s.checklist into v_checklist
  from public.setores s
  join public.unidades u on u.id = s.unidade_id
  where s.id = v_setor and s.unidade_id = v_unidade and s.ativo and u.ativo;
  if v_checklist is null then
    raise exception 'Setor nao encontrado nesta unidade ou inativo.' using errcode = '22023';
  end if;

  -- Campos obrigatorios (mesmas regras do app em Power Apps)
  if v_tipo = '' or not (v_tipo = any (public.tipos_auditoria())) then
    raise exception 'Selecione o Tipo de Auditoria.' using errcode = '22023';
  end if;
  if char_length(v_resp) < 2 then
    raise exception 'O campo Responsavel e obrigatorio.' using errcode = '22023';
  end if;
  if v_email is null then
    raise exception 'Usuario sem e-mail no login.' using errcode = '42501';
  end if;
  if exists (select 1 from public.auditorias a where a.id = v_id) then
    raise exception 'Esta auditoria ja foi enviada.' using errcode = '23505';
  end if;

  -- Respostas normalizadas
  create temporary table if not exists pg_temp.tmp_resp (
    pergunta_id integer, resultado text, comentario text, foto_path text
  ) on commit drop;
  truncate pg_temp.tmp_resp;

  begin
    insert into pg_temp.tmp_resp
    select (r ->> 'pergunta_id')::integer,
           upper(btrim(r ->> 'resultado')),
           nullif(btrim(coalesce(r ->> 'comentario', '')), ''),
           nullif(btrim(coalesce(r ->> 'foto_path', '')), '')
    from jsonb_array_elements(dados -> 'respostas') as r;
  exception when others then
    raise exception 'Respostas em formato invalido.' using errcode = '22023';
  end;

  -- Pergunta repetida ou de outro checklist
  if exists (select pergunta_id from pg_temp.tmp_resp group by pergunta_id having count(*) > 1) then
    raise exception 'Ha perguntas repetidas no envio.' using errcode = '22023';
  end if;
  if exists (select 1 from pg_temp.tmp_resp t
             left join public.perguntas p
               on p.id = t.pergunta_id and p.checklist = v_checklist and p.ativo
             where p.id is null) then
    raise exception 'O formulario esta desatualizado. Recarregue a pagina e preencha de novo.'
      using errcode = '22023';
  end if;

  -- Todas as perguntas ativas do checklist respondidas (lista em ordem crescente)
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_faltando
  from public.perguntas p
  left join pg_temp.tmp_resp t on t.pergunta_id = p.id and t.resultado in ('C', 'NC', 'NA')
  where p.checklist = v_checklist and p.ativo and t.pergunta_id is null;
  if v_faltando is not null then
    raise exception 'Falta responder a(s) pergunta(s) no: %.', v_faltando using errcode = '22023';
  end if;

  -- Nao Conforme exige foto ou comentario no proprio item
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_faltando
  from pg_temp.tmp_resp t join public.perguntas p on p.id = t.pergunta_id
  where t.resultado = 'NC' and t.comentario is null and t.foto_path is null;
  if v_faltando is not null then
    raise exception 'Itens Nao Conforme sem foto nem comentario: %.', v_faltando
      using errcode = '22023';
  end if;

  -- Foto: so em NC, no caminho desta auditoria e ja enviada ao Storage
  select string_agg(p.ordem::text, ', ' order by p.ordem) into v_erro
  from pg_temp.tmp_resp t join public.perguntas p on p.id = t.pergunta_id
  where t.foto_path is not null
    and (t.resultado <> 'NC'
         or t.foto_path !~ ('^' || v_unidade || '/' || v_id || '/' || t.pergunta_id || '\.(jpg|webp)$')
         or not exists (select 1 from storage.objects o
                        where o.bucket_id = 'fotos' and o.name = t.foto_path));
  if v_erro is not null then
    raise exception 'Foto invalida ou nao enviada nos itens: %.', v_erro using errcode = '22023';
  end if;

  if exists (select 1 from pg_temp.tmp_resp where char_length(comentario) > 500) then
    raise exception 'Comentario maior que 500 caracteres.' using errcode = '22023';
  end if;
  if char_length(v_obs) > 2000 then
    raise exception 'Observacoes maiores que 2000 caracteres.' using errcode = '22023';
  end if;

  -- Nota = Conformes / (Conformes + Nao Conformes) x 10. N/A fica fora.
  select count(*) filter (where resultado = 'C'),
         count(*) filter (where resultado = 'NC'),
         count(*) filter (where resultado = 'NA')
    into v_c, v_nc, v_na
  from pg_temp.tmp_resp;

  v_nota := case when v_c + v_nc > 0 then round(v_c::numeric / (v_c + v_nc) * 10, 3) end;

  insert into public.auditorias (
    id, unidade_id, setor_id, checklist, tipo_auditoria,
    auditor_id, auditor_email, auditor_nome, responsavel, data_auditoria,
    qtd_conforme, qtd_nao_conforme, qtd_na, nota, observacoes)
  values (
    v_id, v_unidade, v_setor, v_checklist, v_tipo,
    v_uid, lower(v_email), v_nome, v_resp, (now() at time zone 'America/Sao_Paulo')::date,
    v_c, v_nc, v_na, v_nota, v_obs)
  returning auditorias.numero into v_numero;

  insert into public.respostas (auditoria_id, pergunta_id, resultado, comentario, foto_path)
  select v_id, t.pergunta_id, t.resultado, t.comentario, t.foto_path
  from pg_temp.tmp_resp t;

  return query select v_id, v_numero, v_nota, v_c, v_nc, v_na;
end $$;

-- ---------------------------------------------------------------------
-- cancelar_auditoria: exclusao logica, so administrador, com motivo.
-- A auditoria some dos paineis, mas fica registrada.
-- ---------------------------------------------------------------------
create or replace function public.cancelar_auditoria(p_id uuid, p_motivo text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.e_admin() then
    raise exception 'Somente o administrador do 5S pode cancelar auditorias.' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_motivo, ''))) < 5 then
    raise exception 'Informe o motivo do cancelamento.' using errcode = '22023';
  end if;
  update public.auditorias
     set cancelada_em = now(),
         cancelada_por = lower(auth.jwt() ->> 'email'),
         motivo_cancelamento = left(btrim(p_motivo), 500)
   where id = p_id and cancelada_em is null;
  if not found then
    raise exception 'Auditoria nao encontrada ou ja cancelada.' using errcode = '22023';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Gestao de acessos (so administrador)
-- O usuario precisa existir no Auth (convidado ou ja ter entrado uma vez).
-- ---------------------------------------------------------------------
create or replace function public.admin_listar_usuarios()
returns table (id uuid, email text, nome text, papel text, unidades smallint[],
               ultimo_acesso timestamptz, criado_em timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.e_admin() then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;
  return query
  select u.id, u.email::text,
         coalesce(u.raw_user_meta_data ->> 'full_name', u.raw_user_meta_data ->> 'name'),
         coalesce(u.raw_app_meta_data ->> 'papel_5s', ''),
         coalesce(array(select (x #>> '{}')::smallint
                        from jsonb_array_elements(
                          case when jsonb_typeof(u.raw_app_meta_data -> 'unidades_5s') = 'array'
                               then u.raw_app_meta_data -> 'unidades_5s' else '[]'::jsonb end) x
                        where (x #>> '{}') ~ '^[0-9]{1,4}$'), '{}'),
         u.last_sign_in_at, u.created_at
  from auth.users u
  order by u.email;
end $$;

create or replace function public.admin_definir_acesso(p_usuario uuid, p_papel text, p_unidades smallint[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_papel text := coalesce(nullif(btrim(p_papel), ''), 'nenhum');
  v_unid  smallint[] := coalesce(p_unidades, '{}');
begin
  if not public.e_admin() then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;
  if v_papel not in ('admin', 'gestor', 'auditor', 'leitor', 'consulta', 'nenhum') then
    raise exception 'Papel invalido.' using errcode = '22023';
  end if;
  if v_papel in ('gestor', 'auditor', 'leitor') and cardinality(v_unid) = 0 then
    raise exception 'Escolha ao menos uma unidade para este papel.' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(v_unid) x
             where not exists (select 1 from public.unidades un where un.id = x)) then
    raise exception 'Unidade inexistente.' using errcode = '22023';
  end if;
  -- Nao deixa o sistema sem administrador
  if v_papel <> 'admin' and exists (
       select 1 from auth.users u where u.id = p_usuario and u.raw_app_meta_data ->> 'papel_5s' = 'admin')
     and (select count(*) from auth.users u where u.raw_app_meta_data ->> 'papel_5s' = 'admin') <= 1 then
    raise exception 'Este e o ultimo administrador. Defina outro antes.' using errcode = '22023';
  end if;

  update auth.users u
     set raw_app_meta_data =
           (coalesce(u.raw_app_meta_data, '{}'::jsonb) - 'papel_5s' - 'unidades_5s')
           || case when v_papel = 'nenhum' then '{}'::jsonb
                   else jsonb_build_object(
                          'papel_5s', v_papel,
                          'unidades_5s', case when v_papel in ('admin', 'consulta')
                                              then '[]'::jsonb else to_jsonb(v_unid) end)
              end,
         updated_at = now()
   where u.id = p_usuario;
  if not found then
    raise exception 'Usuario nao encontrado.' using errcode = '22023';
  end if;
end $$;

revoke execute on function public.registrar_auditoria(jsonb), public.cancelar_auditoria(uuid, text),
  public.admin_listar_usuarios(), public.admin_definir_acesso(uuid, text, smallint[]),
  public.unidade_do_caminho(text)
  from public, anon;
grant execute on function public.registrar_auditoria(jsonb), public.cancelar_auditoria(uuid, text),
  public.admin_listar_usuarios(), public.admin_definir_acesso(uuid, text, smallint[]),
  public.unidade_do_caminho(text)
  to authenticated;
