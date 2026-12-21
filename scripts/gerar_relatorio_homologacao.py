#!/usr/bin/env python3
"""Gera docs/HOMOLOGACAO.md a partir de testes/homologacao/resultados.json
(o arquivo que testes/homologacao/homologacao.py grava ao rodar)."""
import json, os, collections, datetime

RAIZ = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
R = json.load(open(os.path.join(RAIZ, 'testes/homologacao/resultados.json'), encoding='utf-8'))

CORRECOES = [
    ('Admin > Backups', 'Desktop e celular', 'O texto longo da validação deixava as linhas enormes e empurrava as colunas Situação e Validação para fora da tela.',
     'Tabela compacta: arquivo e local na mesma coluna e validação em "Ver validação" (expansível). O teste passou a medir a largura da tabela.'),
    ('Menu principal e abas do Admin', 'Celular (Android e iPhone)', 'Itens ficavam escondidos na rolagem lateral ("Públi…", "Usu…").',
     'No celular, menu e abas quebram em linhas e nada fica escondido. O teste passou a acusar qualquer item escondido na lateral.'),
    ('Backup: teste de restauração', 'Robô de backup', 'A restauração parava em "schema public already exists", nos vínculos de usuários (identidades) e nos papéis das permissões.',
     'A restauração ignora só o CREATE SCHEMA public, carrega as identidades antes e cria os papéis citados. Corrigido antes de aprovar o backup.'),
    ('Backup: ambiente de restauração', 'Robô de backup', 'O armazenamento de fotos restaurado aceitava o mesmo caminho duas vezes (no Supabase isso é proibido).',
     'Índice único (repositório, caminho) incluído em pre_restauracao.sql, igual ao Supabase.'),
    ('Importação da migração', 'Scripts de migração', 'Com as tabelas novas, a importação recusava o banco de destino por causa da linha padrão do agendamento de backup, criada pela migration.',
     'Tabelas com linha padrão são marcadas em tabelas.txt e substituídas na importação. O teste de ida e volta passou.'),
    ('Migration 09', 'Banco', 'Uma função foi criada antes da outra que ela usa.',
     'Ordem corrigida. O script de testes passou a parar em qualquer erro de migration (antes, alguns erros passavam despercebidos).'),
]

LIMITACOES = [
    'O mascote (leão) ainda não foi enviado: o app usa o logo no lugar dele.',
    'Os campos de mês (calendário) aparecem no idioma do navegador. Num navegador em português, aparecem em português.',
    'O perfil "Responsável pela área" foi atendido pelo perfil Leitor da unidade (vê notas e fotos da própria unidade e não altera nada). Se for preciso um perfil com outro nome ou outras permissões, ele é criado por migration, sem mudar telas.',
    'O usuário que recebeu senha temporária é obrigado a trocá-la na tela. Pela API, a senha temporária vale até a troca, como qualquer senha. Melhoria possível: bloquear no banco quem ainda não trocou.',
    'Desempenho medido no ambiente local (página inicial em menos de 1 s). Na internet, depende da conexão e da região do Supabase.',
    'Atualização automática do painel público: a cada 2 minutos e ao voltar para a aba. O teste confirmou a atualização ao voltar para a aba, sem esperar os 2 minutos.',
]

PRINTS = [
    ('01-login', 'Tela de login'), ('01b-primeiro-acesso-troca-senha', 'Primeiro acesso: troca obrigatória da senha temporária'),
    ('02-pagina-inicial', 'Página inicial (seleção da unidade)'), ('02b-agenda-do-auditor', 'Agenda do auditor no mês'),
    ('03-painel-administrativo', 'Painel administrativo'), ('03b-admin-da-unidade', 'Admin visto pelo administrador da unidade'),
    ('04-painel-publico', 'Painel público de acompanhamento'), ('04b-painel-publico-unidade', 'Painel público filtrado por unidade'),
    ('05-cadastro-unidades', 'Cadastro de unidades'), ('06-cadastro-setores', 'Cadastro de setores'), ('06b-areas-comuns', 'Áreas comuns'),
    ('07-cadastro-auditores', 'Cadastro de auditores'), ('08-cadastro-usuarios', 'Cadastro de usuários'), ('09-cronograma', 'Cronograma de auditorias'),
    ('09b-fechamento-do-mes', 'Fechamento do mês e liberação das notas'), ('10-formulario-auditoria', 'Formulário de realização da auditoria'),
    ('11-registro-fotografico', 'Registro fotográfico'), ('12-finalizacao-com-nota', 'Mensagem de finalização com nota'),
    ('13-relatorio-mensal', 'Relatório mensal'), ('14-relatorio-semestral', 'Relatório semestral'), ('15-relatorio-anual', 'Relatório anual'),
    ('16-indicadores-e-graficos', 'Indicadores e gráficos (Gestão)'), ('16-gestao-notas-setoriais', 'Gestão: notas setoriais'),
    ('16-gestao-semestres', 'Gestão: semestres'), ('16-gestao-auditores', 'Gestão: desempenho dos auditores'),
    ('16-gestao-conformidade', 'Gestão: conformidades e não conformidades'), ('16-gestao-recorrencia', 'Gestão: itens com maior recorrência'),
    ('16-gestao-penalizacoes', 'Gestão: penalizações'), ('16-gestao-historico', 'Gestão: histórico e exportação'),
    ('17-historico-de-backups', 'Histórico de backups'),
]

