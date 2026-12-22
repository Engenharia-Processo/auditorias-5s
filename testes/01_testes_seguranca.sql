-- Testes de regras de negocio e seguranca (plataforma de gestao).
-- Rodar como "dono" depois das migrations + seed. Cada bloco falha se algo estiver errado.
\set ON_ERROR_STOP 1

-- ---------------------------------------------------------------------
-- Usuarios de teste (o que a Edge Function gerenciar-usuario faz)
-- ---------------------------------------------------------------------
\i testes/apoio_usuarios.sql
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000e', 'semcadastro@gmail.com');
select pg_temp.cadastrar('00000000-0000-0000-0000-00000000000a', 'Admin Geral', 'admin', null, 'admin');
select pg_temp.cadastrar('00000000-0000-0000-0000-00000000000b', 'Joao Silva', 'joao1234', null, 'auditor');
select pg_temp.cadastrar('00000000-0000-0000-0000-00000000000c', 'Leitor Fabril', null, 'leitor@hennings.com.br', 'leitor');
select pg_temp.cadastrar('00000000-0000-0000-0000-00000000000d', 'Consulta Geral', 'consulta', null, 'consulta');
select pg_temp.cadastrar('00000000-0000-0000-0000-000000000001', 'Admin Matriz', 'local1111', null, 'admin_local');
select pg_temp.cadastrar('00000000-0000-0000-0000-000000000002', 'Pedro Fabril', 'pedro2222', null, 'auditor');
insert into usuarios_unidades values
 ('00000000-0000-0000-0000-00000000000b', 1), ('00000000-0000-0000-0000-00000000000c', 2),
 ('00000000-0000-0000-0000-000000000001', 1), ('00000000-0000-0000-0000-000000000002', 2);
insert into auditores (nome, usuario_id) values
 ('Joao Silva', '00000000-0000-0000-0000-00000000000b'), ('Pedro Fabril', '00000000-0000-0000-0000-000000000002'),
 ('Admin Matriz', '00000000-0000-0000-0000-000000000001');
insert into auditores_unidades select a.id, 1 from auditores a where a.nome in ('Joao Silva', 'Admin Matriz');
insert into auditores_unidades select a.id, 2 from auditores a where a.nome = 'Pedro Fabril';

-- Setores de teste na Matriz (unidade 1) e na Unidade Fabril (2)
select id as s_ti   from setores where unidade_id = 1 and nome = 'TI' \gset
select id as s_bf   from setores where unidade_id = 1 and nome = 'Banheiro Feminino 1º Andar' \gset
select id as s_bm   from setores where unidade_id = 1 and nome = 'Banheiro Masculino 1º Andar' \gset
select id as s_copa from setores where unidade_id = 1 and classificacao = 'Áreas Comuns' and checklist = 'copas_refeitorios_e_descanso' order by id limit 1 \gset
select id as s_op   from setores where unidade_id = 1 and classificacao = 'Áreas Operacionais' order by id limit 1 \gset
select id as s_fab  from setores where unidade_id = 2 and classificacao = 'Áreas Operacionais' order by id limit 1 \gset
select id as s_fabc from setores where unidade_id = 2 and classificacao = 'Áreas Comuns' order by id limit 1 \gset
select set_config('t.ti', :'s_ti', false), set_config('t.bf', :'s_bf', false), set_config('t.bm', :'s_bm', false),
       set_config('t.copa', :'s_copa', false), set_config('t.op', :'s_op', false),
       set_config('t.fab', :'s_fab', false), set_config('t.fabc', :'s_fabc', false);

create or replace function pg_temp.como(p_id text) returns void language plpgsql security definer as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, false);
end $$;
grant execute on function pg_temp.como(text) to authenticated, anon;
create or replace function pg_temp.s(n text) returns int language sql as $$ select current_setting('t.' || n)::int $$;
grant execute on function pg_temp.s(text) to authenticated, anon;
create or replace function pg_temp.mes() returns date language sql as $$ select date_trunc('month', now() at time zone 'America/Sao_Paulo')::date $$;
grant execute on function pg_temp.mes() to authenticated, anon;

