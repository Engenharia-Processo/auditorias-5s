"""Homologacao do ajuste da v1.8.0 no formulario de Autoauditoria (Painel Publico):
barra fixa igual a da Auditoria do Mes, com total, respondidas, pendentes e nota parcial.
Pre-requisito: bash testes/homologacao/preparar_v17.sh (aplica todas as migrations).
Capturas em PRINTS_HOMOLOGACAO_v18/ (prefixo auto_) e resultados em resultados_v18_auto.json.
Cada caso confere a tela E o banco.
"""
import json, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import homologacao_v14 as b  # noqa: E402
from playwright.sync_api import sync_playwright  # noqa: E402
from PIL import Image  # noqa: E402

RAIZ, APP = b.RAIZ, b.APP
b.PRINTS = os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO_v18')
os.makedirs(b.PRINTS, exist_ok=True)
sql, exigir, caso, print_, entrar, campo, contexto = b.sql, b.exigir, b.caso, b.print_, b.entrar, b.campo, b.contexto
FOTO = '/tmp/foto_teste_v18.jpg'
if not os.path.exists(FOTO):
    Image.new('RGB', (1200, 900), (40, 120, 200)).save(FOTO, quality=90)
txt = lambda s: s.replace('\xa0', ' ').strip()  # noqa: E731
MATRIZ = sql("select id from unidades where nome = 'Matriz'")
TOTAL = int(sql(f"select count(*) from perguntas p join setores s on s.checklist = p.checklist where s.unidade_id = {MATRIZ} and s.nome = 'TI' and p.ativo"))


def nota_esperada(c, nc):
    """Mesma regra do app e do banco: C / (C + NC) x 10, N/A fora, 3 casas, meio para cima."""
    base = c + nc
    if base == 0:
        return '—'
    mil = (2 * c * 10000 + base) // (2 * base)
    return f'{mil // 1000},{mil % 1000:03d}'


def barra(x):
    el = x.locator('.progresso').last
    spans = el.locator('span')
    return txt(spans.nth(0).inner_text()), txt(el.locator('strong').inner_text())


def abrir_auto(x, nome):
    x.goto(f'{APP}/autoauditoria.html'); x.wait_for_selector('text=Abrir o formulário do setor')
    campo(x, 'Unidade').select_option(label='Matriz'); campo(x, 'Setor').select_option(label='TI'); campo(x, 'Seu nome').fill(nome)
    x.get_by_role('button', name='Abrir o formulário do setor').click(); x.wait_for_selector('.pergunta')


def abrir_oficial(x):
    x.goto(f'{APP}/index.html'); x.wait_for_selector('h1', timeout=20000); x.wait_for_timeout(2500)
    if x.get_by_role('button', name='Fazer uma Auto Auditoria').count():
        x.get_by_role('button', name='Fazer uma Auto Auditoria').click(); x.wait_for_selector('text=Selecione a unidade')
    x.get_by_role('button', name='Matriz').click()
    x.wait_for_selector('.item-setor'); x.get_by_label('Buscar setor').fill('TI')
    x.locator('.item-setor', has_text=re.compile('^TI\\b')).first.click()
    x.get_by_role('button', name=re.compile('Nova auditoria|Continuar auditoria')).click(); x.wait_for_selector('.pergunta')


def marcar(x, i, alt):
    x.locator('.pergunta').nth(i).get_by_role('button', name=alt, exact=True).click()


# padrao usado nos casos: 1 NC (pergunta 2), 2 N/A (perguntas 3 e 4), resto Conforme
def alternativa(i):
    return 'Não conforme' if i == 1 else ('N/A' if i in (2, 3) else 'Conforme')