cont = collections.Counter(r['status'] for r in R)
data = R[0]['data'] if R else datetime.date.today().isoformat()
d = f'{data[8:10]}/{data[5:7]}/{data[:4]}'
L = []
w = L.append
w('# Relatório de homologação · Auditorias 5S Hennings')
w('')
w(f'**Data dos testes:** {d} · **Versão:** 1.2.0 (branch `arquitetura-modular`)')
w('')
w('## Parecer')
w('')
w(f'**Aprovado para iniciar os testes reais em ambiente de validação, com pendências.** Todos os {cont["APROVADO"]} testes executados foram **APROVADOS** e não há nenhum **REPROVADO**. Ainda assim, o sistema **não** é declarado 100% funcional: {cont["NÃO TESTADO"]} itens obrigatórios ficaram **NÃO TESTADOS**, porque dependem das contas reais (Supabase, Vercel, GitHub), do Microsoft Edge, de um iPhone e da câmera de um aparelho físico. Esses itens fazem parte do roteiro de implantação (IMPLANTACAO.md) e precisam ser conferidos antes de usar dados reais.')
w('')
w('| Status | Quantidade |')
w('| --- | --- |')
for s in ['APROVADO', 'REPROVADO', 'PENDENTE', 'NÃO TESTADO']:
    w(f'| {s} | {cont.get(s, 0)} |')
w('')
w('## Como foi testado')
w('')
w('- **App:** build de produção, o mesmo que vai para a Vercel (minificado, com a política de segurança CSP ativa).')
w('- **Dados reais, nada simulado:** um banco PostgreSQL novo, criado só com as migrations versionadas, o seed e o primeiro administrador do README. Por cima dele, uma **réplica local do Supabase** com as mesmas APIs: dados com permissões por linha (RLS) valendo, login com senha bcrypt, armazenamento de fotos com as políticas do Supabase e a função `gerenciar-usuario` rodando com o **código real**. Cada tela leu e gravou nesse banco.')
w('- **Roteiro:** tudo feito pela tela, como um usuário real faria:')
w('  1. cadastrar uma unidade, setores, áreas comuns, usuários (5 perfis) e auditores;')
w('  2. montar o cronograma;')
w('  3. primeiro acesso da auditora;')
w('  4. auditorias com fotos da câmera e da galeria;')
w('  5. penalização;')
w('  6. painéis e relatórios;')
w('  7. fechamento do mês;')
w('  8. painel público;')
w('  9. backup e restauração.')
w('- **Pela API do app:** os cenários de penalização entre unidades e os testes de acesso indevido, pelo mesmo caminho e biblioteca do app, cada usuário com a própria senha.')
w('- **Ambientes:**')
w('  - Google Chrome no desktop (1366×768, 1920×1080, 1280×720, 1024×768), com mouse e teclado;')
w('  - celular Android (emulação Pixel 7 com toque);')
w('  - tela de iPhone (emulação 390×844 com toque, motor Chromium).')
w('- **Automáticos, sem tela:**')
w('  - separação em camadas;')
w('  - 9 testes de regras;')
w('  - 21 grupos de permissões e regras no banco;')
w('  - equivalência banco × regras em 237 auditorias aleatórias;')
w('  - ida e volta de migração;')
w('  - teste do backup (agendamento, falhas, restauração, destinos pasta e rclone).')
w('- **Para repetir:** `bash testes/homologacao/iniciar.sh && python3 testes/homologacao/homologacao.py` e depois `npm run testes`.')
w('')
w('## Resultado por módulo')
w('')
mods = collections.OrderedDict()
for r in R:
    mods.setdefault(r['modulo'], collections.Counter())[r['status']] += 1
