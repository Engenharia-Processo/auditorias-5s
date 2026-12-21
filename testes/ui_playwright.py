"""
Teste visual do front com o Supabase simulado (sem rede).
Uso: python testes/ui_playwright.py <pasta_dist> <pasta_fixtures> <pasta_saida>
Gera capturas de tela de celular e desktop e falha se houver erro de JavaScript.
"""
import base64, json, random, sys, threading, time, urllib.parse
from datetime import date, timedelta
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from playwright.sync_api import sync_playwright

DIST, FX, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
SB = 'https://teste.supabase.co'
carregar = lambda n: json.load(open(f'{FX}/{n}.json'))
UNIDADES, SETORES, PERGUNTAS = carregar('unidades'), carregar('setores'), carregar('perguntas')

import io
from PIL import Image as _Img
_b = io.BytesIO(); _Img.new('RGB', (640, 480), (200, 160, 90)).save(_b, 'JPEG'); FOTO = _b.getvalue()
open('/tmp/foto_teste.jpg', 'wb').write(FOTO)

def jwt(payload):
    b = lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip('=')
    return f"{b({'alg':'HS256','typ':'JWT'})}.{b(payload)}.assinatura"

def sessao(papel, unidades):
    exp = int(time.time()) + 3600
    user = {'id': '00000000-0000-0000-0000-00000000000b', 'aud': 'authenticated', 'role': 'authenticated',
            'email': 'edison.ferreira@hennings.com.br',
            'app_metadata': {'provider': 'azure', 'papel_5s': papel, 'unidades_5s': unidades},
            'user_metadata': {'full_name': 'Edison Ferreira'}, 'created_at': '2026-01-01T00:00:00Z'}
    tok = jwt({'sub': user['id'], 'exp': exp, 'role': 'authenticated', 'email': user['email'], 'app_metadata': user['app_metadata']})
    return {'access_token': tok, 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': exp,
            'refresh_token': 'r' * 12, 'user': user}

# Auditorias ficticias SO para o teste de tela
random.seed(5)
AUD = []
n = 1
for s in [x for x in SETORES if x['ativo']][:60]:
    for m in range(8):
        d = date.today() - timedelta(days=30 * m + random.randint(0, 20))
        c = random.randint(18, 34); nc = random.randint(0, 8)
        u = next(x for x in UNIDADES if x['id'] == s['unidade_id'])
        ck = next(p['checklist_nome'] for p in PERGUNTAS if p['checklist'] == s['checklist'])
        comp = d.replace(day=1).isoformat()
        AUD.append({'id': f'00000000-0000-0000-0000-{n:012d}', 'numero': n, 'unidade_id': u['id'], 'unidade': u['nome'],
                    'setor_id': s['id'], 'setor': s['nome'], 'classificacao': s['classificacao'], 'checklist': s['checklist'], 'checklist_nome': ck,
                    'competencia': comp, 'ano': d.year, 'semestre': 1 if d.month <= 6 else 2, 'competencia_status': 'aberta',
                    'tipo_auditoria': random.choice(['Auditoria do Mês', 'Auto Auditoria']), 'auditor_id': 1 + n % 4,
                    'auditor': ['Joao Silva', 'Maria Souza', 'Carlos Lima', 'Ana Paula'][n % 4],
                    'responsavel': 'Responsavel Teste', 'data_auditoria': d.isoformat(), 'mes': d.replace(day=1).isoformat(),
                    'qtd_conforme': c, 'qtd_nao_conforme': nc, 'qtd_na': 2, 'nota': round(c / (c + nc) * 10, 3),
                    'penalizacao': 1 if n % 9 == 0 else 0, 'nota_final': round(c / (c + nc) * 10 - (1 if n % 9 == 0 else 0), 3), 'area_comum': False,
                    'criado_em': d.isoformat() + 'T10:00:00Z', 'auditor_email': 'auditor@hennings.com.br'})
        n += 1
