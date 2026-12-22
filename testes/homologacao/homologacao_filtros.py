"""Teste de TODOS os filtros antes da publicacao (v1.4 + v1.5 + v1.6).
Pre-requisito: bash testes/homologacao/preparar_v15.sh
Para cada tela, cada filtro e testado sozinho em todos os seus valores e em
combinacoes; o que a tela mostra e comparado com o calculado direto no banco.
Resultados em resultados_filtros.json; capturas em PRINTS_FILTROS/.
"""
import json, os, re, sys, subprocess
from decimal import Decimal, ROUND_HALF_UP
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_FILTROS')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso, print_, entrar, campo, kpi, contexto, aba = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.campo, b.kpi, b.contexto, b.aba
ANO = '2026'
CHECAGENS = {'n': 0}
MESES = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro']


def q_papel(papel, q):
    """Consulta pelas views com o papel do app (Mestre autenticado ou anonimo)."""
    pre = ("select set_config('request.jwt.claims', json_build_object('sub', (select id from usuarios where administrador_mestre), 'role', 'authenticated')::text, false) \\g /dev/null\nset role authenticated;\n"
           if papel == 'mestre' else "select set_config('request.jwt.claims', '{\"role\":\"anon\"}', false) \\g /dev/null\nset role anon;\n")
    r = subprocess.run(['psql', '-h', '/tmp', '-p', '5435', '-U', 'postgres', '-d', 'homolog', '-At', '-q', '-F', '\t'], input=pre + q + ';\n', capture_output=True, text=True, check=True)
    return [l.split('\t') for l in r.stdout.strip().split('\n') if l]


def fnum(v, casas=3):
    if v is None:
        return '—'
    d = Decimal(str(v)).quantize(Decimal(10) ** -casas, rounding=ROUND_HALF_UP)
    return f'{d:,.{casas}f}'.replace(',', 'X').replace('.', ',').replace('X', '.')


def media(l):
    l = [Decimal(x) for x in l if x not in (None, '')]
    return (sum(l) / len(l)) if l else None


def igual(tela, esperado, ctx):
    CHECAGENS['n'] += 1
    t = tela.replace('\xa0', ' ').strip()
    if t != esperado:
        # notas: tolera 1 milesimo (arredondamento do navegador x banco)
        try:
            a = Decimal(t.replace('.', '').replace(',', '.')); e = Decimal(esperado.replace('.', '').replace(',', '.'))
            if abs(a - e) <= Decimal('0.001') and ',' in t:
                return
        except Exception:
            pass
        raise AssertionError(f'{ctx}: tela "{t}" x banco "{esperado}"')


UNIDADES_NOMES = None


def sem_outras_unidades(pg, unidade, ctx):
    """Item 36: com uma unidade escolhida, nada de outra unidade aparece na tela (fora das listas de filtro)."""
    global UNIDADES_NOMES
    if not unidade:
        return
    if UNIDADES_NOMES is None:
        UNIDADES_NOMES = dict(l.split('|') for l in sql("select id || '|' || nome from unidades").split('\n'))
    texto = pg.evaluate("""() => { const c = document.querySelector('main').cloneNode(true);
        c.querySelectorAll('select, option, nav').forEach((e) => e.remove()); return c.innerText; }""")
    outras = [n for i, n in UNIDADES_NOMES.items() if i != str(unidade) and n in texto]
    CHECAGENS['n'] += 1
    exigir(not outras, f'{ctx}: aparece {outras} com {UNIDADES_NOMES[str(unidade)]} escolhida')


def abrir_filtros(pg):
    # no celular o quadro de filtros comeca recolhido
    pg.evaluate("() => document.querySelectorAll('details.painel-filtros').forEach((d) => { d.open = true; })")
    pg.wait_for_timeout(300)


def periodo(f):
    if f.get('de'):
        return f['de'] + '-01', f['ate'] + '-01'
    if f.get('mes'):
        m = f"{ANO}-{int(f['mes']):02d}-01"; return m, m
    if f.get('tri'):
        t = int(f['tri']); return f'{ANO}-{(t - 1) * 3 + 1:02d}-01', f'{ANO}-{(t - 1) * 3 + 3:02d}-01'
    if f.get('sem'):
        return (f'{ANO}-01-01', f'{ANO}-06-01') if f['sem'] == '1' else (f'{ANO}-07-01', f'{ANO}-12-01')
    return f'{ANO}-01-01', f'{ANO}-12-01'


# =====================================================================
# GESTAO
# =====================================================================
def esperado_gestao(f):
    de, ate = periodo(f)
    w = [f"a.competencia between '{de}' and '{ate}'"]
    wc = [f"c.competencia between '{de}' and '{ate}'"]
    for k, col in [('unidade', 'unidade_id'), ('setor', 'setor_id'), ('auditor', 'auditor_id')]:
        if f.get(k):
            w.append(f'a.{col} = {f[k]}'); wc.append(f'c.{col} = {f[k]}')
    for k, col in [('classif', 'classificacao'), ('tipo', 'tipo_auditoria')]:
        if f.get(k):
            w.append(f"a.{col} = '{f[k]}'"); wc.append(f"c.{col} = '{f[k]}'")
    if f.get('status'):
        wc.append(f"c.situacao = '{f['status']}'")
    a = q_papel('mestre', f"select count(*), round(avg(a.nota_final)::numeric, 6), coalesce(sum(a.qtd_conforme), 0), coalesce(sum(a.qtd_nao_conforme), 0) from vw_auditorias a where {' and '.join(w)}")[0]
    c = q_papel('mestre', f"select count(*) filter (where c.status <> 'cancelada'), count(*) filter (where c.status <> 'cancelada' and c.situacao = 'Realizada'), "
                          f"count(*) filter (where c.status <> 'cancelada' and c.situacao in ('Pendente', 'Em andamento')), count(*) filter (where c.status <> 'cancelada' and c.situacao = 'Atrasada') "
                          f"from vw_cronograma c where {' and '.join(wc)}")[0]
    return {'Auditorias programadas': c[0], 'Realizadas (agenda)': c[1], 'Pendentes': c[2], 'Atrasadas': c[3],
            'Auditorias registradas': a[0], 'Nota média geral (final)': fnum(a[1]) if a[1] else '—', 'Conformidades': a[2], 'Não conformidades': a[3]}


