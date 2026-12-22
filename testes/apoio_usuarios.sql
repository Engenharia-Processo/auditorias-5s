-- Apoio dos testes: cadastra usuarios como a Edge Function gerenciar-usuario faria,
-- convertendo os perfis antigos (admin, admin_local, gestor, leitor, consulta, auditor)
-- para o modelo v1.4 exatamente como a migration 12 converte (mesmas funcoes).
-- O primeiro "admin" vira o administrador principal.
create or replace function pg_temp.cadastrar(p_id uuid, p_nome text, p_login text, p_email text, p_perfil text)
returns void language plpgsql as $$
declare
  v_principal boolean := p_perfil = 'admin' and not exists (select 1 from public.usuarios where administrador_principal);
  v_perm text[] := case p_perfil
      when 'admin' then array['gestao.consultar','relatorios.consultar','premiacoes.consultar','auditorias.detalhes','auditorias.realizar','auditorias.cancelar',
                              'cronograma.gerenciar','competencias.gerenciar','competencias.reabrir','premiacoes.gerenciar','padrinho.gerenciar',
                              'cadastros.setores','cadastros.auditores','cadastros.checklists','cadastros.unidades']
      when 'admin_local' then array['gestao.consultar','relatorios.consultar','premiacoes.consultar','auditorias.detalhes','auditorias.realizar','auditorias.cancelar',
                              'cronograma.gerenciar','competencias.gerenciar','premiacoes.gerenciar','padrinho.gerenciar',
                              'cadastros.setores','cadastros.auditores']
      when 'gestor' then array['gestao.consultar','relatorios.consultar','premiacoes.consultar','auditorias.detalhes','auditorias.realizar']
      when 'leitor' then array['gestao.consultar','relatorios.consultar','premiacoes.consultar','auditorias.detalhes']
      when 'consulta' then array['gestao.consultar']
      when 'auditor' then array['gestao.consultar','relatorios.consultar','auditorias.detalhes','auditorias.realizar']
      else array[]::text[] end;
begin
  if not exists (select 1 from auth.users where id = p_id) then
    insert into auth.users (id, email) values (p_id, coalesce(p_email, p_login || '@login.5s'));
  end if;
  if v_principal then perform set_config('app.transferir_principal', 'sim', true); end if;
  insert into public.usuarios (id, nome, login, email, perfil, administrador_principal)
  values (p_id, p_nome, p_login, p_email,
          case when v_principal then 'admin' when p_perfil = 'auditor' then 'auditor' else 'analista' end, v_principal);
  if v_principal then perform set_config('app.transferir_principal', '', true); end if;
  if not v_principal then
    insert into public.usuarios_permissoes (usuario_id, permissao) select p_id, x from unnest(v_perm) x;
    if p_perfil in ('admin', 'consulta') then
      insert into public.usuarios_unidades (usuario_id, unidade_id) select p_id, u.id from public.unidades u on conflict do nothing;
    end if;
  end if;
end $$;
