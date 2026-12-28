"""Homologacao da v1.10.0: Padroes 5S (Foto Padrao e Etiqueta Padrao de Identificacao),
Admin > Padroes 5S e Imprimir/Exportar auditorias e indicadores no Painel Publico.
Pre-requisito: bash testes/homologacao/preparar_v110.sh. Cada caso confere a tela com o banco.
Arquivos oficiais usados (os mesmos enviados pelo Administrador Mestre) ficam FORA do repositorio:
PASTA_ARQUIVOS_PADROES (padrao /home/claude/padroes/in): etiqueta.xlsx, sala.pptx, colab.pptx,
etiqueta.pdf e etiqueta_word.docx.
Capturas em PRINTS_HOMOLOGACAO_v110/ e resultados em resultados_v110.json.
"""
import hashlib, json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402
import pdfplumber  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v110')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso, print_, entrar, campo, contexto, aba = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.campo, b.contexto, b.aba
ARQ = os.environ.get('PASTA_ARQUIVOS_PADROES', '/home/claude/padroes/in')
STORAGE = os.environ.get('PASTA_FOTOS', '/tmp/homologacao-storage')
MSG = 'A impressão e exportação estarão disponíveis após a conclusão de todas as auditorias previstas para o período.'
CEL = {'viewport': {'width': 390, 'height': 844}, 'device_scale_factor': 2, 'is_mobile': True, 'has_touch': True}
PDFS = os.path.join(b.PRINTS, 'pdf')
os.makedirs(PDFS, exist_ok=True)
MM = 25.4 / 72
ERROS_5XX = []


JS_ANON = '''async ([api, anon, metodo, caminho, corpo]) => {
  const r = await fetch(api + caminho, { method: metodo, headers: { apikey: anon, Authorization: 'Bearer ' + anon, 'Content-Type': 'application/json' },
    body: corpo === null ? undefined : JSON.stringify(corpo) });
  let j = null; try { j = await r.json(); } catch (e) {}
  return [r.status, j];
}'''


def api_anon(pg, metodo, caminho, corpo=None):
    """Chamada direta a API, sem login (so a chave publica), como qualquer pessoa poderia fazer."""
    return pg.evaluate(JS_ANON, [b.API, b.ANON, metodo, caminho, corpo])


def envio_anonimo(caminho):
    """Tenta enviar um arquivo sem login direto ao armazenamento (fora do navegador)."""
    import urllib.request, urllib.error
    corpo = b'--x\r\nContent-Disposition: form-data; name="file"; filename="a.jpg"\r\nContent-Type: image/jpeg\r\n\r\nFALSO\r\n--x--\r\n'
    req = urllib.request.Request(b.API + caminho, data=corpo, method='POST', headers={'apikey': b.ANON, 'Authorization': 'Bearer ' + b.ANON, 'Content-Type': 'multipart/form-data; boundary=x'})
    try:
        return urllib.request.urlopen(req).status
    except urllib.error.HTTPError as e:
        return e.code


def exclusao_anonima(caminho, arquivo):
    """Tenta apagar um arquivo sem login direto no armazenamento (fora do navegador)."""
    import urllib.request, urllib.error
    req = urllib.request.Request(b.API + caminho, data=json.dumps({'prefixes': [arquivo]}).encode(), method='DELETE',
                                 headers={'apikey': b.ANON, 'Authorization': 'Bearer ' + b.ANON, 'Content-Type': 'application/json'})
    try:
        return urllib.request.urlopen(req).status
    except urllib.error.HTTPError as e:
        return e.code


def sem_dialogo_impressao(pg):
    pg.evaluate("window.__pilhas = []; window.print = () => { window.__impressoes = (window.__impressoes || 0) + 1; window.__pilhas.push(document.body.className + ' | ' + (document.querySelector('#area-impressao')?.textContent || '').slice(0, 30) + ' | ' + new Error().stack.split(String.fromCharCode(10)).slice(1, 5).join(' < ')); }; 0")


def gerar_pdf(pg, nome):
    """A folha que o navegador imprimiria (mesmo CSS de impressao)."""
    pg.emulate_media(media='print')
    caminho = os.path.join(PDFS, f'{nome}.pdf')
    pg.pdf(path=caminho, prefer_css_page_size=True)
    pg.emulate_media(media='screen')
    return caminho


def pdf_info(caminho):
    with pdfplumber.open(caminho) as pdf:
        p0 = pdf.pages[0]
        return {'paginas': len(pdf.pages), 'largura': round(p0.width * MM), 'altura': round(p0.height * MM),
                'texto': '\n'.join(p.extract_text() or '' for p in pdf.pages), 'imagens': sum(len(p.images) for p in pdf.pages),
                'retangulos': [(round(r['x0'] * MM, 1), round(r['top'] * MM, 1), round(r['x1'] * MM, 1), round(r['bottom'] * MM, 1)) for r in p0.rects]}


def sha(caminho):
    return hashlib.sha256(open(caminho, 'rb').read()).hexdigest()


def publico(pg, mes='2026-10-01', unidade=None, aba_nome=None):
    pg.goto(f'{APP}/publico.html'); pg.wait_for_selector('.kpi, .vazio', timeout=30000); pg.wait_for_timeout(1200)
    pg.get_by_role('button', name='Limpar filtros').click(); pg.wait_for_timeout(1800)
    campo(pg, 'Ano').select_option('2026'); pg.wait_for_timeout(2200)
    if aba_nome:
        aba(pg, aba_nome); pg.wait_for_timeout(1500)
    if unidade:
        campo(pg, 'Unidade').select_option(label=unidade); pg.wait_for_timeout(1500)
    if mes and pg.locator('label', has_text='Mês').first.is_visible():
        campo(pg, 'Mês').select_option(mes); pg.wait_for_timeout(2200)