def aplicar_gestao(pg, f):
    pg.goto(f'{APP}/painel.html'); pg.wait_for_selector('.kpi', timeout=30000); pg.wait_for_timeout(1200)
    abrir_filtros(pg)
    pg.get_by_role('button', name='Limpar filtros').click(); pg.wait_for_timeout(1500)
    campo(pg, 'Ano').select_option(ANO); pg.wait_for_timeout(500)
    if f.get('unidade'):
        campo(pg, 'Unidade').select_option(str(f['unidade'])); pg.wait_for_timeout(700)
    if f.get('classif'):
        campo(pg, 'Classificação').select_option(f['classif']); pg.wait_for_timeout(700)
    for rot, k in [('Mês', 'mes'), ('Trimestre', 'tri'), ('Semestre', 'sem'), ('Setor', 'setor'), ('Auditor', 'auditor'), ('Tipo', 'tipo'), ('Status do cronograma', 'status')]:
        if f.get(k):
            campo(pg, rot).select_option(str(f[k])); pg.wait_for_timeout(600)
    if f.get('de'):
        campo(pg, 'Período: de').fill(f['de']); campo(pg, 'Período: de').dispatch_event('change'); pg.wait_for_timeout(500)
        campo(pg, 'até').fill(f['ate']); campo(pg, 'até').dispatch_event('change')
    pg.wait_for_timeout(2200)


def testar_gestao(pg, nome, f):
    aplicar_gestao(pg, f)
    esp = esperado_gestao(f)
    for k, v in esp.items():
        igual(kpi(pg, k), str(v), f'Gestão [{nome}] {k}')
    sem_outras_unidades(pg, f.get('unidade'), f'Gestão [{nome}]')
    return f"{nome}: {esp['Auditorias registradas']} aud., nota {esp['Nota média geral (final)']}, {esp['Auditorias programadas']} prog."


# =====================================================================
# PAINEL PUBLICO
# =====================================================================
def esperado_publico_mes(f):
    w = [f"competencia = '{f['mes_comp']}'"]
    if f.get('unidade'):
        w.append(f"unidade_id = {f['unidade']}")
    if f.get('classif'):
        w.append(f"classificacao = '{f['classif']}'")
    linhas = q_papel('anon', f"select status, coalesce(resultados_publicados::text, 'false'), coalesce(nota_final::text, '') from vw_publico_setores where {' and '.join(w)}")
    prev = sum(1 for l in linhas if l[0] != 'Não auditado')
    concl = [l for l in linhas if l[0] == 'Concluído']
    pub = [l for l in concl if l[1] == 'true']
    nota = media([l[2] for l in pub if l[2]])
    lista = [l for l in linhas if not f.get('status') or l[0] == f['status']]
    return ({'Auditorias previstas': str(prev), 'Realizadas': str(len(concl)), 'Pendentes': str(sum(1 for l in linhas if l[0] in ('Agendado', 'Em andamento'))),
             'Setores auditados': str(len(concl)), 'Setores não auditados': str(len(linhas) - len(concl)),
             'Nota média': (fnum(nota) if nota is not None else '—') if any(l[1] == 'true' for l in linhas) else 'Aguardando'}, len(lista), len(linhas))


def aplicar_publico(pg, f, aba_nome='Andamento do mês'):
    pg.goto(f'{APP}/publico.html'); pg.wait_for_selector('.kpi, .vazio', timeout=30000); pg.wait_for_timeout(1500)
    aba(pg, aba_nome); pg.wait_for_timeout(800)
    abrir_filtros(pg)
    campo(pg, 'Unidade').select_option(str(f.get('unidade') or '')); pg.wait_for_timeout(500)
    campo(pg, 'Classificação').select_option(f.get('classif') or ''); pg.wait_for_timeout(500)
    campo(pg, 'Ano').select_option(ANO); pg.wait_for_timeout(500)
    if aba_nome in ('Andamento do mês', 'Resultados mensais', 'Histórico'):
        campo(pg, 'Mês').select_option(f.get('mes_comp') or ''); pg.wait_for_timeout(500)
    if aba_nome == 'Andamento do mês':
        campo(pg, 'Status').select_option(f.get('status') or ''); pg.wait_for_timeout(500)
    if aba_nome == 'Resultados trimestrais' and f.get('tri'):
        campo(pg, 'Trimestre').select_option(str(f['tri'])); pg.wait_for_timeout(500)
    pg.wait_for_timeout(1500)


def testar_publico_mes(pg, nome, f):
    aplicar_publico(pg, f)
    esp, n_lista, n_total = esperado_publico_mes(f)
    if n_total == 0:
        exigir(pg.locator('text=Ainda não há informações para este filtro.').count() == 1, f'Público [{nome}] vazio')
        return f'{nome}: sem informações (banco também vazio)'
    for k, v in esp.items():
        igual(kpi(pg, k), v, f'Público [{nome}] {k}')
    sem_outras_unidades(pg, f.get('unidade'), f'Público [{nome}]')
    tab = pg.locator('section.cartao', has=pg.locator('th', has_text='Origem do resultado')).locator('tbody tr')
    CHECAGENS['n'] += 1
    exigir(tab.count() == n_lista, f'Público [{nome}] linhas da tabela {tab.count()} x {n_lista}')
    return f"{nome}: {esp['Realizadas']}/{esp['Auditorias previstas']}, {n_lista} linha(s)"


