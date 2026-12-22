-- =====================================================================
-- 12. ADMINISTRADOR MESTRE, ANALISTAS, AUDITORES, AGENTES 5S E
--     CONTROLE INDIVIDUAL DE ACESSOS (v1.4.0)
--
--  * Administrador Mestre: um unico usuario, marcado e protegido, com acesso
--    total. E o unico que concede funcionalidades administrativas.
--  * Tipos de usuario: admin (so o Administrador Mestre), analista, auditor, agente (Agente 5S).
--  * Permissao = funcionalidade liberada + tipo de acesso (Visualizar, Consultar,
--    Cadastrar, Editar, Excluir, Administrar) + status (ativa ou suspensa).
--    O tipo vale de forma acumulada: Editar inclui Cadastrar, Consultar e Visualizar
--    (so os tipos que fazem sentido em cada funcionalidade).
--  * Toda regra vale no banco (RLS + funcoes): a tela so organiza.
--  * Usuario inativo ou bloqueado nao entra (login bloqueado no Auth) e nao le nada.
--  * Enquanto a senha temporaria nao for trocada, o usuario nao acessa nenhum dado.
--  * Alteracoes administrativas ficam em registro_acoes (quem, o que, quando).
--
-- Nao altera nem remove dados de auditorias, cadastros ou historicos.
-- Converte os perfis antigos mantendo as mesmas funcoes (exceto gerenciar
-- usuarios, backups e registro, que passam a ser do Administrador Mestre).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. TIPOS DE ACESSO E FUNCIONALIDADES
-- ---------------------------------------------------------------------
create table public.niveis_acesso (
  codigo     text primary key,
  nome       text not null,
  descricao  text not null,
  ordem      smallint not null unique
);
comment on table public.niveis_acesso is 'Tipos de acesso de uma permissao, do menor para o maior (cada um inclui os anteriores).';
insert into public.niveis_acesso (codigo, nome, descricao, ordem) values
  ('visualizar',  'Visualizar',  'Ver telas, painéis e indicadores.', 1),
  ('consultar',   'Consultar',   'Abrir registros em detalhe.', 2),
  ('cadastrar',   'Cadastrar',   'Incluir registros novos.', 3),
  ('editar',      'Editar',      'Alterar, ativar e desativar registros.', 4),
  ('excluir',     'Excluir',     'Cancelar ou excluir registros.', 5),
  ('administrar', 'Administrar', 'Ações de administração da funcionalidade.', 6);

create table public.permissoes (
  codigo          text primary key check (codigo ~ '^[a-z_]+$'),
  grupo           text not null,
  nome            text not null,
  descricao       text not null,
  niveis          text[] not null,                 -- tipos de acesso que fazem sentido, em ordem
  rotulos_niveis  jsonb not null default '{}',     -- o que cada tipo libera nesta funcionalidade
  administrativa  boolean not null default false,  -- so o Administrador Mestre concede
  exclusiva       boolean not null default false,  -- nao pode ser concedida a ninguem
  nivel_maximo_agente text,                        -- limite para Agente 5S (null = sem limite)
  ordem           smallint not null
);
comment on table public.permissoes is
  'Funcionalidades do app e os tipos de acesso aplicaveis. administrativa = so o Administrador Mestre concede. exclusiva = nao pode ser concedida.';

insert into public.permissoes (codigo, grupo, nome, descricao, niveis, rotulos_niveis, administrativa, exclusiva, nivel_maximo_agente, ordem) values
  ('gestao', 'Consultas', 'Gestão (painel principal)', 'Painel de gestão: indicadores, gráficos, notas e conformidade das unidades autorizadas.',
   array['visualizar'], '{"visualizar": "ver o painel, os gráficos e os indicadores"}', false, false, null, 10),
  ('relatorios', 'Consultas', 'Relatórios', 'Relatórios mensal, trimestral, semestral e anual.',
   array['visualizar'], '{"visualizar": "gerar e imprimir relatórios"}', false, false, null, 11),
  ('premiacoes', 'Consultas', 'Premiações', 'Painel, linha do tempo, troféu, histórico, apuração, sorteio, aprovação e pagamento.',
   array['visualizar', 'administrar'], '{"visualizar": "ver as premiações", "administrar": "participantes, apuração, sorteio, aprovação e pagamento"}', false, false, null, 12),
  ('auditorias', 'Auditorias', 'Auditorias', 'Resultados das auditorias em detalhe (respostas, observações e fotos), realização e cancelamento.',
   array['consultar', 'cadastrar', 'excluir'], '{"consultar": "abrir as auditorias com respostas, observações e fotos", "cadastrar": "realizar auditorias", "excluir": "cancelar auditorias registradas"}', false, false, 'consultar', 20),
  ('cronograma', 'Operação', 'Cronograma', 'Programação das auditorias do mês.',
   array['cadastrar', 'editar'], '{"cadastrar": "programar auditorias", "editar": "reagendar, trocar o auditor e cancelar agendamentos"}', false, false, null, 30),
  ('competencias', 'Operação', 'Fechamento do mês', 'Fechamento do mês e publicação dos resultados.',
   array['editar', 'administrar'], '{"editar": "fechar o mês e liberar as notas", "administrar": "reabrir um mês fechado"}', false, false, null, 31),
  ('padrinho', 'Operação', 'Áreas Padrinho', 'Cadastro das Áreas Padrinho.',
   array['cadastrar', 'editar'], '{"cadastrar": "cadastrar", "editar": "editar, ativar e desativar"}', false, false, null, 32),
  ('setores', 'Cadastros', 'Setores, áreas comuns e parâmetros', 'Setores, áreas comuns e parâmetros de penalização.',
   array['cadastrar', 'editar'], '{"cadastrar": "cadastrar", "editar": "editar, ativar e desativar"}', false, false, null, 40),
  ('auditores', 'Cadastros', 'Auditores do cronograma', 'Cadastro de auditores usados no cronograma e as unidades em que auditam.',
   array['cadastrar', 'editar'], '{"cadastrar": "cadastrar e liberar unidades", "editar": "editar, ativar, desativar e retirar unidades"}', false, false, null, 41),
  ('checklists', 'Cadastros', 'Checklists e perguntas', 'Perguntas dos checklists.',
   array['cadastrar', 'editar'], '{"cadastrar": "cadastrar", "editar": "editar, ativar e desativar"}', false, false, null, 42),
  ('unidades', 'Cadastros', 'Unidades', 'Cadastro de unidades.',
   array['cadastrar', 'editar'], '{"cadastrar": "cadastrar", "editar": "editar, ativar e desativar"}', false, false, null, 43),
  ('usuarios', 'Administração', 'Usuários e acessos', 'Analistas, Auditores e Agentes 5S: cadastro, situação, senhas, unidades e permissões.',
   array['visualizar', 'cadastrar', 'editar', 'administrar'],
   '{"visualizar": "ver os usuários", "cadastrar": "cadastrar usuários", "editar": "editar, ativar, desativar, bloquear e redefinir senhas", "administrar": "alterar permissões e liberar unidades (só as que ele mesmo tem)"}', true, false, null, 50),
  ('seguranca', 'Administração', 'Segurança e backups', 'Registro de ações (histórico de alterações) e backups.',
   array['visualizar', 'administrar'], '{"visualizar": "consultar o histórico de alterações", "administrar": "backups e configurações de segurança"}', true, false, null, 51),
  ('concessao', 'Administração', 'Conceder funcionalidades administrativas', 'Exclusiva do Administrador Mestre. Não pode ser concedida a outro usuário.',
   array['administrar'], '{"administrar": "conceder funcionalidades administrativas"}', true, true, null, 52);

