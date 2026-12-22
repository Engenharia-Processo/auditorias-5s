# Homologação v1.6.0

Ambiente local separado (réplica do Supabase) com dados de teste; produção não foi tocada. Cada caso confere a tela e o banco (e, nas fotos, os arquivos gravados).

| Caso | Ambiente | Resultado | Evidência |
| --- | --- | --- | --- |
| 5.1-1 · Iniciar uma autoauditoria pelo Painel Público | desk | APROVADO | autoauditoria aberta pelo Painel Público, sem login; 34 itens com Tirar foto e Galeria |
| 5.1-2 · Anexar fotografia pela câmera | desk | APROVADO | campo de câmera (capture=environment) recebeu 1 foto, comprimida e mostrada |
| 5.1-3 · Anexar imagens pela galeria | desk | APROVADO | galeria com seleção múltipla: 19 fotos de uma vez (total 20) |
| 5.1-4 · Até 20 fotografias por pergunta | desk | APROVADO | item 1 com 20/20 e botões travados; no item 2, 22 escolhidas → 20 aceitas e aviso de limite |
| 5.1-5 · Pré-visualização | desk | APROVADO | 20 pré-visualizações carregadas, com legenda, Trocar e Remover |
| 5.1-6 · Remover e substituir fotografia | desk | APROVADO | removida 1 (19/20) e substituída a 1ª sem mudar a contagem; legenda preenchida |
| 5.1-7 · Finalizar a autoauditoria | desk | APROVADO | enviou 21 fotos (19 + 2) e registrou a autoauditoria |
| 5.1-8 · Armazenamento das imagens | desk | APROVADO | 21 registros em imagens ligados à pergunta, autoauditoria, setor e unidade (pasta), 21 arquivos no armazenamento; tipo Auto Auditoria |
| 5.1-9 · Relatório com as evidências | desk | APROVADO | relatório mensal com a autoauditoria do Painel Público e 21 foto(s) carregada(s) (só para quem tem Auditorias: Consultar) |
| 5.1-10 · Repetir no celular | android | APROVADO | no celular (Android, Chrome): câmera + galeria, 3 fotos gravadas, 412px sem rolagem lateral |
| 5.2-1 · Auditoria com nota 10 elegível | desk | APROVADO | Inventário, out/2026 (mês fechado), nota 10: Elegível, R$ 50 (tela = banco) |
| 5.2-2 · Nota 10 → 9 tira a elegibilidade | desk | APROVADO | ajuste 10 → 9 pelo Fechamento: deixou de ser elegível na hora (mês fechado), com o recálculo registrado |
| 5.2-3 · Nota 9 → 10 recupera a elegibilidade | desk | APROVADO | ajuste 9 → 10: elegibilidade recuperada |
| 5.2-4 · Área comum muda a trimestral das administrativas | desk | APROVADO | Banheiro Feminino 2º Andar (set/2026) 9+ → 7: Compras perdeu a premiação trimestral (área comum abaixo de 8 no último mês) |
| 5.2-5 · Outras unidades não são afetadas | desk | APROVADO | Fabril e a terceira unidade sem nenhum recálculo e sem mudança |
| 5.2-6 · Períodos encerrados são recalculados | desk | APROVADO | recálculos em out/2026 e no 3º trimestre, ambos com os meses fechados |
| 5.2-7 · Premiação paga: ajuste financeiro | desk | APROVADO | aprovada e paga (10/11); nota 10 → 8,5: pagamento original intacto (Pago, R$ 50, 10/11), regularização de −R$ 50 aberta e depois registrada |
| 5.2-8 · Recálculo repetido sem duplicidade | desk | APROVADO | "Atualizar apuração" 2 vezes: nada novo (recálculos / premiações / regularizações = 18/360/1) |
| 5.2-9 · Histórico completo das alterações | desk | APROVADO | 18 recálculos na tela = banco, cada um com data, período, setor, auditoria de origem, notas, resultado, valores, motivo e responsável; 3 só do Inventário |
| 5.2-10 · Painéis atualizados e consistentes | desk | APROVADO | Painel: valor conquistado R$ 500,00 e valor pago R$ 50,00 = banco (o pago continua o original; o conquistado segue o recálculo); recálculos no Registro de ações |

Erros de JavaScript: 0.

Banco: `testes/09_testes_fotos_recalculo.sql` (9 grupos) passou; `npm run testes` sem falhas.

Regressão: v1.5 27/27 (o caso "sem envio de foto" passou a conferir o envio, como pedido), v1.4 23/23, v1.3 22/22, v1.2 79 aprovados / 0 reprovados / 6 não testados (exigem aparelho real).

Navegadores: Chrome no computador e Chrome no celular Android (emulado). O Edge usa o mesmo motor do Chrome, mas não foi aberto aqui; a câmera real do celular também precisa de um teste num aparelho.

Preparar: `bash testes/homologacao/preparar_v15.sh`; rodar: `python3 testes/homologacao/homologacao_v16.py`.
