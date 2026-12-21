# Relatório de homologação · Auditorias 5S Hennings

**Data dos testes:** 21/12/2026 · **Versão:** 1.2.0 (branch `arquitetura-modular`)

## Parecer

**Aprovado para iniciar os testes reais em ambiente de validação, com pendências.** Todos os 79 testes executados foram **APROVADOS** e não há nenhum **REPROVADO**. Ainda assim, o sistema **não** é declarado 100% funcional: 6 itens obrigatórios ficaram **NÃO TESTADOS**, porque dependem das contas reais (Supabase, Vercel, GitHub), do Microsoft Edge, de um iPhone e da câmera de um aparelho físico. Esses itens fazem parte do roteiro de implantação (IMPLANTACAO.md) e precisam ser conferidos antes de usar dados reais.

| Status | Quantidade |
| --- | --- |
| APROVADO | 79 |
| REPROVADO | 0 |
| PENDENTE | 0 |
| NÃO TESTADO | 6 |

## Como foi testado

- **App:** build de produção, o mesmo que vai para a Vercel (minificado, com a política de segurança CSP ativa).
- **Dados reais, nada simulado:** um banco PostgreSQL novo, criado só com as migrations versionadas, o seed e o primeiro administrador do README. Por cima dele, uma **réplica local do Supabase** com as mesmas APIs: dados com permissões por linha (RLS) valendo, login com senha bcrypt, armazenamento de fotos com as políticas do Supabase e a função `gerenciar-usuario` rodando com o **código real**. Cada tela leu e gravou nesse banco.
- **Roteiro:** tudo feito pela tela, como um usuário real faria:
  1. cadastrar uma unidade, setores, áreas comuns, usuários (5 perfis) e auditores;
  2. montar o cronograma;
  3. primeiro acesso da auditora;
  4. auditorias com fotos da câmera e da galeria;
  5. penalização;
  6. painéis e relatórios;
  7. fechamento do mês;
  8. painel público;
  9. backup e restauração.
- **Pela API do app:** os cenários de penalização entre unidades e os testes de acesso indevido, pelo mesmo caminho e biblioteca do app, cada usuário com a própria senha.
- **Ambientes:**
  - Google Chrome no desktop (1366×768, 1920×1080, 1280×720, 1024×768), com mouse e teclado;
  - celular Android (emulação Pixel 7 com toque);
  - tela de iPhone (emulação 390×844 com toque, motor Chromium).
- **Automáticos, sem tela:**
  - separação em camadas;
  - 9 testes de regras;
  - 21 grupos de permissões e regras no banco;
  - equivalência banco × regras em 237 auditorias aleatórias;
  - ida e volta de migração;
  - teste do backup (agendamento, falhas, restauração, destinos pasta e rclone).
- **Para repetir:** `bash testes/homologacao/iniciar.sh && python3 testes/homologacao/homologacao.py` e depois `npm run testes`.

## Resultado por módulo

| Módulo | Aprovados | Reprovados | Não testados |
| --- | --- | --- | --- |
| Autenticação | 3 | 0 | 1 |
| Navegação | 1 | 0 | 0 |
| Cadastros | 6 | 0 | 0 |
| Cronograma | 4 | 0 | 0 |
| Segurança | 30 | 0 | 0 |
| Realização das auditorias | 3 | 0 | 0 |
| Regras de pontuação | 8 | 0 | 0 |
| Banco de dados e integrações | 1 | 0 | 1 |
| Compatibilidade | 8 | 0 | 3 |
| Painel público | 7 | 0 | 0 |
| Integração e consistência | 1 | 0 | 0 |
| Painel administrativo | 3 | 0 | 0 |
| Relatórios | 1 | 0 | 0 |
| Backup e restauração | 2 | 0 | 1 |
| Qualidade | 1 | 0 | 0 |

## Tabela de testes