create or replace function public.nivel_ordem(p_nivel text)
returns smallint language sql immutable set search_path = ''
as $$ select case p_nivel when 'visualizar' then 1 when 'consultar' then 2 when 'cadastrar' then 3 when 'editar' then 4
                          when 'excluir' then 5 when 'administrar' then 6 end::smallint $$;

-- ---------------------------------------------------------------------
-- 2. USUARIOS: Administrador Mestre, bloqueio, tipos, setor e unidade de trabalho
-- ---------------------------------------------------------------------
alter table public.usuarios add column administrador_mestre boolean not null default false;
alter table public.usuarios add column bloqueado boolean not null default false;
alter table public.usuarios add column bloqueado_em timestamptz;
alter table public.usuarios add column unidade_trabalho_id smallint references public.unidades (id);
alter table public.usuarios add column setor_trabalho_id integer;
alter table public.usuarios add constraint usuarios_setor_trabalho_fk foreign key (setor_trabalho_id, unidade_trabalho_id)
  references public.setores (id, unidade_id);
create unique index usuarios_um_mestre_uk on public.usuarios ((true)) where administrador_mestre;
comment on column public.usuarios.administrador_mestre is
  'Administrador Mestre: unico, com acesso total. So muda por manutencao direta no banco (app.transferir_mestre).';
comment on column public.usuarios.bloqueado is 'Bloqueio temporario: sem login e sem acesso, mantendo permissoes e unidades.';
comment on column public.usuarios.unidade_trabalho_id is 'Unidade de trabalho (Auditor e Agente 5S). So cadastro e consulta: o acesso vem das unidades autorizadas.';
comment on column public.usuarios.setor_trabalho_id is 'Setor em que trabalha (Auditor e Agente 5S), da unidade de trabalho. So cadastro e consulta.';
comment on column public.usuarios.criado_em is 'Data de inclusao do usuario.';

create table public.usuarios_permissoes (
  usuario_id    uuid not null references public.usuarios (id) on delete cascade,
  permissao     text not null references public.permissoes (codigo),
  nivel         text not null references public.niveis_acesso (codigo),
  ativa         boolean not null default true,
  concedida_em  timestamptz not null default now(),
  concedida_por uuid references public.usuarios (id),
  alterada_em   timestamptz not null default now(),
  primary key (usuario_id, permissao)
);
comment on table public.usuarios_permissoes is
  'Permissoes de cada usuario: funcionalidade + tipo de acesso + status (ativa/suspensa). O Administrador Mestre tem todas.';

-- Funcoes antigas de gerenciamento (assinatura muda)
drop function if exists public.admin_salvar_usuario(uuid, text, text, boolean, smallint[], integer);
drop function if exists public.admin_listar_usuarios();
drop function if exists public.meu_perfil();

-- Conversao dos perfis antigos (mesmas funcoes; gerenciar usuarios fica com o Administrador Mestre)
do $$
declare v_mestre uuid; v_todas smallint[];
begin
  select u.id into v_mestre from public.usuarios u where u.perfil = 'admin' and u.ativo order by u.criado_em, u.id limit 1;
  if v_mestre is null then
    select u.id into v_mestre from public.usuarios u where u.perfil = 'admin' order by u.criado_em, u.id limit 1;
  end if;
  if v_mestre is not null then
    update public.usuarios set administrador_mestre = true where id = v_mestre;
  end if;
  select coalesce(array_agg(id order by id), '{}') into v_todas from public.unidades;

  -- outros administradores gerais e consulta: passam a ter as unidades de forma explicita
  insert into public.usuarios_unidades (usuario_id, unidade_id)
  select u.id, x from public.usuarios u cross join unnest(v_todas) x
  where u.perfil in ('admin', 'consulta') and u.id is distinct from v_mestre
  on conflict do nothing;

  insert into public.usuarios_permissoes (usuario_id, permissao, nivel)
  select u.id, split_part(g, ':', 1), split_part(g, ':', 2)
  from public.usuarios u
  cross join lateral unnest(case u.perfil
      when 'admin' then array['gestao:visualizar','relatorios:visualizar','premiacoes:administrar','auditorias:excluir','cronograma:editar',
                              'competencias:administrar','padrinho:editar','setores:editar','auditores:editar','checklists:editar','unidades:editar']
      when 'admin_local' then array['gestao:visualizar','relatorios:visualizar','premiacoes:administrar','auditorias:excluir','cronograma:editar',
                              'competencias:editar','padrinho:editar','setores:editar','auditores:editar']
      when 'gestor' then array['gestao:visualizar','relatorios:visualizar','premiacoes:visualizar','auditorias:cadastrar']
      when 'leitor' then array['gestao:visualizar','relatorios:visualizar','premiacoes:visualizar','auditorias:consultar']
      when 'consulta' then array['gestao:visualizar']
      when 'auditor' then array['gestao:visualizar','relatorios:visualizar','auditorias:cadastrar']
      else array[]::text[] end) g
  where u.id is distinct from v_mestre
  on conflict do nothing;

  alter table public.usuarios drop constraint if exists usuarios_perfil_check;
  update public.usuarios set perfil = 'analista'
   where perfil in ('admin', 'admin_local', 'gestor', 'leitor', 'consulta') and id is distinct from v_mestre;
