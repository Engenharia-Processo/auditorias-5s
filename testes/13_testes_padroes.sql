-- Testes da v1.10 (migration 18): Padroes 5S, documento da auditoria e
-- liberacao da impressao/exportacao no Painel Publico. Banco novo: migrations + seed.
\set ON_ERROR_STOP 1
insert into auth.users (id, email) values
 ('00000000-0000-0000-0000-0000000000c1', 'mestre@login.5s'),
 ('00000000-0000-0000-0000-0000000000c2', 'analista@login.5s'),
 ('00000000-0000-0000-0000-0000000000c3', 'padroes@login.5s'),
 ('00000000-0000-0000-0000-0000000000c4', 'consulta@login.5s'),
 ('00000000-0000-0000-0000-0000000000c5', 'auditor@login.5s');
\i testes/apoio_usuarios.sql
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000c1', 'Mestre', 'mestre', null, 'admin');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000c2', 'Analista', 'analista', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000c3', 'Analista Padroes', 'padroes', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000c4', 'Analista Consulta', 'consulta', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-0000000000c5', 'Auditor Sul', 'auditor', null, 'auditor');
insert into usuarios_unidades select u, 3 from unnest(array['00000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-0000000000c3',
  '00000000-0000-0000-0000-0000000000c4', '00000000-0000-0000-0000-0000000000c5']::uuid[]) u on conflict do nothing;
delete from usuarios_permissoes where usuario_id in ('00000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-0000000000c3', '00000000-0000-0000-0000-0000000000c4');
insert into usuarios_permissoes (usuario_id, permissao, nivel) values
  ('00000000-0000-0000-0000-0000000000c2', 'usuarios', 'administrar'),
  ('00000000-0000-0000-0000-0000000000c2', 'indicadores', 'editar'),
  ('00000000-0000-0000-0000-0000000000c3', 'padroes', 'editar'),
  ('00000000-0000-0000-0000-0000000000c4', 'auditorias', 'consultar') on conflict do nothing;
insert into auditores (nome, usuario_id) values ('Auditor Sul', '00000000-0000-0000-0000-0000000000c5');
insert into auditores_unidades select a.id, 3 from auditores a where a.nome = 'Auditor Sul' on conflict do nothing;

create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin perform set_config('request.jwt.claims', case when p_id is null then '{"role":"anon"}' else json_build_object('sub', '00000000-0000-0000-0000-0000000000' || p_id, 'role', 'authenticated')::text end, false); end $$;
-- executa uma chamada como alguem (null = sem login) e devolve ok / negado / invalido: msg
create or replace function pg_temp.exec(p_quem text, p_sql text) returns text language plpgsql as $$
begin perform pg_temp.como(p_quem);
  if p_quem is null then set local role anon; else set local role authenticated; end if;
  execute p_sql; reset role; return 'ok';
exception when insufficient_privilege then reset role; return 'negado';
  when invalid_parameter_value or check_violation or serialization_failure or raise_exception then reset role; return 'invalido: ' || sqlerrm; end $$;
create or replace function pg_temp.valor(p_quem text, p_sql text) returns text language plpgsql as $$
declare v text; begin perform pg_temp.como(p_quem);
  if p_quem is null then set local role anon; else set local role authenticated; end if;
  execute p_sql into v; reset role; return v;
exception when insufficient_privilege then reset role; return 'negado';
  when invalid_parameter_value or raise_exception then reset role; return 'invalido: ' || sqlerrm; end $$;

\set f1 '11111111-aaaa-4aaa-8aaa-000000000001'
\set e1 '22222222-bbbb-4bbb-8bbb-000000000001'
\set e2 '22222222-bbbb-4bbb-8bbb-000000000002'
create temporary table t_ids (k text primary key, v text);
insert into t_ids values ('f1', :'f1'), ('e1', :'e1'), ('e2', :'e2');
create or replace function pg_temp.id(k text) returns text language sql security definer as $$ select v from pg_temp.t_ids where t_ids.k = $1 $$;
create or replace function pg_temp.foto(p_versao int, p_nome text default 'Sala de reunião', p_imgs int default 2) returns text language sql as $$
  select format('select salvar_padrao_foto(%L::jsonb)', jsonb_build_object('id', pg_temp.id('f1'), 'nome', p_nome, 'categoria', 'Ambiente',
    'descricao', 'Mesa limpa, cadeiras encaixadas', 'unidade_id', 1, 'versao', p_versao, 'permite_foto_usuario', true,
    'imagens', (select jsonb_agg(jsonb_build_object('caminho', format('fotos/%s/v%s/%s.jpg', pg_temp.id('f1'), p_versao, n), 'largura', 1600, 'altura', 900))
                from generate_series(1, p_imgs) n))) $$;
