-- =====================================================================
-- 12. USUARIOS, AUTENTICACAO E CONTROLE INDIVIDUAL DE ACESSOS (v1.4.0)
--
--  * Administrador principal: um unico usuario, marcado e protegido.
--    Tem acesso total e e o unico que concede permissoes administrativas.
--  * Tipos de usuario: admin (so o administrador principal), analista, auditor.
--  * Permissoes individuais por usuario (catalogo permissoes + usuarios_permissoes).
--    Nenhuma permissao vem do tipo: o administrador marca uma a uma.
--  * Toda regra vale no banco (RLS + funcoes): a tela so organiza.
--  * Usuario inativo ou bloqueado nao entra (login bloqueado no Auth) e nao le nada.
--  * Enquanto a senha temporaria nao for trocada, o usuario nao acessa nenhum dado.
--  * Alteracoes administrativas ficam em registro_acoes (quem, o que, quando).
--
-- Nao altera nem remove dados de auditorias, cadastros ou historicos.
-- Converte os perfis antigos mantendo as mesmas funcoes (exceto gerenciar
-- usuarios, que passa a ser exclusivo do administrador principal).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. CATALOGO DE PERMISSOES
-- ---------------------------------------------------------------------
create table public.permissoes (
  codigo          text primary key check (codigo ~ '^[a-z]+\.[a-z_]+$'),
  grupo           text not null,
  nome            text not null,
  descricao       text not null,
  administrativa  boolean not null default false,
  exclusiva       boolean not null default false,   -- so o administrador principal; nao pode ser concedida
  ordem           smallint not null
);
comment on table public.permissoes is
  'Catalogo de permissoes do app. administrativa = so o administrador principal concede. exclusiva = nao pode ser concedida.';

insert into public.permissoes (codigo, grupo, nome, descricao, administrativa, exclusiva, ordem) values
  ('gestao.consultar',       'Consultas',   'Gestão',                       'Painel de gestão: indicadores, notas, conformidade e auditores das unidades liberadas.', false, false, 10),
  ('relatorios.consultar',   'Consultas',   'Relatórios',                   'Relatórios mensal, trimestral, semestral e anual, com fotos.', false, false, 11),
  ('premiacoes.consultar',   'Consultas',   'Premiações (consultar)',       'Painel, linha do tempo, troféu e histórico das premiações.', false, false, 12),
  ('auditorias.detalhes',    'Consultas',   'Detalhes e fotos das auditorias', 'Abrir cada auditoria: respostas, observações e fotos (Gestão, Relatórios e Auditar).', false, false, 13),
  ('auditorias.realizar',    'Auditorias',  'Realizar auditorias',          'Fazer Auditoria do Mês programada e Auto Auditoria.', false, false, 20),
  ('auditorias.cancelar',    'Auditorias',  'Cancelar auditorias',          'Cancelar uma auditoria registrada (com motivo).', false, false, 21),
  ('cronograma.gerenciar',   'Operação',    'Cronograma',                   'Programar, reagendar e cancelar auditorias do cronograma.', false, false, 30),
  ('competencias.gerenciar', 'Operação',    'Fechamento do mês',            'Fechar o mês e publicar os resultados.', false, false, 31),
  ('competencias.reabrir',   'Operação',    'Reabrir mês fechado',          'Reabrir um mês já fechado (com motivo).', false, false, 32),
  ('premiacoes.gerenciar',   'Operação',    'Premiações (administrar)',     'Participantes, apuração, sorteio do troféu, aprovação e pagamento.', false, false, 33),
  ('padrinho.gerenciar',     'Operação',    'Áreas Padrinho',               'Cadastrar, editar e desativar Áreas Padrinho.', false, false, 34),
  ('cadastros.setores',      'Cadastros',   'Setores e áreas comuns',       'Setores, áreas comuns e parâmetros de penalização.', false, false, 40),
  ('cadastros.auditores',    'Cadastros',   'Auditores',                    'Cadastro de auditores e das unidades em que auditam.', false, false, 41),
  ('cadastros.checklists',   'Cadastros',   'Checklists e perguntas',       'Perguntas dos checklists.', false, false, 42),
  ('cadastros.unidades',     'Cadastros',   'Unidades',                     'Cadastro de unidades.', false, false, 43),
  ('usuarios.criar',         'Administração', 'Criar usuários',             'Cadastrar novos usuários (login e senha inicial ou convite por e-mail).', true, false, 50),
  ('usuarios.editar',        'Administração', 'Editar e bloquear usuários', 'Alterar nome e vínculo de auditor, ativar, desativar e bloquear usuários.', true, false, 51),
  ('usuarios.senhas',        'Administração', 'Redefinir senhas',           'Gerar uma nova senha temporária para outro usuário.', true, false, 52),
  ('usuarios.permissoes',    'Administração', 'Alterar permissões',         'Alterar o tipo e as permissões não administrativas de outros usuários (só as que ele mesmo tem).', true, false, 53),
  ('usuarios.unidades',      'Administração', 'Liberar e bloquear unidades', 'Liberar ou retirar unidades de outros usuários (só as unidades que ele mesmo tem).', true, false, 54),
  ('seguranca.configurar',   'Administração', 'Segurança e backups',        'Backups, registro de ações e configurações de segurança.', true, false, 55),
  ('permissoes.conceder',    'Administração', 'Conceder permissões administrativas', 'Exclusiva do administrador principal. Não pode ser concedida a outro usuário.', true, true, 56);