-- Monta uma auditoria: p_nc primeiras = NC (com observacao), depois p_na = NA
create or replace function pg_temp.montar(p_id uuid, p_setor int, p_nc int default 0, p_na int default 0,
                                          p_tipo text default 'Auditoria do Mês', p_crono int default null)
returns jsonb language sql security definer as $$
  select jsonb_build_object(
    'id', p_id, 'unidade_id', s.unidade_id, 'setor_id', s.id, 'cronograma_id', p_crono,
    'tipo_auditoria', p_tipo, 'responsavel', 'Responsavel Teste',
    'respostas', jsonb_agg(jsonb_build_object(
        'pergunta_id', p.id,
        'resultado', case when p.ordem <= p_nc then 'NC' when p.ordem <= p_nc + p_na then 'NA' else 'C' end,
        'observacao', case when p.ordem <= p_nc then 'sujo' end,
        'imagens', '[]'::jsonb) order by p.ordem))
  from public.setores s join public.perguntas p on p.checklist = s.checklist and p.ativo
  where s.id = p_setor group by s.id, s.unidade_id
$$;
grant execute on function pg_temp.montar(uuid, int, int, int, text, int) to authenticated;

-- Nota final de uma auditoria (leitura direta, como dono)
create or replace function pg_temp.nf(p uuid) returns numeric language sql security definer as $$ select nota_final from public.auditorias where id = p $$;
create or replace function pg_temp.pen(p uuid) returns numeric language sql security definer as $$ select penalizacao from public.auditorias where id = p $$;
grant execute on function pg_temp.nf(uuid), pg_temp.pen(uuid) to authenticated, anon;

set role authenticated;

-- 1) Sem cadastro nao ve nada
select pg_temp.como('00000000-0000-0000-0000-00000000000e');
do $$ begin
  if (select count(*) from unidades) + (select count(*) from vw_auditorias) + (select count(*) from cronograma) <> 0
    then raise exception 'FALHA 1: usuario sem cadastro enxergou dados'; end if;
end $$;

-- 2) CRONOGRAMA: admin local agenda na sua unidade; nao agenda em outra
select pg_temp.como('00000000-0000-0000-0000-000000000001');
insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id, tipo_auditoria)
select 1, pg_temp.mes(), x, pg_temp.mes() + 4, (select id from auditores where nome = 'Joao Silva'), 'Auditoria do Mês'
from unnest(array[pg_temp.s('ti'), pg_temp.s('bf'), pg_temp.s('bm'), pg_temp.s('op'), pg_temp.s('copa')]) x;
do $$ begin
  if (select count(*) from vw_cronograma where unidade_id = 1) <> 5 then raise exception 'FALHA 2a'; end if;
  if (select classificacao from cronograma where setor_id = pg_temp.s('bf')) <> 'Áreas Comuns' then raise exception 'FALHA 2b: classificacao'; end if;
  begin
    insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id)
    values (2, pg_temp.mes(), pg_temp.s('fab'), pg_temp.mes() + 3, (select id from auditores where nome = 'Pedro Fabril'));
    raise exception 'FALHA 2c: admin local agendou em outra unidade';
  exception when insufficient_privilege then null; end;
  begin  -- auditor de outra unidade nao pode ser escalado
    insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id)
    values (1, (pg_temp.mes() + interval '1 month')::date, pg_temp.s('ti'), (pg_temp.mes() + interval '1 month')::date + 2, (select id from auditores where nome = 'Pedro Fabril'));
    raise exception 'FALHA 2d: auditor nao autorizado';
  exception when check_violation then null; end;
end $$;
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id)
values (2, pg_temp.mes(), pg_temp.s('fab'), pg_temp.mes() + 3, (select id from auditores where nome = 'Pedro Fabril')),
       (2, pg_temp.mes(), pg_temp.s('fabc'), pg_temp.mes() + 3, (select id from auditores where nome = 'Pedro Fabril'));

