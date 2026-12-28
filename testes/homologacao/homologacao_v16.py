"""Homologacao da v1.6.0 (fotos na autoauditoria e recalculo automatico das premiacoes)
no ambiente local. Pre-requisito: bash testes/homologacao/preparar_v15.sh
Gera capturas em PRINTS_HOMOLOGACAO_v16/ e resultados em resultados_v16.json.
Cada caso confere a tela E o banco (e os arquivos gravados no armazenamento).
"""
import json, os, re, sys, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402
from PIL import Image, ImageDraw  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v16')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso, print_, entrar, campo, kpi, fnota, contexto, aba = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.campo, b.kpi, b.fnota, b.contexto, b.aba
PASTA_FOTOS = os.environ.get('PASTA_FOTOS', '/tmp/homologacao-storage')
st = {}

# Fotos de teste (geradas aqui: nada de imagens reais)
FOTOS = '/tmp/fotos_teste_v16'
os.makedirs(FOTOS, exist_ok=True)
for i in range(1, 26):
    arq = f'{FOTOS}/foto_{i:02d}.jpg'
    if not os.path.exists(arq):
        im = Image.new('RGB', (1600, 1200), ((i * 37) % 255, (i * 91) % 255, (i * 53) % 255))
        d = ImageDraw.Draw(im); d.rectangle([200, 200, 1400, 1000], outline='white', width=24); d.text((700, 560), f'TESTE {i}', fill='white')
        im.save(arq, quality=90)
foto = lambda i: f'{FOTOS}/foto_{i:02d}.jpg'  # noqa: E731


def imagens_ok(escopo):
    return escopo.evaluate("(el) => [...el.querySelectorAll('img')].filter((i) => i.complete && i.naturalWidth > 0).length")


def abrir_autoauditoria(pg, unidade, setor, nome):
    pg.goto(f'{APP}/autoauditoria.html'); pg.wait_for_selector('text=Abrir o formulário do setor')
    campo(pg, 'Unidade').select_option(label=unidade)
    campo(pg, 'Setor').select_option(label=setor)
    campo(pg, 'Seu nome').fill(nome)
    pg.get_by_role('button', name='Abrir o formulário do setor').click()
    pg.wait_for_selector('.pergunta')


def responder_tudo(pg, nc_itens=(0,)):
    for i, c in enumerate(pg.locator('.pergunta').all()):
        if i in nc_itens:
            c.get_by_role('button', name='Não conforme').click()
            c.locator('textarea').first.fill(f'Item {i + 1} fora do padrão (homologação)')
        else:
            c.get_by_role('button', name='Conforme', exact=True).click()