create or replace function pg_temp.etiqueta(p_id text, p_versao int, p_status text default 'interpretado') returns text language sql as $$
  select format('select salvar_padrao_etiqueta(%L::jsonb)', jsonb_build_object('id', pg_temp.id(p_id), 'nome', 'Identificação padrão para piso produtivo',
    'categoria', 'Piso produtivo', 'unidade_id', 1, 'largura_mm', 182.8, 'altura_mm', 30.2, 'unidade_medida', 'cm', 'orientacao', 'retrato', 'copias_folha', 7,
    'arquivo_caminho', format('etiquetas/%s/v%s/original.xlsx', pg_temp.id(p_id), p_versao), 'arquivo_nome', 'Identificação padrão.xlsx', 'arquivo_tipo', 'xlsx',
    'arquivo_tamanho', 120000, 'versao', p_versao,
    'leitura', jsonb_build_object('status', p_status, 'mensagem', 'teste'),
    'modelo', jsonb_build_object('largura_mm', 182.8, 'altura_mm', 30.2,
       'imagens', jsonb_build_array(jsonb_build_object('caminho', format('etiquetas/%s/v%s/img1.png', pg_temp.id(p_id), p_versao))),
       'elementos', jsonb_build_array(jsonb_build_object('tipo', 'texto', 'id', 't1', 'texto', 'SEPARAÇÃO/ARMAZENAGEM'),
                                      jsonb_build_object('tipo', 'texto', 'id', 't2', 'texto', 'MATERIAL PARA CQ'))),
    'campos', jsonb_build_array(jsonb_build_object('id', 't2', 'rotulo', 'Texto de identificação', 'max', 32, 'maiusculas', true)))) $$;

\echo 1. Permissao nova: administrativa, nao vem para ninguem automaticamente
do $$ begin
  if (select count(*) from permissoes) <> 18 then raise exception 'FALHA 1a: catalogo'; end if;
  if not (select administrativa from permissoes where codigo = 'padroes') then raise exception 'FALHA 1b'; end if;
  if (select count(*) from usuarios_permissoes where permissao = 'padroes') <> 1 then raise exception 'FALHA 1c'; end if;
end $$;
\echo    OK
\echo 2. Cadastro da foto padrao: Mestre e Analista autorizado gravam; sem permissao e sem login nao
do $$ begin
  if pg_temp.exec('c2', pg_temp.foto(1)) <> 'negado' then raise exception 'FALHA 2a: analista sem permissao gravou'; end if;
  if pg_temp.exec(null, pg_temp.foto(1)) <> 'negado' then raise exception 'FALHA 2b: anonimo gravou'; end if;
  if pg_temp.exec('c1', pg_temp.foto(1)) <> 'ok' then raise exception 'FALHA 2c: mestre'; end if;
  if pg_temp.exec('c3', pg_temp.foto(2, 'Sala de reunião (revisada)', 1)) <> 'ok' then raise exception 'FALHA 2d: analista autorizado'; end if;
  if (select versao from padroes_fotos where id = pg_temp.id('f1')::uuid) <> 2 then raise exception 'FALHA 2e: versao'; end if;
  if (select count(*) from padroes_versoes where padrao_id = pg_temp.id('f1')::uuid) <> 2 then raise exception 'FALHA 2f: historico'; end if;
  -- versao desatualizada (duas pessoas editando) e recusada
  if pg_temp.exec('c1', pg_temp.foto(2)) not like 'invalido:%' then raise exception 'FALHA 2g: versao repetida aceita'; end if;
  -- endereco fora do padrao e recusado
  if pg_temp.exec('c1', replace(pg_temp.foto(3), '.jpg', '.exe')) not like 'invalido:%' then raise exception 'FALHA 2h: caminho'; end if;
  if (select count(*) from registro_acoes where acao in ('cadastrou foto padrão', 'editou foto padrão')) <> 2 then raise exception 'FALHA 2i: registro de acoes'; end if;
