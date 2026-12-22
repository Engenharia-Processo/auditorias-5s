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


def marcar_permissoes(escopo, nomes, desmarcar_outras=True):
    for lab in escopo.locator('label.permissao').all():
        cb = lab.locator('input')
        if cb.is_disabled():
            continue
        nome = lab.locator('span').first.inner_text().split(' · ')[0].strip()
        querer = nome in nomes
        if querer and not cb.is_checked():
            cb.check()
        elif not querer and cb.is_checked() and desmarcar_outras:
            cb.uncheck()


def marcar_unidades(escopo, nomes):
    for lab in escopo.locator('.checks label').all():
        cb = lab.locator('input')
        if cb.is_disabled():
            continue
        (cb.check if lab.inner_text().strip() in nomes else cb.uncheck)()


def perms_bd(login):
    return sql(f"select coalesce(string_agg(permissao, ',' order by permissao), '') from usuarios_permissoes up join usuarios u on u.id = up.usuario_id where u.login = '{login}'")


def unids_bd(login):
    return sql(f"select coalesce(string_agg(un.nome, ',' order by un.nome), '') from usuarios_unidades uu join usuarios u on u.id = uu.usuario_id join unidades un on un.id = uu.unidade_id where u.login = '{login}'")


def abrir_edicao(pg, nome):
    aba(pg, 'Usuários')
    pg.locator('tr', has=pg.locator('strong', has_text=re.compile(f'^{re.escape(nome)}$'))).get_by_role('button').click()
    pg.wait_for_selector('.modal form')
    return pg.locator('.modal')


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])

        # =========================================== ADMINISTRADOR PRINCIPAL
        ctx, pg = contexto(nav, DESK)
        entrar(pg, 'edison.admin')

        def principal_identificado():
            exigir(sql("select login from usuarios where administrador_principal") == 'edison.admin', 'principal no banco')
            pg.goto(f'{APP}/admin.html#usuarios'); pg.wait_for_selector('td'); pg.wait_for_timeout(1500)
            linha = pg.locator('tr', has=pg.locator('strong', has_text='Edison (Administrador)'))
            exigir(linha.locator('.etiqueta.principal').inner_text() == 'Administrador principal', 'etiqueta do principal')
            exigir(linha.locator('td[data-rotulo="Permissões"]').inner_text() == 'Todas', 'todas as permissões')
            abas = [t.inner_text() for t in pg.locator('[role=tab]').all()]
            exigir(all(a in abas for a in ['Usuários', 'Permissões', 'Unidades', 'Perguntas', 'Backups', 'Registro de ações']), f'abas: {abas}')
            print_(pg, '01_usuarios_lista_principal', inteira=True)
            return f'{len(abas)} abas no Admin; principal = edison.admin'
        caso('Administrador principal', 'Identificação e acesso a todas as funções administrativas', 'desk', 'etiqueta própria, todas as permissões e abas', principal_identificado)

        def principal_protegido():
            m = abrir_edicao(pg, 'Edison (Administrador)')
            txt = m.inner_text()
            exigir('Não pode ser desativado' in txt and m.locator('select').count() == 0 and m.locator('input[type=checkbox]').count() == 0, 'principal editável')
            print_(pg, '02_principal_protegido')
            pg.locator('.modal [aria-label="Fechar"]').click()
            return 'sem tipo, situação, unidades ou permissões editáveis'
        caso('Administrador principal', 'Principal protegido na tela', 'desk', 'só o nome pode mudar', principal_protegido)

        def catalogo():
            aba(pg, 'Permissões'); pg.wait_for_selector('td[data-rotulo="Permissão"]')
            n_tela = pg.locator('td[data-rotulo="Permissão"]').count()
            n_bd = sql('select count(*) from permissoes')
            exigir(str(n_tela) == n_bd, f'{n_tela} na tela x {n_bd} no banco')
            print_(pg, '03_permissoes_disponiveis', inteira=True)
            return f'{n_bd} permissões; administrativas: {sql("select count(*) from permissoes where administrativa")}'
        caso('Permissões', 'Relação das permissões disponíveis', 'desk', 'catálogo igual ao banco, com quem tem cada uma', catalogo)

        def criar_analista():
            aba(pg, 'Usuários')
            f = pg.locator('form.cartao').first
            campo(f, 'Nome').fill('Fabio Analista Homologação')
            campo(f, 'Usuário (nome + número do crachá)').fill('fabio.analista')
            campo(f, 'Senha inicial').fill('Inicial2026a')
            campo(f, 'Tipo de usuário').select_option('analista')
            campo(f, 'Auditor').select_option(value='')
            # todas comecam desmarcadas
            exigir(f.locator('label.permissao input:checked').count() == 0, 'permissões já marcadas')
            marcar_unidades(f, ['Matriz'])
            marcar_permissoes(f, ['Relatórios'])
            print_(pg, '04_novo_usuario_formulario', inteira=True)
            f.get_by_role('button', name='Criar usuário').click()
            pg.wait_for_selector('.senha-gerada', timeout=15000)
            senha = pg.locator('.senha-gerada').inner_text().strip()
            exigir(senha == 'Inicial2026a', 'senha inicial definida pelo administrador')
            print_(pg, '05_usuario_criado')
            pg.locator('.modal [aria-label="Fechar"]').click(); pg.wait_for_timeout(1200)
            exigir(perms_bd('fabio.analista') == 'relatorios.consultar', f'permissões: {perms_bd("fabio.analista")}')
            exigir(unids_bd('fabio.analista') == 'Matriz', 'unidades')
            exigir(sql("select perfil || '/' || trocar_senha from usuarios where login = 'fabio.analista'") == 'analista/true', 'tipo e troca obrigatória')
            return 'Analista · Matriz · Relatórios · troca de senha obrigatória'
        caso('Gerenciamento individual', 'Cadastro de Analista com login, senha inicial, unidade e permissão', 'desk', 'gravado exatamente como marcado', criar_analista)

        # ================================================= NOVO ANALISTA
        cf, pf = contexto(nav, DESK)

        def primeiro_acesso():
            entrar(pf, 'fabio.analista', 'Inicial2026a', esperar=False)
            pf.wait_for_selector('text=crie a sua senha', timeout=15000)
            # antes de trocar: o banco nao entrega nenhum dado
            print_(pf, '06_primeiro_acesso_troca_senha')
            pf.get_by_label('Nova senha', exact=True).fill('FabioPessoal2026')
            pf.get_by_label('Repita a nova senha').fill('FabioPessoal2026')
            pf.get_by_role('button', name='Salvar senha e entrar').click()
            pf.wait_for_url(re.compile(r'relatorio\.html'), timeout=20000); pf.wait_for_timeout(1500)
            exigir(sql("select trocar_senha from usuarios where login = 'fabio.analista'") == 'f', 'troca não registrada')
            m = menus(pf)
            exigir(m == ['Relatórios', 'Público'], f'menus: {m}')
            print_(pf, '07_analista_so_relatorios')
            return 'troca obrigatória; depois só Relatórios e Público no menu'
        caso('Primeiro acesso', 'Senha genérica com troca obrigatória (Analista)', 'desk', 'só usa o app depois de trocar', primeiro_acesso)

        def analista_bloqueado_admin():
            res = []
            for pag in ['admin.html', 'painel.html', 'premiacoes.html']:
                pf.goto(f'{APP}/{pag}'); pf.wait_for_timeout(1800)
                exigir(pf.locator('text=Página não liberada para o seu acesso').count() == 1, f'{pag} abriu')
                res.append(pag)
            print_(pf, '08_analista_sem_admin')
            st, j = api(pf, 'GET', '/rest/v1/usuarios_permissoes?select=permissao')
            unid = len(j) if st == 200 else -1
            return f'bloqueadas: {", ".join(res)}; vê só as próprias {unid} permissão(ões)'
        caso('Controle dos Analistas', 'Analista não acessa Admin, Gestão nem Premiações sem autorização', 'desk', 'páginas bloqueadas', analista_bloqueado_admin)

        def analista_api_negada():
            st_eu, eu = api(pf, 'POST', '/rest/v1/rpc/meu_perfil', {})
            a = api(pf, 'POST', '/rest/v1/rpc/admin_listar_usuarios', {})[0]
            b = api(pf, 'POST', '/rest/v1/rpc/admin_salvar_usuario', {'p_id': eu[0]['id'], 'p_nome': 'X', 'p_perfil': 'analista', 'p_ativo': True,
                    'p_bloqueado': False, 'p_unidades': [1, 2, 3], 'p_auditor_id': None, 'p_permissoes': ['relatorios.consultar', 'gestao.consultar', 'usuarios.criar']})[0]
            c = api(pf, 'POST', '/functions/v1/gerenciar-usuario', {'acao': 'criar', 'nome': 'Invasor', 'login': 'invasor1', 'perfil': 'analista', 'unidades': []})[0]
            d = api(pf, 'POST', '/rest/v1/usuarios_permissoes', {'usuario_id': eu[0]['id'], 'permissao': 'usuarios.criar'})[0]
            r = [a >= 400, b >= 400, c == 403, d >= 400]
            exigir(all(r), f'resultado: {r} ({a}, {b}, {c}, {d})')
            exigir(perms_bd('fabio.analista') == 'relatorios.consultar' and sql("select count(*) from usuarios where login = 'invasor1'") == '0', 'algo mudou no banco')
            return f'listar usuários HTTP {a}; alterar a si mesmo HTTP {b}; criar usuário HTTP {c}; gravar permissão direto HTTP {d}'
        caso('Segurança', 'Analista não eleva as próprias permissões chamando o servidor direto', 'desk', 'negado e nada gravado', analista_api_negada)

        def relatorio_so_matriz():
            pf.goto(f'{APP}/relatorio.html'); pf.wait_for_timeout(2000)
            ops = [o for o in pf.get_by_label('Unidade').first.locator('option').all_inner_texts()]
            exigir(ops and all('Matriz' in o or 'Todas' in o for o in ops), f'unidades: {ops}')
            return f'unidades no relatório: {ops}'
        caso('Liberação de unidades', 'Analista vê só a unidade liberada', 'desk', 'apenas Matriz', relatorio_so_matriz)

        # ===================================== PRINCIPAL ALTERA PERMISSOES E UNIDADES
        def principal_altera():
            m = abrir_edicao(pg, 'Fabio Analista Homologação')
            marcar_permissoes(m, ['Relatórios', 'Gestão'])
            marcar_unidades(m, ['Unidade Fabril'])
            print_(pg, '09_principal_edita_permissoes', inteira=True)
            m.get_by_role('button', name='Salvar').click(); pg.wait_for_timeout(1800)
            exigir(perms_bd('fabio.analista') == 'gestao.consultar,relatorios.consultar', perms_bd('fabio.analista'))
            exigir(unids_bd('fabio.analista') == 'Unidade Fabril', unids_bd('fabio.analista'))
            return '+Gestão; Matriz → Unidade Fabril'
        caso('Gerenciamento individual', 'Principal libera permissão e troca a unidade', 'desk', 'gravado no banco', principal_altera)

        def novo_login_mantem():
            pf.context.clear_cookies(); pf.evaluate('localStorage.clear(); sessionStorage.clear()')
            entrar(pf, 'fabio.analista', 'FabioPessoal2026')
            m = menus(pf)
            exigir(m == ['Gestão', 'Relatórios', 'Público'], f'menus após novo login: {m}')
            pf.goto(f'{APP}/painel.html'); pf.wait_for_selector('.kpi', timeout=15000); pf.wait_for_timeout(1500)
            ops = pf.locator('select').first.locator('option').all_inner_texts()
            exigir(ops and all('Fabril' in o or 'Todas' in o for o in ops), f'unidades na Gestão: {ops}')
            print_(pf, '10_novo_login_permissoes_mantidas')
            return f'menus {m}; unidades {ops}'
        caso('Permissões', 'Permissões continuam valendo após novo login', 'desk', 'Gestão liberada e só a Unidade Fabril', novo_login_mantem)

        def bloquear():
            m = abrir_edicao(pg, 'Fabio Analista Homologação')
            campo(m, 'Situação').select_option('bloqueado')
            m.get_by_role('button', name='Salvar').click(); pg.wait_for_timeout(1800)
            exigir(sql("select bloqueado::text || '/' || (banned_until is not null)::text from usuarios u join auth.users a on a.id = u.id where login = 'fabio.analista'") == 'true/true', 'bloqueio não gravado')
            pg.wait_for_timeout(300)
            print_(pg, '11_usuario_bloqueado_lista', inteira=True)
            pf.context.clear_cookies(); pf.evaluate('localStorage.clear(); sessionStorage.clear()')
            entrar(pf, 'fabio.analista', 'FabioPessoal2026', esperar=False)
            pf.wait_for_selector('text=Seu acesso está bloqueado ou desativado', timeout=15000)
            print_(pf, '12_login_bloqueado')
            # desbloqueia
            m = abrir_edicao(pg, 'Fabio Analista Homologação')
            campo(m, 'Situação').select_option('ativo')
            m.get_by_role('button', name='Salvar').click(); pg.wait_for_timeout(1800)
            entrar(pf, 'fabio.analista', 'FabioPessoal2026')
            exigir(menus(pf) == ['Gestão', 'Relatórios', 'Público'], 'desbloqueio')
            return 'bloqueado não entra; desbloqueado volta com as mesmas permissões'
        caso('Segurança', 'Usuário bloqueado ou inativo não consegue fazer login', 'desk', 'login recusado', bloquear)

        def redefinir():
            m = abrir_edicao(pg, 'Fabio Analista Homologação')
            m.get_by_role('button', name='Redefinir senha').click()
            pg.wait_for_selector('.senha-gerada', timeout=15000)
            nova = pg.locator('.senha-gerada').inner_text().strip()
            pg.locator('.modal [aria-label="Fechar"]').click()
            exigir(sql("select trocar_senha from usuarios where login = 'fabio.analista'") == 't', 'troca obrigatória após redefinir')
            estado['senha_fabio'] = nova
            return 'senha temporária nova; troca obrigatória de novo'
        caso('Gerenciamento individual', 'Redefinição de senha', 'desk', 'nova senha temporária e troca obrigatória', redefinir)

        def registro():
            aba(pg, 'Registro de ações'); pg.wait_for_timeout(1500)
            n = sql("select count(*) from registro_acoes r join usuarios u on u.id = r.usuario_id where r.acao = 'alterou acesso do usuário' and u.login = 'edison.admin'")
            exigir(int(n) >= 3, f'registros: {n}')
            exigir(pg.locator('text=alterou acesso do usuário').count() >= 1, 'não aparece na tela')
            print_(pg, '13_registro_alteracoes_administrativas', inteira=False)
            det = sql("select detalhes -> 'depois' ->> 'permissoes' from registro_acoes where acao = 'alterou acesso do usuário' order by id desc limit 1")
            return f'{n} alterações registradas com responsável e data; última: {det}'
        caso('Registro', 'Alterações administrativas registradas', 'desk', 'quem, o que mudou (antes/depois) e quando', registro)
        cf.close()

        # ========================================== OUTROS PERFIS
        def analista_cronograma():
            c, p2 = contexto(nav, DESK)
            entrar(p2, 'eva.analista')
            p2.goto(f'{APP}/admin.html'); p2.wait_for_selector('[role=tab]'); p2.wait_for_timeout(1200)
            abas = [t.inner_text() for t in p2.locator('[role=tab]').all()]
            exigir(abas == ['Cronograma', 'Versões'], f'abas: {abas}')
            print_(p2, '14_analista_so_cronograma')
            m = menus(p2); c.close()
            return f'abas do Admin: {abas}; menus: {m}'
        caso('Controle dos Analistas', 'Analista com Cronograma vê só essa aba no Admin', 'desk', 'sem Usuários, Permissões, Backups', analista_cronograma)

        def analista_so_relatorios():
            c, p2 = contexto(nav, DESK)
            entrar(p2, 'dani.analista')
            m = menus(p2)
            exigir(m == ['Relatórios', 'Público'], f'menus: {m}')
            p2.goto(f'{APP}/relatorio.html'); p2.wait_for_timeout(1500)
            foto = p2.locator('label', has_text='Incluir fotos').locator('input')
            exigir(foto.is_disabled() and not foto.is_checked(), 'fotos liberadas sem permissão')
            c.close()
            return 'só Relatórios; fotos desligadas sem "Detalhes e fotos"'
        caso('Controle dos Analistas', 'Analista só com Relatórios (sem fotos)', 'desk', 'conforme as permissões', analista_so_relatorios)

        def auditor():
            c, p2 = contexto(nav, ANDROID)
            entrar(p2, 'ana.auditora')
            p2.wait_for_selector('text=Minhas auditorias', timeout=15000)
            p2.goto(f'{APP}/admin.html'); p2.wait_for_timeout(1800)
            exigir(p2.locator('text=Página não liberada para o seu acesso').count() == 1, 'auditor abriu o Admin')
            print_(p2, '15_auditor_sem_admin_celular')
            a = api(p2, 'POST', '/rest/v1/rpc/admin_listar_usuarios', {})[0]
            st, us = api(p2, 'GET', '/rest/v1/usuarios?select=id')
            r = [a >= 400, len(us) if st == 200 else -1]
            exigir(r == [True, 1], f'{r}')
            c.close()
            return 'Admin bloqueado; servidor recusa; vê só o próprio usuário'
        caso('Controle dos Auditores', 'Auditor não acessa funções administrativas', 'android', 'bloqueado na tela e no servidor', auditor)

        def responsivo():
            c, p2 = contexto(nav, ANDROID)
            entrar(p2, 'edison.admin')
            p2.goto(f'{APP}/admin.html#usuarios'); p2.wait_for_selector('td'); p2.wait_for_timeout(1500)
            largura = p2.evaluate('document.documentElement.scrollWidth')
            print_(p2, '16_usuarios_celular', inteira=True)
            c.close()
            exigir(largura <= 413, f'largura {largura}')
            return f'largura da página {largura}px em tela de 412px'
        caso('Responsividade', 'Cadastro de usuários e permissões no celular', 'android', 'sem rolagem lateral', responsivo)

        ctx.close()
        nav.close()

    json.dump({'casos': resultados, 'erros_js': erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v14.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(resultados)} APROVADOS · erros de JavaScript: {len(erros_js)}')
    for e in erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