-- ---------------------------------------------------------------------
-- 2. USUARIOS: administrador principal, bloqueio e tipos
-- ---------------------------------------------------------------------
alter table public.usuarios add column administrador_principal boolean not null default false;
alter table public.usuarios add column bloqueado boolean not null default false;
alter table public.usuarios add column bloqueado_em timestamptz;
create unique index usuarios_um_principal_uk on public.usuarios ((true)) where administrador_principal;
comment on column public.usuarios.administrador_principal is
  'Administrador principal: unico, com acesso total. So muda por manutencao direta no banco (app.transferir_principal).';
comment on column public.usuarios.bloqueado is 'Bloqueio temporario: sem login e sem acesso, mantendo permissoes e unidades.';

create table public.usuarios_permissoes (
  usuario_id    uuid not null references public.usuarios (id) on delete cascade,
  permissao     text not null references public.permissoes (codigo),
  concedida_em  timestamptz not null default now(),
  concedida_por uuid references public.usuarios (id),
  primary key (usuario_id, permissao)
);
comment on table public.usuarios_permissoes is 'Permissoes individuais de cada usuario (o administrador principal tem todas).';

-- Funcoes antigas de gerenciamento (assinatura muda)
drop function if exists public.admin_salvar_usuario(uuid, text, text, boolean, smallint[], integer);
drop function if exists public.admin_listar_usuarios();
drop function if exists public.meu_perfil();

-- Conversao dos perfis antigos (mesmas funcoes; gerenciar usuarios fica so com o principal)
do $$
declare v_principal uuid; v_todas smallint[];
begin
  select u.id into v_principal from public.usuarios u where u.perfil = 'admin' and u.ativo order by u.criado_em, u.id limit 1;
  if v_principal is null then
    select u.id into v_principal from public.usuarios u where u.perfil = 'admin' order by u.criado_em, u.id limit 1;
  end if;
  if v_principal is not null then
    update public.usuarios set administrador_principal = true where id = v_principal;
  end if;
  select coalesce(array_agg(id order by id), '{}') into v_todas from public.unidades;

  -- outros administradores gerais e consulta: passam a ter as unidades de forma explicita
  insert into public.usuarios_unidades (usuario_id, unidade_id)
  select u.id, x from public.usuarios u cross join unnest(v_todas) x
  where u.perfil in ('admin', 'consulta') and u.id is distinct from v_principal
  on conflict do nothing;

  insert into public.usuarios_permissoes (usuario_id, permissao)
  select u.id, p.codigo
  from public.usuarios u
  join public.permissoes p on p.codigo = any (case u.perfil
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
      else array[]::text[] end)
  where u.id is distinct from v_principal
  on conflict do nothing;

  alter table public.usuarios drop constraint if exists usuarios_perfil_check;
  update public.usuarios set perfil = 'analista'
   where perfil in ('admin', 'admin_local', 'gestor', 'leitor', 'consulta') and id is distinct from v_principal;
end $$;

alter table public.usuarios add constraint usuarios_perfil_check check (perfil in ('admin', 'analista', 'auditor'));
alter table public.usuarios add constraint usuarios_admin_principal_ck check ((perfil = 'admin') = administrador_principal);

-- ---------------------------------------------------------------------
-- 3. COMPATIBILIDADE DO PROVEDOR: login bloqueado e senha trocada
-- ---------------------------------------------------------------------
create or replace function public.definir_login_liberado(p_usuario uuid, p_liberado boolean)
returns void language sql security definer set search_path = ''
as $$ update auth.users set banned_until = case when p_liberado then null else 'infinity'::timestamptz end where id = p_usuario $$;
comment on function public.definir_login_liberado(uuid, boolean) is
  'COMPATIBILIDADE DO PROVEDOR: bloqueia ou libera o login. Supabase: auth.users.banned_until. Em outro provedor: desativar a conta no servico de autenticacao.';

create or replace function public.marca_senha_atual(p_usuario uuid)
returns text language sql stable security definer set search_path = ''
as $$ select md5(coalesce(au.encrypted_password, '')) from auth.users au where au.id = p_usuario $$;
comment on function public.marca_senha_atual(uuid) is
  'COMPATIBILIDADE DO PROVEDOR: impressao (md5 do hash) da senha atual, para saber se a senha temporaria foi trocada. Nunca devolve a senha.';

revoke all on function public.definir_login_liberado(uuid, boolean), public.marca_senha_atual(uuid) from public, anon, authenticated;

-- Senha temporaria pendente: guarda so a impressao do hash da senha temporaria
create table public.trocas_senha_pendentes (
  usuario_id  uuid primary key references public.usuarios (id) on delete cascade,
  marca       text,
  criado_em   timestamptz not null default now()
);
comment on table public.trocas_senha_pendentes is
  'Senha temporaria aguardando troca. Guarda so a impressao do hash (nunca a senha). Sem acesso pelo app.';

create or replace function public.tg_usuarios_troca_senha()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  -- a cada senha temporaria (cadastro ou redefinicao) guarda a impressao dela
  if new.trocar_senha then
    insert into public.trocas_senha_pendentes (usuario_id, marca) values (new.id, public.marca_senha_atual(new.id))
    on conflict (usuario_id) do update set marca = excluded.marca, criado_em = now();
  elsif not new.trocar_senha then
    delete from public.trocas_senha_pendentes where usuario_id = new.id;
  end if;
  return new;