-- 3) Auditor registra a partir do agendamento: vinculo automatico e status realizada
select pg_temp.como('00000000-0000-0000-0000-00000000000b');
do $$ declare r record; c int; begin
  select id into c from cronograma where setor_id = pg_temp.s('ti') and competencia = pg_temp.mes();
  perform iniciar_agendamento(c);
  if (select situacao from vw_cronograma where id = c) <> 'Em andamento' then raise exception 'FALHA 3a'; end if;
  select * into r from registrar_auditoria(pg_temp.montar('11111111-1111-1111-1111-111111111111', pg_temp.s('ti'), 0, 0, 'Auditoria do Mês', c));
  if r.nota <> 10 or r.nota_final <> 10 or r.auditor <> 'Joao Silva' then raise exception 'FALHA 3b %', row_to_json(r); end if;
  if (select status from cronograma where id = c) <> 'realizada'
     or (select auditoria_id from cronograma where id = c) <> '11111111-1111-1111-1111-111111111111'
    then raise exception 'FALHA 3c: cronograma nao vinculado'; end if;
end $$;

-- 4) PENALIZACAO COLETIVA: area comum < 8 -> TODAS as demais areas da unidade -1
do $$ begin
  -- Banheiro Feminino (26 perguntas): 7 NC -> 19/26 = 7,308 (sem informar cronograma: vincula sozinho)
  perform registrar_auditoria(pg_temp.montar('22222222-2222-2222-2222-222222222222', pg_temp.s('bf'), 7));
  if pg_temp.nf('22222222-2222-2222-2222-222222222222') <> 7.308 then raise exception 'FALHA 4a: a area que causou foi penalizada'; end if;
  if pg_temp.nf('11111111-1111-1111-1111-111111111111') <> 9 then raise exception 'FALHA 4b: TI nao penalizado'; end if;
  if (select status from cronograma where setor_id = pg_temp.s('bf') and competencia = pg_temp.mes()) <> 'realizada'
    then raise exception 'FALHA 4c: vinculo automatico'; end if;
end $$;

-- 5) Segunda area comum < 8: penalizacao NAO se multiplica
do $$ begin
  perform registrar_auditoria(pg_temp.montar('33333333-3333-3333-3333-333333333333', pg_temp.s('bm'), 10));
  if pg_temp.pen('11111111-1111-1111-1111-111111111111') <> 1 then raise exception 'FALHA 5a: multiplicou'; end if;
  if pg_temp.pen('33333333-3333-3333-3333-333333333333') <> 0 then raise exception 'FALHA 5b: causa penalizada'; end if;
end $$;

-- 6) Area operacional e area comum com nota boa, auditadas depois, ja nascem com -1
do $$ declare r record; begin
  select * into r from registrar_auditoria(pg_temp.montar('44444444-4444-4444-4444-444444444444', pg_temp.s('op')));
  if r.nota <> 10 or r.penalizacao <> 1 or r.nota_final <> 9 then raise exception 'FALHA 6a %', row_to_json(r); end if;
  perform registrar_auditoria(pg_temp.montar('55555555-5555-5555-5555-555555555555', pg_temp.s('copa')));
  if pg_temp.nf('55555555-5555-5555-5555-555555555555') <> 9 then raise exception 'FALHA 6b: demais areas comuns'; end if;
end $$;

-- 7) Auto Auditoria nao entra na regra
do $$ declare r record; begin
  select * into r from registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.s('ti'), 0, 0, 'Auto Auditoria'));
  if r.penalizacao <> 0 then raise exception 'FALHA 7'; end if;
end $$;

-- 8) Outra unidade nao e penalizada pela Matriz
select pg_temp.como('00000000-0000-0000-0000-000000000002');
do $$ begin
  perform registrar_auditoria(pg_temp.montar('66666666-6666-6666-6666-666666666666', pg_temp.s('fab')));
  if pg_temp.nf('66666666-6666-6666-6666-666666666666') <> 10 then raise exception 'FALHA 8: Fabril penalizada pela Matriz'; end if;
  begin perform registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.s('ti')));
    raise exception 'FALHA 8b: auditou outra unidade'; exception when insufficient_privilege then null; end;
