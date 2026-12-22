-- DADOS DE TESTE da homologacao v1.4.0 (somente homologacao; nunca em producao).
-- Analistas e Agente 5S com permissoes diferentes, para demonstrar o controle individual de acesso.
-- Senha Homologa2026 (ja trocada: entram direto).
--   dani.analista  Analista · Matriz · Relatorios (Visualizar)
--   eva.analista   Analista · Matriz e Unidade Fabril · Gestao (Visualizar), Premiacoes (Visualizar), Cronograma (Cadastrar)
--   gil.agente     Agente 5S · trabalha na Expedicao da Matriz · Matriz · Gestao (Visualizar), Auditorias (Consultar)
\set ON_ERROR_STOP 1
insert into auth.users (id, email, encrypted_password, created_at) values
 ('33333333-0000-0000-0000-000000000001', 'dani.analista@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('33333333-0000-0000-0000-000000000002', 'eva.analista@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('33333333-0000-0000-0000-000000000003', 'gil.agente@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now());
insert into usuarios (id, nome, login, perfil, unidade_trabalho_id, setor_trabalho_id) values
 ('33333333-0000-0000-0000-000000000001', 'Dani Analista', 'dani.analista', 'analista', null, null),
 ('33333333-0000-0000-0000-000000000002', 'Eva Analista', 'eva.analista', 'analista', null, null),
 ('33333333-0000-0000-0000-000000000003', 'Gil Agente 5S', 'gil.agente', 'agente', (select id from unidades where nome = 'Matriz'),
  (select s.id from setores s join unidades u on u.id = s.unidade_id where u.nome = 'Matriz' and s.nome = 'Expedição'));
insert into usuarios_unidades select '33333333-0000-0000-0000-000000000001'::uuid, id from unidades where nome = 'Matriz';
insert into usuarios_unidades select '33333333-0000-0000-0000-000000000002'::uuid, id from unidades where nome in ('Matriz', 'Unidade Fabril');
insert into usuarios_unidades select '33333333-0000-0000-0000-000000000003'::uuid, id from unidades where nome = 'Matriz';
insert into usuarios_permissoes (usuario_id, permissao, nivel) values
 ('33333333-0000-0000-0000-000000000001', 'relatorios', 'visualizar'),
 ('33333333-0000-0000-0000-000000000002', 'gestao', 'visualizar'),
 ('33333333-0000-0000-0000-000000000002', 'premiacoes', 'visualizar'),
 ('33333333-0000-0000-0000-000000000002', 'cronograma', 'cadastrar'),
 ('33333333-0000-0000-0000-000000000003', 'gestao', 'visualizar'),
 ('33333333-0000-0000-0000-000000000003', 'auditorias', 'consultar');