end $$;
create trigger usuarios_troca_senha after insert or update of trocar_senha on public.usuarios
  for each row execute function public.tg_usuarios_troca_senha();

-- Senhas redefinidas antes desta versao
insert into public.trocas_senha_pendentes (usuario_id, marca)
select u.id, public.marca_senha_atual(u.id) from public.usuarios u where u.trocar_senha
on conflict do nothing;

-- So libera quando a senha realmente mudou desde a senha temporaria
create or replace function public.confirmar_troca_senha()
returns void language plpgsql security definer set search_path = ''
as $$
declare v_marca text;
begin
  select t.marca into v_marca from public.trocas_senha_pendentes t where t.usuario_id = public.usuario_atual();
  if found and v_marca is not distinct from public.marca_senha_atual(public.usuario_atual()) then
    raise exception 'Troque a senha temporária antes de continuar.' using errcode = '42501';
  end if;
  update public.usuarios set trocar_senha = false where id = public.usuario_atual();
end $$;

-- ---------------------------------------------------------------------
-- 4. PROTECAO DO ADMINISTRADOR PRINCIPAL (vale para qualquer caminho)
-- ---------------------------------------------------------------------
create or replace function public.tg_usuarios_protege_principal()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare v_manut boolean := current_setting('app.transferir_principal', true) is not distinct from 'sim';
begin
  if v_manut then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_op = 'DELETE' then
    if old.administrador_principal then
      raise exception 'O administrador principal não pode ser removido.' using errcode = '42501';
    end if;
    return old;
  end if;
  if tg_op = 'INSERT' then
    if new.administrador_principal or new.perfil = 'admin' then
      raise exception 'Já existe um administrador principal.' using errcode = '42501';
    end if;
    return new;
  end if;
  if new.administrador_principal is distinct from old.administrador_principal or new.perfil is distinct from old.perfil and (old.administrador_principal or new.perfil = 'admin') then
    raise exception 'O administrador principal não pode ser alterado.' using errcode = '42501';
  end if;
  if old.administrador_principal and (not new.ativo or new.bloqueado) then
    raise exception 'O administrador principal não pode ser desativado nem bloqueado.' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger usuarios_protege_principal before insert or update or delete on public.usuarios
  for each row execute function public.tg_usuarios_protege_principal();

-- Permissoes so por funcao do sistema (nunca direto pela API)
create or replace function public.tg_usuarios_permissoes_valida()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op <> 'DELETE' then
    if exists (select 1 from public.permissoes p where p.codigo = new.permissao and p.exclusiva) then
      raise exception 'Esta permissão é exclusiva do administrador principal.' using errcode = '42501';
    end if;
    if exists (select 1 from public.usuarios u where u.id = new.usuario_id and u.administrador_principal) then
      raise exception 'O administrador principal já tem todas as permissões.' using errcode = '22023';
    end if;
    return new;
  end if;
  return old;
end $$;
create trigger usuarios_permissoes_valida before insert or update on public.usuarios_permissoes
  for each row execute function public.tg_usuarios_permissoes_valida();
create trigger registrar_usu_permissoes after insert or update or delete on public.usuarios_permissoes
  for each row execute function public.tg_registrar_alteracao();

-- ---------------------------------------------------------------------
-- 5. FUNCOES DE ACESSO (base de todas as politicas)
-- ---------------------------------------------------------------------
-- Tipo do usuario logado; vazio = sem acesso (inativo, bloqueado, nao cadastrado
-- ou com senha temporaria ainda nao trocada)
create or replace function public.meu_papel()
returns text language sql stable security definer set search_path = ''
as $$
  select coalesce((select u.perfil from public.usuarios u
                   where u.id = public.usuario_atual() and u.ativo and not u.bloqueado and not u.trocar_senha), '')
$$;

create or replace function public.e_principal()
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.usuarios u where u.id = public.usuario_atual()
                 and u.administrador_principal and u.ativo and not u.bloqueado and not u.trocar_senha)
$$;

create or replace function public.minhas_unidades()
returns smallint[] language sql stable security definer set search_path = ''
as $$
  select case when public.e_principal() then coalesce(array(select x.id from public.unidades x order by x.id), '{}'::smallint[])
              when public.meu_papel() = '' then '{}'::smallint[]
              else coalesce(array(select uu.unidade_id from public.usuarios_unidades uu
                                  where uu.usuario_id = public.usuario_atual() order by 1), '{}'::smallint[]) end
$$;

create or replace function public.minhas_permissoes()
returns text[] language sql stable security definer set search_path = ''
as $$
  select case when public.e_principal() then coalesce(array(select p.codigo from public.permissoes p order by p.ordem), '{}'::text[])
              when public.meu_papel() = '' then '{}'::text[]
              else coalesce(array(select up.permissao from public.usuarios_permissoes up
                                  join public.permissoes p on p.codigo = up.permissao
                                  where up.usuario_id = public.usuario_atual() order by p.ordem), '{}'::text[]) end
$$;