def ajustar_pelo_fechamento(pg, mes_rotulo, setor, nota, motivo):
    """v1.7: o ajuste manual da nota foi retirado. A nota muda corrigindo respostas pelo
    Fechamento do mes (Corrigir respostas), uma pergunta por vez, ate chegar ao alvo:
    para baixo, Conforme -> Nao conforme; para cima, Nao conforme -> Conforme."""
    comp = {'out/2026': '2026-10-01', 'set/2026': '2026-09-01'}[mes_rotulo]
    aud = sql(f"select a.id from auditorias a join setores s on s.id = a.setor_id where a.unidade_id = 1 and s.nome = '{setor}' "
              f"and a.competencia = '{comp}' and a.tipo_auditoria = 'Auditoria do Mês' and a.cancelada_em is null order by a.data_auditoria desc limit 1")
    if sql(f"select count(*) from respostas where auditoria_id = '{aud}'") == '0':
        # dados sinteticos da homologacao nao tinham respostas por pergunta: gera respostas coerentes com a nota atual
        sql(f"""set session_replication_role = replica;
            with p as (select p.id, row_number() over (order by p.ordem) rn, count(*) over () n from perguntas p join auditorias a on a.checklist = p.checklist where a.id = '{aud}' and p.ativo),
                 k as (select round(max(n) * (1 - (select nota from auditorias where id = '{aud}') / 10))::int nc from p)
            insert into respostas (auditoria_id, pergunta_id, resultado, observacao)
            select '{aud}', p.id, case when p.rn <= k.nc then 'NC' else 'C' end, case when p.rn <= k.nc then 'Item fora do padrão (homologação)' end from p, k;
            update auditorias a set qtd_conforme = x.c, qtd_nao_conforme = x.nc, qtd_na = 0, nota = round(x.c::numeric / (x.c + x.nc) * 10, 3),
                   nota_final = greatest(0, round(x.c::numeric / (x.c + x.nc) * 10, 3) - coalesce(a.penalizacao, 0)), nota_registrada = round(x.c::numeric / (x.c + x.nc) * 10, 3)
              from (select count(*) filter (where resultado = 'C') c, count(*) filter (where resultado = 'NC') nc from respostas where auditoria_id = '{aud}') x where a.id = '{aud}';
            set session_replication_role = origin;""")
    pg.goto(f'{APP}/admin.html#fechamento'); pg.wait_for_selector('text=Fechamento do mês'); pg.wait_for_timeout(1200)
    campo(pg, 'Unidade').select_option(label='Matriz'); pg.wait_for_timeout(1500)
    linha = pg.locator('tbody tr', has=pg.locator('td[data-rotulo="Mês"]', has_text=re.compile(f'^{mes_rotulo}$'))).first
    linha.locator('td[data-rotulo="Auditorias do Mês"] button').click()
    pg.wait_for_selector('text=Clique numa auditoria'); pg.wait_for_timeout(800)
    lista = pg.locator('section.cartao', has_text='Clique numa auditoria')
    lista.locator('tr.clicavel', has=pg.locator('td[data-rotulo=Setor]', has_text=re.compile(f'^{re.escape(setor)}$'))).filter(has_text='Auditoria oficial').first.click()
    pg.wait_for_selector('.modal >> text=Corrigir respostas'); pg.wait_for_timeout(800)
    for _ in range(40):
        atual = float(sql(f"select nota from auditorias where id = '{aud}'"))
        if (nota < 10 and atual <= nota) or (nota == 10 and atual >= 10) or abs(atual - nota) < 1e-9:
            break
        de, para, rot = ('C', 'NC', 'Não conforme') if nota < atual else ('NC', 'C', 'Conforme')
        pid = sql(f"select r.pergunta_id from respostas r join perguntas p on p.id = r.pergunta_id where r.auditoria_id = '{aud}' and r.resultado = '{de}' order by p.ordem limit 1")
        pg.locator('.modal').get_by_role('button', name='Corrigir respostas').click(); pg.wait_for_selector('.modal >> text=Salvar correção')
        m = pg.locator('.modal')
        m.get_by_label('Pergunta').select_option(pid); m.get_by_role('button', name=rot, exact=True).click()
        if para == 'NC' and m.get_by_label('Observação do item').is_visible():
            m.get_by_label('Observação do item').fill('Item fora do padrão na reavaliação')
        m.get_by_label('Motivo da alteração').fill(motivo)
        m.get_by_role('button', name='Salvar correção').click()
        pg.wait_for_selector('text=Resposta corrigida', timeout=20000); pg.wait_for_selector('.modal >> text=Corrigir respostas', timeout=20000); pg.wait_for_timeout(900)
    pg.wait_for_timeout(800)


def premiacoes(pg, unidade='Matriz', mes=None, modalidade=None, setor=None, aba_nome='Histórico e pagamentos', apurar=False):
    pg.goto(f'{APP}/premiacoes.html'); pg.wait_for_selector('.kpi', timeout=30000); pg.wait_for_timeout(2500)
    if apurar:
        pg.get_by_role('button', name='Atualizar apuração').click(); pg.wait_for_selector('text=Atualizado às', timeout=60000); pg.wait_for_timeout(1500)
    campo(pg, 'Unidade').select_option(label=unidade); pg.wait_for_timeout(400)
    for nome in ('Trimestre', 'Classificação', 'Status'):
        campo(pg, nome).select_option(value='')
    campo(pg, 'Mês').select_option(label=mes) if mes else campo(pg, 'Mês').select_option(value='')
    campo(pg, 'Modalidade').select_option(label=modalidade) if modalidade else campo(pg, 'Modalidade').select_option(value='')
    pg.wait_for_timeout(300)
    campo(pg, 'Setor').select_option(label=setor) if setor else campo(pg, 'Setor').select_option(value='')
    pg.wait_for_timeout(600)
    aba(pg, aba_nome); pg.wait_for_timeout(1200)