def esperado_publico_resultado(f, de, ate):
    w = [f"competencia between '{de}' and '{ate}'", "status = 'Concluído'", 'resultados_publicados', 'nota_final is not null']
    if f.get('unidade'):
        w.append(f"unidade_id = {f['unidade']}")
    if f.get('classif'):
        w.append(f"classificacao = '{f['classif']}'")
    l = q_papel('anon', f"select setor_id, nota_final from vw_publico_setores where {' and '.join(w)}")
    por = {}
    for s, n in l:
        por.setdefault(s, []).append(n)
    return {'Nota geral média': fnum(media([n for _, n in l])), 'Média das notas setoriais': fnum(media([media(v) for v in por.values()])),
            'Setores avaliados': str(len(por)), 'Auditorias realizadas': str(len(l))}


# =====================================================================
# RELATORIOS
# =====================================================================
def esperado_relatorio(f, de, ate):
    w = ['a.cancelada_em is null', f"a.competencia between '{de}' and '{ate}'"]
    if f.get('unidade'):
        w.append(f"a.unidade_id = {f['unidade']}")
    if f.get('setor'):
        w.append(f"a.setor_id = {f['setor']}")
    if f.get('tipo'):
        w.append(f"a.tipo_auditoria = '{f['tipo']}'")
    if f.get('classif'):
        w.append(f"s.classificacao = '{f['classif']}'")
    r = sql(f"select count(*), coalesce(avg(a.nota_final)::text, ''), coalesce(sum(a.qtd_conforme), 0), coalesce(sum(a.qtd_nao_conforme), 0) from auditorias a join setores s on s.id = a.setor_id where {' and '.join(w)}").split('|')
    return {'Auditorias': r[0], 'Nota final média': fnum(r[1]) if r[1] else '—', 'Conformidades': r[2], 'Não conformidades': r[3]}


def testar_relatorio(pg, nome, f):
    pg.goto(f'{APP}/relatorio.html'); pg.wait_for_selector('text=Gerar relatório'); pg.wait_for_timeout(1000)
    campo(pg, 'Relatório').select_option(label=f['tipo_rel']); pg.wait_for_timeout(400)
    campo(pg, 'Ano').select_option(ANO)
    if f['tipo_rel'] == 'Mensal':
        campo(pg, 'Mês').select_option(f"{ANO}-{int(f['mes']):02d}-01") if campo(pg, 'Mês').locator(f'option[value="{ANO}-{int(f["mes"]):02d}-01"]').count() else campo(pg, 'Mês').select_option(str(f['mes']))
    if f['tipo_rel'] == 'Trimestral':
        campo(pg, 'Trimestre').select_option(str(f['tri']))
    if f['tipo_rel'] == 'Semestral':
        campo(pg, 'Semestre').select_option(str(f['sem']))
    campo(pg, 'Unidade').select_option(str(f.get('unidade') or '')); pg.wait_for_timeout(400)
    campo(pg, 'Classificação').select_option(f.get('classif') or ''); pg.wait_for_timeout(400)
    if f.get('setor'):
        campo(pg, 'Setor').select_option(str(f['setor']))
    campo(pg, 'Tipo').select_option(f.get('tipo') or '')
    cx = pg.locator('label', has_text='Incluir fotos').locator('input')
    if cx.is_checked():
        cx.uncheck()
    pg.get_by_role('button', name='Gerar relatório').click(); pg.wait_for_selector('.kpi', timeout=60000); pg.wait_for_timeout(1500)
    if f['tipo_rel'] == 'Mensal':
        de = ate = f"{ANO}-{int(f['mes']):02d}-01"
    elif f['tipo_rel'] == 'Trimestral':
        de, ate = periodo({'tri': f['tri']})
    elif f['tipo_rel'] == 'Semestral':
        de, ate = periodo({'sem': str(f['sem'])})
    else:
        de, ate = periodo({})
    esp = esperado_relatorio(f, de, ate)
    for k, v in esp.items():
        igual(kpi(pg, k), str(v), f'Relatório [{nome}] {k}')
    sem_outras_unidades(pg, f.get('unidade'), f'Relatório [{nome}]')
    return f"{nome}: {esp['Auditorias']} aud., nota {esp['Nota final média']}"


# =====================================================================
# PREMIACOES
# =====================================================================
def esperado_premiacoes(f):
    w = [f"extract(year from h.competencia) = {ANO}"]
    if f.get('unidade'):
        w.append(f"h.unidade_id = {f['unidade']}")
    if f.get('mes'):
        m = int(f['mes']); w.append(f"((h.periodicidade = 'mensal' and extract(month from h.competencia) = {m}) or (h.periodicidade = 'trimestral' and (extract(month from h.competencia)::int - 1) / 3 + 1 = {(m - 1) // 3 + 1}))")
    if f.get('tri'):
        w.append(f"(extract(month from h.competencia)::int - 1) / 3 + 1 = {f['tri']}")
    if f.get('classif'):
        w.append(f"s.classificacao = '{f['classif']}'")
    if f.get('setor'):
        w.append(f"h.setor_id = {f['setor']}")
    if f.get('modalidade'):
        w.append(f"h.modalidade = '{f['modalidade']}'")
    if f.get('status'):
        w.append(f"h.status = '{f['status']}'")
    return sql(f"select count(*) from historico_premiacoes h join setores s on s.id = h.setor_id where {' and '.join(w)}")


def testar_premiacoes(pg, nome, f):
    # Mes e Trimestre se excluem (como na Gestao): o que tem valor e escolhido por ultimo
    ordem = [('Unidade', 'unidade'), ('Classificação', 'classif'), ('Modalidade', 'modalidade'), ('Status', 'status')]
    ordem += [('Mês', 'mes'), ('Trimestre', 'tri')] if f.get('tri') else [('Trimestre', 'tri'), ('Mês', 'mes')]
    for rot, k in ordem:
        campo(pg, rot).select_option(str(f.get(k) or '')); pg.wait_for_timeout(250)
    pg.wait_for_timeout(300)
    campo(pg, 'Setor').select_option(str(f.get('setor') or '')); pg.wait_for_timeout(700)
    t = pg.locator('h2', has_text=re.compile(r'^Histórico de premiações \(')).inner_text()
    n = re.search(r'\((\d+)\)', t).group(1)
    esp = esperado_premiacoes(f)
    CHECAGENS['n'] += 1
    exigir(n == esp, f'Premiações [{nome}]: tela {n} x banco {esp}')
    sem_outras_unidades(pg, f.get('unidade'), f'Premiações [{nome}]')
    return f'{nome}: {n}'


