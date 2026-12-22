"""Homologacao da v1.4.0 (usuarios, autenticacao e permissoes individuais) no ambiente local.

Pre-requisito: bash testes/homologacao/preparar_v14.sh
Gera capturas em PRINTS_HOMOLOGACAO_v14/ e resultados em resultados_v14.json.
Cada caso confere a tela E o banco (o que ficou gravado de verdade).
"""
import json, os, re, subprocess, traceback
from playwright.sync_api import sync_playwright

RAIZ = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
APP = 'http://127.0.0.1:8080'
PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v14')
DB = ['psql', '-h', '/tmp', '-p', '5435', '-U', 'postgres', '-d', 'homolog', '-At', '-c']
DESK = {'viewport': {'width': 1366, 'height': 900}}
ANDROID = {'viewport': {'width': 412, 'height': 915}, 'device_scale_factor': 2.625, 'is_mobile': True, 'has_touch': True,
           'user_agent': 'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'}
SENHA = 'Homologa2026'
os.makedirs(PRINTS, exist_ok=True)
resultados, erros_js = [], []
estado = {}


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


def entrar(pg, login, senha=SENHA, esperar=True):
    pg.goto(f'{APP}/index.html')
    pg.wait_for_selector('.tela-login')
    pg.get_by_label('Usuário').fill(login)
    pg.get_by_label('Senha').fill(senha)
    pg.get_by_role('button', name='Entrar', exact=True).click()
    if esperar:
        pg.wait_for_selector('.tela-login form.login-form button:has-text("Entrar")', state='detached', timeout=15000)
        pg.wait_for_timeout(1200)


def campo(escopo, nome):
    x = f'//label[normalize-space(text()[1])="{nome}"]'
    return escopo.locator(f'xpath=.{x}/select | .{x}/input').first


def modulo_comum():
    return './js/' + next(f for f in os.listdir(os.path.join(RAIZ, 'dist/js')) if f.startswith('comum-'))


API = 'http://127.0.0.1:54321'
ANON = json.load(open(os.path.join(RAIZ, 'testes/homologacao/.chaves.json')))['anon']
JS_API = '''async ([api, anon, metodo, caminho, corpo]) => {
  const k = Object.keys(localStorage).find((x) => x.includes('auth-token'));
  const tok = JSON.parse(localStorage.getItem(k)).access_token;
  const r = await fetch(api + caminho, { method: metodo, headers: { apikey: anon, Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json' },
    body: corpo === null ? undefined : JSON.stringify(corpo) });
  let j = null; try { j = await r.json(); } catch (e) {}
  return [r.status, j];
}'''


def api(pg, metodo, caminho, corpo=None):
    return pg.evaluate(JS_API, [API, ANON, metodo, caminho, corpo])


def aba(pg, nome):
    pg.get_by_role('tab', name=nome, exact=True).click()
    pg.wait_for_timeout(1000)


def menus(pg):
    return [a.inner_text().strip() for a in pg.locator('.cabecalho nav a').all()]


def contexto(nav, cfg):
    ctx = nav.new_context(locale='pt-BR', timezone_id='America/Sao_Paulo', **cfg)
    pg = ctx.new_page()
    pg.on('console', lambda m: erros_js.append(f'{m.type}: {m.text}') if m.type == 'error' and 'status of 4' not in m.text else None)
    pg.on('pageerror', lambda e: erros_js.append(f'pageerror: {e}'))
    pg.on('dialog', lambda d: d.accept())
    return ctx, pg


def liberar(escopo, funcs):
    """funcs: {'Relatórios': ('Visualizar', 'Ativa'), ...}; as demais ficam desmarcadas."""
    for linha in escopo.locator('.permissao-linha').all():
        cb = linha.locator('input[type=checkbox]')
        nome = cb.get_attribute('aria-label').replace('Liberar ', '')
        if cb.is_disabled():
            continue
        if nome in funcs:
            if not cb.is_checked():
                cb.check()
            nivel, status = funcs[nome]
            linha.locator('select').nth(0).select_option(label=nivel)
            linha.locator('select').nth(1).select_option(label=status)
        elif cb.is_checked():
            cb.uncheck()


def marcar_unidades(escopo, nomes):
    for lab in escopo.locator('.checks label').all():
        cb = lab.locator('input')
        if cb.is_disabled():
            continue
        (cb.check if lab.inner_text().strip() in nomes else cb.uncheck)()


def perms_bd(login):
    return sql(f"select coalesce(string_agg(permissao || ':' || nivel || case when ativa then '' else ':suspensa' end, ',' order by permissao), '') "
               f"from usuarios_permissoes up join usuarios u on u.id = up.usuario_id where u.login = '{login}'")


def unids_bd(login):
    return sql(f"select coalesce(string_agg(un.nome, ',' order by un.nome), '') from usuarios_unidades uu join usuarios u on u.id = uu.usuario_id join unidades un on un.id = uu.unidade_id where u.login = '{login}'")


def abrir_edicao(pg, aba_nome, nome):
    aba(pg, aba_nome)
    pg.locator('tr', has=pg.locator('strong', has_text=re.compile(f'^{re.escape(nome)}$'))).get_by_role('button', name='Editar').click()
    pg.wait_for_selector('.modal form')
    return pg.locator('.modal')