| # | Módulo | Funcionalidade | Ambiente | Resultado esperado | Resultado obtido | Status | Erros | Correções | Data |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Autenticação | Senha errada é recusada | Desktop · Chrome 1366×768 | mensagem de usuário ou senha incorretos, sem entrar | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 2 | Autenticação | Login do administrador geral só com teclado (Tab/Enter) | Desktop · Chrome 1366×768 | entra no aplicativo | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 3 | Navegação | Página inicial carrega rápido | Desktop · Chrome 1366×768 | até 3 s após o login | 0.7 s | **APROVADO** | — | — | 21/12/2026 |
| 4 | Cadastros | Inclusão e edição de unidade | Desktop · Chrome 1366×768 | gravada no banco, com regra de penalização padrão | unidade criada, renomeada e com regra padrão de penalização | **APROVADO** | — | — | 21/12/2026 |
| 5 | Cadastros | Inclusão, edição e desativação de setores | Desktop · Chrome 1366×768 | gravados no banco; desativado continua no histórico | 6 setores incluídos; Depósito HML desativado | **APROVADO** | — | — | 21/12/2026 |
| 6 | Cadastros | Áreas comuns criadas automaticamente pela classificação | Desktop · Chrome 1366×768 | 2 áreas comuns na unidade | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 7 | Cadastros | Inclusão de usuários (5 perfis) pela função de servidor | Desktop · Chrome 1366×768 | usuários criados, senha temporária exibida uma vez | 5 usuários criados pela função de servidor, com senha temporária | **APROVADO** | — | — | 21/12/2026 |
| 8 | Cadastros | Inclusão de auditores com unidades autorizadas | Desktop · Chrome 1366×768 | auditor gravado com as unidades | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 9 | Cadastros | Formulários e filtros atualizados com a unidade nova | Desktop · Chrome 1366×768 | unidade nova disponível nos filtros sem mexer em código | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 10 | Cronograma | Criar, trocar auditor, reagendar e cancelar | Desktop · Chrome 1366×768 | gravado no banco com histórico de reagendamento | 5 agendamentos criados; auditor trocado, 1 reagendado, 1 cancelado | **APROVADO** | — | — | 21/12/2026 |
| 11 | Autenticação | Primeiro acesso com troca obrigatória da senha temporária | Desktop · Chrome 1366×768 | nova senha gravada (hash) e acesso liberado | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 12 | Segurança | Senha não é armazenada em texto aberto | Desktop · Chrome 1366×768 | apenas hash bcrypt no provedor de login | hash bcrypt ($2…), sem a senha em texto | **APROVADO** | — | — | 21/12/2026 |
| 13 | Cronograma | Agenda do auditor mostra os agendamentos do mês | Desktop · Chrome 1366×768 | agendamentos de Ana visíveis | 4 itens na agenda | **APROVADO** | — | — | 21/12/2026 |
| 14 | Realização das auditorias | Auditoria completa com 7 não conformidades, observações e 4 fotos (galeria + câmera) | Desktop · Chrome 1366×768 | nota calculada pelo banco, igual à exibida; fotos gravadas e vinculadas | nota 7.308 (= 19/26 × 10), exibida 7,308, 4 fotos gravadas; rascunho sobreviveu ao recarregar | **APROVADO** | — | — | 21/12/2026 |
| 15 | Regras de pontuação | Penalização coletiva aplicada a outra área da mesma unidade (via tela) | Desktop · Chrome 1366×768 | nota final 9,000 com penalização de 1 ponto | nota 10,000 → nota final 9,000 (−1: Banheiro HML 1 abaixo de 8) | **APROVADO** | — | — | 21/12/2026 |
| 16 | Banco de dados e integrações | Falha de conexão no envio e nova tentativa | Desktop · Chrome 1366×768 | aviso claro, respostas preservadas, envio depois | sem conexão: aviso e nada perdido; com conexão: finalizada (10,000 → 9,000, outra área comum também é penalizada) | **APROVADO** | — | — | 21/12/2026 |
| 17 | Compatibilidade | Responder perguntas pelo teclado (Tab/Espaço) | Desktop · Chrome 1366×768 | resposta marcada pelo teclado | respostas por teclado; nota final 8,706 | **APROVADO** | — | — | 21/12/2026 |
| 18 | Cronograma | Auditorias concluídas vinculadas ao cronograma (status Realizada) | Desktop · Chrome 1366×768 | 4 agendamentos realizados e vinculados | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 19 | Painel público | Atualização automática após conclusão das auditorias | Desktop · Chrome 1366×768 | setores concluídos aparecem sem recarregar | sem recarregar a página: 4 setores passaram para Concluído (antes 4 agendados) | **APROVADO** | — | — | 21/12/2026 |
| 20 | Painel público | Notas ocultas até a liberação do mês | Desktop · Chrome 1366×768 | notas "Aguardando" enquanto não liberadas | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 21 | Regras de pontuação | Nenhuma área comum abaixo de 8 (CMS) | API do app (supabase-js) + banco real | nenhuma penalização; nota final = nota | área comum 8.846 → 8.846; operacional 9.492 → 9.492 | **APROVADO** | — | — | 21/12/2026 |
| 22 | Regras de pontuação | Uma área comum abaixo de 8 - ocorrência somente na Fábrica | API do app (supabase-js) + banco real | Fábrica: demais áreas −1, área causadora sem desconto; Matriz sem penalização | Fábrica causadora 5 (pen 0); operacional 10 → 9; Matriz operacional pen 0 | **APROVADO** | — | — | 21/12/2026 |
| 23 | Regras de pontuação | Duas ou mais áreas comuns abaixo de 8 (Matriz) | API do app (supabase-js) + banco real | demais áreas perdem 1 ponto UMA única vez; as duas causadoras sem desconto | causadoras 6.154/6.923 pen 0/0; demais pen 1, 1, 1 | **APROVADO** | — | — | 21/12/2026 |
| 24 | Regras de pontuação | Ocorrências simultâneas em unidades diferentes | API do app (supabase-js) + banco real | cada unidade penalizada uma vez, de forma independente | Matriz demais −1; Fábrica demais −1 e −1 | **APROVADO** | — | — | 21/12/2026 |
| 25 | Regras de pontuação | Notas originais preservadas | API do app (supabase-js) + banco real | nota original intacta; nota final = nota − penalização | Matriz operacional nota 8.983, final 7.983; suporte nota 10, final 9 | **APROVADO** | — | — | 21/12/2026 |
| 26 | Regras de pontuação | Ocorrências somente na Matriz (após cancelar a causadora da Fábrica) | API do app (supabase-js) + banco real | Fábrica volta a 0 automaticamente; Matriz continua −1 | cancelamento ok; Fábrica pen 0; Matriz pen 1 | **APROVADO** | — | — | 21/12/2026 |
| 27 | Regras de pontuação | Unidade sem ocorrência não é afetada pelas outras (CMS) | API do app (supabase-js) + banco real | CMS sem penalização em todo o processo | pen 0 | **APROVADO** | — | — | 21/12/2026 |
| 28 | Integração e consistência | Visão do painel = valor gravado | API do app (supabase-js) + banco real | mesmas notas na visão e na tabela | 8.983/1/7.983; 10/1/9 | **APROVADO** | — | — | 21/12/2026 |
| 29 | Segurança | Auditor só vê as próprias unidades | API do app (supabase-js) + banco real | somente Matriz e Homologação | unidades visíveis: 1, 4 | **APROVADO** | — | — | 21/12/2026 |
| 30 | Segurança | Auditor não registra auditoria em unidade não autorizada | API do app (supabase-js) + banco real | recusado | recusado: Voce nao tem permissao para registrar auditorias nesta unidade. | **APROVADO** | — | — | 21/12/2026 |
| 31 | Segurança | Nota não pode ser alterada pelo navegador | API do app (supabase-js) + banco real | recusado ou 0 linhas | recusado: 42501 | **APROVADO** | — | — | 21/12/2026 |
| 32 | Segurança | Auditor não fecha o mês | API do app (supabase-js) + banco real | recusado | recusado | **APROVADO** | — | — | 21/12/2026 |
| 33 | Segurança | Administrador da unidade só vê a sua unidade | API do app (supabase-js) + banco real | somente a unidade administrada | unidades: 4 | **APROVADO** | — | — | 21/12/2026 |
| 34 | Segurança | Administrador da unidade não agenda em outra unidade | API do app (supabase-js) + banco real | recusado | recusado | **APROVADO** | — | — | 21/12/2026 |
| 35 | Segurança | Administrador da unidade não cria administrador geral | API do app (supabase-js) + banco real | recusado pela função de servidor | recusado | **APROVADO** | — | — | 21/12/2026 |
| 36 | Segurança | Somente o administrador geral altera o backup | API do app (supabase-js) + banco real | recusado | recusado | **APROVADO** | — | — | 21/12/2026 |
| 37 | Segurança | Leitor (responsável da área) não altera cadastros | API do app (supabase-js) + banco real | recusado ou 0 linhas | 0 linha(s) | **APROVADO** | — | — | 21/12/2026 |
| 38 | Segurança | Leitor só vê a própria unidade | API do app (supabase-js) + banco real | somente Homologação | 4 | **APROVADO** | — | — | 21/12/2026 |
| 39 | Segurança | Usuário de consulta não acessa fotografias | API do app (supabase-js) + banco real | sem link de foto | sem acesso | **APROVADO** | — | — | 21/12/2026 |
| 40 | Segurança | Foto de outra unidade não é acessível | API do app (supabase-js) + banco real | sem link | sem acesso | **APROVADO** | — | — | 21/12/2026 |
| 41 | Segurança | Link de foto adulterado é recusado | API do app (supabase-js) + banco real | recusado | HTTP 400 | **APROVADO** | — | — | 21/12/2026 |
| 42 | Segurança | Consulta vê notas de todas as unidades (somente leitura) | API do app (supabase-js) + banco real | leitura permitida | 5 registro(s) | **APROVADO** | — | — | 21/12/2026 |
| 43 | Segurança | Consulta não altera dados | API do app (supabase-js) + banco real | recusado ou 0 linhas | 0 linha(s) | **APROVADO** | — | — | 21/12/2026 |
| 44 | Segurança | Público (sem login) não lê a tabela usuarios | API do app (supabase-js) + banco real | recusado | recusado (42501) | **APROVADO** | — | — | 21/12/2026 |
| 45 | Segurança | Público (sem login) não lê a tabela auditorias | API do app (supabase-js) + banco real | recusado | recusado (42501) | **APROVADO** | — | — | 21/12/2026 |
| 46 | Segurança | Público (sem login) não lê a tabela imagens | API do app (supabase-js) + banco real | recusado | recusado (42501) | **APROVADO** | — | — | 21/12/2026 |
| 47 | Segurança | Público (sem login) não lê a tabela registro_acoes | API do app (supabase-js) + banco real | recusado | recusado (42501) | **APROVADO** | — | — | 21/12/2026 |
| 48 | Segurança | Público (sem login) não lê a tabela historico_backups | API do app (supabase-js) + banco real | recusado | recusado (42501) | **APROVADO** | — | — | 21/12/2026 |
| 49 | Segurança | Público (sem login) não lê a tabela auditores | API do app (supabase-js) + banco real | recusado | recusado (42501) | **APROVADO** | — | — | 21/12/2026 |
| 50 | Segurança | Painel público sem dados pessoais | API do app (supabase-js) + banco real | nenhum campo de auditor, responsável, observação ou foto | campos: unidade_id, unidade, competencia, ano, mes, setor_id, setor, classificacao, status, data_programada, data_realizacao, resultados_publicados, nota, penalizacao, nota_final, qtd_conforme, qtd_nao_conforme, desempen | **APROVADO** | — | — | 21/12/2026 |
| 51 | Segurança | Painel público é somente leitura | API do app (supabase-js) + banco real | gravação recusada | recusado | **APROVADO** | — | — | 21/12/2026 |
| 52 | Segurança | Token adulterado é recusado pela API | API do app (supabase-js) + banco real | HTTP 401 | HTTP 401 | **APROVADO** | — | — | 21/12/2026 |
| 53 | Painel administrativo | Indicadores, notas setoriais, semestres, auditores, conformidade, recorrência, penalizações | Desktop · Chrome 1366×768 | números iguais aos do banco | nota média exibida 8,481 = banco 8.481; 8 análises com tabelas e gráficos | **APROVADO** | — | — | 21/12/2026 |
| 54 | Painel administrativo | Filtro por unidade | Desktop · Chrome 1366×768 | quantidade igual à do banco | filtro unidade: 4 auditorias (banco 4) | **APROVADO** | — | — | 21/12/2026 |
| 55 | Painel administrativo | Relatório exportado (CSV para Excel) | Desktop · Chrome 1366×768 | arquivo com as auditorias do filtro | CSV exportado com 4 linhas | **APROVADO** | — | — | 21/12/2026 |
| 56 | Relatórios | Relatórios mensal (com fotos), semestral e anual | Desktop · Chrome 1366×768 | gerados com os dados gravados | mensal com 4 fotos; semestral e anual com matriz setor × mês | **APROVADO** | — | — | 21/12/2026 |
| 57 | Cronograma | Fechamento do mês com liberação das notas | Desktop · Chrome 1366×768 | mês fechado e notas liberadas ao público | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 58 | Painel público | Consulta por unidade, andamento, notas, gráficos, somente leitura e sem dados pessoais | Desktop · Chrome 1366×768 | conforme | notas liberadas (8,503); sem nomes de pessoas; nenhum campo de edição | **APROVADO** | — | — | 21/12/2026 |
| 59 | Painel público | Acesso para todos sem login | Desktop · Chrome 1366×768 | abre sem login | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 60 | Painel público | Setores pendentes e auditados indicados | Desktop · Chrome 1366×768 | status por setor | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 61 | Backup e restauração | Execução agendada, arquivos, validação, armazenamento externo e restauração em servidor separado | Desktop · Chrome 1366×768 | .dump, .sql e .zip gerados, conferidos, restaurados com registros e fotos idênticos | agendado (devido=true); concluído; restauração: estrutura e dados restaurados sem erro; 19 tabelas e 1518 registros identicos (checksum); 36 chaves estrangeiras integras; 4 fotografias recuperadas e vinculada | **APROVADO** | — | — | 21/12/2026 |
| 62 | Backup e restauração | Histórico e agendamento na tela do administrador | Desktop · Chrome 1366×768 | consulta e alteração funcionando | último backup, próximo backup, histórico, local dos arquivos e alteração do agendamento pelo administrador | **APROVADO** | — | — | 21/12/2026 |
| 63 | Segurança | Auditor não acessa o Admin | Desktop · Chrome 1366×768 | página bloqueada | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 64 | Segurança | Administrador da unidade: só suas unidades e funções permitidas | Desktop · Chrome 1366×768 | sem Unidades/Perguntas/Backups; só a unidade dele | abas: Cronograma, Fechamento do mês, Usuários, Auditores, Setores, Áreas comuns, Parâmetros, Auditorias, Registro de ações; unidades: ['Unidade de Homologação'] | **APROVADO** | — | — | 21/12/2026 |
| 65 | Segurança | Usuário de consulta: vê notas, sem fotos e sem Admin | Desktop · Chrome 1366×768 | conforme | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 66 | Segurança | Responsável pela área (leitor) vê só a sua unidade | Desktop · Chrome 1366×768 | apenas Unidade de Homologação | unidades no filtro: ['Todas (consolidado)', 'Unidade de Homologação'] | **APROVADO** | — | — | 21/12/2026 |
| 67 | Segurança | Nenhuma credencial secreta no código entregue ao navegador | Desktop · Chrome 1366×768 | sem chave de serviço/senhas no build | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 68 | Compatibilidade | Resolução 1920×1080: 5 telas sem cortes nem rolagem lateral | Desktop · Chrome 1366×768 | sem elementos cortados | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 69 | Compatibilidade | Resolução 1280×720: 5 telas sem cortes nem rolagem lateral | Desktop · Chrome 1366×768 | sem elementos cortados | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 70 | Compatibilidade | Resolução 1024×768: 5 telas sem cortes nem rolagem lateral | Desktop · Chrome 1366×768 | sem elementos cortados | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 71 | Compatibilidade | Login e página inicial por toque | Celular Android (emulação Pixel 7, toque) · Chrome | sem cortes; botões acessíveis | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 72 | Realização das auditorias | Auditoria completa no celular com foto da câmera e da galeria | Celular Android (emulação Pixel 7, toque) · Chrome | gravada com fotos, nota exibida | nota 9,706; 3 fotos (câmera + galeria); sem cortes | **APROVADO** | — | — | 21/12/2026 |
| 73 | Compatibilidade | Admin, gestão e relatórios no celular (menus, filtros, tabelas, gráficos) | Celular Android (emulação Pixel 7, toque) · Chrome | sem cortes nem sobreposição | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 74 | Painel público | Painel público no celular | Celular Android (emulação Pixel 7, toque) · Chrome | sem cortes | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 75 | Compatibilidade | Login e página inicial por toque | Tela de iPhone (emulação 390×844, toque) · motor Chromium | sem cortes; botões acessíveis | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 76 | Realização das auditorias | Auditoria completa no celular com foto da câmera e da galeria | Tela de iPhone (emulação 390×844, toque) · motor Chromium | gravada com fotos, nota exibida | nota 9,706; 3 fotos (câmera + galeria); sem cortes | **APROVADO** | — | — | 21/12/2026 |
| 77 | Compatibilidade | Admin, gestão e relatórios no celular (menus, filtros, tabelas, gráficos) | Tela de iPhone (emulação 390×844, toque) · motor Chromium | sem cortes nem sobreposição | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 78 | Painel público | Painel público no celular | Tela de iPhone (emulação 390×844, toque) · motor Chromium | sem cortes | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 79 | Qualidade | Nenhum erro de JavaScript em todo o roteiro | desk + celulares | 0 erros | conforme o esperado | **APROVADO** | — | — | 21/12/2026 |
| 80 | Compatibilidade | Microsoft Edge | Edge | telas e fluxos iguais ao Chrome | Edge não está disponível neste ambiente. Edge usa o mesmo motor do Chrome (Chromium), mas precisa ser conferido na empresa. | **NÃO TESTADO** | — | — | 21/12/2026 |
| 81 | Compatibilidade | iPhone real (Safari/WebKit) | iOS | fluxos e câmera no Safari | Sem iPhone nem motor WebKit aqui; foi testada a tela de iPhone em emulação com Chromium. | **NÃO TESTADO** | — | — | 21/12/2026 |
| 82 | Compatibilidade | Câmera física do celular | Android/iOS | abrir a câmera e anexar a foto | Em emulação, o campo de câmera recebe um arquivo; a abertura da câmera real precisa de aparelho físico. | **NÃO TESTADO** | — | — | 21/12/2026 |
| 83 | Banco de dados e integrações | Conexão com o projeto Supabase real e publicação na Vercel | Supabase/Vercel | app publicado funcionando | Sem acesso às contas; testado na réplica local com o mesmo banco, migrations, permissões, função e build de produção. | **NÃO TESTADO** | — | — | 21/12/2026 |
| 84 | Autenticação | Entrar com conta Microsoft e link por e-mail | Supabase Auth + Entra ID | login por provedor externo | Depende do provedor Azure/e-mail configurado no Supabase real. | **NÃO TESTADO** | — | — | 21/12/2026 |
| 85 | Backup e restauração | Agendador real (GitHub Actions) e destino real (servidor/SharePoint) | GitHub/servidor da empresa | execução mensal sem ninguém usando | Sem acesso ao repositório e ao destino da empresa; o robô e o agendamento foram testados localmente. | **NÃO TESTADO** | — | — | 21/12/2026 |

