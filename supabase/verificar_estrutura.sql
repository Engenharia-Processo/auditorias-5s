-- =====================================================================
-- VERIFICACAO DA ESTRUTURA DO BANCO (somente leitura, nao altera nada)
-- Cole no SQL Editor do Supabase e execute. Resultado: uma linha por item,
-- com o esperado, o encontrado e o status (OK / FALTA / ATENCAO).
-- =====================================================================
with
tabelas_esperadas(tabela) as (values ('unidades'), ('setores'), ('areas_comuns'), ('parametros_penalizacao'), ('auditores'),
  ('auditores_unidades'), ('usuarios'), ('usuarios_unidades'), ('perguntas'), ('cronograma'), ('competencias'), ('auditorias'),
  ('respostas'), ('imagens'), ('penalizacao_ocorrencias'), ('penalizacoes'), ('registro_acoes'),
  ('configuracao_backup'), ('historico_backups')),

colunas_esperadas(tabela, coluna) as (values
  ('unidades','id'),('unidades','codigo'),('unidades','nome'),('unidades','ativo'),('unidades','criado_em'),
  ('setores','id'),('setores','unidade_id'),('setores','codigo'),('setores','nome'),('setores','checklist'),
  ('setores','responsavel_padrao'),('setores','classificacao'),('setores','participa_penalizacao'),('setores','ativo'),('setores','criado_em'),
  ('areas_comuns','id'),('areas_comuns','setor_id'),('areas_comuns','unidade_id'),('areas_comuns','nota_minima'),
  ('areas_comuns','ativo'),('areas_comuns','criado_em'),('areas_comuns','desativado_em'),
  ('parametros_penalizacao','id'),('parametros_penalizacao','unidade_id'),('parametros_penalizacao','classificacao'),
  ('parametros_penalizacao','nota_minima'),('parametros_penalizacao','pontos'),('parametros_penalizacao','vigencia_inicio'),
  ('parametros_penalizacao','vigencia_fim'),('parametros_penalizacao','ativo'),('parametros_penalizacao','criado_em'),
  ('auditores_unidades','auditor_id'),('auditores_unidades','unidade_id'),
  ('competencias','id'),('competencias','unidade_id'),('competencias','competencia'),('competencias','status'),
  ('competencias','resultados_publicados'),('competencias','fechada_em'),('competencias','fechada_por'),('competencias','publicada_em'),
  ('cronograma','id'),('cronograma','unidade_id'),('cronograma','competencia'),('cronograma','ano'),('cronograma','mes'),
  ('cronograma','setor_id'),('cronograma','classificacao'),('cronograma','data_programada'),('cronograma','auditor_id'),
  ('cronograma','tipo_auditoria'),('cronograma','status'),('cronograma','data_realizacao'),('cronograma','auditoria_id'),
  ('cronograma','observacoes'),('cronograma','reagendamentos'),
  ('penalizacao_ocorrencias','id'),('penalizacao_ocorrencias','unidade_id'),('penalizacao_ocorrencias','competencia'),
  ('penalizacao_ocorrencias','parametro_id'),('penalizacao_ocorrencias','setor_id'),('penalizacao_ocorrencias','auditoria_id'),
  ('penalizacao_ocorrencias','nota'),('penalizacao_ocorrencias','nota_minima'),
  ('auditores','id'),('auditores','nome'),('auditores','usuario_id'),('auditores','ativo'),('auditores','criado_em'),
  ('usuarios','id'),('usuarios','nome'),('usuarios','login'),('usuarios','email'),('usuarios','perfil'),('usuarios','ativo'),
  ('usuarios','trocar_senha'),('usuarios','criado_em'),('usuarios','desativado_em'),
  ('usuarios_unidades','usuario_id'),('usuarios_unidades','unidade_id'),
  ('perguntas','id'),('perguntas','checklist'),('perguntas','checklist_nome'),('perguntas','secao'),('perguntas','ordem'),
  ('perguntas','texto'),('perguntas','instrucao'),('perguntas','versao'),('perguntas','ativo'),('perguntas','criado_em'),
  ('auditorias','id'),('auditorias','numero'),('auditorias','unidade_id'),('auditorias','setor_id'),('auditorias','checklist'),
  ('auditorias','tipo_auditoria'),('auditorias','auditor_id'),('auditorias','usuario_id'),('auditorias','responsavel'),
  ('auditorias','data_auditoria'),('auditorias','qtd_conforme'),('auditorias','qtd_nao_conforme'),('auditorias','qtd_na'),
  ('auditorias','nota'),('auditorias','penalizacao'),('auditorias','nota_final'),
  ('auditorias','competencia'),('auditorias','cronograma_id'),('auditorias','status'),('auditorias','observacoes'),('auditorias','criado_em'),
  ('auditorias','cancelada_em'),('auditorias','cancelada_por'),('auditorias','motivo_cancelamento'),
  ('respostas','auditoria_id'),('respostas','pergunta_id'),('respostas','resultado'),('respostas','observacao'),
  ('imagens','id'),('imagens','auditoria_id'),('imagens','pergunta_id'),('imagens','setor_id'),('imagens','usuario_id'),
  ('imagens','nome_arquivo'),('imagens','caminho'),('imagens','tamanho_bytes'),('imagens','legenda'),('imagens','criado_em'),
  ('penalizacoes','id'),('penalizacoes','auditoria_id'),('penalizacoes','unidade_id'),('penalizacoes','competencia'),
  ('penalizacoes','parametro_id'),('penalizacoes','pontos'),('penalizacoes','calculado_em'),
  ('registro_acoes','id'),('registro_acoes','usuario_id'),('registro_acoes','acao'),('registro_acoes','tabela'),
  ('registro_acoes','registro_id'),('registro_acoes','detalhes'),('registro_acoes','criado_em'),
  ('configuracao_backup','ativo'),('configuracao_backup','dia_do_mes'),('configuracao_backup','hora'),('configuracao_backup','solicitado_em'),
  ('historico_backups','id'),('historico_backups','execucao_id'),('historico_backups','executado_em'),('historico_backups','tipo'),
  ('historico_backups','provedor_origem'),('historico_backups','nome_arquivo'),('historico_backups','caminho'),('historico_backups','tamanho_bytes'),
  ('historico_backups','status'),('historico_backups','resultado_validacao'),('historico_backups','mensagem_erro')),