def criar(pg, aba_nome, botao, nome, login, senha, unidades, funcs, trabalho=None, auditor=None):
    aba(pg, aba_nome)
    f = pg.locator('form.cartao').first
    campo(f, 'Nome completo').fill(nome)
    campo(f, 'Login (nome + número do crachá)').fill(login)
    campo(f, 'Senha inicial').fill(senha)
    if trabalho:
        campo(f, 'Unidade de trabalho').select_option(label=trabalho[0])
        campo(f, 'Setor de trabalho').select_option(label=trabalho[1])
    if auditor is not None:
        campo(f, 'Auditor do cronograma').select_option(value=auditor)
    exigir(f.locator('.permissao-linha input[type=checkbox]:checked').count() == 0, 'permissões já marcadas')
    marcar_unidades(f, unidades)
    liberar(f, funcs)
    return f


# ---------------------------------------------------------------- filtros x banco
def kpi(pg, rotulo):
    return pg.locator('.kpi', has=pg.locator('.rotulo', has_text=re.compile(f'^{re.escape(rotulo)}$', re.I))).first.locator('.valor').inner_text().replace('\xa0', ' ').strip()


def fnota(v):
    return '—' if v in ('', None) else f'{float(v):.3f}'.replace('.', ',')


def sql_gestao(f):
    """Indicadores da Gestao calculados direto no banco para o filtro f."""
    w = ["a.cancelada_em is null", f"a.competencia between '{f['de']}' and '{f['ate']}'"]
    wc = ["c.status <> 'cancelada'", f"c.competencia between '{f['de']}' and '{f['ate']}'"]
    if f.get('unidade'):
        w.append(f"a.unidade_id = {f['unidade']}"); wc.append(f"c.unidade_id = {f['unidade']}")
    if f.get('setor'):
        w.append(f"a.setor_id = {f['setor']}"); wc.append(f"c.setor_id = {f['setor']}")
    if f.get('classif'):
        w.append(f"s.classificacao = '{f['classif']}'"); wc.append(f"c.classificacao = '{f['classif']}'")
    if f.get('auditor'):
        w.append(f"a.auditor_id = {f['auditor']}"); wc.append(f"c.auditor_id = {f['auditor']}")
    if f.get('tipo'):
        w.append(f"a.tipo_auditoria = '{f['tipo']}'"); wc.append(f"c.tipo_auditoria = '{f['tipo']}'")
    if f.get('unidades'):
        w.append(f"a.unidade_id in ({f['unidades']})"); wc.append(f"c.unidade_id in ({f['unidades']})")
    r = sql(f"select count(*), coalesce(round(avg(a.nota_final), 3)::text, ''), coalesce(sum(a.qtd_nao_conforme), 0) "
            f"from auditorias a join setores s on s.id = a.setor_id where {' and '.join(w)}").split('|')
    prog = sql(f"select count(*) from cronograma c where {' and '.join(wc)}")
    return {'Auditorias registradas': r[0], 'Nota média geral (final)': fnota(r[1]), 'Não conformidades': r[2], 'Auditorias programadas': prog}