end $$;

alter table public.usuarios add constraint usuarios_perfil_check check (perfil in ('admin', 'analista', 'auditor', 'agente'));
alter table public.usuarios add constraint usuarios_admin_mestre_ck check ((perfil = 'admin') = administrador_mestre);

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
  else
    delete from public.trocas_senha_pendentes where usuario_id = new.id;
  end if;
  return new;
end $$;
create trigger usuarios_troca_senha after insert or update of trocar_senha on public.usuarios
  for each row execute function public.tg_usuarios_troca_senha();

insert into public.trocas_senha_pendentes (usuario_id, marca)
select u.id, public.marca_senha_atual(u.id) from public.usuarios u where u.trocar_senha
on conflict do nothing;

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
-- 4. PROTECAO DO ADMINISTRADOR MESTRE (vale para qualquer caminho)
-- ---------------------------------------------------------------------
create or replace function public.tg_usuarios_protege_mestre()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare v_manut boolean := current_setting('app.transferir_mestre', true) is not distinct from 'sim';
begin
  if v_manut then return case when tg_op = 'DELETE' then old else new end; end if;
  if tg_op = 'DELETE' then
    if old.administrador_mestre then
      raise exception 'O Administrador Mestre não pode ser removido.' using errcode = '42501';
    end if;
    return old;
  end if;
  if tg_op = 'INSERT' then
    if new.administrador_mestre or new.perfil = 'admin' then
      raise exception 'O Administrador Mestre não pode ser criado pelo aplicativo.' using errcode = '42501';
    end if;
    return new;
  end if;
  if new.administrador_mestre is distinct from old.administrador_mestre
     or (new.perfil is distinct from old.perfil and (old.administrador_mestre or new.perfil = 'admin')) then
    raise exception 'O Administrador Mestre não pode ser alterado.' using errcode = '42501';
  end if;
  if old.administrador_mestre and (not new.ativo or new.bloqueado) then
    raise exception 'O Administrador Mestre não pode ser desativado nem bloqueado.' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger usuarios_protege_mestre before insert or update or delete on public.usuarios
  for each row execute function public.tg_usuarios_protege_mestre();

-- Permissoes: tipo valido para a funcionalidade, limites do Agente 5S e do Mestre
create or replace function public.tg_usuarios_permissoes_valida()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare f public.permissoes; v_perfil text; v_mestre boolean;
begin
  select * into f from public.permissoes where codigo = new.permissao;
  select perfil, administrador_mestre into v_perfil, v_mestre from public.usuarios where id = new.usuario_id;
  if f.exclusiva then
    raise exception 'Esta funcionalidade é exclusiva do Administrador Mestre.' using errcode = '42501';
  end if;
  if v_mestre then
    raise exception 'O Administrador Mestre já tem todas as permissões.' using errcode = '22023';
  end if;
  if not (new.nivel = any (f.niveis)) then
    raise exception 'Tipo de acesso "%" não se aplica a %.', new.nivel, f.nome using errcode = '22023';
  end if;
  if v_perfil = 'agente' and f.nivel_maximo_agente is not null
     and public.nivel_ordem(new.nivel) > public.nivel_ordem(f.nivel_maximo_agente) then
    raise exception 'Agente 5S só pode ter "%" em %.', f.nivel_maximo_agente, f.nome using errcode = '42501';
  end if;
  new.alterada_em := now();
  return new;
end $$;
create trigger usuarios_permissoes_valida before insert or update on public.usuarios_permissoes
  for each row execute function public.tg_usuarios_permissoes_valida();
create trigger registrar_usu_permissoes after insert or update or delete on public.usuarios_permissoes
  for each row execute function public.tg_registrar_alteracao();

-- Agente 5S: cadastro independente dos auditores (nunca vinculado a um auditor do cronograma)
create or replace function public.tg_auditores_nao_agente()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if new.usuario_id is not null and exists (select 1 from public.usuarios u where u.id = new.usuario_id and u.perfil = 'agente') then
    raise exception 'Agente 5S não é vinculado a um auditor.' using errcode = '22023';
  end if;
  return new;
end $$;
create trigger auditores_nao_agente before insert or update of usuario_id on public.auditores
  for each row execute function public.tg_auditores_nao_agente();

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

create or replace function public.e_mestre()
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.usuarios u where u.id = public.usuario_atual()
                 and u.administrador_mestre and u.ativo and not u.bloqueado and not u.trocar_senha)
$$;

create or replace function public.minhas_unidades()
returns smallint[] language sql stable security definer set search_path = ''
as $$
  select case when public.e_mestre() then coalesce(array(select x.id from public.unidades x order by x.id), '{}'::smallint[])
              when public.meu_papel() = '' then '{}'::smallint[]
              else coalesce(array(select uu.unidade_id from public.usuarios_unidades uu
                                  where uu.usuario_id = public.usuario_atual() order by 1), '{}'::smallint[]) end
$$;

-- Codigos efetivos ("funcionalidade.tipo") de um usuario: cada permissao ativa libera
-- o seu tipo e os tipos anteriores aplicaveis da funcionalidade
create or replace function public.permissoes_efetivas(p_usuario uuid)
returns text[] language sql stable security definer set search_path = ''
as $$
  select case
    when exists (select 1 from public.usuarios u where u.id = p_usuario and u.administrador_mestre) then
      coalesce(array(select p.codigo || '.' || n from public.permissoes p cross join unnest(p.niveis) n
                     order by p.ordem, public.nivel_ordem(n)), '{}'::text[])
    else
      coalesce(array(select p.codigo || '.' || n from public.usuarios_permissoes up
                     join public.permissoes p on p.codigo = up.permissao
                     cross join unnest(p.niveis) n
                     where up.usuario_id = p_usuario and up.ativa and public.nivel_ordem(n) <= public.nivel_ordem(up.nivel)
                     order by p.ordem, public.nivel_ordem(n)), '{}'::text[]) end
$$;

create or replace function public.minhas_permissoes()
returns text[] language sql stable security definer set search_path = ''
as $$ select case when public.meu_papel() = '' then '{}'::text[] else public.permissoes_efetivas(public.usuario_atual()) end $$;

