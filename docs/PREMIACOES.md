# Premiações do Programa 5S (v1.6.0)

As regras ficam no banco (migration 10) e valem igual em qualquer tela ou chamada.

- **Participantes:** o administrador escolhe os setores de cada modalidade em **Admin › Premiações**, por unidade. A tabela é `configuracao_premiacoes`.
- **Resultados:** a apuração é gravada em `historico_premiacoes`.
- **Quando a apuração roda:** sempre que o administrador abre a tela **Premiações**, ou no botão **Atualizar apuração**.

## Nota considerada

- **Setor premiado:** vale a **nota final** (depois da penalização coletiva) da **última Auditoria do Mês** válida do setor no período (mês ou trimestre).
- **Áreas comuns, na condição das administrativas:** vale a **nota original**, a mesma usada para disparar a penalização coletiva.

## Modalidades

| Modalidade | Periodicidade | Valor | Regra |
|---|---|---|---|
| Troféu Rotativo 5S | Mensal | Não financeira | Concorrem as áreas com nota ≥ 8 no mês. A maior nota fica com a tutela mensal. Empate → sorteio entre as empatadas, registrado com data, participantes, resultado e responsável (sorteio eletrônico feito pelo sistema ou resultado de sorteio presencial). |
| Áreas produtivas/operacionais | Mensal | R$ 50,00 | Recebem as áreas participantes com nota 10 no mês. |
| Áreas administrativas | Trimestral | R$ 100,00 | Nota 10 na auditoria oficial do trimestre **e** nenhuma área comum abaixo de 8 no último mês do trimestre **e** Auto Auditoria em cada um dos 3 meses (exigência que pode ser ligada ou desligada em cada participação). |
| Áreas de suporte | Trimestral | Parametrizável | Valor e nota exigida definidos em cada participação. Sem nota exigida, a apuração fica "Aguardando avaliação". Não segue a regra das administrativas. |

Valores e notas padrão podem ser ajustados em cada participação.

## Status

| Status | Quando |
|---|---|
| Aguardando avaliação | Falta informação (auditoria ainda não feita, mês aberto, empate sem sorteio, critério não definido). Nunca conta como conquistado. |
| Elegível | Todas as condições atendidas. Enquanto o período estiver aberto, é provisório. |
| Não elegível | Alguma condição não foi atendida (o motivo aparece na tela). |
| Premiação aprovada | Troféu validado pelo administrador. |
| Pagamento pendente | Premiação financeira validada, a pagar. |
| Pago | Pagamento registrado com data. |

**Aprovar** exige o período fechado no **Fechamento do mês**.

**Reabrir** uma premiação validada é só para o administrador geral e exige motivo.

## Recálculo automático (v1.6)

Sempre que uma nota muda, o banco refaz as premiações **já apuradas** que podem ter sido afetadas. Isso vale para ajuste de nota, cancelamento, penalização coletiva recalculada e nova auditoria.

- **O que é recalculado:** só a unidade da auditoria, no mês dela (Troféu Rotativo e mensal operacional) e no trimestre dela (administrativas e suporte). Outras unidades e períodos não mudam.
- **Quando:** no fim da mesma operação, depois da penalização coletiva, uma vez só por unidade e período (`premiacoes_fila` + gatilho adiado).
- **Período fechado:** é recalculado. O fechamento não impede a correção de uma nota ajustada com justificativa.
- **Validada e ainda não paga:** se o resultado continuar elegível com o mesmo valor, a validação fica. Se mudar, a validação é desfeita, a premiação volta ao novo status e o motivo fica nas observações.
- **Paga:** o pagamento original (status Pago, valor e data) não muda. O resultado recalculado fica em `recalculado_status`, `recalculado_valor` e `recalculado_nota`.
    - Se o valor devido ficar diferente do pago, abre uma regularização pendente em `premiacoes_regularizacoes`, com o valor pago, o devido e a diferença.
    - Se um novo recálculo voltar ao valor pago, a regularização se encerra sozinha ("sem diferença").
    - Quem administra as premiações da unidade registra o ajuste feito ou dispensa, sempre com descrição.
- **Histórico:** `historico_recalculos_premiacoes` guarda cada mudança de resultado e nunca é apagado. Cada registro tem a premiação, o setor, o período, a auditoria de origem, as notas antes e depois, o status, o valor e o conquistado antes e depois, o motivo, o responsável e a data. O Registro de ações também anota cada recálculo.
- **Sem duplicidade:** resultado igual não grava nada. Continua um único resultado por setor, modalidade e período, e no máximo uma regularização pendente por premiação.
- **Mudança de configuração:** trocar participantes, valores ou exigências continua valendo só para os períodos abertos.

## Períodos fechados e configuração

Mudanças na configuração (setores participantes, valores, exigências) não alteram períodos já fechados. Retirar ou desativar um setor tira esse setor só dos períodos abertos, e o histórico fica preservado.

## Pontos a confirmar com o Programa 5S

1. **Autoauditorias das administrativas:** a frase do documento original estava cortada no print. A regra implementada é a leitura literal: pelo menos uma Auto Auditoria em cada mês do trimestre. A exigência pode ser desligada por participação.
2. **Áreas de suporte:** valor e critério continuam parametrizáveis até a confirmação.
3. **Fora deste pacote**, porque o pedido foi implementar só os itens descritos: a premiação anual de auditores (R$ 250 para os 3 com mais auditorias) e o "Quebra-cabeça do Léo 5S". O gráfico de auditorias por auditor já dá a base para a premiação de auditores.
