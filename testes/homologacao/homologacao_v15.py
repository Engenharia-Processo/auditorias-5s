"""Homologacao da v1.5.0 (autoauditoria pelo Painel Publico, indicadores, consolidacao
e ajuste de nota) no ambiente local. Pre-requisito: bash testes/homologacao/preparar_v15.sh
Gera capturas em PRINTS_HOMOLOGACAO_v15/ e resultados em resultados_v15.json.
Cada caso confere a tela E o banco.
"""
import json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402  (reaproveita os utilitarios da v1.4)
from playwright.sync_api import sync_playwright  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v15')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso_original, print_, entrar, campo, kpi, fnota, contexto, aba = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.campo, b.kpi, b.fnota, b.contexto, b.aba
# v1.7: o ajuste manual da nota foi retirado por decisao do Administrador Mestre (agora a nota
# muda corrigindo respostas). Os casos da v1.5 sobre o ajuste manual sao registrados como
# SUBSTITUIDOS; o comportamento equivalente e testado em homologacao_v17.py.
SUBSTITUIDOS = ('24.', '25-26.', '27.', '28.', '29.', '30.', '31.')


def caso(grupo, nome, amb, esperado, fn):
    if grupo.startswith(SUBSTITUIDOS):
        b.resultados.append({'grupo': grupo, 'caso': nome, 'ambiente': amb, 'esperado': esperado, 'status': 'SUBSTITUÍDO',
                             'obs': 'Ajuste manual de nota retirado na v1.7; equivalente testado em homologacao_v17.py (correção de respostas)'})
        print('SUBSTITUIDO', grupo, '·', nome)
        return
    caso_original(grupo, nome, amb, esperado, fn)
MES = "date_trunc('month', now() at time zone 'America/Sao_Paulo')::date"
NOME = 'Marina Colaboradora'
st = {}


def sql_mestre(q):
    """Consulta pelas views com o usuario Mestre (as views filtram pelas unidades de quem consulta)."""
    import subprocess
    pre = ("select set_config('request.jwt.claims', json_build_object('sub', (select id from usuarios where administrador_mestre), 'role', 'authenticated')::text, false) \\g /dev/null\n"
           "set role authenticated;\n")
    r = subprocess.run(['psql', '-h', '/tmp', '-p', '5435', '-U', 'postgres', '-d', 'homolog', '-At', '-q'], input=pre + q + ';\n', capture_output=True, text=True, check=True)
    return r.stdout.strip()


def num(t):
    return float(t.replace('.', '').replace(',', '.').replace('%', '').strip())