-- p_codigo = "funcionalidade.tipo" (ex.: setores.editar)
create or replace function public.tem_permissao(p_codigo text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select public.e_mestre()
      or (public.meu_papel() <> '' and exists (
            select 1 from public.usuarios_permissoes up
            join public.permissoes p on p.codigo = up.permissao
            where up.usuario_id = public.usuario_atual() and up.ativa
              and up.permissao = split_part(p_codigo, '.', 1)
              and split_part(p_codigo, '.', 2) = any (p.niveis)
              and public.nivel_ordem(up.nivel) >= public.nivel_ordem(split_part(p_codigo, '.', 2))))
$$;

create or replace function public.tem_permissao_unidade(p_codigo text, p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.tem_permissao(p_codigo) and p_unidade = any (public.minhas_unidades()) $$;

create or replace function public.tem_alguma_permissao()
returns boolean language sql stable security definer set search_path = ''
as $$
  select public.meu_papel() <> '' and (public.e_mestre()
      or exists (select 1 from public.usuarios_permissoes up where up.usuario_id = public.usuario_atual() and up.ativa))
$$;

-- Ve dados da unidade: unidade autorizada e ao menos uma permissao ativa
create or replace function public.pode_ver_unidade(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$
  select public.e_mestre()
      or (p_unidade = any (public.minhas_unidades()) and public.tem_alguma_permissao())
$$;

create or replace function public.pode_consultar(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.pode_ver_unidade(p_unidade) $$;

create or replace function public.pode_ver_premiacoes(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.tem_permissao_unidade('premiacoes.visualizar', p_unidade) $$;

create or replace function public.pode_registrar(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.tem_permissao_unidade('auditorias.cadastrar', p_unidade) $$;

-- Nomes antigos: agora so o Administrador Mestre (padrao seguro)
create or replace function public.e_admin()
returns boolean language sql stable set search_path = ''
as $$ select public.e_mestre() $$;
create or replace function public.e_admin_unidade(p_unidade smallint)
returns boolean language sql stable set search_path = ''
as $$ select public.e_mestre() $$;
create or replace function public.e_algum_admin()
returns boolean language sql stable set search_path = ''
as $$ select public.e_mestre() $$;

create or replace function public.gerencia_usuarios()
returns boolean language sql stable set search_path = ''
as $$ select public.tem_permissao('usuarios.visualizar') $$;

-- Auditor: so o proprio (por ID). Analista, Agente 5S e Mestre: sem restricao adicional.
create or replace function public.auditor_pode_ver(p_auditor integer)
returns boolean language sql stable set search_path = ''
as $$ select public.meu_papel() in ('admin', 'analista', 'agente') or (public.meu_papel() = 'auditor' and p_auditor is not distinct from public.meu_auditor()) $$;

create or replace function public.foto_liberada_para_auditor(p_caminho text)
returns boolean language sql stable security definer set search_path = ''
as $$
  select public.meu_papel() in ('admin', 'analista', 'agente')
      or (public.meu_papel() = 'auditor' and case when split_part(p_caminho, '/', 2) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
           not exists (select 1 from public.auditorias a where a.id = split_part(p_caminho, '/', 2)::uuid
                         and a.auditor_id is distinct from public.meu_auditor())
         else false end)
$$;

-- Permissoes de um usuario em formato de lista (tela)
create or replace function public.permissoes_do_usuario(p_usuario uuid)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('permissao', up.permissao, 'nivel', up.nivel, 'ativa', up.ativa,
                                               'concedida_em', up.concedida_em, 'alterada_em', up.alterada_em) order by p.ordem), '[]'::jsonb)
  from public.usuarios_permissoes up join public.permissoes p on p.codigo = up.permissao
  where up.usuario_id = p_usuario
$$;

-- Perfil do usuario logado (tela de login e menus)
create or replace function public.meu_perfil()
returns table (id uuid, nome text, login text, email text, perfil text, ativo boolean, bloqueado boolean, trocar_senha boolean,
               mestre boolean, unidades smallint[], permissoes text[], concedidas jsonb, auditor_id integer, auditor text,
               unidade_trabalho_id smallint, setor_trabalho_id integer, criado_em timestamptz)
language sql stable security definer set search_path = ''
as $$
  select u.id, u.nome, u.login, u.email, u.perfil, u.ativo, u.bloqueado, u.trocar_senha, u.administrador_mestre,
         case when u.administrador_mestre then coalesce(array(select x.id from public.unidades x order by x.id), '{}'::smallint[])
              else coalesce(array(select uu.unidade_id from public.usuarios_unidades uu where uu.usuario_id = u.id order by 1), '{}'::smallint[]) end,
         public.permissoes_efetivas(u.id), public.permissoes_do_usuario(u.id),
         a.id, a.nome, u.unidade_trabalho_id, u.setor_trabalho_id, u.criado_em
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
    "cancelar_auditoria":        {"e_admin_unidade": "auditorias.excluir"},
    "fechar_competencia":        {"e_admin_unidade": "competencias.editar"},
    "publicar_resultados":       {"e_admin_unidade": "competencias.editar"},
    "reabrir_competencia":       {"e_admin": "competencias.administrar"},
    "apurar_premiacoes":         {"e_admin_unidade": "premiacoes.administrar"},
    "registrar_sorteio_trofeu":  {"e_admin_unidade": "premiacoes.administrar"},
    "atualizar_premiacao":       {"e_admin_unidade": "premiacoes.administrar"},
    "salvar_configuracao_backup":{"e_admin": "seguranca.administrar"},
    "solicitar_backup":          {"e_admin": "seguranca.administrar"}
  }';
  f record; def text; novo text; m jsonb;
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
    -- atualizar_premiacao: "reabrir" continua so com o Administrador Mestre (e_admin)
    if novo <> def then execute novo; end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 7. POLITICAS: funcionalidade e tipo de acesso de cada operacao
--    incluir = Cadastrar; alterar/retirar = Editar; ler (gestao) = menor tipo aplicavel
-- ---------------------------------------------------------------------
do $$
declare
  -- tabela -> funcionalidade (tipo pelo comando) ou "funcionalidade.tipo" fixo
  mapa constant jsonb := '{
    "setores": "setores", "areas_comuns": "setores", "parametros_penalizacao": "setores",
    "auditores_unidades": "auditores", "auditores": "auditores", "cronograma": "cronograma",
    "areas_padrinho": "padrinho", "unidades": "unidades", "perguntas": "checklists",
    "configuracao_premiacoes": "premiacoes.administrar",
    "configuracao_backup": "seguranca.administrar", "historico_backups": "seguranca.administrar",
    "registro_acoes": "seguranca.visualizar"
  }';
  p record; q text; w text; f text; cod text;
begin
  for p in
    select schemaname, tablename, policyname, cmd, qual, with_check from pg_policies
    where schemaname = 'public'
      and (coalesce(qual, '') ~ 'e_admin_unidade|e_admin\(\)|e_algum_admin' or coalesce(with_check, '') ~ 'e_admin_unidade|e_admin\(\)|e_algum_admin')
      and tablename not in ('usuarios', 'usuarios_unidades')
  loop
    f := mapa ->> p.tablename;
    if f is null then
      raise exception 'Politica %.% sem funcionalidade mapeada.', p.tablename, p.policyname;
    end if;
    cod := case when f like '%.%' then f
                else f || '.' || case p.cmd when 'INSERT' then 'cadastrar' when 'SELECT' then 'cadastrar' else 'editar' end end;
    q := regexp_replace(p.qual, '(public\.)?e_admin_unidade\(', format('public.tem_permissao_unidade(%L::text, ', cod), 'g');
    w := regexp_replace(p.with_check, '(public\.)?e_admin_unidade\(', format('public.tem_permissao_unidade(%L::text, ', cod), 'g');
    q := regexp_replace(q, '(public\.)?(e_admin|e_algum_admin)\(\)', format('public.tem_permissao(%L::text)', cod), 'g');
    w := regexp_replace(w, '(public\.)?(e_admin|e_algum_admin)\(\)', format('public.tem_permissao(%L::text)', cod), 'g');
    execute format('alter policy %I on %I.%I', p.policyname, p.schemaname, p.tablename)
         || coalesce(' using (' || q || ')', '') || coalesce(' with check (' || w || ')', '');
  end loop;
end $$;

-- Auditores do cronograma: quem tem a permissao altera os das suas unidades (ou sem unidade)
alter policy auditores_admin_alterar on public.auditores
  using (public.tem_permissao('auditores.editar') and (public.e_mestre()
         or not exists (select 1 from public.auditores_unidades au where au.auditor_id = auditores.id)
         or exists (select 1 from public.auditores_unidades au where au.auditor_id = auditores.id and au.unidade_id = any (public.minhas_unidades()))))
  with check (public.tem_permissao('auditores.editar'));

-- Respostas, observacoes e fotos: Auditorias > Consultar
alter policy respostas_ler on public.respostas
  using (exists (select 1 from public.auditorias a where a.id = respostas.auditoria_id
                 and public.tem_permissao_unidade('auditorias.consultar', a.unidade_id) and public.auditor_pode_ver(a.auditor_id)));
alter policy imagens_ler on public.imagens
  using (exists (select 1 from public.auditorias a where a.id = imagens.auditoria_id
                 and public.tem_permissao_unidade('auditorias.consultar', a.unidade_id) and public.auditor_pode_ver(a.auditor_id)));
alter policy fotos_ver on storage.objects
  using (bucket_id = public.bucket_fotos() and public.unidade_do_caminho(name) is not null
         and public.tem_permissao_unidade('auditorias.consultar', public.unidade_do_caminho(name)) and public.foto_liberada_para_auditor(name));

-- Premiacoes: leitura exige Premiacoes > Visualizar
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

-- Usuarios: cada um ve o proprio; quem tem Usuarios > Visualizar ve os das suas unidades
alter policy usuarios_ler on public.usuarios
  using (id = public.usuario_atual() or public.e_mestre()
         or (public.gerencia_usuarios() and not administrador_mestre and (
               not exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = usuarios.id)
               or exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = usuarios.id and uu.unidade_id = any (public.minhas_unidades())))));
