-- Testes da v1.9 (migration 17): configuracao dos indicadores novos.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000b1', 'mestre@login.5s'),
 ('00000000-0000-0000-0000-0000000000b2', 'analista@login.5s'),
 ('00000000-0000-0000-0000-0000000000b3', 'config@login.5s');
\i testes/apoio_usuarios.sql
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000b1', 'Mestre', 'mestre', null, 'admin');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000b2', 'Analista', 'analista', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000b3', 'Analista Autorizado', 'config', null, 'consulta');
insert into usuarios_permissoes (usuario_id, permissao, nivel) values
  ('00000000-0000-0000-0000-0000000000b2', 'usuarios', 'administrar'),
  ('00000000-0000-0000-0000-0000000000b3', 'indicadores', 'editar') on conflict do nothing;
create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', case when p_id is null then '{"role":"anon"}' else json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p_id, 'role', 'authenticated')::text end, false); end $$;
create or replace function pg_temp.salvar(p_quem text, p_cod text, p_vis boolean, p_ord int, p_op jsonb) returns text language plpgsql as $$
begin perform pg_temp.como(p_quem); set local role authenticated; perform salvar_configuracao_indicador(p_cod, p_vis, p_ord::smallint, p_op); reset role; return 'ok';
exception when insufficient_privilege then reset role; return 'negado'; when invalid_parameter_value then reset role; return 'invalido: ' || sqlerrm; end $$;
create or replace function pg_temp.restaurar(p_quem text, p_cod text) returns text language plpgsql as $$
begin perform pg_temp.como(p_quem); set local role authenticated; perform restaurar_configuracao_indicador(p_cod); reset role; return 'ok';
exception when insufficient_privilege then reset role; return 'negado'; end $$;

\echo 1. Padroes iniciais: 7 indicadores, faixas iguais as de hoje (9/7 e 90/70)
do $$ begin
  if (select count(*) from configuracao_indicadores) <> 7 then raise exception 'FALHA 1a'; end if;
  if (select string_agg(f ->> 'de', ',') from configuracao_indicadores, jsonb_array_elements(opcoes -> 'faixas') f where codigo = 'gestao_comparativo') <> '9,7,0' then raise exception 'FALHA 1b'; end if;
  if (select string_agg(f ->> 'de', ',') from configuracao_indicadores, jsonb_array_elements(opcoes -> 'faixas') f where codigo = 'gestao_cumprimento_auditor') <> '90,70,0' then raise exception 'FALHA 1c'; end if;
  if exists (select 1 from configuracao_indicadores where not visivel or opcoes <> padrao -> 'opcoes') then raise exception 'FALHA 1d'; end if;
end $$;
\echo    OK
\echo 2. Mestre altera faixas, ordem e visibilidade; fica gravado e no registro de acoes
do $$ begin
  if pg_temp.salvar('b1', 'gestao_comparativo', true, 1, '{"faixas":[{"de":9.5,"fundo":"#C6E0B4","texto":"#1E6B47"},{"de":9,"fundo":"#E2EFDA","texto":"#1E6B47"},{"de":8.5,"fundo":"#FFE699","texto":"#7A5A00"},{"de":0,"fundo":"#F8CBAD","texto":"#8E2520"}],"destaque":2}') <> 'ok' then raise exception 'FALHA 2a'; end if;
  if (select jsonb_array_length(opcoes -> 'faixas') from configuracao_indicadores where codigo = 'gestao_comparativo') <> 4 then raise exception 'FALHA 2b'; end if;
  if (select opcoes ->> 'ordenacao' from configuracao_indicadores where codigo = 'gestao_comparativo') <> 'nota_desc' then raise exception 'FALHA 2c: perdeu opcao nao enviada'; end if;
  if pg_temp.salvar('b1', 'relatorio_nc_mes', false, 4, '{"quantidade":15}') not like 'invalido:%' then raise exception 'FALHA 2d: aceitou opcao de outro indicador'; end if;
  if pg_temp.salvar('b1', 'relatorio_setores_nc', false, 4, '{"quantidade":10}') <> 'ok' then raise exception 'FALHA 2e'; end if;
  if (select visivel from configuracao_indicadores where codigo = 'relatorio_setores_nc') then raise exception 'FALHA 2f'; end if;
  if (select count(*) from registro_acoes where acao = 'alterou a configuração do indicador') <> 2 then raise exception 'FALHA 2g'; end if;
