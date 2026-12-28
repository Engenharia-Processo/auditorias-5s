"""Homologacao da v1.9.0: Gestao (Trimestres, Comparativo completo, cumprimento por auditor),
Relatorios (4 graficos de NC) e Admin > Indicadores.
Pre-requisito: bash testes/homologacao/preparar_v19.sh. Cada caso confere a tela com o banco.
Capturas em PRINTS_HOMOLOGACAO_v19/ e resultados em resultados_v19.json.
"""
import json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v19')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso, print_, entrar, campo, contexto, aba = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.campo, b.contexto, b.aba
OF = "Auditoria do Mês"


def fn(v):
    return '—' if v in ('', None) else f'{float(v):.3f}'.replace('.', ',')


def fpct(v):
    """Mesmo formato do app: 1 casa no maximo, virgula."""
    s = f'{round(float(v), 1):.1f}'.replace('.', ',')
    return (s[:-2] if s.endswith(',0') else s) + '%'


def gestao(x, f=None):
    x.goto(f'{APP}/painel.html'); x.wait_for_selector('.kpi', timeout=30000); x.wait_for_timeout(1200)
    if not x.locator('details.painel-filtros').evaluate('(d) => d.open'):
        x.locator('details.painel-filtros summary').click(); x.wait_for_timeout(500)
    x.get_by_role('button', name='Limpar filtros').click(); x.wait_for_timeout(1500)
    campo(x, 'Ano').select_option('2026'); x.wait_for_timeout(800)
    for rot, k in [('Unidade', 'unidade'), ('Trimestre', 'tri'), ('Semestre', 'sem'), ('Classificação', 'classif'), ('Tipo', 'tipo')]:
        if f and f.get(k):
            campo(x, rot).select_option(str(f[k])); x.wait_for_timeout(900)
    x.wait_for_timeout(2500)


def cartao(x, titulo):
    return x.locator('section.cartao', has=x.locator('h2', has_text=titulo)).first


def dados_grafico(x, titulo):
    return x.evaluate('''(t) => { const s = [...document.querySelectorAll('section.cartao')].find((e) => (e.querySelector('h2')?.textContent || '').startsWith(t));
      if (!s) return null; const c = s.querySelector('canvas'); const g = c && Chart.getChart(c); if (!g) return null;
      return { labels: g.data.labels, data: g.data.datasets[0].data, cor: g.data.datasets[0].backgroundColor, valores: g.options.plugins.valoresNoGrafico }; }''', titulo)


def relatorio(x, tipo='Anual', tipo_aud='', unidade='', mes=None):
    x.goto(f'{APP}/relatorio.html'); x.wait_for_selector('text=Gerar relatório'); x.wait_for_timeout(1000)
    campo(x, 'Relatório').select_option(label=tipo); x.wait_for_timeout(300)
    campo(x, 'Ano').select_option('2026')
    if mes:
        campo(x, 'Mês').select_option(str(mes))
    campo(x, 'Unidade').select_option(str(unidade)); x.wait_for_timeout(300)
    campo(x, 'Tipo').select_option(tipo_aud)
    cx = x.locator('label', has_text='Incluir fotos').locator('input')
    if cx.is_checked():
        cx.uncheck()
    x.get_by_role('button', name='Gerar relatório').click()
    x.wait_for_selector('.kpi', timeout=60000); x.wait_for_timeout(2500)


def w_aud(tipo='', unidade='', de='2026-01-01', ate='2026-12-01'):
    w = ["a.cancelada_em is null", f"a.competencia between '{de}' and '{ate}'"]
    if tipo:
        w.append(f"a.tipo_auditoria = '{tipo}'")
    if unidade:
        w.append(f"a.unidade_id = {unidade}")
    return ' and '.join(w)


