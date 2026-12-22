#!/usr/bin/env python3
"""
HOMOLOGACAO DE PONTA A PONTA - Auditorias 5S
Roda o app de producao (build) contra a replica local do Supabase (banco
real com migrations, RLS, funcoes, fotos e login). Nada e simulado nas
respostas: cada tela le e grava no banco.

Uso: bash testes/homologacao/iniciar.sh && python3 testes/homologacao/homologacao.py
Saidas: PRINTS_HOMOLOGACAO/{desktop,mobile}/*.png e testes/homologacao/resultados.json
"""
import json, os, re, subprocess, sys, time, datetime, unicodedata
from playwright.sync_api import sync_playwright, expect

RAIZ = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
APP = 'http://127.0.0.1:8080'
PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO')
FOTOS = sorted(os.path.join('/tmp/fotos_homolog', f) for f in os.listdir('/tmp/fotos_homolog'))
DB = ['psql', '-h', '/tmp', '-p', '5435', '-U', 'postgres', '-d', 'homolog', '-At', '-c']
HOJE = datetime.date.today().isoformat()
COMP = HOJE[:8] + '01'
DESK = {'viewport': {'width': 1366, 'height': 768}}
ANDROID = {'viewport': {'width': 412, 'height': 915}, 'device_scale_factor': 2.625, 'is_mobile': True, 'has_touch': True,
           'user_agent': 'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'}
IPHONE = {'viewport': {'width': 390, 'height': 844}, 'device_scale_factor': 3, 'is_mobile': True, 'has_touch': True,
          'user_agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1'}
AMB = {'desk': 'Desktop · Chrome 1366×768', 'android': 'Celular Android (emulação Pixel 7, toque) · Chrome', 'iphone': 'Tela de iPhone (emulação 390×844, toque) · motor Chromium'}

resultados = []
erros_js = []
cred = {'edison.admin': 'Homologa2026'}


def sql(q):
    return subprocess.run(DB + [q], capture_output=True, text=True, check=True).stdout.strip()


class Falha(str):
    pass


def falha(msg):
    return Falha(msg)


def caso(modulo, func, amb, esperado, fn):
    try:
        obtido = fn()
        ok = obtido is not False and not isinstance(obtido, Falha)
        texto = 'conforme o esperado' if obtido in (None, True) else str(obtido)
        resultados.append(dict(modulo=modulo, funcionalidade=func, ambiente=AMB.get(amb, amb), esperado=esperado, obtido=texto,
                               status='APROVADO' if ok else 'REPROVADO', erros='' if ok else texto, correcoes='', data=HOJE))
        print(f"{'APROVADO ' if ok else 'REPROVADO'} [{amb}] {modulo} | {func} | {texto[:110]}")
    except Exception as e:  # noqa
        import traceback
        linha = [f for f in traceback.extract_tb(e.__traceback__) if f.filename.endswith('homologacao.py')][-1]
        msg = (str(e).split('\n')[0][:300] + f' (linha {linha.lineno}: {linha.line.strip()[:90]})')
        resultados.append(dict(modulo=modulo, funcionalidade=func, ambiente=AMB.get(amb, amb), esperado=esperado, obtido=f'falhou: {msg}',
                               status='REPROVADO', erros=msg, correcoes='', data=HOJE))
        print(f'REPROVADO [{amb}] {modulo} | {func} | {msg}')


def nao_testado(modulo, func, amb, esperado, motivo):
    resultados.append(dict(modulo=modulo, funcionalidade=func, ambiente=amb, esperado=esperado, obtido=motivo, status='NÃO TESTADO',
                           erros='', correcoes='', data=HOJE))


def shot(pg, nome, pasta, full=False):
    os.makedirs(os.path.join(PRINTS, pasta), exist_ok=True)
    pg.wait_for_timeout(350)
    pg.screenshot(path=os.path.join(PRINTS, pasta, f'{nome}.png'), full_page=full)


def sem_estouro(pg):
    """Nada cortado: a pagina nao rola de lado e menu/abas nao escondem itens."""
    w = pg.evaluate('() => [document.documentElement.scrollWidth, window.innerWidth]')
    if w[0] > w[1] + 1:
        return falha(f'pagina mais larga que a tela: {w[0]}px > {w[1]}px')
    escondidos = pg.evaluate("() => [...document.querySelectorAll('.cabecalho nav, .abas')].filter(e => e.scrollWidth > e.clientWidth + 1).map(e => e.className || e.tagName)")
    return True if not escondidos else falha(f'itens escondidos na rolagem lateral: {escondidos}')


def novo(nav, perfil_ctx, amb):
    ctx = nav.new_context(**perfil_ctx, accept_downloads=True, locale='pt-BR', timezone_id='America/Sao_Paulo')
    pg = ctx.new_page()
    pg.on('pageerror', lambda e: erros_js.append(f'{amb}: {e}'))
    pg.on('dialog', lambda d: d.accept(RESPOSTA['v']) if d.type == 'prompt' else d.accept())
    return ctx, pg


RESPOSTA = {'v': ''}


def responder_prompt(pg, texto):
    RESPOSTA['v'] = texto


def entrar(pg, login, senha, teclado=False):
    pg.goto(f'{APP}/index.html')
    pg.wait_for_selector('.tela-login')
    if teclado:
        pg.get_by_label('Usuário').focus()
        pg.keyboard.type(login)
        pg.keyboard.press('Tab')
        pg.keyboard.type(senha)
        pg.keyboard.press('Enter')
    else:
        pg.get_by_label('Usuário').fill(login)
        pg.get_by_label('Senha').fill(senha)
        pg.get_by_role('button', name='Entrar', exact=True).click()
    pg.wait_for_selector('.tela-login', state='detached', timeout=15000)


def aba(pg, nome):
    pg.get_by_role('tab', name=nome, exact=True).click()
    pg.wait_for_timeout(700)


# v1.4: o perfil antigo vira tipo + permissoes individuais com tipo de acesso (mesmas funcoes de antes)
PERFIS_V14 = {
    'Auditor': ('auditor', 'Auditores', {'Gestão (painel principal)': 'Visualizar', 'Relatórios': 'Visualizar', 'Auditorias': 'Cadastrar'}),
    'Administrador da unidade': ('analista', 'Analistas', {'Gestão (painel principal)': 'Visualizar', 'Relatórios': 'Visualizar', 'Premiações': 'Administrar',
                                 'Auditorias': 'Excluir', 'Cronograma': 'Editar', 'Fechamento do mês': 'Editar', 'Áreas Padrinho': 'Editar',
                                 'Setores, áreas comuns e parâmetros': 'Editar', 'Auditores do cronograma': 'Editar'}),
    'Leitor': ('analista', 'Analistas', {'Gestão (painel principal)': 'Visualizar', 'Relatórios': 'Visualizar', 'Premiações': 'Visualizar', 'Auditorias': 'Consultar'}),
    'Consulta': ('analista', 'Analistas', {'Gestão (painel principal)': 'Visualizar'}),
}