-- chaves estrangeiras esperadas: tabela, colunas, tabela referenciada, colunas referenciadas
fks_esperadas(tabela, colunas, ref_tabela, ref_colunas) as (values
  ('setores',                 'unidade_id',               'unidades',               'id'),
  ('areas_comuns',            'setor_id',                 'setores',                'id'),
  ('areas_comuns',            'unidade_id',               'unidades',               'id'),
  ('parametros_penalizacao',  'unidade_id',               'unidades',               'id'),
  ('auditores',               'usuario_id',               'usuarios',               'id'),
  ('auditores_unidades',      'auditor_id',               'auditores',              'id'),
  ('auditores_unidades',      'unidade_id',               'unidades',               'id'),
  ('usuarios',                'id',                       'auth.users',             'id'),
  ('usuarios_unidades',       'usuario_id',               'usuarios',               'id'),
  ('usuarios_unidades',       'unidade_id',               'unidades',               'id'),
  ('competencias',            'unidade_id',               'unidades',               'id'),
  ('cronograma',              'unidade_id',               'unidades',               'id'),
  ('cronograma',              'setor_id,unidade_id',      'setores',                'id,unidade_id'),
  ('cronograma',              'auditor_id',               'auditores',              'id'),
  ('cronograma',              'auditoria_id',             'auditorias',             'id'),
  ('auditorias',              'unidade_id',               'unidades',               'id'),
  ('auditorias',              'setor_id,unidade_id',      'setores',                'id,unidade_id'),
  ('auditorias',              'auditor_id',               'auditores',              'id'),
  ('auditorias',              'usuario_id',               'usuarios',               'id'),
  ('auditorias',              'cronograma_id',            'cronograma',             'id'),
  ('respostas',               'auditoria_id',             'auditorias',             'id'),
  ('respostas',               'pergunta_id',              'perguntas',              'id'),
  ('imagens',                 'auditoria_id,pergunta_id', 'respostas',              'auditoria_id,pergunta_id'),
  ('imagens',                 'auditoria_id,setor_id',    'auditorias',             'id,setor_id'),
  ('imagens',                 'usuario_id',               'usuarios',               'id'),
  ('penalizacao_ocorrencias', 'parametro_id',             'parametros_penalizacao', 'id'),
  ('penalizacao_ocorrencias', 'setor_id',                 'setores',                'id'),
  ('penalizacao_ocorrencias', 'auditoria_id',             'auditorias',             'id'),
  ('penalizacoes',            'auditoria_id',             'auditorias',             'id'),
  ('penalizacoes',            'parametro_id',             'parametros_penalizacao', 'id'),
  ('registro_acoes',          'usuario_id',               'usuarios',               'id'),
  ('configuracao_backup',     'solicitado_por',           'usuarios',               'id'),
  ('configuracao_backup',     'atualizado_por',           'usuarios',               'id')),