## Correções feitas durante a homologação

Cada falha foi corrigida e **todo o roteiro foi executado de novo** até ficar sem reprovações. As falhas que eram do próprio script de teste (seletores, esperas) não entram aqui, porque não eram defeitos do app.

| Onde | Ambiente | Problema encontrado | Correção | Reteste |
| --- | --- | --- | --- | --- |
| Admin > Backups | Desktop e celular | O texto longo da validação deixava as linhas enormes e empurrava as colunas Situação e Validação para fora da tela. | Tabela compacta: arquivo e local na mesma coluna e validação em "Ver validação" (expansível). O teste passou a medir a largura da tabela. | APROVADO |
| Menu principal e abas do Admin | Celular (Android e iPhone) | Itens ficavam escondidos na rolagem lateral ("Públi…", "Usu…"). | No celular, menu e abas quebram em linhas e nada fica escondido. O teste passou a acusar qualquer item escondido na lateral. | APROVADO |
| Backup: teste de restauração | Robô de backup | A restauração parava em "schema public already exists", nos vínculos de usuários (identidades) e nos papéis das permissões. | A restauração ignora só o CREATE SCHEMA public, carrega as identidades antes e cria os papéis citados. Corrigido antes de aprovar o backup. | APROVADO |
| Backup: ambiente de restauração | Robô de backup | O armazenamento de fotos restaurado aceitava o mesmo caminho duas vezes (no Supabase isso é proibido). | Índice único (repositório, caminho) incluído em pre_restauracao.sql, igual ao Supabase. | APROVADO |
| Importação da migração | Scripts de migração | Com as tabelas novas, a importação recusava o banco de destino por causa da linha padrão do agendamento de backup, criada pela migration. | Tabelas com linha padrão são marcadas em tabelas.txt e substituídas na importação. O teste de ida e volta passou. | APROVADO |
| Migration 09 | Banco | Uma função foi criada antes da outra que ela usa. | Ordem corrigida. O script de testes passou a parar em qualquer erro de migration (antes, alguns erros passavam despercebidos). | APROVADO |