end $$;

-- 9) Fotos: limite de 20 por pergunta
select pg_temp.como('00000000-0000-0000-0000-00000000000b');
do $$ declare d jsonb; v uuid := gen_random_uuid(); pid int; fotos jsonb := '[]'; i int; c text; begin
  d := pg_temp.montar(v, pg_temp.s('ti'), 0, 0, 'Auto Auditoria');
  pid := (d #>> '{respostas,0,pergunta_id}')::int;
  for i in 1..21 loop
    c := '1/' || v || '/' || pid || '/' || gen_random_uuid() || '.jpg';
    insert into storage.objects (bucket_id, name) values ('fotos', c);
    fotos := fotos || jsonb_build_object('caminho', c, 'nome_arquivo', 'IMG_' || i || '.jpg');
  end loop;
  begin perform registrar_auditoria(jsonb_set(d, '{respostas,0,imagens}', fotos)); raise exception 'FALHA 9a';
  exception when invalid_parameter_value then null; end;
  perform registrar_auditoria(jsonb_set(d, '{respostas,0,imagens}', fotos - 20));
  if (select count(*) from imagens where auditoria_id = v) <> 20 then raise exception 'FALHA 9b'; end if;
end $$;

-- 10) Segregacao: admin local e leitor so veem a propria unidade
select pg_temp.como('00000000-0000-0000-0000-000000000001');
do $$ begin
  if exists (select 1 from vw_auditorias where unidade_id <> 1) or (select count(*) from vw_auditorias) = 0 then raise exception 'FALHA 10a'; end if;
  if exists (select 1 from vw_cronograma where unidade_id <> 1) then raise exception 'FALHA 10b'; end if;
  begin perform fechar_competencia(2::smallint, pg_temp.mes(), true); raise exception 'FALHA 10c: fechou outra unidade';
  exception when insufficient_privilege then null; end;
  -- v1.4: gerenciar usuarios e exclusivo do administrador principal (sem permissao concedida)
  begin perform admin_salvar_usuario('00000000-0000-0000-0000-00000000000b', 'Joao', 'analista', true, false, '{1}', null, null, null, '[]');
    raise exception 'FALHA 10d: admin local alterou usuario sem autorizacao'; exception when insufficient_privilege then null; end;
  begin perform 1 from admin_listar_usuarios(); raise exception 'FALHA 10e: admin local listou usuarios sem autorizacao';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.como('00000000-0000-0000-0000-00000000000c');
do $$ begin
  if exists (select 1 from vw_auditorias where unidade_id <> 2) then raise exception 'FALHA 10f'; end if;
end $$;

-- 10g) v1.4: Gestao sem "Detalhes e fotos" (antigo perfil Consulta): ve os indicadores, nao ve respostas nem fotos
select pg_temp.como('00000000-0000-0000-0000-00000000000d');
do $$ begin
  if (select count(*) from vw_auditorias) = 0 then raise exception 'FALHA 10g: consulta sem indicadores'; end if;
  if (select count(*) from respostas) + (select count(*) from imagens) + (select count(*) from storage.objects) <> 0 then
    raise exception 'FALHA 10h: consulta viu respostas ou fotos'; end if;
end $$;
select pg_temp.como('00000000-0000-0000-0000-00000000000c');
do $$ begin
  if (select count(*) from respostas) = 0 then raise exception 'FALHA 10i: leitor com detalhes nao viu respostas'; end if;
end $$;