end $$;
\echo    OK
\echo 3. Consulta sem login: so itens ativos; tabelas nao sao lidas diretamente
do $$ begin
  if pg_temp.valor(null, 'select count(*) from publico_padroes_fotos()') <> '1' then raise exception 'FALHA 3a'; end if;
  if pg_temp.valor(null, 'select count(*) from padroes_fotos') <> 'negado' then raise exception 'FALHA 3b: anonimo leu a tabela'; end if;
  if pg_temp.valor('c2', 'select count(*) from padroes_fotos') <> '0' then raise exception 'FALHA 3c: analista sem permissao leu'; end if;
  if pg_temp.valor('c3', 'select count(*) from padroes_fotos') <> '1' then raise exception 'FALHA 3d'; end if;
  if pg_temp.exec('c1', format('select definir_situacao_padrao(''foto'', %L, ''inativo'')', pg_temp.id('f1'))) <> 'ok' then raise exception 'FALHA 3e'; end if;
  if pg_temp.valor(null, 'select count(*) from publico_padroes_fotos()') <> '0' then raise exception 'FALHA 3f: inativo aparece'; end if;
  if (select count(*) from padroes_versoes where padrao_id = pg_temp.id('f1')::uuid) <> 2 then raise exception 'FALHA 3g: perdeu historico'; end if;
  if pg_temp.exec('c2', format('select definir_situacao_padrao(''foto'', %L, ''ativo'')', pg_temp.id('f1'))) <> 'negado' then raise exception 'FALHA 3h'; end if;
  if pg_temp.exec('c1', format('select definir_situacao_padrao(''foto'', %L, ''ativo'')', pg_temp.id('f1'))) <> 'ok' then raise exception 'FALHA 3i'; end if;
  begin delete from padroes_fotos; raise exception 'FALHA 3j: apagou'; exception when insufficient_privilege then null; end;
  begin update padroes_versoes set motivo = 'x'; raise exception 'FALHA 3k: mudou historico'; exception when insufficient_privilege then null; end;
end $$;
\echo    OK
\echo 4. Etiqueta: so o arquivo interpretado pode ser ativado; campos liberados existem no modelo
do $$ begin
  if pg_temp.exec('c3', pg_temp.etiqueta('e1', 1)) <> 'ok' then raise exception 'FALHA 4a'; end if;
  if (select situacao from padroes_etiquetas where id = pg_temp.id('e1')::uuid) <> 'rascunho' then raise exception 'FALHA 4b: nasce ativo'; end if;
  if pg_temp.valor(null, 'select count(*) from publico_padroes_etiquetas()') <> '0' then raise exception 'FALHA 4c: rascunho publico'; end if;
  if pg_temp.exec('c3', format('select definir_situacao_padrao(''etiqueta'', %L, ''ativo'')', pg_temp.id('e1'))) <> 'ok' then raise exception 'FALHA 4d'; end if;
  if pg_temp.valor(null, 'select count(*) from publico_padroes_etiquetas()') <> '1' then raise exception 'FALHA 4e'; end if;
  -- arquivo nao interpretado (Word/PDF que o app nao le com seguranca): gravado, mas nao disponibilizado
  if pg_temp.exec('c3', replace(pg_temp.etiqueta('e2', 1, 'nao_interpretado'), 'original.xlsx', 'original.pdf')) <> 'ok' then raise exception 'FALHA 4f'; end if;
  if pg_temp.exec('c3', format('select definir_situacao_padrao(''etiqueta'', %L, ''ativo'')', pg_temp.id('e2'))) not like 'invalido:%' then raise exception 'FALHA 4g: ativou nao interpretado'; end if;
  if (select modelo from padroes_etiquetas where id = pg_temp.id('e2')::uuid) is not null then raise exception 'FALHA 4h'; end if;
  begin update padroes_etiquetas set situacao = 'ativo' where id = pg_temp.id('e2')::uuid; raise exception 'FALHA 4i'; exception when check_violation then null; end;
  -- campo liberado inexistente e recusado
  if pg_temp.exec('c3', replace(pg_temp.etiqueta('e1', 2), '"id": "t2", "max"', '"id": "t9", "max"')) not like 'invalido:%' then raise exception 'FALHA 4j: campo fora do modelo'; end if;
  -- nova versao mantem a etiqueta ativa e guarda a anterior
  if pg_temp.exec('c3', pg_temp.etiqueta('e1', 2)) <> 'ok' then raise exception 'FALHA 4k'; end if;
  if (select situacao || versao from padroes_etiquetas where id = pg_temp.id('e1')::uuid) <> 'ativo2' then raise exception 'FALHA 4l'; end if;
  if (select count(*) from padroes_versoes where tipo = 'etiqueta' and padrao_id = pg_temp.id('e1')::uuid) <> 2 then raise exception 'FALHA 4m'; end if;