AUD.sort(key=lambda a: a['data_auditoria'], reverse=True)
CONF = []
for a in AUD[:200]:
    for p in [x for x in PERGUNTAS if x['checklist'] == a['checklist']][:6]:
        CONF.append({'unidade_id': a['unidade_id'], 'unidade': a['unidade'], 'setor_id': a['setor_id'], 'setor': a['setor'], 'classificacao': a['classificacao'],
                     'checklist': p['checklist'], 'competencia': a['competencia'], 'pergunta_id': p['id'], 'ordem': p['ordem'], 'secao': p['secao'],
                     'pergunta': p['texto'], 'qtd_conforme': 1, 'qtd_nao_conforme': 1 if random.random() < 0.3 else 0, 'qtd_na': 0})
HOJE = date.today()
COMP = HOJE.replace(day=1).isoformat()
SIT = ['Realizada', 'Pendente', 'Atrasada', 'Em andamento']
CRONO = [{'id': i + 1, 'unidade_id': s['unidade_id'], 'unidade': 'Matriz', 'competencia': COMP, 'ano': HOJE.year, 'mes': HOJE.month,
          'setor_id': s['id'], 'setor': s['nome'], 'classificacao': s['classificacao'], 'data_programada': HOJE.replace(day=min(28, 5 + i)).isoformat(),
          'auditor_id': 1 + i % 2, 'auditor': ['Edison Ferreira', 'Maria Souza'][i % 2], 'tipo_auditoria': 'Auditoria do Mês',
          'status': 'realizada' if SIT[i % 4] == 'Realizada' else 'agendada', 'situacao': SIT[i % 4], 'data_realizacao': None,
          'auditoria_id': None, 'observacoes': None, 'reagendamentos': 0, 'nota': None, 'nota_final': 8.5 if SIT[i % 4] == 'Realizada' else None}
         for i, s in enumerate([x for x in SETORES if x['unidade_id'] == 1][:12])]
PUB = []
for s in SETORES:
    for k, m in enumerate([COMP, (HOJE.replace(day=1) - timedelta(days=1)).replace(day=1).isoformat()]):
        st = random.choice(['Concluído', 'Concluído', 'Agendado', 'Em andamento', 'Não auditado']) if k == 0 else 'Concluído'
        nf = round(random.uniform(6.5, 10), 3) if st == 'Concluído' else None
        PUB.append({'unidade_id': s['unidade_id'], 'unidade': next(u['nome'] for u in UNIDADES if u['id'] == s['unidade_id']), 'competencia': m,
                    'ano': int(m[:4]), 'mes': int(m[5:7]), 'setor_id': s['id'], 'setor': s['nome'], 'classificacao': s['classificacao'], 'status': st,
                    'data_programada': m[:8] + '10', 'data_realizacao': m[:8] + '12' if st == 'Concluído' else None, 'resultados_publicados': k == 1 or s['unidade_id'] == 1,
                    'nota': nf, 'penalizacao': 0, 'nota_final': nf, 'qtd_conforme': 25 if nf else None, 'qtd_nao_conforme': 2 if nf else None,
                    'desempenho': None if nf is None else ('Excelente' if nf >= 9 else 'Bom' if nf >= 8 else 'Regular' if nf >= 7 else 'Precisa melhorar'), 'competencia_status': 'aberta'})

def filtrar(lista, q):
    for k, v in q.items():
        if k in ('select', 'order', 'limit', 'offset'): continue
        op, _, val = v[0].partition('.')
        if op == 'eq': lista = [x for x in lista if str(x.get(k)).lower() == val.lower()]
        elif op == 'gte': lista = [x for x in lista if str(x.get(k)) >= val]
        elif op == 'lte': lista = [x for x in lista if str(x.get(k)) <= val]
        elif op == 'is': lista = [x for x in lista if x.get(k) is None]
    return lista

AUDITORES = [{'id': i + 1, 'nome': nm, 'ativo': True, 'usuario_id': None, 'criado_em': '2026-01-10T10:00:00Z'}
             for i, nm in enumerate(['Joao Silva', 'Maria Souza', 'Carlos Lima', 'Ana Paula'])]

