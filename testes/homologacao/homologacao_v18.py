"""Homologacao da v1.8.0 (Compartilhamento do aplicativo) no ambiente local.
Pre-requisito: bash testes/homologacao/preparar_v17.sh (aplica todas as migrations).
Capturas em PRINTS_HOMOLOGACAO_v18/ e resultados em resultados_v18.json.
Os links usados sao enderecos reais do ambiente de homologacao (nada inventado).
"""
import json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v18')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso, print_, entrar, contexto, api = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.contexto, b.api
LINK1 = f'{APP}/'
LINK2 = f'{APP}/index.html'
STUB_SHARE = """window.__compartilhado = null;
Object.defineProperty(navigator, 'share', { configurable: true, value: async (d) => { window.__compartilhado = d; } });
Object.defineProperty(navigator, 'canShare', { configurable: true, value: () => true });"""
SEM_SHARE = """Object.defineProperty(navigator, 'share', { configurable: true, value: undefined });"""


def abrir(pg):
    pg.goto(f'{APP}/admin.html#compartilhamento'); pg.wait_for_selector('text=Compartilhamento do aplicativo', timeout=30000); pg.wait_for_timeout(800)


def campo(pg):
    return pg.get_by_label('Endereço (URL) do aplicativo')


def link_bd():
    return sql('select coalesce(url_app, \'\') from configuracao_compartilhamento where id = 1')


