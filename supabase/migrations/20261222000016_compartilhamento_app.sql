-- =====================================================================
-- 16. COMPARTILHAMENTO DO APLICATIVO (v1.8.0)
--  Link oficial do aplicativo, cadastrado e mantido SO pelo Administrador
--  Mestre (Admin > Compartilhamento). Guardar ou compartilhar o link nao
--  libera nada: quem abre o link continua sujeito ao login e as permissoes.
--  So acrescenta: nenhuma tabela, regra ou permissao existente muda.
-- =====================================================================

create table public.configuracao_compartilhamento (
  id             smallint primary key default 1 check (id = 1),
  url_app        text not null check (char_length(url_app) between 10 and 500),
  atualizado_em  timestamptz not null default now(),
  atualizado_por uuid references public.usuarios (id)
);
comment on table public.configuracao_compartilhamento is
  'Link oficial do aplicativo (uma linha). So o Administrador Mestre le e altera, pela funcao salvar_link_aplicativo.';
alter table public.configuracao_compartilhamento enable row level security;
revoke all on public.configuracao_compartilhamento from anon, authenticated;
create trigger registrar_configuracao_compartilhamento after insert or update or delete on public.configuracao_compartilhamento
  for each row execute function public.tg_registrar_alteracao();

-- Consulta do link atual (Mestre)
create or replace function public.link_aplicativo()
returns table (url_app text, atualizado_em timestamptz, atualizado_por text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.e_mestre() then
    raise exception 'Somente o Administrador Mestre gerencia o link do aplicativo.' using errcode = '42501';
  end if;
  return query select c.url_app, c.atualizado_em, u.nome from public.configuracao_compartilhamento c
    left join public.usuarios u on u.id = c.atualizado_por where c.id = 1;
end $$;

-- Salvar ou atualizar o link (Mestre). Aceita so endereco web completo (https:// ou http://).
create or replace function public.salvar_link_aplicativo(p_url text)
returns table (url_app text, atualizado_em timestamptz)
language plpgsql security definer set search_path = ''
as $$
declare v_url text := btrim(coalesce(p_url, '')); v_antes text;
begin
  if not public.e_mestre() then
    raise exception 'Somente o Administrador Mestre altera o link do aplicativo.' using errcode = '42501';
  end if;
  if v_url = '' then raise exception 'Informe o endereço do aplicativo.' using errcode = '22023'; end if;
  if char_length(v_url) > 500
     or v_url !~* '^https?://[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*(:[0-9]{1,5})?(/[^[:space:]<>"]*)?$' then
    raise exception 'Endereço inválido. Use o endereço completo, começando com https://' using errcode = '22023';
  end if;
  select c.url_app into v_antes from public.configuracao_compartilhamento c where c.id = 1;
  insert into public.configuracao_compartilhamento as c (id, url_app, atualizado_em, atualizado_por)
  values (1, v_url, now(), public.usuario_atual())
  on conflict (id) do update set url_app = excluded.url_app, atualizado_em = now(), atualizado_por = excluded.atualizado_por;
  perform public.registrar_acao('salvou o link do aplicativo', 'configuracao_compartilhamento', '1',
    jsonb_build_object('antes', v_antes, 'depois', v_url));
  return query select c.url_app, c.atualizado_em from public.configuracao_compartilhamento c where c.id = 1;
end $$;

revoke all on function public.link_aplicativo(), public.salvar_link_aplicativo(text) from public, anon;
grant execute on function public.link_aplicativo(), public.salvar_link_aplicativo(text) to authenticated;

insert into public.versoes_sistema (versao, lancada_em, descricao, migration) values
  ('1.8.0', date '2026-12-22', 'Compartilhamento do aplicativo: o Administrador Mestre cadastra o link oficial, copia e compartilha pelo '
   || 'dispositivo (Admin > Compartilhamento). O link não libera acesso: login e permissões continuam valendo.', '20261222000016')
on conflict (versao) do nothing;