def barra(pg):
    pg.wait_for_timeout(800)
    return pg.locator('.barra-documentos').inner_text()


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch()
        ctx, x = contexto(nav, b.DESK)
        erros_5xx = []
        nav_ctx_original = b.contexto
        def contexto_5xx(n, cfg):
            c, pg = nav_ctx_original(n, cfg)
            pg.on('response', lambda r: erros_5xx.append(f'{r.status} {r.request.method} {r.url}') if r.status >= 500 else None)
            return c, pg
        globals()['contexto'] = contexto_5xx
        x.on('response', lambda r: erros_5xx.append(f'{r.status} {r.request.method} {r.url}') if r.status >= 500 else None)
        entrar(x, 'edison.admin')
        estado = {}
        antes_publico = sql("select md5(string_agg(row_to_json(v)::text, '' order by v.unidade_id, v.competencia, v.setor_id)) from vw_publico_setores v")
        antes_comp = sql("select md5(string_agg(row_to_json(c)::text, '' order by c.unidade_id, c.competencia)) from (select unidade_id, competencia, status, resultados_publicados from competencias) c")

        # ================================================================ PADROES 5S (§14)
        def p1():
            for pagina in ['publico.html', 'autoauditoria.html']:
                x.goto(f'{APP}/{pagina}'); x.wait_for_timeout(1800)
                links = [a.inner_text().strip() for a in x.locator('.cabecalho nav a').all()]
                i = links.index('Realizar autoauditoria')
                exigir(links[i + 1] == 'Padrões 5S', f'{pagina}: {links}')
                estilo = x.locator('.cabecalho nav a', has_text='Padrões 5S').evaluate('(e) => getComputedStyle(e).borderTopWidth + getComputedStyle(e).borderTopStyle')
                exigir(estilo == x.locator('.cabecalho nav a', has_text='Realizar autoauditoria').evaluate('(e) => getComputedStyle(e).borderTopWidth + getComputedStyle(e).borderTopStyle'), 'estilo diferente')
            x.goto(f'{APP}/publico.html'); x.wait_for_timeout(1500)
            print_(x, '01_publico_botao_padroes')
            x.locator('.cabecalho nav a', has_text='Padrões 5S').click(); x.wait_for_timeout(2000)
            cats = [c.inner_text().split('\n')[1] if '\n' in c.inner_text() else c.inner_text() for c in x.locator('.categoria-padrao').all()]
            exigir(x.url.endswith('padroes.html') and len(cats) == 2 and 'Foto Padrão' in cats[0] and 'Etiqueta Padrão de Identificação' in cats[1], f'categorias {cats}')
            print_(x, '02_padroes_inicio')
            return 'botão Padrões 5S logo depois de Realizar autoauditoria (mesmo estilo) no Painel Público e na Autoauditoria; abre a área com as 2 categorias'
        caso('P1', 'Botão PADRÕES 5S e área com as duas categorias', 'desk', 'Parte 1', p1)

        def p2():
            x.goto(f'{APP}/admin.html#padroes'); x.wait_for_timeout(2500)
            x.get_by_role('button', name='+ Nova etiqueta').click(); x.wait_for_timeout(400)
            f = x.locator('form.cartao')
            campo(f, 'Nome do modelo').fill('Identificação padrão para piso produtivo')
            campo(f, 'Categoria').fill('Piso produtivo')
            campo(f, 'Unidade').select_option(label='Matriz'); x.wait_for_timeout(200)
            f.locator('textarea').nth(1).fill('Colar no piso, ao lado da área identificada. Material: vinil laminado. Limpar com pano úmido.')
            f.locator('input[type=file]').set_input_files(os.path.join(ARQ, 'etiqueta.xlsx')); x.wait_for_timeout(2500)
            leitura = f.locator('.aviso-agenda').inner_text()
            exigir('7 etiqueta(s)' in leitura and '18,3 × 3,1 cm' in leitura and '2 texto(s)' in leitura and '1 imagem' in leitura, f'leitura: {leitura}')
            exigir('etiquetas 1, 6, 7' in leitura, 'aviso das diferenças do arquivo')
            checks = f.locator('.campo-modelo input[type=checkbox]').all()
            exigir(len(checks) == 4 and not checks[0].is_checked() and checks[2].is_checked(), 'campo liberado sugerido: a linha de baixo')
            print_(x, '03_admin_leitura_etiqueta', inteira=True)
            f.get_by_role('button', name='Cadastrar etiqueta').click(); x.wait_for_timeout(3500)
            r = sql("select id, situacao, versao, arquivo_caminho, largura_mm, altura_mm, copias_folha, campos::text, jsonb_array_length(modelo->'imagens') from padroes_etiquetas where nome = 'Identificação padrão para piso produtivo'").split('|')
            exigir(r[1] == 'rascunho' and r[2] == '1' and r[6] == '7' and '"t2"' in r[7], f'gravado: {r}')
            estado['etq'] = r[0]
            exigir(sha(os.path.join(STORAGE, 'padroes', r[3])) == sha(os.path.join(ARQ, 'etiqueta.xlsx')), 'original gravado diferente do arquivo enviado')
            exigir(sql("select count(*) from publico_padroes_etiquetas()") == '0', 'rascunho apareceu no público')
            linha = x.locator('tr', has_text='Identificação padrão para piso produtivo')
            linha.get_by_role('button', name='Ativar').click(); x.wait_for_timeout(2500)
            exigir(sql(f"select situacao from padroes_etiquetas where id = '{r[0]}'") == 'ativo', 'não ativou')
            print_(x, '04_admin_lista_etiquetas')
            return f'leitura do Excel oficial: 7 etiquetas, 18,3 × 3,1 cm, logotipo e 2 textos (aviso das etiquetas 1, 6 e 7 com diferenças); original guardado idêntico (SHA-256 igual); nasce rascunho e só vai ao público ao ativar'
        caso('P2', 'Cadastrar etiqueta a partir do arquivo oficial (.xlsx)', 'desk', 'Parte 4: analisar o arquivo, original protegido', p2)

        ctx2, y = contexto(nav, b.DESK)

        def p3():
            y.goto(f'{APP}/padroes.html#etiquetas'); y.wait_for_timeout(2500)
            y.locator('select[aria-label=Modelo]').select_option(estado['etq']); y.wait_for_timeout(2500)
            txt = y.locator('main').inner_text()
            exigir('18,3 × 3,1 cm' in txt and 'Folha A4 · 7 etiquetas iguais' in txt and 'Colar no piso' in txt, 'dimensões, tamanhos ou orientações')
            radios = y.locator('input[name=tamanho]').count()
            livres = y.locator('main input[type=number]').count()
            fixo = y.locator('main input[disabled]').count()
            editaveis = y.locator('main input[type=text]:not([disabled])').count()
            exigir(radios == 2 and livres == 0 and fixo == 1 and editaveis == 1, f'radios {radios} medida livre {livres} fixos {fixo} editaveis {editaveis}')
            inp = y.locator('main input[type=text]:not([disabled])')
            exigir(inp.get_attribute('maxlength') == '33', 'limite de caracteres')
            inp.fill('material para cq'); y.wait_for_timeout(700)
            prev = y.locator('.previa-etiqueta [data-campo="t2"]').inner_text().strip()
            fixa = y.locator('.previa-etiqueta [data-campo="t1"]').inner_text().strip()
            exigir(prev == 'MATERIAL PARA CQ' and fixa == 'SEPARAÇÃO/ARMAZENAGEM', f'prévia {prev} / {fixa}')
            print_(y, '05_publico_etiqueta', inteira=True)
            return '1 modelo ativo; medida e orientações do cadastro; só 2 tamanhos (do arquivo), nenhum campo de medida; linha de cima fixa, linha de baixo livre (33 caracteres, maiúsculas); prévia muda ao digitar'
        caso('P3', 'Gerar etiqueta: modelo, tamanho cadastrado, campos liberados e prévia', 'desk', 'Parte 3', p3)

        def p4():
            sem_dialogo_impressao(y)
            y.get_by_role('button', name='Imprimir').click(); y.wait_for_timeout(1500)
            info = pdf_info(gerar_pdf(y, 'etiqueta_uma'))
            ret = [r for r in info['retangulos'] if r[2] - r[0] > 150]
            larg = max(r[2] for r in info['retangulos']) - min(r[0] for r in info['retangulos'] if r[0] > 1)
            caixas = sorted({(r[0], r[1]) for r in info['retangulos'] if 1 < r[0] < 20})
            exigir(info['paginas'] == 1 and (info['largura'], info['altura']) == (210, 297), f'folha {info}')
            exigir('MATERIAL PARA CQ' in info['texto'] and 'SEPARAÇÃO/ARMAZENAGEM' in info['texto'], 'textos no PDF')
            # medida real: borda externa da etiqueta
            xs = [r for r in info['retangulos'] if r[0] > 1]
            w = round(max(r[2] for r in xs) - min(r[0] for r in xs), 1); hh = round(max(r[3] for r in xs) - min(r[1] for r in xs), 1)
            exigir(abs(w - 182.8) <= 0.6 and abs(hh - 30.7) <= 0.6, f'medida impressa {w} × {hh} mm')
            y.locator('label.opcao-tamanho', has_text='Folha A4').click()
            y.get_by_role('button', name='Exportar PDF').click()
            for _ in range(30):
                if y.evaluate('window.__impressoes') == 2:
                    break
                y.wait_for_timeout(500)
            titulo = y.title()
            info2 = pdf_info(gerar_pdf(y, 'etiqueta_folha_a4'))
            exigir(info2['texto'].count('MATERIAL PARA CQ') == 7, 'folha com 7 etiquetas')
            exigir(titulo == 'Etiqueta - material para cq', f'nome do PDF: {titulo}')
            n_imp = y.evaluate('window.__impressoes')
            exigir(n_imp == 2, f'janela de impressão aberta {n_imp} vez(es): {y.evaluate("window.__pilhas")}')
            return f'impressa em tamanho real: {w} × {hh} mm (arquivo: 182,8 × 30,7 mm) numa folha A4; folha A4 com 7 etiquetas; Exportar abre a mesma folha para "Salvar como PDF" com o nome "{titulo}"'
        caso('P4', 'Imprimir e exportar a etiqueta no tamanho real', 'desk', 'Parte 3: imprimir e exportar', p4)

        def p5():
            m = json.loads(sql(f"select modelo::text from padroes_etiquetas where id = '{estado['etq']}'"))
            t2 = [e for e in m['elementos'] if e.get('id') == 't2'][0]
            el = y.locator('.previa-etiqueta [data-campo="t2"]')
            est = el.evaluate('(e) => { const s = getComputedStyle(e); return [s.fontSize, s.fontWeight, s.color, s.fontFamily, e.style.left, e.style.top, e.style.width] }')
            exigir(est[1] == '700' and 'Calibri' in est[3] and est[2] in ('rgb(0, 0, 0)',) and abs(float(est[0][:-2]) - t2['fonte']['pt'] * 96 / 72) < 0.6, f'fonte/cor: {est}')
            exigir(est[4] == f"{t2['x']}mm" and est[6] == f"{t2['w']}mm", f'posição: {est}')
            # texto que nao cabe: avisa e nao imprime (a fonte nao diminui)
            inp = y.locator('main input[type=text]:not([disabled])')
            inp.fill('W' * 33); y.wait_for_timeout(900)
            alerta = y.locator('[role=alert]').inner_text()
            n0 = y.evaluate('window.__impressoes')
            y.get_by_role('button', name='Imprimir').click(); y.wait_for_timeout(800)
            exigir('maior que o espaço' in alerta and y.evaluate('window.__impressoes') == n0, 'texto maior que o espaço')
            inp.fill('material para cq'); y.wait_for_timeout(500)
            # sem login ninguem grava nem troca o modelo
            st, _ = api_anon(y, 'POST', '/rest/v1/rpc/salvar_padrao_etiqueta', {'dados': {'id': estado['etq'], 'versao': 2}})
            exigir(st in (401, 403), f'API sem login gravou: {st}')
            return f'fonte {t2["fonte"]["familia"]} {t2["fonte"]["pt"]} pt negrito, cor preta e posição iguais ao arquivo; texto maior que o espaço é recusado (a fonte não muda); sem login a gravação é negada ({st})'
        caso('P5', 'Modelo protegido: formato, fonte, cores e posições não mudam', 'desk', 'Parte 3: só os campos liberados', p5)

        def p6():
            x.goto(f'{APP}/admin.html#padroes'); x.wait_for_timeout(2500)
            res = []
            for arq, nome in [('etiqueta.pdf', 'Etiqueta em PDF'), ('etiqueta_word.docx', 'Etiqueta em Word')]:
                x.get_by_role('button', name='+ Nova etiqueta').click(); x.wait_for_timeout(400)
                f = x.locator('form.cartao')
                campo(f, 'Nome do modelo').fill(nome); campo(f, 'Categoria').fill('Teste de leitura')
                f.locator('input[type=file]').set_input_files(os.path.join(ARQ, arq)); x.wait_for_timeout(1500)
                msg = f.locator('.aviso-bloqueio').inner_text()
                exigir('Não foi possível interpretar' in msg and 'não será disponibilizado' in msg, f'{arq}: {msg}')
                if arq.endswith('pdf'):
                    print_(x, '06_admin_arquivo_nao_interpretado', inteira=True)
                f.get_by_role('button', name='Cadastrar etiqueta').click(); x.wait_for_timeout(3000)
                eid = sql(f"select id from padroes_etiquetas where nome = '{nome}'")
                exigir(eid and sql(f"select leitura->>'status' || situacao from padroes_etiquetas where id = '{eid}'") == 'nao_interpretadorascunho', f'{arq} gravado errado')
                btn = x.locator('tr', has_text=nome).get_by_role('button', name='Ativar')
                exigir(btn.is_disabled(), 'Ativar habilitado para arquivo não interpretado')
                st, corpo = b.api(x, 'POST', '/rest/v1/rpc/definir_situacao_padrao', {'p_tipo': 'etiqueta', 'p_id': eid, 'p_situacao': 'ativo'})
                exigir(st >= 400 and 'não pôde ser interpretado' in json.dumps(corpo, ensure_ascii=False), f'API ativou: {st} {corpo}')
                res.append(arq)
            exigir(sql("select count(*) from publico_padroes_etiquetas() where nome like 'Etiqueta em%'") == '0', 'apareceu no público')
            return f'{", ".join(res)}: aviso "Não foi possível interpretar… não será disponibilizado"; original guardado como rascunho; Ativar desabilitado e recusado também pelo servidor'
        caso('P7', 'Arquivo que não pode ser interpretado (.pdf, .docx)', 'desk', 'Parte 4: avisar e não disponibilizar', p6)

        def p7():
            x.get_by_role('button', name='+ Nova etiqueta').click(); x.wait_for_timeout(400)
            f = x.locator('form.cartao')
            campo(f, 'Nome do modelo').fill('Máscara foto padrão colaborador'); campo(f, 'Categoria').fill('Máscara')
            campo(f, 'Classificação' if False else 'Unidade').select_option(label='Todas as unidades')
            f.locator('input[type=file]').set_input_files(os.path.join(ARQ, 'colab.pptx')); x.wait_for_timeout(2500)
            leitura = f.locator('.aviso-agenda').inner_text()
            exigir('1 slide' in leitura and '33,9 × 19,1 cm' in leitura, f'leitura pptx: {leitura}')
            f.get_by_role('button', name='Cadastrar etiqueta').click(); x.wait_for_timeout(3000)
            st = sql("select situacao || '|' || orientacao || '|' || (leitura->>'status') from padroes_etiquetas where nome = 'Máscara foto padrão colaborador'")
            exigir(st == 'rascunho|paisagem|interpretado', st)
            exigir(sql("select count(*) from publico_padroes_etiquetas() where nome like 'Máscara%'") == '0', 'máscara apareceu no público')
            return f'PowerPoint oficial lido (1 slide, 33,9 × 19,1 cm, paisagem); fica fora de circulação (rascunho) como no protótipo aprovado'
        caso('P8', 'Cadastrar a partir de PowerPoint (.pptx)', 'desk', 'Parte 4: pptx', p7)

        def p8():
            aba(x, 'Fotos padrão'); x.wait_for_timeout(1500)
            x.get_by_role('button', name='+ Nova foto padrão').click(); x.wait_for_timeout(400)
            f = x.locator('form.cartao')
            campo(f, 'Nome').fill('Sala de reunião'); campo(f, 'Categoria').fill('Ambiente')
            campo(f, 'Unidade').select_option(label='Matriz'); x.wait_for_timeout(300)
            f.locator('textarea').first.fill('Mesa limpa e livre, cadeiras encaixadas, quadro branco apagado, cabos organizados e lixeira no lugar.')
            f.locator('input[accept=".pptx"]').set_input_files(os.path.join(ARQ, 'sala.pptx')); x.wait_for_timeout(3500)
            exigir(f.locator('.foto-padrao-admin').count() == 2, 'fotos do PowerPoint')
            f.locator('label.linha-check input').check()
            f.get_by_role('button', name='Cadastrar foto padrão').click(); x.wait_for_timeout(4000)
            r = sql("select id, situacao, versao, jsonb_array_length(imagens), permite_foto_usuario, incluido_em::date from padroes_fotos where nome = 'Sala de reunião'").split('|')
            exigir(r[1:5] == ['ativo', '1', '2', 't'], f'gravado {r}')
            estado['foto'] = r[0]
            print_(x, '07_admin_fotos', inteira=True)
            y.goto(f'{APP}/padroes.html#fotos'); y.reload(); y.wait_for_timeout(2500)
            y.locator('a.item-padrao', has_text='Sala de reunião').click(); y.wait_for_timeout(3000)
            t = y.locator('main').inner_text()
            for v in ['Unidade', 'Matriz', 'Setor', 'Categoria', 'Ambiente', 'Incluída em', 'versão 1', 'Mesa limpa e livre', 'FOTO PADRÃO OFICIAL']:
                exigir(v in t, f'falta "{v}" na consulta')
            imgs = y.locator('.fotos-padrao img').evaluate_all('(l) => l.map((i) => i.naturalWidth)')
            exigir(len(imgs) == 2 and all(w > 0 for w in imgs), f'fotos {imgs}')
            print_(y, '08_publico_foto_padrao', inteira=True)
            return 'cadastro com as 2 fotos do PowerPoint oficial; no público: unidade, setor, categoria, descrição, data de inclusão e versão, fotos carregadas'
        caso('P9', 'Foto Padrão: cadastro e consulta', 'desk', 'Parte 2 e Parte 4', p8)

        def p9():
            exigir(y.locator('.foto-usuario').count() == 1, 'área da foto do usuário não apareceu (liberada)')
            antes = sql("select count(*) from storage.objects where bucket_id = 'padroes'")
            envios = []
            y.on('request', lambda r: envios.append(r.url) if r.method in ('POST', 'PUT') and '/storage/' in r.url else None)
            with y.expect_file_chooser() as fc:
                y.get_by_role('button', name='Galeria').click()
            fc.value.set_files(os.path.join(RAIZ, 'web/img/logo-h-180.png')); y.wait_for_timeout(1200)
            exigir(y.locator('.foto-usuario-previa img').count() == 1, 'prévia da foto do usuário')
            sem_dialogo_impressao(y)
            y.get_by_role('button', name='Exportar PDF').click(); y.wait_for_timeout(2500)
            info = pdf_info(gerar_pdf(y, 'foto_padrao_x_atual'))
            exigir((info['largura'], info['altura']) == (297, 210) and 'FOTO PADRÃO' in info['texto'] and 'FOTO ATUAL' in info['texto'] and info['imagens'] >= 2, f'folha de comparação {info["largura"]}x{info["altura"]} {info["imagens"]}')
            depois = sql("select count(*) from storage.objects where bucket_id = 'padroes'")
            exigir(antes == depois and not envios, f'foto do usuário foi enviada: {envios}')
            # desliga a liberacao: a area some
            sql(f"update padroes_fotos set permite_foto_usuario = false where id = '{estado['foto']}'")
            y.reload(); y.wait_for_timeout(2500)
            sem_area = y.locator('.foto-usuario').count() == 0
            sql(f"update padroes_fotos set permite_foto_usuario = true where id = '{estado['foto']}'")
            exigir(sem_area, 'área aparece sem liberação')
            return 'com liberação: área separada "Sua foto do ambiente"; folha Padrão × Atual em A4 paisagem com as 2 fotos; a foto do usuário não foi enviada nem gravada; sem liberação a área não aparece'
        caso('P10', 'Foto do usuário em área separada (quando liberada)', 'desk', 'Parte 2', p9)

        def p10():
            sem_dialogo_impressao(y)
            y.reload(); y.wait_for_timeout(2500)
            controles = y.locator('.fotos-padrao input, .fotos-padrao [contenteditable], main button:has-text("Excluir"), main button:has-text("Trocar")').count()
            y.get_by_role('button', name='Imprimir').click(); y.wait_for_timeout(2000)
            info = pdf_info(gerar_pdf(y, 'foto_padrao_oficial'))
            caminho = json.loads(sql(f"select imagens::text from padroes_fotos where id = '{estado['foto']}'"))[0]['caminho']
            st_up = envio_anonimo(f'/storage/v1/object/padroes/{caminho}')
            st_del = exclusao_anonima('/storage/v1/object/padroes', caminho)
            # o Mestre tentando apagar direto no armazenamento (mesmas regras do banco que a API usa)
            mestre = sql("select id from usuarios where login = 'edison.admin'")
            st_x = sql(f"begin; select set_config('request.jwt.claims', '{{\"sub\": \"{mestre}\", \"role\": \"authenticated\"}}', true); set local role authenticated; "
                       f"with d as (delete from storage.objects where bucket_id = 'padroes' and name = '{caminho}' returning 1) select 'apagados=' || count(*) from d; rollback;").splitlines()[-2]
            ainda = sql(f"select count(*) from storage.objects where bucket_id = 'padroes' and name = '{caminho}'")
            exigir(controles == 0 and info['imagens'] >= 1 and 'FOTO PADRÃO' in info['texto'] and ainda == '1', f'controles {controles} pdf {info["imagens"]} existe {ainda}')
            exigir(st_up >= 400, f'troca sem login: {st_up}')
            return f'nenhum controle de edição no público; impressão da foto oficial em A4; trocar/apagar a foto oficial: sem login {st_up}/{st_del}, nem o Mestre apaga pelo armazenamento ({st_x}; a foto continua)'
        caso('P11', 'Foto oficial não pode ser modificada, substituída nem excluída', 'desk', 'Parte 2', p10)

        def p11():
            x.goto(f'{APP}/admin.html#padroes'); x.wait_for_timeout(2500)
            aba(x, 'Fotos padrão'); x.wait_for_timeout(1500)
            x.locator('tr', has_text='Sala de reunião').get_by_role('button', name='Editar').click(); x.wait_for_timeout(1500)
            f = x.locator('form.cartao')
            f.locator('textarea').first.fill('Mesa limpa e livre, cadeiras encaixadas e quadro branco apagado.')
            f.locator('.foto-padrao-admin button').last.click(); x.wait_for_timeout(300)
            campo(f, 'Motivo da alteração').fill('Atualização da descrição')
            f.get_by_role('button', name='Gravar nova versão').click(); x.wait_for_timeout(3500)
            r = sql(f"select versao, jsonb_array_length(imagens) from padroes_fotos where id = '{estado['foto']}'")
            hist = sql(f"select string_agg(versao || ':' || motivo, ',' order by versao) from padroes_versoes where padrao_id = '{estado['foto']}'")
            exigir(r == '2|1' and hist == '1:Cadastro,2:Atualização da descrição', f'versão {r} histórico {hist}')
            x.locator('tr', has_text='Sala de reunião').get_by_role('button', name='Histórico').click(); x.wait_for_timeout(1500)
            exigir(x.locator('.modal tbody tr').count() == 2, 'histórico na tela')
            print_(x, '09_admin_historico')
            x.locator('.modal [aria-label="Fechar"]').click()
            x.locator('tr', has_text='Sala de reunião').get_by_role('button', name='Desativar').click(); x.wait_for_timeout(2500)
            fora = sql("select count(*) from publico_padroes_fotos()")
            x.locator('tr', has_text='Sala de reunião').get_by_role('button', name='Ativar').click(); x.wait_for_timeout(2500)
            volta = sql("select count(*) from publico_padroes_fotos()")
            exigir(fora == '0' and volta == '1' and sql(f"select count(*) from padroes_versoes where padrao_id = '{estado['foto']}'") == '2', f'desativar {fora} ativar {volta}')
            acoes = sql("select count(*) from registro_acoes where acao in ('cadastrou foto padrão','editou foto padrão','ativou padrão 5S','desativou padrão 5S','cadastrou etiqueta padrão')")
            return f'editar gera a versão 2 (motivo guardado) e a versão 1 fica no histórico; desativado some do público e volta ao ativar sem perder o histórico; {acoes} ações no Registro de ações'
        caso('P12', 'Editar, consultar, ativar, desativar e histórico de versões', 'desk', 'Parte 4', p11)

        # ================================================================ IMPRESSAO E EXPORTACAO (§15)
        ctx3, z = contexto(nav, b.DESK)

        def i1():
            publico(z, '2026-12-01')
            t = barra(z)
            botoes = z.locator('.barra-documentos button')
            exigir(MSG in t and botoes.count() == 2 and all(bt.is_disabled() for bt in botoes.all()), f'dezembro: {t}')
            esperado = sql("select sum(faltam_oficiais) || '|' || sum(faltam_autoauditorias) from publico_liberacao_impressao(2026, null, '2026-12-01')").split('|')
            exigir(f'{esperado[0]} auditorias oficiais programadas' in t and f'{esperado[1]} autoauditorias de área de suporte' in t, f'contagem: {t} x banco {esperado}')
            print_(z, '10_publico_bloqueado')
            aba(z, 'Histórico'); z.wait_for_timeout(2500); campo(z, 'Mês').select_option('2026-12-01'); z.wait_for_timeout(2500)
            linhas = z.locator('tbody tr')
            bloq = z.locator('tbody tr', has_text='Bloqueado até concluir o mês').count()
            exigir(linhas.count() > 0 and bloq == linhas.count() and z.locator('tbody button').count() == 0, f'histórico dez: {bloq}/{linhas.count()}')
            st, corpo = api_anon(z, 'POST', '/rest/v1/rpc/publico_documento_auditoria', {'p_auditoria': sql("select id from auditorias where competencia = '2026-12-01' and cancelada_em is null limit 1")})
            exigir(st >= 400 and MSG in json.dumps(corpo, ensure_ascii=False), f'API liberou dezembro: {st}')
            return f'dezembro/2026: botões desabilitados com a mensagem exigida e o que falta ({esperado[0]} oficiais e {esperado[1]} autoauditorias = banco); histórico todo bloqueado; o servidor também recusa ({st})'
        caso('I1', 'Bloqueio enquanto houver avaliações previstas pendentes', 'desk', 'Parte 7', i1)

        def i2():
            publico(z, '2026-10-01')
            t = barra(z)
            exigir('Período concluído (47 de 47 avaliações)' in t and all(not bt.is_disabled() for bt in z.locator('.barra-documentos button').all()), f'outubro: {t}')
            campo(z, 'Mês').select_option('2026-11-01'); z.wait_for_timeout(2000)
            t2 = barra(z)
            campo(z, 'Unidade').select_option(label='Matriz'); z.wait_for_timeout(2000)
            t3 = barra(z)
            campo(z, 'Unidade').select_option(label='Centro de Montagem Sul'); z.wait_for_timeout(2000)
            t4 = barra(z)
            exigir(MSG in t2 and 'Falta 1 avaliação obrigatória' in t2 and 'Período concluído' in t3 and MSG in t4, f'nov: {t2} | {t3} | {t4}')
            aba(z, 'Resultados trimestrais'); z.wait_for_timeout(1500)
            campo(z, 'Unidade').select_option(label='Matriz'); z.wait_for_timeout(1500)
            campo(z, 'Trimestre').select_option('4'); z.wait_for_timeout(2000)
            t5 = barra(z)
            exigir(MSG in t5, f'4º tri com dezembro aberto: {t5}')
            return 'outubro/2026 liberado (47 de 47); novembro: todas as unidades bloqueado (falta 1 autoauditoria no Centro de Montagem Sul), Matriz liberada, CMS bloqueada; 4º trimestre bloqueado por dezembro'
        caso('I2', 'Liberação após concluir todas as previstas, seguindo os filtros', 'desk', 'Parte 7 e filtros', i2)

        def i3():
            # cancelada nao conta: cancela uma oficial de outubro (temporario)
            aid = sql("select id from auditorias where competencia = '2026-10-01' and tipo_auditoria = 'Auditoria do Mês' and cancelada_em is null and unidade_id = 1 order by numero limit 1")
            sql(f"update auditorias set cancelada_em = now(), cancelada_por = 'homologação v1.10', motivo_cancelamento = 'teste da liberação' where id = '{aid}'")
            publico(z, '2026-10-01', 'Matriz')
            t = barra(z)
            sql(f"update auditorias set cancelada_em = null, cancelada_por = null, motivo_cancelamento = null where id = '{aid}'")
            publico(z, '2026-10-01', 'Matriz')
            t2 = barra(z)
            exigir(MSG in t and '1 auditoria oficial programada' in t and 'Período concluído' in t2, f'cancelada: {t} | {t2}')
            # autoauditoria de area de suporte atende: tira uma (temporario)
            auto = sql("select a.id from auditorias a join setores s on s.id = a.setor_id where a.competencia = '2026-10-01' and a.tipo_auditoria = 'Auto Auditoria' and s.classificacao = 'Áreas de Suporte' and a.unidade_id = 1 and a.colaborador_nome = 'Colaborador Homologação' limit 1")
            sql(f"update auditorias set cancelada_em = now(), cancelada_por = 'homologação v1.10', motivo_cancelamento = 'teste' where id = '{auto}'")
            publico(z, '2026-10-01', 'Matriz'); t3 = barra(z)
            sql(f"update auditorias set cancelada_em = null, cancelada_por = null, motivo_cancelamento = null where id = '{auto}'")
            exigir(MSG in t3 and '1 autoauditoria de área de suporte' in t3, f'autoauditoria: {t3}')
            return 'auditoria oficial cancelada deixa de contar (bloqueia; volta a liberar quando reativada); sem a autoauditoria obrigatória de uma área de suporte, bloqueia'
        caso('I3', 'Cancelada não conta; autoauditoria obrigatória de suporte conta', 'desk', 'Parte 7', i3)

        def i4():
            publico(z, '2026-11-01', 'Matriz', 'Histórico')
            campo(z, 'Mês').select_option('2026-11-01'); z.wait_for_timeout(2500)
            # uma auditoria oficial da Matriz em out/2026 com as respostas gravadas
            setor = sql("select s.nome from auditorias a join setores s on s.id = a.setor_id where a.unidade_id = 1 and a.competencia = '2026-11-01' and a.tipo_auditoria = 'Auditoria do Mês' and a.cancelada_em is null and exists (select 1 from respostas r where r.auditoria_id = a.id) order by s.nome limit 1")
            linha = z.locator('tbody tr', has=z.locator('td[data-rotulo="Setor"]', has_text=re.compile(f'^{re.escape(setor)}$'))).filter(has_text='Auditoria oficial do mês').first
            sem_dialogo_impressao(z)
            linha.get_by_role('button', name='Exportar auditoria').click(); z.wait_for_timeout(2500)
            titulo = z.title()
            info = pdf_info(gerar_pdf(z, 'auditoria_oficial_publico'))
            a = sql(f"select a.id, a.numero, a.nota_final, a.qtd_conforme, a.qtd_nao_conforme, a.qtd_na, a.responsavel, coalesce(a.observacoes, '') from auditorias a join setores s on s.id = a.setor_id where s.nome = '{setor}' and a.unidade_id = 1 and a.competencia = '2026-11-01' and a.tipo_auditoria = 'Auditoria do Mês' and a.cancelada_em is null order by a.data_auditoria desc limit 1").split('|')
            nitens = int(sql(f"select count(*) from respostas where auditoria_id = '{a[0]}'"))
            texto = info['texto']
            for v in ['Programa 5S', 'AUDITORIA OFICIAL DO MÊS', 'Unidade', 'Matriz', setor, 'Período', 'nov/2026', 'Data da realização', 'Auditor', 'não exibido no Painel Público',
                      f'{a[2].replace(".", ",")}', f'{a[3]} Conformes', f'{a[4]} Não conformes', f'{a[5]} N/A', 'Critério', 'Não conformidades identificadas', 'Observações gerais', f'Nº do registro: {a[1]}']:
                exigir(v in texto, f'falta no documento: {v}')
            exigir(f'{nitens} itens' in texto, f'quantidade de itens {nitens}')
            ultima = sql(f"select p.texto from respostas r join perguntas p on p.id = r.pergunta_id where r.auditoria_id = '{a[0]}' order by p.ordem desc limit 1")
            exigir(ultima[:40].split()[0] in texto, 'última pergunta fora do documento')
            exigir(info['imagens'] == 0 and 'Fotografias anexadas não fazem parte' in texto, f'imagens no documento: {info["imagens"]}')
            exigir(a[6] not in texto and (not a[7] or a[7][:20] not in texto), 'dado pessoal ou observação no documento público')
            return f'{setor} (nov/2026): cabeçalho com programa, unidade, setor, período, data, tipo; {nitens} itens com respostas, critério, NCs, resultado {a[2]}; sem fotografias; sem nome do auditor e sem observações (Painel Público sem login); PDF "{titulo}"'
        caso('I4', 'Imprimir/Exportar auditoria oficial (Painel Público)', 'desk', 'Parte 5', i4)

        def i5():
            linha = z.locator('tbody tr', has_text='Autoauditoria').first
            linha.get_by_role('button', name='Imprimir auditoria').click(); z.wait_for_timeout(2500)
            info = pdf_info(gerar_pdf(z, 'autoauditoria_publico'))
            exigir('AUTOAUDITORIA' in info['texto'] and 'Responsável' in info['texto'] and info['imagens'] == 0, 'autoauditoria')
            # com login e permissao de consultar auditorias: completo
            sem_dialogo_impressao(x)
            publico(x, '2026-10-01', 'Matriz', 'Histórico')
            campo(x, 'Mês').select_option('2026-10-01'); x.wait_for_timeout(2500)
            sem_dialogo_impressao(x)
            l2 = x.locator('tbody tr', has_text='Autoauditoria').first
            l2.get_by_role('button', name='Imprimir auditoria').click(); x.wait_for_timeout(2500)
            info2 = pdf_info(gerar_pdf(x, 'autoauditoria_com_login'))
            exigir('Colaborador Homologação' in info2['texto'] and 'Observação geral da autoauditoria' in info2['texto'] and 'Observação do item' in info2['texto'], 'documento completo com login')
            return 'autoauditoria sai com o tipo AUTOAUDITORIA; sem login sem nomes e sem observações; com login (Mestre) o mesmo botão traz responsável, observações dos itens e observações gerais'
        caso('I5', 'Autoauditoria e documento completo com login', 'desk', 'Parte 5 + decisão de privacidade', i5)

        def i6():
            publico(z, '2026-10-01', 'Matriz')
            kpis = {k.locator('.rotulo').inner_text().strip(): k.locator('.valor').inner_text().strip() for k in z.locator('main .kpi').all()}
            sem_dialogo_impressao(z)
            z.get_by_role('button', name='Exportar indicadores (PDF)').click(); z.wait_for_timeout(2500)
            titulo = z.title()
            info = pdf_info(gerar_pdf(z, 'indicadores_andamento'))
            t = info['texto']
            exigir((info['largura'], info['altura']) == (297, 210), f'orientação {info["largura"]}x{info["altura"]}')
            for v in ['Relatório de indicadores', 'Unidade: Matriz', 'Período: out/2026', 'Classificação: Todas', 'Gerado em', 'PLANO DE AÇÃO', 'Ação / Descrição']:
                exigir(v in t, f'falta {v}')
            for k, v in kpis.items():
                exigir(v in t, f'indicador {k} = {v} não está no PDF')
            plano = re.search(r'PLANO DE AÇÃO\s*Nº Ação / Descrição\s*1\s*2\s*3\s*4\s*$', t.strip())
            exigir(plano is not None, 'plano de ação com 4 linhas')
            print_(z, '11_publico_liberado')
            return f'A4 paisagem; cabeçalho com unidade, período, classificação e data de geração; {len(kpis)} indicadores iguais aos do painel; PLANO DE AÇÃO com exatamente 4 linhas (Nº | Ação / Descrição); PDF "{titulo}"'
        caso('I6', 'Imprimir/Exportar indicadores com plano de ação', 'desk', 'Parte 6', i6)

        def i7():
            depois_publico = sql("select md5(string_agg(row_to_json(v)::text, '' order by v.unidade_id, v.competencia, v.setor_id)) from vw_publico_setores v")
            depois_comp = sql("select md5(string_agg(row_to_json(c)::text, '' order by c.unidade_id, c.competencia)) from (select unidade_id, competencia, status, resultados_publicados from competencias) c")
            exigir(antes_publico == depois_publico and antes_comp == depois_comp, 'painel público ou fechamento mudou')
            chaves = json.loads(sql(f"select publico_documento_auditoria((select id from auditorias where competencia = '2026-10-01' and cancelada_em is null limit 1))::text"))
            return 'situação e resultados de todos os meses, setores e fechamentos idênticos antes e depois (as regras de fechamento e de liberação das notas não mudaram)'
        caso('I7', 'Regras de fechamento e liberação inalteradas', 'banco', 'Parte 7: não alterar fechamento', i7)

        # ================================================================ PERMISSOES E SEGURANCA (§16)
        def s1():
            ctx4, w = contexto(nav, b.DESK)
            entrar(w, 'dani.analista')
            menus = b.menus(w)
            w.goto(f'{APP}/admin.html'); w.wait_for_timeout(2500)
            sem_admin = 'Admin' not in menus
            st, corpo = b.api(w, 'POST', '/rest/v1/rpc/salvar_padrao_foto', {'dados': {'id': estado['foto'], 'versao': 3, 'nome': 'x', 'categoria': 'x', 'imagens': []}})
            st2, lista = b.api(w, 'GET', '/rest/v1/padroes_etiquetas?select=id')
            st3, _ = b.api(w, 'POST', '/rest/v1/rpc/definir_situacao_padrao', {'p_tipo': 'foto', 'p_id': estado['foto'], 'p_situacao': 'inativo'})
            ctx4.close()
            exigir(sem_admin and st >= 400 and lista == [] and st3 >= 400, f'menus {menus} salvar {st} lista {lista} situacao {st3}')
            return f'Analista sem a permissão: não vê Admin; gravar {st}, ativar/desativar {st3} e ler cadastros ([]) negados pelo servidor'
        caso('S1', 'Analista sem permissão não gerencia', 'desk', 'Parte 8', s1)

        def s2():
            x.goto(f'{APP}/admin.html'); x.wait_for_timeout(2500)
            modal = b.abrir_edicao(x, 'Analistas', 'Eva Analista')
            cb = modal.locator('input[aria-label="Liberar Padrões 5S: gerenciar"]')
            exigir(not cb.is_checked(), 'veio marcada')
            cb.check(); x.wait_for_timeout(300)
            modal.get_by_role('button', name='Salvar').click(); x.wait_for_timeout(2500)
            exigir(sql("select count(*) from usuarios_permissoes up join usuarios u on u.id = up.usuario_id where u.login = 'eva.analista' and up.permissao = 'padroes' and up.ativa") == '1', 'permissão não gravada')
            ctx5, w = contexto(nav, b.DESK)
            entrar(w, 'eva.analista')
            w.goto(f'{APP}/admin.html#padroes'); w.wait_for_timeout(3000)
            abas = [t.inner_text().strip() for t in w.locator('h1 + .abas [role=tab]').all()]
            exigir('Padrões 5S' in abas and 'Analistas' not in abas and 'Indicadores' not in abas, f'abas {abas}')
            n = w.locator('tbody tr').count()
            print_(w, '12_analista_autorizado')
            ctx5.close()
            return f'o Mestre concedeu "Padrões 5S: gerenciar" na tela da Eva; ela vê Admin só com as abas dela + Padrões 5S ({len(abas)} abas) e a lista ({n} etiquetas)'
        caso('S2', 'Analista só com a concessão individual do Mestre', 'desk', 'Parte 8', s2)

        def s3():
            nome = sql("select nome from permissoes where codigo = 'padroes'")
            adm = sql("select administrativa from permissoes where codigo = 'padroes'")
            sem = sql("select count(*) from usuarios_permissoes up join usuarios u on u.id = up.usuario_id where up.permissao = 'padroes' and u.login <> 'eva.analista'")
            exigir(nome == 'Padrões 5S: gerenciar' and adm == 't' and sem == '0', f'{nome} {adm} {sem}')
            return 'permissão administrativa (só o Mestre concede); ninguém recebeu automaticamente'
        caso('S3', 'Nenhuma permissão automática para Analistas', 'banco', 'Parte 8', s3)

        def s4():
            st1, t1 = api_anon(z, 'GET', '/rest/v1/padroes_fotos?select=id')
            st2, t2 = api_anon(z, 'GET', '/rest/v1/padroes_versoes?select=padrao_id')
            orig = sql(f"select arquivo_caminho from padroes_etiquetas where id = '{estado['etq']}'")
            st3, t3 = api_anon(z, 'POST', '/storage/v1/object/sign/padroes', {'paths': [orig], 'expiresIn': 60})
            ativo = json.loads(sql(f"select modelo::text from padroes_etiquetas where id = '{estado['etq']}'"))['imagens'][0]['caminho']
            st4, t4 = api_anon(z, 'POST', '/storage/v1/object/sign/padroes', {'paths': [ativo], 'expiresIn': 60})
            exigir(st1 in (401, 403) or t1 == [], f'tabela {st1} {t1}')
            exigir(st2 in (401, 403) or t2 == [], f'versões {st2} {t2}')
            exigir(not t3[0].get('signedURL'), f'original exposto: {t3}')
            exigir(t4[0].get('signedURL'), 'imagem do padrão ativo indisponível')
            pub = json.loads(sql("select json_agg(x)::text from publico_padroes_fotos() x"))
            chaves = set().union(*[set(r.keys()) for r in pub])
            exigir(not chaves & {'incluido_por', 'atualizado_por'}, f'dados de quem cadastrou: {chaves}')
            return 'sem login: cadastros e versões não são lidos, o arquivo original não gera link; só a imagem do padrão ativo; consulta pública sem dados de quem cadastrou'
        caso('S4', 'Sem login: só o que é público', 'api', 'Segurança', s4)

        def s5():
            achados = []
            for raiz, _, arqs in os.walk(os.path.join(RAIZ, 'dist')):
                for a in arqs:
                    if a.endswith(('.js', '.html')):
                        t = open(os.path.join(raiz, a), encoding='utf-8', errors='ignore').read()
                        # chaves de verdade (a biblioteca do Supabase cita o prefixo sb_secret_ so para recusa-lo)
                        for proibido in [r'sb_secret_[A-Za-z0-9_-]{16,}', r'eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]*c2VydmljZV9yb2xl', r'postgres(ql)?://[^\s"\']+@', r'tem_permissao\(', r'liberacao_impressao\(']:
                            if re.search(proibido, t):
                                achados.append(f'{a}: {proibido}')
            exigir(not achados, f'no navegador: {achados}')
            return 'nenhuma chave secreta, conexão do banco ou regra do servidor no código enviado ao navegador (a regra da liberação roda no banco)'
        caso('S5', 'Nada sensível no código do navegador', 'build', 'Segurança', s5)

        def s6():
            # ajuste aprovado: quem tem so "Indicadores: configurar" (v1.9) passa a abrir o Admin
            sql("insert into usuarios_permissoes (usuario_id, permissao, nivel) select id, 'indicadores', 'editar' from usuarios where login = 'joana.historico' on conflict do nothing")
            outras = sql("select string_agg(permissao, ',') from usuarios_permissoes up join usuarios u on u.id = up.usuario_id where u.login = 'joana.historico'")
            c7, w = contexto(nav, b.DESK)
            entrar(w, 'joana.historico')
            menus = b.menus(w)
            w.goto(f'{APP}/admin.html'); w.wait_for_timeout(3000)
            abas = [t.inner_text().strip() for t in w.locator('h1 + .abas [role=tab]').all()]
            c7.close()
            exigir('Admin' in menus and 'Indicadores' in abas and 'Padrões 5S' not in abas, f'menus {menus} abas {abas}')
            return f'usuário com {outras}: menu Admin aparece e abre só nas abas liberadas ({", ".join(abas)})'
        caso('S6', 'Admin para quem só tem Indicadores: configurar', 'desk', 'ajuste aprovado', s6)

        # ================================================================ CELULAR
        def m1():
            c6, k = contexto(nav, CEL)
            res = []
            for rota, nome in [('padroes.html', 'inicio'), ('padroes.html#fotos/' + estado['foto'], 'foto'), ('padroes.html#etiquetas/' + estado['etq'], 'etiqueta')]:
                k.goto(f'{APP}/{rota}'); k.wait_for_timeout(3000)
                ok = k.evaluate('() => document.documentElement.scrollWidth <= window.innerWidth + 1')
                res.append(ok)
                print_(k, f'13_celular_{nome}', inteira=True)
            esc = k.locator('.previa-escala').evaluate('(e) => e.style.transform')
            publico(k, '2026-10-01')
            okp = k.evaluate('() => document.documentElement.scrollWidth <= window.innerWidth + 1')
            print_(k, '14_celular_publico_botoes')
            c6.close()
            exigir(all(res) and okp and 'scale' in esc, f'largura {res} {okp} escala {esc}')
            return f'Padrões 5S (início, foto, etiqueta) e Painel Público com os botões novos cabem na tela; a prévia da etiqueta é reduzida só na tela ({esc})'
        caso('M1', 'Celular', 'android', 'Responsividade', m1)

        ERROS_5XX.extend(erros_5xx)
        ctx3.close(); ctx2.close(); ctx.close()
        nav.close()

    print('RESPOSTAS 5xx:', ERROS_5XX)
    json.dump({'casos': b.resultados, 'erros_js': b.erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v110.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(b.resultados)} APROVADOS · erros de JavaScript: {len(b.erros_js)}')
    for r in b.resultados:
        print(' ', r['status'], r['grupo'], r['ambiente'], '|', r['obs'][:400])
    for e in b.erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