create or replace function public.tem_permissao(p_codigo text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select public.e_principal()
      or (public.meu_papel() <> '' and exists (select 1 from public.usuarios_permissoes up
                                                where up.usuario_id = public.usuario_atual() and up.permissao = p_codigo))
$$;

create or replace function public.tem_permissao_unidade(p_codigo text, p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.tem_permissao(p_codigo) and p_unidade = any (public.minhas_unidades()) $$;

create or replace function public.tem_alguma_permissao()
returns boolean language sql stable security definer set search_path = ''
as $$
  select public.meu_papel() <> '' and (public.e_principal()
      or exists (select 1 from public.usuarios_permissoes up where up.usuario_id = public.usuario_atual()))
$$;

-- Ve dados da unidade: unidade liberada e ao menos uma permissao
create or replace function public.pode_ver_unidade(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$
  select public.e_principal()
      or (p_unidade = any (public.minhas_unidades()) and public.tem_alguma_permissao())
$$;

create or replace function public.pode_consultar(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.pode_ver_unidade(p_unidade) $$;

create or replace function public.pode_ver_premiacoes(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.tem_permissao_unidade('premiacoes.consultar', p_unidade) or public.tem_permissao_unidade('premiacoes.gerenciar', p_unidade) $$;

create or replace function public.pode_registrar(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.tem_permissao_unidade('auditorias.realizar', p_unidade) $$;

-- Nomes antigos: agora so o administrador principal (padrao seguro)
create or replace function public.e_admin()
returns boolean language sql stable set search_path = ''
as $$ select public.e_principal() $$;
create or replace function public.e_admin_unidade(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.e_principal() $$;
create or replace function public.e_algum_admin()
returns boolean language sql stable set search_path = ''
as $$ select public.e_principal() $$;

-- Gerencia usuarios? (qualquer permissao administrativa de usuarios)
create or replace function public.gerencia_usuarios()
returns boolean language sql stable set search_path = ''
as $$
  select public.e_principal() or public.tem_permissao('usuarios.criar') or public.tem_permissao('usuarios.editar')
      or public.tem_permissao('usuarios.senhas') or public.tem_permissao('usuarios.permissoes') or public.tem_permissao('usuarios.unidades')
$$;

-- Auditor: so o proprio (por ID). Analista e principal: sem restricao adicional.
create or replace function public.auditor_pode_ver(p_auditor integer)
returns boolean language sql stable set search_path = ''
as $$ select public.meu_papel() in ('admin', 'analista') or (public.meu_papel() = 'auditor' and p_auditor is not distinct from public.meu_auditor()) $$;

create or replace function public.foto_liberada_para_auditor(p_caminho text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select public.meu_papel() in ('admin', 'analista')
      or (public.meu_papel() = 'auditor' and case when split_part(p_caminho, '/', 2) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
           not exists (select 1 from public.auditorias a where a.id = split_part(p_caminho, '/', 2)::uuid
                         and a.auditor_id is distinct from public.meu_auditor())
         else false end)
$$;

-- Perfil do usuario logado (tela de login e menus)
create or replace function public.meu_perfil()
returns table (id uuid, nome text, login text, email text, perfil text, ativo boolean, bloqueado boolean, trocar_senha boolean,
               principal boolean, unidades smallint[], permissoes text[], auditor_id integer, auditor text)
language sql stable security definer set search_path = ''
as $$
  select u.id, u.nome, u.login, u.email, u.perfil, u.ativo, u.bloqueado, u.trocar_senha, u.administrador_principal,
         case when u.administrador_principal then coalesce(array(select x.id from public.unidades x order by x.id), '{}'::smallint[])
              else coalesce(array(select uu.unidade_id from public.usuarios_unidades uu where uu.usuario_id = u.id order by 1), '{}'::smallint[]) end,
         case when u.administrador_principal then coalesce(array(select p.codigo from public.permissoes p order by p.ordem), '{}'::text[])
              else coalesce(array(select up.permissao from public.usuarios_permissoes up join public.permissoes p on p.codigo = up.permissao
                                  where up.usuario_id = u.id order by p.ordem), '{}'::text[]) end,
         a.id, a.nome
  from public.usuarios u
  left join public.auditores a on a.usuario_id = u.id and a.ativo
  where u.id = public.usuario_atual()
$$;

-- ---------------------------------------------------------------------
-- 6. FUNCOES DO SISTEMA: checagem pela permissao de cada funcionalidade
--    (troca e_admin_unidade/e_admin pela permissao certa, sem mudar a regra)
-- ---------------------------------------------------------------------
do $$
declare
  mapa constant jsonb := '{
    "cancelar_auditoria":        {"e_admin_unidade": "auditorias.cancelar"},
    "fechar_competencia":        {"e_admin_unidade": "competencias.gerenciar"},
    "publicar_resultados":       {"e_admin_unidade": "competencias.gerenciar"},
    "reabrir_competencia":       {"e_admin": "competencias.reabrir"},
    "apurar_premiacoes":         {"e_admin_unidade": "premiacoes.gerenciar"},
    "registrar_sorteio_trofeu":  {"e_admin_unidade": "premiacoes.gerenciar"},
    "atualizar_premiacao":       {"e_admin_unidade": "premiacoes.gerenciar"},
    "salvar_configuracao_backup":{"e_admin": "seguranca.configurar"},
    "solicitar_backup":          {"e_admin": "seguranca.configurar"}
  }';
  f record; def text; novo text; m jsonb; arg text; v_unid text;
begin
  for f in
    select p.oid, p.proname from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
      and (p.prosrc like '%public.e_admin_unidade(%' or p.prosrc like '%public.e_admin()%' or p.prosrc like '%public.e_algum_admin()%')
      and p.proname not in ('e_admin', 'e_admin_unidade', 'e_algum_admin')
  loop
    m := mapa -> f.proname;
    if m is null then
      raise exception 'Funcao % usa checagem de administrador sem permissao mapeada.', f.proname;
    end if;
    def := pg_get_functiondef(f.oid);
    novo := def;
    if m ? 'e_admin_unidade' then
      novo := regexp_replace(novo, 'public\.e_admin_unidade\(', format('public.tem_permissao_unidade(%L, ', m ->> 'e_admin_unidade'), 'g');
    end if;
    if m ? 'e_admin' then
      if f.proname = 'reabrir_competencia' then
        novo := replace(novo, 'public.e_admin()', format('public.tem_permissao_unidade(%L, p_unidade)', m ->> 'e_admin'));
      else
        novo := replace(novo, 'public.e_admin()', format('public.tem_permissao(%L)', m ->> 'e_admin'));
      end if;
    end if;
    -- atualizar_premiacao: "reabrir" continua so com o administrador principal (e_admin)
    if novo <> def then execute novo; end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 7. POLITICAS: permissao de cada funcionalidade
-- ---------------------------------------------------------------------
do $$
declare
  mapa constant jsonb := '{
    "setores": "cadastros.setores", "areas_comuns": "cadastros.setores", "parametros_penalizacao": "cadastros.setores",
    "auditores_unidades": "cadastros.auditores", "cronograma": "cronograma.gerenciar",
    "configuracao_premiacoes": "premiacoes.gerenciar", "areas_padrinho": "padrinho.gerenciar"
  }';
  mapa_geral constant jsonb := '{
    "unidades": "cadastros.unidades", "perguntas": "cadastros.checklists",
    "configuracao_backup": "seguranca.configurar", "historico_backups": "seguranca.configurar",
    "registro_acoes": "seguranca.configurar", "auditores": "cadastros.auditores"
  }';
  p record; q text; w text; cod text;
begin
  for p in
    select schemaname, tablename, policyname, qual, with_check from pg_policies
    where schemaname in ('public', 'storage')
      and (coalesce(qual, '') ~ 'e_admin_unidade|e_admin\(\)|e_algum_admin' or coalesce(with_check, '') ~ 'e_admin_unidade|e_admin\(\)|e_algum_admin')
      and tablename not in ('usuarios', 'usuarios_unidades')
  loop
    q := p.qual; w := p.with_check;
    cod := mapa ->> p.tablename;
    if cod is not null then
      q := regexp_replace(q, '(public\.)?e_admin_unidade\(', format('public.tem_permissao_unidade(%L::text, ', cod), 'g');
      w := regexp_replace(w, '(public\.)?e_admin_unidade\(', format('public.tem_permissao_unidade(%L::text, ', cod), 'g');
    end if;
    cod := mapa_geral ->> p.tablename;
    if cod is not null then
      q := regexp_replace(q, '(public\.)?(e_admin|e_algum_admin)\(\)', format('public.tem_permissao(%L::text)', cod), 'g');
      w := regexp_replace(w, '(public\.)?(e_admin|e_algum_admin)\(\)', format('public.tem_permissao(%L::text)', cod), 'g');
    end if;
    if p.tablename = 'objects' then continue; end if;   -- apagar foto: so o administrador principal
    if coalesce(q, '') ~ 'e_admin_unidade|e_algum_admin' or coalesce(w, '') ~ 'e_admin_unidade|e_algum_admin' then
      raise exception 'Politica %.% sem permissao mapeada.', p.tablename, p.policyname;
    end if;
    execute format('alter policy %I on %I.%I', p.policyname, p.schemaname, p.tablename)
         || coalesce(' using (' || q || ')', '') || coalesce(' with check (' || w || ')', '');
  end loop;
end $$;

-- Auditores: quem tem a permissao altera os auditores das suas unidades (ou sem unidade)
alter policy auditores_admin_alterar on public.auditores
  using (public.tem_permissao('cadastros.auditores') and (public.e_principal()
         or not exists (select 1 from public.auditores_unidades au where au.auditor_id = auditores.id)
         or exists (select 1 from public.auditores_unidades au where au.auditor_id = auditores.id and au.unidade_id = any (public.minhas_unidades()))))
  with check (public.tem_permissao('cadastros.auditores'));

-- Respostas, observacoes e fotos: exigem "Detalhes e fotos das auditorias"
-- (o antigo perfil Consulta via so os indicadores, sem fotos)
alter policy respostas_ler on public.respostas
  using (exists (select 1 from public.auditorias a where a.id = respostas.auditoria_id
                 and public.tem_permissao_unidade('auditorias.detalhes', a.unidade_id) and public.auditor_pode_ver(a.auditor_id)));
alter policy imagens_ler on public.imagens
  using (exists (select 1 from public.auditorias a where a.id = imagens.auditoria_id
                 and public.tem_permissao_unidade('auditorias.detalhes', a.unidade_id) and public.auditor_pode_ver(a.auditor_id)));
alter policy fotos_ver on storage.objects
  using (bucket_id = public.bucket_fotos() and public.unidade_do_caminho(name) is not null
         and public.tem_permissao_unidade('auditorias.detalhes', public.unidade_do_caminho(name)) and public.foto_liberada_para_auditor(name));

-- Premiacoes: leitura exige permissao de premiacoes
alter policy config_premiacoes_ler on public.configuracao_premiacoes using (public.pode_ver_premiacoes(unidade_id));
alter policy historico_premiacoes_ler on public.historico_premiacoes using (public.pode_ver_premiacoes(unidade_id));
alter policy sorteios_ler on public.sorteios_premiacao using (public.pode_ver_premiacoes(unidade_id));
do $$
declare v text;
begin
  foreach v in array array['vw_premiacoes', 'vw_configuracao_premiacoes', 'vw_sorteios_premiacao'] loop
    execute format('create or replace view public.%I with (security_invoker = false, security_barrier = true) as %s', v,
      replace(pg_get_viewdef(format('public.%I', v)::regclass, true), 'pode_consultar(', 'pode_ver_premiacoes('));
  end loop;
end $$;

-- Usuarios: cada um ve o proprio; quem gerencia usuarios ve os das suas unidades
alter policy usuarios_ler on public.usuarios
  using (id = public.usuario_atual() or public.e_principal()
         or (public.gerencia_usuarios() and not administrador_principal and (
               not exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = usuarios.id)
               or exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = usuarios.id and uu.unidade_id = any (public.minhas_unidades())))));
alter policy usuarios_unidades_ler on public.usuarios_unidades
  using (usuario_id = public.usuario_atual() or public.e_principal()
         or (public.gerencia_usuarios() and unidade_id = any (public.minhas_unidades())));

alter table public.permissoes enable row level security;
alter table public.usuarios_permissoes enable row level security;
alter table public.trocas_senha_pendentes enable row level security;
revoke all on public.permissoes, public.usuarios_permissoes, public.trocas_senha_pendentes from anon, authenticated;
grant select on public.permissoes, public.usuarios_permissoes to authenticated;
create policy permissoes_ler on public.permissoes for select to authenticated using (public.usuario_atual() is not null);
create policy usuarios_permissoes_ler on public.usuarios_permissoes for select to authenticated
  using (usuario_id = public.usuario_atual() or public.e_principal() or public.gerencia_usuarios());
-- usuarios, usuarios_unidades e usuarios_permissoes: nenhuma escrita direta pela API
revoke insert, update, delete on public.usuarios, public.usuarios_unidades, public.usuarios_permissoes from anon, authenticated;

-- ---------------------------------------------------------------------
-- 8. GERENCIAMENTO DE USUARIOS
-- ---------------------------------------------------------------------
create or replace function public.admin_listar_usuarios()
returns table (id uuid, nome text, login text, email text, perfil text, ativo boolean, bloqueado boolean, trocar_senha boolean,
               principal boolean, unidades smallint[], permissoes text[], auditor_id integer, auditor text,
               ultimo_acesso timestamptz, criado_em timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.gerencia_usuarios() then
    raise exception 'Acesso negado: gerenciar usuários depende de autorização do administrador principal.' using errcode = '42501';
  end if;
  return query
  select u.id, u.nome, u.login, u.email, u.perfil, u.ativo, u.bloqueado, u.trocar_senha, u.administrador_principal,
         case when u.administrador_principal then coalesce(array(select x.id from public.unidades x order by x.id), '{}'::smallint[])
              else coalesce(array(select uu.unidade_id from public.usuarios_unidades uu where uu.usuario_id = u.id order by 1), '{}'::smallint[]) end,
         case when u.administrador_principal then coalesce(array(select p.codigo from public.permissoes p order by p.ordem), '{}'::text[])
              else coalesce(array(select up.permissao from public.usuarios_permissoes up join public.permissoes p on p.codigo = up.permissao
                                  where up.usuario_id = u.id order by p.ordem), '{}'::text[]) end,
         a.id, a.nome, public.ultimo_acesso_usuario(u.id), u.criado_em
  from public.usuarios u
  left join public.auditores a on a.usuario_id = u.id
  where public.e_principal() or u.id = public.usuario_atual()
     or (not u.administrador_principal and (
           not exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = u.id)
           or exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = u.id and uu.unidade_id = any (public.minhas_unidades()))))
  order by u.administrador_principal desc, u.ativo desc, u.nome;
end $$;

-- Salva um usuario. Cada parte alterada exige a sua permissao administrativa.
create or replace function public.admin_salvar_usuario(p_id uuid, p_nome text, p_perfil text, p_ativo boolean, p_bloqueado boolean,
                                                      p_unidades smallint[], p_auditor_id integer, p_permissoes text[])
returns void language plpgsql security definer set search_path = ''
as $$
declare
  u        public.usuarios;
  v_eu     uuid := public.usuario_atual();
  v_princ  boolean := public.e_principal();
  v_unid   smallint[] := coalesce((select array_agg(distinct x order by x) from unnest(coalesce(p_unidades, '{}')) x), '{}');
  v_perm   text[] := coalesce((select array_agg(distinct x order by x) from unnest(coalesce(p_permissoes, '{}')) x), '{}');
  v_unid_a smallint[];
  v_perm_a text[];
  v_aud_a  integer;
  v_mud_u  smallint[];
  v_mud_p  text[];
begin
  if v_eu is null or not public.gerencia_usuarios() then
    raise exception 'Acesso negado: gerenciar usuários depende de autorização do administrador principal.' using errcode = '42501';
  end if;
  select * into u from public.usuarios where id = p_id;
  if u.id is null then raise exception 'Usuário não encontrado.' using errcode = '22023'; end if;

  -- Administrador principal: so ele mesmo, e so o nome
  if u.administrador_principal then
    if not v_princ then raise exception 'O administrador principal só pode ser alterado por ele mesmo.' using errcode = '42501'; end if;
    if char_length(btrim(coalesce(p_nome, ''))) not between 2 and 120 then raise exception 'Informe o nome.' using errcode = '22023'; end if;
    update public.usuarios set nome = btrim(p_nome) where id = p_id;
    return;
  end if;
  if p_id = v_eu then
    raise exception 'Você não pode alterar o seu próprio acesso. Peça ao administrador principal.' using errcode = '42501';
  end if;
  -- quem nao e o principal so gerencia usuarios das suas unidades (ou ainda sem unidade)
  select coalesce(array_agg(unidade_id order by unidade_id), '{}') into v_unid_a from public.usuarios_unidades where usuario_id = p_id;
  if not v_princ and cardinality(v_unid_a) > 0 and not (v_unid_a && public.minhas_unidades()) then
    raise exception 'Você só gerencia usuários das suas unidades.' using errcode = '42501';
  end if;
  if p_perfil not in ('analista', 'auditor') then
    raise exception 'Tipo de usuário inválido: escolha Analista ou Auditor.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_nome, ''))) not between 2 and 120 then raise exception 'Informe o nome.' using errcode = '22023'; end if;
  if exists (select 1 from unnest(v_perm) x where not exists (select 1 from public.permissoes p where p.codigo = x)) then
    raise exception 'Permissão inexistente.' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(v_unid) x where not exists (select 1 from public.unidades un where un.id = x)) then
    raise exception 'Unidade inexistente.' using errcode = '22023';
  end if;

  select coalesce(array_agg(permissao order by permissao), '{}') into v_perm_a from public.usuarios_permissoes where usuario_id = p_id;
  select a.id into v_aud_a from public.auditores a where a.usuario_id = p_id;

  -- nome, situacao e auditor vinculado
  if btrim(p_nome) is distinct from u.nome or p_ativo is distinct from u.ativo or p_bloqueado is distinct from u.bloqueado
     or p_auditor_id is distinct from v_aud_a then
    if not public.tem_permissao('usuarios.editar') then
      raise exception 'Sem permissão para editar, ativar, desativar ou bloquear usuários.' using errcode = '42501';
    end if;
  end if;
  -- tipo e permissoes
  select coalesce(array_agg(x), '{}') into v_mud_p from (
    (select unnest(v_perm) except select unnest(v_perm_a)) union (select unnest(v_perm_a) except select unnest(v_perm))) d(x);
  if p_perfil is distinct from u.perfil or cardinality(v_mud_p) > 0 then
    if not public.tem_permissao('usuarios.permissoes') then
      raise exception 'Sem permissão para alterar o tipo ou as permissões de usuários.' using errcode = '42501';
    end if;
  end if;
  if cardinality(v_mud_p) > 0 then
    if exists (select 1 from public.permissoes p where p.codigo = any (v_mud_p) and p.exclusiva) then
      raise exception 'Esta permissão é exclusiva do administrador principal.' using errcode = '42501';
    end if;
    if not v_princ and exists (select 1 from public.permissoes p where p.codigo = any (v_mud_p) and p.administrativa) then
      raise exception 'Somente o administrador principal concede ou retira permissões administrativas.' using errcode = '42501';
    end if;
    if not v_princ and exists (select 1 from unnest(v_mud_p) x where not (x = any (public.minhas_permissoes()))) then
      raise exception 'Você só pode conceder ou retirar permissões que você mesmo tem.' using errcode = '42501';
    end if;
  end if;
  -- unidades
  select coalesce(array_agg(x), '{}') into v_mud_u from (
    (select unnest(v_unid) except select unnest(v_unid_a)) union (select unnest(v_unid_a) except select unnest(v_unid))) d(x);
  if cardinality(v_mud_u) > 0 then
    if not public.tem_permissao('usuarios.unidades') then
      raise exception 'Sem permissão para liberar ou bloquear unidades.' using errcode = '42501';
    end if;
    if not v_princ and not (v_mud_u <@ public.minhas_unidades()) then
      raise exception 'Você só libera ou retira unidades que você mesmo tem.' using errcode = '42501';
    end if;
  end if;
  if p_auditor_id is not null and exists (
       select 1 from public.auditores where id = p_auditor_id and usuario_id is not null and usuario_id <> p_id) then
    raise exception 'Este auditor já está vinculado a outro usuário.' using errcode = '22023';
  end if;

  update public.usuarios
     set nome = btrim(p_nome), perfil = p_perfil, ativo = p_ativo, bloqueado = p_bloqueado,
         desativado_em = case when p_ativo then null else coalesce(desativado_em, now()) end,
         bloqueado_em = case when p_bloqueado then coalesce(bloqueado_em, now()) else null end
   where id = p_id;
  if (p_ativo and not p_bloqueado) is distinct from (u.ativo and not u.bloqueado) then
    perform public.definir_login_liberado(p_id, p_ativo and not p_bloqueado);
  end if;

  delete from public.usuarios_unidades where usuario_id = p_id and not (unidade_id = any (v_unid));
  insert into public.usuarios_unidades (usuario_id, unidade_id) select p_id, x from unnest(v_unid) x on conflict do nothing;

  delete from public.usuarios_permissoes where usuario_id = p_id and not (permissao = any (v_perm));
  insert into public.usuarios_permissoes (usuario_id, permissao, concedida_por)
  select p_id, x, v_eu from unnest(v_perm) x on conflict do nothing;

  update public.auditores set usuario_id = null where usuario_id = p_id and id is distinct from p_auditor_id;
  if p_auditor_id is not null then
    update public.auditores set usuario_id = p_id where id = p_auditor_id;
    insert into public.auditores_unidades (auditor_id, unidade_id) select p_auditor_id, x from unnest(v_unid) x on conflict do nothing;
  end if;

  perform public.registrar_acao('alterou acesso do usuário', 'usuarios', p_id::text, jsonb_build_object(
    'usuario', u.nome,
    'antes', jsonb_build_object('tipo', u.perfil, 'ativo', u.ativo, 'bloqueado', u.bloqueado, 'unidades', v_unid_a, 'permissoes', v_perm_a),
    'depois', jsonb_build_object('tipo', p_perfil, 'ativo', p_ativo, 'bloqueado', p_bloqueado, 'unidades', v_unid, 'permissoes', v_perm)));
end $$;

-- Usada pela funcao de servidor (gerenciar-usuario) com o token de quem chamou
create or replace function public.pode_gerenciar_usuario(p_acao text, p_alvo uuid default null, p_unidades smallint[] default '{}')
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare v_alvo public.usuarios; v_un smallint[];
begin
  if p_acao = 'criar' then
    if not public.tem_permissao('usuarios.criar') then return false; end if;
    if cardinality(coalesce(p_unidades, '{}')) > 0 and not (public.tem_permissao('usuarios.unidades') and p_unidades <@ public.minhas_unidades()) then
      return false;
    end if;
    return true;
  elsif p_acao = 'redefinir_senha' then
    if not public.tem_permissao('usuarios.senhas') then return false; end if;
    select * into v_alvo from public.usuarios where id = p_alvo;
    if v_alvo.id is null or v_alvo.administrador_principal or v_alvo.id = public.usuario_atual() then return false; end if;
    if public.e_principal() then return true; end if;
    select coalesce(array_agg(unidade_id), '{}') into v_un from public.usuarios_unidades where usuario_id = p_alvo;
    return cardinality(v_un) = 0 or v_un && public.minhas_unidades();
  end if;
  return false;
end $$;

-- ---------------------------------------------------------------------
-- 9. PERMISSOES DE EXECUCAO
-- ---------------------------------------------------------------------
revoke execute on function public.tg_usuarios_troca_senha(), public.tg_usuarios_protege_principal(), public.tg_usuarios_permissoes_valida()
  from public, anon, authenticated;
revoke execute on function public.e_principal(), public.minhas_permissoes(), public.tem_alguma_permissao(), public.tem_permissao(text), public.tem_permissao_unidade(text, smallint),
  public.pode_ver_premiacoes(smallint), public.gerencia_usuarios(), public.meu_perfil(), public.admin_listar_usuarios(),
  public.admin_salvar_usuario(uuid, text, text, boolean, boolean, smallint[], integer, text[]),
  public.pode_gerenciar_usuario(text, uuid, smallint[]), public.confirmar_troca_senha() from public, anon;
grant execute on function public.e_principal(), public.minhas_permissoes(), public.tem_alguma_permissao(), public.tem_permissao(text), public.tem_permissao_unidade(text, smallint),
  public.pode_ver_premiacoes(smallint), public.gerencia_usuarios(), public.meu_perfil(), public.admin_listar_usuarios(),
  public.admin_salvar_usuario(uuid, text, text, boolean, boolean, smallint[], integer, text[]),
  public.pode_gerenciar_usuario(text, uuid, smallint[]), public.confirmar_troca_senha() to authenticated;

-- Inventario do provedor: as duas funcoes novas fazem parte do modulo de compatibilidade
create or replace view public.vw_dependencias_provedor
with (security_invoker = true) as
select 'funcao'::text as tipo, p.proname::text as nome,
       p.proname in ('usuario_atual', 'email_atual', 'bucket_fotos', 'arquivo_existe', 'tamanho_arquivo', 'ultimo_acesso_usuario',
                     'definir_login_liberado', 'marca_senha_atual') as modulo_compatibilidade
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and (p.prosrc like '%auth.%' or p.prosrc like '%storage.%')
union all
select 'politica', tablename || '.' || policyname, false
from pg_policies
where schemaname = 'public'
  and (coalesce(qual, '') ~ '\mauth\.' or coalesce(with_check, '') ~ '\mauth\.' or coalesce(qual, '') ~ '\mstorage\.');
revoke all on public.vw_dependencias_provedor from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 10. VERSAO
-- ---------------------------------------------------------------------
insert into public.versoes_sistema (versao, lancada_em, descricao, migration) values
  ('1.4.0', date '2026-12-22', 'Administrador principal protegido, tipos Analista e Auditor, permissões individuais por funcionalidade, '
   || 'liberação de unidades, bloqueio de login de usuários inativos ou bloqueados e troca de senha conferida no servidor.', '20261222000012')
on conflict (versao) do nothing;
