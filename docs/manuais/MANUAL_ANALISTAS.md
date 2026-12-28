# Manual dos Analistas — Auditorias 5S v1.9

Dec 22, 2026 · @Edison

O Analista acompanha o programa 5S e faz as tarefas que o Administrador Mestre liberar para ele. O que você vê depende das suas permissões e das unidades autorizadas.

## Acesso, permissões e o que aparece no menu

1. Entre com o login que recebeu (nome + número do crachá) e a senha inicial.
2. No primeiro acesso, crie sua senha (letras e números, de 8 a 72 caracteres). Até trocar, nada é liberado.
3. O menu mostra só as telas que você pode usar; tela sem permissão não aparece.

| Permissão liberada | Tela que aparece |
| --- | --- |
| Gestão: Visualizar | Gestão |
| Relatórios: Visualizar | Relatórios |
| Premiações: Visualizar | Premiações |
| Cronograma, Setores, Padrinho, Auditores, Checklists, Unidades, Competências, Usuários ou Segurança | Admin, só com as abas correspondentes |
| Auditorias: Consultar | detalhe das auditorias para conferência: respostas, observações e fotos |
| Alterar alternativas das respostas (só o Mestre libera; junto com Auditorias: Consultar) | botão Corrigir respostas no detalhe da auditoria |
| Consultar histórico de alterações (só o Mestre libera) | aba Correções na Gestão e o Histórico de correções no detalhe |

Você só vê dados das unidades autorizadas. Se faltar algo, peça ao Administrador Mestre; uma permissão pode estar **Suspensa** por um tempo.

## Gestão: abas, filtros e indicadores

Comece pelos **Filtros** (unidade, ano, mês, trimestre, semestre, período De/Até, setor, classificação, auditor, tipo e status do cronograma). Mês, trimestre e semestre se excluem: escolher um limpa os outros. **Limpar filtros** volta ao ano atual. Os gráficos mostram o valor em cada barra; passe o mouse para ver detalhes.

| Aba | Para que serve |
| --- | --- |
| Visão geral | cronograma (programadas, realizadas, atrasadas), nota média, conformidade e os 15 itens com mais não conformidades nas auditorias oficiais |
| Notas setoriais | setores que precisam melhorar e os melhores, comparativo entre unidades, histórico mensal e Departamento Técnico consolidado |
| Autoauditorias | se as áreas de suporte fizeram a autoauditoria do mês: previstas, realizadas, % de cumprimento e situação de cada área (Em dia, Parcial, Não realizou) |
| Semestres | comparativo dos dois semestres |
| Auditores | ranking de auditorias realizadas por auditor e cumprimento do cronograma |
| Conformidade | conformidade mês a mês e perguntas com mais NC; clique numa pergunta para ver as ocorrências |
| Recorrência | itens que voltam a dar NC no mesmo setor |
| Penalizações | áreas que causaram e que sofreram penalização |
| Histórico | todas as auditorias do filtro |
| Correções | cada resposta corrigida: antes e depois da alternativa, da nota, da penalização e da nota final, outros setores afetados, motivo, responsável e data (só com Consultar histórico de alterações) |

Como ler os números:

- **Nota final** = nota da auditoria menos a penalização coletiva da unidade.
- **Autoauditoria** não entra no resultado oficial nem no ranking de auditores; use o filtro Tipo para vê-la.
- **Ranking de auditores** conta só Auditorias do Mês programadas no cronograma e concluídas; quantidades iguais ficam na mesma posição.
- **Departamento Técnico** fica pendente até os 4 setores técnicos terem a Auditoria do Mês.

## Novidades da v1.9 na Gestão e nos Relatórios

| Onde | O que mostra |
| --- | --- |
| Gestão › Trimestres (logo depois de Semestres) | Nota final média por trimestre e unidade, penalizações por trimestre e tabelas por unidade, classificação e setor, com a variação contra o trimestre anterior |
| Gestão › Notas setoriais › Comparativo completo | O mapa de calor: nota de cada mês e trimestre, nota do período (ANO no ano inteiro), NC e taxa de NC, do melhor para o pior. As cores seguem as faixas definidas no Admin; os melhores e os piores aparecem marcados. Passe o mouse na nota para ver a original. |
| Gestão › Auditores › Cumprimento por auditor planejado | Para cada auditor: feitas por ele ÷ planejadas para ele. Auditoria feita por outra pessoa não conta para o planejado e aparece na coluna Feitas por outro. Cancelados não entram. |
| Relatórios › Indicadores de não conformidades | NC por mês e por trimestre do ano escolhido e os rankings de setores com mais NC e com maior taxa de NC no período do relatório. Seguem Unidade, Classificação, Setor e Tipo e saem na impressão. |

