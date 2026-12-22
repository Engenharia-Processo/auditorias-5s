# Homologação v1.4.0 — Usuários, autenticação e controle de acessos

Ambiente: homologação local (réplica do Supabase com banco Postgres 16, login, função de servidor e regras reais). **Nada foi publicado em produção.**

## Resumo

| Bateria | Resultado |
| --- | --- |
| Testes de permissões no banco (novos, grupos 0 a 14) | **14/14 aprovados** |
| Testes de segurança e regras existentes (01, 05, 06) | aprovados, sem regressão |
| Equivalência das notas (237 auditorias aleatórias) | OK |
| Migração de dados, ida e volta (28 tabelas) | OK |
| Backup e restauração | OK |
| Conversão dos perfis antigos (admin, admin local, gestor, leitor, consulta, auditor) | conferida |
| Homologação v1.4 no navegador (desktop e Android) | **17/17 aprovados**, 0 erros de JavaScript |
| Regressão v1.2 no navegador | 79 aprovados, 0 reprovados, 6 não testados (os mesmos de antes) |
| Regressão v1.3 no navegador | 22/22 aprovados |
| Testes automáticos no GitHub (branch homologacao-v1.4.0) | aprovados |

## Os 10 testes obrigatórios

| # | Teste | Onde | Resultado |
| --- | --- | --- | --- |
| 1 | Administrador principal acessa todas as funções administrativas | banco grupo 1; navegador casos 1 e 4 | APROVADO |
| 2 | Analista não acessa o gerenciamento de usuários sem autorização | banco grupo 2; navegador casos 6 e 7 | APROVADO |
| 3 | Auditor não acessa funções administrativas sem autorização | banco grupo 3; navegador caso 16 | APROVADO |
| 4 | Analista não modifica as próprias permissões | banco grupo 4; navegador caso 7 | APROVADO |
| 5 | Auditor não modifica as próprias permissões | banco grupo 5 | APROVADO |
| 6 | Ninguém concede permissões sem autorização | banco grupo 6 (permissão que não tem, administrativa, exclusiva, unidade alheia, principal) | APROVADO |
| 7 | Principal altera qualquer permissão individual | banco grupo 7; navegador caso 9 | APROVADO |
| 8 | Principal libera e bloqueia unidades | banco grupo 8; navegador casos 8 e 9 | APROVADO |
| 9 | Alterações administrativas registradas | banco grupo 9; navegador caso 13 | APROVADO |
| 10 | Permissões continuam valendo após novo login | banco grupo 10; navegador caso 10 | APROVADO |

Testes extras: inativo e bloqueado não fazem login (11); principal protegido em qualquer caminho (12); a senha temporária precisa ser trocada de verdade (13); nada exposto ao acesso anônimo (14).

## Casos no navegador

| # | Grupo | Caso | Ambiente | Situação | Evidência |
| --- | --- | --- | --- | --- | --- |
| 1 | Administrador principal | Identificação e acesso a todas as funções administrativas | desk | APROVADO | 16 abas no Admin; principal = edison.admin |
| 2 | Administrador principal | Principal protegido na tela | desk | APROVADO | sem tipo, situação, unidades ou permissões editáveis |
| 3 | Permissões | Relação das permissões disponíveis | desk | APROVADO | 22 permissões; administrativas: 7 |
| 4 | Gerenciamento individual | Cadastro de Analista com login, senha inicial, unidade e permissão | desk | APROVADO | Analista · Matriz · Relatórios · troca de senha obrigatória |
| 5 | Primeiro acesso | Senha genérica com troca obrigatória (Analista) | desk | APROVADO | troca obrigatória; depois só Relatórios e Público no menu |
| 6 | Controle dos Analistas | Analista não acessa Admin, Gestão nem Premiações sem autorização | desk | APROVADO | bloqueadas: admin.html, painel.html, premiacoes.html; vê só as próprias 1 permissão(ões) |
| 7 | Segurança | Analista não eleva as próprias permissões chamando o servidor direto | desk | APROVADO | listar usuários HTTP 403; alterar a si mesmo HTTP 403; criar usuário HTTP 403; gravar permissão direto HTTP 403 |
| 8 | Liberação de unidades | Analista vê só a unidade liberada | desk | APROVADO | unidades no relatório: ['Todas', 'Matriz'] |
| 9 | Gerenciamento individual | Principal libera permissão e troca a unidade | desk | APROVADO | +Gestão; Matriz → Unidade Fabril |
| 10 | Permissões | Permissões continuam valendo após novo login | desk | APROVADO | menus ['Gestão', 'Relatórios', 'Público']; unidades ['Todas (consolidado)', 'Unidade Fabril'] |
| 11 | Segurança | Usuário bloqueado ou inativo não consegue fazer login | desk | APROVADO | bloqueado não entra; desbloqueado volta com as mesmas permissões |
| 12 | Gerenciamento individual | Redefinição de senha | desk | APROVADO | senha temporária nova; troca obrigatória de novo |
| 13 | Registro | Alterações administrativas registradas | desk | APROVADO | 4 alterações registradas com responsável e data; última: ["gestao.consultar", "relatorios.consultar"] |
| 14 | Controle dos Analistas | Analista com Cronograma vê só essa aba no Admin | desk | APROVADO | abas do Admin: ['Cronograma', 'Versões']; menus: ['Gestão', 'Premiações', 'Admin', 'Público'] |
| 15 | Controle dos Analistas | Analista só com Relatórios (sem fotos) | desk | APROVADO | só Relatórios; fotos desligadas sem "Detalhes e fotos" |
| 16 | Controle dos Auditores | Auditor não acessa funções administrativas | android | APROVADO | Admin bloqueado; servidor recusa; vê só o próprio usuário |
| 17 | Responsividade | Cadastro de usuários e permissões no celular | android | APROVADO | largura da página 412px em tela de 412px |

Detalhes da estrutura, da lista de permissões e da identificação do administrador principal: `docs/PERMISSOES.md`.
