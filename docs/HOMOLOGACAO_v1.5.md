# Homologação v1.5.0

Ambiente local separado (réplica do Supabase), com dados de homologação; produção não foi tocada. Cada caso confere a tela e o banco.

| Caso | Ambiente | Resultado | Evidência |
| --- | --- | --- | --- |
| 1. Botão · REALIZAR AUTOAUDITORIA ao lado do Painel Público | desk | APROVADO | botão ao lado de "Painel público", sem login |
| 2. Acesso · Abre sem login nem código | desk | APROVADO | abre sem login |
| 3. Setores · Só áreas de suporte da unidade | desk | APROVADO | 19 áreas de suporte da Matriz = banco (operacionais e comuns não aparecem) |
| 4. Formulário · Mesmo formulário da auditoria oficial | desk | APROVADO | 34 itens = formulário oficial do setor; sem fotos |
| 5. Validação · Não conformidade exige descrição | desk | APROVADO | NC sem descrição: bloqueado e destacado; nada gravado |
| 6-7. Registro e nota · Grava tipo, origem, data, mês e nota pela regra oficial | desk | APROVADO | gravada como Auto Auditoria/Painel Público, mês atual, nota 9,706 = C/(C+NC)×10 |
| 8-9-11. Painel Público · Marcador Autoauditoria, nota provisória e sem dados pessoais | desk | APROVADO | TI: farol "Autoauditoria", nota provisória 9,706 = banco; nome do colaborador não aparece |
| 10. Histórico público · Consulta posterior das autoauditorias | desk | APROVADO | 1 autoauditorias da Matriz no mês = banco |
| 12-13. Prevalência · Auditoria oficial do mês prevalece sem excluir a autoauditoria | desk | APROVADO | TI passou a mostrar "Auditoria oficial do mês" com nota 9,412; a autoauditoria continua no banco e no histórico |
| 14. Gráfico público · AUTOAUDITORIAS REALIZADAS X AUDITORIAS DO MÊS | desk | APROVADO | Matriz: 1 autoauditorias × 10 oficiais programadas = banco (valores nas barras) |
| 22. Consolidação pública · Departamento Técnico no Painel Público | desk | APROVADO | Departamento Técnico no Painel Público (meses liberados) |
| 15-16. Gestão Autoauditorias · Indicadores de autoauditorias | desk | APROVADO | previstas 228, realizadas 22, áreas que realizaram 3: tudo = banco |
| 17. Ranking · RANKING DE AUDITORIAS REALIZADAS POR AUDITOR só com oficiais programadas e concluídas | desk | APROVADO | ranking = banco (Ana Auditora:32/Bruno Auditor:28/Carla Auditora:26/Edison (Administrador):20); 1 oficial(is) sem cronograma e as autoauditorias ficaram de fora |
| 18. Empates · Empates mostrados na mesma posição | desk | APROVADO | posições ['1º', '2º', '3º', '4º']: quantidades iguais na mesma posição (ranking denso) |
| 19-20. NC por item · Gráfico vertical de itens com maior incidência de NC (só oficiais) | desk | APROVADO | 15 itens com mais NC (só oficiais) = banco: [1, 1]… |
| 21. Consolidação · Departamento Técnico = média dos 4 setores; pendente até todos terem nota | desk | APROVADO | nov/26 Definitiva 8,971 = banco; mês atual Pendente (nem todos os 4 setores auditados) |
| 32. Filtros · Tipo identifica Auto Auditoria x Auditoria do Mês | desk | APROVADO | filtro Tipo separa Auto Auditoria e Auditoria do Mês |
| 23. Fechamento · Auditoria do Fechamento abre em detalhe | desk | APROVADO | 5 auditorias do mês = banco; clique abre o detalhe com "Ajustar nota" |
| 24. Justificativa · Ajuste exige justificativa | desk | APROVADO | sem justificativa (ou com menos de 10 caracteres) não salva |
| 25-26. Ajuste e histórico · Nota ajustada, nota original preservada, histórico cronológico | desk | APROVADO | nota registrada 9,412 preservada; ajustes 9,500 e 9,250 em ordem, com responsável, data e justificativa |
| 31. Relatórios · Origem e ajuste nos relatórios | desk | APROVADO | relatório mostra a autoauditoria do Painel Público (com quem fez) e a nota ajustada |
| 28. Sem permissão · Analista sem "Auditorias: Administrar" não ajusta | desk | APROVADO | Analista sem permissão: servidor recusa (403) |
| 29. Permissão concedida · Ajuste por permissão expressamente concedida | desk | APROVADO | Mestre concedeu "Auditorias: Administrar"; a Analista ajustou e ficou registrada como responsável |
| 33. Celular · Autoauditoria no Android | android | APROVADO | autoauditoria completa no celular (34 itens), 412px sem rolagem lateral |
| 34. Limite · Proteção contra envios em massa | desk | APROVADO | o 4º envio do mesmo setor no dia é recusado pelo servidor com mensagem (proteção contra abuso) |
| 27. Mês fechado · Ajuste em mês fechado recalcula penalização e registra | desk | APROVADO | mês fechado: ajuste registrado e penalização do TI recalculada (0.000 → 1.000) |
| 30. Registro de ações · Ajustes ficam no registro de ações | desk | APROVADO | ajustes no Registro de ações (antes/depois e motivo) |

Erros de JavaScript: 0.

Regressão: v1.4 23/23, v1.3 22/22, v1.2 79 aprovados / 0 reprovados / 6 não testados (aparelho real); `npm run testes` sem falhas.

Preparar: `bash testes/homologacao/preparar_v15.sh`; rodar: `python3 testes/homologacao/homologacao_v15.py`.