alter policy usuarios_unidades_ler on public.usuarios_unidades
  using (usuario_id = public.usuario_atual() or public.e_mestre()
         or (public.gerencia_usuarios() and unidade_id = any (public.minhas_unidades())));

alter table public.niveis_acesso enable row level security;
alter table public.permissoes enable row level security;
alter table public.usuarios_permissoes enable row level security;
alter table public.trocas_senha_pendentes enable row level security;
revoke all on public.niveis_acesso, public.permissoes, public.usuarios_permissoes, public.trocas_senha_pendentes from anon, authenticated;
grant select on public.niveis_acesso, public.permissoes, public.usuarios_permissoes to authenticated;
create policy niveis_ler on public.niveis_acesso for select to authenticated using (public.usuario_atual() is not null);
create policy permissoes_ler on public.permissoes for select to authenticated using (public.usuario_atual() is not null);
create policy usuarios_permissoes_ler on public.usuarios_permissoes for select to authenticated
  using (usuario_id = public.usuario_atual() or public.e_mestre() or public.gerencia_usuarios());
revoke insert, update, delete on public.usuarios, public.usuarios_unidades, public.usuarios_permissoes from anon, authenticated;

-- ---------------------------------------------------------------------
-- 8. GERENCIAMENTO DE USUARIOS
-- ---------------------------------------------------------------------
create or replace function public.admin_listar_usuarios()
returns table (id uuid, nome text, login text, email text, perfil text, ativo boolean, bloqueado boolean, trocar_senha boolean,
               mestre boolean, unidades smallint[], permissoes text[], concedidas jsonb, auditor_id integer, auditor text,
               unidade_trabalho_id smallint, unidade_trabalho text, setor_trabalho_id integer, setor_trabalho text,
               ultimo_acesso timestamptz, criado_em timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.gerencia_usuarios() then
    raise exception 'Acesso negado: gerenciar usuários depende de autorização do Administrador Mestre.' using errcode = '42501';
  end if;
  return query
  select u.id, u.nome, u.login, u.email, u.perfil, u.ativo, u.bloqueado, u.trocar_senha, u.administrador_mestre,
         case when u.administrador_mestre then coalesce(array(select x.id from public.unidades x order by x.id), '{}'::smallint[])
              else coalesce(array(select uu.unidade_id from public.usuarios_unidades uu where uu.usuario_id = u.id order by 1), '{}'::smallint[]) end,
         public.permissoes_efetivas(u.id), public.permissoes_do_usuario(u.id),
         a.id, a.nome, u.unidade_trabalho_id, ut.nome, u.setor_trabalho_id, st.nome,
         public.ultimo_acesso_usuario(u.id), u.criado_em
  from public.usuarios u
  left join public.auditores a on a.usuario_id = u.id
  left join public.unidades ut on ut.id = u.unidade_trabalho_id
  left join public.setores st on st.id = u.setor_trabalho_id
  where public.e_mestre() or u.id = public.usuario_atual()
     or (not u.administrador_mestre and (
           not exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = u.id)
           or exists (select 1 from public.usuarios_unidades uu where uu.usuario_id = u.id and uu.unidade_id = any (public.minhas_unidades()))))
  order by u.administrador_mestre desc, u.ativo desc, u.nome;
