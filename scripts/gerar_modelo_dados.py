#!/usr/bin/env python3
"""Gera docs/MODELO_DE_DADOS.md a partir do banco (estrutura real, nao de memoria).
Uso: python3 scripts/gerar_modelo_dados.py "postgresql://..."   (banco com as migrations aplicadas)
"""
import json, subprocess, sys

CON = sys.argv[1] if len(sys.argv) > 1 else 'postgresql://postgres@/testes?host=/tmp&port=5433'

DESCRICAO = {
    'unidades': 'Unidade da empresa (Matriz, Fabril, CMS...). Tudo no sistema e separado por unidade.',
    'setores': 'Setor ou area auditada, com classificacao (Suporte, Comuns, Operacionais), checklist e se participa da penalizacao.',
    'areas_comuns': 'Setor marcado como area comum da unidade; nota minima propria opcional (senao vale a do parametro).',
    'parametros_penalizacao': 'Regra de penalizacao coletiva por unidade: classificacao que dispara, nota minima, pontos e vigencia.',
    'usuarios': 'Usuario do app (perfil, ativo). A senha fica no provedor de autenticacao, nunca aqui.',
    'usuarios_unidades': 'Unidades que cada usuario pode acessar.',
    'auditores': 'Auditor, ligado ao usuario que faz login.',
    'auditores_unidades': 'Unidades em que cada auditor pode auditar.',
    'perguntas': 'Pergunta de checklist, com versao (pergunta ja respondida nao e editada).',
    'competencias': 'Mes de uma unidade: aberto/fechado e se as notas foram liberadas ao publico.',
    'cronograma': 'Auditoria programada: setor, mes, data, auditor, tipo, status. Um cronograma por mes.',
    'auditorias': 'Auditoria realizada (tabela mestra): contagens, nota, penalizacao, nota final, mes, vinculo com o cronograma.',
    'respostas': 'Resposta de cada pergunta (C / NC / NA) com observacao.',
    'imagens': 'Foto de evidencia: endereco no armazenamento, auditoria, pergunta, tamanho e legenda.',
    'penalizacao_ocorrencias': 'Area que ficou abaixo da nota minima no mes (a causa da penalizacao).',
    'penalizacoes': 'Desconto aplicado a uma auditoria por causa de uma ocorrencia.',
    'registro_acoes': 'Historico de acessos e alteracoes (so leitura, so administradores).',
}

def q(sql):
    out = subprocess.run(['psql', CON, '-At', '-c', f"select coalesce(json_agg(_x), '[]') from ({sql}) _x"], capture_output=True, text=True, check=True).stdout
    return json.loads(out)

tabelas = [r['t'] for r in q("select table_name t from information_schema.tables where table_schema='public' and table_type='BASE TABLE' order by 1")]
cols = q("""select c.table_name t, c.column_name c, c.data_type tipo, c.is_nullable = 'YES' nulo, c.column_default padrao,
  c.is_identity = 'YES' ident, c.is_generated <> 'NEVER' gerada, col_description(('public.' || c.table_name)::regclass, c.ordinal_position) obs
  from information_schema.columns c where c.table_schema='public' and c.table_name in (select table_name from information_schema.tables where table_schema='public' and table_type='BASE TABLE')
  order by c.table_name, c.ordinal_position""")
pks = {r['t']: r['c'] for r in q("""select c.conrelid::regclass::text t, (select string_agg(a.attname, ', ') from unnest(c.conkey) k join pg_attribute a on a.attrelid=c.conrelid and a.attnum=k) c
  from pg_constraint c where c.contype='p' and c.connamespace='public'::regnamespace""")}
fks = q("""select c.conrelid::regclass::text filho, c.confrelid::regclass::text pai,
  (select string_agg(a.attname, ', ' order by k.i) from unnest(c.conkey) with ordinality k(n, i) join pg_attribute a on a.attrelid=c.conrelid and a.attnum=k.n) cf,
  (select string_agg(a.attname, ', ' order by k.i) from unnest(c.confkey) with ordinality k(n, i) join pg_attribute a on a.attrelid=c.confrelid and a.attnum=k.n) cp
  from pg_constraint c where c.contype='f' and c.connamespace='public'::regnamespace order by 1, 3""")
views = [r['v'] for r in q("select table_name v from information_schema.views where table_schema='public' order by 1")]

L = ['# Modelo de dados', '',
     '> Gerado automaticamente do banco por `scripts/gerar_modelo_dados.py`. Nao edite a mao: rode o script de novo apos mudar a estrutura.', '',
     f'{len(tabelas)} tabelas, {len(fks)} chaves estrangeiras, {len(views)} visoes.', '',
     '## Padroes adotados', '',
     '- **Identificadores:** inteiros gerados pelo banco (`generated always as identity`) nos cadastros; UUID nas auditorias, usuarios e imagens (gerados no app, permitem trabalhar offline e reenviar sem duplicar).',
     '- **Chaves:** toda tabela tem chave primaria; todo relacionamento tem chave estrangeira.',
     '- **Datas:** `date` para datas de negocio; `timestamptz` (UTC no banco) para registros de criacao e alteracao; mes de referencia (`competencia`) sempre no dia 1.',
     '- **Status:** campos de texto com lista fechada (`check`), sem tipos exclusivos de um fornecedor.',
     '- **Unidade:** toda informacao operacional carrega `unidade_id`.',
     '- **Tipos:** `integer`, `smallint`, `numeric`, `text`, `boolean`, `date`, `timestamptz`, `uuid` e `jsonb` (apenas em `registro_acoes.detalhes`). Todos existem com equivalente direto em SQL Server, MySQL e Oracle (ver docs/MIGRACAO.md).',
     '', '## Diagrama de relacionamentos', '', '```mermaid', 'erDiagram']
for f in fks:
    if f['pai'].startswith('auth.'):
        continue
    L.append(f"    {f['pai']} ||--o{{ {f['filho']} : \"{f['cf']}\"")
L += ['```', '', '`usuarios.id` tambem referencia a identidade no provedor de autenticacao (Supabase: `auth.users`).', '', '## Tabelas e campos', '']
for t in tabelas:
    L += [f'### `{t}`', '', DESCRICAO.get(t, ''), '', f'Chave primaria: `{pks.get(t, "-")}`', '',
          '| Campo | Tipo | Obrigatorio | Padrao / origem | Referencia |', '| --- | --- | --- | --- | --- |']
    ref = {}
    for f in fks:
        if f['filho'] == t:
            for c, cp in zip(f['cf'].split(', '), f['cp'].split(', ')):
                ref.setdefault(c, []).append(f"{f['pai']}.{cp}")
    for c in [x for x in cols if x['t'] == t]:
        origem = 'gerado pelo banco (identidade)' if c['ident'] else 'calculado pelo banco' if c['gerada'] else (c['padrao'] or '')
        origem = origem.replace('|', '\\|')
        if len(origem) > 60: origem = origem[:57] + '...'
        L.append(f"| `{c['c']}` | {c['tipo']} | {'nao' if c['nulo'] else 'sim'} | {origem} | {', '.join(ref.get(c['c'], []))} |")
    L.append('')
L += ['## Visoes (consultas prontas)', '', 'Usadas pelo painel, relatorios e painel publico. Sao SQL padrao (joins e agregacoes); recriar no novo banco com as mesmas colunas.', '']
L += [f'- `{v}`' for v in views]
open('docs/MODELO_DE_DADOS.md', 'w').write('\n'.join(L) + '\n')
print(f'docs/MODELO_DE_DADOS.md: {len(tabelas)} tabelas, {len(fks)} FKs, {len(views)} visoes')
