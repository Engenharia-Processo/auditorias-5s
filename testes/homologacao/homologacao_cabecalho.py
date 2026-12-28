"""Homologacao do ajuste do cabecalho (v1.8.0): nome do usuario logado tambem no celular.
Pre-requisito: bash testes/homologacao/preparar_v17.sh. Capturas em PRINTS_HOMOLOGACAO_v18/ (prefixo cab_).
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v18')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso, print_, entrar, contexto = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.contexto
PAPEIS = {'admin': 'Administrador Mestre', 'analista': 'Analista', 'auditor': 'Auditor', 'agente': 'Agente 5S'}
USUARIOS = [('1', 'Administrador Mestre', 'edison.admin'), ('2', 'Analista', 'dani.analista'), ('3', 'Auditor', 'ana.auditora'),
            ('4', 'Agente 5S', 'gil.agente'), ('4b', 'Analista com permissões individuais', 'joana.historico')]


def dados_de(login):
    nome, perfil = sql(f"select nome, perfil from usuarios where login = '{login}'").split('|')
    return nome, PAPEIS[perfil]


def ler_cab(x):
    u = x.locator('#cabecalho .usuario')
    nome = u.locator('.usuario-nome')
    return {
        'nome': nome.inner_text().strip() if nome.count() else None,
        'nome_visivel': bool(nome.count() and nome.is_visible() and nome.bounding_box()['width'] > 20),
        'papel_visivel': bool(u.locator('.usuario-papel').count() and u.locator('.usuario-papel').is_visible()),
        'papel': u.locator('.usuario-papel').inner_text().strip(' ·') if u.locator('.usuario-papel').count() else None,
        'sair': u.get_by_role('button', name='Sair').count() == 1,
        'entrar': u.get_by_role('link', name='Entrar').count(),
        'texto': u.inner_text().replace('\n', ' ').strip(),
    }


def sair(x):
    x.locator('#cabecalho .usuario').get_by_role('button', name='Sair').click()
    x.wait_for_selector('.tela-login', timeout=20000)


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch()
        for amb, perfil in (('desk', b.DESK), ('android', b.ANDROID)):
            for num, titulo, login in USUARIOS:
                def t(login=login, num=num):
                    ctx, x = contexto(nav, perfil)
                    entrar(x, login)
                    x.wait_for_selector('#cabecalho .usuario-nome', timeout=20000)
                    nome, papel = dados_de(login)
                    c = ler_cab(x)
                    exigir(c['nome'] == nome, f'cabeçalho "{c["nome"]}" x banco "{nome}"')
                    exigir(c['nome_visivel'], 'nome não está visível')
                    exigir(c['sair'] and not c['entrar'], c)
                    if amb == 'desk':
                        exigir(c['papel_visivel'] and c['papel'] == papel, c)
                    else:
                        exigir(not c['papel_visivel'], 'perfil apareceu no celular')
                    if num in ('1', '2'):
                        print_(x, f'cab_{num}_{login}_{amb}')
                    ctx.close()
                    return f'mostra "{c["texto"]}" (banco: {nome}, {papel})' + ('' if amb == 'desk' else '; no celular o perfil fica oculto')
                caso(num, f'Login como {titulo}', amb, 'nome do usuário da sessão no cabeçalho', t)

            def t5():
                ctx, x = contexto(nav, perfil)
                entrar(x, 'dani.analista'); x.wait_for_selector('#cabecalho .usuario-nome')
                sair(x)
                c = x.locator('#cabecalho .usuario-nome').count()
                exigir(c == 0, 'nome continuou depois de sair')
                x.goto(f'{APP}/painel.html'); x.wait_for_selector('.tela-login', timeout=20000)
                exigir(x.locator('#cabecalho .usuario-nome').count() == 0, 'nome apareceu sem sessão')
                ctx.close()
                return 'depois de Sair volta ao login sem nome; abrir uma tela interna sem sessão pede login e não mostra nome'
            caso('5', 'Encerramento da sessão', amb, 'identificação removida', t5)

            def t6():
                ctx, x = contexto(nav, perfil)
                vistos = []
                for pag in ('publico.html', 'autoauditoria.html'):
                    x.goto(f'{APP}/{pag}'); x.wait_for_selector('#cabecalho .usuario a', timeout=20000)
                    c = ler_cab(x)
                    exigir(c['entrar'] == 1 and c['nome'] is None and not c['sair'] and c['texto'] == 'Entrar', c)
                    vistos.append(f'{pag}: "{c["texto"]}"')
                print_(x, f'cab_6_publico_{amb}')
                ctx.close()
                return '; '.join(vistos)
            caso('6', 'Acesso público sem login', amb, 'só a opção Entrar', t6)

            def t7():
                ctx, x = contexto(nav, perfil)
                entrar(x, 'ana.auditora'); x.wait_for_selector('#cabecalho .usuario-nome')
                a = ler_cab(x)['nome']
                sair(x)
                entrar(x, 'gil.agente'); x.wait_for_selector('#cabecalho .usuario-nome')
                bnome = ler_cab(x)['nome']
                nome_b, _ = dados_de('gil.agente')
                exigir(bnome == nome_b and bnome != a, f'{a} → {bnome}')
                exigir(a not in x.locator('#cabecalho').inner_text(), 'nome anterior ficou no cabeçalho')
                ctx.close()
                return f'"{a}" sai, entra "{bnome}"; nada do usuário anterior no cabeçalho'
            caso('7', 'Troca entre usuários', amb, 'sem resto do usuário anterior', t7)
        nav.close()

    json.dump({'casos': b.resultados, 'erros_js': b.erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_cabecalho.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(b.resultados)} APROVADOS · erros de JavaScript: {len(b.erros_js)}')
    for r in b.resultados:
        print(' ', r['status'], r['grupo'], r['ambiente'], '|', r['obs'][:260])
    for e in b.erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