## Testes por área

- **Computadores:** 38 aprovados, 0 reprovados, 0 não testados.
- **Celulares:** 8 aprovados, 0 reprovados, 0 não testados.
- **Banco de dados e regras:** 10 aprovados, 0 reprovados, 1 não testados.
- **Segurança:** 30 aprovados, 0 reprovados, 0 não testados.
- **Backup e restauração:** 2 aprovados, 0 reprovados, 1 não testados.

## Capturas de tela

Pasta `PRINTS_HOMOLOGACAO/`, com capturas reais do app em funcionamento durante este roteiro:

- `desktop/`: Chrome 1366×768;
- `mobile/`: Android;
- `mobile-iphone/`: tela de iPhone.

| Arquivo | Tela | Desktop | Android | iPhone |
| --- | --- | --- | --- | --- |
| `01-login.png` | Tela de login | ✓ | ✓ | ✓ |
| `01b-primeiro-acesso-troca-senha.png` | Primeiro acesso: troca obrigatória da senha temporária | ✓ | — | — |
| `02-pagina-inicial.png` | Página inicial (seleção da unidade) | ✓ | ✓ | ✓ |
| `02b-agenda-do-auditor.png` | Agenda do auditor no mês | ✓ | — | — |
| `03-painel-administrativo.png` | Painel administrativo | ✓ | ✓ | ✓ |
| `03b-admin-da-unidade.png` | Admin visto pelo administrador da unidade | ✓ | — | — |
| `04-painel-publico.png` | Painel público de acompanhamento | ✓ | ✓ | ✓ |
| `04b-painel-publico-unidade.png` | Painel público filtrado por unidade | — | ✓ | ✓ |
| `05-cadastro-unidades.png` | Cadastro de unidades | ✓ | ✓ | ✓ |
| `06-cadastro-setores.png` | Cadastro de setores | ✓ | ✓ | ✓ |
| `06b-areas-comuns.png` | Áreas comuns | ✓ | — | — |
| `07-cadastro-auditores.png` | Cadastro de auditores | ✓ | ✓ | ✓ |
| `08-cadastro-usuarios.png` | Cadastro de usuários | ✓ | ✓ | ✓ |
| `09-cronograma.png` | Cronograma de auditorias | ✓ | ✓ | ✓ |
| `09b-fechamento-do-mes.png` | Fechamento do mês e liberação das notas | ✓ | — | — |
| `10-formulario-auditoria.png` | Formulário de realização da auditoria | ✓ | ✓ | ✓ |
| `11-registro-fotografico.png` | Registro fotográfico | ✓ | ✓ | ✓ |
| `12-finalizacao-com-nota.png` | Mensagem de finalização com nota | ✓ | ✓ | ✓ |
| `13-relatorio-mensal.png` | Relatório mensal | ✓ | ✓ | ✓ |
| `14-relatorio-semestral.png` | Relatório semestral | ✓ | ✓ | ✓ |
| `15-relatorio-anual.png` | Relatório anual | ✓ | ✓ | ✓ |
| `16-indicadores-e-graficos.png` | Indicadores e gráficos (Gestão) | ✓ | ✓ | ✓ |
| `16-gestao-notas-setoriais.png` | Gestão: notas setoriais | ✓ | — | — |
| `16-gestao-semestres.png` | Gestão: semestres | ✓ | — | — |
| `16-gestao-auditores.png` | Gestão: desempenho dos auditores | ✓ | — | — |
| `16-gestao-conformidade.png` | Gestão: conformidades e não conformidades | ✓ | — | — |
| `16-gestao-recorrencia.png` | Gestão: itens com maior recorrência | ✓ | — | — |
| `16-gestao-penalizacoes.png` | Gestão: penalizações | ✓ | — | — |
| `16-gestao-historico.png` | Gestão: histórico e exportação | ✓ | — | — |
| `17-historico-de-backups.png` | Histórico de backups | ✓ | ✓ | ✓ |