end $$;
\echo    OK
\echo 5. Arquivos: sem login so a imagem de padrao ativo na versao em uso; o original nunca; ninguem troca nem apaga
insert into storage.objects (bucket_id, name) values
  ('padroes', format('fotos/%s/v2/1.jpg', :'f1')), ('padroes', format('fotos/%s/v1/1.jpg', :'f1')),
  ('padroes', format('etiquetas/%s/v2/original.xlsx', :'e1')), ('padroes', format('etiquetas/%s/v2/img1.png', :'e1')),
  ('padroes', format('etiquetas/%s/v1/original.pdf', :'e2'));
do $$ begin
  if pg_temp.valor(null, 'select string_agg(name, '','' order by name) from storage.objects where bucket_id = ''padroes''')
     <> format('etiquetas/%s/v2/img1.png,fotos/%s/v2/1.jpg', pg_temp.id('e1'), pg_temp.id('f1')) then raise exception 'FALHA 5a: sem login ve %', pg_temp.valor(null, 'select string_agg(name, '','') from storage.objects where bucket_id = ''padroes'''); end if;
  if pg_temp.valor('c3', 'select count(*) from storage.objects where bucket_id = ''padroes''') <> '5' then raise exception 'FALHA 5b: gestor ve tudo'; end if;
  if pg_temp.valor('c2', 'select count(*) from storage.objects where bucket_id = ''padroes'' and name like ''%original%''') <> '0' then raise exception 'FALHA 5c: original exposto'; end if;
  if pg_temp.exec(null, format('insert into storage.objects (bucket_id, name) values (''padroes'', ''fotos/%s/v9/1.jpg'')', pg_temp.id('f1'))) <> 'negado' then raise exception 'FALHA 5d: anonimo enviou'; end if;
  if pg_temp.exec('c2', format('insert into storage.objects (bucket_id, name) values (''padroes'', ''fotos/%s/v9/1.jpg'')', pg_temp.id('f1'))) <> 'negado' then raise exception 'FALHA 5e: sem permissao enviou'; end if;
  if pg_temp.exec('c3', format('insert into storage.objects (bucket_id, name) values (''padroes'', ''fotos/%s/v3/1.jpg'')', pg_temp.id('f1'))) <> 'ok' then raise exception 'FALHA 5f: autorizado nao enviou'; end if;
  if pg_temp.exec('c3', 'insert into storage.objects (bucket_id, name) values (''padroes'', ''qualquer/coisa.exe'')') <> 'negado' then raise exception 'FALHA 5g'; end if;
  if pg_temp.valor('c1', 'with d as (delete from storage.objects where bucket_id = ''padroes'' returning 1) select count(*) from d') <> '0' then raise exception 'FALHA 5h: apagou original'; end if;
  if pg_temp.valor('c1', 'with d as (update storage.objects set name = name || ''x'' where bucket_id = ''padroes'' returning 1) select count(*) from d') <> '0' then raise exception 'FALHA 5i: trocou arquivo'; end if;
  -- desativou: a imagem deixa de ser publica
  perform pg_temp.exec('c1', format('select definir_situacao_padrao(''foto'', %L, ''inativo'')', pg_temp.id('f1')));
  if pg_temp.valor(null, 'select count(*) from storage.objects where bucket_id = ''padroes'' and name like ''fotos/%''') <> '0' then raise exception 'FALHA 5j'; end if;
  perform pg_temp.exec('c1', format('select definir_situacao_padrao(''foto'', %L, ''ativo'')', pg_temp.id('f1')));