end $$;
\echo    OK
\echo 3. Validacoes: cor, ordem das faixas, ultima faixa em 0, limites
do $$ declare x jsonb; begin
  foreach x in array array[
    '{"faixas":[{"de":9,"fundo":"verde","texto":"#000000"},{"de":0,"fundo":"#FFFFFF","texto":"#000000"}]}',
    '{"faixas":[{"de":7,"fundo":"#FFFFFF","texto":"#000000"},{"de":9,"fundo":"#FFFFFF","texto":"#000000"},{"de":0,"fundo":"#FFFFFF","texto":"#000000"}]}',
    '{"faixas":[{"de":9,"fundo":"#FFFFFF","texto":"#000000"}]}',
    '{"faixas":[{"de":11,"fundo":"#FFFFFF","texto":"#000000"},{"de":0,"fundo":"#FFFFFF","texto":"#000000"}]}',
    '{"faixas":[]}', '{"destaque":20}', '{"ordenacao":"aleatoria"}', '{"media_original":"sim"}']::jsonb[] loop
    if pg_temp.salvar('b1', 'gestao_comparativo', true, 1, x) not like 'invalido:%' then raise exception 'FALHA 3: aceitou %', x; end if;
  end loop;
  if pg_temp.salvar('b1', 'relatorio_setores_taxa', true, 4, '{"quantidade":0}') not like 'invalido:%' then raise exception 'FALHA 3b'; end if;
  if pg_temp.salvar('b1', 'relatorio_setores_taxa', true, 4, '{"quantidade":7.5}') not like 'invalido:%' then raise exception 'FALHA 3c'; end if;
  if pg_temp.salvar('b1', 'relatorio_nc_mes', true, 1, '{"cor":"red"}') not like 'invalido:%' then raise exception 'FALHA 3d'; end if;
  if pg_temp.salvar('b1', 'gestao_cumprimento_auditor', true, 1, '{"faixas":[{"de":95,"fundo":"#FFFFFF","texto":"#000000"},{"de":0,"fundo":"#FFFFFF","texto":"#000000"}]}') <> 'ok' then raise exception 'FALHA 3e: faixa em %% recusada'; end if;
  if pg_temp.salvar('b1', 'xyz', true, 1, '{}') not like 'invalido:%' then raise exception 'FALHA 3f'; end if;
  if pg_temp.salvar('b1', 'gestao_trimestres', true, 0, '{}') not like 'invalido:%' then raise exception 'FALHA 3g'; end if;
end $$;
\echo    OK
\echo 4. Permissao: analista sem permissao (mesmo com Usuarios administrar) e anonimo nao gravam; autorizado grava
do $$ begin
  if pg_temp.salvar('b2', 'gestao_trimestres', false, 1, '{}') <> 'negado' then raise exception 'FALHA 4a'; end if;
  if pg_temp.restaurar('b2', 'gestao_comparativo') <> 'negado' then raise exception 'FALHA 4b'; end if;
  if pg_temp.salvar('b3', 'gestao_trimestres', false, 2, '{}') <> 'ok' then raise exception 'FALHA 4c'; end if;
  if (select visivel from configuracao_indicadores where codigo = 'gestao_trimestres') then raise exception 'FALHA 4d'; end if;
end $$;
select pg_temp.como('b2');
set role authenticated;
do $$ begin
  if (select count(*) from configuracao_indicadores) <> 7 then raise exception 'FALHA 4e: leitura'; end if;
  begin update configuracao_indicadores set visivel = true; raise exception 'FALHA 4f'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.como(null);
set role anon;
do $$ begin
  begin perform 1 from configuracao_indicadores; raise exception 'FALHA 4g'; exception when insufficient_privilege then null; end;
  begin perform salvar_configuracao_indicador('gestao_trimestres', true, 1::smallint, '{}'); raise exception 'FALHA 4h'; exception when insufficient_privilege then null; end;
end $$;
reset role;
\echo    OK
\echo 5. Restaurar padrao volta tudo ao inicial
do $$ begin
  if pg_temp.restaurar('b1', 'gestao_comparativo') <> 'ok' or pg_temp.restaurar('b1', 'gestao_trimestres') <> 'ok' or pg_temp.restaurar('b1', 'relatorio_setores_nc') <> 'ok' or pg_temp.restaurar('b1', 'gestao_cumprimento_auditor') <> 'ok' then raise exception 'FALHA 5a'; end if;
  if exists (select 1 from configuracao_indicadores where visivel <> (padrao ->> 'visivel')::boolean or ordem <> (padrao ->> 'ordem')::int or opcoes <> padrao -> 'opcoes') then raise exception 'FALHA 5b'; end if;
end $$;
\echo    OK
\echo 6. Catalogo: 17 permissoes; a nova e administrativa e nao vem para ninguem automaticamente
do $$ begin
  if (select count(*) from permissoes) <> 18 then raise exception 'FALHA 6a'; end if;
  if not (select administrativa from permissoes where codigo = 'indicadores') then raise exception 'FALHA 6b'; end if;
  if (select count(*) from usuarios_permissoes where permissao = 'indicadores') <> 1 then raise exception 'FALHA 6c'; end if;
end $$;
\echo    OK
do $$ begin if public.versao_banco() <> '1.10.0' then raise exception 'FALHA: versao'; end if; end $$;
select 'TESTES DA V1.9 PASSARAM' as resultado;