pks_esperadas(tabela, colunas) as (values
  ('unidades','id'), ('setores','id'), ('areas_comuns','id'), ('parametros_penalizacao','id'), ('auditores','id'),
  ('auditores_unidades','auditor_id,unidade_id'), ('usuarios','id'), ('usuarios_unidades','usuario_id,unidade_id'),
  ('perguntas','id'), ('cronograma','id'), ('competencias','id'), ('auditorias','id'), ('respostas','auditoria_id,pergunta_id'),
  ('imagens','id'), ('penalizacao_ocorrencias','id'), ('penalizacoes','id'), ('registro_acoes','id'),
  ('configuracao_backup','id'), ('historico_backups','id')),

funcoes_esperadas(funcao) as (values
  ('registrar_auditoria'), ('cancelar_auditoria'), ('admin_listar_usuarios'), ('admin_salvar_usuario'),
  ('meu_perfil'), ('meu_auditor'), ('confirmar_troca_senha'), ('registrar_acesso'), ('registrar_acao'),
  ('recalcular_penalizacao_unidade'), ('recalcular_meses_abertos'), ('garantir_competencia'),
  ('fechar_competencia'), ('reabrir_competencia'), ('publicar_resultados'), ('iniciar_agendamento'),
  ('e_admin_unidade'), ('e_algum_admin'), ('classificacoes_area'),
  ('tipos_auditoria'), ('meu_papel'), ('minhas_unidades'), ('pode_ver_unidade'), ('pode_consultar'),
  ('pode_registrar'), ('e_admin'), ('unidade_do_caminho')),

views_esperadas(vw) as (values ('vw_auditorias'), ('vw_conformidade_perguntas'), ('vw_penalizacoes'), ('vw_penalizacao_ocorrencias'),
  ('vw_cronograma'), ('vw_publico_unidades'), ('vw_publico_setores')),

triggers_esperados(tabela, gatilho) as (values
  ('setores', 'setores_valida_checklist'), ('perguntas', 'perguntas_protege_historico'),
  ('areas_comuns', 'areas_comuns_valida'), ('setores', 'setores_sincroniza_area_comum'), ('unidades', 'unidades_parametro_padrao'),
  ('cronograma', 'cronograma_valida'), ('parametros_penalizacao', 'parametros_recalcular'), ('areas_comuns', 'areas_comuns_recalcular'),
  ('setores', 'setores_recalcular'), ('parametros_penalizacao', 'registrar_parametros'), ('cronograma', 'registrar_cronograma'),
  ('auditores_unidades', 'registrar_aud_unid'), ('unidades', 'registrar_unidades'), ('setores', 'registrar_setores'),
  ('areas_comuns', 'registrar_areas'), ('auditores', 'registrar_auditores'), ('usuarios', 'registrar_usuarios'),
  ('usuarios_unidades', 'registrar_usu_unidades'), ('perguntas', 'registrar_perguntas')),