def salvar_cfg(x, codigo, visivel, ordem, opcoes):
    st, _ = b.api(x, 'POST', '/rest/v1/rpc/salvar_configuracao_indicador', {'p_codigo': codigo, 'p_visivel': visivel, 'p_ordem': ordem, 'p_opcoes': opcoes})
    return st


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch()
        ctx, x = contexto(nav, b.DESK)
        entrar(x, 'edison.admin')

        # ------------------------------------------------------------ GESTAO
        def g1():
            gestao(x)
            abas = [t.inner_text().strip() for t in x.get_by_role('tab').all()]
            i = abas.index('Semestres')
            exigir(abas[i + 1] == 'Trimestres', f'ordem das abas: {abas}')
            aba(x, 'Trimestres'); x.wait_for_timeout(1500)
            exigir(x.locator('main .erro').count() == 0, 'erro na aba')
            # nota por unidade, 1º e 4º tri, conferida no banco
            linhas = cartao(x, 'Nota por unidade').locator('tbody tr').all()
            conf = []
            for l in linhas:
                nome = l.locator('td').first.inner_text().strip()
                for t, (de, ate) in {1: ('2026-01-01', '2026-03-01'), 4: ('2026-10-01', '2026-12-01')}.items():
                    bd = sql(f"select coalesce(round(avg(a.nota_final), 3)::text, '') from auditorias a join unidades u on u.id = a.unidade_id where {w_aud(OF, '', de, ate)} and u.nome = '{nome}'")
                    tela = l.locator(f'td[data-rotulo="{t}º tri/2026"]').inner_text().strip()
                    exigir(tela == fn(bd), f'{nome} {t}º tri: tela {tela} x banco {fn(bd)}')
                    conf.append(f'{nome} {t}º tri {tela}')
            print_(x, '01_gestao_trimestres', inteira=True)
            aba(x, 'Semestres'); x.wait_for_timeout(1200)
            sem = cartao(x, 'Nota por unidade').locator('thead th').all_inner_texts()
            exigir('1º sem/2026' in sem and '2º sem/2026' in sem and not any('tri' in s for s in sem), f'Semestres mudou: {sem}')
            aba(x, 'Trimestres'); x.wait_for_timeout(800)
            return f'aba logo depois de Semestres; {"; ".join(conf)} = banco; Semestres continua com 1º e 2º sem'
        caso('G1', 'Alternar Semestre e Trimestre', 'desk', 'aba nova, valores = banco, Semestres igual', g1)

        def g2():
            gestao(x)
            aba(x, 'Notas setoriais'); x.wait_for_timeout(1500)
            c = cartao(x, 'Comparativo completo')
            cab = [t.strip() for t in c.locator('thead th').all_inner_texts()]
            for col in ['Setor', 'Grupo', 'jan/2026', 'dez/2026', '1º TRI', '4º TRI', 'ANO', 'Média original', 'NC', 'Taxa NC']:
                exigir(any(col.lower() in h.lower() for h in cab), f'falta a coluna {col}: {cab}')
            exigir(x.locator('text=Histórico mensal por setor').count() == 0, 'tabela antiga continua')
            linhas = c.locator('tbody tr').all()
            notas = [float(l.locator('td[data-rotulo="ANO"]').inner_text().replace(',', '.')) for l in linhas]
            exigir(notas == sorted(notas, reverse=True), 'não está ordenado pela nota do ano')
            conf = []
            for l in [linhas[0], linhas[len(linhas) // 2], linhas[-1]]:
                txt = l.locator('td[data-rotulo="Setor"]').inner_text().replace('melhor', '').replace('pior', '').strip()
                nome, un = [t.strip() for t in txt.split('·')] if '·' in txt else (txt, None)
                r = sql(f"select round(avg(a.nota_final), 3), sum(a.qtd_nao_conforme), sum(a.qtd_conforme), round(avg(a.nota_final) filter (where a.competencia between '2026-01-01' and '2026-03-01'), 3) "
                        f"from auditorias a join setores s on s.id = a.setor_id join unidades u on u.id = a.unidade_id where {w_aud(OF)} and s.nome = '{nome}'" + (f" and u.nome = '{un}'" if un else '')).split('|')
                exigir(l.locator('td[data-rotulo="ANO"]').inner_text().strip() == fn(r[0]), f'{nome} ANO')
                exigir(l.locator('td[data-rotulo="NC"]').inner_text().strip() == r[1], f'{nome} NC {l.locator("td[data-rotulo=NC]").inner_text()} x {r[1]}')
                taxa = int(r[1]) / (int(r[1]) + int(r[2])) * 100
                exigir(l.locator('td[data-rotulo="Taxa NC"]').inner_text().strip() == fpct(taxa), f'{nome} taxa')
                exigir(l.locator('td[data-rotulo="1º TRI"]').inner_text().strip() == fn(r[3]), f'{nome} 1º TRI')
                conf.append(f'{nome}: ano {fn(r[0])}, {r[1]} NC, taxa {fpct(taxa)}')
            # cores pelas faixas padrao (9 e 7) e destaques
            cor = linhas[0].locator('td[data-rotulo="ANO"] .nota').evaluate('(e) => getComputedStyle(e).backgroundColor')
            exigir(cor in ('rgb(227, 244, 236)',), f'cor da faixa >= 9: {cor}')
            exigir(c.locator('.destaque-melhor').count() == 3 and c.locator('.destaque-pior').count() == 3, 'destaques')
            exigir(linhas[0].locator('.destaque-melhor').count() == 1 and linhas[-1].locator('.destaque-pior').count() == 1, 'destaque nas linhas certas')
            print_(x, '02_gestao_comparativo', inteira=True)
            return f'{len(linhas)} setores em ordem da nota do ano; ' + ' | '.join(conf) + '; 3 melhores e 3 piores marcados; cores = faixas'
        caso('G2', 'Comparativo completo (mapa de calor)', 'desk', 'colunas da imagem, valores = banco', g2)

        def g3():
            gestao(x, {'tri': 4, 'unidade': 1})
            aba(x, 'Notas setoriais'); x.wait_for_timeout(1500)
            c = cartao(x, 'Comparativo completo')
            cab = [t.strip() for t in c.locator('thead th').all_inner_texts()]
            exigir('out/2026' in cab and 'dez/2026' in cab and 'jan/2026' not in cab and '4º TRI' in cab and '1º TRI' not in cab and 'Período' in cab, f'cabeçalho com filtro: {cab}')
            nomes = c.locator('td[data-rotulo="Setor"]').all_inner_texts()
            n_bd = sql(f"select count(distinct a.setor_id) from auditorias a where {w_aud(OF, 1, '2026-10-01', '2026-12-01')}")
            exigir(len(nomes) == int(n_bd), f'{len(nomes)} setores x banco {n_bd}')
            return f'4º trimestre + Matriz: colunas out–dez, 4º TRI e Período; {len(nomes)} setores = banco'
        caso('G3', 'Comparativo com filtros de período e unidade', 'desk', 'segue os filtros', g3)

        def g4():
            gestao(x)
            aba(x, 'Auditores'); x.wait_for_timeout(1500)
            exigir(cartao(x, 'Cumprimento do cronograma por auditor planejado').count() == 1, 'gráfico ausente')
            d = dados_grafico(x, 'Cumprimento do cronograma por auditor planejado')
            bd = sql("select au.nome, count(*) filter (where c.status <> 'cancelada'), count(*) filter (where c.status = 'realizada' and a.auditor_id = c.auditor_id), "
                     "count(*) filter (where c.status = 'realizada' and a.auditor_id <> c.auditor_id) from cronograma c join auditores au on au.id = c.auditor_id "
                     "left join auditorias a on a.id = c.auditoria_id where c.competencia between '2026-01-01' and '2026-12-01' group by au.nome").splitlines()
            esp = {}
            for r in bd:
                nome, prog, feitas, outro = r.split('|')
                esp[f'{nome} · {feitas}/{prog}'] = (round(int(feitas) / int(prog) * 1000) / 10, int(outro))
            tela = dict(zip(d['labels'], d['data']))
            exigir(set(tela) == set(esp), f'rótulos {sorted(tela)} x banco {sorted(esp)}')
            for k, (v, _) in esp.items():
                exigir(abs(tela[k] - v) < 0.01, f'{k}: {tela[k]} x {v}')
            bruno = [k for k in esp if k.startswith('Bruno')][0]
            linha = cartao(x, 'Desempenho dos auditores').locator('tbody tr', has_text='Bruno Auditor')
            exigir(linha.locator('td[data-rotulo="Feitas por outro"]').inner_text().strip() == '1', 'Feitas por outro do Bruno')
            exigir(linha.locator('td[data-rotulo="Cumprimento"]').inner_text().strip() == fpct(esp[bruno][0]), 'coluna Cumprimento')
            print_(x, '03_gestao_cumprimento_auditor', inteira=True)
            return f'{"; ".join(f"{k} = {v[0]}%" for k, v in esp.items())}; Bruno: 1 feita por outro não conta, 1 cancelada fora'
        caso('G4', 'Cumprimento do cronograma por auditor', 'desk', 'só conta o que ele mesmo fez', g4)

        # ------------------------------------------------------------ RELATORIOS
        def nc_mes_bd(tipo='', unidade=''):
            r = dict(l.split('|') for l in sql(f"select extract(month from a.competencia)::int, sum(a.qtd_nao_conforme) from auditorias a where {w_aud(tipo, unidade)} group by 1").splitlines())
            return [int(r.get(str(m), 0)) for m in range(1, 13)]

        def r1():
            relatorio(x)
            titulos = [t.strip() for t in x.locator('.graficos-nc h2').all_inner_texts()]
            exigir(len(titulos) == 4 and titulos[0].startswith('Não conformidades por mês') and titulos[3].startswith('Setores com maior taxa'), f'{titulos}')
            m = dados_grafico(x, 'Não conformidades por mês'); t = dados_grafico(x, 'Não conformidades por trimestre')
            esp = nc_mes_bd()
            exigir(m['data'] == esp, f'por mês {m["data"]} x {esp}')
            exigir(t['data'] == [sum(esp[i:i + 3]) for i in (0, 3, 6, 9)], 'por trimestre')
            exigir(m['labels'][0] == 'JAN' and t['labels'] == ['1º TRI', '2º TRI', '3º TRI', '4º TRI'], 'rótulos')
            exigir(x.locator('text=Cumprimento do cronograma').count() == 0, 'cumprimento apareceu nos Relatórios')
            print_(x, '04_relatorio_nc_anual', inteira=True)
            return f'4 gráficos; por mês {esp}; por trimestre {t["data"]} = banco; cumprimento não aparece'
        caso('R1', 'NC por mês e por trimestre', 'desk', '= banco, todos os tipos', r1)

        def r2():
            relatorio(x, tipo_aud=OF, unidade=1)
            m = dados_grafico(x, 'Não conformidades por mês')
            esp = nc_mes_bd(OF, 1)
            exigir(m['data'] == esp, f'{m["data"]} x {esp}')
            q = dados_grafico(x, 'Setores com mais NC'); tx = dados_grafico(x, 'Setores com maior taxa de NC')
            bd = [l.split('|') for l in sql(f"select upper(s.nome), sum(a.qtd_nao_conforme), sum(a.qtd_conforme) from auditorias a join setores s on s.id = a.setor_id where {w_aud(OF, 1)} group by s.nome having sum(a.qtd_nao_conforme) > 0").splitlines()]
            por_qtd = sorted(bd, key=lambda r: (-int(r[1]), -int(r[1]) / (int(r[1]) + int(r[2])), r[0]))[:15]
            por_taxa = sorted(bd, key=lambda r: (-int(r[1]) / (int(r[1]) + int(r[2])), -int(r[1]), r[0]))[:15]
            exigir(q['labels'] == [r[0] for r in por_qtd] and q['data'] == [int(r[1]) for r in por_qtd], f'ranking quantidade {q["labels"][:3]} x {[r[0] for r in por_qtd][:3]}')
            exigir(tx['labels'] == [r[0] for r in por_taxa], 'ranking taxa (ordem)')
            for lab, v, r in zip(tx['labels'], tx['data'], por_taxa):
                exigir(abs(v - round(int(r[1]) / (int(r[1]) + int(r[2])) * 1000) / 10) < 0.01, f'taxa {lab}')
            return (f'Matriz + Auditoria do Mês: por mês = banco; 1º em quantidade {por_qtd[0][0]} ({por_qtd[0][1]} NC); '
                    f'1º em taxa {por_taxa[0][0]} ({tx["data"][0]}% = NC ÷ (C+NC)); 15 setores em cada ranking')
        caso('R2', 'Filtros de unidade e tipo + rankings', 'desk', 'rankings e taxa = banco', r2)

        def r3():
            relatorio(x, tipo='Mensal', mes=8)
            q = dados_grafico(x, 'Setores com mais NC')
            total = sql(f"select sum(a.qtd_nao_conforme) from auditorias a where {w_aud('', '', '2026-08-01', '2026-08-01')}")
            top = sql(f"select upper(s.nome), sum(a.qtd_nao_conforme) from auditorias a join setores s on s.id = a.setor_id where {w_aud('', '', '2026-08-01', '2026-08-01')} group by s.nome order by 2 desc, 1 limit 1").split('|')
            exigir(q['labels'][0].split(' · ')[0] == top[0] and q['data'][0] == int(top[1]), f'{q["labels"][0]} x {top}')
            m = dados_grafico(x, 'Não conformidades por mês')
            exigir(len(m['data']) == 12, 'mês continua com o ano inteiro')
            return f'relatório de agosto: ranking só de agosto ({total} NC; 1º {top[0]} com {top[1]}); gráfico por mês com o ano inteiro'
        caso('R3', 'Rankings seguem o período do relatório', 'desk', 'mensal = só o mês', r3)

        def r4():
            relatorio(x)
            x.emulate_media(media='print'); x.wait_for_timeout(1200)
            vis = x.locator('.graficos-nc canvas').evaluate_all('(l) => l.map((c) => [c.getBoundingClientRect().width, c.getBoundingClientRect().height])')
            exigir(len(vis) == 4 and all(w > 200 and h > 120 for w, h in vis), f'canvas na impressão: {vis}')
            x.pdf(path=os.path.join(b.PRINTS, '05_relatorio_impressao.pdf'), format='A4', print_background=True)
            x.emulate_media(media='screen')
            return f'na impressão os 4 gráficos aparecem com tamanho legível ({", ".join(f"{int(w)}×{int(h)}" for w, h in vis)} px); PDF gerado'
        caso('R4', 'Impressão dos gráficos', 'desk', 'legível no papel', r4)

        # ------------------------------------------------------------ ADMIN
        def a1():
            x.goto(f'{APP}/admin.html'); x.wait_for_timeout(2500)
            aba(x, 'Indicadores'); x.wait_for_timeout(1500)
            forms = x.locator('form.indicador-config').count()
            exigir(forms == 7, f'{forms} indicadores')
            f = x.locator('form.indicador-config[data-codigo="gestao_comparativo"]')
            f.get_by_role('button', name='+ Faixa').click()
            linhas = f.locator('.faixa-linha').all()
            ult = linhas[-1]
            ult.locator('input[type=number]').fill('8.5')
            ult.locator('input[type=color]').nth(0).evaluate("(e) => { e.value = '#ffe699'; e.dispatchEvent(new Event('input')); }")
            f.get_by_label('Destacar os N melhores e os N piores (0 = sem destaque)').fill('2')
            f.get_by_role('button', name='Salvar').click(); x.wait_for_timeout(2000)
            r = sql("select string_agg(f ->> 'de', ',' order by (f ->> 'de')::numeric desc), max(opcoes ->> 'destaque') from configuracao_indicadores, jsonb_array_elements(opcoes -> 'faixas') f where codigo = 'gestao_comparativo'")
            exigir(r == '9,8.5,7,0|2', f'gravado {r}')
            print_(x, '06_admin_indicadores', inteira=True)
            # aplicado na Gestao, depois de recarregar
            gestao(x); aba(x, 'Notas setoriais'); x.wait_for_timeout(1500)
            c = cartao(x, 'Comparativo completo')
            exigir(c.locator('.legenda-faixas .nota').count() == 4, 'legenda com 4 faixas')
            exigir(c.locator('.destaque-melhor').count() == 2, 'destaque 2')
            cel = sql(f"select round(avg(a.nota_final), 3) from auditorias a where {w_aud(OF)} group by a.setor_id having round(avg(a.nota_final), 3) >= 8.5 and round(avg(a.nota_final), 3) < 9 limit 1")
            if cel:
                cor = c.locator('td[data-rotulo="ANO"] .nota', has_text=fn(cel)).first.evaluate('(e) => getComputedStyle(e).backgroundColor')
                exigir(cor == 'rgb(255, 230, 153)', f'cor da faixa nova: {cor}')
            reg = sql("select count(*) from registro_acoes where acao = 'alterou a configuração do indicador'")
            return f'7 indicadores; faixa nova 8,5 e destaque 2 gravados e aplicados na Gestão depois de recarregar (nota {fn(cel)} com a cor nova); {reg} registro(s) no Registro de ações'
        caso('A1', 'Faixas, cores e destaque do mapa de calor', 'desk', 'grava, persiste e aplica', a1)

        def a2():
            st1 = salvar_cfg(x, 'relatorio_setores_nc', False, 3, {})
            st2 = salvar_cfg(x, 'relatorio_setores_taxa', True, 1, {'cor': '#1B3470', 'valores': False})
            salvar_cfg(x, 'relatorio_nc_mes', True, 2, {}); salvar_cfg(x, 'relatorio_nc_trimestre', True, 3, {})
            st3 = salvar_cfg(x, 'gestao_trimestres', True, 2, {})
            exigir(all(v in (200, 204) for v in (st1, st2, st3)), f'{st1} {st2} {st3}')
            relatorio(x)
            titulos = [t.strip() for t in x.locator('.graficos-nc h2').all_inner_texts()]
            exigir(len(titulos) == 3 and titulos[0].startswith('Setores com maior taxa') and not any(t.startswith('Setores com mais NC') for t in titulos), f'{titulos}')
            tx = dados_grafico(x, 'Setores com maior taxa de NC')
            exigir(tx['cor'] == '#1B3470' and tx['valores'] is False, f'{tx["cor"]} {tx["valores"]}')
            gestao(x)
            abas = [t.inner_text().strip() for t in x.get_by_role('tab').all()]
            exigir(abas[abas.index('Semestres') + 2] == 'Trimestres', f'posição 2: {abas}')
            salvar_cfg(x, 'gestao_trimestres', False, 2, {})
            gestao(x)
            exigir('Trimestres' not in [t.inner_text().strip() for t in x.get_by_role('tab').all()], 'aba não sumiu')
            return 'ocultar Setores com mais NC some do relatório; taxa vira o 1º gráfico, com cor nova e sem valores; Trimestres na posição 2 e depois oculta'
        caso('A2', 'Mostrar, ocultar e ordem', 'desk', 'aplicado nas abas', a2)

        def a3():
            for cod in ['gestao_comparativo', 'relatorio_setores_nc', 'relatorio_setores_taxa', 'gestao_trimestres', 'relatorio_nc_mes', 'relatorio_nc_trimestre']:
                st, _ = b.api(x, 'POST', '/rest/v1/rpc/restaurar_configuracao_indicador', {'p_codigo': cod})
                exigir(st in (200, 204), f'restaurar {cod}: {st}')
            dif = sql("select count(*) from configuracao_indicadores where visivel <> (padrao ->> 'visivel')::boolean or ordem <> (padrao ->> 'ordem')::int or opcoes <> padrao -> 'opcoes'")
            exigir(dif == '0', f'{dif} diferentes do padrão')
            gestao(x)
            abas = [t.inner_text().strip() for t in x.get_by_role('tab').all()]
            exigir(abas[abas.index('Semestres') + 1] == 'Trimestres', 'aba voltou')
            return 'Restaurar padrão volta os 6 indicadores alterados; aba Trimestres de volta depois de Semestres'
        caso('A3', 'Restaurar padrão', 'desk', 'tudo como no início', a3)

        def a4():
            c2, y = contexto(nav, b.DESK)
            entrar(y, 'eva.analista')
            y.goto(f'{APP}/admin.html'); y.wait_for_timeout(2500)
            exigir(y.get_by_role('tab', name='Indicadores', exact=True).count() == 0, 'analista sem permissão vê a aba')
            st, _ = b.api(y, 'POST', '/rest/v1/rpc/salvar_configuracao_indicador', {'p_codigo': 'gestao_trimestres', 'p_visivel': False, 'p_ordem': 1, 'p_opcoes': {}})
            exigir(st in (401, 403), f'servidor aceitou: {st}')
            st2, rows = b.api(y, 'GET', '/rest/v1/configuracao_indicadores?select=codigo')
            exigir(st2 == 200 and len(rows) == 7, 'leitura')
            sql("insert into usuarios_permissoes (usuario_id, permissao, nivel) select id, 'indicadores', 'editar' from usuarios where login = 'eva.analista'")
            y.goto(f'{APP}/admin.html'); y.wait_for_timeout(2500)
            tem = y.get_by_role('tab', name='Indicadores', exact=True).count()
            sql("delete from usuarios_permissoes where permissao = 'indicadores'")
            c2.close()
            exigir(tem == 1, 'com a permissão a aba não apareceu')
            return f'sem a permissão: sem a aba e o servidor recusa ({st}); lê as configurações; com Indicadores: configurar a aba aparece'
        caso('A4', 'Permissão de acesso', 'desk', 'só quem tem a permissão', a4)

        def c_celular():
            c3, y = contexto(nav, b.ANDROID)
            entrar(y, 'edison.admin')
            gestao(y); aba(y, 'Notas setoriais'); y.wait_for_timeout(1500)
            caixa = cartao(y, 'Comparativo completo').locator('.tabela-rolagem')
            rola = caixa.evaluate('(e) => e.scrollWidth > e.clientWidth')
            largura = y.evaluate('() => document.documentElement.scrollWidth <= window.innerWidth + 1')
            print_(y, '07_celular_comparativo')
            aba(y, 'Auditores'); y.wait_for_timeout(1200)
            exigir(dados_grafico(y, 'Cumprimento do cronograma por auditor planejado') is not None, 'gráfico no celular')
            relatorio(y)
            n = y.locator('.graficos-nc canvas').count()
            print_(y, '08_celular_relatorio', inteira=True)
            y.goto(f'{APP}/admin.html'); y.wait_for_timeout(2500); aba(y, 'Indicadores'); y.wait_for_timeout(1200)
            pagina_ok = y.evaluate('() => document.documentElement.scrollWidth <= window.innerWidth + 1')
            print_(y, '09_celular_admin_indicadores')
            c3.close()
            exigir(rola and largura and n == 4 and pagina_ok, f'rola {rola} largura {largura} graficos {n} admin {pagina_ok}')
            return 'Comparativo rola dentro da caixa sem alargar a página; gráfico de cumprimento e 4 gráficos de NC aparecem; Admin › Indicadores cabe na tela'
        caso('M1', 'Celular', 'android', 'telas novas no celular', c_celular)
        ctx.close()
        nav.close()

    json.dump({'casos': b.resultados, 'erros_js': b.erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v19.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(b.resultados)} APROVADOS · erros de JavaScript: {len(b.erros_js)}')
    for r in b.resultados:
        print(' ', r['status'], r['grupo'], r['ambiente'], '|', r['obs'][:400])
    for e in b.erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