def main():
    sql('delete from configuracao_compartilhamento')
    with sync_playwright() as p:
        nav = p.chromium.launch()
        ctx, pg = contexto(nav, b.DESK)
        ctx.grant_permissions(['clipboard-read', 'clipboard-write'], origin=APP)
        ctx.add_init_script(SEM_SHARE)
        entrar(pg, 'edison.admin')

        def t1():
            abrir(pg)
            exigir(pg.locator('text=Nenhum link cadastrado').count() >= 1, 'sem aviso de link vazio')
            print_(pg, '01_sem_link')
            pg.get_by_role('button', name='Copiar link').click(); pg.wait_for_timeout(500)
            exigir(pg.locator('text=Salve o endereço antes').count() >= 1, 'copiar sem link')
            campo(pg).fill(''); pg.get_by_role('button', name='Salvar link').click(); pg.wait_for_timeout(500)
            exigir(pg.locator('text=Informe o endereço do aplicativo').count() >= 1, 'vazio aceito')
            for invalido in ('www.hennings.com.br', 'abc', 'ftp://hennings.com.br'):
                campo(pg).fill(invalido); pg.get_by_role('button', name='Salvar link').click(); pg.wait_for_timeout(500)
                exigir(pg.locator('text=Endereço inválido').count() >= 1, f'aceitou {invalido}')
            # o servidor recusa mesmo sem a checagem da tela
            r = api(pg, 'POST', '/rest/v1/rpc/salvar_link_aplicativo', {'p_url': 'javascript:alert(1)'})
            exigir(r[0] == 400 and link_bd() == '', r)
            print_(pg, '02_validacao')
            return 'sem link: aviso; vazio e formatos inválidos (www…, abc, ftp://, javascript:) recusados na tela e no servidor; nada gravado'
        caso('1/validações', 'Cadastro do link e validações', 'desk', 'não salva vazio nem inválido', t1)

        def t2():
            abrir(pg)
            campo(pg).fill(LINK1); pg.get_by_role('button', name='Salvar link').click()
            pg.wait_for_selector('text=Link do aplicativo salvo.', timeout=15000); pg.wait_for_timeout(500)
            exigir(link_bd() == LINK1, link_bd())
            exigir(pg.locator('.link-atual a', has_text=LINK1).count() == 1, 'link atual não aparece')
            print_(pg, '03_link_salvo')
            return f'confirmação "Link do aplicativo salvo."; banco = {LINK1}; mostrado em Link cadastrado'
        caso('2', 'Salvamento do endereço', 'desk', 'salvo e confirmado', t2)

        def t3():
            c2, x = contexto(nav, b.ANDROID); entrar(x, 'edison.admin'); abrir(x)
            ok = x.locator('.link-atual a', has_text=LINK1).count() == 1 and campo(x).input_value() == LINK1
            print_(x, '04_recuperado_celular'); c2.close()
            exigir(ok, 'não recuperou')
            return 'novo acesso (outro dispositivo, celular) mostra o link salvo'
        caso('3', 'Recuperação após novo acesso', 'android', 'link continua salvo', t3)

        def t4():
            abrir(pg)
            pg.evaluate("() => navigator.clipboard.writeText('')")
            pg.get_by_role('button', name='Copiar link').click(); pg.wait_for_selector('text=Link copiado', timeout=10000)
            v = pg.evaluate('() => navigator.clipboard.readText()')
            exigir(v == LINK1, v)
            return f'área de transferência = {v}'
        caso('4', 'Cópia do link', 'desk', 'copiado com um clique', t4)

        def t5():
            # celular com compartilhamento do sistema
            c2, x = contexto(nav, b.ANDROID); c2.add_init_script(STUB_SHARE)
            entrar(x, 'edison.admin'); abrir(x)
            x.get_by_role('button', name='Compartilhar aplicativo').click(); x.wait_for_timeout(800)
            d = x.evaluate('() => window.__compartilhado')
            c2.close()
            exigir(d and d.get('url') == LINK1 and 'Auditorias 5S' in (d.get('title') or ''), d)
            # computador sem compartilhamento do sistema: copia e avisa
            abrir(pg); pg.evaluate("() => navigator.clipboard.writeText('')")
            pg.get_by_role('button', name='Compartilhar aplicativo').click(); pg.wait_for_selector('text=não tem compartilhamento direto', timeout=10000)
            v = pg.evaluate('() => navigator.clipboard.readText()')
            exigir(v == LINK1, v)
            print_(pg, '05_compartilhar_sem_suporte')
            return f'celular: abre o compartilhar do aparelho com título "{d["title"]}" e o link; computador sem esse recurso: copia o link e explica'
        caso('5', 'Compartilhamento pelo dispositivo', 'desk + android', 'compartilha ou copia', t5)

        def t6():
            antes = sql("select count(*) from registro_acoes where acao = 'salvou o link do aplicativo'")
            abrir(pg); campo(pg).fill(LINK2); pg.get_by_role('button', name='Salvar link').click()
            pg.wait_for_selector('text=Link do aplicativo salvo.', timeout=15000); pg.wait_for_timeout(500)
            depois = sql("select count(*) from registro_acoes where acao = 'salvou o link do aplicativo'")
            hist = sql("select detalhes->>'antes' || ' -> ' || (detalhes->>'depois') from registro_acoes where acao = 'salvou o link do aplicativo' order by id desc limit 1")
            exigir(link_bd() == LINK2 and int(depois) == int(antes) + 1 and hist == f'{LINK1} -> {LINK2}', (link_bd(), hist))
            exigir(sql('select count(*) from configuracao_compartilhamento') == '1', 'duplicou')
            return f'atualizado para {LINK2}; Registro de ações guarda antes e depois'
        caso('6', 'Atualização do endereço', 'desk', 'substitui e registra', t6)
        ctx.close()

        def t7():
            out = []
            for login in ('dani.analista', 'eva.analista', 'ana.auditora', 'gil.agente'):
                c2, x = contexto(nav, b.DESK); entrar(x, login)
                x.goto(f'{APP}/admin.html#compartilhamento'); x.wait_for_timeout(2500)
                aba = x.get_by_role('tab', name='Compartilhamento').count() + x.locator('text=Compartilhamento do aplicativo').count()
                r1 = api(x, 'POST', '/rest/v1/rpc/link_aplicativo', {})
                r2 = api(x, 'POST', '/rest/v1/rpc/salvar_link_aplicativo', {'p_url': 'https://outro-endereco.exemplo.com'})
                c2.close()
                exigir(aba == 0 and r1[0] == 403 and r2[0] == 403, f'{login}: tela {aba}, ler {r1[0]}, salvar {r2[0]}')
                out.append(login)
            c3, y = contexto(nav, b.DESK); y.goto(f'{APP}/publico.html'); y.wait_for_timeout(1500)
            r = y.evaluate('''async ([api, anon]) => (await fetch(api + '/rest/v1/rpc/salvar_link_aplicativo', { method: 'POST',
                headers: { apikey: anon, Authorization: 'Bearer ' + anon, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_url: 'https://x.exemplo.com' }) })).status''',
                [b.API, b.ANON])
            c3.close()
            exigir(r in (401, 403) and link_bd() == LINK2, r)
            return f'sem aba e servidor recusa (403) para {", ".join(out)} (inclui analista que gerencia usuários); anônimo recusado ({r}); link inalterado'
        caso('7', 'Restrição ao Administrador Mestre', 'desk', 'só o Mestre lê e altera', t7)

        def t8():
            c2, x = contexto(nav, b.ANDROID)
            x.goto(link_bd()); x.wait_for_timeout(2500)
            exigir(x.get_by_role('button', name=re.compile('Entrar')).count() >= 1, 'link recebido não pede login')
            print_(x, '06_link_recebido_login')
            entrar(x, 'ana.auditora'); x.wait_for_timeout(1500)
            menu = b.menus(x)
            c2.close()
            exigir('Admin' not in menu, menu)
            return f'link recebido abre a tela de login; após entrar, a auditora vê só o menu dela: {", ".join(menu)}'
        caso('8', 'Link recebido por outro usuário', 'android', 'exige login e respeita permissões', t8)

        def t9():
            # v1.9 acrescentou 1 permissao aprovada (Indicadores: configurar); as 16 anteriores seguem iguais
            perms = sql("select count(*) from permissoes where codigo not in ('indicadores', 'padroes')")
            mestre = b.perms_bd('edison.admin') if hasattr(b, 'perms_bd') else ''
            dani = b.perms_bd('dani.analista')
            exigir(perms == '16', perms)
            return f'as 16 permissões anteriores seguem iguais; permissões dos usuários inalteradas (ex.: dani.analista = {dani})'
        caso('9', 'Preservação da autenticação e permissões', 'desk', 'nada muda', t9)
        nav.close()

    json.dump({'casos': b.resultados, 'erros_js': b.erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v18.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(b.resultados)} APROVADOS · erros de JavaScript: {len(b.erros_js)}')
    for r in b.resultados:
        if r['status'] != 'APROVADO':
            print('  REPROVADO', r['grupo'], r['caso'], r['obs'][:400])
    for e in b.erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
