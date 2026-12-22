# Regras de negócio

Cada regra aparece com:

- **onde é garantida**: no servidor, o que vale de verdade;
- **onde está a referência**: em JavaScript puro, sem banco;
- **o teste que prova que as duas dão o mesmo resultado.**

| # | Regra | Garantida em (servidor) | Referência (`web/js/regras/index.js`) | Testes |
| --- | --- | --- | --- | --- |
| 1 | Nota = Conformes ÷ (Conformes + Não conformes) × 10, com 3 casas e arredondamento para cima a partir de 0,0005. N/A fica fora. Se tudo for N/A, não há nota. | `registrar_auditoria` | `calcularNota`, `contarResultados` | regras.test, equivalência (245 notas) |
| 2 | Nota final = nota − penalização, nunca abaixo de 0. A nota original é preservada. | `recalcular_penalizacao_unidade` | `calcularNotaFinal` | idem |
| 3 | **Penalização coletiva por unidade e mês** (detalhada abaixo) | `recalcular_penalizacao_unidade` | `calcularPenalizacaoColetiva`, `regrasVigentes` | testes 4 a 8 e 11 do banco, regras.test, equivalência (233 notas finais em cenários aleatórios) |
| 4 | Recálculo automático: área comum auditada depois, auditoria cancelada, parâmetro ou área comum alterados. Só meses abertos. | gatilhos `*_recalcular`, `cancelar_auditoria` | — | testes 6, 12 e 15 |
| 5 | Mês fechado não muda. Só o administrador geral reabre, com motivo, e ao reabrir aplica a regra vigente. | `fechar_competencia`, `reabrir_competencia` | `calcularPenalizacaoColetiva({ fechada })` | testes 13 e 15 |
| 6 | Validação da auditoria: tipo válido, responsável, todas as perguntas respondidas, Não conforme com foto ou observação, até 20 fotos por pergunta e fotos realmente enviadas. | `registrar_auditoria` (+ `arquivo_existe`) | `validarAuditoria`, `MAX_FOTOS_POR_PERGUNTA` | teste 9, regras.test |
| 7 | O auditor é sempre o usuário logado e só audita nas unidades autorizadas. | `registrar_auditoria`, `meu_auditor` | — | teste 3 |
| 8 | Cronograma: um agendamento ativo por setor, mês e tipo. Trocar o auditor não altera meses anteriores. Agendamento realizado fica travado. Vínculo automático com a auditoria. | `tg_cronograma_valida`, `registrar_auditoria` | — | testes 2, 3 e 16 |
| 9 | Situação do agendamento: Realizada, Cancelada, Em andamento, Atrasada (a data passou) ou Pendente. Usa o fuso de São Paulo. | `vw_cronograma` | `situacaoAgendamento`, `hojeSaoPaulo` | regras.test |
| 10 | Faixa de desempenho: ≥ 9 Excelente, ≥ 8 Bom, ≥ 7 Regular, abaixo disso Precisa melhorar. | `vw_publico_setores` | `faixaDesempenho` | regras.test |
| 11 | Painel público: sem dados pessoais e notas só depois que o mês é liberado. | `vw_publico_*` (únicas liberadas ao anônimo) | — | teste 14 |
| 12 | Permissões individuais por usuário e unidade (v1.4): Administrador Mestre, Analista, Auditor e Agente 5S; funcionalidade + tipo de acesso + status; público sem login. | RLS + `tem_permissao*`, `pode_*`, `admin_salvar_usuario` | — | testes 1, 2, 10, 18, 19 e 07_testes_permissoes (0 a 14) |
| 13 | Pergunta já respondida não é editada (cria-se uma nova versão). Registro de ações só para leitura. | `perguntas_protege_historico`, RLS | — | teste 18 |

A partir da v1.5, a tabela completa (RN01 a RN15, com autoauditoria, consolidação, ajuste de nota e ranking) está em `docs/DOCUMENTACAO_TECNICA.md`.

## Penalização coletiva, passo a passo

Vale para cada unidade, mês e regra vigente. A regra vigente é a classificação que dispara, com a nota mínima e os pontos dela, e a de início mais recente vale.

1. Para cada área da classificação que dispara, olha-se a **última** Auditoria do Mês dela no mês (não cancelada e com nota).
2. Se essa nota ficar abaixo da nota mínima, a área é uma **causa**. A nota mínima é a própria da área comum, se cadastrada, ou senão a da regra.
3. Se houver **ao menos uma causa**, cada uma das **outras** Auditorias do Mês da unidade naquele mês perde os pontos da regra **uma vez**, por mais causas que existam.
4. Ficam de fora:
   - as áreas causadoras;
   - os setores que não participam;
   - as Auto Auditorias;
   - as auditorias canceladas;
   - as outras unidades.
5. Regras de classificações diferentes se somam. Exemplo: áreas comuns tiram 1 ponto e áreas operacionais tiram 0,5, então uma auditoria pode perder 1,5.

## Mudar uma regra

1. Altere a função do servidor numa **nova** migration. As antigas nunca são editadas.
2. Altere a referência em `web/js/regras/index.js`.
3. Ajuste ou acrescente o caso em `testes/regras/regras.test.mjs` e em `testes/01_testes_seguranca.sql`.
4. Rode `npm run testes`. A equivalência precisa continuar OK.
5. Registre a mudança no `CHANGELOG.md`.