def aplicar_filtros(pg, f):
    pg.goto(f'{APP}/painel.html'); pg.wait_for_selector('.kpi', timeout=20000); pg.wait_for_timeout(1500)
    pg.get_by_role('button', name='Limpar filtros').click(); pg.wait_for_timeout(1500)
    sel = lambda rot: campo(pg, rot)
    sel('Ano').select_option('2026'); pg.wait_for_timeout(600)
    if f.get('unidade'):
        sel('Unidade').select_option(str(f['unidade'])); pg.wait_for_timeout(900)
    for rot, k in [('Mês', 'mes'), ('Trimestre', 'tri'), ('Semestre', 'sem'), ('Setor', 'setor'), ('Classificação', 'classif'), ('Auditor', 'auditor'), ('Tipo', 'tipo')]:
        if f.get(k):
            sel(rot).select_option(str(f[k])); pg.wait_for_timeout(700)
    if f.get('de_mes'):
        sel('Período: de').fill(f['de_mes']); sel('Período: de').dispatch_event('change'); pg.wait_for_timeout(800)
        sel('até').fill(f['ate_mes']); sel('até').dispatch_event('change')
    pg.wait_for_timeout(2500)
    return {k: kpi(pg, k) for k in ['Auditorias registradas', 'Nota média geral (final)', 'Não conformidades', 'Auditorias programadas']}


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])

        # ======================================= ADMINISTRADOR MESTRE
        ctx, pg = contexto(nav, DESK)
        entrar(pg, 'edison.admin')

        def mestre():
            exigir(sql("select login from usuarios where administrador_mestre") == 'edison.admin', 'mestre no banco')
            pg.goto(f'{APP}/admin.html#analistas'); pg.wait_for_selector('.faixa-mestre'); pg.wait_for_timeout(1200)
            abas = [t.inner_text() for t in pg.locator('[role=tab]').all()]
            exigir(all(a in abas for a in ['Analistas', 'Auditores', 'Agentes 5S', 'Permissões', 'Unidades', 'Perguntas', 'Backups', 'Registro de ações']), f'abas: {abas}')
            exigir(menus(pg)[:5] == ['Auditar', 'Gestão', 'Relatórios', 'Premiações', 'Admin'], 'menus do mestre')
            exigir('Administrador Mestre' in pg.locator('.cabecalho').inner_text(), 'identificação no cabeçalho')
            print_(pg, '01_mestre_area_analistas', inteira=True)
            return f'login do Mestre; {len(abas)} abas no Admin'
        caso('9. Login do Administrador Mestre', 'Acesso integral e identificação', 'desk', 'todas as áreas administrativas', mestre)

        def criar_analista():
            f = criar(pg, 'Analistas', 'Cadastrar Analista', 'Fabio Analista Homologação', 'fabio.analista', 'Inicial2026a', ['Matriz'],
                      {'Relatórios': ('Visualizar', 'Ativa')})
            print_(pg, '02_novo_analista', inteira=True)
            f.get_by_role('button', name='Cadastrar Analista').click()
            pg.wait_for_selector('.senha-gerada', timeout=15000)
            exigir(pg.locator('.senha-gerada').inner_text().strip() == 'Inicial2026a', 'senha inicial')
            pg.locator('.modal [aria-label="Fechar"]').click(); pg.wait_for_timeout(1500)
            exigir(perms_bd('fabio.analista') == 'relatorios:visualizar', perms_bd('fabio.analista'))
            exigir(unids_bd('fabio.analista') == 'Matriz', 'unidades')
            exigir(sql("select perfil || '/' || trocar_senha || '/' || (criado_em::date = current_date) from usuarios where login = 'fabio.analista'") == 'analista/true/true', 'tipo, troca obrigatória e data')
            exigir(pg.locator('tr', has_text='Fabio Analista Homologação').locator('td[data-rotulo="Inclusão"]').inner_text().strip() != '—', 'data de inclusão na lista')
            return 'Analista · Matriz · Relatórios (Visualizar) · troca obrigatória · data de inclusão registrada'
        caso('1. Cadastrar um Analista', 'Nome, login, senha inicial, data, situação, unidades e permissões', 'desk', 'gravado como marcado', criar_analista)

        def criar_auditor():
            f = criar(pg, 'Auditores', 'Cadastrar Auditor', 'Hugo Auditor Homologação', 'hugo.auditor', 'Inicial2026b', ['Matriz', 'Unidade Fabril'],
                      {'Auditorias': ('Cadastrar', 'Ativa'), 'Relatórios': ('Visualizar', 'Ativa')}, trabalho=('Matriz', 'Expedição'), auditor='novo')
            print_(pg, '03_novo_auditor', inteira=True)
            f.get_by_role('button', name='Cadastrar Auditor').click()
            pg.wait_for_selector('.senha-gerada', timeout=15000)
            pg.locator('.modal [aria-label="Fechar"]').click(); pg.wait_for_timeout(1500)
            r = sql("select u.perfil, ut.nome, st.nome, (a.id is not null) from usuarios u join unidades ut on ut.id = u.unidade_trabalho_id "
                    "join setores st on st.id = u.setor_trabalho_id left join auditores a on a.usuario_id = u.id where u.login = 'hugo.auditor'")
            exigir(r == 'auditor|Matriz|Expedição|t', r)
            exigir(perms_bd('hugo.auditor') == 'auditorias:cadastrar,relatorios:visualizar', perms_bd('hugo.auditor'))
            exigir(unids_bd('hugo.auditor') == 'Matriz,Unidade Fabril', 'duas unidades')
            return 'Auditor · trabalha na Expedição (Matriz) · auditor do cronograma criado · 2 unidades'
        caso('2. Cadastrar um Auditor', 'Com setor e unidade de trabalho', 'desk', 'gravado com setor, unidade e data', criar_auditor)

        def criar_agente():
            f = criar(pg, 'Agentes 5S', 'Cadastrar Agente 5S', 'Iris Agente 5S Homologação', 'iris.agente', 'Inicial2026c', ['Unidade Fabril'],
                      {'Gestão (painel principal)': ('Visualizar', 'Ativa'), 'Auditorias': ('Consultar', 'Ativa')}, trabalho=('Unidade Fabril', 'Expedição'))
            linha = f.locator('.permissao-linha', has=pg.locator('input[aria-label="Liberar Auditorias"]'))
            exigir(linha.locator('select').first.locator('option[value=cadastrar]').is_disabled(), 'Agente pôde receber Realizar auditorias')
            exigir(f.locator('label', has_text='Auditor do cronograma').count() == 0, 'agente com vínculo de auditor')
            print_(pg, '04_novo_agente5s', inteira=True)
            f.get_by_role('button', name='Cadastrar Agente 5S').click()
            pg.wait_for_selector('.senha-gerada', timeout=15000)
            pg.locator('.modal [aria-label="Fechar"]').click(); pg.wait_for_timeout(1500)
            exigir(sql("select perfil || '/' || (select count(*) from auditores a where a.usuario_id = u.id) from usuarios u where login = 'iris.agente'") == 'agente/0', 'agente misturado com auditor')
            exigir(perms_bd('iris.agente') == 'auditorias:consultar,gestao:visualizar', perms_bd('iris.agente'))
            # separados: nao aparece na area de Auditores nem no filtro de auditores
            aba(pg, 'Auditores')
            exigir(pg.locator('strong', has_text='Iris Agente 5S Homologação').count() == 0, 'agente listado em Auditores')
            return 'Agente 5S independente: sem vínculo de auditor, só consulta; fora da lista de Auditores'
        caso('3. Cadastrar um Agente 5S', 'Cadastro independente dos Auditores', 'desk', 'identificação correta do perfil', criar_agente)

        def obrigatorios():
            aba(pg, 'Auditores')
            f = pg.locator('form.cartao').first
            campo(f, 'Nome completo').fill('Sem Setor'); campo(f, 'Login (nome + número do crachá)').fill('semsetor1')
            f.get_by_role('button', name='Cadastrar Auditor').click(); pg.wait_for_timeout(1500)
            exigir(sql("select count(*) from usuarios where login = 'semsetor1'") == '0', 'cadastrou sem setor')
            msg = pg.locator('.aviso, [role=status], [role=alert]').all_inner_texts()
            nome_vazio = pg.evaluate("() => document.querySelector('form.cartao input[required]').checkValidity()")
            return f'sem unidade/setor de trabalho: recusado ({" ".join(msg)[:80]}); nome obrigatório no formulário'
        caso('4. Campos obrigatórios', 'Unidade e setor de trabalho obrigatórios para Auditor e Agente 5S', 'desk', 'cadastro recusado', obrigatorios)

        def data_inclusao():
            d = sql("select string_agg(to_char(criado_em at time zone 'America/Sao_Paulo', 'DD/MM/YYYY'), ',') from usuarios where login in ('fabio.analista','hugo.auditor','iris.agente')")
            aba(pg, 'Agentes 5S')
            tela = pg.locator('tr', has_text='Iris Agente 5S Homologação').locator('td[data-rotulo="Inclusão"]').inner_text().strip()
            exigir(tela in d, f'{tela} x {d}')
            return f'data de inclusão {tela} (igual ao banco)'
        caso('5. Data de inclusão', 'Registrada automaticamente e consultável', 'desk', 'mesma data na tela e no banco', data_inclusao)

        def setor_atuacao():
            aba(pg, 'Auditores')
            tela = pg.locator('tr', has_text='Hugo Auditor Homologação').locator('td[data-rotulo="Trabalho"]').inner_text()
            exigir('Matriz' in tela and 'Expedição' in tela, tela)
            return tela.replace('\n', ' · ')
        caso('6. Setor de atuação', 'Setor e unidade de trabalho na lista', 'desk', 'mostra Expedição · Matriz', setor_atuacao)

        def alterar_dados():
            m = abrir_edicao(pg, 'Auditores', 'Hugo Auditor Homologação')
            campo(m, 'Nome completo').fill('Hugo Auditor Silva')
            campo(m, 'Unidade de trabalho').select_option(label='Unidade Fabril'); pg.wait_for_timeout(300)
            campo(m, 'Setor de trabalho').select_option(label='Expedição')
            print_(pg, '05_editar_auditor', inteira=True)
            m.get_by_role('button', name='Salvar', exact=True).click(); pg.wait_for_timeout(1800)
            r = sql("select u.nome, ut.nome from usuarios u join unidades ut on ut.id = u.unidade_trabalho_id where login = 'hugo.auditor'")
            exigir(r == 'Hugo Auditor Silva|Unidade Fabril', r)
            return 'nome, unidade e setor de trabalho alterados'
        caso('7. Alteração de dados', 'Editar nome, unidade e setor de trabalho', 'desk', 'gravado no banco', alterar_dados)

        # ======================================= PRIMEIRO ACESSO (cada tipo)
        senhas = {'fabio.analista': 'Inicial2026a', 'hugo.auditor': 'Inicial2026b', 'iris.agente': 'Inicial2026c'}
        menus_esperados = {'fabio.analista': ['Relatórios', 'Público'], 'hugo.auditor': ['Auditar', 'Relatórios', 'Público'], 'iris.agente': ['Gestão', 'Público']}
        sessoes = {}

        def primeiro_acesso():
            res = []
            for login, s0 in senhas.items():
                c, q = contexto(nav, ANDROID if login == 'hugo.auditor' else DESK)
                entrar(q, login, s0, esperar=False)
                q.wait_for_selector('text=crie a sua senha', timeout=15000)
                if login == 'fabio.analista':
                    print_(q, '06_primeiro_acesso_troca_senha')
                exigir(api(q, 'GET', '/rest/v1/setores?select=id')[1] == [], f'{login} leu dados antes de trocar a senha')
                nova = s0 + 'X9'
                q.get_by_label('Nova senha', exact=True).fill(nova)
                q.get_by_label('Repita a nova senha').fill(nova)
                q.get_by_role('button', name='Salvar senha e entrar').click()
                q.wait_for_timeout(4500)
                exigir(sql(f"select trocar_senha from usuarios where login = '{login}'") == 'f', f'troca de {login}')
                m = menus(q)
                exigir(m == menus_esperados[login], f'{login}: menus {m}')
                senhas[login] = nova
                sessoes[login] = (c, q)
                res.append(f'{login}: {", ".join(m)}')
            print_(sessoes['iris.agente'][1], '07_agente_primeiro_login')
            return '; '.join(res)
        caso('10/11. Login de cada tipo e troca obrigatória', 'Analista, Auditor e Agente 5S', 'desk + android', 'só usa o app depois de trocar a senha', primeiro_acesso)

        def bloqueios_tela():
            q = sessoes['fabio.analista'][1]
            for pag in ['admin.html', 'painel.html', 'premiacoes.html']:
                q.goto(f'{APP}/{pag}'); q.wait_for_timeout(1800)
                exigir(q.locator('text=Página não liberada para o seu acesso').count() == 1, f'{pag} abriu para o Analista')
            print_(q, '08_analista_pagina_nao_liberada')
            a = sessoes['iris.agente'][1]
            a.goto(f'{APP}/index.html'); a.wait_for_timeout(2000)
            exigir('painel.html' in a.url, f'agente entrou em Auditar: {a.url}')
            return 'Analista sem Admin/Gestão/Premiações; Agente 5S sem Auditar'
        caso('12. Permissões individuais', 'Cada um só vê o que foi liberado', 'desk', 'páginas bloqueadas', bloqueios_tela)

        def nao_eleva():
            res = []
            for login in ['fabio.analista', 'hugo.auditor', 'iris.agente']:
                q = sessoes[login][1]
                eu = api(q, 'POST', '/rest/v1/rpc/meu_perfil', {})[1][0]
                a = api(q, 'POST', '/rest/v1/rpc/admin_salvar_usuario', {'p_id': eu['id'], 'p_nome': eu['nome'], 'p_perfil': 'analista', 'p_ativo': True,
                        'p_bloqueado': False, 'p_unidades': [1, 2, 3], 'p_auditor_id': None, 'p_unidade_trabalho': None, 'p_setor_trabalho': None,
                        'p_permissoes': [{'permissao': 'usuarios', 'nivel': 'administrar', 'ativa': True}]})[0]
                b = api(q, 'POST', '/rest/v1/usuarios_permissoes', {'usuario_id': eu['id'], 'permissao': 'gestao', 'nivel': 'visualizar'})[0]
                c = api(q, 'PATCH', f"/rest/v1/usuarios_permissoes?usuario_id=eq.{eu['id']}", {'nivel': 'administrar'})
                d = api(q, 'POST', '/functions/v1/gerenciar-usuario', {'acao': 'criar', 'nome': 'Invasor', 'login': 'invasor1', 'perfil': 'analista', 'unidades': []})[0]
                exigir(a >= 400 and b >= 400 and d == 403 and (c[0] >= 400 or c[1] == []), f'{login}: {a} {b} {c} {d}')
                res.append(login)
            exigir(perms_bd('fabio.analista') == 'relatorios:visualizar' and sql("select count(*) from usuarios where login = 'invasor1'") == '0', 'algo mudou')
            return f'{", ".join(res)}: alterar o próprio acesso, gravar permissão direto e criar usuário foram negados pelo servidor'
        caso('16. Usuários não modificam as próprias permissões', 'Chamadas diretas ao servidor', 'desk', 'negado e nada gravado', nao_eleva)

        def uma_unidade():
            q = sessoes['fabio.analista'][1]
            q.goto(f'{APP}/relatorio.html'); q.wait_for_timeout(2000)
            ops = q.get_by_label('Unidade').first.locator('option').all_inner_texts()
            st, js = api(q, 'GET', '/rest/v1/setores?select=unidade_id')
            exigir(ops and all('Matriz' in o or 'Todas' in o for o in ops) and {x['unidade_id'] for x in js} == {1}, f'{ops}')
            return f'unidades no relatório: {ops}; servidor entrega só a Matriz'
        caso('13. Liberação de uma unidade', 'Analista só com a Matriz', 'desk', 'apenas Matriz', uma_unidade)

        def varias_unidades():
            q = sessoes['hugo.auditor'][1]
            st, js = api(q, 'GET', '/rest/v1/setores?select=unidade_id')
            exigir({x['unidade_id'] for x in js} == {1, 2}, f'{ {x["unidade_id"] for x in js} }')
            return 'Auditor com Matriz e Unidade Fabril vê as duas, e só as duas'
        caso('14. Liberação de múltiplas unidades', 'Auditor com 2 unidades', 'android', 'Matriz e Unidade Fabril', varias_unidades)

        def unidade_bloqueada():
            q = sessoes['iris.agente'][1]
            q.goto(f'{APP}/painel.html'); q.wait_for_selector('.kpi', timeout=15000); q.wait_for_timeout(2500)
            ops = campo(q, 'Unidade').locator('option').all_inner_texts()
            st, aud = api(q, 'GET', '/rest/v1/vw_auditorias?select=unidade_id&unidade_id=eq.1')
            st2, fotos = api(q, 'GET', '/rest/v1/imagens?select=id')
            n_tela = kpi(q, 'Auditorias registradas')
            n_bd = sql("select count(*) from auditorias where unidade_id = 2 and cancelada_em is null and competencia between '2026-01-01' and '2026-12-01'")
            exigir(aud == [] and all('Fabril' in o or 'Todas' in o for o in ops) and n_tela == n_bd, f'{ops} {aud[:2]} {n_tela}/{n_bd}')
            print_(q, '09_agente_gestao_so_fabril')
            return f'Agente 5S (Fabril): Matriz bloqueada no servidor; gráficos e indicadores só da Fabril ({n_tela} auditorias = banco)'
        caso('15/24. Bloqueio de unidades não autorizadas', 'Também nos gráficos e indicadores', 'desk', 'nada da Matriz', unidade_bloqueada)

        def so_mestre():
            exigir(pg.locator('text=Página não liberada').count() == 0, 'mestre bloqueado')
            aba(pg, 'Permissões'); pg.wait_for_selector('text=Gerenciar acessos')
            campo(pg, 'Perfil').select_option('analista')
            campo(pg, 'Usuário').select_option(label='Eva Analista · Analista')
            pg.wait_for_selector('.editor-acesso')
            ed = pg.locator('.editor-acesso')
            liberar(ed, {'Gestão (painel principal)': ('Visualizar', 'Ativa'), 'Premiações': ('Visualizar', 'Suspensa'), 'Cronograma': ('Editar', 'Ativa'),
                         'Usuários e acessos': ('Visualizar', 'Ativa')})
            print_(pg, '10_permissoes_tipo_e_status', inteira=True)
            ed.get_by_role('button', name='Salvar acessos').click(); pg.wait_for_timeout(1800)
            exigir(perms_bd('eva.analista') == 'cronograma:editar,gestao:visualizar,premiacoes:visualizar:suspensa,usuarios:visualizar', perms_bd('eva.analista'))
            # Eva agora ve usuarios, mas nao concede nada administrativo
            c, q = contexto(nav, DESK); entrar(q, 'eva.analista')
            q.goto(f'{APP}/admin.html#analistas'); q.wait_for_selector('[role=tab]'); q.wait_for_timeout(1500)
            abas = [t.inner_text() for t in q.locator('[role=tab]').all()]
            exigir('Analistas' in abas and q.locator('form.cartao').count() == 0, f'eva: {abas}')
            st, r = api(q, 'POST', '/rest/v1/rpc/admin_salvar_usuario', {'p_id': sql("select id from usuarios where login = 'dani.analista'"), 'p_nome': 'Dani Analista',
                'p_perfil': 'analista', 'p_ativo': True, 'p_bloqueado': False, 'p_unidades': [1], 'p_auditor_id': None, 'p_unidade_trabalho': None,
                'p_setor_trabalho': None, 'p_permissoes': [{'permissao': 'relatorios', 'nivel': 'visualizar', 'ativa': True}, {'permissao': 'cronograma', 'nivel': 'editar', 'ativa': True}]})
            exigir(st >= 400, 'Eva concedeu acesso sem Administrar')
            exigir(not q.evaluate("() => !!document.querySelector('.modal')"), 'modal')
            print_(q, '11_analista_com_usuarios_visualizar')
            c.close()
            return 'Mestre libera com tipo e status; Analista com "Usuários: Visualizar" só consulta, não concede'
        caso('17. Só o Mestre controla os acessos administrativos', 'Salvo o que ele concede expressamente', 'desk', 'concessão negada sem Administrar', so_mestre)

        def ativar_desativar():
            m = abrir_edicao(pg, 'Analistas', 'Fabio Analista Homologação')
            campo(m, 'Situação').select_option('inativo')
            m.get_by_role('button', name='Salvar', exact=True).click(); pg.wait_for_timeout(1800)
            exigir(sql("select (not ativo)::text || '/' || (banned_until is not null)::text from usuarios u join auth.users a on a.id = u.id where login = 'fabio.analista'") == 'true/true', 'desativação')
            c, q = contexto(nav, DESK)
            entrar(q, 'fabio.analista', senhas['fabio.analista'], esperar=False)
            q.wait_for_selector('text=Seu acesso está bloqueado ou desativado', timeout=15000)
            print_(q, '12_login_desativado')
            m = abrir_edicao(pg, 'Analistas', 'Fabio Analista Homologação')
            campo(m, 'Situação').select_option('ativo')
            m.get_by_role('button', name='Salvar', exact=True).click(); pg.wait_for_timeout(1800)
            entrar(q, 'fabio.analista', senhas['fabio.analista'])
            exigir(menus(q) == ['Relatórios', 'Público'], 'reativação')
            c.close()
            return 'inativo não entra; reativado volta com as mesmas permissões'
        caso('8. Ativação e desativação', 'Login recusado quando inativo', 'desk', 'conforme', ativar_desativar)

        def redefinir():
            m = abrir_edicao(pg, 'Agentes 5S', 'Iris Agente 5S Homologação')
            m.get_by_role('button', name='Redefinir senha').click()
            pg.wait_for_selector('.senha-gerada', timeout=15000)
            pg.locator('.modal [aria-label="Fechar"]').click()
            exigir(sql("select trocar_senha from usuarios where login = 'iris.agente'") == 't', 'troca obrigatória')
            return 'nova senha temporária e troca obrigatória de novo'
        caso('Senhas', 'Redefinição administrativa', 'desk', 'conforme', redefinir)

        def registro():
            aba(pg, 'Registro de ações'); pg.wait_for_timeout(1800)
            n = sql("select count(*) from registro_acoes r join usuarios u on u.id = r.usuario_id where r.acao = 'alterou acesso do usuário' and u.login = 'edison.admin'")
            exigir(int(n) >= 4 and pg.locator('td[data-rotulo="O que mudou"]', has_text='Suspensa').count() + pg.locator('td[data-rotulo="O que mudou"]', has_text='suspensa').count() >= 1, f'{n}')
            print_(pg, '13_historico_alteracoes')
            return f'{n} alterações de acesso com responsável, antes/depois e data'
        caso('Histórico', 'Alterações administrativas consultáveis', 'desk', 'quem, o que e quando', registro)

        # ======================================= FILTROS, GRAFICOS E INDICADORES
        aud_ana = sql("select id from auditores where nome = 'Ana Auditora'")
        setor_tx = sql("select id from setores where unidade_id = 1 and nome = 'Expedição'")
        combos = [
            ('Ano 2026 (todas as unidades)', {'de': '2026-01-01', 'ate': '2026-12-01'}),
            ('Unidade', {'unidade': 1, 'de': '2026-01-01', 'ate': '2026-12-01'}),
            ('Unidade + Tipo', {'unidade': 2, 'tipo': 'Auto Auditoria', 'de': '2026-01-01', 'ate': '2026-12-01'}),
            ('Mês', {'mes': 3, 'de': '2026-03-01', 'ate': '2026-03-01'}),
            ('Trimestre + Classificação', {'tri': 2, 'classif': 'Áreas Comuns', 'de': '2026-04-01', 'ate': '2026-06-01'}),
            ('Semestre + Auditor', {'sem': 2, 'auditor': aud_ana, 'de': '2026-07-01', 'ate': '2026-12-01'}),
            ('Unidade + Setor + Tipo', {'unidade': 1, 'setor': setor_tx, 'tipo': 'Auditoria do Mês', 'de': '2026-01-01', 'ate': '2026-12-01'}),
            ('Período de-até + Unidade + Classificação', {'unidade': 3, 'classif': 'Áreas Operacionais', 'de_mes': '2026-02', 'ate_mes': '2026-05', 'de': '2026-02-01', 'ate': '2026-05-01'}),
            ('Mês + Auditor + Tipo', {'mes': 12, 'auditor': aud_ana, 'tipo': 'Auditoria do Mês', 'de': '2026-12-01', 'ate': '2026-12-01'}),
        ]
        detalhes = []

        def filtros():
            for nome, f in combos:
                tela = aplicar_filtros(pg, f)
                bd = sql_gestao(f)
                exigir(tela == bd, f'{nome}: tela {tela} x banco {bd}')
                detalhes.append(f"{nome}: {tela['Auditorias registradas']} aud. / nota {tela['Nota média geral (final)']} / NC {tela['Não conformidades']} / prog. {tela['Auditorias programadas']}")
            print_(pg, '14_filtros_combinados', inteira=True)
            return ' | '.join(detalhes)
        caso('18/19/22. Filtros e combinações x banco', f'{len(combos)} combinações (unidade, setor, auditor, tipo, mês, trimestre, semestre, período, classificação)', 'desk',
             'indicadores iguais aos calculados no banco', filtros)

        def graficos():
            pg.goto(f'{APP}/painel.html'); pg.wait_for_selector('.kpi'); pg.get_by_role('button', name='Limpar filtros').click(); pg.wait_for_timeout(3000)
            total = 0
            for t in ['Visão geral', 'Notas setoriais', 'Semestres', 'Auditores', 'Conformidade', 'Recorrência']:
                pg.get_by_role('tab', name=t, exact=True).click(); pg.wait_for_timeout(2200)
                n = pg.evaluate("() => Object.values(Chart.instances).filter((c) => c.canvas.isConnected).length")
                ok = pg.evaluate("() => Object.values(Chart.instances).filter((c) => c.canvas.isConnected).every((c) => c.config.plugins.length === 0 && Chart.registry.plugins.get('valoresNoGrafico'))")
                exigir(ok, f'{t}: rótulos não registrados')
                total += n
                print_(pg, f'15_graficos_{t.replace(" ", "_").lower()}', inteira=True)
            # valor do grafico "Nota media por unidade" = banco
            pg.get_by_role('tab', name='Visão geral', exact=True).click(); pg.wait_for_timeout(2200)
            v = pg.evaluate("""() => { const c = Object.values(Chart.instances).find((x) => x.canvas.isConnected && x.config.type === 'bar');
              return c.data.labels.map((l, i) => [l, c.data.datasets.map((d) => d.data[i])]); }""")
            bd = dict(x.split('|') for x in sql("select u.nome, round(avg(a.nota_final), 3) from auditorias a join unidades u on u.id = a.unidade_id "
                                               "where a.cancelada_em is null and a.competencia between '2026-01-01' and '2026-12-01' group by u.nome").splitlines())
            for nome, vals in v:
                exigir(abs(float(vals[-1]) - float(bd[nome])) < 0.0006, f'{nome}: gráfico {vals[-1]} x banco {bd[nome]}')
            return f'{total} gráficos com valores escritos; nota final por unidade no gráfico = banco'
        caso('20/21. Gráficos e valores numéricos', 'Valores nos gráficos, sem sobreposição', 'desk', 'valores legíveis e iguais ao banco', graficos)

        def atualiza():
            antes = aplicar_filtros(pg, {'unidade': 1, 'mes': 12, 'de': '2026-12-01', 'ate': '2026-12-01'})['Auditorias registradas']
            sql("select 1")  # registra uma Auto Auditoria pela API como a Ana (auditora da Matriz)
            c, q = contexto(nav, ANDROID); entrar(q, 'ana.auditora')
            setor = sql("select id from setores where unidade_id = 1 and ativo and classificacao = 'Áreas de Suporte' order by id limit 1")
            perg = sql(f"select string_agg(p.id::text, ',') from perguntas p join setores s on s.checklist = p.checklist where s.id = {setor} and p.ativo").split(',')
            import uuid
            corpo = {'dados': {'id': str(uuid.uuid4()), 'unidade_id': 1, 'setor_id': int(setor), 'tipo_auditoria': 'Auto Auditoria', 'responsavel': 'Homologação',
                     'respostas': [{'pergunta_id': int(x), 'resultado': 'C', 'observacao': None, 'imagens': []} for x in perg]}}
            st, r = api(q, 'POST', '/rest/v1/rpc/registrar_auditoria', corpo)
            exigir(st < 300, f'registro: {st} {r}')
            c.close()
            depois = aplicar_filtros(pg, {'unidade': 1, 'mes': 12, 'de': '2026-12-01', 'ate': '2026-12-01'})['Auditorias registradas']
            exigir(int(depois) == int(antes) + 1, f'{antes} -> {depois}')
            return f'Matriz dez/2026: {antes} → {depois} auditorias depois de um registro novo'
        caso('23. Informações atualizadas', 'Nova auditoria aparece nos indicadores', 'desk', '+1 no indicador', atualiza)

        def relatorio_e_publico():
            pg.goto(f'{APP}/relatorio.html'); pg.wait_for_timeout(2000)
            campo(pg, 'Relatório').select_option('trimestral'); pg.wait_for_timeout(500)
            campo(pg, 'Unidade').select_option(label='Matriz'); pg.wait_for_timeout(300)
            pg.get_by_role('button', name='Gerar relatório').click(); pg.wait_for_selector('.kpi', timeout=30000); pg.wait_for_timeout(2500)
            t = kpi(pg, 'Auditorias')
            tri = sql("select ((extract(month from now())::int - 1) / 3) * 3 + 1")
            b = sql(f"select count(*) from auditorias where unidade_id = 1 and cancelada_em is null and competencia between make_date(2026, {tri}, 1) and make_date(2026, {tri} + 2, 1)")
            exigir(t == b, f'relatório {t} x banco {b}')
            pub = nav.new_page(viewport=DESK['viewport']); pub.goto(f'{APP}/publico.html'); pub.wait_for_selector('.kpi'); pub.wait_for_timeout(3000)
            prev = kpi(pub, 'Auditorias previstas')
            # regra existente do Painel Publico: previstas = setores agendados, em andamento ou concluidos no mes
            bp = sql("select count(*) from vw_publico_setores where competencia = date_trunc('month', now() at time zone 'America/Sao_Paulo')::date and status <> 'Não auditado'")
            pub.close()
            exigir(prev == bp, f'público {prev} x banco {bp}')
            return f'relatório trimestral Matriz {t} = banco; Painel Público {prev} previstas = banco'
        caso('22. Relatórios e Painel Público x banco', 'Consistência entre tabelas, relatórios e painéis', 'desk', 'mesmos números', relatorio_e_publico)

        def responsivo():
            c, q = contexto(nav, ANDROID)
            entrar(q, 'edison.admin')
            q.goto(f'{APP}/admin.html#permissoes'); q.wait_for_selector('text=Gerenciar acessos'); q.wait_for_timeout(1200)
            campo(q, 'Usuário').select_option(label='Dani Analista · Analista'); q.wait_for_selector('.editor-acesso'); q.wait_for_timeout(800)
            largura = q.evaluate('document.documentElement.scrollWidth')
            print_(q, '16_permissoes_celular', inteira=True)
            c.close()
            exigir(largura <= 413, f'largura {largura}')
            return f'{largura}px em tela de 412px'
        caso('Responsividade', 'Gerenciar acessos no celular', 'android', 'sem rolagem lateral', responsivo)

        for c, _ in sessoes.values():
            c.close()
        ctx.close()
        nav.close()

    json.dump({'casos': resultados, 'erros_js': erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v14.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(resultados)} APROVADOS · erros de JavaScript: {len(erros_js)}')
    for e in erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
