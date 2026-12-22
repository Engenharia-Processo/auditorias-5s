-- DADOS DE TESTE da homologacao v1.4.0 (somente homologacao; nunca em producao).
-- Analistas com permissoes diferentes, para demonstrar o controle individual de acesso.
-- Senha inicial Homologa2026 (ja trocada: entram direto).
--   dani.analista  Analista · Matriz · so Relatorios
--   eva.analista   Analista · Matriz e Unidade Fabril · Gestao, Premiacoes (consultar), Cronograma
\set ON_ERROR_STOP 1
insert into auth.users (id, email, encrypted_password, created_at) values
 ('33333333-0000-0000-0000-000000000001', 'dani.analista@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now()),
 ('33333333-0000-0000-0000-000000000002', 'eva.analista@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now());
insert into usuarios (id, nome, login, perfil) values
 ('33333333-0000-0000-0000-000000000001', 'Dani Analista', 'dani.analista', 'analista'),
 ('33333333-0000-0000-0000-000000000002', 'Eva Analista', 'eva.analista', 'analista');
insert into usuarios_unidades select '33333333-0000-0000-0000-000000000001'::uuid, id from unidades where nome = 'Matriz';
insert into usuarios_unidades select '33333333-0000-0000-0000-000000000002'::uuid, id from unidades where nome in ('Matriz', 'Unidade Fabril');
insert into usuarios_permissoes (usuario_id, permissao) values
 ('33333333-0000-0000-0000-000000000001', 'relatorios.consultar'),
 ('33333333-0000-0000-0000-000000000002', 'gestao.consultar'),
 ('33333333-0000-0000-0000-000000000002', 'premiacoes.consultar'),
 ('33333333-0000-0000-0000-000000000002', 'cronograma.gerenciar');
