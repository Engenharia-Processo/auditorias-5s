-- =====================================================================
-- 02. Seguranca: papeis, funcoes de permissao e Row Level Security
--
-- Papel e unidades de cada usuario ficam em auth.users.raw_app_meta_data:
--   { "papel_5s": "auditor", "unidades_5s": [1, 2] }
-- app_metadata so pode ser alterado pelo servidor (nunca pelo navegador).
--
-- Papeis:
--   admin     -> tudo, todas as unidades
--   gestor    -> registra e ve tudo das suas unidades
--   auditor   -> registra e ve tudo das suas unidades
--   leitor    -> ve tudo das suas unidades (painel completo), nao registra
--   consulta  -> usuario generico: notas e graficos de todas as unidades,
--                sem fotos, comentarios, observacoes nem e-mails
--   (sem papel) -> nao ve nada
-- =====================================================================

-- ---------------------------------------------------------------------
-- Funcoes de leitura do token
-- ---------------------------------------------------------------------
create or replace function public.meu_papel()
returns text
language sql stable
set search_path = ''
as $$
  select case
    when auth.jwt() -> 'app_metadata' ->> 'papel_5s'
         in ('admin', 'gestor', 'auditor', 'leitor', 'consulta')
      then auth.jwt() -> 'app_metadata' ->> 'papel_5s'
    else ''
  end
$$;

create or replace function public.minhas_unidades()
returns smallint[]
language sql stable
set search_path = ''
as $$
  select coalesce(array(
    select (v #>> '{}')::smallint
    from jsonb_array_elements(
           case when jsonb_typeof(auth.jwt() -> 'app_metadata' -> 'unidades_5s') = 'array'
                then auth.jwt() -> 'app_metadata' -> 'unidades_5s'
                else '[]'::jsonb end) as v
    where (v #>> '{}') ~ '^[0-9]{1,4}$'
  ), '{}'::smallint[])
$$;

-- Ve o detalhe (respostas, comentarios, fotos) da unidade
create or replace function public.pode_ver_unidade(p_unidade smallint)
returns boolean
language sql stable
set search_path = ''
as $$
  select public.meu_papel() = 'admin'
      or (public.meu_papel() in ('gestor', 'auditor', 'leitor')
          and p_unidade = any (public.minhas_unidades()))
$$;

-- Ve notas e graficos (sem dados sensiveis) da unidade
create or replace function public.pode_consultar(p_unidade smallint)
returns boolean
language sql stable
set search_path = ''
as $$
  select public.meu_papel() = 'consulta' or public.pode_ver_unidade(p_unidade)
$$;

-- Registra auditorias na unidade
create or replace function public.pode_registrar(p_unidade smallint)
returns boolean
language sql stable
set search_path = ''
as $$
  select public.meu_papel() = 'admin'
      or (public.meu_papel() in ('gestor', 'auditor')
          and p_unidade = any (public.minhas_unidades()))
$$;

create or replace function public.e_admin()
returns boolean
language sql stable
set search_path = ''
as $$ select public.meu_papel() = 'admin' $$;

-- ---------------------------------------------------------------------
-- Privilegios: ninguem anonimo acessa nada; usuarios logados so o que as
-- politicas abaixo liberarem.
-- ---------------------------------------------------------------------
revoke all on all tables    in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke execute on all functions in schema public from anon, public;

grant select on public.unidades, public.setores, public.perguntas,
                public.auditorias, public.respostas to authenticated;
grant insert, update on public.unidades, public.setores, public.perguntas to authenticated;

grant execute on function public.meu_papel(), public.minhas_unidades(),
  public.pode_ver_unidade(smallint), public.pode_consultar(smallint),
  public.pode_registrar(smallint), public.e_admin(), public.tipos_auditoria()
  to authenticated;

-- Tabelas novas futuras nao herdam acesso automatico
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke execute on functions from anon, public;

-- ---------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------
alter table public.unidades   enable row level security;
alter table public.setores    enable row level security;
alter table public.perguntas  enable row level security;
alter table public.auditorias enable row level security;
alter table public.respostas  enable row level security;
-- Sem FORCE: o dono das tabelas (postgres) e as funcoes SECURITY DEFINER
-- gravam normalmente; anon e authenticated sempre passam pelas politicas.


-- UNIDADES: quem tem papel ve as unidades que pode consultar; admin cadastra
create policy unidades_ler on public.unidades for select to authenticated
  using (public.pode_consultar(id));
create policy unidades_admin_inserir on public.unidades for insert to authenticated
  with check (public.e_admin());
create policy unidades_admin_alterar on public.unidades for update to authenticated
  using (public.e_admin()) with check (public.e_admin());

-- SETORES
create policy setores_ler on public.setores for select to authenticated
  using (public.pode_consultar(unidade_id));
create policy setores_admin_inserir on public.setores for insert to authenticated
  with check (public.e_admin());
create policy setores_admin_alterar on public.setores for update to authenticated
  using (public.e_admin()) with check (public.e_admin());

-- PERGUNTAS: qualquer usuario com papel le; admin cadastra
create policy perguntas_ler on public.perguntas for select to authenticated
  using (public.meu_papel() <> '');
create policy perguntas_admin_inserir on public.perguntas for insert to authenticated
  with check (public.e_admin());
create policy perguntas_admin_alterar on public.perguntas for update to authenticated
  using (public.e_admin()) with check (public.e_admin());

-- AUDITORIAS: leitura do detalhe so para quem ve a unidade.
-- Sem politica de insert/update/delete: grava-se apenas pelas funcoes.
-- (O usuario "consulta" usa as views de resumo, sem dados sensiveis.)
create policy auditorias_ler on public.auditorias for select to authenticated
  using (public.pode_ver_unidade(unidade_id));

-- RESPOSTAS
create policy respostas_ler on public.respostas for select to authenticated
  using (exists (select 1 from public.auditorias a
                 where a.id = auditoria_id and public.pode_ver_unidade(a.unidade_id)));
