# Homologação da v1.7.0

Ambiente local de homologação (banco separado, dados de teste). Nada foi publicado nem alterado na produção.

## Decisões do Administrador Mestre aplicadas

| Ponto | Decisão |
| --- | --- |
| Ajuste manual da nota x correção de respostas | Ajuste manual removido; a nota vem sempre das respostas |
| Visualizar auditorias para conferência | É a permissão Auditorias: Consultar que já existia |
| Limpar filtros | Acrescentado em Relatórios, Premiações e Painel Público |

## Diagnóstico confirmado

| Item | Situação encontrada | Ajuste |
| --- | --- | --- |
| Perguntas, alternativas e fórmula | Iguais nos dois formulários (mesma fonte) | nenhum |
| Observação por pergunta | Na autoauditoria só aparecia em Não conforme | aparece em todas, como na oficial |
| Não conforme | Autoauditoria exigia observação mesmo com foto | observação **ou** foto, como na oficial |
| Instrução da pergunta | Não aparecia na autoauditoria (12 perguntas na produção) | aparece |
| Alterar resposta já registrada | Não existia | Corrigir respostas, com recálculo e histórico |
| Filtro de unidade nos Relatórios | Não reproduzido (filtro aplicado no banco) | conferência extra na tela + teste que procura outras unidades |

## Resultados

| Bateria | Resultado |
| --- | --- |
| `npm run testes` (camadas, regras, banco 01 a 10, migração, backup) | todos passaram |
| Banco v1.7 (`testes/10_testes_correcao_respostas.sql`) | 10 grupos aprovados |
| Homologação v1.7 (`homologacao_v17.py`, itens 1 a 43) | 28 de 28, 0 erro de JavaScript |
| Filtros (`homologacao_filtros.py`) | 32 de 32 grupos, 957 conferências tela × banco |
| Regressão v1.6 | 20 de 20 (a nota muda por correção de respostas) |
| Regressão v1.5 | 20 de 20; 7 casos do ajuste manual substituídos |
| Regressão v1.4 | 23 de 23 |
| Regressão v1.3 | 22 de 22 |
| Regressão v1.2 | 79 aprovados, 0 reprovados, 6 não testados (aparelho real) |

## Itens do documento

| Itens | Onde | Resultado |
| --- | --- | --- |
| 1 a 6 Autoauditoria | v17 11.1 (computador e Android), banco 1 e 2 | aprovado |
| 7 Ajuste manual | removido por decisão; recusado na tela e no servidor | aprovado |
| 8 a 18 Correção e recálculo | v17 11.2, banco 4 a 8 e 10 | aprovado |
| 19 a 27 Permissões | v17 11.3, banco 3, 4, 8 e 9 | aprovado |
| 28 a 36 Filtros | bateria de filtros + v17 11.4-35 | aprovado |
| 37 a 43 Regressão | regressões v1.2 a v1.6 + `npm run testes` | aprovado |

Pendente para o Mestre: conferir no celular real e aprovar a publicação.
