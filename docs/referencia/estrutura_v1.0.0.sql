--
-- PostgreSQL database dump
--

\restrict oRdo2U0uix1EXqRBKGoqS8B6q4oi8tAxAD1J9mGgH4RoG5hO4jvDxklq3Xuoann

-- Dumped from database version 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)
-- Dumped by pg_dump version 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA public;


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


--
-- Name: admin_listar_usuarios(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_listar_usuarios() RETURNS TABLE(id uuid, nome text, login text, email text, perfil text, ativo boolean, trocar_senha boolean, unidades smallint[], auditor_id integer, auditor text, ultimo_acesso timestamp with time zone, criado_em timestamp with time zone)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: admin_salvar_usuario(uuid, text, text, boolean, smallint[], integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_salvar_usuario(p_id uuid, p_nome text, p_perfil text, p_ativo boolean, p_unidades smallint[], p_auditor_id integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: cancelar_auditoria(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.cancelar_auditoria(p_id uuid, p_motivo text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: classificacoes_area(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.classificacoes_area() RETURNS text[]
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$ select array['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais']::text[] $$;


--
-- Name: confirmar_troca_senha(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.confirmar_troca_senha() RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  update public.usuarios set trocar_senha = false where id = auth.uid();
$$;


--
-- Name: e_admin(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.e_admin() RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$ select public.meu_papel() = 'admin' $$;


--
-- Name: e_admin_unidade(smallint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.e_admin_unidade(p_unidade smallint) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select public.meu_papel() = 'admin'
      or (public.meu_papel() = 'admin_local' and p_unidade = any (public.minhas_unidades()))
$$;


--
-- Name: e_algum_admin(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.e_algum_admin() RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$ select public.meu_papel() in ('admin', 'admin_local') $$;


--
-- Name: fechar_competencia(smallint, date, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fechar_competencia(p_unidade smallint, p_competencia date, p_publicar boolean DEFAULT true) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: garantir_competencia(smallint, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.garantir_competencia(p_unidade smallint, p_competencia date) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_status text;
begin
  insert into public.competencias (unidade_id, competencia)
  values (p_unidade, date_trunc('month', p_competencia)::date)
  on conflict (unidade_id, competencia) do nothing;
  select status into v_status from public.competencias
   where unidade_id = p_unidade and competencia = date_trunc('month', p_competencia)::date;
  return v_status;
end $$;


--
-- Name: iniciar_agendamento(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.iniciar_agendamento(p_cronograma integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_unid smallint;
begin
  select unidade_id into v_unid from public.cronograma where id = p_cronograma and status = 'agendada';
  if v_unid is null then return; end if;
  if not public.pode_registrar(v_unid) then
    raise exception 'Sem permissao nesta unidade.' using errcode = '42501';
  end if;
  update public.cronograma set status = 'em_andamento' where id = p_cronograma;
end $$;


--
-- Name: meu_auditor(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.meu_auditor() RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select a.id from public.auditores a join public.usuarios u on u.id = a.usuario_id
  where a.usuario_id = auth.uid() and a.ativo and u.ativo
$$;


--
-- Name: meu_papel(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.meu_papel() RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce((select u.perfil from public.usuarios u where u.id = auth.uid() and u.ativo), '')
$$;


--
-- Name: meu_perfil(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.meu_perfil() RETURNS TABLE(id uuid, nome text, login text, email text, perfil text, ativo boolean, trocar_senha boolean, unidades smallint[], auditor_id integer, auditor text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select u.id, u.nome, u.login, u.email, u.perfil, u.ativo, u.trocar_senha,
         coalesce(array(select uu.unidade_id from public.usuarios_unidades uu where uu.usuario_id = u.id order by 1), '{}'),
         a.id, a.nome
  from public.usuarios u
  left join public.auditores a on a.usuario_id = u.id and a.ativo
  where u.id = auth.uid()
$$;


--
-- Name: minhas_unidades(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.minhas_unidades() RETURNS smallint[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(array(
    select uu.unidade_id from public.usuarios_unidades uu
    join public.usuarios u on u.id = uu.usuario_id
    where uu.usuario_id = auth.uid() and u.ativo
  ), '{}'::smallint[])
$$;


--
-- Name: pode_consultar(smallint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pode_consultar(p_unidade smallint) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select public.meu_papel() = 'consulta' or public.pode_ver_unidade(p_unidade)
$$;


--
-- Name: pode_registrar(smallint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pode_registrar(p_unidade smallint) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select public.meu_papel() = 'admin'
      or (public.meu_papel() in ('admin_local', 'gestor', 'auditor')
          and p_unidade = any (public.minhas_unidades()))
$$;


--
-- Name: pode_ver_unidade(smallint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pode_ver_unidade(p_unidade smallint) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select public.meu_papel() = 'admin'
      or (public.meu_papel() in ('admin_local', 'gestor', 'auditor', 'leitor')
          and p_unidade = any (public.minhas_unidades()))
$$;


--
-- Name: publicar_resultados(smallint, date, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.publicar_resultados(p_unidade smallint, p_competencia date, p_publicar boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: reabrir_competencia(smallint, date, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reabrir_competencia(p_unidade smallint, p_competencia date, p_motivo text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: recalcular_meses_abertos(smallint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.recalcular_meses_abertos(p_unidade smallint) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_comp date;
begin
  for v_comp in select c.competencia from public.competencias c where c.unidade_id = p_unidade and c.status = 'aberta' loop
    perform public.recalcular_penalizacao_unidade(p_unidade, v_comp);
  end loop;
end $$;


--
-- Name: recalcular_penalizacao_unidade(smallint, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.recalcular_penalizacao_unidade(p_unidade smallint, p_competencia date) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: registrar_acao(text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.registrar_acao(p_acao text, p_tabela text, p_registro text, p_detalhes jsonb) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  insert into public.registro_acoes (usuario_id, acao, tabela, registro_id, detalhes)
  values ((select id from public.usuarios where id = auth.uid()), left(p_acao, 60), left(p_tabela, 60), left(p_registro, 80), p_detalhes)
$$;


--
-- Name: registrar_acesso(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.registrar_acesso() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if exists (select 1 from public.usuarios where id = auth.uid()) then
    perform public.registrar_acao('entrou no sistema', 'usuarios', auth.uid()::text, null);
  end if;
end $$;


--
-- Name: registrar_auditoria(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.registrar_auditoria(dados jsonb) RETURNS TABLE(auditoria_id uuid, numero bigint, unidade text, setor text, tipo_auditoria text, auditor text, data_auditoria date, competencia date, competencia_status text, nota numeric, penalizacao numeric, nota_final numeric, qtd_conforme integer, qtd_nao_conforme integer, qtd_na integer, qtd_imagens integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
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
end $_$;


--
-- Name: tg_areas_comuns_valida(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tg_areas_comuns_valida() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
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


--
-- Name: tg_cronograma_valida(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tg_cronograma_valida() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: tg_perguntas_protege_historico(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tg_perguntas_protege_historico() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  if (new.texto, new.checklist, new.secao, new.ordem, new.checklist_nome)
       is distinct from (old.texto, old.checklist, old.secao, old.ordem, old.checklist_nome)
     and exists (select 1 from public.respostas r where r.pergunta_id = old.id) then
    raise exception 'Esta pergunta ja foi usada em auditorias. Desative-a e crie uma nova versao.'
      using errcode = '23514';
  end if;
  return new;
end $$;


--
-- Name: tg_recalcular_por_cadastro(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tg_recalcular_por_cadastro() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  perform public.recalcular_meses_abertos(coalesce(new.unidade_id, old.unidade_id));
  return null;
end $$;


--
-- Name: tg_registrar_alteracao(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tg_registrar_alteracao() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: tg_setores_sincroniza_area_comum(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tg_setores_sincroniza_area_comum() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if new.classificacao = 'Áreas Comuns' then
    insert into public.areas_comuns (setor_id, unidade_id) values (new.id, new.unidade_id)
    on conflict (setor_id) do update set ativo = true;
  else
    update public.areas_comuns set ativo = false where setor_id = new.id and ativo;
  end if;
  return new;
end $$;


--
-- Name: tg_setores_valida_checklist(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tg_setores_valida_checklist() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  if not exists (select 1 from public.perguntas p where p.checklist = new.checklist and p.ativo) then
    raise exception 'Checklist "%" nao existe ou nao tem perguntas ativas.', new.checklist using errcode = '23514';
  end if;
  return new;
end $$;


--
-- Name: tg_unidades_parametro_padrao(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tg_unidades_parametro_padrao() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  insert into public.parametros_penalizacao (unidade_id, classificacao, nota_minima, pontos, vigencia_inicio)
  values (new.id, 'Áreas Comuns', 8, 1, date_trunc('month', now() at time zone 'America/Sao_Paulo')::date);
  return new;
end $$;


--
-- Name: tipos_auditoria(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tipos_auditoria() RETURNS text[]
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$ select array['Auto Auditoria', 'Auditoria do Mês']::text[] $$;


--
-- Name: unidade_do_caminho(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.unidade_do_caminho(p_caminho text) RETURNS smallint
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $_$
  select case when p_caminho ~ '^[0-9]{1,4}/[0-9a-f-]{36}/[0-9]{1,9}/[0-9a-f-]{36}\.(jpg|webp)$'
                or p_caminho ~ '^[0-9]{1,4}/[0-9a-f-]{36}/[0-9]{1,9}\.(jpg|webp)$'
              then split_part(p_caminho, '/', 1)::smallint end
$_$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: areas_comuns; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.areas_comuns (
    id integer NOT NULL,
    setor_id integer NOT NULL,
    nota_minima numeric(5,3),
    ativo boolean DEFAULT true NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    unidade_id smallint NOT NULL,
    desativado_em timestamp with time zone,
    CONSTRAINT areas_comuns_limite_nota_check CHECK (((nota_minima >= (0)::numeric) AND (nota_minima <= (10)::numeric)))
);


--
-- Name: TABLE areas_comuns; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.areas_comuns IS 'Areas comuns que participam da regra de penalizacao. nota_minima vazia = usa o parametro da unidade.';


--
-- Name: COLUMN areas_comuns.nota_minima; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.areas_comuns.nota_minima IS 'Nota minima propria da area (opcional). Vazio = parametro da unidade.';


--
-- Name: areas_comuns_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.areas_comuns ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.areas_comuns_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auditores; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auditores (
    id integer NOT NULL,
    nome text NOT NULL,
    usuario_id uuid,
    ativo boolean DEFAULT true NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT auditores_nome_check CHECK (((char_length(btrim(nome)) >= 2) AND (char_length(btrim(nome)) <= 120)))
);


--
-- Name: TABLE auditores; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.auditores IS 'Cadastro de auditores. Desativar preserva o historico.';


--
-- Name: auditores_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.auditores ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.auditores_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: auditores_unidades; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auditores_unidades (
    auditor_id integer NOT NULL,
    unidade_id smallint NOT NULL
);


--
-- Name: TABLE auditores_unidades; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.auditores_unidades IS 'Unidades em que cada auditor pode ser escalado e auditar.';


--
-- Name: auditorias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.auditorias (
    id uuid NOT NULL,
    numero bigint NOT NULL,
    unidade_id smallint NOT NULL,
    setor_id integer NOT NULL,
    checklist text NOT NULL,
    tipo_auditoria text NOT NULL,
    usuario_id uuid NOT NULL,
    responsavel text NOT NULL,
    data_auditoria date NOT NULL,
    qtd_conforme smallint NOT NULL,
    qtd_nao_conforme smallint NOT NULL,
    qtd_na smallint NOT NULL,
    nota numeric(6,3),
    observacoes text,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    cancelada_em timestamp with time zone,
    cancelada_por text,
    motivo_cancelamento text,
    auditor_id integer NOT NULL,
    penalizacao numeric(6,3) DEFAULT 0 NOT NULL,
    nota_final numeric(6,3),
    competencia date NOT NULL,
    status text GENERATED ALWAYS AS (
CASE
    WHEN (cancelada_em IS NULL) THEN 'Concluída'::text
    ELSE 'Cancelada'::text
END) STORED,
    cronograma_id integer,
    CONSTRAINT auditorias_cancelamento_ck CHECK (((cancelada_em IS NULL) = (motivo_cancelamento IS NULL))),
    CONSTRAINT auditorias_competencia_ck CHECK ((EXTRACT(day FROM competencia) = (1)::numeric)),
    CONSTRAINT auditorias_motivo_cancelamento_check CHECK ((char_length(motivo_cancelamento) <= 500)),
    CONSTRAINT auditorias_nota_check CHECK (((nota >= (0)::numeric) AND (nota <= (10)::numeric))),
    CONSTRAINT auditorias_nota_final_check CHECK (((nota_final >= (0)::numeric) AND (nota_final <= (10)::numeric))),
    CONSTRAINT auditorias_observacoes_check CHECK ((char_length(observacoes) <= 2000)),
    CONSTRAINT auditorias_penalizacao_check CHECK ((penalizacao >= (0)::numeric)),
    CONSTRAINT auditorias_qtd_conforme_check CHECK ((qtd_conforme >= 0)),
    CONSTRAINT auditorias_qtd_na_check CHECK ((qtd_na >= 0)),
    CONSTRAINT auditorias_qtd_nao_conforme_check CHECK ((qtd_nao_conforme >= 0)),
    CONSTRAINT auditorias_responsavel_check CHECK (((char_length(btrim(responsavel)) >= 2) AND (char_length(btrim(responsavel)) <= 120))),
    CONSTRAINT auditorias_tipo_auditoria_check CHECK ((tipo_auditoria = ANY (public.tipos_auditoria())))
);


--
-- Name: TABLE auditorias; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.auditorias IS 'Uma linha por auditoria enviada. Nota calculada no banco.';


--
-- Name: COLUMN auditorias.nota; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.auditorias.nota IS 'Nota calculada pelas respostas (antes das penalizacoes).';


--
-- Name: COLUMN auditorias.nota_final; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.auditorias.nota_final IS 'Nota apos penalizacoes. E a nota usada no painel e nos relatorios.';


--
-- Name: auditorias_numero_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.auditorias ALTER COLUMN numero ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.auditorias_numero_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: competencias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.competencias (
    id integer NOT NULL,
    unidade_id smallint NOT NULL,
    competencia date NOT NULL,
    status text DEFAULT 'aberta'::text NOT NULL,
    resultados_publicados boolean DEFAULT false NOT NULL,
    fechada_em timestamp with time zone,
    fechada_por uuid,
    publicada_em timestamp with time zone,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT competencias_competencia_check CHECK ((EXTRACT(day FROM competencia) = (1)::numeric)),
    CONSTRAINT competencias_status_check CHECK ((status = ANY (ARRAY['aberta'::text, 'fechada'::text])))
);


--
-- Name: TABLE competencias; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.competencias IS 'Mes de referencia de cada unidade. Fechada = notas e penalizacoes congeladas. Publicada = notas visiveis no painel publico.';


--
-- Name: competencias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.competencias ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.competencias_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: cronograma; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.cronograma (
    id integer NOT NULL,
    unidade_id smallint NOT NULL,
    competencia date NOT NULL,
    ano smallint GENERATED ALWAYS AS ((EXTRACT(year FROM competencia))::smallint) STORED,
    mes smallint GENERATED ALWAYS AS ((EXTRACT(month FROM competencia))::smallint) STORED,
    setor_id integer NOT NULL,
    classificacao text NOT NULL,
    data_programada date NOT NULL,
    auditor_id integer NOT NULL,
    tipo_auditoria text DEFAULT 'Auditoria do Mês'::text NOT NULL,
    status text DEFAULT 'agendada'::text NOT NULL,
    data_realizacao date,
    auditoria_id uuid,
    observacoes text,
    reagendamentos smallint DEFAULT 0 NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cronograma_competencia_check CHECK ((EXTRACT(day FROM competencia) = (1)::numeric)),
    CONSTRAINT cronograma_data_no_mes_ck CHECK (((date_trunc('month'::text, (data_programada)::timestamp with time zone))::date = competencia)),
    CONSTRAINT cronograma_observacoes_check CHECK ((char_length(observacoes) <= 1000)),
    CONSTRAINT cronograma_realizada_ck CHECK (((status = 'realizada'::text) = (auditoria_id IS NOT NULL))),
    CONSTRAINT cronograma_status_check CHECK ((status = ANY (ARRAY['agendada'::text, 'em_andamento'::text, 'realizada'::text, 'cancelada'::text]))),
    CONSTRAINT cronograma_tipo_auditoria_check CHECK ((tipo_auditoria = ANY (public.tipos_auditoria())))
);


--
-- Name: TABLE cronograma; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.cronograma IS 'Planejamento mensal das auditorias por unidade. Cada mes tem suas linhas: trocar o auditor de um mes nao altera os anteriores.';


--
-- Name: cronograma_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.cronograma ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.cronograma_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: imagens; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.imagens (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    auditoria_id uuid NOT NULL,
    pergunta_id integer NOT NULL,
    setor_id integer NOT NULL,
    usuario_id uuid,
    nome_arquivo text NOT NULL,
    caminho text NOT NULL,
    tamanho_bytes integer,
    legenda text,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT imagens_caminho_check CHECK ((char_length(caminho) <= 300)),
    CONSTRAINT imagens_legenda_check CHECK ((char_length(legenda) <= 300)),
    CONSTRAINT imagens_nome_arquivo_check CHECK ((char_length(nome_arquivo) <= 200)),
    CONSTRAINT imagens_tamanho_bytes_check CHECK ((tamanho_bytes >= 0))
);


--
-- Name: TABLE imagens; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.imagens IS 'Evidencias fotograficas: uma linha por foto, ligada a auditoria, pergunta e setor.';


--
-- Name: parametros_penalizacao; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.parametros_penalizacao (
    id integer NOT NULL,
    unidade_id smallint NOT NULL,
    classificacao text DEFAULT 'Áreas Comuns'::text NOT NULL,
    nota_minima numeric(5,3) DEFAULT 8 NOT NULL,
    pontos numeric(5,3) DEFAULT 1 NOT NULL,
    vigencia_inicio date NOT NULL,
    vigencia_fim date,
    ativo boolean DEFAULT true NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT parametros_penalizacao_classificacao_check CHECK ((classificacao = ANY (public.classificacoes_area()))),
    CONSTRAINT parametros_penalizacao_nota_minima_check CHECK (((nota_minima >= (0)::numeric) AND (nota_minima <= (10)::numeric))),
    CONSTRAINT parametros_penalizacao_pontos_check CHECK (((pontos >= (0)::numeric) AND (pontos <= (10)::numeric))),
    CONSTRAINT parametros_penalizacao_vigencia_fim_check CHECK (((vigencia_fim IS NULL) OR (EXTRACT(day FROM vigencia_fim) = (1)::numeric))),
    CONSTRAINT parametros_penalizacao_vigencia_inicio_check CHECK ((EXTRACT(day FROM vigencia_inicio) = (1)::numeric)),
    CONSTRAINT parametros_vigencia_ck CHECK (((vigencia_fim IS NULL) OR (vigencia_fim >= vigencia_inicio)))
);


--
-- Name: TABLE parametros_penalizacao; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.parametros_penalizacao IS 'Regra: se ao menos uma area da classificacao ficar abaixo da nota minima na Auditoria do Mes, todas as demais areas da unidade perdem os pontos (uma vez). Vale a partir da competencia de vigencia_inicio.';


--
-- Name: parametros_penalizacao_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.parametros_penalizacao ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.parametros_penalizacao_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: penalizacao_ocorrencias; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.penalizacao_ocorrencias (
    id integer NOT NULL,
    unidade_id smallint NOT NULL,
    competencia date NOT NULL,
    parametro_id integer NOT NULL,
    setor_id integer NOT NULL,
    auditoria_id uuid NOT NULL,
    nota numeric(6,3) NOT NULL,
    nota_minima numeric(5,3) NOT NULL,
    calculado_em timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE penalizacao_ocorrencias; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.penalizacao_ocorrencias IS 'Areas que ficaram abaixo da nota minima e causaram a penalizacao da unidade no mes.';


--
-- Name: penalizacao_ocorrencias_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.penalizacao_ocorrencias ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.penalizacao_ocorrencias_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: penalizacoes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.penalizacoes (
    id integer NOT NULL,
    auditoria_id uuid NOT NULL,
    unidade_id smallint NOT NULL,
    competencia date NOT NULL,
    parametro_id integer NOT NULL,
    pontos numeric(5,3) NOT NULL,
    calculado_em timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE penalizacoes; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.penalizacoes IS 'Desconto aplicado em cada area da unidade (uma vez por regra, nunca multiplicado).';


--
-- Name: penalizacoes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.penalizacoes ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.penalizacoes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: perguntas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.perguntas (
    id integer NOT NULL,
    checklist text NOT NULL,
    checklist_nome text NOT NULL,
    secao text NOT NULL,
    ordem smallint NOT NULL,
    texto text NOT NULL,
    instrucao text,
    versao smallint DEFAULT 1 NOT NULL,
    ativo boolean DEFAULT true NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT perguntas_checklist_check CHECK ((checklist ~ '^[a-z0-9_]{2,40}$'::text)),
    CONSTRAINT perguntas_checklist_nome_check CHECK (((char_length(checklist_nome) >= 2) AND (char_length(checklist_nome) <= 80))),
    CONSTRAINT perguntas_instrucao_check CHECK ((char_length(instrucao) <= 300)),
    CONSTRAINT perguntas_ordem_check CHECK (((ordem >= 1) AND (ordem <= 500))),
    CONSTRAINT perguntas_secao_check CHECK (((char_length(secao) >= 2) AND (char_length(secao) <= 80))),
    CONSTRAINT perguntas_texto_check CHECK (((char_length(texto) >= 5) AND (char_length(texto) <= 600))),
    CONSTRAINT perguntas_versao_check CHECK ((versao >= 1))
);


--
-- Name: TABLE perguntas; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.perguntas IS 'Perguntas de cada checklist. checklist = codigo que liga ao setor.';


--
-- Name: perguntas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.perguntas ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.perguntas_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: registro_acoes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.registro_acoes (
    id bigint NOT NULL,
    usuario_id uuid,
    acao text NOT NULL,
    tabela text,
    registro_id text,
    detalhes jsonb,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT registro_acoes_acao_check CHECK ((char_length(acao) <= 60)),
    CONSTRAINT registro_acoes_registro_id_check CHECK ((char_length(registro_id) <= 80)),
    CONSTRAINT registro_acoes_tabela_check CHECK ((char_length(tabela) <= 60))
);


--
-- Name: TABLE registro_acoes; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.registro_acoes IS 'Historico de acessos e acoes. So o administrador le; ninguem altera.';


--
-- Name: registro_acoes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.registro_acoes ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.registro_acoes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: respostas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.respostas (
    auditoria_id uuid NOT NULL,
    pergunta_id integer NOT NULL,
    resultado text NOT NULL,
    observacao text,
    CONSTRAINT respostas_comentario_check CHECK ((char_length(observacao) <= 500)),
    CONSTRAINT respostas_resultado_check CHECK ((resultado = ANY (ARRAY['C'::text, 'NC'::text, 'NA'::text])))
);


--
-- Name: TABLE respostas; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.respostas IS 'Uma linha por pergunta respondida em cada auditoria.';


--
-- Name: setores; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.setores (
    id integer NOT NULL,
    unidade_id smallint NOT NULL,
    codigo text,
    nome text NOT NULL,
    checklist text NOT NULL,
    responsavel_padrao text,
    ativo boolean DEFAULT true NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    participa_penalizacao boolean DEFAULT true NOT NULL,
    classificacao text DEFAULT 'Áreas Operacionais'::text NOT NULL,
    CONSTRAINT setores_checklist_check CHECK ((checklist ~ '^[a-z0-9_]{2,40}$'::text)),
    CONSTRAINT setores_classificacao_ck CHECK ((classificacao = ANY (public.classificacoes_area()))),
    CONSTRAINT setores_codigo_check CHECK ((char_length(codigo) <= 20)),
    CONSTRAINT setores_nome_check CHECK (((char_length(nome) >= 2) AND (char_length(nome) <= 80))),
    CONSTRAINT setores_responsavel_padrao_check CHECK ((char_length(responsavel_padrao) <= 120))
);


--
-- Name: TABLE setores; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.setores IS 'Setores e areas comuns de cada unidade. checklist define o formulario.';


--
-- Name: COLUMN setores.participa_penalizacao; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.setores.participa_penalizacao IS 'Se o setor (como padrinho de areas comuns) participa da regra de penalizacao.';


--
-- Name: setores_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.setores ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.setores_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: unidades; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.unidades (
    id smallint NOT NULL,
    codigo text NOT NULL,
    nome text NOT NULL,
    ativo boolean DEFAULT true NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT unidades_codigo_check CHECK ((codigo ~ '^[A-Z0-9_]{2,20}$'::text)),
    CONSTRAINT unidades_nome_check CHECK (((char_length(nome) >= 2) AND (char_length(nome) <= 80)))
);


--
-- Name: TABLE unidades; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.unidades IS 'Unidades da empresa que usam o app.';


--
-- Name: unidades_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.unidades ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.unidades_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: usuarios; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usuarios (
    id uuid NOT NULL,
    nome text NOT NULL,
    login text,
    email text,
    perfil text NOT NULL,
    ativo boolean DEFAULT true NOT NULL,
    trocar_senha boolean DEFAULT false NOT NULL,
    criado_em timestamp with time zone DEFAULT now() NOT NULL,
    desativado_em timestamp with time zone,
    CONSTRAINT usuarios_email_check CHECK ((char_length(email) <= 200)),
    CONSTRAINT usuarios_login_check CHECK ((login ~ '^[a-z0-9][a-z0-9._-]{2,39}$'::text)),
    CONSTRAINT usuarios_login_ou_email_ck CHECK (((login IS NOT NULL) OR (email IS NOT NULL))),
    CONSTRAINT usuarios_nome_check CHECK (((char_length(btrim(nome)) >= 2) AND (char_length(btrim(nome)) <= 120))),
    CONSTRAINT usuarios_perfil_check CHECK ((perfil = ANY (ARRAY['admin'::text, 'admin_local'::text, 'gestor'::text, 'auditor'::text, 'leitor'::text, 'consulta'::text])))
);


--
-- Name: TABLE usuarios; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.usuarios IS 'Usuarios do app e seus perfis. Inativo = sem acesso a nenhum dado.';


--
-- Name: usuarios_unidades; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usuarios_unidades (
    usuario_id uuid NOT NULL,
    unidade_id smallint NOT NULL
);


--
-- Name: TABLE usuarios_unidades; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.usuarios_unidades IS 'Unidades liberadas para cada usuario (gestor, auditor, leitor).';


--
-- Name: vw_auditorias; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_auditorias WITH (security_invoker='false', security_barrier='true') AS
 SELECT a.id,
    a.numero,
    a.unidade_id,
    u.nome AS unidade,
    a.setor_id,
    s.nome AS setor,
    s.classificacao,
    a.checklist,
    ( SELECT p.checklist_nome
           FROM public.perguntas p
          WHERE (p.checklist = a.checklist)
          ORDER BY p.ativo DESC, p.id
         LIMIT 1) AS checklist_nome,
    a.tipo_auditoria,
    a.auditor_id,
    au.nome AS auditor,
    a.responsavel,
    a.data_auditoria,
    a.competencia,
    a.competencia AS mes,
    (EXTRACT(year FROM a.competencia))::integer AS ano,
        CASE
            WHEN (EXTRACT(month FROM a.competencia) <= (6)::numeric) THEN 1
            ELSE 2
        END AS semestre,
    a.status,
    a.cronograma_id,
    a.qtd_conforme,
    a.qtd_nao_conforme,
    a.qtd_na,
    a.nota,
    a.penalizacao,
    a.nota_final,
    c.status AS competencia_status,
    c.resultados_publicados,
    a.criado_em
   FROM ((((public.auditorias a
     JOIN public.unidades u ON ((u.id = a.unidade_id)))
     JOIN public.setores s ON ((s.id = a.setor_id)))
     JOIN public.auditores au ON ((au.id = a.auditor_id)))
     LEFT JOIN public.competencias c ON (((c.unidade_id = a.unidade_id) AND (c.competencia = a.competencia))))
  WHERE ((a.cancelada_em IS NULL) AND public.pode_consultar(a.unidade_id));


--
-- Name: vw_conformidade_perguntas; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_conformidade_perguntas WITH (security_invoker='false', security_barrier='true') AS
 SELECT a.unidade_id,
    u.nome AS unidade,
    a.setor_id,
    s.nome AS setor,
    s.classificacao,
    a.checklist,
    a.tipo_auditoria,
    a.auditor_id,
    a.competencia,
    a.competencia AS mes,
    p.id AS pergunta_id,
    p.ordem,
    p.secao,
    p.texto AS pergunta,
    count(*) FILTER (WHERE (r.resultado = 'C'::text)) AS qtd_conforme,
    count(*) FILTER (WHERE (r.resultado = 'NC'::text)) AS qtd_nao_conforme,
    count(*) FILTER (WHERE (r.resultado = 'NA'::text)) AS qtd_na
   FROM ((((public.respostas r
     JOIN public.auditorias a ON ((a.id = r.auditoria_id)))
     JOIN public.perguntas p ON ((p.id = r.pergunta_id)))
     JOIN public.unidades u ON ((u.id = a.unidade_id)))
     JOIN public.setores s ON ((s.id = a.setor_id)))
  WHERE ((a.cancelada_em IS NULL) AND public.pode_consultar(a.unidade_id))
  GROUP BY a.unidade_id, u.nome, a.setor_id, s.nome, s.classificacao, a.checklist, a.tipo_auditoria, a.auditor_id, a.competencia, p.id, p.ordem, p.secao, p.texto;


--
-- Name: vw_cronograma; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_cronograma WITH (security_invoker='false', security_barrier='true') AS
 SELECT c.id,
    c.unidade_id,
    u.nome AS unidade,
    c.competencia,
    c.ano,
    c.mes,
    c.setor_id,
    s.nome AS setor,
    c.classificacao,
    c.data_programada,
    c.auditor_id,
    au.nome AS auditor,
    c.tipo_auditoria,
    c.status,
        CASE
            WHEN (c.status = 'realizada'::text) THEN 'Realizada'::text
            WHEN (c.status = 'cancelada'::text) THEN 'Cancelada'::text
            WHEN (c.status = 'em_andamento'::text) THEN 'Em andamento'::text
            WHEN (c.data_programada < ((now() AT TIME ZONE 'America/Sao_Paulo'::text))::date) THEN 'Atrasada'::text
            ELSE 'Pendente'::text
        END AS situacao,
    c.data_realizacao,
    c.auditoria_id,
    c.observacoes,
    c.reagendamentos,
    a.nota,
    a.nota_final
   FROM ((((public.cronograma c
     JOIN public.unidades u ON ((u.id = c.unidade_id)))
     JOIN public.setores s ON ((s.id = c.setor_id)))
     JOIN public.auditores au ON ((au.id = c.auditor_id)))
     LEFT JOIN public.auditorias a ON ((a.id = c.auditoria_id)))
  WHERE public.pode_ver_unidade(c.unidade_id);


--
-- Name: vw_penalizacao_ocorrencias; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_penalizacao_ocorrencias WITH (security_invoker='false', security_barrier='true') AS
 SELECT o.id,
    o.unidade_id,
    u.nome AS unidade,
    o.competencia,
    o.setor_id,
    s.nome AS setor,
    s.classificacao,
    o.auditoria_id,
    a.numero,
    o.nota,
    o.nota_minima,
    ( SELECT count(*) AS count
           FROM public.penalizacoes p
          WHERE ((p.unidade_id = o.unidade_id) AND (p.competencia = o.competencia) AND (p.parametro_id = o.parametro_id))) AS areas_penalizadas,
    c.status AS competencia_status
   FROM ((((public.penalizacao_ocorrencias o
     JOIN public.unidades u ON ((u.id = o.unidade_id)))
     JOIN public.setores s ON ((s.id = o.setor_id)))
     JOIN public.auditorias a ON ((a.id = o.auditoria_id)))
     LEFT JOIN public.competencias c ON (((c.unidade_id = o.unidade_id) AND (c.competencia = o.competencia))))
  WHERE public.pode_consultar(o.unidade_id);


--
-- Name: vw_penalizacoes; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_penalizacoes WITH (security_invoker='false', security_barrier='true') AS
 SELECT pe.id,
    pe.auditoria_id,
    a.numero,
    pe.unidade_id,
    u.nome AS unidade,
    pe.competencia,
    a.setor_id,
    s.nome AS setor,
    s.classificacao,
    a.nota AS nota_original,
    pe.pontos,
    a.nota_final,
    pp.classificacao AS classificacao_gatilho,
    pp.nota_minima AS nota_minima_regra,
    ( SELECT string_agg((((so.nome || ' ('::text) || replace(TRIM(BOTH FROM to_char(o.nota, '990D000'::text)), '.'::text, ','::text)) || ')'::text), ', '::text ORDER BY o.nota) AS string_agg
           FROM (public.penalizacao_ocorrencias o
             JOIN public.setores so ON ((so.id = o.setor_id)))
          WHERE ((o.unidade_id = pe.unidade_id) AND (o.competencia = pe.competencia) AND (o.parametro_id = pe.parametro_id))) AS causas,
    c.status AS competencia_status
   FROM (((((public.penalizacoes pe
     JOIN public.auditorias a ON ((a.id = pe.auditoria_id)))
     JOIN public.setores s ON ((s.id = a.setor_id)))
     JOIN public.unidades u ON ((u.id = pe.unidade_id)))
     JOIN public.parametros_penalizacao pp ON ((pp.id = pe.parametro_id)))
     LEFT JOIN public.competencias c ON (((c.unidade_id = pe.unidade_id) AND (c.competencia = pe.competencia))))
  WHERE ((a.cancelada_em IS NULL) AND public.pode_consultar(pe.unidade_id));


--
-- Name: vw_publico_setores; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_publico_setores WITH (security_invoker='false', security_barrier='true') AS
 SELECT c.unidade_id,
    u.nome AS unidade,
    c.competencia,
    (EXTRACT(year FROM c.competencia))::integer AS ano,
    (EXTRACT(month FROM c.competencia))::integer AS mes,
    s.id AS setor_id,
    s.nome AS setor,
    s.classificacao,
        CASE
            WHEN (a.id IS NOT NULL) THEN 'Concluído'::text
            WHEN (cr.status = 'em_andamento'::text) THEN 'Em andamento'::text
            WHEN (cr.id IS NOT NULL) THEN 'Agendado'::text
            ELSE 'Não auditado'::text
        END AS status,
    cr.data_programada,
    a.data_auditoria AS data_realizacao,
    c.resultados_publicados,
        CASE
            WHEN c.resultados_publicados THEN a.nota
            ELSE NULL::numeric
        END AS nota,
        CASE
            WHEN c.resultados_publicados THEN a.penalizacao
            ELSE NULL::numeric
        END AS penalizacao,
        CASE
            WHEN c.resultados_publicados THEN a.nota_final
            ELSE NULL::numeric
        END AS nota_final,
        CASE
            WHEN c.resultados_publicados THEN a.qtd_conforme
            ELSE NULL::smallint
        END AS qtd_conforme,
        CASE
            WHEN c.resultados_publicados THEN a.qtd_nao_conforme
            ELSE NULL::smallint
        END AS qtd_nao_conforme,
        CASE
            WHEN ((NOT c.resultados_publicados) OR (a.nota_final IS NULL)) THEN NULL::text
            WHEN (a.nota_final >= (9)::numeric) THEN 'Excelente'::text
            WHEN (a.nota_final >= (8)::numeric) THEN 'Bom'::text
            WHEN (a.nota_final >= (7)::numeric) THEN 'Regular'::text
            ELSE 'Precisa melhorar'::text
        END AS desempenho,
    c.status AS competencia_status
   FROM ((((public.competencias c
     JOIN public.unidades u ON (((u.id = c.unidade_id) AND u.ativo)))
     JOIN public.setores s ON ((s.unidade_id = c.unidade_id)))
     LEFT JOIN LATERAL ( SELECT x.id,
            x.status,
            x.data_programada
           FROM public.cronograma x
          WHERE ((x.setor_id = s.id) AND (x.competencia = c.competencia) AND (x.tipo_auditoria = 'Auditoria do Mês'::text) AND (x.status <> 'cancelada'::text))
          ORDER BY x.data_programada
         LIMIT 1) cr ON (true))
     LEFT JOIN LATERAL ( SELECT y.id,
            y.data_auditoria,
            y.nota,
            y.penalizacao,
            y.nota_final,
            y.qtd_conforme,
            y.qtd_nao_conforme
           FROM public.auditorias y
          WHERE ((y.setor_id = s.id) AND (y.competencia = c.competencia) AND (y.tipo_auditoria = 'Auditoria do Mês'::text) AND (y.cancelada_em IS NULL))
          ORDER BY y.data_auditoria DESC, y.criado_em DESC
         LIMIT 1) a ON (true))
  WHERE (s.ativo OR (a.id IS NOT NULL) OR (cr.id IS NOT NULL));


--
-- Name: VIEW vw_publico_setores; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.vw_publico_setores IS 'Painel publico: andamento por setor e mes. Notas so de meses publicados.';


--
-- Name: vw_publico_unidades; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.vw_publico_unidades WITH (security_invoker='false') AS
 SELECT id,
    nome
   FROM public.unidades u
  WHERE ativo;


--
-- Name: areas_comuns areas_comuns_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.areas_comuns
    ADD CONSTRAINT areas_comuns_pkey PRIMARY KEY (id);


--
-- Name: areas_comuns areas_comuns_setor_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.areas_comuns
    ADD CONSTRAINT areas_comuns_setor_id_key UNIQUE (setor_id);


--
-- Name: auditores auditores_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditores
    ADD CONSTRAINT auditores_pkey PRIMARY KEY (id);


--
-- Name: auditores_unidades auditores_unidades_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditores_unidades
    ADD CONSTRAINT auditores_unidades_pkey PRIMARY KEY (auditor_id, unidade_id);


--
-- Name: auditores auditores_usuario_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditores
    ADD CONSTRAINT auditores_usuario_id_key UNIQUE (usuario_id);


--
-- Name: auditorias auditorias_id_setor_uk; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditorias
    ADD CONSTRAINT auditorias_id_setor_uk UNIQUE (id, setor_id);


--
-- Name: auditorias auditorias_numero_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditorias
    ADD CONSTRAINT auditorias_numero_key UNIQUE (numero);


--
-- Name: auditorias auditorias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditorias
    ADD CONSTRAINT auditorias_pkey PRIMARY KEY (id);


--
-- Name: competencias competencias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.competencias
    ADD CONSTRAINT competencias_pkey PRIMARY KEY (id);


--
-- Name: competencias competencias_uk; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.competencias
    ADD CONSTRAINT competencias_uk UNIQUE (unidade_id, competencia);


--
-- Name: cronograma cronograma_auditoria_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cronograma
    ADD CONSTRAINT cronograma_auditoria_id_key UNIQUE (auditoria_id);


--
-- Name: cronograma cronograma_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cronograma
    ADD CONSTRAINT cronograma_pkey PRIMARY KEY (id);


--
-- Name: imagens imagens_caminho_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagens
    ADD CONSTRAINT imagens_caminho_key UNIQUE (caminho);


--
-- Name: imagens imagens_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagens
    ADD CONSTRAINT imagens_pkey PRIMARY KEY (id);


--
-- Name: parametros_penalizacao parametros_penalizacao_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.parametros_penalizacao
    ADD CONSTRAINT parametros_penalizacao_pkey PRIMARY KEY (id);


--
-- Name: penalizacao_ocorrencias penalizacao_ocorrencias_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacao_ocorrencias
    ADD CONSTRAINT penalizacao_ocorrencias_pkey PRIMARY KEY (id);


--
-- Name: penalizacao_ocorrencias penalizacao_ocorrencias_uk; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacao_ocorrencias
    ADD CONSTRAINT penalizacao_ocorrencias_uk UNIQUE (unidade_id, competencia, parametro_id, setor_id);


--
-- Name: penalizacoes penalizacoes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacoes
    ADD CONSTRAINT penalizacoes_pkey PRIMARY KEY (id);


--
-- Name: penalizacoes penalizacoes_uk; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacoes
    ADD CONSTRAINT penalizacoes_uk UNIQUE (auditoria_id, parametro_id);


--
-- Name: perguntas perguntas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.perguntas
    ADD CONSTRAINT perguntas_pkey PRIMARY KEY (id);


--
-- Name: registro_acoes registro_acoes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.registro_acoes
    ADD CONSTRAINT registro_acoes_pkey PRIMARY KEY (id);


--
-- Name: respostas respostas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.respostas
    ADD CONSTRAINT respostas_pkey PRIMARY KEY (auditoria_id, pergunta_id);


--
-- Name: setores setores_id_unidade_uk; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.setores
    ADD CONSTRAINT setores_id_unidade_uk UNIQUE (id, unidade_id);


--
-- Name: setores setores_nome_uk; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.setores
    ADD CONSTRAINT setores_nome_uk UNIQUE (unidade_id, nome);


--
-- Name: setores setores_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.setores
    ADD CONSTRAINT setores_pkey PRIMARY KEY (id);


--
-- Name: unidades unidades_codigo_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.unidades
    ADD CONSTRAINT unidades_codigo_key UNIQUE (codigo);


--
-- Name: unidades unidades_nome_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.unidades
    ADD CONSTRAINT unidades_nome_key UNIQUE (nome);


--
-- Name: unidades unidades_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.unidades
    ADD CONSTRAINT unidades_pkey PRIMARY KEY (id);


--
-- Name: usuarios usuarios_login_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_login_key UNIQUE (login);


--
-- Name: usuarios usuarios_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_pkey PRIMARY KEY (id);


--
-- Name: usuarios_unidades usuarios_unidades_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios_unidades
    ADD CONSTRAINT usuarios_unidades_pkey PRIMARY KEY (usuario_id, unidade_id);


--
-- Name: auditorias_auditor_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auditorias_auditor_idx ON public.auditorias USING btree (auditor_id, data_auditoria DESC);


--
-- Name: auditorias_setor_data_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auditorias_setor_data_idx ON public.auditorias USING btree (setor_id, criado_em DESC);


--
-- Name: auditorias_tipo_mes_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auditorias_tipo_mes_idx ON public.auditorias USING btree (setor_id, tipo_auditoria, data_auditoria) WHERE (cancelada_em IS NULL);


--
-- Name: auditorias_unidade_comp_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auditorias_unidade_comp_idx ON public.auditorias USING btree (unidade_id, competencia, tipo_auditoria) WHERE (cancelada_em IS NULL);


--
-- Name: auditorias_unidade_data_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX auditorias_unidade_data_idx ON public.auditorias USING btree (unidade_id, data_auditoria DESC);


--
-- Name: cronograma_auditor_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX cronograma_auditor_idx ON public.cronograma USING btree (auditor_id, competencia);


--
-- Name: cronograma_setor_mes_uk; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX cronograma_setor_mes_uk ON public.cronograma USING btree (setor_id, competencia, tipo_auditoria) WHERE (status <> 'cancelada'::text);


--
-- Name: cronograma_unidade_comp_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX cronograma_unidade_comp_idx ON public.cronograma USING btree (unidade_id, competencia);


--
-- Name: imagens_auditoria_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX imagens_auditoria_idx ON public.imagens USING btree (auditoria_id, pergunta_id);


--
-- Name: parametros_unidade_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX parametros_unidade_idx ON public.parametros_penalizacao USING btree (unidade_id, classificacao, vigencia_inicio DESC) WHERE ativo;


--
-- Name: penalizacoes_unidade_comp_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX penalizacoes_unidade_comp_idx ON public.penalizacoes USING btree (unidade_id, competencia);


--
-- Name: perguntas_checklist_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX perguntas_checklist_idx ON public.perguntas USING btree (checklist) WHERE ativo;


--
-- Name: perguntas_ordem_ativa_uk; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX perguntas_ordem_ativa_uk ON public.perguntas USING btree (checklist, ordem) WHERE ativo;


--
-- Name: registro_acoes_data_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX registro_acoes_data_idx ON public.registro_acoes USING btree (criado_em DESC);


--
-- Name: registro_acoes_usuario_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX registro_acoes_usuario_idx ON public.registro_acoes USING btree (usuario_id, criado_em DESC);


--
-- Name: respostas_pergunta_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX respostas_pergunta_idx ON public.respostas USING btree (pergunta_id);


--
-- Name: setores_unidade_classif_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX setores_unidade_classif_idx ON public.setores USING btree (unidade_id, classificacao) WHERE ativo;


--
-- Name: setores_unidade_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX setores_unidade_idx ON public.setores USING btree (unidade_id) WHERE ativo;


--
-- Name: areas_comuns areas_comuns_recalcular; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER areas_comuns_recalcular AFTER INSERT OR UPDATE ON public.areas_comuns FOR EACH ROW EXECUTE FUNCTION public.tg_recalcular_por_cadastro();


--
-- Name: areas_comuns areas_comuns_valida; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER areas_comuns_valida BEFORE INSERT OR UPDATE ON public.areas_comuns FOR EACH ROW EXECUTE FUNCTION public.tg_areas_comuns_valida();


--
-- Name: cronograma cronograma_valida; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER cronograma_valida BEFORE INSERT OR UPDATE ON public.cronograma FOR EACH ROW EXECUTE FUNCTION public.tg_cronograma_valida();


--
-- Name: parametros_penalizacao parametros_recalcular; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER parametros_recalcular AFTER INSERT OR DELETE OR UPDATE ON public.parametros_penalizacao FOR EACH ROW EXECUTE FUNCTION public.tg_recalcular_por_cadastro();


--
-- Name: perguntas perguntas_protege_historico; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER perguntas_protege_historico BEFORE UPDATE ON public.perguntas FOR EACH ROW EXECUTE FUNCTION public.tg_perguntas_protege_historico();


--
-- Name: areas_comuns registrar_areas; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_areas AFTER INSERT OR DELETE OR UPDATE ON public.areas_comuns FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: auditores_unidades registrar_aud_unid; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_aud_unid AFTER INSERT OR DELETE OR UPDATE ON public.auditores_unidades FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: auditores registrar_auditores; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_auditores AFTER INSERT OR DELETE OR UPDATE ON public.auditores FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: cronograma registrar_cronograma; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_cronograma AFTER INSERT OR DELETE OR UPDATE ON public.cronograma FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: parametros_penalizacao registrar_parametros; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_parametros AFTER INSERT OR DELETE OR UPDATE ON public.parametros_penalizacao FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: perguntas registrar_perguntas; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_perguntas AFTER INSERT OR DELETE OR UPDATE ON public.perguntas FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: setores registrar_setores; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_setores AFTER INSERT OR DELETE OR UPDATE ON public.setores FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: unidades registrar_unidades; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_unidades AFTER INSERT OR DELETE OR UPDATE ON public.unidades FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: usuarios_unidades registrar_usu_unidades; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_usu_unidades AFTER INSERT OR DELETE OR UPDATE ON public.usuarios_unidades FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: usuarios registrar_usuarios; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER registrar_usuarios AFTER INSERT OR DELETE OR UPDATE ON public.usuarios FOR EACH ROW EXECUTE FUNCTION public.tg_registrar_alteracao();


--
-- Name: setores setores_recalcular; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER setores_recalcular AFTER UPDATE OF classificacao, participa_penalizacao ON public.setores FOR EACH ROW EXECUTE FUNCTION public.tg_recalcular_por_cadastro();


--
-- Name: setores setores_sincroniza_area_comum; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER setores_sincroniza_area_comum AFTER INSERT OR UPDATE OF classificacao ON public.setores FOR EACH ROW EXECUTE FUNCTION public.tg_setores_sincroniza_area_comum();


--
-- Name: setores setores_valida_checklist; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER setores_valida_checklist BEFORE INSERT OR UPDATE OF checklist ON public.setores FOR EACH ROW EXECUTE FUNCTION public.tg_setores_valida_checklist();


--
-- Name: unidades unidades_parametro_padrao; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER unidades_parametro_padrao AFTER INSERT ON public.unidades FOR EACH ROW EXECUTE FUNCTION public.tg_unidades_parametro_padrao();


--
-- Name: areas_comuns areas_comuns_setor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.areas_comuns
    ADD CONSTRAINT areas_comuns_setor_id_fkey FOREIGN KEY (setor_id) REFERENCES public.setores(id);


--
-- Name: areas_comuns areas_comuns_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.areas_comuns
    ADD CONSTRAINT areas_comuns_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: auditores_unidades auditores_unidades_auditor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditores_unidades
    ADD CONSTRAINT auditores_unidades_auditor_id_fkey FOREIGN KEY (auditor_id) REFERENCES public.auditores(id) ON DELETE CASCADE;


--
-- Name: auditores_unidades auditores_unidades_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditores_unidades
    ADD CONSTRAINT auditores_unidades_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: auditores auditores_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditores
    ADD CONSTRAINT auditores_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: auditorias auditorias_auditor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditorias
    ADD CONSTRAINT auditorias_auditor_id_fkey FOREIGN KEY (auditor_id) REFERENCES public.auditores(id);


--
-- Name: auditorias auditorias_cronograma_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditorias
    ADD CONSTRAINT auditorias_cronograma_id_fkey FOREIGN KEY (cronograma_id) REFERENCES public.cronograma(id);


--
-- Name: auditorias auditorias_setor_da_unidade_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditorias
    ADD CONSTRAINT auditorias_setor_da_unidade_fk FOREIGN KEY (setor_id, unidade_id) REFERENCES public.setores(id, unidade_id);


--
-- Name: auditorias auditorias_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditorias
    ADD CONSTRAINT auditorias_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: auditorias auditorias_usuario_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.auditorias
    ADD CONSTRAINT auditorias_usuario_fk FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: competencias competencias_fechada_por_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.competencias
    ADD CONSTRAINT competencias_fechada_por_fkey FOREIGN KEY (fechada_por) REFERENCES public.usuarios(id);


--
-- Name: competencias competencias_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.competencias
    ADD CONSTRAINT competencias_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: cronograma cronograma_auditor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cronograma
    ADD CONSTRAINT cronograma_auditor_id_fkey FOREIGN KEY (auditor_id) REFERENCES public.auditores(id);


--
-- Name: cronograma cronograma_auditoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cronograma
    ADD CONSTRAINT cronograma_auditoria_id_fkey FOREIGN KEY (auditoria_id) REFERENCES public.auditorias(id);


--
-- Name: cronograma cronograma_setor_unidade_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cronograma
    ADD CONSTRAINT cronograma_setor_unidade_fk FOREIGN KEY (setor_id, unidade_id) REFERENCES public.setores(id, unidade_id);


--
-- Name: cronograma cronograma_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.cronograma
    ADD CONSTRAINT cronograma_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: imagens imagens_auditoria_setor_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagens
    ADD CONSTRAINT imagens_auditoria_setor_fk FOREIGN KEY (auditoria_id, setor_id) REFERENCES public.auditorias(id, setor_id) ON DELETE CASCADE;


--
-- Name: imagens imagens_resposta_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagens
    ADD CONSTRAINT imagens_resposta_fk FOREIGN KEY (auditoria_id, pergunta_id) REFERENCES public.respostas(auditoria_id, pergunta_id) ON DELETE CASCADE;


--
-- Name: imagens imagens_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.imagens
    ADD CONSTRAINT imagens_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: parametros_penalizacao parametros_penalizacao_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.parametros_penalizacao
    ADD CONSTRAINT parametros_penalizacao_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: penalizacao_ocorrencias penalizacao_ocorrencias_auditoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacao_ocorrencias
    ADD CONSTRAINT penalizacao_ocorrencias_auditoria_id_fkey FOREIGN KEY (auditoria_id) REFERENCES public.auditorias(id);


--
-- Name: penalizacao_ocorrencias penalizacao_ocorrencias_parametro_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacao_ocorrencias
    ADD CONSTRAINT penalizacao_ocorrencias_parametro_id_fkey FOREIGN KEY (parametro_id) REFERENCES public.parametros_penalizacao(id);


--
-- Name: penalizacao_ocorrencias penalizacao_ocorrencias_setor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacao_ocorrencias
    ADD CONSTRAINT penalizacao_ocorrencias_setor_id_fkey FOREIGN KEY (setor_id) REFERENCES public.setores(id);


--
-- Name: penalizacao_ocorrencias penalizacao_ocorrencias_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacao_ocorrencias
    ADD CONSTRAINT penalizacao_ocorrencias_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: penalizacoes penalizacoes_auditoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacoes
    ADD CONSTRAINT penalizacoes_auditoria_id_fkey FOREIGN KEY (auditoria_id) REFERENCES public.auditorias(id) ON DELETE CASCADE;


--
-- Name: penalizacoes penalizacoes_parametro_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacoes
    ADD CONSTRAINT penalizacoes_parametro_id_fkey FOREIGN KEY (parametro_id) REFERENCES public.parametros_penalizacao(id);


--
-- Name: penalizacoes penalizacoes_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penalizacoes
    ADD CONSTRAINT penalizacoes_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: registro_acoes registro_acoes_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.registro_acoes
    ADD CONSTRAINT registro_acoes_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id);


--
-- Name: respostas respostas_auditoria_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.respostas
    ADD CONSTRAINT respostas_auditoria_id_fkey FOREIGN KEY (auditoria_id) REFERENCES public.auditorias(id) ON DELETE CASCADE;


--
-- Name: respostas respostas_pergunta_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.respostas
    ADD CONSTRAINT respostas_pergunta_id_fkey FOREIGN KEY (pergunta_id) REFERENCES public.perguntas(id);


--
-- Name: setores setores_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.setores
    ADD CONSTRAINT setores_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: usuarios usuarios_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios
    ADD CONSTRAINT usuarios_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE RESTRICT;


--
-- Name: usuarios_unidades usuarios_unidades_unidade_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios_unidades
    ADD CONSTRAINT usuarios_unidades_unidade_id_fkey FOREIGN KEY (unidade_id) REFERENCES public.unidades(id);


--
-- Name: usuarios_unidades usuarios_unidades_usuario_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usuarios_unidades
    ADD CONSTRAINT usuarios_unidades_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES public.usuarios(id) ON DELETE CASCADE;


--
-- Name: areas_comuns; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.areas_comuns ENABLE ROW LEVEL SECURITY;

--
-- Name: areas_comuns areas_comuns_admin_alterar; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY areas_comuns_admin_alterar ON public.areas_comuns FOR UPDATE TO authenticated USING (public.e_admin_unidade(unidade_id)) WITH CHECK (public.e_admin_unidade(unidade_id));


--
-- Name: areas_comuns areas_comuns_admin_inserir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY areas_comuns_admin_inserir ON public.areas_comuns FOR INSERT TO authenticated WITH CHECK (public.e_admin_unidade(( SELECT s.unidade_id
   FROM public.setores s
  WHERE (s.id = areas_comuns.setor_id))));


--
-- Name: areas_comuns areas_comuns_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY areas_comuns_ler ON public.areas_comuns FOR SELECT TO authenticated USING (public.pode_consultar(unidade_id));


--
-- Name: auditores; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.auditores ENABLE ROW LEVEL SECURITY;

--
-- Name: auditores auditores_admin_alterar; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY auditores_admin_alterar ON public.auditores FOR UPDATE TO authenticated USING ((public.e_admin() OR ((public.meu_papel() = 'admin_local'::text) AND (EXISTS ( SELECT 1
   FROM public.auditores_unidades au
  WHERE ((au.auditor_id = auditores.id) AND (au.unidade_id = ANY (public.minhas_unidades())))))))) WITH CHECK (public.e_algum_admin());


--
-- Name: auditores auditores_admin_inserir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY auditores_admin_inserir ON public.auditores FOR INSERT TO authenticated WITH CHECK (public.e_algum_admin());


--
-- Name: auditores auditores_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY auditores_ler ON public.auditores FOR SELECT TO authenticated USING ((public.meu_papel() <> ''::text));


--
-- Name: auditores_unidades; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.auditores_unidades ENABLE ROW LEVEL SECURITY;

--
-- Name: auditores_unidades auditores_unidades_excluir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY auditores_unidades_excluir ON public.auditores_unidades FOR DELETE TO authenticated USING (public.e_admin_unidade(unidade_id));


--
-- Name: auditores_unidades auditores_unidades_inserir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY auditores_unidades_inserir ON public.auditores_unidades FOR INSERT TO authenticated WITH CHECK (public.e_admin_unidade(unidade_id));


--
-- Name: auditores_unidades auditores_unidades_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY auditores_unidades_ler ON public.auditores_unidades FOR SELECT TO authenticated USING ((public.meu_papel() <> ''::text));


--
-- Name: auditorias; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.auditorias ENABLE ROW LEVEL SECURITY;

--
-- Name: auditorias auditorias_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY auditorias_ler ON public.auditorias FOR SELECT TO authenticated USING (public.pode_ver_unidade(unidade_id));


--
-- Name: competencias; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.competencias ENABLE ROW LEVEL SECURITY;

--
-- Name: competencias competencias_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY competencias_ler ON public.competencias FOR SELECT TO authenticated USING (public.pode_consultar(unidade_id));


--
-- Name: cronograma; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.cronograma ENABLE ROW LEVEL SECURITY;

--
-- Name: cronograma cronograma_alterar; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY cronograma_alterar ON public.cronograma FOR UPDATE TO authenticated USING (public.e_admin_unidade(unidade_id)) WITH CHECK (public.e_admin_unidade(unidade_id));


--
-- Name: cronograma cronograma_inserir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY cronograma_inserir ON public.cronograma FOR INSERT TO authenticated WITH CHECK (public.e_admin_unidade(unidade_id));


--
-- Name: cronograma cronograma_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY cronograma_ler ON public.cronograma FOR SELECT TO authenticated USING (public.pode_ver_unidade(unidade_id));


--
-- Name: imagens; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.imagens ENABLE ROW LEVEL SECURITY;

--
-- Name: imagens imagens_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY imagens_ler ON public.imagens FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.auditorias a
  WHERE ((a.id = imagens.auditoria_id) AND public.pode_ver_unidade(a.unidade_id)))));


--
-- Name: penalizacao_ocorrencias ocorrencias_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY ocorrencias_ler ON public.penalizacao_ocorrencias FOR SELECT TO authenticated USING (public.pode_ver_unidade(unidade_id));


--
-- Name: parametros_penalizacao parametros_alterar; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY parametros_alterar ON public.parametros_penalizacao FOR UPDATE TO authenticated USING (public.e_admin_unidade(unidade_id)) WITH CHECK (public.e_admin_unidade(unidade_id));


--
-- Name: parametros_penalizacao parametros_inserir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY parametros_inserir ON public.parametros_penalizacao FOR INSERT TO authenticated WITH CHECK (public.e_admin_unidade(unidade_id));


--
-- Name: parametros_penalizacao parametros_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY parametros_ler ON public.parametros_penalizacao FOR SELECT TO authenticated USING (public.pode_consultar(unidade_id));


--
-- Name: parametros_penalizacao; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.parametros_penalizacao ENABLE ROW LEVEL SECURITY;

--
-- Name: penalizacao_ocorrencias; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.penalizacao_ocorrencias ENABLE ROW LEVEL SECURITY;

--
-- Name: penalizacoes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.penalizacoes ENABLE ROW LEVEL SECURITY;

--
-- Name: penalizacoes penalizacoes_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY penalizacoes_ler ON public.penalizacoes FOR SELECT TO authenticated USING (public.pode_ver_unidade(unidade_id));


--
-- Name: perguntas; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.perguntas ENABLE ROW LEVEL SECURITY;

--
-- Name: perguntas perguntas_admin_alterar; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY perguntas_admin_alterar ON public.perguntas FOR UPDATE TO authenticated USING (public.e_admin()) WITH CHECK (public.e_admin());


--
-- Name: perguntas perguntas_admin_inserir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY perguntas_admin_inserir ON public.perguntas FOR INSERT TO authenticated WITH CHECK (public.e_admin());


--
-- Name: perguntas perguntas_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY perguntas_ler ON public.perguntas FOR SELECT TO authenticated USING ((public.meu_papel() <> ''::text));


--
-- Name: registro_acoes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.registro_acoes ENABLE ROW LEVEL SECURITY;

--
-- Name: registro_acoes registro_acoes_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY registro_acoes_ler ON public.registro_acoes FOR SELECT TO authenticated USING (public.e_algum_admin());


--
-- Name: respostas; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.respostas ENABLE ROW LEVEL SECURITY;

--
-- Name: respostas respostas_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY respostas_ler ON public.respostas FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.auditorias a
  WHERE ((a.id = respostas.auditoria_id) AND public.pode_ver_unidade(a.unidade_id)))));


--
-- Name: setores; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.setores ENABLE ROW LEVEL SECURITY;

--
-- Name: setores setores_admin_alterar; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY setores_admin_alterar ON public.setores FOR UPDATE TO authenticated USING (public.e_admin_unidade(unidade_id)) WITH CHECK (public.e_admin_unidade(unidade_id));


--
-- Name: setores setores_admin_inserir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY setores_admin_inserir ON public.setores FOR INSERT TO authenticated WITH CHECK (public.e_admin_unidade(unidade_id));


--
-- Name: setores setores_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY setores_ler ON public.setores FOR SELECT TO authenticated USING (public.pode_consultar(unidade_id));


--
-- Name: unidades; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.unidades ENABLE ROW LEVEL SECURITY;

--
-- Name: unidades unidades_admin_alterar; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY unidades_admin_alterar ON public.unidades FOR UPDATE TO authenticated USING (public.e_admin()) WITH CHECK (public.e_admin());


--
-- Name: unidades unidades_admin_inserir; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY unidades_admin_inserir ON public.unidades FOR INSERT TO authenticated WITH CHECK (public.e_admin());


--
-- Name: unidades unidades_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY unidades_ler ON public.unidades FOR SELECT TO authenticated USING (public.pode_consultar(id));


--
-- Name: usuarios; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.usuarios ENABLE ROW LEVEL SECURITY;

--
-- Name: usuarios usuarios_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY usuarios_ler ON public.usuarios FOR SELECT TO authenticated USING (((id = auth.uid()) OR public.e_admin() OR ((public.meu_papel() = 'admin_local'::text) AND (EXISTS ( SELECT 1
   FROM public.usuarios_unidades uu
  WHERE ((uu.usuario_id = usuarios.id) AND (uu.unidade_id = ANY (public.minhas_unidades()))))))));


--
-- Name: usuarios_unidades; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.usuarios_unidades ENABLE ROW LEVEL SECURITY;

--
-- Name: usuarios_unidades usuarios_unidades_ler; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY usuarios_unidades_ler ON public.usuarios_unidades FOR SELECT TO authenticated USING (((usuario_id = auth.uid()) OR public.e_admin() OR ((public.meu_papel() = 'admin_local'::text) AND (unidade_id = ANY (public.minhas_unidades())))));


--
-- PostgreSQL database dump complete
--

\unrestrict oRdo2U0uix1EXqRBKGoqS8B6q4oi8tAxAD1J9mGgH4RoG5hO4jvDxklq3Xuoann

