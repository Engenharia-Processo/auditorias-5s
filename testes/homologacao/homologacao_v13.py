"""Homologacao da v1.3.0 (telas novas e alteradas) no ambiente local de homologacao.

Pre-requisito: APP_AMBIENTE=homologacao bash testes/homologacao/iniciar.sh
               + psql ... -f testes/homologacao/dados_v13.sql
Gera capturas em PRINTS_HOMOLOGACAO_v13/ e resultados em resultados_v13.json.
Cada caso confere a tela com o banco (numeros calculados direto no SQL).
"""
import json, os, re, subprocess, sys, traceback
from playwright.sync_api import sync_playwright

RAIZ = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
APP = 'http://127.0.0.1:8080'
PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v13')
DB = ['psql', '-h', '/tmp', '-p', '5435', '-U', 'postgres', '-d', 'homolog', '-At', '-c']
DESK = {'viewport': {'width': 1366, 'height': 900}}
ANDROID = {'viewport': {'width': 412, 'height': 915}, 'device_scale_factor': 2.625, 'is_mobile': True, 'has_touch': True,
           'user_agent': 'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'}
SENHA = 'Homologa2026'          # senha inicial dos logins de teste (testes/homologacao/dados_v13.sql)
os.makedirs(PRINTS, exist_ok=True)
resultados, erros_js = [], []


class Falha(Exception):
    pass


def sql(q):
    return subprocess.run(DB + [q], capture_output=True, text=True, check=True).stdout.strip()


def exigir(cond, msg):
    if not cond:
        raise Falha(msg)


def caso(grupo, nome, amb, esperado, fn):
    try:
        obs = fn()
        resultados.append({'grupo': grupo, 'caso': nome, 'ambiente': amb, 'esperado': esperado, 'status': 'APROVADO', 'obs': obs or ''})
        print('APROVADO  ', grupo, '·', nome, '·', amb)
    except Exception as e:  # noqa
        resultados.append({'grupo': grupo, 'caso': nome, 'ambiente': amb, 'esperado': esperado, 'status': 'REPROVADO', 'obs': f'{type(e).__name__}: {e}'[:600]})
        print('REPROVADO ', grupo, '·', nome, '·', amb, '→', e)
        traceback.print_exc(limit=2)


def print_(pg, nome, inteira=False):
    pg.wait_for_timeout(600)
    pg.screenshot(path=os.path.join(PRINTS, f'{nome}.png'), full_page=inteira)


def entrar(pg, login):
    pg.goto(f'{APP}/index.html')
    pg.wait_for_selector('.tela-login')
    pg.get_by_label('Usuário').fill(login)
    pg.get_by_label('Senha').fill(SENHA)
    pg.get_by_role('button', name='Entrar', exact=True).click()
    pg.wait_for_selector('.tela-login', state='detached', timeout=15000)
    pg.wait_for_timeout(800)


def campo(pg, nome):
    # rotulo exato (o nome acessivel do <label> inclui o texto das opcoes)
    x = f'//label[normalize-space(text()[1])="{nome}"]'
    return pg.locator(f'xpath={x}/select | {x}/input').first


def aba(pg, nome):
    pg.get_by_role('tab', name=nome, exact=True).click()
    pg.wait_for_timeout(900)


def kpi(pg, rotulo):
    return pg.locator('.kpi', has=pg.locator('.rotulo', has_text=re.compile(f'^{re.escape(rotulo)}$', re.I))).first.locator('.valor').inner_text().replace('\xa0', ' ').strip()


def moeda(v):
    return 'R$ ' + f'{float(v):,.2f}'.replace(',', 'X').replace('.', ',').replace('X', '.')