def campo_x(escopo, nome):
    x = f'//label[normalize-space(text()[1])="{nome}"]'
    return escopo.locator(f'xpath=.{x}/select | .{x}/input').first


def criar_usuario(pg, nome, login, perfil, unidades, auditor='novo'):
    tipo, area, perms = PERFIS_V14[perfil]
    aba(pg, area)
    form = pg.locator('form.cartao').first
    campo_x(form, 'Nome completo').fill(nome)
    campo_x(form, 'Login (nome + número do crachá)').fill(login)
    if tipo == 'auditor':
        campo_x(form, 'Auditor do cronograma').select_option(value=auditor)
        campo_x(form, 'Unidade de trabalho').select_option(label=unidades[0]); pg.wait_for_timeout(300)
        campo_x(form, 'Setor de trabalho').select_option(index=1)
    for lab in form.locator('.checks label').all():
        if perfil == 'Consulta' or lab.inner_text().strip() in unidades:
            lab.locator('input').check()
    for linha in form.locator('.permissao-linha').all():
        cb = linha.locator('input[type=checkbox]')
        nomef = cb.get_attribute('aria-label').replace('Liberar ', '')
        if nomef in perms:
            cb.check()
            linha.locator('select').first.select_option(label=perms[nomef])
    form.get_by_role('button', name=re.compile('^Cadastrar')).click()
    pg.wait_for_selector('.senha-gerada', timeout=15000)
    senha = pg.locator('.senha-gerada').inner_text().strip()
    return senha


def fechar_modal(pg):
    pg.locator('.modal [aria-label="Fechar"]').click()
    pg.wait_for_timeout(300)


def responder_auditoria(pg, nc_itens=(), fotos_galeria=None, foto_camera=None, obs_texto='Material fora do lugar e sem identificação'):
    pg.wait_for_selector('.pergunta')
    cards = pg.locator('.pergunta')
    n = cards.count()
    for i in range(n):
        alvo = 'Não conforme' if i in nc_itens else 'Conforme'
        cards.nth(i).get_by_role('button', name=alvo, exact=True).click()
        if i in nc_itens:
            cards.nth(i).locator('textarea').fill(obs_texto)
    if fotos_galeria:
        idx, arqs = fotos_galeria
        cards.nth(idx).locator('input[type=file][multiple]').set_input_files(arqs)
        cards.nth(idx).locator('.foto-miniatura').nth(len(arqs) - 1).wait_for(timeout=20000)
    if foto_camera:
        idx, arq = foto_camera
        cards.nth(idx).locator('input[capture]').set_input_files(arq)
        cards.nth(idx).locator('.foto-miniatura').first.wait_for(timeout=20000)
    return n


def finalizar(pg):
    pg.get_by_role('button', name='Finalizar auditoria').click()
    pg.wait_for_selector('.nota-grande', timeout=60000)
    return pg.locator('.nota-grande').inner_text().strip()


def num(txt):
    return float(txt.replace('.', '').replace(',', '.'))


