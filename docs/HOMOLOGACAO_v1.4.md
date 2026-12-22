# Homologação v1.4.0 — Administrador Mestre, Analistas, Auditores, Agentes 5S e controle de acessos

Ambiente: homologação local, uma réplica do Supabase com Postgres 16, login, função de servidor e regras de acesso reais. **Nada foi publicado em produção.**

## Resumo

| Bateria | Resultado |
| --- | --- |
| Banco: permissões (grupos 0 a 14: cadastro, tipos e status, unidades, Mestre, primeiro acesso, segurança) | 15/15 aprovados |
| Banco: segurança, regras, premiações e acesso dos auditores (01, 05, 06) | aprovados, sem regressão |
| Equivalência das notas (237 auditorias aleatórias), migração de dados e backup/restauração | OK |
| Conversão dos perfis antigos (admin, admin local, gestor, leitor, consulta, auditor) | conferida |
| Navegador v1.4 (desktop e Android) | **23/23 aprovados**, 0 erros de JavaScript |
| Regressão v1.2 no navegador | 79 aprovados, 0 reprovados, 6 não testados (os mesmos de antes) |
| Regressão v1.3 no navegador | 22/22 aprovados |

## Casos no navegador (numeração do pedido)

| Teste | Caso | Ambiente | Situação | Evidência |
| --- | --- | --- | --- | --- |
| 9. Login do Administrador Mestre | Acesso integral e identificação | desk | APROVADO | login do Mestre; 18 abas no Admin |
| 1. Cadastrar um Analista | Nome, login, senha inicial, data, situação, unidades e permissões | desk | APROVADO | Analista · Matriz · Relatórios (Visualizar) · troca obrigatória · data de inclusão registrada |
| 2. Cadastrar um Auditor | Com setor e unidade de trabalho | desk | APROVADO | Auditor · trabalha na Expedição (Matriz) · auditor do cronograma criado · 2 unidades |
| 3. Cadastrar um Agente 5S | Cadastro independente dos Auditores | desk | APROVADO | Agente 5S independente: sem vínculo de auditor, só consulta; fora da lista de Auditores |
| 4. Campos obrigatórios | Unidade e setor de trabalho obrigatórios para Auditor e Agente 5S | desk | APROVADO | sem unidade/setor de trabalho: recusado (Informe a unidade e o setor de trabalho. Informe a unidade e o setor de trabalho); nome obrigatório no formulário |
| 5. Data de inclusão | Registrada automaticamente e consultável | desk | APROVADO | data de inclusão 22/12/2026 (igual ao banco) |
| 6. Setor de atuação | Setor e unidade de trabalho na lista | desk | APROVADO | Matriz · Expedição |
| 7. Alteração de dados | Editar nome, unidade e setor de trabalho | desk | APROVADO | nome, unidade e setor de trabalho alterados |
| 10/11. Login de cada tipo e troca obrigatória | Analista, Auditor e Agente 5S | desk + android | APROVADO | fabio.analista: Relatórios, Público; hugo.auditor: Auditar, Relatórios, Público; iris.agente: Gestão, Público |
| 12. Permissões individuais | Cada um só vê o que foi liberado | desk | APROVADO | Analista sem Admin/Gestão/Premiações; Agente 5S sem Auditar |
| 16. Usuários não modificam as próprias permissões | Chamadas diretas ao servidor | desk | APROVADO | fabio.analista, hugo.auditor, iris.agente: alterar o próprio acesso, gravar permissão direto e criar usuário foram negados pelo servidor |
| 13. Liberação de uma unidade | Analista só com a Matriz | desk | APROVADO | unidades no relatório: ['Todas', 'Matriz']; servidor entrega só a Matriz |
| 14. Liberação de múltiplas unidades | Auditor com 2 unidades | android | APROVADO | Auditor com Matriz e Unidade Fabril vê as duas, e só as duas |
| 15/24. Bloqueio de unidades não autorizadas | Também nos gráficos e indicadores | desk | APROVADO | Agente 5S (Fabril): Matriz bloqueada no servidor; gráficos e indicadores só da Fabril (123 auditorias = banco) |
| 17. Só o Mestre controla os acessos administrativos | Salvo o que ele concede expressamente | desk | APROVADO | Mestre libera com tipo e status; Analista com "Usuários: Visualizar" só consulta, não concede |
| 8. Ativação e desativação | Login recusado quando inativo | desk | APROVADO | inativo não entra; reativado volta com as mesmas permissões |
| Senhas | Redefinição administrativa | desk | APROVADO | nova senha temporária e troca obrigatória de novo |
| Histórico | Alterações administrativas consultáveis | desk | APROVADO | 7 alterações de acesso com responsável, antes/depois e data |
| 18/19/22. Filtros e combinações x banco | 9 combinações (unidade, setor, auditor, tipo, mês, trimestre, semestre, período, classificação) | desk | APROVADO | Ano 2026 (todas as unidades): 369 aud. / nota 9,359 / NC 565 / prog. 6 / Unidade: 123 aud. / nota 9,363 / NC 187 / prog. 6 / Unidade + Tipo: 21 aud. / nota 9,333 / NC 42 / prog. 0 / Mês: 33 aud. / nota 8,646 / NC 62 / prog. 0 / Trimestre + Classificação: 27 aud. / nota 9,420 / NC 47 / prog. 0 / Semestre + Auditor: 38 aud. / nota 9,316 / NC 66 / prog. 4 / Unidade + Setor + Tipo: 12 aud. / nota 9,556 / NC 10 / prog. 0 / Período de-até + Unidade + Classificação: 12 aud. / nota 9,472 / NC 10 / prog. 0 / Mês + Auditor + Tipo: 2 aud. / nota 9,667 / NC 2 / prog. 4 |
| 20/21. Gráficos e valores numéricos | Valores nos gráficos, sem sobreposição | desk | APROVADO | 12 gráficos com valores escritos; nota final por unidade no gráfico = banco |
| 23. Informações atualizadas | Nova auditoria aparece nos indicadores | desk | APROVADO | Matriz dez/2026: 3 → 4 auditorias depois de um registro novo |
| 22. Relatórios e Painel Público x banco | Consistência entre tabelas, relatórios e painéis | desk | APROVADO | relatório trimestral Matriz 26 = banco; Painel Público 15 previstas = banco |
| Responsividade | Gerenciar acessos no celular | android | APROVADO | 412px em tela de 412px |

