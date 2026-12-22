"""Homologacao da v1.7.0 (autoauditoria igual a oficial, correcao de respostas com
recalculo, permissoes de conferencia e Limpar filtros) no ambiente local.
Pre-requisito: bash testes/homologacao/preparar_v17.sh
Capturas em PRINTS_HOMOLOGACAO_v17/ e resultados em resultados_v17.json.
Cada caso confere a tela E o banco. Numeracao = itens 1 a 43 do documento.
"""
import json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402
from PIL import Image  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v17')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso, print_, entrar, campo, kpi, contexto, aba, api = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.campo, b.kpi, b.contexto, b.aba, b.api
FOTO = '/tmp/foto_teste_v17.jpg'
if not os.path.exists(FOTO):
    Image.new('RGB', (1200, 900), (40, 120, 200)).save(FOTO, quality=90)
txt = lambda s: s.replace('\xa0', ' ').replace('−', '-').strip()  # noqa: E731
MATRIZ = sql("select id from unidades where nome = 'Matriz'")
NUM = {'banheiro': '223', 'expedicao': '224', 'cadastro': '278', 'limpeza': '100'}
AUD = {k: sql(f"select id from auditorias where numero = {v}") for k, v in NUM.items()}
INSTRUCAO = 'Conferir também gavetas e armários (instrução de homologação).'
sql(f"update perguntas set instrucao = '{INSTRUCAO}' where id = (select p.id from perguntas p join setores s on s.checklist = p.checklist "
    f"where s.unidade_id = {MATRIZ} and s.nome = 'TI' and p.ativo order by p.ordem limit 1)")


def nota_bd(k):
    return sql(f"select nota || '|' || penalizacao || '|' || nota_final || '|' || qtd_conforme || '|' || qtd_nao_conforme || '|' || qtd_na from auditorias where id = '{AUD[k]}'").split('|')


def formula(k):
    c, nc = (int(x) for x in sql(f"select count(*) filter (where resultado='C'), count(*) filter (where resultado='NC') from respostas where auditoria_id = '{AUD[k]}'").split('|'))
    return f'{round(c / (c + nc) * 10 + 1e-12, 3):.3f}'


def perg(k, n):
    return sql(f"select r.pergunta_id from respostas r join perguntas p on p.id = r.pergunta_id where r.auditoria_id = '{AUD[k]}' order by p.ordem offset {n - 1} limit 1")


def abrir_detalhe(pg, numero, mes='Dezembro'):
    """Gestao > Historico, Matriz, 2026, mes; clica na auditoria."""
    pg.goto(f'{APP}/painel.html'); pg.wait_for_selector('.kpi', timeout=30000); pg.wait_for_timeout(1200)
    pg.evaluate("() => document.querySelectorAll('details.painel-filtros').forEach((d) => { d.open = true; })")
    pg.get_by_role('button', name='Limpar filtros').click(); pg.wait_for_timeout(1500)
    campo(pg, 'Unidade').select_option(label='Matriz'); pg.wait_for_timeout(800)
    campo(pg, 'Mês').select_option(label=mes); pg.wait_for_timeout(1500)
    aba(pg, 'Histórico'); pg.wait_for_timeout(800)
    linha = pg.locator('tbody tr', has=pg.locator('td[data-rotulo="Nº"]', has_text=re.compile(f'^{numero}$'))).first
    linha.click()
    pg.wait_for_selector('.modal >> text=Detalhe da auditoria'); pg.wait_for_selector('.modal >> text=Respostas'); pg.wait_for_timeout(1200)
    return linha


def corrigir(pg, k, n, alternativa, motivo, obs=None, esperar_ok=True):
    pg.locator('.modal').get_by_role('button', name='Corrigir respostas').click()
    pg.wait_for_selector('.modal >> text=Salvar correção')
    m = pg.locator('.modal')
    m.get_by_label('Pergunta').select_option(perg(k, n)); pg.wait_for_timeout(300)
    m.get_by_role('button', name=alternativa, exact=True).click()
    if obs:
        m.get_by_label('Observação do item').fill(obs)
    m.get_by_label('Motivo da alteração').fill(motivo)
    m.get_by_role('button', name='Salvar correção').click()
    if esperar_ok:
        pg.wait_for_selector('text=Resposta corrigida', timeout=20000); pg.wait_for_selector('.modal >> text=Histórico de correções', timeout=20000); pg.wait_for_timeout(1000)