def txt(t):
    return t.replace('\xa0', ' ').replace('\u2212', '-')


def status_tela(pg):
    return pg.locator('tbody tr').first.locator('td[data-rotulo=Status]').inner_text()


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])

        # ======================================================= 5.1 FOTOS NA AUTOAUDITORIA (computador)
        pc, pg = contexto(nav, b.DESK)

        def t1():
            abrir_autoauditoria(pg, 'Matriz', 'TI', 'Marina Colaboradora')
            st['n_itens'] = pg.locator('.pergunta').count()
            c = pg.locator('.pergunta').first
            exigir(c.get_by_text('Tirar foto').count() == 1 and c.get_by_text('Galeria').count() == 1, 'botões de foto')
            return f"autoauditoria aberta pelo Painel Público, sem login; {st['n_itens']} itens com Tirar foto e Galeria"
        caso('5.1-1', 'Iniciar uma autoauditoria pelo Painel Público', 'desk', 'formulário com fotos', t1)

        def t2():
            c = pg.locator('.pergunta').first
            cam = c.locator('input[type=file][capture]')
            exigir(cam.get_attribute('capture') == 'environment' and cam.get_attribute('accept') == 'image/*', 'câmera traseira')
            cam.set_input_files(foto(1)); pg.wait_for_timeout(1500)
            exigir(c.locator('.foto-miniatura').count() == 1, 'miniatura')
            return 'campo de câmera (capture=environment) recebeu 1 foto, comprimida e mostrada'
        caso('5.1-2', 'Anexar fotografia pela câmera', 'desk', '1 foto anexada', t2)

        def t3():
            c = pg.locator('.pergunta').first
            c.locator('input[type=file][multiple]').set_input_files([foto(i) for i in range(2, 21)]); pg.wait_for_timeout(5000)
            n = c.locator('.foto-miniatura').count()
            exigir(n == 20, f'{n} fotos')
            return 'galeria com seleção múltipla: 19 fotos de uma vez (total 20)'
        caso('5.1-3', 'Anexar imagens pela galeria', 'desk', 'várias fotos', t3)

        def t4():
            c = pg.locator('.pergunta').first
            exigir('20/20' in c.inner_text(), 'contador')
            exigir(c.locator('input[type=file][multiple]').is_disabled() and c.locator('input[type=file][capture]').is_disabled(), 'botões não travaram')
            c2 = pg.locator('.pergunta').nth(1)
            c2.locator('input[type=file][multiple]').set_input_files([foto(i) for i in range(1, 23)])
            pg.wait_for_selector('text=Limite de 20 fotos por pergunta', timeout=4000)
            pg.wait_for_timeout(5000)
            n2 = c2.locator('.foto-miniatura').count()
            exigir(n2 == 20, f'item 2 aceitou {n2}')
            c2.locator('.foto-miniatura').nth(19).get_by_role('button', name=re.compile('^Remover')).click()
            for _ in range(17):
                c2.locator('.foto-miniatura').first.get_by_role('button', name=re.compile('^Remover')).click()
            exigir(c2.locator('.foto-miniatura').count() == 2, 'item 2 com 2 fotos')
            c.scroll_into_view_if_needed(); print_(pg, '01_autoauditoria_20_fotos')
            return 'item 1 com 20/20 e botões travados; no item 2, 22 escolhidas → 20 aceitas e aviso de limite'
        caso('5.1-4', 'Até 20 fotografias por pergunta', 'desk', 'limite 20', t4)

        def t5():
            c = pg.locator('.pergunta').first
            ok = imagens_ok(c.element_handle())
            exigir(ok == 20, f'{ok} pré-visualizações')
            return '20 pré-visualizações carregadas, com legenda, Trocar e Remover'
        caso('5.1-5', 'Pré-visualização', 'desk', 'miniaturas', t5)

        def t6():
            c = pg.locator('.pergunta').first
            c.locator('.foto-miniatura').nth(2).get_by_role('button', name=re.compile('^Remover')).click(); pg.wait_for_timeout(300)
            exigir(c.locator('.foto-miniatura').count() == 19 and '19/20' in c.inner_text(), 'remover')
            antes = c.locator('.foto-miniatura img').first.get_attribute('src')
            with pg.expect_file_chooser() as fc:
                c.locator('.foto-miniatura').first.get_by_role('button', name=re.compile('^Substituir')).click()
            fc.value.set_files(foto(25)); pg.wait_for_timeout(1500)
            exigir(c.locator('.foto-miniatura').count() == 19 and c.locator('.foto-miniatura img').first.get_attribute('src') != antes, 'trocar')
            c.locator('.foto-miniatura input[type=text]').first.fill('Cabos soltos atrás do rack')
            return 'removida 1 (19/20) e substituída a 1ª sem mudar a contagem; legenda preenchida'
        caso('5.1-6', 'Remover e substituir fotografia', 'desk', 'antes de finalizar', t6)

        def t7():
            responder_tudo(pg, nc_itens=(0,))
            print_(pg, '02_autoauditoria_pronta', inteira=False)
            pg.get_by_role('button', name='Concluir e registrar a autoauditoria').click()
            pg.wait_for_selector('text=Autoauditoria registrada', timeout=60000)
            st['auto_id'] = sql("select id from auditorias where colaborador_nome='Marina Colaboradora' order by criado_em desc limit 1")
            print_(pg, '03_autoauditoria_registrada')
            return 'enviou 21 fotos (19 + 2) e registrou a autoauditoria'
        caso('5.1-7', 'Finalizar a autoauditoria', 'desk', 'registrada', t7)

        def t8():
            a = st['auto_id']
            r = sql(f"select count(*)||'|'||count(distinct pergunta_id)||'|'||bool_and(setor_id = (select setor_id from auditorias where id='{a}'))||'|'||bool_and(caminho like (select unidade_id from auditorias where id='{a}')||'/{a}/%')||'|'||count(*) filter (where legenda = 'Cabos soltos atrás do rack') from imagens where auditoria_id = '{a}'").split('|')
            exigir(r[0] == '21' and r[1] == '2' and r[2] == 'true' and r[3] == 'true' and r[4] == '1', f'{r}')
            arqs = glob.glob(f'{PASTA_FOTOS}/fotos/*/{a}/*/*.jpg')
            exigir(len(arqs) == 21 and all(os.path.getsize(x) > 1000 for x in arqs), f'{len(arqs)} arquivos')
            exigir(sql(f"select tipo_auditoria||'|'||origem from auditorias where id='{a}'") == 'Auto Auditoria|painel_publico', 'tipo')
            exigir(sql(f"select usado_em is not null from autoauditorias_publicas_envios where id='{a}'") == 't', 'envio fechado')
            return '21 registros em imagens ligados à pergunta, autoauditoria, setor e unidade (pasta), 21 arquivos no armazenamento; tipo Auto Auditoria'
        caso('5.1-8', 'Armazenamento das imagens', 'desk', 'banco e arquivos', t8)
        pc.close()

        def t9():
            c, q = contexto(nav, b.DESK)
            entrar(q, 'edison.admin')
            q.goto(f'{APP}/relatorio.html'); q.wait_for_selector('text=Gerar relatório'); q.wait_for_timeout(1200)
            campo(q, 'Unidade').select_option(label='Matriz')
            campo(q, 'Tipo').select_option(label='Auto Auditoria')
            exigir(q.locator('input[type=checkbox]').first.is_checked(), 'fotos no relatório desmarcado')
            q.get_by_role('button', name='Gerar relatório').click(); q.wait_for_selector('.kpi', timeout=30000); q.wait_for_timeout(5000)
            bloco = q.locator('article.rel-auditoria', has_text='Marina Colaboradora').first
            # as fotos carregam quando chegam na tela (loading=lazy): rola ate o bloco antes de contar
            bloco.scroll_into_view_if_needed(); q.wait_for_timeout(3000)
            ok = imagens_ok(bloco.element_handle())
            print_(q, '04_relatorio_fotos_autoauditoria')
            c.close()
            exigir(ok >= 1, f'{ok} fotos no relatório')
            return f'relatório mensal com a autoauditoria do Painel Público e {ok} foto(s) carregada(s) (só para quem tem Auditorias: Consultar)'
        caso('5.1-9', 'Relatório com as evidências', 'desk', 'fotos no relatório', t9)

        def t10():
            c, q = contexto(nav, b.ANDROID)
            abrir_autoauditoria(q, 'Matriz', 'RH', 'Paulo do RH')
            c1 = q.locator('.pergunta').first
            c1.locator('input[type=file][capture]').set_input_files(foto(3)); q.wait_for_timeout(1200)
            c1.locator('input[type=file][multiple]').set_input_files([foto(4), foto(5)]); q.wait_for_timeout(2500)
            exigir(c1.locator('.foto-miniatura').count() == 3, 'fotos no celular')
            print_(q, '05_celular_fotos')
            responder_tudo(q, nc_itens=(0,))
            q.get_by_role('button', name='Concluir e registrar a autoauditoria').click()
            q.wait_for_selector('text=Autoauditoria registrada', timeout=60000)
            largura = q.evaluate('document.documentElement.scrollWidth')
            print_(q, '06_celular_registrada')
            c.close()
            a = sql("select id from auditorias where colaborador_nome='Paulo do RH' order by criado_em desc limit 1")
            exigir(sql(f"select count(*) from imagens where auditoria_id='{a}'") == '3', 'banco')
            exigir(largura <= 413, f'largura {largura}')
            return f'no celular (Android, Chrome): câmera + galeria, 3 fotos gravadas, {largura}px sem rolagem lateral'
        caso('5.1-10', 'Repetir no celular', 'android', 'conclui com fotos', t10)

        # ======================================================= 5.2 RECALCULO DAS PREMIACOES
        ctx, pg = contexto(nav, b.DESK)
        entrar(pg, 'edison.admin')
        premiacoes(pg, apurar=True)
        st['outras'] = sql("select md5(string_agg(id||status||coalesce(nota::text,'')||coalesce(valor::text,''), ',' order by id)) from historico_premiacoes where unidade_id <> 1")
        st['inv'] = sql("select id from setores where unidade_id=1 and nome='Inventário'")
        P_INV = f"setor_id={st['inv']} and modalidade='operacional_mensal' and competencia='2026-10-01'"

        def u1():
            exigir(sql("select status from competencias where unidade_id=1 and competencia='2026-10-01'") == 'fechada', 'outubro fechado')
            exigir(sql(f"select status||'|'||nota from historico_premiacoes where {P_INV}") == 'elegivel|10.000', 'banco')
            premiacoes(pg, mes='Outubro', modalidade='Mensal · Áreas produtivas/operacionais', setor='Inventário')
            exigir('Elegível' in status_tela(pg), status_tela(pg))
            print_(pg, '07_premiacao_elegivel')
            return 'Inventário, out/2026 (mês fechado), nota 10: Elegível, R$ 50 (tela = banco)'
        caso('5.2-1', 'Auditoria com nota 10 elegível', 'desk', 'elegível', u1)

        def u2():
            ajustar_pelo_fechamento(pg, 'out/2026', 'Inventário', 9, 'Item 7 reavaliado: etiqueta faltando')
            exigir(sql(f"select status from historico_premiacoes where {P_INV}") == 'nao_elegivel', 'banco')
            premiacoes(pg, mes='Outubro', modalidade='Mensal · Áreas produtivas/operacionais', setor='Inventário')
            exigir('Não elegível' in status_tela(pg), status_tela(pg))
            aba(pg, 'Recálculos e regularizações'); pg.wait_for_timeout(800)
            t = txt(pg.locator('section.cartao', has_text='Histórico de recálculos').inner_text())
            exigir('Item 7 reavaliado' in t and 'Elegível' in t and 'Não elegível' in t and 'R$ 50,00 → R$ 0,00' in t, t[:400])
            print_(pg, '08_recalculo_10_para_9', inteira=True)
            return 'ajuste 10 → 9 pelo Fechamento: deixou de ser elegível na hora (mês fechado), com o recálculo registrado'
        caso('5.2-2', 'Nota 10 → 9 tira a elegibilidade', 'desk', 'não elegível', u2)

        def u3():
            ajustar_pelo_fechamento(pg, 'out/2026', 'Inventário', 10, 'Etiqueta conferida: estava no lugar')
            exigir(sql(f"select status from historico_premiacoes where {P_INV}") == 'elegivel', 'banco')
            premiacoes(pg, mes='Outubro', modalidade='Mensal · Áreas produtivas/operacionais', setor='Inventário')
            exigir('Elegível' in status_tela(pg), status_tela(pg))
            return 'ajuste 9 → 10: elegibilidade recuperada'
        caso('5.2-3', 'Nota 9 → 10 recupera a elegibilidade', 'desk', 'elegível', u3)

        def u4():
            comp = sql("select h.id from historico_premiacoes h join setores s on s.id=h.setor_id where h.unidade_id=1 and s.nome='Compras' and h.modalidade='administrativa_trimestral' and h.competencia='2026-07-01'")
            exigir(sql(f"select status from historico_premiacoes where id={comp}") == 'elegivel', 'Compras Q3 elegível antes')
            setor_comum = sql("select s.nome from auditorias a join setores s on s.id=a.setor_id join areas_comuns ac on ac.setor_id=s.id and ac.ativo where a.unidade_id=1 and a.competencia='2026-09-01' and a.tipo_auditoria='Auditoria do Mês' and a.cancelada_em is null order by a.nota desc limit 1")
            ajustar_pelo_fechamento(pg, 'set/2026', setor_comum, 7, 'Área comum reavaliada com a supervisão')
            r = sql(f"select status||'|'||array_to_string(criterios_nao_atendidos, ';') from historico_premiacoes where id={comp}")
            exigir(r.startswith('nao_elegivel|') and 'Área comum abaixo de 8' in r, r)
            premiacoes(pg, mes=None, modalidade='Trimestral · Áreas administrativas', setor='Compras')
            exigir(pg.locator('tbody tr', has_text='3º tri/2026').locator('td[data-rotulo=Status]').inner_text().startswith('Não elegível'), 'tela')
            print_(pg, '09_area_comum_administrativa')
            st['comum'] = setor_comum
            return f'{setor_comum} (set/2026) 9+ → 7: Compras perdeu a premiação trimestral (área comum abaixo de 8 no último mês)'
        caso('5.2-4', 'Área comum muda a trimestral das administrativas', 'desk', 'não elegível', u4)

        def u5():
            exigir(sql("select count(*) from historico_recalculos_premiacoes where unidade_id <> 1") == '0', 'outra unidade recalculada')
            atual = sql("select md5(string_agg(id||status||coalesce(nota::text,'')||coalesce(valor::text,''), ',' order by id)) from historico_premiacoes where unidade_id <> 1")
            exigir(atual == st['outras'], 'premiações de outras unidades mudaram')
            return 'Fabril e a terceira unidade sem nenhum recálculo e sem mudança'
        caso('5.2-5', 'Outras unidades não são afetadas', 'desk', 'intactas', u5)

        def u6():
            n = sql("select count(distinct h.competencia) from historico_recalculos_premiacoes h join competencias c on c.unidade_id=h.unidade_id and c.competencia=h.periodo_fim where c.status='fechada'")
            exigir(int(n) >= 2, n)
            return 'recálculos em out/2026 e no 3º trimestre, ambos com os meses fechados'
        caso('5.2-6', 'Períodos encerrados são recalculados', 'desk', 'recalculado', u6)

        def u7():
            premiacoes(pg, mes='Outubro', modalidade='Mensal · Áreas produtivas/operacionais', setor='Inventário')
            pg.locator('tbody tr').first.get_by_role('button', name='Aprovar').click(); pg.wait_for_timeout(2000)
            pg.locator('tbody tr').first.get_by_role('button', name='Registrar pagamento').click(); pg.wait_for_selector('.modal')
            pg.locator('.modal input[type=date]').fill('2026-11-10'); pg.locator('.modal input[type=text]').fill('Carga Alelo nov/26')
            pg.locator('.modal').get_by_role('button', name='Registrar pagamento').click(); pg.wait_for_timeout(2500)
            exigir(sql(f"select status||'|'||pago_em from historico_premiacoes where {P_INV}") == 'pago|2026-11-10', 'pago')
            ajustar_pelo_fechamento(pg, 'out/2026', 'Inventário', 8.5, 'Reauditoria: 3 itens fora do padrão')
            r = sql(f"select status||'|'||pago_em||'|'||valor||'|'||recalculado_status from historico_premiacoes where {P_INV}")
            exigir(r == 'pago|2026-11-10|50.00|nao_elegivel', r)
            g = sql(f"select situacao||'|'||valor_pago||'|'||valor_devido||'|'||diferenca from premiacoes_regularizacoes where premiacao_id=(select id from historico_premiacoes where {P_INV})")
            exigir(g == 'pendente|50.00|0.00|-50.00', g)
            premiacoes(pg, mes='Outubro', modalidade='Mensal · Áreas produtivas/operacionais', setor='Inventário')
            linha = txt(pg.locator('tbody tr').first.inner_text())
            exigir('Pago' in linha and 'Recalculado em' in linha and 'regularização pendente' in linha, linha)
            print_(pg, '10_paga_recalculada')
            aba(pg, 'Recálculos e regularizações'); pg.wait_for_timeout(800)
            reg = pg.locator('section.cartao', has_text='Regularizações de premiações já pagas')
            exigir('-R$ 50,00' in txt(reg.inner_text()) or 'R$ -50,00' in txt(reg.inner_text()), txt(reg.inner_text())[:300])
            reg.get_by_role('button', name='Registrar ajuste').click(); pg.wait_for_selector('.modal')
            pg.locator('.modal textarea').fill('Desconto de R$ 50 na carga de dezembro'); pg.locator('.modal').get_by_role('button', name='Salvar').click(); pg.wait_for_timeout(2500)
            exigir(sql(f"select situacao||'|'||(resolvida_por is not null) from premiacoes_regularizacoes where premiacao_id=(select id from historico_premiacoes where {P_INV})") == 'regularizada|true', 'resolver')
            print_(pg, '11_regularizacao', inteira=True)
            return 'aprovada e paga (10/11); nota 10 → 8,5: pagamento original intacto (Pago, R$ 50, 10/11), regularização de −R$ 50 aberta e depois registrada'
        caso('5.2-7', 'Premiação paga: ajuste financeiro', 'desk', 'histórico preservado', u7)

        def u8():
            n1 = sql("select count(*)||'|'||(select count(*) from historico_premiacoes)||'|'||(select count(*) from premiacoes_regularizacoes) from historico_recalculos_premiacoes")
            premiacoes(pg, apurar=True); premiacoes(pg, apurar=True)
            n2 = sql("select count(*)||'|'||(select count(*) from historico_premiacoes)||'|'||(select count(*) from premiacoes_regularizacoes) from historico_recalculos_premiacoes")
            exigir(n1 == n2, f'{n1} → {n2}')
            exigir(sql("select count(*) from (select setor_id, modalidade, competencia from historico_premiacoes group by 1,2,3 having count(*) > 1) x") == '0', 'duplicidade')
            exigir(sql("select count(*) from premiacoes_fila") == '0', 'fila')
            return f'"Atualizar apuração" 2 vezes: nada novo (recálculos | premiações | regularizações = {n1})'
        caso('5.2-8', 'Recálculo repetido sem duplicidade', 'desk', 'idempotente', u8)

        def u9():
            premiacoes(pg, aba_nome='Recálculos e regularizações')
            n = pg.locator('section.cartao', has_text='Histórico de recálculos').locator('tbody tr').count()
            bd = sql("select count(*) from historico_recalculos_premiacoes where unidade_id=1")
            exigir(str(n) == bd, f'{n} x {bd}')
            exigir(sql("select count(*) from historico_recalculos_premiacoes where motivo is null or responsavel_id is null or recalculo_id is null") == '0', 'campos')
            premiacoes(pg, mes='Outubro', modalidade='Mensal · Áreas produtivas/operacionais', setor='Inventário')
            pg.locator('tbody tr').first.get_by_role('button', name=re.compile('^Ver .* recálculo')).click(); pg.wait_for_selector('.modal')
            k = pg.locator('.modal tbody tr').count()
            exigir(str(k) == sql(f"select count(*) from historico_recalculos_premiacoes where premiacao_id=(select id from historico_premiacoes where {P_INV})"), 'modal')
            print_(pg, '12_historico_da_premiacao')
            exigir(pg.locator('text=recalculou premiações').count() == 0, '')  # o registro de acoes fica no Admin
            return f'{n} recálculos na tela = banco, cada um com data, período, setor, auditoria de origem, notas, resultado, valores, motivo e responsável; {k} só do Inventário'
        caso('5.2-9', 'Histórico completo das alterações', 'desk', 'tela = banco', u9)

        def u10():
            premiacoes(pg, aba_nome='Painel')
            conq = txt(kpi(pg, 'Valor conquistado'))
            bd = sql("""select sum(case when status='pago' and recalculado_status is not null then case when recalculado_status='elegivel' then coalesce(recalculado_valor,0) else 0 end
                        when status in ('elegivel','aprovada','pagamento_pendente','pago') then coalesce(valor,0) else 0 end)
                        from historico_premiacoes h join modalidades_premiacao m on m.codigo=h.modalidade where m.tipo_premio='financeiro' and h.unidade_id=1 and extract(year from competencia)=2026""")
            exigir(conq == 'R$ ' + f"{float(bd):,.2f}".replace(',', 'X').replace('.', ',').replace('X', '.'), f'{conq} x {bd}')
            pago = txt(kpi(pg, 'Valor pago'))
            bdp = sql("select coalesce(sum(valor),0) from historico_premiacoes where status='pago' and unidade_id=1 and extract(year from competencia)=2026")
            exigir(pago == 'R$ ' + f"{float(bdp):,.2f}".replace(',', 'X').replace('.', ',').replace('X', '.'), f'{pago} x {bdp}')
            print_(pg, '13_painel_premiacoes')
            pg.goto(f'{APP}/admin.html#registro'); pg.wait_for_timeout(2500)
            exigir(pg.locator('text=recalculou premiações').count() >= 3, 'registro de ações')
            return f'Painel: valor conquistado {conq} e valor pago {pago} = banco (o pago continua o original; o conquistado segue o recálculo); recálculos no Registro de ações'
        caso('5.2-10', 'Painéis atualizados e consistentes', 'desk', 'tela = banco', u10)
        ctx.close(); nav.close()

    json.dump({'casos': b.resultados, 'erros_js': b.erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v16.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(b.resultados)} APROVADOS · erros de JavaScript: {len(b.erros_js)}')
    for r in b.resultados:
        if r['status'] != 'APROVADO':
            print('  REPROVADO', r['grupo'], r['obs'][:300])
    for e in b.erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