end $$;
\echo    OK
\echo 6. Contagem de uso: so de item ativo, sem dados de quem usou
do $$ begin
  perform pg_temp.exec(null, format('select registrar_uso_padrao(''foto'', %L, ''ver'')', pg_temp.id('f1')));
  perform pg_temp.exec(null, format('select registrar_uso_padrao(''foto'', %L, ''ver'')', pg_temp.id('f1')));
  perform pg_temp.exec(null, format('select registrar_uso_padrao(''etiqueta'', %L, ''imprimir'')', pg_temp.id('e2')));
  if (select sum(qtd) from padroes_uso) <> 2 then raise exception 'FALHA 6a'; end if;
  if pg_temp.valor(null, 'select count(*) from padroes_uso') <> 'negado' then raise exception 'FALHA 6b'; end if;
end $$;
\echo    OK

-- ---------------------------------------------------------------------
-- Liberacao da impressao: Centro de Montagem Sul (unidade 3), marco/2027
-- ---------------------------------------------------------------------
create temporary table t_s (k text primary key, id int);
insert into t_s select 'sup' || row_number() over (order by id), id from setores where unidade_id = 3 and ativo and classificacao = 'Áreas de Suporte' order by id;
insert into t_s select 'op' || row_number() over (order by id), id from setores where unidade_id = 3 and ativo and classificacao = 'Áreas Operacionais' order by id limit 2;
create or replace function pg_temp.s(k text) returns int language sql security definer as $$ select id from pg_temp.t_s where t_s.k = $1 $$;
create or replace function pg_temp.aud(p_setor int, p_tipo text, p_nc int default 1) returns uuid language plpgsql security definer as $$
declare v uuid := gen_random_uuid(); s public.setores; v_c int; v_nc int; v_na int; begin
  select * into s from public.setores where id = p_setor;
  perform public.garantir_competencia(s.unidade_id, date '2027-03-01');
  insert into public.auditorias (id, unidade_id, setor_id, checklist, tipo_auditoria, usuario_id, auditor_id, responsavel,
    data_auditoria, competencia, qtd_conforme, qtd_nao_conforme, qtd_na, nota, nota_final, observacoes)
  values (v, s.unidade_id, s.id, s.checklist, p_tipo, '00000000-0000-0000-0000-0000000000c5',
          (select id from public.auditores where nome = 'Auditor Sul'), 'Auditor Sul', date '2027-03-10', date '2027-03-01', 0, 0, 0, null, null, 'Observacao geral confidencial');
  insert into public.respostas (auditoria_id, pergunta_id, resultado, observacao)
  select v, p.id, case when rn <= p_nc then 'NC' else 'C' end, case when rn <= p_nc then 'Observacao do item confidencial' end
  from (select p.*, row_number() over (order by p.ordem) rn from public.perguntas p where p.checklist = s.checklist and p.ativo) p;
  select count(*) filter (where resultado = 'C'), count(*) filter (where resultado = 'NC'), count(*) filter (where resultado = 'NA')
    into v_c, v_nc, v_na from public.respostas where auditoria_id = v;
  update public.auditorias set qtd_conforme = v_c, qtd_nao_conforme = v_nc, qtd_na = v_na,
         nota = round(v_c::numeric / nullif(v_c + v_nc, 0) * 10, 3), nota_final = round(v_c::numeric / nullif(v_c + v_nc, 0) * 10, 3) where id = v;
  return v; end $$;