def montar_rotas(page, papel, unidades, erros, trocar_senha=False):
    s = sessao(papel, unidades)
    perfil = {'id': s['user']['id'], 'nome': 'Edison Ferreira', 'login': 'edison1234', 'email': None, 'perfil': papel, 'ativo': True,
              'trocar_senha': trocar_senha, 'unidades': unidades, 'auditor_id': 1, 'auditor': 'Edison Ferreira'}
    def responder(route):
        url = urllib.parse.urlparse(route.request.url)
        q = urllib.parse.parse_qs(url.query)
        p = url.path
        corpo = None
        if p.startswith('/auth/v1/token') or p == '/auth/v1/user':
            corpo = s if 'token' in p else s['user']
        elif p == '/auth/v1/logout': corpo = {}
        elif p == '/rest/v1/rpc/meu_perfil': corpo = [perfil]
        elif p in ('/rest/v1/rpc/registrar_acesso', '/rest/v1/rpc/confirmar_troca_senha'): corpo = {}
        elif p == '/rest/v1/unidades': corpo = [dict(u, criado_em='2026-01-01T00:00:00Z') for u in UNIDADES] if papel in ('admin', 'consulta') else [u for u in UNIDADES if u['id'] in unidades]
        elif p == '/rest/v1/setores': corpo = filtrar(SETORES, q)
        elif p == '/rest/v1/perguntas': corpo = filtrar(PERGUNTAS, q)
        elif p == '/rest/v1/auditores': corpo = AUDITORES
        elif p == '/rest/v1/areas_comuns':
            corpo = [{'id': i + 1, 'setor_id': s['id'], 'nota_minima': None, 'ativo': True, 'criado_em': '2026-01-01T00:00:00Z', 'desativado_em': None}
                     for i, s in enumerate([x for x in SETORES if x['unidade_id'] == 1 and x['classificacao'] == 'Áreas Comuns'])]
        elif p == '/rest/v1/rpc/tipos_auditoria': corpo = ['Auto Auditoria', 'Auditoria do Mês']
        elif p == '/rest/v1/rpc/classificacoes_area': corpo = ['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais']
        elif p in ('/rest/v1/rpc/iniciar_agendamento', '/rest/v1/rpc/fechar_competencia', '/rest/v1/rpc/publicar_resultados'): corpo = {}
        elif p == '/rest/v1/vw_cronograma': corpo = [c for c in filtrar(CRONO, q) if not ('status' in q and q['status'][0].startswith('in.') and c['status'] not in ('agendada', 'em_andamento'))]
        elif p == '/rest/v1/cronograma': corpo = [{'setor_id': c['setor_id'], 'auditor_id': c['auditor_id']} for c in CRONO]
        elif p == '/rest/v1/competencias':
            corpo = [{'id': 1, 'unidade_id': 1, 'competencia': COMP, 'status': 'aberta', 'resultados_publicados': False, 'fechada_em': None},
                     {'id': 2, 'unidade_id': 1, 'competencia': PUB[-1]['competencia'], 'status': 'fechada', 'resultados_publicados': True, 'fechada_em': '2026-12-02T10:00:00Z'}]
            if route.request.headers.get('accept', '').startswith('application/vnd.pgrst.object'): corpo = corpo[0]
        elif p == '/rest/v1/parametros_penalizacao': corpo = [{'id': 1, 'unidade_id': 1, 'classificacao': 'Áreas Comuns', 'nota_minima': 8, 'pontos': 1, 'vigencia_inicio': '2026-01-01', 'vigencia_fim': None, 'ativo': True}]
        elif p == '/rest/v1/auditores_unidades': corpo = [{'auditor_id': a['id'], 'unidade_id': 1} for a in AUDITORES]
        elif p == '/rest/v1/vw_penalizacao_ocorrencias': corpo = [{'id': 1, 'unidade_id': 1, 'unidade': 'Matriz', 'competencia': COMP, 'setor_id': SETORES[0]['id'], 'setor': 'Banheiro Feminino 1º Andar', 'classificacao': 'Áreas Comuns', 'numero': 9, 'nota': 7.308, 'nota_minima': 8, 'areas_penalizadas': 31, 'competencia_status': 'aberta'}]
        elif p == '/rest/v1/respostas': corpo = [{'auditoria_id': a['id'], 'observacao': 'Material fora do lugar'} for a in AUD[:5]]
        elif p == '/rest/v1/vw_publico_unidades': corpo = [{'id': u['id'], 'nome': u['nome']} for u in UNIDADES]
        elif p == '/rest/v1/vw_publico_setores': corpo = filtrar(PUB, q)
        elif p == '/rest/v1/vw_auditorias': corpo = [a for a in filtrar(AUD, q) if papel in ('admin', 'consulta') or a['unidade_id'] in unidades]
        elif p == '/rest/v1/vw_conformidade_perguntas': corpo = filtrar(CONF, q)
        elif p == '/rest/v1/vw_penalizacoes': corpo = [{'id': 1, 'auditoria_id': AUD[0]['id'], 'numero': 1, 'unidade_id': 1, 'unidade': 'Matriz', 'competencia': COMP, 'setor_id': AUD[0]['setor_id'], 'setor': AUD[0]['setor'], 'classificacao': AUD[0]['classificacao'], 'nota_original': 9.2, 'pontos': 1, 'nota_final': 8.2, 'causas': 'Banheiro Feminino 1º Andar (7,308)', 'classificacao_gatilho': 'Áreas Comuns', 'nota_minima_regra': 8, 'competencia_status': 'aberta'}]
        elif p == '/rest/v1/imagens': corpo = [{'auditoria_id': AUD[0]['id'], 'pergunta_id': PERGUNTAS[2]['id'], 'caminho': f'1/x/{i}.jpg', 'legenda': f'Foto {i}', 'criado_em': '2026-12-01T10:00:00Z'} for i in range(3)]
        elif p == '/rest/v1/registro_acoes':
            corpo = [{'id': i, 'usuario_id': '1', 'acao': ['entrou no sistema', 'registrou auditoria', 'alterou'][i % 3], 'tabela': ['usuarios', 'auditorias', 'setores'][i % 3], 'registro_id': str(100 + i), 'criado_em': '2026-12-17T20:00:00Z'} for i in range(12)]
        elif p == '/rest/v1/auditorias':
            lista = [dict(a) for a in filtrar(AUD, q)][:5]
            sel = q.get('select', [''])[0]
            for a in lista:
                a.update({'observacoes': 'Teste', 'unidades': {'nome': a['unidade']}, 'setores': {'nome': a['setor'], 'classificacao': a['classificacao']}, 'auditores': {'nome': a['auditor']}})
                if 'respostas' in sel:
                    a['respostas'] = [{'pergunta_id': PERGUNTAS[k]['id'], 'resultado': 'NC' if k == 2 else ('NA' if k == 5 else 'C'),
                                       'observacao': 'Lixeira sem identificação' if k == 2 else None,
                                       'perguntas': {'ordem': k + 1, 'secao': PERGUNTAS[k]['secao'], 'texto': PERGUNTAS[k]['texto']}} for k in range(8)]
            corpo = lista
        elif p == '/rest/v1/rpc/registrar_auditoria':
            corpo = [{'auditoria_id': 'x', 'numero': 481, 'unidade': 'Matriz', 'setor': 'TI', 'tipo_auditoria': 'Auditoria do Mês',
                      'auditor': 'Edison Ferreira', 'data_auditoria': '2026-12-18', 'competencia': COMP, 'competencia_status': 'aberta', 'nota': 9.2, 'penalizacao': 1, 'nota_final': 8.2,
                      'qtd_conforme': 23, 'qtd_nao_conforme': 2, 'qtd_na': 1, 'qtd_imagens': 3}]
        elif p == '/rest/v1/rpc/admin_listar_usuarios':
            corpo = [{'id': '1', 'nome': 'Edison Ferreira', 'login': 'edison1234', 'email': None, 'perfil': 'admin', 'ativo': True, 'trocar_senha': False,
                      'unidades': [], 'auditor_id': 1, 'auditor': 'Joao Silva', 'ultimo_acesso': '2026-12-17T20:00:00Z', 'criado_em': '2026-01-01T00:00:00Z'},
                     {'id': '2', 'nome': 'Consulta Geral', 'login': 'consulta', 'email': None, 'perfil': 'consulta', 'ativo': True, 'trocar_senha': True,
                      'unidades': [], 'auditor_id': None, 'auditor': None, 'ultimo_acesso': None, 'criado_em': '2026-01-01T00:00:00Z'},
                     {'id': '3', 'nome': 'Maria Souza', 'login': 'maria5678', 'email': None, 'perfil': 'auditor', 'ativo': False, 'trocar_senha': False,
                      'unidades': [2], 'auditor_id': 2, 'auditor': 'Maria Souza', 'ultimo_acesso': None, 'criado_em': '2026-01-01T00:00:00Z'}]
        elif p.startswith('/storage/v1/object/sign/') and route.request.method == 'GET':
            route.fulfill(status=200, content_type='image/jpeg', body=FOTO, headers={'Access-Control-Allow-Origin': '*'}); return
        elif p.startswith('/storage/v1/object/sign/'):
            pedidos = json.loads(route.request.post_data or '{}').get('paths', [])
            corpo = [{'path': c, 'signedURL': '/object/sign/fotos/' + c + '?token=t', 'error': None} for c in pedidos]
        elif p.startswith('/storage/v1/object/fotos/') and route.request.method == 'GET':
            route.fulfill(status=200, content_type='image/jpeg', body=FOTO, headers={'Access-Control-Allow-Origin': '*'}); return
        elif p.startswith('/storage/v1/'):
            corpo = {'Key': 'fotos/x', 'Id': 'x'}
        if corpo is None:
            erros.append('rota sem mock: ' + p)
            corpo = []
        route.fulfill(status=200, content_type='application/json', body=json.dumps(corpo),
                      headers={'Access-Control-Allow-Origin': '*', 'Content-Range': '0-0/*'})
    page.route(f'{SB}/**', responder)
    return s