-- 11) Relatorio de penalizacao: causas, unidade impactada, areas penalizadas com nota original e final
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
do $$ begin
  if (select count(*) from vw_penalizacao_ocorrencias where unidade_id = 1) <> 2 then raise exception 'FALHA 11a: causas'; end if;
  if (select count(*) from vw_penalizacoes where unidade_id = 1) <> 3 then raise exception 'FALHA 11b: penalizadas %', (select count(*) from vw_penalizacoes where unidade_id = 1); end if;
  if (select causas from vw_penalizacoes where auditoria_id = '11111111-1111-1111-1111-111111111111') not like '%Banheiro Feminino%'
    then raise exception 'FALHA 11c'; end if;
  if (select nota_original from vw_penalizacoes where auditoria_id = '11111111-1111-1111-1111-111111111111') <> 10 then raise exception 'FALHA 11d'; end if;
end $$;

-- 12) Cancelamento (mes aberto) recalcula: tirando o Banheiro Masculino, a penalizacao continua 1
select pg_temp.como('00000000-0000-0000-0000-000000000001');
do $$ begin
  perform cancelar_auditoria('33333333-3333-3333-3333-333333333333', 'Lancada errada');
  if pg_temp.pen('11111111-1111-1111-1111-111111111111') <> 1 then raise exception 'FALHA 12a'; end if;
  if (select status from cronograma where setor_id = pg_temp.s('bm') and competencia = pg_temp.mes()) <> 'agendada'
    then raise exception 'FALHA 12b: agendamento nao liberado'; end if;
end $$;

-- 13) FECHAMENTO: congela; nada entra nem muda depois; parametro novo nao altera mes fechado
do $$ begin
  perform fechar_competencia(1::smallint, pg_temp.mes(), true);
  begin perform registrar_auditoria(pg_temp.montar(gen_random_uuid(), pg_temp.s('bm')));
    raise exception 'FALHA 13a: registrou em mes fechado'; exception when insufficient_privilege or invalid_parameter_value then null; end;
  begin perform cancelar_auditoria('44444444-4444-4444-4444-444444444444', 'teste fechado');
    raise exception 'FALHA 13b: cancelou em mes fechado'; exception when invalid_parameter_value then null; end;
  update parametros_penalizacao set pontos = 2 where unidade_id = 1 and ativo;
  if pg_temp.nf('11111111-1111-1111-1111-111111111111') <> 9 then raise exception 'FALHA 13c: mes fechado foi recalculado'; end if;
  begin perform reabrir_competencia(1::smallint, pg_temp.mes(), 'Correcao'); raise exception 'FALHA 13d: admin local reabriu';
  exception when insufficient_privilege then null; end;
end $$;

-- 14) PAINEL PUBLICO (anonimo): andamento e notas so de meses publicados; nada pessoal
reset role;
set role anon;
do $$ begin
  if (select count(*) from vw_publico_setores where unidade_id = 1 and status = 'Concluído') <> 4 then raise exception 'FALHA 14a'; end if;
  if (select nota_final from vw_publico_setores where unidade_id = 1 and setor_id = pg_temp.s('ti')) <> 9 then raise exception 'FALHA 14b'; end if;
  if (select status from vw_publico_setores where unidade_id = 1 and setor_id = pg_temp.s('bm')) <> 'Agendado' then raise exception 'FALHA 14c'; end if;
  if (select nota from vw_publico_setores where unidade_id = 2 and setor_id = pg_temp.s('fab')) is not null
    then raise exception 'FALHA 14d: mostrou nota de mes nao publicado'; end if;
  if (select status from vw_publico_setores where unidade_id = 2 and setor_id = pg_temp.s('fab')) <> 'Concluído' then raise exception 'FALHA 14e'; end if;
  if exists (select 1 from information_schema.columns where table_name = 'vw_publico_setores'
             and column_name ~ '(auditor|responsavel|observ|email|foto|caminho|usuario)') then raise exception 'FALHA 14f: dado pessoal'; end if;
  begin perform 1 from auditorias; raise exception 'FALHA 14g'; exception when insufficient_privilege then null; end;
  begin perform 1 from vw_auditorias; raise exception 'FALHA 14h'; exception when insufficient_privilege then null; end;
  begin perform 1 from cronograma; raise exception 'FALHA 14i'; exception when insufficient_privilege then null; end;
  begin perform registrar_auditoria('{}'); raise exception 'FALHA 14j'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set role authenticated;