Taxa de NC = NC ÷ (conformes + não conformes) × 100, sem contar os N/A. Quais desses indicadores aparecem, a ordem e as cores são definidos pelo Administrador Mestre em Admin › Indicadores.

## Relatórios, detalhe da auditoria e correção de respostas

**Relatórios.** Escolha o tipo (Mensal, Trimestral, Semestral ou Anual), o período e os filtros e clique em **Gerar relatório**. O relatório traz indicadores, resultados por unidade, notas por setor e mês, Resultados consolidados e cada auditoria com os itens não conformes. As fotos só aparecem se você tiver Auditorias: Consultar. Autoauditorias do Painel Público aparecem identificadas com o nome de quem fez e com as fotos anexadas; notas corrigidas mostram também a nota original do envio. O botão Limpar filtros volta tudo ao mês atual, sem unidade escolhida. Use o botão de imprimir do navegador para salvar em PDF.

**Detalhe da auditoria.** Abre ao clicar numa auditoria (Fechamento do mês, ocorrências de NC na Gestão, Admin > Auditorias). Mostra unidade, setor, tipo, auditor ou colaborador, notas, penalização, itens com NC, fotos e o **Histórico de correções (para quem tem Consultar histórico de alterações)**.

**Corrigir respostas** (só se o Mestre liberou Alterar alternativas das respostas). A nota não é digitada: ela é sempre calculada pelas respostas.

1. No detalhe da auditoria, clique em **Corrigir respostas**.
2. Escolha a **Pergunta** e a nova alternativa: Conforme, Não conforme ou N/A.
3. Para Não conforme sem observação nem foto, descreva o problema na observação do item.
4. Escreva o **Motivo da alteração** (mínimo 10 caracteres) e clique em **Salvar correção**.

O sistema recalcula a nota, a penalização coletiva da unidade (inclusive em mês fechado) e as premiações. A correção fica no histórico com seu nome, a data e o motivo. Sem a permissão, o botão não aparece e o servidor recusa qualquer tentativa.

## Tarefas administrativas que podem ser delegadas

Com a permissão certa, a aba correspondente aparece no Admin. Cada ação fica no Registro de ações.

| Tarefa | Permissão necessária | Onde |
| --- | --- | --- |
| Programar auditorias | Cronograma: Cadastrar (Editar para mudar ou reagendar) | Admin > Cronograma |
| Fechar o mês e liberar notas no Painel Público | Competências: Editar | Admin > Fechamento do mês |
| Reabrir um mês fechado | Competências: Administrar | Admin > Fechamento do mês |
| Cancelar uma auditoria (com motivo) | Auditorias: Excluir | Admin > Auditorias |
| Corrigir respostas (com justificativa) | Alterar alternativas das respostas (liberada só pelo Mestre) | detalhe da auditoria |
| Consultar as correções feitas | Consultar histórico de alterações (liberada só pelo Mestre) | Gestão > Correções e detalhe da auditoria |
| Cadastrar setores, áreas padrinho, auditores, perguntas ou unidades | a funcionalidade com Cadastrar (Editar para alterar) | aba de mesmo nome |
| Cadastrar pessoas | Usuários: Cadastrar, Editar ou Administrar (liberada só pelo Mestre) | Admin > Analistas, Auditores, Agentes 5S |
| Premiações e sorteios | Premiações: Administrar | Premiações |

Com Premiações: Administrar, a aba Recálculos e regularizações da tela Premiações mostra cada premiação recalculada depois de uma mudança de nota e permite registrar o ajuste de uma premiação já paga (ou dispensá-lo), sempre com descrição. Quem cadastra pessoas só concede o que tem e só nas próprias unidades. Ninguém altera as próprias permissões.