end $$;

-- Salva um usuario. Cada parte alterada exige o seu tipo de acesso em "Usuarios e acessos".
-- p_permissoes: [{"permissao": "setores", "nivel": "editar", "ativa": true}, ...]
create or replace function public.admin_salvar_usuario(p_id uuid, p_nome text, p_perfil text, p_ativo boolean, p_bloqueado boolean,
                                                      p_unidades smallint[], p_auditor_id integer,
                                                      p_unidade_trabalho smallint, p_setor_trabalho integer, p_permissoes jsonb)
returns void language plpgsql security definer set search_path = ''
as $$
declare
  u        public.usuarios;
  v_eu     uuid := public.usuario_atual();
  v_mestre boolean := public.e_mestre();
  v_unid   smallint[] := coalesce((select array_agg(distinct x order by x) from unnest(coalesce(p_unidades, '{}')) x), '{}');
  v_unid_a smallint[];
  v_aud_a  integer;
  v_mud_u  smallint[];
  v_perm_a jsonb;
  v_perm   jsonb;
  r        record;
begin
  if v_eu is null or not public.gerencia_usuarios() then
    raise exception 'Acesso negado: gerenciar usuários depende de autorização do Administrador Mestre.' using errcode = '42501';
  end if;
  select * into u from public.usuarios where id = p_id;
  if u.id is null then raise exception 'Usuário não encontrado.' using errcode = '22023'; end if;

  -- Administrador Mestre: so ele mesmo, e so o nome
  if u.administrador_mestre then
    if not v_mestre then raise exception 'O Administrador Mestre só pode ser alterado por ele mesmo.' using errcode = '42501'; end if;
    if char_length(btrim(coalesce(p_nome, ''))) not between 2 and 120 then raise exception 'Informe o nome.' using errcode = '22023'; end if;
    update public.usuarios set nome = btrim(p_nome) where id = p_id;
    return;
  end if;
  if p_id = v_eu then
    raise exception 'Você não pode alterar o seu próprio acesso. Peça ao Administrador Mestre.' using errcode = '42501';
  end if;
  select coalesce(array_agg(unidade_id order by unidade_id), '{}') into v_unid_a from public.usuarios_unidades where usuario_id = p_id;
  if not v_mestre and cardinality(v_unid_a) > 0 and not (v_unid_a && public.minhas_unidades()) then
    raise exception 'Você só gerencia usuários das suas unidades.' using errcode = '42501';
  end if;
  if p_perfil not in ('analista', 'auditor', 'agente') then
    raise exception 'Tipo de usuário inválido: escolha Analista, Auditor ou Agente 5S.' using errcode = '22023';
  end if;
  if char_length(btrim(coalesce(p_nome, ''))) not between 2 and 120 then raise exception 'Informe o nome completo.' using errcode = '22023'; end if;
  if p_perfil in ('auditor', 'agente') and (p_unidade_trabalho is null or p_setor_trabalho is null) then
    raise exception 'Informe a unidade e o setor de trabalho.' using errcode = '22023';
  end if;
  if p_setor_trabalho is not null and not exists (select 1 from public.setores s where s.id = p_setor_trabalho and s.unidade_id = p_unidade_trabalho) then
    raise exception 'O setor de trabalho precisa ser da unidade de trabalho.' using errcode = '22023';
  end if;
  if p_perfil = 'agente' and p_auditor_id is not null then
    raise exception 'Agente 5S não é vinculado a um auditor.' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(v_unid) x where not exists (select 1 from public.unidades un where un.id = x)) then
    raise exception 'Unidade inexistente.' using errcode = '22023';
  end if;

  -- normaliza as permissoes pedidas: uma por funcionalidade
  select coalesce(jsonb_agg(jsonb_build_object('permissao', e ->> 'permissao', 'nivel', e ->> 'nivel', 'ativa', coalesce((e ->> 'ativa')::boolean, true))
                            order by e ->> 'permissao'), '[]'::jsonb)
    into v_perm
    from (select distinct on (e ->> 'permissao') e from jsonb_array_elements(coalesce(p_permissoes, '[]'::jsonb)) e order by e ->> 'permissao') x;
  if exists (select 1 from jsonb_array_elements(v_perm) e
             where not exists (select 1 from public.permissoes p where p.codigo = e ->> 'permissao' and (e ->> 'nivel') = any (p.niveis))) then
    raise exception 'Funcionalidade ou tipo de acesso inválido.' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('permissao', permissao, 'nivel', nivel, 'ativa', ativa) order by permissao), '[]'::jsonb)
    into v_perm_a from public.usuarios_permissoes where usuario_id = p_id;
  select a.id into v_aud_a from public.auditores a where a.usuario_id = p_id;

  -- dados cadastrais e situacao: Usuarios > Editar
  if btrim(p_nome) is distinct from u.nome or p_ativo is distinct from u.ativo or p_bloqueado is distinct from u.bloqueado
     or p_auditor_id is distinct from v_aud_a or p_unidade_trabalho is distinct from u.unidade_trabalho_id
     or p_setor_trabalho is distinct from u.setor_trabalho_id then
    if not public.tem_permissao('usuarios.editar') then
      raise exception 'Sem permissão para editar, ativar, desativar ou bloquear usuários.' using errcode = '42501';
    end if;
  end if;
  -- tipo de usuario e permissoes: Usuarios > Administrar
  if p_perfil is distinct from u.perfil or v_perm <> v_perm_a then
    if not public.tem_permissao('usuarios.administrar') then
      raise exception 'Sem permissão para alterar o tipo ou as permissões de usuários.' using errcode = '42501';
    end if;
  end if;
  -- cada funcionalidade alterada (incluida, retirada, tipo ou status)
  for r in
    select coalesce(n.permissao, a.permissao) as permissao, n.nivel as nivel_novo, a.nivel as nivel_antigo
    from (select e ->> 'permissao' as permissao, e ->> 'nivel' as nivel, (e ->> 'ativa')::boolean as ativa from jsonb_array_elements(v_perm) e) n
    full join (select e ->> 'permissao' as permissao, e ->> 'nivel' as nivel, (e ->> 'ativa')::boolean as ativa from jsonb_array_elements(v_perm_a) e) a
      on a.permissao = n.permissao
    where n.permissao is null or a.permissao is null or n.nivel <> a.nivel or n.ativa <> a.ativa
  loop
    if exists (select 1 from public.permissoes p where p.codigo = r.permissao and p.exclusiva) then
      raise exception 'Esta funcionalidade é exclusiva do Administrador Mestre.' using errcode = '42501';
    end if;
    if not v_mestre and exists (select 1 from public.permissoes p where p.codigo = r.permissao and p.administrativa) then
      raise exception 'Somente o Administrador Mestre concede ou retira funcionalidades administrativas.' using errcode = '42501';
    end if;
    if not v_mestre and (
         (r.nivel_novo is not null and not public.tem_permissao(r.permissao || '.' || r.nivel_novo))
      or (r.nivel_antigo is not null and not public.tem_permissao(r.permissao || '.' || r.nivel_antigo))) then
      raise exception 'Você só concede ou retira o que você mesmo tem (%).', r.permissao using errcode = '42501';
    end if;
  end loop;
  -- unidades: Usuarios > Administrar
  select coalesce(array_agg(x), '{}') into v_mud_u from (
    (select unnest(v_unid) except select unnest(v_unid_a)) union (select unnest(v_unid_a) except select unnest(v_unid))) d(x);
  if cardinality(v_mud_u) > 0 then
    if not public.tem_permissao('usuarios.administrar') then
      raise exception 'Sem permissão para liberar ou bloquear unidades.' using errcode = '42501';
    end if;
    if not v_mestre and not (v_mud_u <@ public.minhas_unidades()) then
      raise exception 'Você só libera ou retira unidades que você mesmo tem.' using errcode = '42501';
    end if;
  end if;
  if p_auditor_id is not null and exists (
       select 1 from public.auditores where id = p_auditor_id and usuario_id is not null and usuario_id <> p_id) then
    raise exception 'Este auditor já está vinculado a outro usuário.' using errcode = '22023';
  end if;

  if p_perfil = 'agente' then
    update public.auditores set usuario_id = null where usuario_id = p_id;
  end if;
  update public.usuarios
     set nome = btrim(p_nome), perfil = p_perfil, ativo = p_ativo, bloqueado = p_bloqueado,
         unidade_trabalho_id = p_unidade_trabalho, setor_trabalho_id = p_setor_trabalho,
         desativado_em = case when p_ativo then null else coalesce(desativado_em, now()) end,
         bloqueado_em = case when p_bloqueado then coalesce(bloqueado_em, now()) else null end
   where id = p_id;
  if (p_ativo and not p_bloqueado) is distinct from (u.ativo and not u.bloqueado) then
    perform public.definir_login_liberado(p_id, p_ativo and not p_bloqueado);
  end if;

  delete from public.usuarios_unidades where usuario_id = p_id and not (unidade_id = any (v_unid));
  insert into public.usuarios_unidades (usuario_id, unidade_id) select p_id, x from unnest(v_unid) x on conflict do nothing;

  delete from public.usuarios_permissoes up where up.usuario_id = p_id
     and not exists (select 1 from jsonb_array_elements(v_perm) e where e ->> 'permissao' = up.permissao);
  insert into public.usuarios_permissoes as up (usuario_id, permissao, nivel, ativa, concedida_por)
  select p_id, e ->> 'permissao', e ->> 'nivel', (e ->> 'ativa')::boolean, v_eu from jsonb_array_elements(v_perm) e
  on conflict (usuario_id, permissao) do update set nivel = excluded.nivel, ativa = excluded.ativa
   where up.nivel is distinct from excluded.nivel or up.ativa is distinct from excluded.ativa;

  update public.auditores set usuario_id = null where usuario_id = p_id and id is distinct from p_auditor_id;
  if p_auditor_id is not null then
    update public.auditores set usuario_id = p_id where id = p_auditor_id;
    insert into public.auditores_unidades (auditor_id, unidade_id) select p_auditor_id, x from unnest(v_unid) x on conflict do nothing;
  end if;

  perform public.registrar_acao('alterou acesso do usuário', 'usuarios', p_id::text, jsonb_build_object(
    'usuario', u.nome,
    'antes', jsonb_build_object('tipo', u.perfil, 'ativo', u.ativo, 'bloqueado', u.bloqueado, 'unidades', v_unid_a, 'permissoes', v_perm_a,
                                'unidade_trabalho', u.unidade_trabalho_id, 'setor_trabalho', u.setor_trabalho_id),
    'depois', jsonb_build_object('tipo', p_perfil, 'ativo', p_ativo, 'bloqueado', p_bloqueado, 'unidades', v_unid, 'permissoes', v_perm,
                                 'unidade_trabalho', p_unidade_trabalho, 'setor_trabalho', p_setor_trabalho)));