# =====================================================================
def main():
    unidades = [r.split(':') for r in sql("select string_agg(id || ':' || nome, '|' order by id) from unidades where ativo").split('|')]
    auditores = sql("select string_agg(id::text, ',' order by id) from auditores where ativo").split(',')
    classifs = ['Áreas Comuns', 'Áreas Operacionais', 'Áreas de Suporte']
    setores = sql("select string_agg(x.id::text, ',') from (select distinct on (unidade_id, classificacao) id from setores where ativo and unidade_id in (1, 2, 3) order by unidade_id, classificacao, id) x").split(',')
    with sync_playwright() as p:
        nav = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        ctx, pg = contexto(nav, b.DESK)
        entrar(pg, 'edison.admin')

        # ----------------------------------------------------------- GESTAO
        def gestao_grupo(titulo, combos):
            def f():
                return ' | '.join(testar_gestao(pg, n, c) for n, c in combos)
            caso('Gestão', titulo, 'desk', 'indicadores = banco', f)

        gestao_grupo('Ano inteiro e Unidade (todas e cada uma)', [('Todas', {})] + [(u[1], {'unidade': u[0]}) for u in unidades])
        gestao_grupo('Mês (os 12)', [(MESES[m - 1], {'mes': m}) for m in range(1, 13)])
        gestao_grupo('Trimestre (4) e Semestre (2)', [(f'{t}º tri', {'tri': t}) for t in range(1, 5)] + [(f'{s}º sem', {'sem': str(s)}) for s in (1, 2)])
        gestao_grupo('Período de/até', [('fev-mai', {'de': f'{ANO}-02', 'ate': f'{ANO}-05'}), ('jul-dez', {'de': f'{ANO}-07', 'ate': f'{ANO}-12'}), ('só dez', {'de': f'{ANO}-12', 'ate': f'{ANO}-12'})])
        gestao_grupo('Classificação (3)', [(c, {'classif': c}) for c in classifs])
        gestao_grupo('Setor (um de cada classificação em cada unidade)', [(f'setor {s}', {'unidade': sql(f'select unidade_id from setores where id={s}'), 'setor': s}) for s in setores])
        gestao_grupo('Auditor (cada um)', [(f'auditor {a}', {'auditor': a}) for a in auditores])
        gestao_grupo('Tipo de auditoria', [(t, {'tipo': t}) for t in ['Auditoria do Mês', 'Auto Auditoria']])
        gestao_grupo('Status do cronograma (5)', [(s, {'status': s}) for s in ['Realizada', 'Pendente', 'Em andamento', 'Atrasada', 'Cancelada']])
        gestao_grupo('Combinações', [
            ('Unidade + Mês + Tipo', {'unidade': 1, 'mes': 12, 'tipo': 'Auditoria do Mês'}),
            ('Unidade + Trimestre + Classificação', {'unidade': 2, 'tri': 3, 'classif': 'Áreas Operacionais'}),
            ('Unidade + Semestre + Auditor', {'unidade': 1, 'sem': '2', 'auditor': auditores[1]}),
            ('Mês + Status', {'mes': 12, 'status': 'Pendente'}),
            ('Unidade + Setor + Status', {'unidade': 1, 'setor': setores[0], 'status': 'Realizada'}),
            ('Período + Classificação + Tipo', {'de': f'{ANO}-03', 'ate': f'{ANO}-09', 'classif': 'Áreas de Suporte', 'tipo': 'Auto Auditoria'}),
            ('Unidade 3 + Auditor + Trimestre', {'unidade': 3, 'auditor': auditores[-1], 'tri': 4}),
            ('Tudo junto', {'unidade': 1, 'mes': 11, 'classif': 'Áreas Operacionais', 'auditor': auditores[1], 'tipo': 'Auditoria do Mês', 'status': 'Realizada'}),
        ])

        def gestao_regras():
            aplicar_gestao(pg, {})
            campo(pg, 'Mês').select_option('5'); pg.wait_for_timeout(1200)
            campo(pg, 'Trimestre').select_option('2'); pg.wait_for_timeout(1200)
            exigir(campo(pg, 'Mês').input_value() == '' and campo(pg, 'Trimestre').input_value() == '2', 'mês e trimestre não se excluíram')
            campo(pg, 'Semestre').select_option('1'); pg.wait_for_timeout(1200)
            exigir(campo(pg, 'Trimestre').input_value() == '' and campo(pg, 'Semestre').input_value() == '1', 'trimestre e semestre não se excluíram')
            # setores dependem de unidade e classificacao
            campo(pg, 'Unidade').select_option('2'); pg.wait_for_timeout(800); campo(pg, 'Classificação').select_option('Áreas Comuns'); pg.wait_for_timeout(1200)
            ops = sorted(o.get_attribute('value') for o in campo(pg, 'Setor').locator('option').all() if o.get_attribute('value'))
            bd = sorted(sql("select string_agg(id::text, ',') from setores where unidade_id = 2 and classificacao = 'Áreas Comuns'").split(','))
            exigir(ops == bd, f'setores do filtro {len(ops)} x {len(bd)}')
            pg.get_by_role('button', name='Limpar filtros').click(); pg.wait_for_timeout(1500)
            exigir(all(campo(pg, r).input_value() == '' for r in ['Unidade', 'Mês', 'Trimestre', 'Semestre', 'Setor', 'Classificação', 'Auditor', 'Tipo', 'Status do cronograma']), 'Limpar filtros')
            # filtros guardados ao recarregar
            campo(pg, 'Unidade').select_option('3'); pg.wait_for_timeout(800); pg.reload(); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(1500)
            exigir(campo(pg, 'Unidade').input_value() == '3', 'filtro não ficou salvo')
            pg.get_by_role('button', name='Limpar filtros').click(); pg.wait_for_timeout(800)
            CHECAGENS['n'] += 5
            return f'mês/trimestre/semestre se excluem; setores da Fabril em Áreas Comuns = banco ({len(bd)}); Limpar filtros zera tudo; o filtro fica salvo ao recarregar'
        caso('Gestão', 'Regras dos filtros (exclusão, dependência, limpar, salvar)', 'desk', 'comportamento correto', gestao_regras)

        def gestao_abas():
            out = []
            for f in [{'unidade': 1, 'tri': 4}, {'classif': 'Áreas de Suporte', 'sem': '2'}]:
                aplicar_gestao(pg, f)
                de, ate = periodo(f)
                for t in ['Visão geral', 'Notas setoriais', 'Autoauditorias', 'Semestres', 'Auditores', 'Conformidade', 'Recorrência', 'Penalizações', 'Histórico']:
                    pg.get_by_role('tab', name=t, exact=True).click(); pg.wait_for_timeout(1300)
                    exigir(pg.locator('main .erro').count() == 0, f'erro na aba {t}')
                # ranking com o filtro
                pg.get_by_role('tab', name='Auditores', exact=True).click(); pg.wait_for_timeout(1200)
                w = [f"a.competencia between '{de}' and '{ate}'", "a.tipo_auditoria = 'Auditoria do Mês'", 'a.cronograma_id is not null', 'a.auditor_id is not null']
                if f.get('unidade'):
                    w.append(f"a.unidade_id = {f['unidade']}")
                if f.get('classif'):
                    w.append(f"a.classificacao = '{f['classif']}'")
                bd = '|'.join(f'{n}:{c}' for n, c in q_papel('mestre', f"select a.auditor, count(*) from vw_auditorias a where {' and '.join(w)} group by 1 order by 2 desc, 1"))
                linhas = pg.locator('section.cartao', has_text='Ranking de auditorias realizadas por auditor').locator('tbody tr').all()
                tela = '|'.join(f"{l.locator('td[data-rotulo=Auditor]').inner_text()}:{l.locator('td[data-rotulo=\"Auditorias realizadas\"]').inner_text()}" for l in linhas)
                CHECAGENS['n'] += 1
                exigir(tela == bd, f'ranking {tela} x {bd}')
                # autoauditorias com o filtro
                pg.get_by_role('tab', name='Autoauditorias', exact=True).click(); pg.wait_for_timeout(1200)
                ws = ['ativo', "classificacao = 'Áreas de Suporte'"] + ([f"unidade_id = {f['unidade']}"] if f.get('unidade') else [])
                if f.get('classif') and f['classif'] != 'Áreas de Suporte':
                    ws.append('false')
                nsup = int(sql(f"select count(*) from setores where {' and '.join(ws)}"))
                nmes = int(ate[5:7]) - int(de[5:7]) + 1
                igual(kpi(pg, 'Autoauditorias previstas'), str(nsup * nmes), 'Autoauditorias previstas')
                real = sql(f"select count(*) from auditorias a join setores s on s.id = a.setor_id where a.cancelada_em is null and a.tipo_auditoria = 'Auto Auditoria' and s.ativo and s.classificacao = 'Áreas de Suporte' and a.competencia between '{de}' and '{ate}'" + (f" and a.unidade_id = {f['unidade']}" if f.get('unidade') else ''))
                igual(kpi(pg, 'Autoauditorias realizadas'), real, 'Autoauditorias realizadas')
                out.append(f"{f}: 9 abas sem erro, ranking e autoauditorias = banco")
            print_(pg, '01_gestao_abas_com_filtro', inteira=True)
            return ' | '.join(out)
        caso('Gestão', 'Todas as abas com filtros aplicados', 'desk', 'sem erro e = banco', gestao_abas)

        # ----------------------------------------------------------- PAINEL PUBLICO
        pc, pub = contexto(nav, b.DESK)

        def pub_grupo(titulo, combos):
            def f():
                return ' | '.join(testar_publico_mes(pub, n, c) for n, c in combos)
            caso('Painel Público', titulo, 'desk', 'indicadores e tabela = banco', f)

        pub_grupo('Andamento: Unidade (todas e cada uma), mês atual', [('Todas', {'mes_comp': f'{ANO}-12-01'})] + [(u[1], {'unidade': u[0], 'mes_comp': f'{ANO}-12-01'}) for u in unidades])
        pub_grupo('Andamento: Mês (os 12, Matriz)', [(MESES[m - 1], {'unidade': 1, 'mes_comp': f'{ANO}-{m:02d}-01'}) for m in range(1, 13)])
        pub_grupo('Andamento: Classificação (3)', [(c, {'classif': c, 'mes_comp': f'{ANO}-11-01'}) for c in classifs])
        pub_grupo('Andamento: Status (4) e combinações', [(s, {'unidade': 1, 'mes_comp': f'{ANO}-12-01', 'status': s}) for s in ['Concluído', 'Agendado', 'Em andamento', 'Não auditado']]
                  + [('Fabril + Comuns + Concluído', {'unidade': 2, 'classif': 'Áreas Comuns', 'mes_comp': f'{ANO}-10-01', 'status': 'Concluído'})])

        def pub_resultados():
            out = []
            for f in [{}, {'unidade': 1}, {'unidade': 2, 'classif': 'Áreas Operacionais'}, {'classif': 'Áreas de Suporte'}]:
                for m in (3, 10):
                    comp = f'{ANO}-{m:02d}-01'
                    aplicar_publico(pub, dict(f, mes_comp=comp), 'Resultados mensais')
                    esp = esperado_publico_resultado(f, comp, comp)
                    if esp['Auditorias realizadas'] == '0':
                        continue
                    for k, v in esp.items():
                        igual(kpi(pub, k), v, f'Público mensal {f} {m} {k}')
                for t in (1, 4):
                    de, ate = periodo({'tri': t})
                    aplicar_publico(pub, dict(f, tri=t), 'Resultados trimestrais')
                    esp = esperado_publico_resultado(f, de, ate)
                    if esp['Auditorias realizadas'] == '0':
                        continue
                    for k, v in esp.items():
                        igual(kpi(pub, k), v, f'Público trimestral {f} {t} {k}')
                out.append(str(f or 'todas'))
            return 'Resultados mensais (mar, out) e trimestrais (1º, 4º) = banco para ' + ', '.join(out)
        caso('Painel Público', 'Resultados mensais e trimestrais com Unidade e Classificação', 'desk', 'indicadores = banco', pub_resultados)

        def pub_historico():
            out = []
            for f in [{'unidade': 1, 'mes_comp': f'{ANO}-12-01'}, {'unidade': '', 'mes_comp': ''}, {'unidade': 2, 'classif': 'Áreas de Suporte', 'mes_comp': ''}]:
                aplicar_publico(pub, f, 'Histórico')
                for origem in ['', 'Autoauditoria', 'Auditoria oficial do mês']:
                    pub.locator('label', has_text='Origem').locator('select').select_option(origem); pub.wait_for_timeout(500)
                    w = [f"extract(year from competencia) = {ANO}"]
                    if f.get('unidade'):
                        w.append(f"unidade_id = {f['unidade']}")
                    if f.get('classif'):
                        w.append(f"classificacao = '{f['classif']}'")
                    if f.get('mes_comp'):
                        w.append(f"competencia = '{f['mes_comp']}'")
                    if origem:
                        w.append(f"identificacao = '{origem}'")
                    bd = q_papel('anon', f"select count(*) from vw_publico_historico where {' and '.join(w)}")[0][0]
                    n = pub.locator('section.cartao', has_text='Histórico de autoauditorias').locator('tbody tr').count()
                    CHECAGENS['n'] += 1
                    exigir(str(n) == bd or (bd == '0' and n == 0), f'histórico {f} {origem}: {n} x {bd}')
                    out.append(n)
            print_(pub, '02_publico_historico_filtros')
            return f'9 combinações (unidade, mês, classificação × origem) = banco: {out}'
        caso('Painel Público', 'Histórico: Origem com Unidade, Mês e Classificação', 'desk', 'linhas = banco', pub_historico)
        pc.close()

        # ----------------------------------------------------------- RELATORIOS
        def rel_grupo(titulo, combos):
            def f():
                return ' | '.join(testar_relatorio(pg, n, c) for n, c in combos)
            caso('Relatórios', titulo, 'desk', 'indicadores = banco', f)

        rel_grupo('Tipo de relatório e período', [('Mensal dez', {'tipo_rel': 'Mensal', 'mes': 12}), ('Mensal mar', {'tipo_rel': 'Mensal', 'mes': 3}),
                  ('Trimestral 2º', {'tipo_rel': 'Trimestral', 'tri': 2}), ('Trimestral 4º', {'tipo_rel': 'Trimestral', 'tri': 4}),
                  ('Semestral 1º', {'tipo_rel': 'Semestral', 'sem': 1}), ('Semestral 2º', {'tipo_rel': 'Semestral', 'sem': 2}), ('Anual', {'tipo_rel': 'Anual'})])
        rel_grupo('Unidade, Classificação, Setor e Tipo', [(u[1], {'tipo_rel': 'Trimestral', 'tri': 3, 'unidade': u[0]}) for u in unidades]
                  + [(c, {'tipo_rel': 'Mensal', 'mes': 11, 'classif': c}) for c in classifs]
                  + [('Setor', {'tipo_rel': 'Semestral', 'sem': 2, 'unidade': 1, 'setor': setores[1]}),
                     ('Tipo Auto', {'tipo_rel': 'Anual', 'tipo': 'Auto Auditoria'}), ('Tipo Oficial + Unidade 2', {'tipo_rel': 'Mensal', 'mes': 10, 'unidade': 2, 'tipo': 'Auditoria do Mês'}),
                     ('Tudo junto', {'tipo_rel': 'Trimestral', 'tri': 4, 'unidade': 1, 'classif': 'Áreas Operacionais', 'tipo': 'Auditoria do Mês'})])

        # ----------------------------------------------------------- PREMIACOES
        pg.goto(f'{APP}/premiacoes.html'); pg.wait_for_selector('.kpi', timeout=30000); pg.wait_for_timeout(2000)
        pg.get_by_role('button', name='Atualizar apuração').click(); pg.wait_for_selector('text=Atualizado às', timeout=90000); pg.wait_for_timeout(1500)
        campo(pg, 'Ano').select_option(ANO); pg.wait_for_timeout(2500)
        aba(pg, 'Histórico e pagamentos'); pg.wait_for_timeout(800)
        sp = sql("select string_agg(distinct setor_id::text, ',') from historico_premiacoes").split(',')

        def prem_grupo(titulo, combos):
            def f():
                return ' | '.join(testar_premiacoes(pg, n, c) for n, c in combos)
            caso('Premiações', titulo, 'desk', 'quantidade = banco', f)

        prem_grupo('Unidade, Mês e Trimestre', [('Todas', {})] + [(u[1], {'unidade': u[0]}) for u in unidades] + [(MESES[m - 1], {'mes': m}) for m in range(1, 13)] + [(f'{t}º tri', {'tri': t}) for t in range(1, 5)])
        prem_grupo('Classificação, Modalidade e Status', [(c, {'classif': c}) for c in classifs]
                   + [(m, {'modalidade': m}) for m in ['trofeu_rotativo', 'operacional_mensal', 'administrativa_trimestral', 'suporte_trimestral']]
                   + [(s, {'status': s}) for s in ['aguardando_avaliacao', 'elegivel', 'nao_elegivel', 'aprovada', 'pagamento_pendente', 'pago']])
        prem_grupo('Setor e combinações', [(f'setor {s}', {'unidade': sql(f'select unidade_id from setores where id={s}'), 'setor': s}) for s in sp[:4]]
                   + [('Matriz + Outubro + Operacional', {'unidade': 1, 'mes': 10, 'modalidade': 'operacional_mensal'}),
                      ('Fabril + 3º tri + Elegível', {'unidade': 2, 'tri': 3, 'status': 'elegivel'}),
                      ('Suporte + Trimestral administrativa', {'classif': 'Áreas de Suporte', 'modalidade': 'administrativa_trimestral'}),
                      ('Tudo junto', {'unidade': 1, 'tri': 3, 'classif': 'Áreas de Suporte', 'modalidade': 'administrativa_trimestral', 'status': 'elegivel'})])

        def prem_abas():
            for f in [{'unidade': 1, 'tri': 4}, {'modalidade': 'trofeu_rotativo'}]:
                testar_premiacoes(pg, str(f), f)
                for t in ['Painel', 'Linha do tempo', 'Troféu Rotativo', 'Histórico e pagamentos', 'Recálculos e regularizações']:
                    aba(pg, t); pg.wait_for_timeout(900)
                    exigir(pg.locator('main .erro').count() == 0, f'erro em {t}')
                aba(pg, 'Histórico e pagamentos'); pg.wait_for_timeout(500)
            print_(pg, '03_premiacoes_filtros')
            return 'as 5 abas abrem com os filtros aplicados, sem erro'
        caso('Premiações', 'Abas com filtros aplicados', 'desk', 'sem erro', prem_abas)

        # ----------------------------------------------------------- ADMIN
        def admin_usuarios():
            out = []
            for aba_nome, perfil in [('Analistas', 'analista'), ('Auditores', 'auditor'), ('Agentes 5S', 'agente')]:
                pg.goto(f'{APP}/admin.html'); pg.wait_for_timeout(1500)
                pg.get_by_role('tab', name=aba_nome, exact=True).click(); pg.wait_for_timeout(1800)
                sec = pg.locator('section.cartao', has=pg.locator('input[aria-label=Buscar]'))
                for busca, sit, uni in [('', '', ''), ('a', '', ''), ('', 'ativo', ''), ('', 'inativo', ''), ('', 'bloqueado', ''), ('', '', '1'), ('', '', '2'), ('an', 'ativo', '1')]:
                    sec.locator('input[aria-label=Buscar]').fill(busca)
                    sec.locator('select[aria-label="Situação"]').select_option(sit)
                    sec.locator('select[aria-label="Unidade autorizada"]').select_option(uni); pg.wait_for_timeout(400)
                    n = sec.locator('tbody tr').count()
                    w = [f"u.perfil = '{perfil}'"]
                    if busca:
                        w.append(f"lower(u.nome || ' ' || coalesce(u.login, '') || ' ' || coalesce(u.email, '')) like '%{busca}%'")
                    if sit == 'ativo':
                        w.append('u.ativo and not u.bloqueado')
                    if sit == 'inativo':
                        w.append('not u.ativo')
                    if sit == 'bloqueado':
                        w.append('u.ativo and u.bloqueado')
                    if uni:
                        w.append(f'exists (select 1 from usuarios_unidades x where x.usuario_id = u.id and x.unidade_id = {uni})')
                    bd = sql(f"select count(*) from usuarios u where {' and '.join(w)}")
                    CHECAGENS['n'] += 1
                    exigir(str(n) == bd, f'{aba_nome} busca="{busca}" situação={sit} unidade={uni}: {n} x {bd}')
                out.append(f'{aba_nome}: 8 combinações')
            return ' | '.join(out) + ' (busca, situação e unidade autorizada) = banco'
        caso('Admin', 'Analistas, Auditores e Agentes 5S: busca, situação e unidade', 'desk', 'linhas = banco', admin_usuarios)

        def admin_permissoes():
            pg.goto(f'{APP}/admin.html#permissoes'); pg.wait_for_selector('text=Gerenciar acessos'); pg.wait_for_timeout(1200)
            out = []
            for perfil, rot in [('', 'Todos os perfis'), ('analista', None), ('auditor', None), ('agente', None)]:
                pg.locator('select[aria-label=Perfil]').select_option(perfil); pg.wait_for_timeout(500)
                n = sum(1 for o in campo(pg, 'Usuário').locator('option').all() if o.get_attribute('value'))
                bd = sql("select count(*) from usuarios where not administrador_mestre" + (f" and perfil = '{perfil}'" if perfil else ''))
                CHECAGENS['n'] += 1
                exigir(str(n) == bd, f'Permissões perfil={perfil}: {n} x {bd}')
                out.append(f'{perfil or "todos"}={n}')
            return 'filtro Perfil lista os usuários certos: ' + ', '.join(out)
        caso('Admin', 'Permissões: filtro por perfil', 'desk', 'usuários = banco', admin_permissoes)

        def admin_por_unidade():
            out = []
            regras = [
                ('setores', "select count(*) from setores where unidade_id = {u}"),
                ('areas', "select count(*) from areas_comuns ac join setores s on s.id = ac.setor_id where s.unidade_id = {u}"),
                ('parametros', "select count(*) from parametros_penalizacao where unidade_id = {u}"),
                ('fechamento', "select count(*) from competencias where unidade_id = {u}"),
            ]
            for hash_, q in regras:
                for u in unidades:
                    pg.goto(f'{APP}/admin.html#{hash_}'); pg.wait_for_timeout(1800)
                    campo(pg, 'Unidade').select_option(u[0]); pg.wait_for_timeout(1500)
                    n = pg.locator('main section.cartao').first.locator('tbody tr').count()
                    bd = sql(q.format(u=u[0]))
                    CHECAGENS['n'] += 1
                    exigir(str(n) == bd, f'{hash_} unidade {u[1]}: {n} x {bd}')
                out.append(hash_)
            return 'Unidade em ' + ', '.join(out) + ': linhas = banco nas 3 unidades'
        caso('Admin', 'Setores, Áreas comuns, Parâmetros e Fechamento: filtro Unidade', 'desk', 'linhas = banco', admin_por_unidade)

        def admin_cronograma():
            out = []
            for u in unidades:
                for m in ('2026-03', '2026-12'):
                    pg.goto(f'{APP}/admin.html#cronograma'); pg.wait_for_timeout(1800)
                    campo(pg, 'Unidade').select_option(u[0]); pg.wait_for_timeout(1000)
                    campo(pg, 'Mês').fill(m); campo(pg, 'Mês').dispatch_event('change'); pg.wait_for_timeout(1800)
                    txt = pg.locator('main').inner_text()
                    bd = q_papel('mestre', f"select count(*) from vw_cronograma where unidade_id = {u[0]} and competencia = '{m}-01' and status <> 'cancelada'")[0][0]
                    linhas_ag = pg.locator('main tbody tr').filter(has=pg.locator('td', has_text=re.compile(r'\d{2}/\d{2}/\d{4}'))).count()
                    CHECAGENS['n'] += 1
                    exigir(str(linhas_ag) == bd, f'cronograma {u[1]} {m}: {linhas_ag} agendadas x {bd}')
                    out.append(f'{u[1][:6]} {m}: {bd}')
            return 'Unidade × Mês: agendamentos na tela = banco · ' + ', '.join(out)
        caso('Admin', 'Cronograma: Unidade e Mês', 'desk', 'agendamentos = banco', admin_cronograma)

        def admin_padrinho_perguntas():
            pg.goto(f'{APP}/admin.html#padrinho'); pg.wait_for_timeout(1800)
            out = []
            for u in unidades:
                campo(pg, 'Unidade').select_option(u[0]); pg.wait_for_timeout(1400)
                for busca in ['', 'a', 'zzz']:
                    campo(pg, 'Pesquisar').fill(busca); pg.wait_for_timeout(400)
                    n = pg.locator('main tbody tr').count()
                    bd = sql(f"select count(*) from areas_padrinho where unidade_id = {u[0]}" + (f" and lower(unaccent_nome) like '%{busca}%'" if False else '') + (f" and lower(nome) like '%{busca}%'" if busca else ''))
                    CHECAGENS['n'] += 1
                    exigir(str(n) == bd, f'padrinho {u[1]} "{busca}": {n} x {bd}')
            out.append('Áreas padrinho: Unidade × Pesquisar')
            pg.goto(f'{APP}/admin.html#perguntas'); pg.wait_for_timeout(1800)
            sel = pg.locator('main select').first
            for v in [o.get_attribute('value') for o in sel.locator('option').all() if o.get_attribute('value')][:6]:
                sel.select_option(v); pg.wait_for_timeout(1200)
                for inativas in (False, True):
                    cx = pg.locator('main input[type=checkbox]').first
                    if cx.is_checked() != inativas:
                        cx.click(); pg.wait_for_timeout(900)
                    n = pg.locator('main tbody tr').count()
                    bd = sql(f"select count(*) from perguntas where checklist = '{v}'" + ('' if inativas else ' and ativo'))
                    CHECAGENS['n'] += 1
                    exigir(str(n) == bd, f'perguntas {v} inativas={inativas}: {n} x {bd}')
            out.append('Perguntas: Checklist × Mostrar inativas')
            return ' | '.join(out) + ' = banco'
        caso('Admin', 'Áreas padrinho (Unidade, Pesquisar) e Perguntas (Checklist, inativas)', 'desk', 'linhas = banco', admin_padrinho_perguntas)

        def admin_premiacoes_config():
            pg.goto(f'{APP}/admin.html#premiacoes'); pg.wait_for_timeout(2000)
            out = []
            for u in unidades:
                campo(pg, 'Unidade').select_option(u[0]); pg.wait_for_timeout(1600)
                txt = pg.locator('main').inner_text()
                exigir(pg.locator('main .erro').count() == 0, 'erro')
                out.append(u[1])
            CHECAGENS['n'] += 3
            return 'configuração das premiações abre por unidade sem erro: ' + ', '.join(out)
        caso('Admin', 'Premiações (setores participantes): filtro Unidade', 'desk', 'sem erro', admin_premiacoes_config)

        def admin_backups():
            pg.goto(f'{APP}/admin.html#backups'); pg.wait_for_timeout(2500)
            sel = pg.locator('select[aria-label="Filtrar histórico"]')
            out = []
            for v in [o.get_attribute('value') for o in sel.locator('option').all()]:
                sel.select_option(v); pg.wait_for_timeout(500)
                sec = pg.locator('section.cartao', has_text='Histórico de backups')
                n = sec.locator('tbody tr').count()
                bd = sql("select count(*) from historico_backups" + (f" where status = '{v}'" if v else ''))
                CHECAGENS['n'] += 1
                exigir(str(n) == bd or (bd == '0' and n == 0), f'backups {v}: {n} x {bd}')
                out.append(f'{v or "todos"}={n}')
            return 'Histórico de backups por situação: ' + ', '.join(out)
        caso('Admin', 'Backups: filtro do histórico', 'desk', 'linhas = banco', admin_backups)

        ctx.close()

        # ----------------------------------------------------------- CELULAR
        def celular():
            c, q = contexto(nav, b.ANDROID)
            entrar(q, 'edison.admin')
            testar_gestao(q, 'celular Matriz + 4º tri', {'unidade': 1, 'tri': 4})
            c.close()
            c, q = contexto(nav, b.ANDROID)
            testar_publico_mes(q, 'celular público Fabril', {'unidade': 2, 'mes_comp': f'{ANO}-12-01'})
            print_(q, '04_publico_celular_filtros')
            c.close()
            return 'filtros da Gestão e do Painel Público no celular = banco'
        caso('Celular', 'Filtros no Android', 'android', 'indicadores = banco', celular)
        nav.close()

    json.dump({'casos': b.resultados, 'erros_js': b.erros_js, 'checagens': CHECAGENS['n']}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_filtros.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO')
    print(f"\n{ap}/{len(b.resultados)} APROVADOS · {CHECAGENS['n']} conferências tela x banco · erros de JavaScript: {len(b.erros_js)}")
    for r in b.resultados:
        if r['status'] != 'APROVADO':
            print('  REPROVADO', r['grupo'], r['caso'], '→', r['obs'][:400])
    for e in b.erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