-- 15) Reabertura (admin geral) aplica o parametro vigente (2 pontos)
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
do $$ begin
  perform reabrir_competencia(1::smallint, pg_temp.mes(), 'Ajuste de parametro aprovado');
  if pg_temp.nf('11111111-1111-1111-1111-111111111111') <> 8 then raise exception 'FALHA 15'; end if;
end $$;

-- 16) Troca de auditor mes a mes nao altera o historico; agendamento realizado nao muda
do $$ declare c_ant int; begin
  select id into c_ant from cronograma where setor_id = pg_temp.s('ti') and competencia = pg_temp.mes();
  insert into cronograma (unidade_id, competencia, setor_id, data_programada, auditor_id)
  values (1, (pg_temp.mes() + interval '1 month')::date, pg_temp.s('ti'), (pg_temp.mes() + interval '1 month')::date + 9, (select id from auditores where nome = 'Admin Matriz'));
  if (select a.nome from cronograma c join auditores a on a.id = c.auditor_id where c.id = c_ant) <> 'Joao Silva' then raise exception 'FALHA 16a'; end if;
  begin update cronograma set auditor_id = (select id from auditores where nome = 'Admin Matriz') where id = c_ant;
    raise exception 'FALHA 16b: alterou agendamento realizado'; exception when check_violation then null; end;
  update cronograma set observacoes = 'ok' where id = c_ant;
end $$;

-- 17) Classificacao vira area comum automaticamente; parametro por unidade nova
do $$ declare u smallint; begin
  insert into unidades (codigo, nome) values ('FILIAL_SP', 'Filial SP') returning id into u;
  if (select count(*) from parametros_penalizacao where unidade_id = u and ativo) <> 1 then raise exception 'FALHA 17a'; end if;
  insert into setores (unidade_id, nome, checklist, classificacao) values (u, 'Copa SP', 'copas_refeitorios_e_descanso', 'Áreas Comuns');
  if not exists (select 1 from areas_comuns ac join setores s on s.id = ac.setor_id where s.nome = 'Copa SP' and ac.ativo) then raise exception 'FALHA 17b'; end if;
  update setores set classificacao = 'Áreas de Suporte' where nome = 'Copa SP';
  if exists (select 1 from areas_comuns ac join setores s on s.id = ac.setor_id where s.nome = 'Copa SP' and ac.ativo) then raise exception 'FALHA 17c'; end if;
end $$;

-- 18) Pergunta usada nao pode ser editada; registro de acoes so para administradores
do $$ declare v int; begin
  select pergunta_id into v from respostas limit 1;
  begin update perguntas set texto = texto || ' (editado)' where id = v; raise exception 'FALHA 18a';
  exception when check_violation then null; end;
  if (select count(*) from registro_acoes where acao in ('fechou o mes', 'reabriu o mes', 'registrou auditoria')) < 8 then raise exception 'FALHA 18b'; end if;
end $$;
select pg_temp.como('00000000-0000-0000-0000-00000000000b');
do $$ begin
  if (select count(*) from registro_acoes) <> 0 then raise exception 'FALHA 18c'; end if;
  begin update auditorias set nota_final = 10; raise exception 'FALHA 18d'; exception when insufficient_privilege then null; end;
end $$;

-- 19) Usuario desativado perde o acesso na hora (v1.4: o administrador principal desativa)
select pg_temp.como('00000000-0000-0000-0000-00000000000a');
select admin_salvar_usuario('00000000-0000-0000-0000-00000000000b', 'Joao Silva', 'auditor', false, false, '{1}', (select id from auditores where nome = 'Joao Silva'),
  1::smallint, (select id from setores where unidade_id = 1 order by id limit 1),
  '[{"permissao": "gestao", "nivel": "visualizar"}, {"permissao": "relatorios", "nivel": "visualizar"}, {"permissao": "auditorias", "nivel": "cadastrar"}]');