## Problemas ainda existentes e limitações

**Não testado** (depende de acesso ou de equipamento que não havia aqui):

- **Microsoft Edge**: Edge não está disponível neste ambiente. Edge usa o mesmo motor do Chrome (Chromium), mas precisa ser conferido na empresa.
- **iPhone real (Safari/WebKit)**: Sem iPhone nem motor WebKit aqui; foi testada a tela de iPhone em emulação com Chromium.
- **Câmera física do celular**: Em emulação, o campo de câmera recebe um arquivo; a abertura da câmera real precisa de aparelho físico.
- **Conexão com o projeto Supabase real e publicação na Vercel**: Sem acesso às contas; testado na réplica local com o mesmo banco, migrations, permissões, função e build de produção.
- **Entrar com conta Microsoft e link por e-mail**: Depende do provedor Azure/e-mail configurado no Supabase real.
- **Agendador real (GitHub Actions) e destino real (servidor/SharePoint)**: Sem acesso ao repositório e ao destino da empresa; o robô e o agendamento foram testados localmente.

**Limitações conhecidas:**

- O mascote (leão) ainda não foi enviado: o app usa o logo no lugar dele.
- Os campos de mês (calendário) aparecem no idioma do navegador. Num navegador em português, aparecem em português.
- O perfil "Responsável pela área" foi atendido pelo perfil Leitor da unidade (vê notas e fotos da própria unidade e não altera nada). Se for preciso um perfil com outro nome ou outras permissões, ele é criado por migration, sem mudar telas.
- O usuário que recebeu senha temporária é obrigado a trocá-la na tela. Pela API, a senha temporária vale até a troca, como qualquer senha. Melhoria possível: bloquear no banco quem ainda não trocou.
- Desempenho medido no ambiente local (página inicial em menos de 1 s). Na internet, depende da conexão e da região do Supabase.
- Atualização automática do painel público: a cada 2 minutos e ao voltar para a aba. O teste confirmou a atualização ao voltar para a aba, sem esperar os 2 minutos.

Antes de liberar, o ambiente de homologação teve um backup completo da estrutura e dos dados de teste, restaurado e validado em servidor separado (item "Backup e restauração" da tabela).