def autoauditoria(pg, unidade, setor, nome=NOME, nc=1, sem_obs=False, foto=None):
    pg.goto(f'{APP}/autoauditoria.html'); pg.wait_for_selector('text=Abrir o formulário do setor')
    campo(pg, 'Unidade').select_option(label=unidade)
    campo(pg, 'Setor').select_option(label=setor)
    campo(pg, 'Seu nome').fill(nome)
    pg.get_by_role('button', name='Abrir o formulário do setor').click()
    pg.wait_for_selector('.pergunta')
    cards = pg.locator('.pergunta').all()
    for i, c in enumerate(cards):
        if i < nc:
            c.get_by_role('button', name='Não conforme').click()
            if not sem_obs:
                c.locator('textarea').fill(f'Item {i + 1} fora do padrão (homologação)')
        else:
            c.get_by_role('button', name='Conforme', exact=True).click()
    if foto:
        print_(pg, foto, inteira=True)
    pg.get_by_role('button', name='Concluir e registrar a autoauditoria').click()
    pg.wait_for_timeout(1500)
    return len(cards)


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        pub_ctx, pub = contexto(nav, b.DESK)
        pub.goto(f'{APP}/publico.html'); pub.wait_for_selector('.kpi'); pub.wait_for_timeout(1500)

        def t1():
            nav_ = [a.inner_text().strip() for a in pub.locator('.cabecalho nav a').all()]
            # v1.10 acrescentou o botão Padrões 5S logo depois (Parte 1 aprovada); os dois botões anteriores seguem iguais
            exigir(nav_[:2] == ['Painel público', 'Realizar autoauditoria'] and nav_[2:] in ([], ['Padrões 5S']), f'menu: {nav_}')
            print_(pub, '01_botao_realizar_autoauditoria')
            return 'botão ao lado de "Painel público", sem login'
        caso('1. Botão', 'REALIZAR AUTOAUDITORIA ao lado do Painel Público', 'desk', 'botão visível', t1)

        def t2():
            pub.get_by_role('link', name='Realizar autoauditoria').click(); pub.wait_for_selector('text=Abrir o formulário do setor')
            exigir('index.html' not in pub.url, 'pediu login')
            print_(pub, '02_autoauditoria_identificacao')
            return 'abre sem login'
        caso('2. Acesso', 'Abre sem login nem código', 'desk', 'formulário de identificação', t2)

        def t3():
            campo(pub, 'Unidade').select_option(label='Matriz'); pub.wait_for_timeout(300)
            tela = sorted(o.inner_text() for o in campo(pub, 'Setor').locator('option').all()[1:])
            bd = sql("select string_agg(nome, '|' order by nome) from setores where unidade_id = 1 and ativo and classificacao = 'Áreas de Suporte'").split('|')
            exigir(tela == sorted(bd), f'tela {tela} x banco {bd}')
            return f'{len(tela)} áreas de suporte da Matriz = banco (operacionais e comuns não aparecem)'
        caso('3. Setores', 'Só áreas de suporte da unidade', 'desk', 'lista = banco', t3)

        def t4():
            campo(pub, 'Setor').select_option(label='TI'); campo(pub, 'Seu nome').fill(NOME)
            pub.get_by_role('button', name='Abrir o formulário do setor').click(); pub.wait_for_selector('.pergunta')
            n = pub.locator('.pergunta').count()
            bd = sql("select count(*) from perguntas p join setores s on s.checklist = p.checklist where s.unidade_id = 1 and s.nome = 'TI' and p.ativo")
            exigir(str(n) == bd, f'{n} x {bd}')
            # v1.6: a autoauditoria passou a aceitar fotos (camera e galeria em cada item)
            exigir(pub.locator('input[type=file][capture]').count() == n, 'envio de foto em cada item')
            return f'{n} itens = formulário oficial do setor, com fotos por item (v1.6)'
        caso('4. Formulário', 'Mesmo formulário da auditoria oficial', 'desk', 'itens = banco', t4)

        def t5():
            antes = sql('select count(*) from auditorias')
            c = pub.locator('.pergunta').first
            c.get_by_role('button', name='Não conforme').click()
            for x in pub.locator('.pergunta').all()[1:]:
                x.get_by_role('button', name='Conforme', exact=True).click()
            pub.get_by_role('button', name='Concluir e registrar a autoauditoria').click(); pub.wait_for_timeout(1200)
            exigir(sql('select count(*) from auditorias') == antes, 'gravou sem descrição')
            exigir('pendente' in (c.get_attribute('class') or ''), 'não destacou')
            print_(pub, '03_nc_sem_descricao')
            return 'NC sem descrição: bloqueado e destacado; nada gravado'
        caso('5. Validação', 'Não conformidade exige descrição', 'desk', 'bloqueia', t5)

        def t6():
            pub.locator('.pergunta').first.locator('textarea').fill('Cabos soltos atrás do rack')
            pub.get_by_role('button', name='Concluir e registrar a autoauditoria').click()
            pub.wait_for_selector('text=Autoauditoria registrada', timeout=15000)
            r = sql(f"select tipo_auditoria||'|'||origem||'|'||colaborador_nome||'|'||(usuario_id is null)||'|'||(auditor_id is null)||'|'||(competencia={MES})||'|'||nota||'|'||qtd_conforme||'|'||qtd_nao_conforme||'|'||id from auditorias where origem='painel_publico' order by criado_em desc limit 1").split('|')
            exigir(r[:6] == ['Auto Auditoria', 'painel_publico', NOME, 'true', 'true', 'true'], f'{r}')
            st['auto_id'] = r[9]; st['auto_nota'] = r[6]
            esperado = round(int(r[7]) / (int(r[7]) + int(r[8])) * 10, 3)
            exigir(abs(float(r[6]) - esperado) < 0.0005, f'nota {r[6]} x {esperado}')
            exigir(fnota(r[6]) in pub.inner_text('main'), 'nota na tela')
            print_(pub, '04_autoauditoria_registrada')
            return f'gravada como Auto Auditoria/Painel Público, mês atual, nota {fnota(r[6])} = C/(C+NC)×10'
        caso('6-7. Registro e nota', 'Grava tipo, origem, data, mês e nota pela regra oficial', 'desk', 'banco = regra', t6)

        def t8():
            pub.goto(f'{APP}/publico.html'); pub.wait_for_selector('.kpi'); pub.wait_for_timeout(2000)
            campo(pub, 'Unidade').select_option(label='Matriz'); pub.wait_for_timeout(800)
            linha = pub.locator('tr', has=pub.locator('td[data-rotulo=Setor]', has_text=re.compile('^TI$')))
            exigir('Autoauditoria' in linha.locator('td[data-rotulo="Origem do resultado"]').inner_text(), 'marcador')
            nota = linha.locator('td[data-rotulo=Nota]').inner_text()
            bd = sql(f"select nota_auto from vw_publico_setores where setor = 'TI' and unidade_id = 1 and competencia = {MES}")
            exigir(nota == fnota(bd), f'{nota} x {bd}')
            exigir(NOME not in pub.inner_text('body'), 'nome do colaborador exposto')
            pub.locator('tr', has_text='TI').first.scroll_into_view_if_needed()
            print_(pub, '05_publico_marcador_autoauditoria', inteira=True)
            return f'TI: farol "Autoauditoria", nota provisória {nota} = banco; nome do colaborador não aparece'
        caso('8-9-11. Painel Público', 'Marcador Autoauditoria, nota provisória e sem dados pessoais', 'desk', 'tela = banco', t8)

        def t10():
            aba(pub, 'Histórico'); pub.wait_for_selector('text=Histórico de autoauditorias'); pub.wait_for_timeout(1200)
            campo(pub, 'Origem').select_option(label='Só autoauditorias'); pub.wait_for_timeout(500)
            n = pub.locator('tbody tr').count()
            bd = sql(f"select count(*) from vw_publico_historico where unidade_id = 1 and identificacao = 'Autoauditoria' and competencia = {MES}")
            exigir(str(n) == bd, f'{n} x {bd}')
            print_(pub, '06_publico_historico')
            return f'{n} autoauditorias da Matriz no mês = banco'
        caso('10. Histórico público', 'Consulta posterior das autoauditorias', 'desk', 'lista = banco', t10)

        def t12():
            # auditoria oficial programada no TI, feita pela auditora do cronograma (pelo app, como em producao)
            crono = sql(f"with x as (insert into cronograma (unidade_id, competencia, setor_id, classificacao, data_programada, auditor_id, tipo_auditoria) select 1, {MES}, s.id, s.classificacao, current_date, au.id, 'Auditoria do Mês' from setores s, auditores au where s.unidade_id=1 and s.nome='TI' and au.nome='Ana Auditora' returning id) select id from x").splitlines()[0]
            st['crono'] = crono
            c, q = contexto(nav, b.DESK)
            entrar(q, 'ana.auditora')
            q.goto(f'{APP}/auditar.html'); q.wait_for_timeout(2500)
            r = b.api(q, 'POST', '/rest/v1/rpc/registrar_auditoria', {'dados': {'id': '00000000-0000-4000-8000-00000000a015', 'unidade_id': 1,
                'setor_id': int(sql("select id from setores where unidade_id=1 and nome='TI'")), 'tipo_auditoria': 'Auditoria do Mês', 'responsavel': 'Resp TI', 'cronograma_id': int(crono),
                'respostas': json.loads(sql("select json_agg(json_build_object('pergunta_id', p.id, 'resultado', case when p.ordem<=2 then 'NC' else 'C' end, 'observacao', case when p.ordem<=2 then 'achado' end, 'imagens', '[]'::json) order by p.ordem) from perguntas p join setores s on s.checklist=p.checklist where s.unidade_id=1 and s.nome='TI' and p.ativo"))}})
            c.close()
            exigir(r[0] in (200, 204), f'registro oficial: {r}')
            st['oficial'] = '00000000-0000-4000-8000-00000000a015'
            sql(f"update competencias set resultados_publicados = true where unidade_id = 1 and competencia = {MES}")
            pub.goto(f'{APP}/publico.html'); pub.wait_for_selector('.kpi'); pub.wait_for_timeout(2000)
            linha = pub.locator('tr', has=pub.locator('td[data-rotulo=Setor]', has_text=re.compile('^TI$')))
            exigir('Auditoria oficial do mês' in linha.locator('td[data-rotulo="Origem do resultado"]').inner_text(), 'não prevaleceu')
            nf = sql(f"select nota_final from auditorias where id = '{st['oficial']}'")
            exigir(fnota(nf) in linha.inner_text(), f'nota oficial {nf} na linha {linha.inner_text()}')
            exigir(sql(f"select count(*) from auditorias where id = '{st['auto_id']}' and cancelada_em is null") == '1', 'autoauditoria apagada')
            print_(pub, '07_publico_oficial_prevalece', inteira=True)
            return f'TI passou a mostrar "Auditoria oficial do mês" com nota {fnota(nf)}; a autoauditoria continua no banco e no histórico'
        caso('12-13. Prevalência', 'Auditoria oficial do mês prevalece sem excluir a autoauditoria', 'desk', 'oficial na tela', t12)

        def t14():
            pub.locator('text=Autoauditorias realizadas × Auditorias do mês').first.scroll_into_view_if_needed()
            dados = pub.evaluate("""() => { const c = [...document.querySelectorAll('canvas')].map((x) => Chart.getChart(x)).find((g) => g && g.data.datasets[0]?.label === 'Autoauditorias realizadas');
              return c ? [c.data.labels, c.data.datasets[0].data, c.data.datasets[1].data] : null; }""")
            exigir(dados, 'gráfico não encontrado')
            i = dados[0].index('Matriz')
            auto = sql(f"select count(*) from auditorias where unidade_id = 1 and tipo_auditoria = 'Auto Auditoria' and cancelada_em is null and competencia = {MES} and setor_id in (select id from setores where classificacao='Áreas de Suporte')")
            prog = sql(f"select count(*) from vw_publico_setores where unidade_id = 1 and competencia = {MES} and data_programada is not null")
            exigir(str(dados[1][i]) == auto and str(dados[2][i]) == prog, f'gráfico {dados} x banco auto {auto} prog {prog}')
            print_(pub, '08_publico_grafico_auto_x_oficial')
            return f'Matriz: {auto} autoauditorias × {prog} oficiais programadas = banco (valores nas barras)'
        caso('14. Gráfico público', 'AUTOAUDITORIAS REALIZADAS X AUDITORIAS DO MÊS', 'desk', 'valores = banco', t14)

        def t22():
            aba(pub, 'Notas setoriais'); pub.wait_for_timeout(2500)
            exigir(pub.locator('text=Resultados consolidados').count() > 0, 'sem consolidação')
            print_(pub, '09_publico_consolidacao', inteira=True)
            return 'Departamento Técnico no Painel Público (meses liberados)'
        caso('22. Consolidação pública', 'Departamento Técnico no Painel Público', 'desk', 'cartão visível', t22)

        # ---------------------------------------- GESTAO (Mestre)
        ctx, pg = contexto(nav, b.DESK)
        entrar(pg, 'edison.admin')
        pg.goto(f'{APP}/painel.html'); pg.wait_for_selector('.kpi', timeout=30000); pg.wait_for_timeout(2500)
        campo(pg, 'Unidade').select_option(label='Matriz'); pg.wait_for_timeout(3000)

        def t15():
            aba(pg, 'Autoauditorias'); pg.wait_for_timeout(1500)
            sup = int(sql("select count(*) from setores where unidade_id=1 and ativo and classificacao='Áreas de Suporte'"))
            meses = 12
            exigir(kpi(pg, 'Autoauditorias previstas') == str(sup * meses), f"previstas {kpi(pg, 'Autoauditorias previstas')} x {sup * meses}")
            real = sql("select count(*) from auditorias a join setores s on s.id=a.setor_id where a.unidade_id=1 and a.tipo_auditoria='Auto Auditoria' and a.cancelada_em is null and s.classificacao='Áreas de Suporte' and s.ativo and extract(year from a.competencia)=extract(year from now())")
            exigir(kpi(pg, 'Autoauditorias realizadas') == real, f"realizadas {kpi(pg, 'Autoauditorias realizadas')} x {real}")
            fez = sql("select count(distinct a.setor_id) from auditorias a join setores s on s.id=a.setor_id where a.unidade_id=1 and a.tipo_auditoria='Auto Auditoria' and a.cancelada_em is null and s.classificacao='Áreas de Suporte' and s.ativo and extract(year from a.competencia)=extract(year from now())")
            exigir(kpi(pg, 'Áreas que realizaram') == fez, 'áreas que realizaram')
            print_(pg, '10_gestao_autoauditorias', inteira=True)
            return f'previstas {sup * meses}, realizadas {real}, áreas que realizaram {fez}: tudo = banco'
        caso('15-16. Gestão Autoauditorias', 'Indicadores de autoauditorias', 'desk', 'KPIs = banco', t15)

        def t17():
            aba(pg, 'Auditores'); pg.wait_for_timeout(1500)
            bd = sql("select string_agg(au.nome||':'||n, '|' order by n desc, au.nome) from (select auditor_id, count(*) n from auditorias where unidade_id=1 and tipo_auditoria='Auditoria do Mês' and cronograma_id is not null and cancelada_em is null and extract(year from competencia)=extract(year from now()) group by 1) x join auditores au on au.id=x.auditor_id")
            linhas = pg.locator('section.cartao', has_text='Ranking de auditorias realizadas por auditor').locator('tbody tr').all()
            tela = '|'.join(f"{l.locator('td[data-rotulo=Auditor]').inner_text()}:{l.locator('td[data-rotulo=\"Auditorias realizadas\"]').inner_text()}" for l in linhas)
            exigir(tela == bd, f'tela {tela} x banco {bd}')
            sem = sql("select count(*) from auditorias where unidade_id=1 and tipo_auditoria='Auditoria do Mês' and cronograma_id is null and extract(year from competencia)=extract(year from now())")
            print_(pg, '11_gestao_ranking_auditores', inteira=True)
            return f'ranking = banco ({tela}); {sem} oficial(is) sem cronograma e as autoauditorias ficaram de fora'
        caso('17. Ranking', 'RANKING DE AUDITORIAS REALIZADAS POR AUDITOR só com oficiais programadas e concluídas', 'desk', 'tela = banco', t17)

        def t18():
            pos = [l.inner_text() for l in pg.locator('section.cartao', has_text='Ranking de auditorias realizadas por auditor').locator('td[data-rotulo="Posição"]').all()]
            qt = [l.inner_text() for l in pg.locator('section.cartao', has_text='Ranking de auditorias realizadas por auditor').locator('td[data-rotulo="Auditorias realizadas"]').all()]
            for i in range(1, len(qt)):
                if qt[i] == qt[i - 1]:
                    exigir(pos[i].split('º')[0] == pos[i - 1].split('º')[0] and 'empate' in pos[i], f'empate {pos}')
            # confere a regra de empate com a mesma funcao em dados controlados
            r = pg.evaluate("""() => { const l = [{total: 5}, {total: 5}, {total: 3}]; let pos = 0, ant = null; for (const x of l) { if (x.total !== ant) { pos++; ant = x.total; } x.pos = pos; } return l.map((x) => x.pos); }""")
            exigir(r == [1, 1, 2], f'{r}')
            return f'posições {pos}: quantidades iguais na mesma posição (ranking denso)'
        caso('18. Empates', 'Empates mostrados na mesma posição', 'desk', 'mesma posição', t18)

        def t19():
            aba(pg, 'Visão geral'); pg.wait_for_timeout(1500)
            pg.locator('text=Itens dos formulários com maior incidência de não conformidades').first.scroll_into_view_if_needed()
            g = pg.evaluate("""() => { const c = [...document.querySelectorAll('canvas')].map((x) => Chart.getChart(x)).find((g) => g && g.data.datasets[0]?.label === 'Não conformidades' && g.config.type === 'bar' && g.data.datasets.length === 1);
              return c ? [c.data.labels, c.data.datasets[0].data] : null; }""")
            exigir(g, 'gráfico')
            bd = sql("select string_agg(n::text, ',' order by n desc, ordem) from (select p.id, p.ordem, sum(qtd_nao_conforme) n from (select r.pergunta_id, count(*) filter (where r.resultado='NC') qtd_nao_conforme from respostas r join auditorias a on a.id=r.auditoria_id where a.unidade_id=1 and a.cancelada_em is null and a.tipo_auditoria='Auditoria do Mês' and extract(year from a.competencia)=extract(year from now()) group by 1) v join perguntas p on p.id=v.pergunta_id group by 1,2 having sum(qtd_nao_conforme)>0 order by n desc, p.ordem limit 15) x")
            exigir(','.join(str(x) for x in g[1]) == bd, f'tela {g[1]} x banco {bd}')
            print_(pg, '12_gestao_nc_por_item', inteira=False)
            return f'15 itens com mais NC (só oficiais) = banco: {g[1][:5]}…'
        caso('19-20. NC por item', 'Gráfico vertical de itens com maior incidência de NC (só oficiais)', 'desk', 'valores = banco', t19)

        def t21():
            aba(pg, 'Notas setoriais'); pg.wait_for_timeout(1500)
            card = pg.locator('section.cartao', has_text='Resultados consolidados')
            exigir(card.count() > 0, 'cartão')
            bd = sql_mestre("select situacao||':'||coalesce(nota::text,'') from vw_consolidacoes where unidade_id=1 and competencia='2026-11-01'")
            cel = card.locator('td[data-rotulo="nov/26"], td[data-rotulo="nov/2026"]').first.inner_text() if card.locator('td[data-rotulo="nov/26"], td[data-rotulo="nov/2026"]').count() else ''
            sit, nota = bd.split(':')
            exigir((sit == 'Definitiva' and cel == fnota(nota)) or (sit == 'Pendente' and 'pendente' in cel), f'tela {cel!r} x banco {bd}')
            cur = sql_mestre(f"select situacao from vw_consolidacoes where unidade_id=1 and competencia={MES}")
            card.scroll_into_view_if_needed(); print_(pg, '13_gestao_consolidacao')
            return f'nov/26 {sit} {cel} = banco; mês atual {cur} (nem todos os 4 setores auditados)'
        caso('21. Consolidação', 'Departamento Técnico = média dos 4 setores; pendente até todos terem nota', 'desk', 'tela = banco', t21)

        def t32():
            campo(pg, 'Tipo').select_option(label='Auto Auditoria'); pg.wait_for_timeout(3000)
            aba(pg, 'Histórico'); pg.wait_for_timeout(1000)
            n = kpi(pg, 'Auditorias registradas') if pg.locator('.kpi .rotulo', has_text='Auditorias registradas').count() else None
            campo(pg, 'Tipo').select_option(label='Todos'); pg.wait_for_timeout(2500)
            return 'filtro Tipo separa Auto Auditoria e Auditoria do Mês' + (f' ({n})' if n else '')
        caso('32. Filtros', 'Tipo identifica Auto Auditoria x Auditoria do Mês', 'desk', 'filtro funciona', t32)

        # ---------------------------------------- FECHAMENTO E AJUSTE DE NOTA
        def t23():
            pg.goto(f'{APP}/admin.html#fechamento'); pg.wait_for_selector('text=Fechamento do mês'); pg.wait_for_timeout(1500)
            campo(pg, 'Unidade').select_option(label='Matriz'); pg.wait_for_timeout(1500)
            pg.locator('tbody tr').first.locator('td[data-rotulo="Auditorias do Mês"] button').click()
            pg.wait_for_selector('text=Clique numa auditoria'); pg.wait_for_timeout(800)
            n = pg.locator('section.cartao', has_text='Clique numa auditoria').locator('tbody tr').count()
            bd = sql(f"select count(*) from auditorias where unidade_id = 1 and competencia = {MES} and cancelada_em is null")
            exigir(str(n) == bd, f'{n} x {bd}')
            print_(pg, '14_fechamento_lista_auditorias', inteira=True)
            linha = pg.locator('tr.clicavel', has=pg.locator('td[data-rotulo=Setor]', has_text=re.compile('^TI$'))).filter(has_text='Auditoria oficial').first
            linha.click(); pg.wait_for_selector('.modal'); pg.wait_for_timeout(1500)
            exigir('Detalhe da auditoria' in pg.inner_text('.modal') and pg.get_by_role('button', name='Corrigir respostas').count() == 1, 'detalhe/botão')
            print_(pg, '15_fechamento_detalhe')
            return f'{n} auditorias do mês = banco; clique abre o detalhe com "Corrigir respostas" (v1.7)'
        caso('23. Fechamento', 'Auditoria do Fechamento abre em detalhe', 'desk', 'lista = banco; detalhe abre', t23)

        def t24():
            pg.get_by_role('button', name='Ajustar nota').click(); pg.wait_for_selector('text=Salvar ajuste')
            pg.get_by_label('Nova nota').fill('9.5')
            pg.get_by_role('button', name='Salvar ajuste').click(); pg.wait_for_timeout(800)
            exigir(sql("select count(*) from historico_notas") == '0', 'salvou sem justificativa')
            pg.get_by_label('Justificativa').fill('curto'); pg.get_by_role('button', name='Salvar ajuste').click(); pg.wait_for_timeout(800)
            exigir(sql("select count(*) from historico_notas") == '0', 'salvou com 5 letras')
            print_(pg, '16_ajuste_sem_justificativa')
            return 'sem justificativa (ou com menos de 10 caracteres) não salva'
        caso('24. Justificativa', 'Ajuste exige justificativa', 'desk', 'bloqueia', t24)

        def t25():
            antes = sql(f"select nota from auditorias where id = '{st['oficial']}'")
            pg.get_by_label('Justificativa').fill('Item 2 avaliado errado: o cabo estava identificado')
            pg.get_by_role('button', name='Salvar ajuste').click(); pg.wait_for_selector('text=Histórico de ajustes da nota', timeout=15000); pg.wait_for_timeout(800)
            r = sql(f"select nota||'|'||nota_registrada||'|'||nota_ajustada from auditorias where id = '{st['oficial']}'").split('|')
            exigir(r[0] == '9.500' and r[1] == antes and r[2] == 'true', f'{r} antes {antes}')
            pg.get_by_role('button', name='Ajustar nota').click(); pg.wait_for_selector('text=Salvar ajuste')
            pg.get_by_label('Nova nota').fill('9.25'); pg.get_by_label('Justificativa').fill('Revisão com a supervisão do setor de TI')
            pg.get_by_role('button', name='Salvar ajuste').click(); pg.wait_for_selector('text=Histórico de ajustes da nota (2)', timeout=15000); pg.wait_for_timeout(800)
            itens = [x.inner_text() for x in pg.locator('.historico-notas li').all()]
            exigir(fnota(antes) + ' → 9,500' in itens[0] and '9,500 → 9,250' in itens[1] and 'Edison' in itens[0], f'{itens}')
            print_(pg, '17_ajuste_historico', inteira=True)
            return f'nota registrada {fnota(antes)} preservada; ajustes 9,500 e 9,250 em ordem, com responsável, data e justificativa'
        caso('25-26. Ajuste e histórico', 'Nota ajustada, nota original preservada, histórico cronológico', 'desk', 'banco e tela', t25)

        def t31():
            pg.goto(f'{APP}/relatorio.html'); pg.wait_for_selector('text=Gerar relatório'); pg.wait_for_timeout(1200)
            campo(pg, 'Unidade').select_option(label='Matriz')
            pg.get_by_role('button', name='Gerar relatório').click(); pg.wait_for_selector('.kpi', timeout=30000); pg.wait_for_timeout(2500)
            txt = pg.inner_text('main')
            exigir('Autoauditoria pelo Painel Público: ' + NOME in txt, 'origem no relatório')
            exigir('Nota ajustada (registrada:' in txt, 'ajuste no relatório')
            print_(pg, '19_relatorio_origem_ajuste')
            return 'relatório mostra a autoauditoria do Painel Público (com quem fez) e a nota ajustada'
        caso('31. Relatórios', 'Origem e ajuste nos relatórios', 'desk', 'visível', t31)

        # ---------------------------------------- PERMISSAO DO AJUSTE
        def t28():
            c, q = contexto(nav, b.DESK)
            entrar(q, 'eva.analista')
            r = b.api(q, 'POST', '/rest/v1/rpc/ajustar_nota_auditoria', {'p_auditoria': st['oficial'], 'p_nota': 1, 'p_motivo': 'Tentativa sem permissão'})
            c.close()
            exigir(r[0] in (401, 403), f'{r}')
            exigir(sql(f"select nota from auditorias where id = '{st['oficial']}'") == '9.250', 'nota mudou')
            return f'Analista sem permissão: servidor recusa ({r[0]})'
        caso('28. Sem permissão', 'Analista sem "Auditorias: Administrar" não ajusta', 'desk', 'recusado', t28)

        def t29():
            pg.goto(f'{APP}/admin.html#permissoes'); pg.wait_for_selector('text=Gerenciar acessos'); pg.wait_for_timeout(1200)
            campo(pg, 'Usuário').select_option(label='Eva Analista · Analista'); pg.wait_for_selector('.editor-acesso'); pg.wait_for_timeout(800)
            linha = pg.locator('.permissao-linha', has=pg.locator('input[aria-label="Liberar Auditorias"]'))
            linha.locator('input[type=checkbox]').check()
            sel = linha.locator('select').nth(0)
            sel.select_option(label=next(o.inner_text() for o in sel.locator('option').all() if 'Administrar' in o.inner_text()))
            linha2 = pg.locator('.permissao-linha', has=pg.locator('input[aria-label="Liberar Competências"]'))
            if linha2.count():
                linha2.locator('input[type=checkbox]').check(); linha2.locator('select').nth(0).select_option(index=0)
            pg.get_by_role('button', name='Salvar acessos').click(); pg.wait_for_timeout(1500)
            exigir('auditorias:administrar' in b.perms_bd('eva.analista'), b.perms_bd('eva.analista'))
            c, q = contexto(nav, b.DESK)
            entrar(q, 'eva.analista')
            r = b.api(q, 'POST', '/rest/v1/rpc/ajustar_nota_auditoria', {'p_auditoria': st['oficial'], 'p_nota': 9.1, 'p_motivo': 'Ajuste pela analista autorizada'})
            c.close()
            exigir(r[0] == 200, f'{r}')
            exigir(sql_mestre(f"select responsavel from vw_historico_notas where auditoria_id = '{st['oficial']}' order by id desc limit 1") == 'Eva Analista', 'responsável')
            return 'Mestre concedeu "Auditorias: Administrar"; a Analista ajustou e ficou registrada como responsável'
        caso('29. Permissão concedida', 'Ajuste por permissão expressamente concedida', 'desk', 'ajusta e registra', t29)

        # ---------------------------------------- CELULAR E LIMITE
        def t33():
            c, q = contexto(nav, b.ANDROID)
            n = autoauditoria(q, 'Matriz', 'RH', nome='Paulo do RH', nc=1, foto='20_autoauditoria_celular_formulario')
            q.wait_for_selector('text=Autoauditoria registrada', timeout=15000)
            largura = q.evaluate('document.documentElement.scrollWidth')
            print_(q, '21_autoauditoria_celular_concluida')
            c.close()
            exigir(largura <= 413, f'largura {largura}')
            exigir(sql("select count(*) from auditorias where colaborador_nome='Paulo do RH'") == '1', 'gravou')
            return f'autoauditoria completa no celular ({n} itens), {largura}px sem rolagem lateral'
        caso('33. Celular', 'Autoauditoria no Android', 'android', 'conclui', t33)

        def t34():
            c, q = contexto(nav, b.DESK)
            for i in range(2):
                autoauditoria(q, 'Matriz', 'RH', nome=f'Teste limite {i}', nc=0)
            autoauditoria(q, 'Matriz', 'RH', nome='Teste limite 3', nc=0)
            msg = q.inner_text('body')
            c.close()
            exigir(sql("select count(*) from auditorias a join setores s on s.id=a.setor_id where s.nome='RH' and s.unidade_id=1 and a.origem='painel_publico' and a.data_auditoria=current_date") == '3', 'limite')
            exigir('não registrada' in msg.lower() or 'limite' in msg.lower(), 'mensagem')
            return 'o 4º envio do mesmo setor no dia é recusado pelo servidor com mensagem (proteção contra abuso)'
        caso('34. Limite', 'Proteção contra envios em massa', 'desk', 'recusa o excesso', t34)

        def t27():
            # area comum com nota baixa no mes fechado: ajustar deve recalcular a penalizacao da unidade
            sql(f"update competencias set status='fechada', fechada_em=now() where unidade_id=1 and competencia={MES}")
            vm = sql(f"select a.id from auditorias a join setores s on s.id=a.setor_id where a.unidade_id=1 and a.competencia={MES} and s.classificacao='Áreas Comuns' and a.tipo_auditoria='Auditoria do Mês' and a.cancelada_em is null order by a.nota limit 1")
            pen_antes = sql(f"select penalizacao from auditorias where id = '{st['oficial']}'")
            b.api(pg, 'POST', '/rest/v1/rpc/ajustar_nota_auditoria', {'p_auditoria': vm, 'p_nota': 5, 'p_motivo': 'Área comum reavaliada pela supervisão'})
            pen_depois = sql(f"select penalizacao from auditorias where id = '{st['oficial']}'")
            r = sql(f"select mes_fechado from historico_notas where auditoria_id = '{vm}' order by id desc limit 1")
            exigir(r == 't' and pen_antes != pen_depois, f'mes_fechado {r} pen {pen_antes}->{pen_depois}')
            return f'mês fechado: ajuste registrado e penalização do TI recalculada ({pen_antes} → {pen_depois})'
        caso('27. Mês fechado', 'Ajuste em mês fechado recalcula penalização e registra', 'desk', 'recalculado', t27)

        def t30():
            pg.goto(f'{APP}/admin.html#registro'); pg.wait_for_timeout(2500)
            exigir(pg.locator('text=ajustou nota da auditoria').count() >= 3, 'registro de ações')
            print_(pg, '18_registro_acoes_ajuste')
            return 'ajustes no Registro de ações (antes/depois e motivo)'
        caso('30. Registro de ações', 'Ajustes ficam no registro de ações', 'desk', 'registrado', t30)

        ctx.close(); pub_ctx.close(); nav.close()

    json.dump({'casos': b.resultados, 'erros_js': b.erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v15.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO'); sub = sum(1 for r in b.resultados if r['status'] == 'SUBSTITUÍDO')
    print(f'\n{ap}/{len(b.resultados) - sub} APROVADOS ({sub} substituídos pela v1.7) · erros de JavaScript: {len(b.erros_js)}')
    for e in b.erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