-- estrutura real
fks_reais as (
  select c.conrelid::regclass::text as tabela,
         (select string_agg(a.attname, ',' order by k.ord) from unnest(c.conkey) with ordinality k(num, ord)
            join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.num) as colunas,
         c.confrelid::regclass::text as ref_tabela,
         (select string_agg(a.attname, ',' order by k.ord) from unnest(c.confkey) with ordinality k(num, ord)
            join pg_attribute a on a.attrelid = c.confrelid and a.attnum = k.num) as ref_colunas,
         c.confdeltype
  from pg_constraint c
  where c.contype = 'f' and c.connamespace = 'public'::regnamespace),
pks_reais as (
  select c.conrelid::regclass::text as tabela,
         (select string_agg(a.attname, ',' order by k.ord) from unnest(c.conkey) with ordinality k(num, ord)
            join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.num) as colunas
  from pg_constraint c
  where c.contype = 'p' and c.connamespace = 'public'::regnamespace),

itens as (
  -- 1. Tabelas principais
  select 1 as grupo, 'Tabela principal' as tipo, t.tabela as item, 'existe' as esperado,
         case when to_regclass('public.' || t.tabela) is not null then 'existe' else 'nao existe' end as encontrado,
         case when to_regclass('public.' || t.tabela) is not null then 'OK' else 'FALTA' end as status
  from tabelas_esperadas t

  union all
  -- 2. Tabelas a mais no schema public (nao fazem parte da arquitetura de 5 tabelas)
  select 2, 'Tabela fora do plano', c.relname, 'nenhuma', 'existe', 'ATENCAO'
  from pg_class c
  where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p')
    and c.relname not in (select tabela from tabelas_esperadas)

  union all
  -- 3. Colunas
  select 3, 'Coluna', e.tabela || '.' || e.coluna, 'existe',
         coalesce(col.data_type, 'nao existe'),
         case when col.column_name is null then 'FALTA' else 'OK' end
  from colunas_esperadas e
  left join information_schema.columns col
    on col.table_schema = 'public' and col.table_name = e.tabela and col.column_name = e.coluna

  union all
  -- 4. Chaves primarias
  select 4, 'Chave primaria', e.tabela, e.colunas, coalesce(r.colunas, 'nenhuma'),
         case when r.colunas = e.colunas then 'OK' else 'FALTA' end
  from pks_esperadas e left join pks_reais r on r.tabela = e.tabela

  union all
  -- 5. Chaves estrangeiras (relacionamentos)
  select 5, 'Chave estrangeira', e.tabela || '(' || e.colunas || ') -> ' || e.ref_tabela || '(' || e.ref_colunas || ')',
         case when e.tabela = 'respostas' and e.colunas = 'auditoria_id' then 'existe, on delete cascade' else 'existe' end,
         case when r.tabela is null then 'nao existe'
              when r.confdeltype = 'c' then 'existe, on delete cascade' else 'existe' end,
         case when r.tabela is null then 'FALTA'
              when e.tabela = 'respostas' and e.colunas = 'auditoria_id' and r.confdeltype <> 'c' then 'ATENCAO'
              else 'OK' end
  from fks_esperadas e
  left join fks_reais r on r.tabela = e.tabela and r.colunas = e.colunas and r.ref_tabela = e.ref_tabela and r.ref_colunas = e.ref_colunas

  union all
  -- 6. Row Level Security ligado
  select 6, 'RLS ligado', t.tabela, 'sim',
         case when c.relrowsecurity then 'sim' when c.oid is null then 'tabela nao existe' else 'nao' end,
         case when c.relrowsecurity then 'OK' else 'FALTA' end
  from tabelas_esperadas t
  left join pg_class c on c.relnamespace = 'public'::regnamespace and c.relname = t.tabela

  union all
  -- 7. Politicas de acesso por tabela
  select 7, 'Politicas RLS', t.tabela,
         case when t.tabela in ('unidades','setores','perguntas','auditores','areas_comuns','parametros_penalizacao','cronograma','auditores_unidades') then '3 (ler, incluir, alterar)' else '1 (ler)' end,
         count(p.policyname)::text,
         case when count(p.policyname) >= case when t.tabela in ('unidades','setores','perguntas','auditores','areas_comuns','parametros_penalizacao','cronograma','auditores_unidades') then 3 else 1 end
              then 'OK' else 'FALTA' end
  from tabelas_esperadas t
  left join pg_policies p on p.schemaname = 'public' and p.tablename = t.tabela
  group by t.tabela

  union all
  -- 8. Anonimo sem acesso as tabelas
  select 8, 'Sem acesso anonimo', t.tabela, 'nenhum privilegio',
         coalesce(string_agg(g.privilege_type, ', '), 'nenhum privilegio'),
         case when count(g.privilege_type) = 0 then 'OK' else 'ATENCAO' end
  from tabelas_esperadas t
  left join information_schema.role_table_grants g
    on g.table_schema = 'public' and g.table_name = t.tabela and g.grantee = 'anon'
  group by t.tabela

  union all
  -- 8b. Painel publico: views liberadas ao anonimo e sem dados pessoais
  select 8, 'Painel publico', v.vw, 'leitura anonima',
         case when has_table_privilege('anon', 'public.' || v.vw, 'select') then 'leitura anonima' else 'sem acesso' end,
         case when has_table_privilege('anon', 'public.' || v.vw, 'select') then 'OK' else 'FALTA' end
  from (values ('vw_publico_unidades'), ('vw_publico_setores')) v(vw)
  where to_regclass('public.' || v.vw) is not null
  union all
  select 8, 'Painel publico', 'vw_publico_setores sem dados pessoais', 'nenhuma coluna pessoal',
         coalesce(string_agg(c.column_name, ', '), 'nenhuma coluna pessoal'),
         case when count(c.column_name) = 0 then 'OK' else 'ATENCAO' end
  from information_schema.columns c
  where c.table_schema = 'public' and c.table_name = 'vw_publico_setores'
    and c.column_name ~ '(auditor|responsavel|observ|email|foto|caminho|usuario)'

  union all
  -- 9. Funcoes
  select 9, 'Funcao', f.funcao, 'existe',
         case when exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f.funcao)
              then 'existe' else 'nao existe' end,
         case when exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f.funcao)
              then 'OK' else 'FALTA' end
  from funcoes_esperadas f

  union all
  -- 10. Funcoes de gravacao rodam como SECURITY DEFINER (validacao no servidor)
  select 10, 'Funcao no servidor', p.proname, 'security definer',
         case when p.prosecdef then 'security definer' else 'security invoker' end,
         case when p.prosecdef then 'OK' else 'FALTA' end
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('registrar_auditoria', 'cancelar_auditoria', 'admin_listar_usuarios', 'admin_salvar_usuario', 'meu_papel', 'minhas_unidades')

  union all
  -- 11. Views do painel
  select 11, 'View do painel', v.vw, 'existe',
         case when to_regclass('public.' || v.vw) is not null then 'existe' else 'nao existe' end,
         case when to_regclass('public.' || v.vw) is not null then 'OK' else 'FALTA' end
  from views_esperadas v

  union all
  -- 12. Gatilhos de integridade
  select 12, 'Gatilho', e.tabela || '.' || e.gatilho, 'existe',
         case when tg.tgname is null then 'nao existe' else 'existe' end,
         case when tg.tgname is null then 'FALTA' else 'OK' end
  from triggers_esperados e
  left join pg_trigger tg on tg.tgname = e.gatilho and not tg.tgisinternal
    and tg.tgrelid = to_regclass('public.' || e.tabela)

  union all
  -- 13. Storage das fotos
  select 13, 'Storage', 'bucket fotos', 'existe e privado',
         coalesce((select case when b.public then 'existe e PUBLICO' else 'existe e privado' end
                   from storage.buckets b where b.id = 'fotos'), 'nao existe'),
         coalesce((select case when b.public then 'ATENCAO' else 'OK' end from storage.buckets b where b.id = 'fotos'), 'FALTA')

  union all
  select 13, 'Storage', 'politicas do bucket fotos', '3 (enviar, ver, apagar)',
         count(*)::text, case when count(*) >= 3 then 'OK' else 'FALTA' end
  from pg_policies p
  where p.schemaname = 'storage' and p.tablename = 'objects' and p.policyname in ('fotos_enviar', 'fotos_ver', 'fotos_apagar')

  union all
  -- 13b. Arquitetura modular: dependencias do provedor so no modulo de compatibilidade
  select 13, 'Portabilidade', 'modulo de compatibilidade do provedor', '6 funcoes',
         (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
            and proname in ('usuario_atual', 'email_atual', 'bucket_fotos', 'arquivo_existe', 'tamanho_arquivo', 'ultimo_acesso_usuario'))::text,
         case when (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
            and proname in ('usuario_atual', 'email_atual', 'bucket_fotos', 'arquivo_existe', 'tamanho_arquivo', 'ultimo_acesso_usuario')) = 6 then 'OK' else 'FALTA' end
  union all
  select 13, 'Portabilidade', 'funcoes/politicas usando auth.* ou storage.* fora do modulo', '0',
         ((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
            and p.proname not in ('usuario_atual', 'email_atual', 'bucket_fotos', 'arquivo_existe', 'tamanho_arquivo', 'ultimo_acesso_usuario')
            and (p.prosrc ~ '\mauth\.' or p.prosrc ~ '\mstorage\.'))
          + (select count(*) from pg_policies where schemaname = 'public' and (coalesce(qual, '') ~ '\mauth\.' or coalesce(with_check, '') ~ '\mauth\.')))::text,
         case when (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
            and p.proname not in ('usuario_atual', 'email_atual', 'bucket_fotos', 'arquivo_existe', 'tamanho_arquivo', 'ultimo_acesso_usuario')
            and (p.prosrc ~ '\mauth\.' or p.prosrc ~ '\mstorage\.'))
          + (select count(*) from pg_policies where schemaname = 'public' and (coalesce(qual, '') ~ '\mauth\.' or coalesce(with_check, '') ~ '\mauth\.')) = 0
              then 'OK' else 'ATENCAO' end
  union all
  -- 14. Carga inicial
  select 14, 'Dados', 'unidades', '3', (select count(*) from public.unidades)::text,
         case when (select count(*) from public.unidades) >= 3 then 'OK' else 'FALTA' end
  union all
  select 14, 'Dados', 'setores', '126', (select count(*) from public.setores)::text,
         case when (select count(*) from public.setores) >= 126 then 'OK' else 'FALTA' end
  union all
  select 14, 'Dados', 'perguntas (6 checklists)', '232',
         (select count(*) || ' em ' || count(distinct checklist) || ' checklists' from public.perguntas),
         case when (select count(*) from public.perguntas) >= 232 then 'OK' else 'FALTA' end
  union all
  select 14, 'Dados', 'administrador definido', 'ao menos 1',
         (select count(*) from public.usuarios u where u.perfil = 'admin' and u.ativo)::text,
         case when exists (select 1 from public.usuarios u where u.perfil = 'admin' and u.ativo) then 'OK' else 'FALTA' end
  union all
  select 14, 'Dados', 'auditores ativos vinculados a usuario', 'ao menos 1',
         (select count(*) from public.auditores a where a.ativo and a.usuario_id is not null)::text,
         case when exists (select 1 from public.auditores a where a.ativo and a.usuario_id is not null) then 'OK' else 'ATENCAO' end
  union all
  select 14, 'Dados', 'usuario de consulta (generico)', 'ao menos 1',
         (select count(*) from public.usuarios u where u.perfil = 'consulta' and u.ativo)::text,
         case when exists (select 1 from public.usuarios u where u.perfil = 'consulta' and u.ativo) then 'OK' else 'ATENCAO' end
)
select tipo, item, esperado, encontrado, status
from itens
order by case status when 'FALTA' then 0 when 'ATENCAO' then 1 else 2 end, grupo, item;