Testes 25 a 28 (regressão, auditorias, fluxos e desempenho): regressões v1.2 e v1.3 acima, testes de banco e medição de desempenho (abaixo).

## Problemas encontrados e corrigidos

1. **Gestão:** quando um filtro era trocado enquanto a tela ainda carregava, a troca era ignorada e os números ficavam desatualizados. Agora a busca é refeita.
2. **Painel Público e Premiações:** se o ano era trocado rápido, uma carga antiga podia sobrescrever a mais nova. Agora só a carga mais recente aparece.
3. **Desempenho:** as regras de acesso eram recalculadas a cada linha. Consulta de 369 auditorias:

   | Usuário | Antes | Depois |
   | --- | --- | --- |
   | Mestre | 79 ms | 16 ms |
   | Analista | 163 ms | 10 ms |
   | Auditor | 381 ms | 4 ms |

   A regra é a mesma; mudou só a forma de calcular.
4. **Gráficos:** os valores só apareciam em alguns gráficos de Gestão. Agora aparecem em todos os gráficos de Gestão, Painel Público e Premiações, com as notas em 3 casas, como nos indicadores.

## Observações

- **Filtro "Analista":** não se aplica. As auditorias registram o Auditor, não um Analista. Os demais filtros foram conferidos com o banco, isolados e combinados.
- **Painel Público, "Auditorias previstas":** segue a regra que já existia (setores agendados, em andamento ou concluídos no mês). Foi conferido com a view do painel.

Detalhes da estrutura e de como cadastrar e configurar: `docs/PERMISSOES.md`.