def main():
    with sync_playwright() as p:
        nav = p.chromium.launch()
        for amb, perfil in (('desk', b.DESK), ('android', b.ANDROID)):
            ctx, x = contexto(nav, perfil)
            nome = f'Teste Barra {amb}'

            def t1():
                abrir_auto(x, nome)
                t, n = barra(x)
                exigir(t.startswith(f'0 de {TOTAL} respondidas · {TOTAL} pendentes'), t)
                exigir(n == '—', n)
                print_(x, f'auto_01_inicio_{amb}')
                return f'"{t}" · nota parcial "{n}" (banco: {TOTAL} perguntas no checklist do setor)'
            caso('1', 'Quantidade total de perguntas', amb, 'total igual ao checklist, nota vazia', t1)

            def t2():
                vistos = []
                for i in range(3):
                    marcar(x, i, 'Conforme')
                    t, _ = barra(x)
                    exigir(t.startswith(f'{i + 1} de {TOTAL} respondidas · {TOTAL - i - 1} pendentes'), t)
                    vistos.append(t.split(' · ')[0] + ' / ' + t.split(' · ')[1])
                return 'a cada resposta: ' + '; '.join(vistos)
            caso('2/3', 'Respondidas e pendentes em tempo real', amb, 'contadores mudam a cada clique', t2)

            def t4():
                passos = []
                marcar(x, 1, 'Não conforme')           # 2 C, 1 NC
                t, n = barra(x); exigir(n == nota_esperada(2, 1), f'{n} x {nota_esperada(2, 1)}'); passos.append(f'2C+1NC={n}')
                marcar(x, 1, 'Conforme')               # troca de resposta: 3 C
                t, n = barra(x); exigir(n == nota_esperada(3, 0) and '3 de' in t, f'{t} {n}'); passos.append(f'troca NC→C={n}')
                marcar(x, 1, 'Não conforme')           # volta: 2 C, 1 NC
                t, n = barra(x); exigir(n == nota_esperada(2, 1) and '3 de' in t, f'{t} {n}'); passos.append(f'volta C→NC={n}')
                return '; '.join(passos) + ' (iguais à fórmula C ÷ (C+NC) × 10)'
            caso('4/5', 'Nota parcial e critérios de pontuação', amb, 'nota muda com cada resposta, inclusive ao trocar', t4)

            def t6():
                # estado: P1 C, P2 NC, P3 C (2 C, 1 NC)
                marcar(x, 3, 'N/A')                     # pergunta nova em N/A: nota nao muda
                t, n = barra(x)
                exigir(n == nota_esperada(2, 1), f'N/A em pergunta nova mudou a nota: {n}')
                exigir('4 de' in t and '1 N/A' in t and f'{TOTAL - 4} pendentes' in t, t)
                marcar(x, 2, 'N/A')                     # P3 de Conforme para N/A: sai um C da conta -> 1 C, 1 NC
                t2, n2 = barra(x)
                exigir(n2 == nota_esperada(1, 1) and '4 de' in t2 and '2 N/A' in t2, f'{t2} {n2}')
                return (f'N/A numa pergunta nova: nota continua {n} e conta como respondida ("{t.split(" · ")[0]}"); '
                        f'trocar um Conforme por N/A tira o item da conta: {n} → {n2} (1 C ÷ (1 C + 1 NC))')
            caso('6', 'Tratamento das respostas N/A', amb, 'N/A conta como respondida e não entra na nota', t6)

            def t_so_na():
                y_ctx, y = contexto(nav, perfil)
                abrir_auto(y, f'{nome} NA')
                marcar(y, 0, 'N/A'); marcar(y, 1, 'N/A')
                t, n = barra(y)
                y_ctx.close()
                exigir(n == '—' and t.startswith(f'2 de {TOTAL}'), f'{t} {n}')
                return f'só N/A: "{t.split(" · ")[0]}", nota parcial "—" (igual à Auditoria do Mês)'
            caso('6b', 'Só respostas N/A', amb, 'nota parcial vazia', t_so_na)

            def t_fixa():
                x.locator('.pergunta').nth(TOTAL // 2).scroll_into_view_if_needed(); x.wait_for_timeout(400)
                bx = x.locator('.progresso').last.bounding_box(); vh = x.viewport_size['height']
                exigir(bx and bx['y'] >= 0 and bx['y'] + bx['height'] <= vh + 1 and bx['y'] > vh * 0.6, f'barra fora da tela: {bx} vh={vh}')
                print_(x, f'auto_02_barra_fixa_{amb}')
                return f'no meio do formulário a barra fica no rodapé da tela (y={int(bx["y"])} de {vh}px)'
            caso('7', 'Barra sempre visível no rodapé', amb, 'fixa ao rolar, no computador e no celular', t_fixa)

            def t8():
                for i in range(TOTAL):
                    if i >= 4:
                        marcar(x, i, alternativa(i))
                x.locator('.pergunta').nth(1).locator('input[capture]').set_input_files(FOTO)
                x.locator('.pergunta').nth(1).locator('.foto-miniatura').first.wait_for(timeout=20000)
                t, n_tela = barra(x)
                c, nc, na = TOTAL - 3, 1, 2
                exigir(t.startswith(f'{TOTAL} de {TOTAL} respondidas · 0 pendentes') and '1 foto(s)' in t, t)
                exigir(n_tela == nota_esperada(c, nc), f'{n_tela} x {nota_esperada(c, nc)}')
                print_(x, f'auto_03_completo_{amb}')
                x.get_by_role('button', name='Concluir e registrar a autoauditoria').last.click()
                x.wait_for_selector('text=Autoauditoria registrada', timeout=60000)
                r = sql(f"select replace(to_char(nota, 'FM990.000'), '.', ','), qtd_conforme, qtd_nao_conforme, qtd_na, "
                        f"(select count(*) from respostas where auditoria_id = a.id), (select count(*) from imagens where auditoria_id = a.id) "
                        f"from auditorias a where colaborador_nome = '{nome}'").split('|')
                exigir(r[0] == n_tela, f'nota gravada {r[0]} x tela {n_tela}')
                exigir(r[1:] == [str(c), str(nc), str(na), str(TOTAL), '1'], r)
                final = txt(x.locator('.nota-grande').inner_text())
                exigir(final == n_tela, f'tela final {final}')
                print_(x, f'auto_04_registrada_{amb}')
                return f'nota parcial no fim = {n_tela}; banco gravou {r[0]} ({c} C, {nc} NC, {na} N/A, {TOTAL} respostas, 1 foto); tela final {final}'
            caso('8', 'Persistência das respostas e da nota', amb, 'nota gravada pelo servidor = nota parcial', t8)

            def t9():
                entrar(x, 'edison.admin')
                abrir_oficial(x)
                for i in range(5):
                    marcar(x, i, alternativa(i))
                to, no = barra(x)
                ctx2, y = contexto(nav, perfil)
                abrir_auto(y, f'{nome} comparação')
                for i in range(5):
                    marcar(y, i, alternativa(i))
                ta, na_ = barra(y)
                ctx2.close()
                exigir(no == na_ == nota_esperada(2, 1), f'oficial {no} x auto {na_}')
                exigir(to.split(' · ')[0] == ta.split(' · ')[0], f'{to} x {ta}')
                print_(x, f'auto_05_oficial_mesmas_respostas_{amb}')
                return f'mesmas 5 respostas: oficial "{to}" nota {no} · autoauditoria "{ta.split(" · ")[0]} · {ta.split(" · ")[1]}" nota {na_}'
            caso('9', 'Comparação com a Auditoria do Mês', amb, 'mesma contagem e mesma nota parcial', t9)
            ctx.close()
        nav.close()

    json.dump({'casos': b.resultados, 'erros_js': b.erros_js}, open(os.path.join(RAIZ, 'testes/homologacao/resultados_v18_auto.json'), 'w'), ensure_ascii=False, indent=1)
    ap = sum(1 for r in b.resultados if r['status'] == 'APROVADO')
    print(f'\n{ap}/{len(b.resultados)} APROVADOS · erros de JavaScript: {len(b.erros_js)}')
    for r in b.resultados:
        print(' ', r['status'], r['grupo'], r['ambiente'], '|', r['obs'][:300])
    for e in b.erros_js[:10]:
        print('  JS:', e)


if __name__ == '__main__':
    main()