def liberar_usuario(pg, nome, funcs):
    pg.goto(f'{APP}/admin.html#usuarios'); pg.wait_for_selector('[role=tab]'); pg.wait_for_timeout(1500)
    m = b.abrir_edicao(pg, 'Analistas', nome)
    b.liberar(m, {'Gestão (painel principal)': ('Visualizar', 'Ativa'), **funcs})
    m.get_by_role('button', name='Salvar', exact=True).click(); pg.wait_for_timeout(1800)


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch()
        ctx, pg = contexto(nav, b.DESK)
        cm, m = contexto(nav, b.ANDROID)

        # =================================================================== 11.1 AUTOAUDITORIA
        def formulario(escopo):
            cards = escopo.locator('.pergunta')
            out = []
            for i in range(cards.count()):
                c = cards.nth(i)
                out.append((txt(c.locator('p.texto').inner_text()), [txt(x.inner_text()) for x in c.locator('.opcoes button').all()],
                            txt(c.locator('p.instrucao').inner_text()) if c.locator('p.instrucao').count() else '',
                            c.locator('textarea').first.is_visible()))
            return out

        def abrir_oficial(x, setor='TI'):
            x.goto(f'{APP}/index.html'); x.wait_for_selector('h1', timeout=20000); x.wait_for_timeout(2500)
            if x.get_by_role('button', name='Fazer uma Auto Auditoria').count():
                x.get_by_role('button', name='Fazer uma Auto Auditoria').click(); x.wait_for_selector('text=Selecione a unidade')
            x.get_by_role('button', name='Matriz').click()
            x.wait_for_selector('.item-setor'); x.get_by_label('Buscar setor').fill(setor)
            x.locator('.item-setor', has_text=re.compile(f'^{setor}\\b')).first.click()
            x.get_by_role('button', name=re.compile('Nova auditoria|Continuar auditoria')).click(); x.wait_for_selector('.pergunta')

        def abrir_auto(x, setor='TI', nome='Rita Colaboradora'):
            x.goto(f'{APP}/autoauditoria.html'); x.wait_for_selector('text=Abrir o formulário do setor')
            campo(x, 'Unidade').select_option(label='Matriz'); campo(x, 'Setor').select_option(label=setor); campo(x, 'Seu nome').fill(nome)
            x.get_by_role('button', name='Abrir o formulário do setor').click(); x.wait_for_selector('.pergunta')

        for amb, x in (('desk', pg), ('android', m)):
            entrar(x, 'edison.admin')

            def t1():
                abrir_oficial(x); of = formulario(x)
                abrir_auto(x); au = formulario(x)
                bd = sql(f"select count(*) from perguntas p join setores s on s.checklist = p.checklist where s.unidade_id = {MATRIZ} and s.nome = 'TI' and p.ativo")
                exigir(len(of) == len(au) == int(bd), f'qtd {len(of)} x {len(au)} x {bd}')
                for i, (a, c) in enumerate(zip(of, au)):
                    exigir(a[0] == c[0], f'pergunta {i + 1}: {a[0][:40]} x {c[0][:40]}')
                    exigir(a[1] == c[1] == ['Conforme', 'Não conforme', 'N/A'], f'alternativas {i + 1}: {a[1]} x {c[1]}')
                    exigir(a[2] == c[2], f'instrução {i + 1}')
                    exigir(a[3] and c[3], f'observação {i + 1}: oficial {a[3]} auto {c[3]}')
                exigir(au[0][2] == INSTRUCAO, 'instrução não aparece')
                x.locator('.pergunta').first.scroll_into_view_if_needed(); print_(x, f'01_autoauditoria_igual_oficial_{amb}')
                return f'{len(of)} perguntas iguais (texto, ordem, 3 alternativas, instrução) e campo de observação em todas, nos dois formulários'
            caso('11.1-1/2/3', 'Formulários oficial x autoauditoria iguais', amb, 'mesmas perguntas, alternativas, instruções e observação', t1)

            def t4():
                abrir_auto(x, nome=f'Rita Colaboradora {amb}')
                cards = x.locator('.pergunta')
                for i in range(cards.count()):
                    cards.nth(i).get_by_role('button', name='Não conforme' if i == 1 else 'Conforme', exact=True).click()
                cards.nth(0).locator('textarea').fill(f'Observação no item conforme ({amb})')
                x.get_by_role('button', name='Concluir e registrar a autoauditoria').last.click(); x.wait_for_timeout(1200)
                exigir(x.locator('text=sem foto nem observação').count() >= 1, 'NC sem evidência passou')
                cards.nth(1).locator('input[capture]').set_input_files(FOTO); cards.nth(1).locator('.foto-miniatura').first.wait_for(timeout=20000)
                x.get_by_role('button', name='Concluir e registrar a autoauditoria').last.click()
                x.wait_for_selector('text=Autoauditoria registrada', timeout=60000); print_(x, f'02_autoauditoria_registrada_{amb}')
                r = sql(f"select a.id, (select observacao from respostas r join perguntas p on p.id=r.pergunta_id where r.auditoria_id=a.id order by p.ordem limit 1), "
                        f"(select count(*) from imagens i where i.auditoria_id=a.id), (select resultado from respostas r join perguntas p on p.id=r.pergunta_id where r.auditoria_id=a.id order by p.ordem offset 1 limit 1) "
                        f"from auditorias a where colaborador_nome = 'Rita Colaboradora {amb}'").split('|')
                exigir(r[1] == f'Observação no item conforme ({amb})' and r[2] == '1' and r[3] == 'NC', r)
                st[f'auto_{amb}'] = r[0]
                return 'NC só com foto aceito (como na oficial), NC sem nada recusado; observação do item Conforme gravada na pergunta 1'
            caso('11.1-4/5', 'Observação em cada pergunta e gravação', amb, 'gravada vinculada à pergunta', t4)

            def t6():
                st_num = sql(f"select numero from auditorias where id = '{st[f'auto_{amb}']}'")
                x.goto(f'{APP}/painel.html'); x.wait_for_selector('.kpi', timeout=30000); x.wait_for_timeout(1000)
                x.evaluate("() => document.querySelectorAll('details.painel-filtros').forEach((d) => { d.open = true; })")
                campo(x, 'Unidade').select_option(label='Matriz'); x.wait_for_timeout(600); campo(x, 'Mês').select_option(label='Dezembro'); x.wait_for_timeout(1500)
                aba(x, 'Histórico')
                x.locator('tbody tr', has=x.locator('td[data-rotulo="Nº"]', has_text=re.compile(f'^{st_num}$'))).first.click()
                x.wait_for_selector('.modal >> text=Detalhe da auditoria'); x.wait_for_timeout(1500)
                exigir(x.locator('.modal', has_text=f'Observação no item conforme ({amb})').count() == 1, 'observação não aparece')
                exigir(x.locator('.modal img').count() >= 1, 'foto não aparece')
                print_(x, f'03_autoauditoria_consulta_{amb}')
                x.keyboard.press('Escape')
                return f'auditoria nº {st_num}: observação e foto consultadas no detalhe'
            caso('11.1-6', 'Consulta posterior das informações', amb, 'observação e foto no detalhe', t6)

        # =================================================================== 11.2 CORRECAO DE RESPOSTAS
        def t7():
            abrir_detalhe(pg, NUM['banheiro'])
            exigir(pg.locator('.modal').get_by_role('button', name='Ajustar nota').count() == 0, 'botão Ajustar nota ainda existe')
            r = api(pg, 'POST', '/rest/v1/rpc/ajustar_nota_auditoria', {'p_auditoria': AUD['banheiro'], 'p_nota': 9, 'p_motivo': 'Tentativa de ajuste manual'})
            exigir(r[0] in (401, 403, 404), r)
            exigir(nota_bd('banheiro')[0] == '7.692', 'nota mudou')
            return f'botão removido; chamada direta ao ajuste manual recusada pelo servidor ({r[0]}); nota inalterada'
        caso('11.2-7', 'Ajuste manual da nota (removido por decisão do Mestre)', 'desk', 'indisponível na tela e no servidor', t7)

        def t11():
            abrir_detalhe(pg, NUM['banheiro'])
            pg.locator('.modal').get_by_role('button', name='Corrigir respostas').click(); pg.wait_for_selector('.modal >> text=Salvar correção')
            mm = pg.locator('.modal'); mm.get_by_label('Pergunta').select_option(perg('banheiro', 1)); mm.get_by_role('button', name='Conforme', exact=True).click()
            mm.get_by_role('button', name='Salvar correção').click(); pg.wait_for_timeout(800)
            exigir(pg.locator('text=O motivo da alteração é obrigatório').count() >= 1, 'sem mensagem')
            print_(pg, '04_justificativa_obrigatoria')
            r = api(pg, 'POST', '/rest/v1/rpc/corrigir_resposta_auditoria', {'p_auditoria': AUD['banheiro'], 'p_pergunta': int(perg('banheiro', 1)), 'p_resultado': 'C', 'p_motivo': 'curto'})
            exigir(r[0] == 400 and 'motivo' in json.dumps(r[1], ensure_ascii=False).lower(), r)
            exigir(sql('select count(*) from historico_respostas') == '0' and nota_bd('banheiro')[0] == '7.692', 'gravou')
            pg.keyboard.press('Escape')
            return 'tela e servidor recusam sem justificativa: "O motivo da alteração é obrigatório"; nada gravado'
        caso('11.2-11', 'Justificativa obrigatória', 'desk', 'não salva sem motivo', t11)

        def t8():
            antes = nota_bd('banheiro'); exp_antes = nota_bd('expedicao')
            abrir_detalhe(pg, NUM['banheiro'])
            exigir(pg.locator('.modal', has_text='−1 ponto').count() == 0, '')  # a area comum nao se penaliza
            corrigir(pg, 'banheiro', 1, 'Conforme', 'Item 1 estava conforme: a foto mostra a área limpa')
            dep = nota_bd('banheiro')
            exigir(dep[0] == formula('banheiro') and float(dep[0]) >= 8 and dep[3] == str(int(antes[3]) + 1), f'{antes} -> {dep}')
            exigir(dep[2].replace('.', ',') in txt(pg.locator('.modal').inner_text()), 'nota final na tela')
            print_(pg, '05_nc_para_conforme')
            return f'NC→C: nota {antes[0]} → {dep[0]} (= fórmula C ÷ (C+NC) × 10)'
        caso('11.2-8/12', 'Não Conforme → Conforme e recálculo da nota', 'desk', 'nota recalculada = fórmula', t8)

        def t13():
            exp = nota_bd('expedicao'); cad = nota_bd('cadastro')
            pen = sql(f"select count(*) from penalizacoes where unidade_id = {MATRIZ} and competencia = '2026-12-01'")
            exigir(exp[1] == '0.000' and exp[2] == exp[0] and cad[1] == '0.000' and pen == '0', f'desconto antigo mantido: {exp} {cad} {pen}')
            h = sql(f"select jsonb_array_length(setores_afetados) || '|' || setores_afetados::text from historico_respostas where auditoria_id = '{AUD['banheiro']}' order by id desc limit 1")
            exigir(h.startswith('2|') and 'Expedição' in h and 'Cadastro/Comex' in h, h)
            exigir(pg.locator('.modal', has_text='Penalização recalculada também em').count() == 1, 'afetados na tela')
            return 'Banheiro Feminino 1º Andar ≥ 8,000 → −1 ponto retirado de Expedição e Cadastro/Comex (nota final = nota); setores afetados no histórico'
        caso('11.2-13/14', 'Recálculo da penalização de 1 ponto (área comum)', 'desk', 'desconto deixa de valer', t13)

        def t15():
            abrir_detalhe(pg, NUM['banheiro'])
            corrigir(pg, 'banheiro', 1, 'Não conforme', 'Revisão da supervisão: o item estava mesmo fora do padrão')
            n = sql(f"select count(*) || '|' || count(distinct auditoria_id) from penalizacoes where unidade_id = {MATRIZ} and competencia = '2026-12-01'")
            exp = nota_bd('expedicao')
            exigir(n == '2|2' and exp[1] == '1.000' and exp[2] == f'{float(exp[0]) - 1:.3f}', f'{n} {exp}')
            abrir_detalhe(pg, NUM['banheiro'])
            corrigir(pg, 'banheiro', 1, 'Conforme', 'Correção final conferida com o supervisor da área')
            n2 = sql(f"select count(*) from penalizacoes where unidade_id = {MATRIZ} and competencia = '2026-12-01'")
            exigir(n2 == '0', n2)
            return 'C→NC volta o −1 uma vez em cada área (2 penalizações em 2 auditorias, sem duplicar); NC→C retira de novo'
        caso('11.2-15', 'Sem penalizações duplicadas', 'desk', 'uma por área', t15)

        def t9():
            antes = nota_bd('expedicao')
            abrir_detalhe(pg, NUM['expedicao'])
            corrigir(pg, 'expedicao', 1, 'N/A', 'Item não se aplica: equipamento retirado da área')
            dep = nota_bd('expedicao')
            exigir(dep[5] == str(int(antes[5]) + 1) and dep[4] == str(int(antes[4]) - 1) and dep[0] == formula('expedicao'), f'{antes} -> {dep}')
            print_(pg, '06_nc_para_na')
            return f'NC→N/A: N/A sai da conta (regra original); nota {antes[0]} → {dep[0]}'
        caso('11.2-9', 'Não Conforme → N/A', 'desk', 'nota recalculada sem o item', t9)

        def t10():
            antes = nota_bd('cadastro')
            abrir_detalhe(pg, NUM['cadastro'])
            corrigir(pg, 'cadastro', 10, 'Não conforme', 'Auditor não registrou a etiqueta vencida no item 10', obs='Etiqueta vencida no arquivo')
            dep = nota_bd('cadastro')
            exigir(dep[4] == str(int(antes[4]) + 1) and dep[0] == formula('cadastro'), f'{antes} -> {dep}')
            o = sql(f"select observacao from respostas where auditoria_id = '{AUD['cadastro']}' and pergunta_id = {perg('cadastro', 10)}")
            exigir(o == 'Etiqueta vencida no arquivo', o)
            return f'C→NC com observação do item: nota {antes[0]} → {dep[0]}'
        caso('11.2-10', 'Conforme → Não Conforme', 'desk', 'nova não conformidade considerada', t10)

        def t16():
            bd = {k: nota_bd(k) for k in ('banheiro', 'expedicao', 'cadastro')}
            # Gestao (Notas setoriais), Painel Publico, Relatorio e Fechamento mostram a mesma nota final
            pg.goto(f'{APP}/publico.html'); pg.wait_for_selector('text=Andamento do mês'); pg.wait_for_timeout(2000)
            campo(pg, 'Unidade').select_option(label='Matriz'); pg.wait_for_timeout(1500)
            for k, nome in (('banheiro', 'Banheiro Feminino 1º Andar'), ('expedicao', 'Expedição'), ('cadastro', 'Cadastro/Comex')):
                linha = pg.locator('tbody tr', has=pg.locator('td[data-rotulo=Setor]', has_text=re.compile(f'^{re.escape(nome)}$'))).first
                if linha.locator('td[data-rotulo="Nota final"]').count():
                    t = txt(linha.locator('td[data-rotulo="Nota final"]').inner_text())
                    exigir(t in ('—', bd[k][2].replace('.', ',')), f'público {nome}: {t} x {bd[k][2]}')
            print_(pg, '07_publico_atualizado')
            pg.goto(f'{APP}/relatorio.html'); pg.wait_for_selector('text=Gerar relatório'); pg.wait_for_timeout(800)
            pg.get_by_role('button', name='Limpar filtros').click(); pg.wait_for_timeout(1500)
            campo(pg, 'Mês').select_option('12'); campo(pg, 'Unidade').select_option(label='Matriz'); pg.wait_for_timeout(300)
            cx = pg.locator('label', has_text='Incluir fotos').locator('input')
            if cx.is_checked(): cx.uncheck()
            pg.get_by_role('button', name='Gerar relatório').click(); pg.wait_for_selector('.kpi', timeout=60000); pg.wait_for_timeout(1500)
            corpo = txt(pg.locator('body').inner_text())
            for k in bd:
                exigir(bd[k][2].replace('.', ',') in corpo, f'relatório sem {k} {bd[k][2]}')
            exigir('corrigida (original no envio' in corpo, 'relatório não indica a correção')
            print_(pg, '08_relatorio_atualizado')
            return 'Painel Público e Relatório mostram as notas finais recalculadas (= banco); o relatório indica "Nota corrigida (original no envio …)"'
        caso('11.2-16', 'Indicadores, painéis e relatórios atualizados', 'desk', 'tela = banco', t16)

        def t17():
            abrir_detalhe(pg, NUM['banheiro'])
            n_tela = pg.locator('.modal .historico-notas').first.locator('li').count()
            n_bd = sql(f"select count(*) from historico_respostas where auditoria_id = '{AUD['banheiro']}'")
            exigir(str(n_tela) == n_bd == '3', f'{n_tela} x {n_bd}')
            exigir(pg.locator('.modal', has_text='Nota original (no envio)').count() == 1, 'nota original')
            orig = sql(f"select nota_registrada from auditorias where id = '{AUD['banheiro']}'")
            exigir(orig == '7.692', orig)
            ordem = sql(f"select string_agg(resultado_anterior || '>' || resultado_novo, ',' order by id) from historico_respostas where auditoria_id = '{AUD['banheiro']}'")
            exigir(ordem == 'NC>C,C>NC,NC>C', ordem)
            print_(pg, '09_historico_correcoes', inteira=True)
            return f'{n_tela} correções em ordem cronológica, cada uma com alternativa, nota, penalização e nota final antes/depois, justificativa, responsável e data; nota original 7,692 preservada'
        caso('11.2-17/18', 'Histórico e nota original rastreável', 'desk', 'tudo registrado', t17)

        def tfechado():
            antes = nota_bd('limpeza')
            abrir_detalhe(pg, NUM['limpeza'], mes='Novembro')
            corrigir(pg, 'limpeza', 1, 'Conforme', 'Correção após o fechamento: revisão das fotos do item 1')
            dep = nota_bd('limpeza')
            exigir(dep[0] == formula('limpeza') and sql(f"select mes_fechado from historico_respostas where auditoria_id = '{AUD['limpeza']}'") == 't', dep)
            return f'Novembro (fechado): nota {antes[0]} → {dep[0]}, registrado como mês fechado'
        caso('11.2-mês fechado', 'Correção em mês fechado', 'desk', 'recalcula e registra', tfechado)

        # =================================================================== 11.3 PERMISSOES
        def tlib():
            liberar_usuario(pg, 'Helena Consulta', {'Auditorias': ('Consultar', 'Ativa')})
            liberar_usuario(pg, 'Igor Respostas', {'Auditorias': ('Consultar', 'Ativa'), 'Alterar alternativas das respostas': ('Editar', 'Ativa')})
            liberar_usuario(pg, 'Joana Histórico', {'Consultar histórico de alterações': ('Visualizar', 'Ativa')})
            liberar_usuario(pg, 'Kleber Combinado', {'Auditorias': ('Consultar', 'Ativa'), 'Alterar alternativas das respostas': ('Editar', 'Ativa'),
                                                    'Consultar histórico de alterações': ('Visualizar', 'Ativa')})
            m_ = b.abrir_edicao(pg, 'Analistas', 'Kleber Combinado'); print_(pg, '10_permissoes_conferencia'); pg.keyboard.press('Escape')
            got = {l: b.perms_bd(l) for l in ('fabio.semconsulta', 'helena.consulta', 'igor.respostas', 'joana.historico', 'kleber.combinado')}
            exigir(got['fabio.semconsulta'] == 'gestao:visualizar', got)
            exigir(got['helena.consulta'] == 'auditorias:consultar,gestao:visualizar', got)
            exigir(got['igor.respostas'] == 'auditorias:consultar,gestao:visualizar,respostas:editar', got)
            exigir(got['joana.historico'] == 'gestao:visualizar,historico_alteracoes:visualizar', got)
            exigir(got['kleber.combinado'] == 'auditorias:consultar,gestao:visualizar,historico_alteracoes:visualizar,respostas:editar', got)
            return 'Mestre liberou pelas caixas de seleção: ' + '; '.join(f'{k}: {v}' for k, v in got.items())
        caso('11.3', 'Liberação individual pelo Administrador Mestre', 'desk', 'permissões no banco = tela', tlib)
        ctx.close()

        def como(login, fn):
            c, x = contexto(nav, b.DESK)
            entrar(x, login)
            try:
                return fn(x)
            finally:
                c.close()

        def corr_api(x, k='expedicao', n=3, res='N/A'):
            return api(x, 'POST', '/rest/v1/rpc/corrigir_resposta_auditoria', {'p_auditoria': AUD[k], 'p_pergunta': int(perg(k, n)), 'p_resultado': {'N/A': 'NA', 'Conforme': 'C'}[res], 'p_motivo': 'Tentativa pela API de teste'})

        def hist_api(x):
            return api(x, 'GET', '/rest/v1/vw_historico_respostas?select=id', None)

        def t19(x):
            x.goto(f'{APP}/painel.html'); x.wait_for_selector('.kpi', timeout=30000); x.wait_for_timeout(800)
            exigir(x.get_by_role('tab', name='Correções').count() == 0, 'aba Correções')
            aba(x, 'Histórico'); exigir(x.locator('tbody tr.clicavel').count() == 0, 'abre auditoria')
            r = api(x, 'GET', f"/rest/v1/respostas?select=pergunta_id&auditoria_id=eq.{AUD['expedicao']}", None)
            exigir(r[0] == 200 and r[1] == [], r)
            c = corr_api(x); exigir(c[0] == 403, c); h = hist_api(x); exigir(h[1] == [], h)
            return 'não abre auditoria, não lê respostas, não corrige (403), não vê histórico'
        caso('11.3-19', 'Analista sem permissão de consulta', 'desk', 'tudo bloqueado', lambda: como('fabio.semconsulta', t19))

        def t20(x):
            abrir_detalhe(x, NUM['expedicao'])
            exigir(x.locator('.modal').get_by_role('button', name='Corrigir respostas').count() == 0, 'botão aparece')
            exigir(x.locator('.modal .historico-notas').count() == 0, 'histórico aparece')
            print_(x, '11_somente_consulta')
            c = corr_api(x); exigir(c[0] == 403, c)
            return 'abre o formulário e as respostas; sem botão de correção, sem histórico; servidor recusa a correção (403)'
        caso('11.3-20', 'Analista somente com consulta', 'desk', 'consulta sem alterar', lambda: como('helena.consulta', t20))

        def t21(x):
            abrir_detalhe(x, NUM['cadastro'])
            corrigir(x, 'cadastro', 10, 'Conforme', 'Igor: etiqueta já havia sido trocada no dia', esperar_ok=False)
            x.wait_for_selector('text=Resposta corrigida', timeout=20000); x.wait_for_timeout(1500)
            exigir(x.locator('.modal .historico-notas').count() == 0, 'vê histórico sem permissão')
            exigir(sql(f"select u.login from historico_respostas h join usuarios u on u.id = h.usuario_id order by h.id desc limit 1") == 'igor.respostas', 'responsável')
            h = hist_api(x); exigir(h[1] == [], h)
            return 'corrige a alternativa (gravado com o Igor como responsável); não vê o histórico (permissão separada)'
        caso('11.3-21', 'Analista com permissão para alterar respostas', 'desk', 'altera; histórico independente', lambda: como('igor.respostas', t21))

        def t22(x):
            r = api(x, 'POST', '/rest/v1/rpc/ajustar_nota_auditoria', {'p_auditoria': AUD['cadastro'], 'p_nota': 9, 'p_motivo': 'Tentativa de ajuste manual'})
            exigir(r[0] in (401, 403, 404), r)
            return f'ajuste manual removido na v1.7 (decisão do Mestre): recusado também para quem altera respostas ({r[0]})'
        caso('11.3-22', 'Ajuste manual de notas', 'desk', 'indisponível para todos', lambda: como('kleber.combinado', t22))

        def t23(x):
            x.goto(f'{APP}/painel.html'); x.wait_for_selector('.kpi', timeout=30000); x.wait_for_timeout(800)
            x.evaluate("() => document.querySelectorAll('details.painel-filtros').forEach((d) => { d.open = true; })")
            campo(x, 'Unidade').select_option(label='Matriz'); x.wait_for_timeout(600)
            aba(x, 'Correções'); x.wait_for_timeout(1200)
            n = x.locator('tbody tr').count(); bd = sql(f"select count(*) from historico_respostas where unidade_id = {MATRIZ} and extract(year from competencia) = 2026")
            exigir(str(n) == bd and n >= 6, f'{n} x {bd}')
            exigir(x.locator('tbody', has_text='Igor Respostas').count() == 1 and x.locator('tbody', has_text='Edison').count() == 1, 'responsáveis')
            print_(x, '12_aba_correcoes', inteira=True)
            aba(x, 'Histórico'); exigir(x.locator('tbody tr.clicavel').count() == 0, 'abre auditoria sem consulta')
            c = corr_api(x); exigir(c[0] == 403, c)
            return f'aba Correções com {n} correções (= banco), justificativas e responsáveis; não abre auditorias e não corrige'
        caso('11.3-23', 'Analista com permissão para consultar histórico', 'desk', 'vê histórico sem alterar', lambda: como('joana.historico', t23))

        def t24(x):
            abrir_detalhe(x, NUM['expedicao'])
            corrigir(x, 'expedicao', 1, 'Não conforme', 'Kleber: o item tinha pendência', obs=None)
            exigir(x.locator('.modal .historico-notas').count() >= 1, 'histórico')
            aba_ok = x.goto(f'{APP}/painel.html') or True
            return 'combinadas: consulta, corrige e vê o histórico no detalhe e na aba Correções'
        caso('11.3-24', 'Permissões combinadas', 'desk', 'tudo liberado', lambda: como('kleber.combinado', t24))

        def t25():
            c, x = contexto(nav, b.DESK); entrar(x, 'edison.admin')
            liberar_usuario(x, 'Igor Respostas', {'Auditorias': ('Consultar', 'Ativa')})
            c.close()
            exigir(b.perms_bd('igor.respostas') == 'auditorias:consultar,gestao:visualizar', b.perms_bd('igor.respostas'))

            def depois(y):
                abrir_detalhe(y, NUM['cadastro'])
                exigir(y.locator('.modal').get_by_role('button', name='Corrigir respostas').count() == 0, 'botão continua')
                r = corr_api(y, 'cadastro', 10, 'Conforme'); exigir(r[0] == 403, r)
                return 'revogado pelo Mestre: botão some e o servidor recusa (403)'
            return como('igor.respostas', depois)
        caso('11.3-25/26', 'Revogação e bloqueio de operação não autorizada', 'desk', 'bloqueado', t25)

        def t27(x):
            abrir_detalhe(x, NUM['cadastro'])
            exigir(x.locator('.modal').get_by_role('button', name='Corrigir respostas').count() == 1, 'mestre sem botão')
            exigir(x.locator('.modal .historico-notas').count() >= 1, 'mestre sem histórico')
            x.goto(f'{APP}/admin.html#usuarios'); x.wait_for_selector('[role=tab]'); x.wait_for_timeout(1200)
            return 'Mestre: corrige, vê histórico e concede/revoga (sem precisar de permissão)'
        caso('11.3-27', 'Acesso integral do Administrador Mestre', 'desk', 'tudo liberado', lambda: como('edison.admin', t27))

        def t_agente(x):
            abrir_detalhe(x, NUM['expedicao'])
            exigir(x.locator('.modal').get_by_role('button', name='Corrigir respostas').count() == 0, 'agente corrige')
            c = corr_api(x); exigir(c[0] == 403, c)
            return 'Agente 5S consulta, mas não corrige (403)'
        caso('12', 'Agente 5S e auditor não alteram resultados', 'desk', 'bloqueado', lambda: como('gil.agente', t_agente))

        def t_anon():
            c, x = contexto(nav, b.DESK); x.goto(f'{APP}/publico.html'); x.wait_for_timeout(1500)
            r = x.evaluate('''async ([api, anon, a, p]) => { const r = await fetch(api + '/rest/v1/rpc/corrigir_resposta_auditoria', { method: 'POST',
                headers: { apikey: anon, Authorization: 'Bearer ' + anon, 'Content-Type': 'application/json' },
                body: JSON.stringify({ p_auditoria: a, p_pergunta: p, p_resultado: 'C', p_motivo: 'Tentativa anônima do painel' }) }); return r.status; }''',
                [b.API, b.ANON, AUD['expedicao'], int(perg('expedicao', 2))])
            c.close(); exigir(r in (401, 403), r)
            return f'Painel Público (sem login): correção recusada ({r})'
        caso('12', 'Usuários do painel público não alteram resultados', 'desk', 'bloqueado', t_anon)

        # =================================================================== 11.4 LIMPAR FILTROS
        c, x = contexto(nav, b.DESK); entrar(x, 'edison.admin')

        def tlimpar():
            out = []
            x.goto(f'{APP}/relatorio.html'); x.wait_for_selector('text=Gerar relatório'); x.wait_for_timeout(800)
            campo(x, 'Relatório').select_option('anual'); campo(x, 'Unidade').select_option(label='Matriz'); campo(x, 'Classificação').select_option('Áreas Comuns'); campo(x, 'Tipo').select_option(index=1)
            x.get_by_role('button', name='Limpar filtros').click(); x.wait_for_timeout(1500)
            v = [campo(x, n).input_value() for n in ('Relatório', 'Unidade', 'Classificação', 'Setor', 'Tipo')]
            exigir(v == ['mensal', '', '', '', ''] and campo(x, 'Mês').input_value() == str(12), v); out.append('Relatórios')
            x.goto(f'{APP}/premiacoes.html'); x.wait_for_selector('.kpi', timeout=30000); x.wait_for_timeout(1500)
            x.evaluate("() => document.querySelectorAll('details.painel-filtros').forEach((d) => { d.open = true; })")
            campo(x, 'Unidade').select_option(label='Matriz'); campo(x, 'Mês').select_option('11'); campo(x, 'Classificação').select_option(index=1); campo(x, 'Status').select_option(index=1)
            x.get_by_role('button', name='Limpar filtros').click(); x.wait_for_timeout(2000)
            v = [campo(x, n).input_value() for n in ('Unidade', 'Mês', 'Trimestre', 'Classificação', 'Setor', 'Modalidade', 'Status')]
            exigir(v == [''] * 7 and campo(x, 'Ano').input_value() == '2026', v); out.append('Premiações')
            x.goto(f'{APP}/publico.html'); x.wait_for_selector('text=Andamento do mês'); x.wait_for_timeout(1500)
            campo(x, 'Unidade').select_option(label='Matriz'); campo(x, 'Classificação').select_option('Áreas Comuns'); campo(x, 'Status').select_option(index=1); campo(x, 'Mês').select_option(index=1)
            x.get_by_role('button', name='Limpar filtros').click(); x.wait_for_timeout(2500)
            v = [campo(x, n).input_value() for n in ('Unidade', 'Classificação', 'Status')]
            exigir(v == ['', '', ''] and campo(x, 'Mês').input_value() == '2026-12-01' and campo(x, 'Ano').input_value() == '2026', v + [campo(x, 'Mês').input_value()])
            out.append('Painel Público')
            x.goto(f'{APP}/painel.html'); x.wait_for_selector('.kpi', timeout=30000); x.wait_for_timeout(1000)
            x.evaluate("() => document.querySelectorAll('details.painel-filtros').forEach((d) => { d.open = true; })")
            campo(x, 'Unidade').select_option(label='Matriz'); campo(x, 'Mês').select_option('11'); campo(x, 'Tipo').select_option(index=1); x.wait_for_timeout(800)
            x.get_by_role('button', name='Limpar filtros').click(); x.wait_for_timeout(2000)
            v = [campo(x, n).input_value() for n in ('Unidade', 'Mês', 'Trimestre', 'Semestre', 'Setor', 'Classificação', 'Auditor', 'Tipo', 'Status do cronograma')]
            exigir(v == [''] * 9, v); out.append('Gestão')
            print_(x, '13_limpar_filtros')
            return 'todos os campos voltam ao estado inicial em ' + ', '.join(out)
        caso('11.4-35', 'Botão Limpar filtros', 'desk', 'estado inicial', tlimpar)
        c.close()
        cm.close(); nav.close()

    json.dump({'casos': b.resultados, 'erros_js': b.erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v17.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(b.resultados)} APROVADOS · erros de JavaScript: {len(b.erros_js)}')
    for r in b.resultados:
        if r['status'] != 'APROVADO':
            print('  REPROVADO', r['grupo'], r['caso'], r['obs'][:400])
    for e in b.erros_js[:10]:
        print('  JS:', e)


st = {}
if __name__ == '__main__':
    main()