end $$;

-- Usada pela funcao de servidor (gerenciar-usuario) com o token de quem chamou
create or replace function public.pode_gerenciar_usuario(p_acao text, p_alvo uuid default null, p_unidades smallint[] default '{}')
returns boolean language plpgsql stable security definer set search_path = ''
as $$
declare v_alvo public.usuarios; v_un smallint[];
begin
  if p_acao = 'criar' then
    if not public.tem_permissao('usuarios.cadastrar') then return false; end if;
    if cardinality(coalesce(p_unidades, '{}')) > 0 and not (public.tem_permissao('usuarios.administrar') and p_unidades <@ public.minhas_unidades()) then
      return false;
    end if;
    return true;
  elsif p_acao = 'redefinir_senha' then
    if not public.tem_permissao('usuarios.editar') then return false; end if;
    select * into v_alvo from public.usuarios where id = p_alvo;
    if v_alvo.id is null or v_alvo.administrador_mestre or v_alvo.id = public.usuario_atual() then return false; end if;
    if public.e_mestre() then return true; end if;
    select coalesce(array_agg(unidade_id), '{}') into v_un from public.usuarios_unidades where usuario_id = p_alvo;
    return cardinality(v_un) = 0 or v_un && public.minhas_unidades();
  end if;
  return false;