def main():
    srv = ThreadingHTTPServer(('127.0.0.1', 8765), partial(SimpleHTTPRequestHandler, directory=DIST))
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = 'http://127.0.0.1:8765'
    erros = []
    with sync_playwright() as p:
        nav = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])
        for nome, vp, movel in [('celular', {'width': 390, 'height': 844}, True), ('desktop', {'width': 1366, 'height': 900}, False)]:
            def nova(papel=None, unidades=None, trocar=False):
                ctx = nav.new_context(viewport=vp, is_mobile=movel, has_touch=movel, device_scale_factor=2 if movel else 1)
                pg = ctx.new_page()
                pg.on('pageerror', lambda e: erros.append(f'{nome}: {e}'))
                pg.on('console', lambda m: erros.append(f'{nome} console: {m.text}') if m.type == 'error' and 'Failed to load resource' not in m.text else None)
                # leao.png e opcional (o app usa o logo se ele faltar)
                pg.on('response', lambda r: erros.append(f'{nome} HTTP {r.status}: {r.url}') if r.status >= 400 and not r.url.endswith('/img/leao.png') else None)
                if papel:
                    s = montar_rotas(pg, papel, unidades, erros, trocar)
                    pg.add_init_script(f"localStorage.setItem('sb-teste-auth-token', {json.dumps(json.dumps(s))});")
                else:
                    montar_rotas(pg, 'admin', [], erros)
                return pg
            def foto(pg, arq):
                pg.wait_for_timeout(700)
                pg.screenshot(path=f'{OUT}/{nome}-{arq}.png', full_page=False)

            pg = nova()
            pg.goto(f'{base}/index.html'); foto(pg, '01-login')

            pg = nova('auditor', [1, 2], trocar=True)
            pg.goto(f'{base}/index.html'); pg.wait_for_selector('input[autocomplete=new-password]'); foto(pg, '01b-troca-senha')

            pg = nova('auditor', [1, 2])
            pg.goto(f'{base}/index.html'); foto(pg, '02-unidades')
            pg.get_by_role('button', name='Matriz').click(); pg.wait_for_selector('.item-agenda'); foto(pg, '03-agenda')
            pg.locator('.item-agenda:not([disabled])').first.click(); pg.wait_for_selector('.pergunta')
            cards = pg.locator('.pergunta')
            for i in range(cards.count()):
                cards.nth(i).get_by_role('button', name='Não conforme' if i in (1, 4) else ('N/A' if i == 6 else 'Conforme'), exact=True).click()
            pg.locator('.pergunta').nth(1).locator('textarea').fill('Fios expostos atrás da mesa')
            pg.locator('.pergunta').nth(1).locator('input[type=file][multiple]').set_input_files(['/tmp/foto_teste.jpg'] * 3)
            pg.wait_for_selector('.pergunta >> nth=1 >> .foto-miniatura >> nth=2')
            pg.locator('.pergunta').nth(4).locator('input[capture]').set_input_files('/tmp/foto_teste.jpg')
            pg.wait_for_selector('.pergunta >> nth=4 >> .foto-miniatura')
            pg.locator('.pergunta').nth(1).scroll_into_view_if_needed(); foto(pg, '06-formulario')
            pg.wait_for_timeout(800)
            pg.get_by_role('button', name='← Voltar').click()
            pg.get_by_role('button', name='Continuar auditoria em andamento').click()
            pg.wait_for_selector('.pergunta >> nth=1 >> .foto-miniatura >> nth=2')
            if pg.locator('.foto-miniatura').count() != 4: erros.append(f'{nome}: fotos perdidas ao voltar ({pg.locator(".foto-miniatura").count()})')
            pg.locator('input[type=text]').nth(1).fill('Maria Souza')
            if not pg.locator('select').first.is_disabled(): pg.locator('select').first.select_option('Auditoria do Mês')
            pg.get_by_role('button', name='Finalizar auditoria').click(); pg.wait_for_selector('.nota-grande'); foto(pg, '07-sucesso')

            pg = nova('admin', [])
            pg.goto(f'{base}/painel.html'); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(1200)
            pg.screenshot(path=f'{OUT}/{nome}-08-gestao.png', full_page=True)
            for aba in ['Notas setoriais', 'Semestres', 'Auditores', 'Conformidade', 'Recorrência', 'Penalizações', 'Histórico']:
                pg.get_by_role('tab', name=aba).click(); pg.wait_for_timeout(500)
                pg.screenshot(path=f'{OUT}/{nome}-08-gestao-{aba[:6]}.png', full_page=False)
            pg.get_by_role('tab', name='Conformidade').click(); pg.wait_for_selector('tr.clicavel'); pg.locator('tr.clicavel').first.click(); pg.wait_for_selector('.modal')

            pg = nova('leitor', [1])
            pg.goto(f'{base}/painel.html'); pg.wait_for_selector('.kpi'); pg.get_by_role('tab', name='Histórico').click()
            pg.wait_for_selector('tr.clicavel'); pg.locator('tr.clicavel').first.click()
            pg.wait_for_selector('.modal .galeria img'); foto(pg, '09-detalhe')

            pg = nova('leitor', [1])
            pg.goto(f'{base}/relatorio.html'); pg.wait_for_selector('.rel-auditoria'); pg.wait_for_timeout(800)
            pg.screenshot(path=f'{OUT}/{nome}-11-relatorio.png', full_page=False)
            pg.locator('select').first.select_option('anual'); pg.get_by_role('button', name='Gerar relatório').click()
            pg.wait_for_selector('table.matriz'); foto(pg, '11b-relatorio-anual')

            pg = nova('admin', [])
            pg.goto(f'{base}/admin.html'); pg.wait_for_selector('.kpi'); foto(pg, '10-admin-cronograma')
            for aba in ['Fechamento do mês', 'Usuários', 'Auditores', 'Setores', 'Áreas comuns', 'Parâmetros', 'Unidades', 'Perguntas', 'Registro de ações']:
                pg.get_by_role('tab', name=aba).click(); pg.wait_for_selector('table, .vazio', state='attached'); pg.wait_for_timeout(400)
                if aba in ('Fechamento do mês', 'Parâmetros', 'Áreas comuns'): foto(pg, f'12-{aba[:5]}')

            pg = nova('admin_local', [1])
            pg.goto(f'{base}/admin.html'); pg.wait_for_selector('.kpi')
            if pg.get_by_role('tab', name='Unidades').count(): erros.append(f'{nome}: admin local vendo aba Unidades')

            ctx = nav.new_context(viewport=vp, is_mobile=movel, has_touch=movel, device_scale_factor=2 if movel else 1)
            pg = ctx.new_page()
            pg.on('pageerror', lambda e: erros.append(f'{nome}: {e}'))
            montar_rotas(pg, 'admin', [], erros)
            pg.goto(f'{base}/publico.html'); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(1200)
            pg.screenshot(path=f'{OUT}/{nome}-13-publico.png', full_page=True)
        nav.close()
    srv.shutdown()
    erros = [e for e in erros if 'favicon' not in e]
    print('\n'.join(erros) if erros else 'SEM ERROS DE JAVASCRIPT')
    sys.exit(1 if erros else 0)

if __name__ == '__main__':
    main()