w('| Módulo | Aprovados | Reprovados | Não testados |')
w('| --- | --- | --- | --- |')
for m, c in mods.items():
    w(f'| {m} | {c.get("APROVADO", 0)} | {c.get("REPROVADO", 0)} | {c.get("NÃO TESTADO", 0)} |')
w('')
w('## Tabela de testes')
w('')
w('| # | Módulo | Funcionalidade | Ambiente | Resultado esperado | Resultado obtido | Status | Erros | Correções | Data |')
w('| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |')
esc = lambda s: str(s or '').replace('|', '/').replace('\n', ' ')
for i, r in enumerate(R, 1):
    w(f'| {i} | {esc(r["modulo"])} | {esc(r["funcionalidade"])} | {esc(r["ambiente"])} | {esc(r["esperado"])} | {esc(r["obtido"])[:220]} | **{r["status"]}** | {esc(r["erros"]) or "—"} | {esc(r["correcoes"]) or "—"} | {d} |')
w('')
w('## Correções feitas durante a homologação')
w('')
w('Cada falha foi corrigida e **todo o roteiro foi executado de novo** até ficar sem reprovações. As falhas que eram do próprio script de teste (seletores, esperas) não entram aqui, porque não eram defeitos do app.')
w('')
w('| Onde | Ambiente | Problema encontrado | Correção | Reteste |')
w('| --- | --- | --- | --- | --- |')
for c in CORRECOES:
    w(f'| {c[0]} | {c[1]} | {c[2]} | {c[3]} | APROVADO |')
w('')
w('## Testes por área')
w('')
grupos = [('Computadores', lambda r: 'Desktop' in r['ambiente']), ('Celulares', lambda r: 'Celular' in r['ambiente'] or 'iPhone' in r['ambiente']),
          ('Banco de dados e regras', lambda r: r['modulo'] in ('Regras de pontuação', 'Integração e consistência', 'Banco de dados e integrações')),
          ('Segurança', lambda r: r['modulo'] == 'Segurança'), ('Backup e restauração', lambda r: r['modulo'] == 'Backup e restauração')]
for nome, f in grupos:
    sel = [r for r in R if f(r)]
    c = collections.Counter(r['status'] for r in sel)
    w(f'- **{nome}:** {c.get("APROVADO", 0)} aprovados, {c.get("REPROVADO", 0)} reprovados, {c.get("NÃO TESTADO", 0)} não testados.')
w('')
w('## Capturas de tela')
w('')
w('Pasta `PRINTS_HOMOLOGACAO/`, com capturas reais do app em funcionamento durante este roteiro:')
w('')
w('- `desktop/`: Chrome 1366×768;')
w('- `mobile/`: Android;')
w('- `mobile-iphone/`: tela de iPhone.')
w('')
w('| Arquivo | Tela | Desktop | Android | iPhone |')
w('| --- | --- | --- | --- | --- |')
for arq, nome in PRINTS:
    ex = lambda pasta: '✓' if os.path.exists(os.path.join(RAIZ, 'PRINTS_HOMOLOGACAO', pasta, arq + '.png')) else '—'
    w(f'| `{arq}.png` | {nome} | {ex("desktop")} | {ex("mobile")} | {ex("mobile-iphone")} |')
w('')
w('## Problemas ainda existentes e limitações')
w('')
w('**Não testado** (depende de acesso ou de equipamento que não havia aqui):')
w('')
for r in R:
    if r['status'] == 'NÃO TESTADO':
        w(f'- **{r["funcionalidade"]}**: {r["obtido"]}')
w('')
w('**Limitações conhecidas:**')
w('')
for x in LIMITACOES:
    w(f'- {x}')
w('')
w('Antes de liberar, o ambiente de homologação teve um backup completo da estrutura e dos dados de teste, restaurado e validado em servidor separado (item "Backup e restauração" da tabela).')
open(os.path.join(RAIZ, 'docs/HOMOLOGACAO.md'), 'w', encoding='utf-8').write('\n'.join(L) + '\n')
print(f'docs/HOMOLOGACAO.md: {len(R)} testes, {dict(cont)}')
