-- Apoio dos testes: cadastra usuarios como a Edge Function gerenciar-usuario faria,
-- convertendo os perfis antigos (admin, admin_local, gestor, leitor, consulta, auditor)
-- para o modelo v1.4 exatamente como a migration 12 converte (mesmas funcoes).
-- O primeiro "admin" vira o Administrador Mestre.
create or replace function pg_temp.cadastrar(p_id uuid, p_nome text, p_login text, p_email text, p_perfil text)
returns void language plpgsql as $$
declare
  v_mestre boolean := p_perfil = 'admin' and not exists (select 1 from public.usuarios where administrador_mestre);
  v_perm text[] := case p_perfil
      when 'admin' then array['gestao:visualizar','relatorios:visualizar','premiacoes:administrar','auditorias:excluir','cronograma:editar',
                              'competencias:administrar','padrinho:editar','setores:editar','auditores:editar','checklists:editar','unidades:editar']
      when 'admin_local' then array['gestao:visualizar','relatorios:visualizar','premiacoes:administrar','auditorias:excluir','cronograma:editar',
                              'competencias:editar','padrinho:editar','setores:editar','auditores:editar']
      when 'gestor' then array['gestao:visualizar','relatorios:visualizar','premiacoes:visualizar','auditorias:cadastrar']
      when 'leitor' then array['gestao:visualizar','relatorios:visualizar','premiacoes:visualizar','auditorias:consultar']
      when 'consulta' then array['gestao:visualizar']
      when 'auditor' then array['gestao:visualizar','relatorios:visualizar','auditorias:cadastrar']
      else array[]::text[] end;
begin
  if not exists (select 1 from auth.users where id = p_id) then
    insert into auth.users (id, email) values (p_id, coalesce(p_email, p_login || '@login.5s'));
  end if;
  if v_mestre then perform set_config('app.transferir_mestre', 'sim', true); end if;
  insert into public.usuarios (id, nome, login, email, perfil, administrador_mestre)
  values (p_id, p_nome, p_login, p_email,
          case when v_mestre then 'admin' when p_perfil = 'auditor' then 'auditor' else 'analista' end, v_mestre);
  if v_mestre then perform set_config('app.transferir_mestre', '', true); end if;
  if not v_mestre then
    insert into public.usuarios_permissoes (usuario_id, permissao, nivel)
    select p_id, split_part(x, ':', 1), split_part(x, ':', 2) from unnest(v_perm) x;
    if p_perfil in ('admin', 'consulta') then
      insert into public.usuarios_unidades (usuario_id, unidade_id) select p_id, u.id from public.unidades u on conflict do nothing;
    end if;
  end if;
end $$;