def main():
    os.makedirs(PRINTS, exist_ok=True)
    with sync_playwright() as p:
        nav = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])

        # =============================================================
        # A. ADMINISTRADOR GERAL - desktop
        # =============================================================
        ctx, pg = novo(nav, DESK, 'desk')
        caso('Autenticação', 'Senha errada é recusada', 'desk', 'mensagem de usuário ou senha incorretos, sem entrar', lambda: (
            pg.goto(f'{APP}/index.html'), pg.wait_for_selector('.tela-login'), shot(pg, '01-login', 'desktop'),
            pg.get_by_label('Usuário').fill('edison.admin'), pg.get_by_label('Senha').fill('errada123'),
            pg.get_by_role('button', name='Entrar', exact=True).click(),
            pg.wait_for_selector('text=Usuário ou senha incorretos'), True)[-1])
        t0 = time.time()
        caso('Autenticação', 'Login do administrador geral só com teclado (Tab/Enter)', 'desk', 'entra no aplicativo', lambda: (entrar(pg, 'edison.admin', cred['edison.admin'], teclado=True), True)[-1])
        caso('Navegação', 'Página inicial carrega rápido', 'desk', 'até 3 s após o login', lambda: (
            pg.wait_for_selector('text=Selecione a unidade'), shot(pg, '02-pagina-inicial', 'desktop'),
            f'{time.time() - t0:.1f} s' if time.time() - t0 < 3 else False)[-1])

        # ---- Cadastros
        pg.goto(f'{APP}/admin.html'); pg.wait_for_selector('[role=tab]')
        def cad_unidade():
            aba(pg, 'Unidades')
            pg.get_by_label('Código').fill('HML')
            pg.get_by_label('Nome', exact=True).fill('Unidade Homologação')
            pg.get_by_role('button', name='Cadastrar').click()
            pg.wait_for_selector('td:has-text("Unidade Homologação")')
            responder_prompt(pg, 'Unidade de Homologação')
            pg.locator('tr', has_text='HML').get_by_role('button', name='Renomear').click()
            pg.wait_for_selector('td:has-text("Unidade de Homologação")')
            shot(pg, '05-cadastro-unidades', 'desktop')
            assert sql("select count(*) from unidades where codigo = 'HML' and nome = 'Unidade de Homologação'") == '1'
            assert sql("select count(*) from parametros_penalizacao p join unidades u on u.id = p.unidade_id where u.codigo = 'HML' and p.ativo") == '1'
            return 'unidade criada, renomeada e com regra padrão de penalização'
        caso('Cadastros', 'Inclusão e edição de unidade', 'desk', 'gravada no banco, com regra de penalização padrão', cad_unidade)
        hml = int(sql("select id from unidades where codigo = 'HML'"))
        cred['hml_id'] = hml

        def cad_setores():
            pg.reload(); pg.wait_for_selector('[role=tab]')
            aba(pg, 'Setores')
            pg.get_by_label('Unidade').select_option(label='Unidade de Homologação')
            setores = [('Banheiro HML 1', 'Áreas Comuns', 'Banheiros e Vestiários'), ('Banheiro HML 2', 'Áreas Comuns', 'Banheiros e Vestiários'),
                       ('Produção HML', 'Áreas Operacionais', 'Áreas Produtivas'), ('Escritório HML', 'Áreas de Suporte', 'Áreas Administrativas'),
                       ('Almoxarifado HML', 'Áreas Operacionais', 'Armazenagem e Logística'), ('Depósito HML', 'Áreas Operacionais', 'Armazenagem e Logística')]
            for nome, cl, ck in setores:
                pg.get_by_role('button', name='+ Novo setor').click()
                m = pg.locator('.modal')
                m.get_by_label('Nome', exact=True).fill(nome)
                m.get_by_label('Classificação da área').select_option(cl)
                m.get_by_label('Checklist').select_option(label=ck)
                m.get_by_label('Responsável padrão').fill('Responsável ' + nome.split()[0])
                m.get_by_role('button', name='Salvar').click()
                pg.wait_for_selector(f'td:has-text("{nome}")')
            # desativacao
            pg.locator('tr', has_text='Depósito HML').get_by_role('button', name='Editar').click()
            pg.locator('.modal').get_by_label('Setor ativo').uncheck()
            pg.locator('.modal').get_by_role('button', name='Salvar').click()
            pg.wait_for_timeout(800)
            shot(pg, '06-cadastro-setores', 'desktop')
            assert sql(f"select count(*) from setores where unidade_id = {hml}") == '6'
            assert sql(f"select ativo from setores where nome = 'Depósito HML'") == 'f'
            return '6 setores incluídos; Depósito HML desativado'
        caso('Cadastros', 'Inclusão, edição e desativação de setores', 'desk', 'gravados no banco; desativado continua no histórico', cad_setores)

        def areas_comuns():
            aba(pg, 'Áreas comuns')
            pg.get_by_label('Unidade').select_option(label='Unidade de Homologação')
            pg.wait_for_selector('td:has-text("Banheiro HML 2")')
            shot(pg, '06b-areas-comuns', 'desktop')
            return sql(f"select count(*) from areas_comuns where unidade_id = {hml} and ativo") == '2' or falha('áreas comuns não sincronizadas')
        caso('Cadastros', 'Áreas comuns criadas automaticamente pela classificação', 'desk', '2 áreas comuns na unidade', areas_comuns)

        def usuarios():
            cred['ana_login'] = 'ana1234'; cred['ana_senha'] = criar_usuario(pg, 'Ana Auditora', 'ana1234', 'Auditor', ['Unidade de Homologação', 'Matriz']); fechar_modal(pg)
            cred['carlos_login'] = 'carlos5678'; cred['carlos_senha'] = criar_usuario(pg, 'Carlos Administrador HML', 'carlos5678', 'Administrador da unidade', ['Unidade de Homologação'], ''); fechar_modal(pg)
            cred['lia_login'] = 'lia9012'; cred['lia_senha'] = criar_usuario(pg, 'Lia Responsável da Área', 'lia9012', 'Leitor', ['Unidade de Homologação'], ''); fechar_modal(pg)
            cred['pedro_login'] = 'pedro3456'; cred['pedro_senha'] = criar_usuario(pg, 'Pedro Auditor Fabril', 'pedro3456', 'Auditor', ['Unidade Fabril']); fechar_modal(pg)
            cred['consulta_login'] = 'consulta.geral'; cred['consulta_senha'] = criar_usuario(pg, 'Consulta Geral', 'consulta.geral', 'Consulta', [], ''); fechar_modal(pg)
            aba(pg, 'Auditores')
            pg.wait_for_selector('td:has-text("Pedro Auditor Fabril")')
            shot(pg, '08-cadastro-usuarios', 'desktop', full=True)
            n = sql("select count(*) from usuarios where login in ('ana1234','carlos5678','lia9012','pedro3456','consulta.geral') and trocar_senha")
            return f'{n} usuários criados pela função de servidor, com senha temporária' if n == '5' else False
        caso('Cadastros', 'Inclusão de usuários (5 perfis) pela função de servidor', 'desk', 'usuários criados, senha temporária exibida uma vez', usuarios)

        def auditores():
            aba(pg, 'Auditores do cronograma')
            pg.get_by_label('Nome completo').fill('Bruno Auditor Reserva')
            pg.locator('.checks label', has_text='Unidade de Homologação').locator('input').check()
            pg.get_by_role('button', name='Cadastrar').click()
            pg.wait_for_selector('td:has-text("Bruno Auditor Reserva")')
            pg.locator('tr', has_text='Ana Auditora').get_by_role('button', name='Editar').click()
            pg.wait_for_selector('.modal .checks input:checked')
            pg.wait_for_timeout(300)
            marcadas = pg.locator('.modal .checks').first.locator('input:checked').count()
            assert marcadas == 2, f'{marcadas} unidade(s) da Ana marcadas na edição'
            fechar_modal(pg)
            shot(pg, '07-cadastro-auditores', 'desktop')
            return sql(f"select count(*) from auditores_unidades au join auditores a on a.id = au.auditor_id where a.nome in ('Ana Auditora','Bruno Auditor Reserva') and au.unidade_id = {hml}") == '2' or False
        caso('Cadastros', 'Inclusão de auditores com unidades autorizadas', 'desk', 'auditor gravado com as unidades', auditores)

        caso('Cadastros', 'Formulários e filtros atualizados com a unidade nova', 'desk', 'unidade nova disponível nos filtros sem mexer em código', lambda: (
            pg.goto(f'{APP}/painel.html'), pg.wait_for_selector('.kpi'),
            pg.locator('select').first.locator('option', has_text='Unidade de Homologação').count() == 1 or falha('unidade ausente no filtro da Gestão'))[-1])

        # ---- Cronograma
        pg.goto(f'{APP}/admin.html'); pg.wait_for_selector('[role=tab]')
        def cronograma():
            aba(pg, 'Cronograma')
            pg.get_by_label('Unidade').select_option(label='Unidade de Homologação')
            pg.wait_for_selector('button:has-text("Programar")')
            pg.get_by_role('button', name=re.compile('Programar .* sem agenda')).click()
            m = pg.locator('.modal')
            m.get_by_label('Dia programado').fill('28')
            m.locator('label', has_text='Repetir o auditor').locator('select').select_option('padrao')
            m.get_by_label('Auditor padrão').select_option(label='Ana Auditora')
            m.get_by_role('button', name='Programar').click()
            pg.wait_for_selector('td:has-text("Ana Auditora")')
            n = sql(f"select count(*) from cronograma where unidade_id = {hml} and status <> 'cancelada'")
            # troca de auditor (Almoxarifado -> Bruno), reagendamento (Escritorio) e cancelamento (Almoxarifado)
            pg.locator('tr', has_text='Almoxarifado HML').get_by_role('button', name='Alterar').click()
            pg.locator('.modal').get_by_label('Auditor responsável').select_option(label='Bruno Auditor Reserva')
            pg.locator('.modal').get_by_role('button', name='Salvar').click(); pg.wait_for_timeout(900)
            pg.locator('tr', has_text='Escritório HML').get_by_role('button', name='Alterar').click()
            pg.locator('.modal').get_by_label('Data programada').fill(HOJE[:8] + '27')
            pg.locator('.modal').get_by_role('button', name='Salvar').click(); pg.wait_for_timeout(900)
            responder_prompt(pg, 'Setor em reforma (homologação)')
            pg.locator('tr', has_text='Almoxarifado HML').get_by_role('button', name='Alterar').click()
            pg.locator('.modal').get_by_role('button', name='Cancelar agendamento').click(); pg.wait_for_timeout(900)
            shot(pg, '09-cronograma', 'desktop', full=True)
            r = sql(f"select string_agg(s.nome || ':' || c.status || ':' || a.nome || ':' || c.reagendamentos, ' | ' order by s.nome) from cronograma c join setores s on s.id = c.setor_id join auditores a on a.id = c.auditor_id where c.unidade_id = {hml}")
            assert 'Almoxarifado HML:cancelada:Bruno Auditor Reserva' in r and 'Escritório HML:agendada:Ana Auditora:1' in r, r
            return f'{n} agendamentos criados; auditor trocado, 1 reagendado, 1 cancelado'
        caso('Cronograma', 'Criar, trocar auditor, reagendar e cancelar', 'desk', 'gravado no banco com histórico de reagendamento', cronograma)

        # ---- Painel publico ANTES das auditorias (para ver a atualizacao automatica)
        ctxp, pub = novo(nav, DESK, 'desk')
        pub.goto(f'{APP}/publico.html'); pub.wait_for_selector('.kpi')
        pub.get_by_label('Unidade').select_option(label='Unidade de Homologação'); pub.wait_for_timeout(600)
        pendentes_antes = pub.locator('td[data-rotulo=Status]', has_text='Agendado').count()

        # =============================================================
        # B. AUDITORA (Ana) - desktop: 1o acesso, agenda, auditorias com fotos
        # =============================================================
        ctxa, an = novo(nav, DESK, 'desk')
        def primeiro_acesso():
            entrar(an, cred['ana_login'], cred['ana_senha'])
            an.wait_for_selector('text=crie a sua senha')
            shot(an, '01b-primeiro-acesso-troca-senha', 'desktop')
            an.get_by_label('Nova senha', exact=True).fill('AnaHml2026x'); an.get_by_label('Repita a nova senha').fill('AnaHml2026x')
            an.get_by_role('button', name='Salvar senha e entrar').click()
            an.wait_for_selector('text=Minhas auditorias programadas')   # v1.3: auditor abre nas auditorias dele
            cred['ana_senha'] = 'AnaHml2026x'
            return sql("select trocar_senha from usuarios where login = 'ana1234'") == 'f' or False
        caso('Autenticação', 'Primeiro acesso com troca obrigatória da senha temporária', 'desk', 'nova senha gravada (hash) e acesso liberado', primeiro_acesso)
        def senha_hash():
            h = sql("select encrypted_password from auth.users where email like 'ana1234@%'")
            return 'hash bcrypt ($2…), sem a senha em texto' if h.startswith('$2') and 'AnaHml2026x' not in h else falha(f'formato inesperado: {h[:8]}')
        caso('Segurança', 'Senha não é armazenada em texto aberto', 'desk', 'apenas hash bcrypt no provedor de login', senha_hash)

        def agenda():
            an.wait_for_selector('.item-agenda')
            shot(an, '02b-agenda-do-auditor', 'desktop')
            return f"{an.locator('.item-agenda').count()} itens na agenda" if an.locator('.item-agenda').count() >= 4 else False
        caso('Cronograma', 'Agenda do auditor mostra os agendamentos do mês', 'desk', 'agendamentos de Ana visíveis', agenda)

        def auditoria_b1():
            an.locator('.item-agenda', has_text='Banheiro HML 1').click()
            n = responder_auditoria(an, nc_itens=range(0, 7), fotos_galeria=(0, FOTOS[:3]), foto_camera=(1, FOTOS[3]))
            an.locator('.pergunta').first.scroll_into_view_if_needed()
            shot(an, '10-formulario-auditoria', 'desktop')
            an.locator('.pergunta').nth(0).locator('.foto-miniatura').first.scroll_into_view_if_needed()
            shot(an, '11-registro-fotografico', 'desktop')
            assert an.locator('select[aria-label="Tipo de auditoria"]').is_disabled() or an.locator('select[aria-label="Tipo de auditoria"]').input_value() == 'Auditoria do Mês'
            # recarregar a pagina no meio da auditoria: nada se perde
            an.reload(); an.wait_for_selector('.item-agenda')
            an.locator('.item-agenda', has_text='Banheiro HML 1').click()
            an.locator('.foto-miniatura').nth(3).wait_for(timeout=15000)
            nota = finalizar(an)
            shot(an, '12-finalizacao-com-nota', 'desktop', full=True)
            esperado = round((n - 7) / n * 10, 3)
            gravado = sql("select nota || '|' || nota_final || '|' || qtd_imagens from (select a.nota, a.nota_final, (select count(*) from imagens i where i.auditoria_id = a.id) qtd_imagens from auditorias a join setores s on s.id = a.setor_id where s.nome = 'Banheiro HML 1') x")
            nb, nf, qi = gravado.split('|')
            assert abs(num(nota) - float(nf)) < 1e-9 and abs(float(nb) - esperado) < 1e-9 and qi == '4', (nota, gravado, esperado)
            return f'nota {nb} (= {n - 7}/{n} × 10), exibida {nota}, 4 fotos gravadas; rascunho sobreviveu ao recarregar'
        caso('Realização das auditorias', 'Auditoria completa com 7 não conformidades, observações e 4 fotos (galeria + câmera)', 'desk',
             'nota calculada pelo banco, igual à exibida; fotos gravadas e vinculadas', auditoria_b1)

        def auditoria_prod():
            an.get_by_role('button', name='Minhas auditorias').click()
            an.wait_for_selector('.item-agenda')
            an.locator('.item-agenda', has_text='Produção HML').click()
            responder_auditoria(an)
            nota = finalizar(an)
            pen = an.locator('dt:has-text("Penalizações") + dd').inner_text()
            assert num(nota) == 9.0 and '1 ponto' in pen, (nota, pen)
            return f'nota 10,000 → nota final {nota} (−1: Banheiro HML 1 abaixo de 8)'
        caso('Regras de pontuação', 'Penalização coletiva aplicada a outra área da mesma unidade (via tela)', 'desk', 'nota final 9,000 com penalização de 1 ponto', auditoria_prod)

        def offline():
            an.get_by_role('button', name='Minhas auditorias').click()
            an.wait_for_selector('.item-agenda')
            an.locator('.item-agenda', has_text='Banheiro HML 2').click()
            responder_auditoria(an)
            ctxa.set_offline(True)
            an.get_by_role('button', name='Finalizar auditoria').click()
            an.wait_for_selector('text=Sem conexão com a internet', timeout=8000)
            ctxa.set_offline(False)
            an.wait_for_timeout(500)
            nota = finalizar(an)
            assert num(nota) == 9.0, nota
            return 'sem conexão: aviso e nada perdido; com conexão: finalizada (10,000 → 9,000, outra área comum também é penalizada)'
        caso('Banco de dados e integrações', 'Falha de conexão no envio e nova tentativa', 'desk', 'aviso claro, respostas preservadas, envio depois', offline)

        def escritorio():
            an.get_by_role('button', name='Minhas auditorias').click()
            an.wait_for_selector('.item-agenda')
            an.locator('.item-agenda', has_text='Escritório HML').click()
            an.wait_for_selector('.pergunta')
            # navegacao por teclado nas respostas
            an.locator('.pergunta').first.get_by_role('button', name='Conforme', exact=True).focus()
            an.keyboard.press('Space')
            assert an.locator('.pergunta').first.get_by_role('button', name='Conforme', exact=True).get_attribute('aria-pressed') == 'true'
            responder_auditoria(an, nc_itens=(2,))
            nota = finalizar(an)
            return f'respostas por teclado; nota final {nota}'
        caso('Compatibilidade', 'Responder perguntas pelo teclado (Tab/Espaço)', 'desk', 'resposta marcada pelo teclado', escritorio)

        caso('Cronograma', 'Auditorias concluídas vinculadas ao cronograma (status Realizada)', 'desk', '4 agendamentos realizados e vinculados', lambda: (
            (lambda r: True if r == '4' else falha(f'{r} vinculados'))(sql(f"select count(*) from cronograma where unidade_id = {hml} and status = 'realizada' and auditoria_id is not null"))))

        def publico_auto():
            pub.evaluate("() => { Object.defineProperty(document, 'visibilityState', { value: 'visible', configurable: true }); document.dispatchEvent(new Event('visibilitychange')); }")
            pub.wait_for_timeout(1500)
            concl = pub.locator('td[data-rotulo=Status]', has_text='Concluído').count()
            return f'sem recarregar a página: {concl} setores passaram para Concluído (antes {pendentes_antes} agendados)' if concl >= 4 else False
        caso('Painel público', 'Atualização automática após conclusão das auditorias', 'desk', 'setores concluídos aparecem sem recarregar', publico_auto)
        caso('Painel público', 'Notas ocultas até a liberação do mês', 'desk', 'notas "Aguardando" enquanto não liberadas', lambda: (
            pub.locator('.kpi', has_text='Nota média').inner_text().find('Aguardando') >= 0 or falha('nota visível antes da liberação')))

        # =============================================================
        # C. Cenarios de pontuacao e seguranca pela API (mesmo caminho do app)
        # =============================================================
        caminho_cred = '/tmp/homologacao_cred.json'
        json.dump(cred, open(caminho_cred, 'w'))
        # Pedro e Lia/Carlos/Consulta trocam a senha no 1o acesso pela tela (desktop)
        for login, senha_nova in [('pedro_login', 'PedroHml2026x'), ('carlos_login', 'CarlosHml2026x'), ('lia_login', 'LiaHml2026x'), ('consulta_login', 'ConsultaHml2026x')]:
            c2, p2 = novo(nav, DESK, 'desk')
            entrar(p2, cred[login], cred[login.replace('_login', '_senha')])
            p2.get_by_label('Nova senha', exact=True).fill(senha_nova); p2.get_by_label('Repita a nova senha').fill(senha_nova)
            p2.get_by_role('button', name='Salvar senha e entrar').click(); p2.wait_for_timeout(1500)
            cred[login.replace('_login', '_senha')] = senha_nova
            c2.close()
        json.dump(cred, open(caminho_cred, 'w'))
        saida_api = os.path.join(RAIZ, 'testes/homologacao/resultados_api.json')
        r = subprocess.run(['node', 'testes/homologacao/cenarios_api.mjs', caminho_cred, saida_api], cwd=RAIZ, capture_output=True, text=True)
        print(r.stdout[-3000:], r.stderr[-2000:])
        if os.path.exists(saida_api):
            resultados.extend(json.load(open(saida_api)))

        # =============================================================
        # D. Gestao, relatorios, fechamento, painel publico, backups (admin)
        # =============================================================
        def gestao():
            pg.goto(f'{APP}/painel.html'); pg.wait_for_selector('.kpi'); pg.wait_for_timeout(1500)
            shot(pg, '16-indicadores-e-graficos', 'desktop', full=True)
            kpi = pg.locator('.kpi', has_text='Nota média').first.locator('.valor').inner_text()
            banco = sql(f"select round(avg(nota_final), 3) from auditorias where cancelada_em is null and competencia = '{COMP}' and nota_final is not null")
            for nome in ['Notas setoriais', 'Semestres', 'Auditores', 'Conformidade', 'Recorrência', 'Penalizações', 'Histórico']:
                aba(pg, nome)
                assert pg.locator('table, canvas, .vazio').count() > 0, nome
                shot(pg, '16-gestao-' + unicodedata.normalize('NFD', nome.lower()).encode('ascii', 'ignore').decode().replace(' ', '-'), 'desktop')
            assert abs(num(kpi) - float(banco)) < 0.0015, (kpi, banco)
            return f'nota média exibida {kpi} = banco {banco}; 8 análises com tabelas e gráficos'
        caso('Painel administrativo', 'Indicadores, notas setoriais, semestres, auditores, conformidade, recorrência, penalizações', 'desk',
             'números iguais aos do banco', gestao)

        def filtros_gestao():
            pg.locator('select').first.select_option(label='Unidade de Homologação')
            pg.wait_for_timeout(1500)
            aba(pg, 'Visão geral')
            kpi = pg.locator('.kpi', has_text='Auditorias').first.locator('.valor').inner_text()
            banco = sql(f"select count(*) from auditorias where unidade_id = {hml} and cancelada_em is null and competencia = '{COMP}'")
            return f'filtro unidade: {kpi} auditorias (banco {banco})' if kpi.strip() == banco else falha(f'tela {kpi} x banco {banco}')
        caso('Painel administrativo', 'Filtro por unidade', 'desk', 'quantidade igual à do banco', filtros_gestao)

        def exportar():
            aba(pg, 'Histórico')
            with pg.expect_download() as d:
                pg.get_by_role('button', name='Exportar para Excel').click()
            caminho = d.value.path()
            txt = open(caminho, encoding='utf-8-sig').read()
            return f'CSV exportado com {len(txt.splitlines()) - 1} linhas' if 'Produção HML' in txt else False
        caso('Painel administrativo', 'Relatório exportado (CSV para Excel)', 'desk', 'arquivo com as auditorias do filtro', exportar)

        def relatorios():
            pg.goto(f'{APP}/relatorio.html'); pg.wait_for_selector('button:has-text("Gerar relatório")')
            pg.get_by_label('Unidade').select_option(label='Unidade de Homologação')
            pg.get_by_role('button', name='Gerar relatório').click()
            pg.wait_for_selector('.rel-auditoria', timeout=20000); pg.wait_for_timeout(1500)
            shot(pg, '13-relatorio-mensal', 'desktop', full=True)
            fotos = pg.locator('.rel-auditoria img').count()
            assert 'Produção HML' in pg.content() and fotos >= 4, fotos
            for per, nome in [('semestral', '14-relatorio-semestral'), ('anual', '15-relatorio-anual')]:
                pg.get_by_label('Relatório').select_option(per)
                pg.get_by_role('button', name='Gerar relatório').click()
                pg.wait_for_selector('table.matriz', timeout=20000); pg.wait_for_timeout(800)
                shot(pg, nome, 'desktop', full=True)
            return f'mensal com {fotos} fotos; semestral e anual com matriz setor × mês'
        caso('Relatórios', 'Relatórios mensal (com fotos), semestral e anual', 'desk', 'gerados com os dados gravados', relatorios)

        def fechamento():
            pg.goto(f'{APP}/admin.html'); pg.wait_for_selector('[role=tab]')
            aba(pg, 'Fechamento do mês')
            pg.get_by_label('Unidade').select_option(label='Unidade de Homologação')
            pg.get_by_role('button', name='Fechar mês').first.click()
            pg.locator('.modal').get_by_role('button', name='Confirmar fechamento').click()
            pg.wait_for_selector('text=Notas liberadas')
            shot(pg, '09b-fechamento-do-mes', 'desktop')
            return sql(f"select status || '/' || resultados_publicados from competencias where unidade_id = {hml} and competencia = '{COMP}'") == 'fechada/true' or False
        caso('Cronograma', 'Fechamento do mês com liberação das notas', 'desk', 'mês fechado e notas liberadas ao público', fechamento)

        def publico_final():
            pub.reload(); pub.wait_for_selector('.kpi')
            pub.get_by_label('Unidade').select_option(label='Unidade de Homologação'); pub.wait_for_timeout(1500)
            shot(pub, '04-painel-publico', 'desktop', full=True)
            txt = pub.content()
            assert 'Ana Auditora' not in txt and 'Responsável' not in pub.locator('table').first.inner_text()
            assert pub.locator('form, input[type=text], textarea, button:has-text("Salvar")').count() == 0
            nota = pub.locator('.kpi', has_text='Nota média').inner_text()
            return f'notas liberadas ({nota.split(chr(10))[-1]}); sem nomes de pessoas; nenhum campo de edição'
        caso('Painel público', 'Consulta por unidade, andamento, notas, gráficos, somente leitura e sem dados pessoais', 'desk', 'conforme', publico_final)
        caso('Painel público', 'Acesso para todos sem login', 'desk', 'abre sem login', lambda: pub.locator('.tela-login').count() == 0 or falha('pediu login'))
        caso('Painel público', 'Setores pendentes e auditados indicados', 'desk', 'status por setor', lambda: (
            pub.locator('td[data-rotulo=Status]').count() > 0 or False))

        # ---- Backup real do ambiente de homologacao
        def backup():
            env = dict(os.environ, BACKUP_DATABASE_URL='postgresql://postgres@/homolog?host=/tmp&port=5435',
                       BACKUP_RESTAURACAO_URL='postgresql://postgres@/postgres?host=/tmp&port=5434', BACKUP_DESTINO_TIPO='pasta',
                       BACKUP_DESTINO='/tmp/homologacao-backups-servidor-empresa', BACKUP_AMBIENTE='HOMOLOGACAO', BACKUP_FOTOS_ORIGEM='supabase',
                       SUPABASE_URL='http://127.0.0.1:54321', SUPABASE_SERVICE_ROLE_KEY=json.load(open(os.path.join(RAIZ, 'testes/homologacao/.chaves.json')))['servico'])
            v = subprocess.run(['node', 'scripts/backup/executar_backup.mjs', '--verificar'], cwd=RAIZ, env=env, capture_output=True, text=True).stdout
            b = subprocess.run(['node', 'scripts/backup/executar_backup.mjs'], cwd=RAIZ, env=env, capture_output=True, text=True)
            print(b.stdout[-1500:], b.stderr[-800:])
            assert b.returncode == 0, b.stdout[-600:]
            res = sql("select resultado_validacao from historico_backups where tipo = 'teste_restauracao' and status = 'concluido' order by id desc limit 1")
            return f"agendado ({v.strip().splitlines()[0]}); concluído; restauração: {res[:160]}"
        caso('Backup e restauração', 'Execução agendada, arquivos, validação, armazenamento externo e restauração em servidor separado', 'desk',
             '.dump, .sql e .zip gerados, conferidos, restaurados com registros e fotos idênticos', backup)

        def tela_backups():
            pg.goto(f'{APP}/admin.html'); pg.wait_for_selector('[role=tab]')
            aba(pg, 'Backups')
            pg.wait_for_selector('text=Histórico de backups')
            shot(pg, '17-historico-de-backups', 'desktop', full=True)
            larg = pg.evaluate("() => [...document.querySelectorAll('.tabela-rolagem')].map(e => e.scrollWidth - e.clientWidth)")
            assert all(x <= 1 for x in larg), f'tabela do histórico mais larga que a tela ({larg})'
            pg.get_by_label('Dia do mês (1 a 28)').fill('2'); pg.get_by_label('Hora (0 a 23)').fill('4')
            pg.get_by_role('button', name='Salvar agendamento').click(); pg.wait_for_timeout(1000)
            ok = sql('select dia_do_mes || \'/\' || hora from configuracao_backup') == '2/4'
            pg.get_by_label('Dia do mês (1 a 28)').fill('1'); pg.get_by_label('Hora (0 a 23)').fill('3')
            pg.get_by_role('button', name='Salvar agendamento').click(); pg.wait_for_timeout(800)
            assert pg.locator('text=Backup do mês concluído').count() == 1
            return 'último backup, próximo backup, histórico, local dos arquivos e alteração do agendamento pelo administrador' if ok else False
        caso('Backup e restauração', 'Histórico e agendamento na tela do administrador', 'desk', 'consulta e alteração funcionando', tela_backups)

        # ---- Perfis na tela
        def perfil_auditor():
            an.goto(f'{APP}/admin.html'); an.wait_for_timeout(1500)
            return an.locator('text=Página não liberada').count() == 1 or falha('auditor acessou Admin')
        caso('Segurança', 'Auditor não acessa o Admin', 'desk', 'página bloqueada', perfil_auditor)

        def perfil_admin_local():
            c3, p3 = novo(nav, DESK, 'desk'); entrar(p3, cred['carlos_login'], cred['carlos_senha'])
            p3.goto(f'{APP}/admin.html'); p3.wait_for_selector('[role=tab]')
            abas = [t.inner_text() for t in p3.locator('[role=tab]').all()]
            unidades = p3.get_by_label('Unidade').first.locator('option').all_inner_texts()
            shot(p3, '03b-admin-da-unidade', 'desktop')
            c3.close()
            assert not any(a in abas for a in ['Unidades', 'Perguntas', 'Backups']) and unidades == ['Unidade de Homologação'], (abas, unidades)
            return f'abas: {", ".join(abas)}; unidades: {unidades}'
        caso('Segurança', 'Administrador da unidade: só suas unidades e funções permitidas', 'desk', 'sem Unidades/Perguntas/Backups; só a unidade dele', perfil_admin_local)

        def perfil_consulta():
            c3, p3 = novo(nav, DESK, 'desk'); entrar(p3, cred['consulta_login'], cred['consulta_senha'])
            p3.goto(f'{APP}/painel.html'); p3.wait_for_selector('.kpi')
            aba(p3, 'Histórico'); p3.wait_for_selector('tbody tr')
            linhas = p3.locator('tbody tr').count()
            # consulta nao abre o detalhe (onde ficam as fotos): linhas sem acao de clique
            fotos = p3.locator('tr.clicavel').count() + p3.locator('.galeria img').count()
            p3.goto(f'{APP}/admin.html'); p3.wait_for_timeout(1200)
            bloqueado = p3.locator('text=Página não liberada').count() == 1
            c3.close()
            return True if fotos == 0 and bloqueado else falha(f'fotos {fotos}, admin bloqueado {bloqueado}')
        caso('Segurança', 'Usuário de consulta: vê notas, sem fotos e sem Admin', 'desk', 'conforme', perfil_consulta)

        def perfil_leitor():
            c3, p3 = novo(nav, DESK, 'desk'); entrar(p3, cred['lia_login'], cred['lia_senha'])
            p3.goto(f'{APP}/painel.html'); p3.wait_for_selector('.kpi')
            opcoes = p3.locator('select').first.locator('option').all_inner_texts()
            c3.close()
            return f'unidades no filtro: {opcoes}' if all(('Homologação' in o or 'Todas' in o) for o in opcoes) else falha(f'vê outras unidades: {opcoes}')
        caso('Segurança', 'Responsável pela área (leitor) vê só a sua unidade', 'desk', 'apenas Unidade de Homologação', perfil_leitor)

        caso('Segurança', 'Nenhuma credencial secreta no código entregue ao navegador', 'desk', 'sem chave de serviço/senhas no build', lambda: (
            (lambda s: True if s not in open_all(os.path.join(RAIZ, 'dist')) else falha('CHAVE DE SERVIÇO NO BUILD'))(json.load(open(os.path.join(RAIZ, 'testes/homologacao/.chaves.json')))['servico'])))

        # ---- Resolucoes de desktop
        for w, h_ in [(1920, 1080), (1280, 720), (1024, 768)]:
            def resolucao(w=w, h_=h_):
                pg.set_viewport_size({'width': w, 'height': h_})
                problemas = []
                for pag in ['index.html', 'painel.html', 'admin.html', 'relatorio.html', 'publico.html', 'premiacoes.html']:
                    pg.goto(f'{APP}/{pag}'); pg.wait_for_timeout(1300)
                    r = sem_estouro(pg)
                    if r is not True: problemas.append(f'{pag}: {r}')
                return True if not problemas else falha('; '.join(problemas))
            caso('Compatibilidade', f'Resolução {w}×{h_}: 6 telas sem cortes nem rolagem lateral', 'desk', 'sem elementos cortados', resolucao)
        pg.set_viewport_size({'width': 1366, 'height': 768})

        # =============================================================
        # E. CELULARES (Android e tela de iPhone): toque, camera, telas
        # =============================================================
        for chave, perfil_ctx, pasta in [('android', ANDROID, 'mobile'), ('iphone', IPHONE, 'mobile-iphone')]:
            cm, m = novo(nav, perfil_ctx, chave)
            def login_mobile():
                m.goto(f'{APP}/index.html'); m.wait_for_selector('.tela-login')
                shot(m, '01-login', pasta)
                entrar(m, cred['ana_login'], cred['ana_senha'])
                m.wait_for_selector('.boas-vindas'); shot(m, '02-pagina-inicial', pasta)
                return sem_estouro(m)
            caso('Compatibilidade', 'Login e página inicial por toque', chave, 'sem cortes; botões acessíveis', login_mobile)

            def auditoria_mobile():
                m.get_by_role('button', name='Fazer uma Auto Auditoria').tap()
                m.wait_for_selector('text=Selecione a unidade')
                m.get_by_role('button', name='Matriz').tap()
                m.wait_for_selector('.item-setor')
                m.get_by_label('Buscar setor').fill('Copa 1' if chave == 'android' else 'Copa 2')
                m.locator('.item-setor').first.tap()
                m.get_by_role('button', name=re.compile('Nova auditoria|Continuar auditoria')).tap()
                m.wait_for_selector('.pergunta')
                m.locator('select[aria-label="Tipo de auditoria"]').select_option('Auto Auditoria')
                m.get_by_label('Responsável pelo setor *').fill('Marina (copa)')
                cards = m.locator('.pergunta')
                for i in range(cards.count()):
                    cards.nth(i).get_by_role('button', name='Não conforme' if i == 0 else 'Conforme', exact=True).tap()
                cards.nth(0).locator('textarea').fill('Lixeira cheia')
                cards.nth(0).locator('input[capture]').set_input_files(FOTOS[4])
                cards.nth(0).locator('input[type=file][multiple]').set_input_files([FOTOS[5], FOTOS[0]])
                cards.nth(0).locator('.foto-miniatura').nth(2).wait_for(timeout=20000)
                cards.nth(0).scroll_into_view_if_needed(); shot(m, '10-formulario-auditoria', pasta)
                cards.nth(0).locator('.foto-miniatura').first.scroll_into_view_if_needed(); shot(m, '11-registro-fotografico', pasta)
                estouro = sem_estouro(m)
                m.get_by_role('button', name='Finalizar auditoria').tap()
                m.wait_for_selector('.nota-grande', timeout=60000)
                shot(m, '12-finalizacao-com-nota', pasta, full=True)
                return f"nota {m.locator('.nota-grande').inner_text()}; 3 fotos (câmera + galeria); {'sem cortes' if estouro is True else estouro}"
            caso('Realização das auditorias', 'Auditoria completa no celular com foto da câmera e da galeria', chave, 'gravada com fotos, nota exibida', auditoria_mobile)
            cm.close()

            cm, m = novo(nav, perfil_ctx, chave)
            def telas_admin_mobile():
                entrar(m, 'edison.admin', cred['edison.admin'])
                problemas = []
                m.goto(f'{APP}/admin.html'); m.wait_for_selector('[role=tab]')
                for nome, arq in [('Cronograma', '09-cronograma'), ('Unidades', '05-cadastro-unidades'), ('Setores', '06-cadastro-setores'),
                                  ('Auditores do cronograma', '07-cadastro-auditores'), ('Auditores', '08-cadastro-usuarios'), ('Backups', '17-historico-de-backups')]:
                    m.get_by_role('tab', name=nome, exact=True).tap(); m.wait_for_timeout(1200)
                    if nome in ('Cronograma', 'Setores'):
                        m.get_by_label('Unidade').first.select_option(label='Unidade de Homologação'); m.wait_for_timeout(900)
                    shot(m, arq, pasta, full=nome in ('Backups',))
                    r = sem_estouro(m)
                    if r is not True: problemas.append(f'{nome}: {r}')
                m.goto(f'{APP}/admin.html'); m.wait_for_selector('[role=tab]'); shot(m, '03-painel-administrativo', pasta)
                m.goto(f'{APP}/painel.html'); m.wait_for_selector('.kpi'); m.wait_for_timeout(1500)
                shot(m, '16-indicadores-e-graficos', pasta, full=True)
                if sem_estouro(m) is not True: problemas.append('Gestão')
                m.goto(f'{APP}/relatorio.html'); m.wait_for_selector('button:has-text("Gerar relatório")')
                m.get_by_label('Unidade').select_option(label='Unidade de Homologação')
                for per, arq in [('mensal', '13-relatorio-mensal'), ('semestral', '14-relatorio-semestral'), ('anual', '15-relatorio-anual')]:
                    m.get_by_label('Relatório').select_option(per)
                    m.get_by_role('button', name='Gerar relatório').tap(); m.wait_for_timeout(2500)
                    shot(m, arq, pasta)
                    if sem_estouro(m) is not True: problemas.append(f'relatório {per}')
                return True if not problemas else falha('; '.join(problemas))
            caso('Compatibilidade', 'Admin, gestão e relatórios no celular (menus, filtros, tabelas, gráficos)', chave, 'sem cortes nem sobreposição', telas_admin_mobile)
            cm.close()

            cm, m = novo(nav, perfil_ctx, chave)
            def publico_mobile():
                m.goto(f'{APP}/publico.html'); m.wait_for_selector('.kpi'); m.wait_for_timeout(1500)
                shot(m, '04-painel-publico', pasta)
                m.get_by_label('Unidade').select_option(label='Unidade de Homologação'); m.wait_for_timeout(1200)
                shot(m, '04b-painel-publico-unidade', pasta, full=True)
                return sem_estouro(m)
            caso('Painel público', 'Painel público no celular', chave, 'sem cortes', publico_mobile)
            cm.close()

        # ---- Prints de desktop que faltam (admin geral)
        pg.goto(f'{APP}/admin.html'); pg.wait_for_selector('[role=tab]'); pg.wait_for_timeout(800)
        shot(pg, '03-painel-administrativo', 'desktop')

        caso('Qualidade', 'Nenhum erro de JavaScript em todo o roteiro', 'desk + celulares', '0 erros', lambda: True if not erros_js else falha('; '.join(erros_js[:5])))
        nav.close()

    # ---- O que nao da para testar aqui
    nao_testado('Compatibilidade', 'Microsoft Edge', 'Edge', 'telas e fluxos iguais ao Chrome', 'Edge não está disponível neste ambiente. Edge usa o mesmo motor do Chrome (Chromium), mas precisa ser conferido na empresa.')
    nao_testado('Compatibilidade', 'iPhone real (Safari/WebKit)', 'iOS', 'fluxos e câmera no Safari', 'Sem iPhone nem motor WebKit aqui; foi testada a tela de iPhone em emulação com Chromium.')
    nao_testado('Compatibilidade', 'Câmera física do celular', 'Android/iOS', 'abrir a câmera e anexar a foto', 'Em emulação, o campo de câmera recebe um arquivo; a abertura da câmera real precisa de aparelho físico.')
    nao_testado('Banco de dados e integrações', 'Conexão com o projeto Supabase real e publicação na Vercel', 'Supabase/Vercel', 'app publicado funcionando', 'Sem acesso às contas; testado na réplica local com o mesmo banco, migrations, permissões, função e build de produção.')
    nao_testado('Autenticação', 'Entrar com conta Microsoft e link por e-mail', 'Supabase Auth + Entra ID', 'login por provedor externo', 'Depende do provedor Azure/e-mail configurado no Supabase real.')
    nao_testado('Backup e restauração', 'Agendador real (GitHub Actions) e destino real (servidor/SharePoint)', 'GitHub/servidor da empresa', 'execução mensal sem ninguém usando', 'Sem acesso ao repositório e ao destino da empresa; o robô e o agendamento foram testados localmente.')

    json.dump(resultados, open(os.path.join(RAIZ, 'testes/homologacao/resultados.json'), 'w'), ensure_ascii=False, indent=2)
    ap = sum(r['status'] == 'APROVADO' for r in resultados); rp = sum(r['status'] == 'REPROVADO' for r in resultados)
    print(f'\nRESULTADO: {ap} aprovados, {rp} reprovados, {sum(r["status"] == "NÃO TESTADO" for r in resultados)} não testados')
    return 1 if rp else 0


def open_all(pasta):
    txt = ''
    for raiz, _, arqs in os.walk(pasta):
        for a in arqs:
            if a.endswith(('.js', '.html', '.css')):
                txt += open(os.path.join(raiz, a), encoding='utf-8', errors='ignore').read()
    return txt


if __name__ == '__main__':
    sys.exit(main())