create or replace function pg_temp.lib() returns text language sql security definer as $$
  select format('%s/%s oficiais:%s auto:%s pub:%s lib:%s', concluidas, previstas, faltam_oficiais, faltam_autoauditorias, resultados_publicados, liberado)
  from public.liberacao_impressao(3::smallint, date '2027-03-01') $$;
select garantir_competencia(3::smallint, date '2027-03-01');
-- programadas: 2 operacionais e a 1a area de suporte
insert into cronograma (unidade_id, competencia, setor_id, classificacao, data_programada, auditor_id)
select 3, date '2027-03-01', s.id, s.classificacao, date '2027-03-10', (select id from auditores where nome = 'Auditor Sul')
from setores s where s.id in (pg_temp.s('op1'), pg_temp.s('op2'), pg_temp.s('sup1'));
create temporary table t_a (k text primary key, id uuid);

\echo 7. Liberacao: previstas = programadas + autoauditorias obrigatorias das areas de suporte
do $$ declare n_sup int := (select count(*) from pg_temp.t_s where k like 'sup%'); begin
  if pg_temp.lib() <> format('0/%s oficiais:3 auto:%s pub:f lib:f', 2 + n_sup, n_sup - 1) then raise exception 'FALHA 7a: %', pg_temp.lib(); end if;
  insert into pg_temp.t_a values ('op1', pg_temp.aud(pg_temp.s('op1'), 'Auditoria do Mês')), ('op2', pg_temp.aud(pg_temp.s('op2'), 'Auditoria do Mês'));
  -- a autoauditoria NAO substitui a auditoria oficial programada
  insert into pg_temp.t_a values ('sup1auto', pg_temp.aud(pg_temp.s('sup1'), 'Auto Auditoria'));
  if pg_temp.lib() not like format('2/%s oficiais:1 %%', 2 + n_sup) then raise exception 'FALHA 7b: %', pg_temp.lib(); end if;
  -- areas de suporte nao programadas: autoauditoria atende
  for i in 2 .. n_sup loop insert into pg_temp.t_a values ('sup' || i, pg_temp.aud(pg_temp.s('sup' || i), 'Auto Auditoria')); end loop;
  if pg_temp.lib() <> format('%s/%s oficiais:1 auto:0 pub:f lib:f', 1 + n_sup, 2 + n_sup) then raise exception 'FALHA 7c: %', pg_temp.lib(); end if;
  insert into pg_temp.t_a values ('sup1', pg_temp.aud(pg_temp.s('sup1'), 'Auditoria do Mês'));
  if pg_temp.lib() <> format('%s/%s oficiais:0 auto:0 pub:f lib:f', 2 + n_sup, 2 + n_sup) then raise exception 'FALHA 7d: %', pg_temp.lib(); end if;
end $$;
\echo    OK
\echo 8. Liberacao exige o resultado do mes liberado pela administracao; cancelada nao conta
do $$ begin
  update competencias set resultados_publicados = true where unidade_id = 3 and competencia = date '2027-03-01';
  if pg_temp.lib() not like '% pub:t lib:t' then raise exception 'FALHA 8a: %', pg_temp.lib(); end if;
  update auditorias set cancelada_em = now(), cancelada_por = 'teste', motivo_cancelamento = 'teste' where id = (select id from pg_temp.t_a where k = 'op2');
  if pg_temp.lib() not like '% oficiais:1 % lib:f' then raise exception 'FALHA 8b: cancelada contou: %', pg_temp.lib(); end if;
  -- cronograma cancelado deixa de ser previsto
  update cronograma set status = 'cancelada' where setor_id = pg_temp.s('op2') and competencia = date '2027-03-01';
  if pg_temp.lib() not like '% lib:t' then raise exception 'FALHA 8c: %', pg_temp.lib(); end if;
  if pg_temp.valor(null, 'select count(*) from publico_liberacao_impressao(2027, 3::smallint, date ''2027-03-01'') where liberado') <> '1' then raise exception 'FALHA 8d'; end if;
  if pg_temp.valor(null, 'select bool_or(liberado)::text from publico_liberacao_impressao(2027, 1::smallint, null)') is distinct from null
     and pg_temp.valor(null, 'select bool_or(liberado)::text from publico_liberacao_impressao(2027, 1::smallint, null)') <> 'false' then raise exception 'FALHA 8e'; end if;
  -- as regras de fechamento nao mudaram: o mes continua aberto
  if (select status from competencias where unidade_id = 3 and competencia = date '2027-03-01') = 'fechada' then raise exception 'FALHA 8f'; end if;