def contexto(nav, cfg):
    ctx = nav.new_context(locale='pt-BR', timezone_id='America/Sao_Paulo', **cfg)
    pg = ctx.new_page()
    pg.on('console', lambda m: erros_js.append(f'{m.type}: {m.text}') if m.type == 'error' else None)
    pg.on('pageerror', lambda e: erros_js.append(f'pageerror: {e}'))
    return ctx, pg


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])

        # ================================================== ADMINISTRADOR · desktop
        ctx, pg = contexto(nav, DESK)
        entrar(pg, 'edison.admin')

        def nav_premiacoes():
            links = [a.inner_text() for a in pg.locator('.cabecalho nav a').all()]
            exigir(links.index('Premiações') == links.index('Relatórios') + 1, f'ordem do menu: {links}')
            exigir(pg.locator('.faixa-homologacao').count() == 1, 'faixa de homologação')
            print_(pg, '01_menu_premiacoes_desktop')
            return ' · '.join(links)
        caso('Navegação', 'Acesso Premiações ao lado de Relatórios', 'desk', 'item Premiações logo depois de Relatórios', nav_premiacoes)

        def premiacoes_painel():
            pg.goto(f'{APP}/premiacoes.html'); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(2500)
            campo(pg, 'Ano').select_option('2026'); pg.wait_for_timeout(2500)
            fin = "modalidade <> 'trofeu_rotativo'"
            prev = sql(f"select coalesce(sum(valor),0) from historico_premiacoes where competencia >= '2026-01-01' and {fin}")
            conq = sql(f"select coalesce(sum(valor),0) from historico_premiacoes where competencia >= '2026-01-01' and {fin} and status in ('elegivel','aprovada','pagamento_pendente','pago')")
            mens = sql("select count(*) from historico_premiacoes where competencia >= '2026-01-01' and periodicidade = 'mensal' and status in ('elegivel','aprovada','pagamento_pendente','pago')")
            exigir(kpi(pg, 'Valor total previsto') == moeda(prev), f"previsto tela {kpi(pg, 'Valor total previsto')} x banco {moeda(prev)}")
            exigir(kpi(pg, 'Valor conquistado') == moeda(conq), f"conquistado tela {kpi(pg, 'Valor conquistado')} x banco {moeda(conq)}")
            exigir(kpi(pg, 'Premiações mensais') == mens, f'mensais {kpi(pg, "Premiações mensais")} x {mens}')
            print_(pg, '02_premiacoes_painel_desktop', True)
            return f'previsto {moeda(prev)}, conquistado {moeda(conq)}, {mens} premiações mensais (iguais ao banco)'
        caso('Premiações', 'Painel: indicadores conferem com o banco', 'desk', 'previsto, conquistado e quantidades iguais ao SQL', premiacoes_painel)

        def premiacoes_filtros():
            campo(pg, 'Unidade').select_option(label='Matriz'); pg.wait_for_timeout(700)
            campo(pg, 'Trimestre').select_option('3'); pg.wait_for_timeout(700)
            uid = sql("select id from unidades where nome = 'Matriz'")
            conq = sql(f"select coalesce(sum(valor),0) from historico_premiacoes where unidade_id = {uid} and competencia between '2026-07-01' and '2026-09-01' and modalidade <> 'trofeu_rotativo' and status in ('elegivel','aprovada','pagamento_pendente','pago')")
            exigir(kpi(pg, 'Valor conquistado') == moeda(conq), f"Matriz 3º tri: tela {kpi(pg, 'Valor conquistado')} x banco {moeda(conq)}")
            campo(pg, 'Trimestre').select_option(''); campo(pg, 'Unidade').select_option(''); pg.wait_for_timeout(500)
            return f'Matriz 3º trimestre: {moeda(conq)}'
        caso('Premiações', 'Filtros por unidade e trimestre', 'desk', 'indicadores recalculados para o filtro', premiacoes_filtros)

        def linha_tempo():
            aba(pg, 'Linha do tempo')
            exigir(pg.locator('.linha-tempo-item').count() == 4, 'quatro trimestres')
            txt = pg.locator('.linha-tempo').inner_text()
            for t in ['janeiro a março', 'abril a junho', 'julho a setembro', 'outubro a dezembro', 'áreas produtivas/operacionais', 'áreas administrativas', 'áreas de suporte']:
                exigir(t in txt, f'faltou "{t}"')
            print_(pg, '03_premiacoes_linha_do_tempo_desktop', True)
            return '4 trimestres com mensais operacionais, administrativas e suporte'
        caso('Premiações', 'Linha do tempo com períodos e valores', 'desk', '4 trimestres, modalidades, previsto/conquistado/pago', linha_tempo)

        def trofeu():
            aba(pg, 'Troféu Rotativo')
            exigir(pg.get_by_text(re.compile('Troféu Rotativo · Matriz')).count() == 1, 'tabela da Matriz')
            venc = sql("select count(*) from historico_premiacoes where modalidade='trofeu_rotativo' and competencia >= '2026-01-01' and status in ('elegivel','aprovada')")
            empates = sql("select count(distinct (unidade_id, competencia)) from historico_premiacoes where modalidade='trofeu_rotativo' and competencia >= '2026-01-01' and criterios_pendentes[1] like 'Empate%'")
            exigir(pg.locator('td strong', has_text='🏆').count() == int(venc), f'vencedores tela {pg.locator("td strong", has_text="🏆").count()} x banco {venc}')
            print_(pg, '04_trofeu_rotativo_desktop', True)
            return f'{venc} meses com vencedor, {empates} empate(s) aguardando sorteio'
        caso('Premiações', 'Troféu: maior nota e empates', 'desk', 'um vencedor por mês e unidade; empates sinalizados', trofeu)

        def sorteio():
            botoes = pg.get_by_role('button', name='Registrar sorteio')
            exigir(botoes.count() > 0, 'nenhum empate para sortear nos dados de teste')
            botoes.first.click()
            m = pg.locator('.modal'); m.wait_for()
            print_(pg, '05_sorteio_formulario_desktop')
            m.get_by_label('Observações').fill('Sorteio de homologação')
            m.get_by_role('button', name='Registrar sorteio').click()
            pg.wait_for_selector('.modal', state='detached'); pg.wait_for_timeout(1500)
            linha = sql("select metodo || '|' || cardinality(participantes) || '|' || (realizado_por is not null) from sorteios_premiacao order by id desc limit 1")
            exigir(linha.startswith('eletronico|') and linha.endswith('|true'), linha)
            print_(pg, '06_sorteio_registrado_desktop', True)
            return f'sorteio eletrônico gravado com participantes e responsável ({linha})'
        caso('Premiações', 'Registro do sorteio de empate', 'desk', 'data, participantes, resultado e responsável gravados', sorteio)

        def historico_pagamento():
            aba(pg, 'Histórico e pagamentos')
            campo(pg, 'Modalidade').select_option('operacional_mensal'); campo(pg, 'Status').select_option('elegivel')
            campo(pg, 'Mês').select_option('10'); pg.wait_for_timeout(800)
            linha = pg.locator('tbody tr').first
            setor = linha.locator('td').nth(2).inner_text().split('\n')[0]
            linha.get_by_role('button', name='Aprovar').click(); pg.wait_for_timeout(1800)
            campo(pg, 'Status').select_option('pagamento_pendente'); pg.wait_for_timeout(800)
            pg.locator('tbody tr').first.get_by_role('button', name='Registrar pagamento').click()
            m = pg.locator('.modal'); m.wait_for(); m.get_by_label('Observação').fill('Carga Alelo')
            m.get_by_role('button', name='Registrar pagamento').click(); pg.wait_for_timeout(1800)
            campo(pg, 'Status').select_option('pago'); pg.wait_for_timeout(800)
            pago = sql("select count(*) from historico_premiacoes where status = 'pago' and valor = 50")
            exigir(int(pago) >= 1, 'pagamento não gravado')
            print_(pg, '07_historico_pagamento_desktop', True)
            campo(pg, 'Status').select_option(''); campo(pg, 'Modalidade').select_option(''); campo(pg, 'Mês').select_option('')
            return f'{setor}: elegível → aprovada → paga (R$ 50,00, carga Alelo)'
        caso('Premiações', 'Validação e pagamento (R$ 50 operacional)', 'desk', 'aprovar e registrar pagamento com data', historico_pagamento)

        def admin_trimestral():
            campo(pg, 'Modalidade').select_option('administrativa_trimestral'); pg.wait_for_timeout(800)
            el = sql("select count(*) from historico_premiacoes where modalidade='administrativa_trimestral' and status in ('elegivel','aprovada','pagamento_pendente','pago')")
            nao = sql("select count(*) from historico_premiacoes where modalidade='administrativa_trimestral' and status='nao_elegivel'")
            txt = pg.locator('table').first.inner_text()
            exigir('Auto Auditoria' in txt and ('Área comum abaixo de 8' in txt or int(nao) == 0), 'critérios das administrativas não aparecem')
            print_(pg, '08_administrativas_trimestral_desktop', True)
            campo(pg, 'Modalidade').select_option('')
            return f'{el} elegível(is) e {nao} não elegível(is) com motivo (nota 10, áreas comuns, autoauditorias)'
        caso('Premiações', 'Trimestral administrativa R$ 100 e condições', 'desk', 'critérios atendidos/não atendidos visíveis', admin_trimestral)

        def admin_participantes():
            pg.goto(f'{APP}/admin.html#premiacoes'); pg.wait_for_selector('text=Premiações · setores participantes'); pg.wait_for_timeout(1200)
            antes = int(sql("select count(*) from configuracao_premiacoes"))
            pg.get_by_role('button', name='Incluir setores').nth(1).click()
            m = pg.locator('.modal'); m.wait_for()
            m.locator('input[type=checkbox]').first.check()
            print_(pg, '09_admin_incluir_participantes_desktop')
            m.get_by_role('button', name='Incluir', exact=True).click(); pg.wait_for_timeout(1500)
            depois = int(sql("select count(*) from configuracao_premiacoes"))
            exigir(depois == antes + 1, f'{antes} → {depois}')
            print_(pg, '10_admin_participantes_desktop', True)
            return f'participante incluído sem código ({antes} → {depois})'
        caso('Admin', 'Setores participantes por modalidade e unidade', 'desk', 'incluir/editar participações pelo Admin', admin_participantes)

        def admin_padrinho():
            pg.goto(f'{APP}/admin.html#padrinho'); pg.wait_for_selector('text=+ Nova área padrinho'); pg.wait_for_timeout(1000)
            pg.get_by_role('button', name='+ Nova área padrinho').click()
            m = pg.locator('.modal'); m.wait_for()
            m.get_by_label('Nome da área padrinho').fill('Padrinho Homologação')
            m.get_by_label('Setor correspondente (opcional)').select_option(index=2)
            m.get_by_label('Descrição').fill('Cadastrada no teste de homologação')
            m.get_by_label('Responsável (opcional)').fill('Responsável Teste')
            m.get_by_role('button', name='Salvar').click(); pg.wait_for_timeout(1200)
            pg.get_by_label('Pesquisar').fill('homolog'); pg.wait_for_timeout(500)
            exigir(pg.locator('tbody tr').count() == 1, 'pesquisa pelo nome')
            pg.locator('tbody tr').first.get_by_role('button', name='Editar').click()
            m = pg.locator('.modal'); m.wait_for(); m.get_by_label('Descrição').fill('Descrição alterada'); m.get_by_role('button', name='Salvar').click(); pg.wait_for_timeout(1000)
            pg.locator('tbody tr').first.get_by_role('button', name='Histórico').click()
            pg.locator('.modal .lista-historico li').first.wait_for()
            n = pg.locator('.modal .lista-historico li').count()
            print_(pg, '11_admin_padrinho_historico_desktop')
            pg.keyboard.press('Escape')
            exigir(n >= 2, f'histórico com {n} registro(s)')
            pg.get_by_label('Pesquisar').fill('')
            print_(pg, '12_admin_padrinho_desktop', True)
            return f'cadastrar, pesquisar, editar e histórico ({n} alterações)'
        caso('Admin', 'Áreas Padrinho: cadastro, edição, pesquisa e histórico', 'desk', 'CRUD sem código e histórico', admin_padrinho)

        def admin_versoes():
            pg.goto(f'{APP}/admin.html#versoes'); pg.wait_for_selector('text=Controle de versões'); pg.wait_for_timeout(800)
            v = json.load(open(os.path.join(RAIZ, 'package.json')))['version']
            exigir(kpi(pg, 'Versão do aplicativo') == v and kpi(pg, 'Versão do banco de dados') == v, 'versões')
            exigir(pg.get_by_text('Aplicativo e banco de dados estão na mesma versão.').count() == 1, 'compatibilidade')
            n = int(sql('select count(*) from versoes_sistema'))
            exigir(pg.locator('tbody tr').count() == n, f'histórico com {n} versões')
            print_(pg, '13_admin_versoes_desktop', True)
            return f'app {v} = banco {v}; histórico de {n} versões'
        caso('Admin', 'Controle de versões', 'desk', 'versão do app, do banco, ambiente e histórico', admin_versoes)

        def gestao_trimestre():
            pg.goto(f'{APP}/painel.html'); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(1500)
            campo(pg, 'Ano').select_option('2026'); pg.wait_for_timeout(1200)
            campo(pg, 'Trimestre').select_option('2'); pg.wait_for_timeout(2000)
            n = sql("select count(*) from auditorias where cancelada_em is null and competencia between '2026-04-01' and '2026-06-01'")
            exigir(kpi(pg, 'Auditorias registradas') == n, f"tela {kpi(pg, 'Auditorias registradas')} x banco {n}")
            exigir(campo(pg, 'Mês').input_value() == '', 'trimestre limpa o mês')
            print_(pg, '14_gestao_filtro_trimestre_desktop', True)
            return f'2º trimestre/2026: {n} auditorias (igual ao banco)'
        caso('Gestão', 'Filtro trimestral integrado', 'desk', 'indicadores do trimestre', gestao_trimestre)

        def gestao_auditores():
            aba(pg, 'Auditores'); pg.wait_for_timeout(1200)
            exigir(pg.get_by_text('Ranking de auditorias realizadas por auditor').count() >= 1, 'gráfico')
            linhas = pg.locator('section:has(h2:text("Ranking de auditorias realizadas por auditor")) tbody tr')
            banco = dict(l.split('|') for l in sql("select au.nome, count(*) from auditorias a join auditores au on au.id=a.auditor_id where a.cancelada_em is null and a.tipo_auditoria = 'Auditoria do Mês' and a.cronograma_id is not null and a.competencia between '2026-04-01' and '2026-06-01' group by 1").splitlines())
            # v1.5: o ranking passou a contar so auditorias oficiais programadas no cronograma (regra aprovada)
            tela = {}
            for i in range(linhas.count()):
                tds = linhas.nth(i).locator('td')
                tela[tds.nth(1).inner_text()] = tds.nth(2).inner_text()
            exigir(tela == banco, f'tela {tela} x banco {banco}')
            pg.locator('section:has(h2:text("Ranking de auditorias realizadas por auditor"))').screenshot(path=os.path.join(PRINTS, '15_gestao_auditorias_por_auditor_desktop.png'))
            campo(pg, 'Semestre').select_option('2'); pg.wait_for_timeout(1800)
            exigir(campo(pg, 'Trimestre').input_value() == '', 'semestre limpa trimestre')
            campo(pg, 'Trimestre').select_option(''); campo(pg, 'Semestre').select_option(''); pg.wait_for_timeout(1200)
            return f'contagem por auditor igual ao banco: {tela}'
        caso('Gestão', 'Gráfico vertical de auditorias por auditor', 'desk', 'barras com o total por auditor + tabela; só concluídas', gestao_auditores)

        def relatorio_trimestral():
            pg.goto(f'{APP}/relatorio.html'); pg.wait_for_selector('form'); pg.wait_for_timeout(1200)
            opcoes = [o.inner_text() for o in campo(pg, 'Relatório').locator('option').all()]
            exigir(opcoes == ['Mensal', 'Trimestral', 'Semestral', 'Anual'], str(opcoes))
            campo(pg, 'Relatório').select_option('trimestral'); campo(pg, 'Ano').select_option('2026'); campo(pg, 'Trimestre').select_option('1')
            pg.get_by_label('Incluir fotos').uncheck()
            pg.get_by_role('button', name='Gerar relatório').click(); pg.wait_for_selector('text=Relatório 5S · 1º trimestre de 2026', timeout=20000); pg.wait_for_timeout(1500)
            n = sql("select count(*) from auditorias where cancelada_em is null and competencia between '2026-01-01' and '2026-03-01'")
            exigir(kpi(pg, 'Auditorias') == n, f"tela {kpi(pg, 'Auditorias')} x banco {n}")
            exigir(pg.get_by_text('Resultados por unidade').count() == 1 and pg.get_by_text('Notas finais por setor e mês').count() == 1, 'blocos do trimestral')
            print_(pg, '16_relatorio_trimestral_desktop')
            for per in ['mensal', 'semestral', 'anual']:
                campo(pg, 'Relatório').select_option(per); pg.get_by_role('button', name='Gerar relatório').click(); pg.wait_for_timeout(2500)
                exigir(pg.locator('.rel-capa').count() == 1 or pg.get_by_text('Nenhuma auditoria').count() == 1, per)
            return f'1º trimestre/2026: {n} auditorias; mensal, semestral e anual continuam gerando'
        caso('Relatórios', 'Relatório trimestral (e os demais)', 'desk', 'opção Trimestral; consolida jan–mar', relatorio_trimestral)

        def publico_abas():
            pg.goto(f'{APP}/publico.html'); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(1500)
            campo(pg, 'Ano').select_option('2026'); pg.wait_for_timeout(2000)
            aba(pg, 'Resultados mensais'); campo(pg, 'Mês').select_option('2026-06-01'); pg.wait_for_timeout(1000)
            ger = sql("select round(avg(nota_final), 3) from vw_publico_setores where competencia = '2026-06-01' and status = 'Concluído' and nota_final is not null")
            exigir(kpi(pg, 'Nota geral média') == ger.replace('.', ','), f"mensal: tela {kpi(pg, 'Nota geral média')} x banco {ger}")
            print_(pg, '17_publico_mensal_desktop', True)
            aba(pg, 'Resultados trimestrais'); campo(pg, 'Trimestre').select_option('2'); pg.wait_for_timeout(1000)
            gt = sql("select round(avg(nota_final), 3) from vw_publico_setores where competencia between '2026-04-01' and '2026-06-01' and status = 'Concluído' and nota_final is not null")
            exigir(kpi(pg, 'Nota geral média') == gt.replace('.', ','), f"trimestral: tela {kpi(pg, 'Nota geral média')} x banco {gt}")
            print_(pg, '18_publico_trimestral_desktop', True)
            aba(pg, 'Notas setoriais'); campo(pg, 'Unidade').select_option(label='Unidade Fabril'); pg.wait_for_timeout(1000)
            exigir(pg.locator('tbody tr').count() > 0, 'notas setoriais')
            print_(pg, '19_publico_notas_setoriais_desktop', True)
            campo(pg, 'Unidade').select_option('')
            aba(pg, 'Andamento do mês')
            return f'junho/2026 nota geral {ger}; 2º tri {gt} (iguais ao banco)'
        caso('Painel Público', 'Notas setoriais, resultados mensais e trimestrais', 'desk', 'médias calculadas = banco; filtros unidade/ano/mês/trimestre', publico_abas)
        ctx.close()

        # ================================================== AUDITORES · celular Android
        ctx, pg = contexto(nav, ANDROID)
        entrar(pg, 'ana.auditora')

        def ana_agenda():
            pg.wait_for_selector('text=Minhas auditorias programadas')
            n_tela = pg.locator('.lista-agenda').first.locator('.item-agenda').count()
            n = sql("select count(*) from cronograma c join auditores a on a.id=c.auditor_id where a.nome='Ana Auditora' and c.status in ('agendada','em_andamento')")
            un = sql("select count(distinct unidade_id) from cronograma c join auditores a on a.id=c.auditor_id where a.nome='Ana Auditora'")
            exigir(str(n_tela) == n, f'tela {n_tela} x banco {n}')
            exigir(pg.locator('text=Bruno').count() == 0, 'apareceu agenda do Bruno')
            links = [a.inner_text() for a in pg.locator('.cabecalho nav a').all()]
            exigir('Premiações' not in links and 'Admin' not in links, f'menu do auditor: {links}')
            print_(pg, '20_auditor_minhas_auditorias_android', True)
            return f'{n} auditorias programadas em {un} unidades, só as dela'
        caso('Acesso dos auditores', 'Auditor vê só as próprias auditorias (2 unidades)', 'android', 'somente agendamentos dele', ana_agenda)

        def ana_padrinho():
            pg.locator('text=Áreas Padrinho').scroll_into_view_if_needed()
            n = sql("select count(*) from areas_padrinho where ativo and unidade_id in (select id from unidades where nome in ('Matriz','Unidade Fabril'))")
            n_tela = pg.locator('section:has(h2:text("Áreas Padrinho")) tbody tr').count()
            exigir(str(n_tela) == n, f'tela {n_tela} x banco {n} (ativas das unidades dela)')
            pg.locator('section:has(h2:text("Áreas Padrinho"))').screenshot(path=os.path.join(PRINTS, '21_auditor_areas_padrinho_android.png'))
            return f'{n} áreas padrinho ativas das unidades dela (inativas ocultas)'
        caso('Áreas Padrinho', 'Consulta do auditor (somente ativas, suas unidades)', 'android', 'lista somente leitura', ana_padrinho)

        def ana_formulario():
            pg.locator('.lista-agenda .item-agenda').first.click()
            pg.wait_for_selector('text=Agendamento de', timeout=15000)
            tipo = pg.get_by_label('Tipo de auditoria')
            exigir(tipo.is_disabled() and tipo.input_value() == 'Auditoria do Mês', 'tipo vem do agendamento')
            print_(pg, '22_auditor_inicia_agendada_android')
            pg.get_by_role('button', name='← Voltar').click(); pg.wait_for_selector('text=Minhas auditorias programadas')
            st = sql("select count(*) from cronograma c join auditores a on a.id=c.auditor_id where a.nome='Ana Auditora' and c.status='em_andamento'")
            exigir(st == '1', f'em andamento: {st}')
            return 'abriu o formulário pela agenda; agendamento passou a Em andamento'
        caso('Acesso dos auditores', 'Iniciar a auditoria programada', 'android', 'status muda para Em andamento', ana_formulario)

        def ana_auto():
            pg.get_by_role('button', name='Fazer uma Auto Auditoria').click(); pg.wait_for_timeout(800)
            if pg.get_by_text('Selecione a unidade').count():
                pg.get_by_role('button', name='Matriz').click()
            pg.wait_for_selector('.lista-setores .item-setor'); pg.locator('.lista-setores .item-setor').nth(5).click()
            pg.get_by_role('button', name=re.compile('Nova auditoria|Continuar')).click()
            pg.wait_for_selector('text=Tudo o que você preencher')
            ops = [o.inner_text() for o in pg.get_by_label('Tipo de auditoria').locator('option').all()]
            exigir(ops == ['Selecione...', 'Auto Auditoria'], f'tipos: {ops}')
            print_(pg, '23_auditor_auto_auditoria_android')
            return 'sem agendamento, só a Auto Auditoria aparece'
        caso('Acesso dos auditores', 'Sem agendamento: só Auto Auditoria', 'android', 'Auditoria do Mês só pela agenda', ana_auto)

        def ana_url():
            # tentativa de abrir dados de outro auditor pela API (como alterar a URL/consulta)
            outro = sql("select c.id from cronograma c join auditores a on a.id=c.auditor_id where a.nome='Bruno Auditor' limit 1")
            r = pg.evaluate("""async (id) => {
              const chave = Object.keys(localStorage).find((k) => k.includes('auth-token'));
              const tok = JSON.parse(localStorage.getItem(chave)).access_token;
              const h = { apikey: tok, Authorization: 'Bearer ' + tok };
              const a = await fetch('http://127.0.0.1:54321/rest/v1/cronograma?id=eq.' + id, { headers: h }).then((x) => x.json());
              const b = await fetch('http://127.0.0.1:54321/rest/v1/vw_auditorias?select=id,auditor', { headers: h }).then((x) => x.json());
              const c = await fetch('http://127.0.0.1:54321/rest/v1/rpc/iniciar_agendamento', { method: 'POST', headers: { ...h, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_cronograma: Number(id) }) });
              return { cronograma: a.length, auditores: [...new Set(b.map((x) => x.auditor))], iniciar: c.status };
            }""", outro)
            exigir(r['cronograma'] == 0, f'viu o agendamento do Bruno: {r}')
            exigir(all(a == 'Ana Auditora' for a in r['auditores']), f'viu auditorias de outros: {r}')
            exigir(r['iniciar'] >= 400, f'iniciou agendamento do Bruno: {r}')
            st = sql(f"select status from cronograma where id = {outro}")
            exigir(st == 'agendada', st)
            return f'API direta: 0 agendamentos do Bruno, só auditorias dela, iniciar recusado (HTTP {r["iniciar"]})'
        caso('Acesso dos auditores', 'Bloqueio no servidor (alterando a consulta)', 'android', 'RLS e funções recusam dados de outro auditor', ana_url)
        ctx.close()

        ctx, pg = contexto(nav, ANDROID)
        entrar(pg, 'carla.auditora')

        def carla():
            pg.wait_for_selector('text=Nenhuma auditoria programada')
            exigir(pg.get_by_text('Você não possui auditorias programadas no momento.').count() == 1, 'mensagem')
            print_(pg, '24_auditor_sem_agenda_android', True)
            pg.get_by_role('link', name='Abrir o Painel Público').click(); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(1500)
            exigir('publico.html' in pg.url, pg.url)
            aba(pg, 'Resultados trimestrais'); pg.wait_for_timeout(800)
            print_(pg, '25_publico_trimestral_android', True)
            return 'mensagem informativa + Painel Público aberto, sem acesso administrativo'
        caso('Acesso dos auditores', 'Auditor sem agenda vai ao Painel Público', 'android', 'mensagem + acesso direto ao painel', carla)
        ctx.close()

        # ================================================== ADMIN · celular (telas novas)
        ctx, pg = contexto(nav, ANDROID)
        entrar(pg, 'edison.admin')

        def celular_premiacoes():
            pg.goto(f'{APP}/premiacoes.html'); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(2500)
            larg = pg.evaluate('document.documentElement.scrollWidth')
            exigir(larg <= 412, f'rolagem horizontal: {larg}px')
            nav_ok = pg.evaluate("[...document.querySelectorAll('.cabecalho nav a')].every((a) => { const r = a.getBoundingClientRect(); return r.right <= innerWidth && r.left >= 0; })")
            exigir(nav_ok, 'item do menu fora da tela')
            print_(pg, '26_premiacoes_android', True)
            aba(pg, 'Linha do tempo'); print_(pg, '27_linha_do_tempo_android', True)
            pg.goto(f'{APP}/painel.html'); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(1500); aba(pg, 'Auditores'); pg.wait_for_timeout(1500)
            print_(pg, '28_gestao_auditores_android', True)
            pg.goto(f'{APP}/admin.html#versoes'); pg.wait_for_selector('text=Controle de versões'); print_(pg, '29_admin_versoes_android', True)
            return f'sem rolagem lateral ({larg}px), menu inteiro visível com o novo item'
        caso('Responsividade', 'Telas novas no celular', 'android', 'menu com Premiações visível; sem rolagem lateral', celular_premiacoes)
        ctx.close()
        nav.close()

    ok = sum(r['status'] == 'APROVADO' for r in resultados)
    reais = [e for e in erros_js if 'Failed to load resource' not in e]
    print(f'\n{ok}/{len(resultados)} APROVADO · erros de JavaScript: {len(reais)}')
    for e in reais[:20]:
        print('  ', e)
    json.dump({'resultados': resultados, 'erros_js': erros_js}, open(os.path.join(os.path.dirname(__file__), 'resultados_v13.json'), 'w'), ensure_ascii=False, indent=1)
    sys.exit(0 if ok == len(resultados) else 1)


if __name__ == '__main__':
    main()