select pg_temp.como('00000000-0000-0000-0000-00000000000b');
do $$ begin
  if (select count(*) from vw_auditorias) + (select count(*) from unidades) <> 0 then raise exception 'FALHA 19'; end if;
end $$;

reset role;

-- 20) Arquitetura modular: nada fora do modulo de compatibilidade depende do provedor
do $$ begin
  if exists (select 1 from vw_dependencias_provedor where not modulo_compatibilidade) then
    raise exception 'FALHA 20: dependencia do provedor fora do modulo: %',
      (select string_agg(nome, ', ') from vw_dependencias_provedor where not modulo_compatibilidade);
  end if;
end $$;

do $$ begin
  if has_function_privilege('authenticated', 'public.ultimo_acesso_usuario(uuid)', 'execute')
     or has_function_privilege('authenticated', 'public.arquivo_existe(text)', 'execute') then
    raise exception 'FALHA 20b: funcao interna do modulo de compatibilidade exposta';
  end if;
end $$;

-- 21) BACKUP: so o administrador geral consulta e configura; ninguem grava o historico pelo app
insert into historico_backups (execucao_id, tipo, provedor_origem, competencia, status, concluido_em, nome_arquivo)
values (gen_random_uuid(), 'banco_dump', 'teste', '2026-11-01', 'concluido', now(), 'x.dump');
set role authenticated;
select pg_temp.como('00000000-0000-0000-0000-000000000001');  -- admin da unidade
do $$ begin
  if (select count(*) from historico_backups) + (select count(*) from configuracao_backup) + (select count(*) from vw_backup_situacao) <> 0 then raise exception 'FALHA 21a'; end if;
  begin perform salvar_configuracao_backup(true, 5::smallint, 2::smallint, 3::smallint, null, null); raise exception 'FALHA 21b';
  exception when insufficient_privilege then null; end;
  begin perform solicitar_backup(); raise exception 'FALHA 21c'; exception when insufficient_privilege then null; end;
  begin perform * from backup_devido(); raise exception 'FALHA 21d'; exception when insufficient_privilege then null; end;
end $$;
select pg_temp.como('00000000-0000-0000-0000-00000000000a');  -- admin geral
do $$ begin
  if (select count(*) from historico_backups) <> 1 or (select count(*) from vw_backup_situacao) <> 1 then raise exception 'FALHA 21e'; end if;
  perform salvar_configuracao_backup(true, 5::smallint, 2::smallint, 4::smallint, 'TI', 'Servidor X');
  perform solicitar_backup();
  begin insert into historico_backups (execucao_id, tipo, provedor_origem, competencia) values (gen_random_uuid(), 'banco_dump', 'x', '2026-11-01');
    raise exception 'FALHA 21f'; exception when insufficient_privilege then null; end;
  begin update historico_backups set status = 'concluido'; raise exception 'FALHA 21g'; exception when insufficient_privilege then null; end;
  begin perform salvar_configuracao_backup(true, 31::smallint, 2::smallint, 3::smallint, null, null); raise exception 'FALHA 21h';
  exception when check_violation then null; end;
end $$;
reset role;
do $$ begin
  if (select dia_do_mes from configuracao_backup) <> 5 or (select solicitado_em from configuracao_backup) is null then raise exception 'FALHA 21i'; end if;
  if not exists (select 1 from registro_acoes where acao = 'alterou agendamento do backup') then raise exception 'FALHA 21j'; end if;
  begin insert into historico_backups (execucao_id, tipo, provedor_origem, competencia, status) values (gen_random_uuid(), 'banco_dump', 'x', '2026-11-01', 'concluido');
    raise exception 'FALHA 21k'; exception when check_violation then null; end;   -- concluido sem data de conclusao
end $$;
update configuracao_backup set dia_do_mes = 1, hora = 3, max_tentativas = 3, solicitado_em = null, responsaveis = null, destino_descricao = null;
delete from historico_backups;

select 'TODOS OS TESTES PASSARAM' as resultado;