end $$;
\echo    OK
\echo 9. Documento da auditoria: sem login sem nomes e sem observacoes; com permissao completo; bloqueado sem liberacao
do $$ declare d jsonb; v_aud text := (select id::text from pg_temp.t_a where k = 'op1'); begin
  d := pg_temp.valor(null, format('select publico_documento_auditoria(%L)::text', v_aud))::jsonb;
  if (d ->> 'completo')::boolean or d ->> 'pessoa' is not null or d ->> 'observacoes' is not null then raise exception 'FALHA 9a: dados pessoais sem login'; end if;
  if exists (select 1 from jsonb_array_elements(d -> 'itens') i where i ->> 'observacao' is not null) then raise exception 'FALHA 9b: observacao do item sem login'; end if;
  if jsonb_array_length(d -> 'itens') <> (select count(*) from respostas where auditoria_id = v_aud::uuid) then raise exception 'FALHA 9c: faltam itens'; end if;
  if d ->> 'tipo' <> 'AUDITORIA OFICIAL DO MÊS' or (d ->> 'qtd_nao_conforme')::int <> 1 then raise exception 'FALHA 9d'; end if;
  if d ? 'imagens' or d::text like '%"caminho"%' or d::text like '%.jpg%' then raise exception 'FALHA 9e: fotografia no documento'; end if;
  d := pg_temp.valor('c4', format('select publico_documento_auditoria(%L)::text', v_aud))::jsonb;
  if not (d ->> 'completo')::boolean or d ->> 'pessoa' <> 'Auditor Sul' or d ->> 'observacoes' is null then raise exception 'FALHA 9f: completo com permissao'; end if;
  d := pg_temp.valor('c2', format('select publico_documento_auditoria(%L)::text', v_aud))::jsonb;
  if (d ->> 'completo')::boolean then raise exception 'FALHA 9g: completo sem permissao de consultar auditorias'; end if;
  d := pg_temp.valor(null, format('select publico_documento_auditoria(%L)::text', (select id from pg_temp.t_a where k = 'sup2')))::jsonb;
  if d ->> 'tipo' <> 'AUTOAUDITORIA' then raise exception 'FALHA 9h'; end if;
  -- cancelada nao gera documento
  if pg_temp.valor(null, format('select publico_documento_auditoria(%L)::text', (select id from pg_temp.t_a where k = 'op2'))) not like 'invalido:%' then raise exception 'FALHA 9i'; end if;
  -- mes nao liberado: bloqueado
  update competencias set resultados_publicados = false where unidade_id = 3 and competencia = date '2027-03-01';
  if pg_temp.valor(null, format('select publico_documento_auditoria(%L)::text', v_aud)) not like 'negado' then raise exception 'FALHA 9j: liberou sem concluir'; end if;
  update competencias set resultados_publicados = true where unidade_id = 3 and competencia = date '2027-03-01';
end $$;
\echo    OK
\echo 10. Historico publico: colunas anteriores iguais e o id da auditoria no fim
do $$ begin
  if (select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns where table_name = 'vw_publico_historico')
     <> 'unidade_id,unidade,setor_id,setor,classificacao,competencia,ano,mes,data_realizacao,identificacao,nota,nota_a_liberar,documento_id' then raise exception 'FALHA 10a'; end if;
  if pg_temp.valor(null, 'select count(*) from vw_publico_historico where competencia = ''2027-03-01''') <> (select count(*)::text from auditorias where competencia = '2027-03-01' and cancelada_em is null) then raise exception 'FALHA 10b'; end if;
end $$;
\echo    OK
do $$ begin if public.versao_banco() <> '1.10.0' then raise exception 'FALHA: versao'; end if; end $$;
\echo TODOS OS TESTES DA V1.10 PASSARAM