end $$;

-- ---------------------------------------------------------------------
-- 9. PERMISSOES DE EXECUCAO
-- ---------------------------------------------------------------------
revoke execute on function public.tg_usuarios_troca_senha(), public.tg_usuarios_protege_mestre(), public.tg_usuarios_permissoes_valida(),
  public.tg_auditores_nao_agente(), public.permissoes_efetivas(uuid), public.permissoes_do_usuario(uuid)
  from public, anon, authenticated;
revoke execute on function public.e_mestre(), public.minhas_permissoes(), public.tem_alguma_permissao(), public.tem_permissao(text),
  public.tem_permissao_unidade(text, smallint), public.pode_ver_premiacoes(smallint), public.gerencia_usuarios(), public.meu_perfil(),
  public.admin_listar_usuarios(), public.admin_salvar_usuario(uuid, text, text, boolean, boolean, smallint[], integer, smallint, integer, jsonb),
  public.pode_gerenciar_usuario(text, uuid, smallint[]), public.confirmar_troca_senha(), public.nivel_ordem(text) from public, anon;
grant execute on function public.e_mestre(), public.minhas_permissoes(), public.tem_alguma_permissao(), public.tem_permissao(text),
  public.tem_permissao_unidade(text, smallint), public.pode_ver_premiacoes(smallint), public.gerencia_usuarios(), public.meu_perfil(),
  public.admin_listar_usuarios(), public.admin_salvar_usuario(uuid, text, text, boolean, boolean, smallint[], integer, smallint, integer, jsonb),
  public.pode_gerenciar_usuario(text, uuid, smallint[]), public.confirmar_troca_senha(), public.nivel_ordem(text) to authenticated;


-- ---------------------------------------------------------------------
-- 9b. DESEMPENHO: as regras de acesso sao calculadas uma vez por consulta
--     (antes eram recalculadas a cada linha). Mesma regra, outra forma de escrever.
-- ---------------------------------------------------------------------
create or replace function public.unidades_visiveis()
returns smallint[] language sql stable security definer set search_path = ''
as $$ select case when public.tem_alguma_permissao() then public.minhas_unidades() else '{}'::smallint[] end $$;

create or replace function public.unidades_com_permissao(p_codigo text)
returns smallint[] language sql stable security definer set search_path = ''
as $$ select case when public.tem_permissao(p_codigo) then public.minhas_unidades() else '{}'::smallint[] end $$;

-- Auditor: id do proprio auditor (-1 se nao vinculado); demais perfis: null = sem restricao
create or replace function public.auditor_restrito()
returns integer language sql stable security definer set search_path = ''
as $$ select case when public.meu_papel() = 'auditor' then coalesce(public.meu_auditor(), -1) end $$;

revoke execute on function public.unidades_visiveis(), public.unidades_com_permissao(text), public.auditor_restrito() from public, anon;
grant execute on function public.unidades_visiveis(), public.unidades_com_permissao(text), public.auditor_restrito() to authenticated;

create or replace function pg_temp.acesso_uma_vez(t text)
returns text language sql immutable as $$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(t,
    '(public\.)?(pode_consultar|pode_ver_unidade)\(([a-z_]+\.)?([a-z_]+)\)', '(\3\4 = ANY (COALESCE((SELECT public.unidades_visiveis()), ''{}''::smallint[])))', 'g'),
    '(public\.)?pode_ver_premiacoes\(([a-z_]+\.)?([a-z_]+)\)', '(\2\3 = ANY (COALESCE((SELECT public.unidades_com_permissao(''premiacoes.visualizar''::text)), ''{}''::smallint[])))', 'g'),
    '(public\.)?tem_permissao_unidade\(''([a-z_.]+)''(::text)?, ([a-z_]+\.)?([a-z_]+)\)', '(\4\5 = ANY (COALESCE((SELECT public.unidades_com_permissao(''\2''::text)), ''{}''::smallint[])))', 'g'),
    '(public\.)?auditor_pode_ver\(([a-z_]+\.)?([a-z_]+)\)', '((SELECT public.auditor_restrito()) IS NULL OR \2\3 = (SELECT public.auditor_restrito()))', 'g')
$$;

do $$
declare v record; p record; q text; w text; def text;
begin
  -- views de consulta
  for v in
    select c.relname, c.reloptions, pg_get_viewdef(c.oid, true) as def from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'v'
      and pg_get_viewdef(c.oid, true) ~ '(pode_consultar|pode_ver_unidade|pode_ver_premiacoes|auditor_pode_ver|tem_permissao_unidade)\('
  loop
    def := pg_temp.acesso_uma_vez(v.def);
    execute format('create or replace view public.%I %s as %s', v.relname,
      case when v.reloptions is null then '' else 'with (' || array_to_string(v.reloptions, ', ') || ')' end, def);
  end loop;
  -- politicas de leitura das tabelas
  for p in
    select schemaname, tablename, policyname, qual, with_check from pg_policies
    where schemaname in ('public', 'storage') and cmd = 'SELECT' and tablename <> 'unidades'   -- unidade recem-criada precisa aparecer no RETURNING
      and coalesce(qual, '') ~ '(pode_consultar|pode_ver_unidade|pode_ver_premiacoes|auditor_pode_ver|tem_permissao_unidade)\('
  loop
    q := pg_temp.acesso_uma_vez(p.qual);
    if q <> p.qual then
      execute format('alter policy %I on %I.%I using (%s)', p.policyname, p.schemaname, p.tablename, q);
    end if;
  end loop;
end $$;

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
  ('1.4.0', date '2026-12-22', 'Administrador Mestre protegido; Analistas, Auditores e Agentes 5S com setor, unidade de trabalho e data de inclusão; '
   || 'permissões individuais por funcionalidade, com tipo de acesso e status; liberação de unidades; bloqueio de login de usuários inativos ou '
   || 'bloqueados; troca de senha conferida no servidor; valores nos gráficos.', '20261222000012')
on conflict (versao) do nothing;
