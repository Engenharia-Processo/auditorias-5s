# Homologação da v1.3.0

Ambiente: réplica local do Supabase (mesmas APIs, RLS e funções reais), build de produção com a faixa "Ambiente de homologação". Dados de teste: `testes/homologacao/dados_v13.sql` (369 auditorias de 2026, meses de jan a nov fechados e publicados, penalizações reais, agenda de dezembro de 3 auditores e áreas padrinho). A produção não foi alterada.

## Resultado

- Telas novas e alteradas (v1.3): **22 de 22 aprovados**, 0 reprovados, nenhum erro de JavaScript. Cada caso confere o número da tela com o SQL direto no banco.
- Roteiro completo da v1.2, repetido sobre a v1.3: **79 aprovados, 0 reprovados**, 6 não testados (os mesmos da v1.2: dependem de contas reais ou de aparelho físico).
- Banco (`npm run testes`): todos os grupos passaram, inclusive os novos `05_testes_premiacoes.sql` (7 grupos) e `06_testes_acesso_auditor.sql` (4 grupos), migração ida e volta e backup com restauração.

## Casos da v1.3

| Módulo | Caso | Ambiente | Esperado | Status | Evidência |
|---|---|---|---|---|---|
| Navegação | Acesso Premiações ao lado de Relatórios | Desktop 1366×900 · Chrome | item Premiações logo depois de Relatórios | APROVADO | Auditar · Gestão · Relatórios · Premiações · Admin · Público |
| Premiações | Painel: indicadores conferem com o banco | Desktop 1366×900 · Chrome | previsto, conquistado e quantidades iguais ao SQL | APROVADO | previsto R$ 7.800,00, conquistado R$ 3.000,00, 51 premiações mensais (iguais ao banco) |
| Premiações | Filtros por unidade e trimestre | Desktop 1366×900 · Chrome | indicadores recalculados para o filtro | APROVADO | Matriz 3º trimestre: R$ 350,00 |
| Premiações | Linha do tempo com períodos e valores | Desktop 1366×900 · Chrome | 4 trimestres, modalidades, previsto/conquistado/pago | APROVADO | 4 trimestres com mensais operacionais, administrativas e suporte |
| Premiações | Troféu: maior nota e empates | Desktop 1366×900 · Chrome | um vencedor por mês e unidade; empates sinalizados | APROVADO | 9 meses com vencedor, 27 empate(s) aguardando sorteio |
| Premiações | Registro do sorteio de empate | Desktop 1366×900 · Chrome | data, participantes, resultado e responsável gravados | APROVADO | sorteio eletrônico gravado com participantes e responsável (eletronico/3/true) |
| Premiações | Validação e pagamento (R$ 50 operacional) | Desktop 1366×900 · Chrome | aprovar e registrar pagamento com data | APROVADO | Central de Resíduos: elegível → aprovada → paga (R$ 50,00, carga Alelo) |
| Premiações | Trimestral administrativa R$ 100 e condições | Desktop 1366×900 · Chrome | critérios atendidos/não atendidos visíveis | APROVADO | 9 elegível(is) e 11 não elegível(is) com motivo (nota 10, áreas comuns, autoauditorias) |
| Admin | Setores participantes por modalidade e unidade | Desktop 1366×900 · Chrome | incluir/editar participações pelo Admin | APROVADO | participante incluído sem código (36 → 37) |
| Admin | Áreas Padrinho: cadastro, edição, pesquisa e histórico | Desktop 1366×900 · Chrome | CRUD sem código e histórico | APROVADO | cadastrar, pesquisar, editar e histórico (2 alterações) |
| Admin | Controle de versões | Desktop 1366×900 · Chrome | versão do app, do banco, ambiente e histórico | APROVADO | app 1.3.0 = banco 1.3.0; histórico 1.0.0 a 1.3.0 |
| Gestão | Filtro trimestral integrado | Desktop 1366×900 · Chrome | indicadores do trimestre | APROVADO | 2º trimestre/2026: 96 auditorias (igual ao banco) |
| Gestão | Gráfico vertical de auditorias por auditor | Desktop 1366×900 · Chrome | barras com o total por auditor + tabela; só concluídas | APROVADO | contagem por auditor igual ao banco: {'Edison (Administrador)': '32', 'Ana Auditora': '23', 'Bruno Auditor': '22', 'Carla Auditora': '19'} |
| Relatórios | Relatório trimestral (e os demais) | Desktop 1366×900 · Chrome | opção Trimestral; consolida jan–mar | APROVADO | 1º trimestre/2026: 99 auditorias; mensal, semestral e anual continuam gerando |
| Painel Público | Notas setoriais, resultados mensais e trimestrais | Desktop 1366×900 · Chrome | médias calculadas = banco; filtros unidade/ano/mês/trimestre | APROVADO | junho/2026 nota geral 9.704; 2º tri 9.576 (iguais ao banco) |
| Acesso dos auditores | Auditor vê só as próprias auditorias (2 unidades) | Android (Pixel 7, toque) · Chrome | somente agendamentos dele | APROVADO | 4 auditorias programadas em 1 unidades, só as dela |
| Áreas Padrinho | Consulta do auditor (somente ativas, suas unidades) | Android (Pixel 7, toque) · Chrome | lista somente leitura | APROVADO | 6 áreas padrinho ativas das unidades dela (inativas ocultas) |
| Acesso dos auditores | Iniciar a auditoria programada | Android (Pixel 7, toque) · Chrome | status muda para Em andamento | APROVADO | abriu o formulário pela agenda; agendamento passou a Em andamento |
| Acesso dos auditores | Sem agendamento: só Auto Auditoria | Android (Pixel 7, toque) · Chrome | Auditoria do Mês só pela agenda | APROVADO | sem agendamento, só a Auto Auditoria aparece |
| Acesso dos auditores | Bloqueio no servidor (alterando a consulta) | Android (Pixel 7, toque) · Chrome | RLS e funções recusam dados de outro auditor | APROVADO | API direta: 0 agendamentos do Bruno, só auditorias dela, iniciar recusado (HTTP 403) |
| Acesso dos auditores | Auditor sem agenda vai ao Painel Público | Android (Pixel 7, toque) · Chrome | mensagem + acesso direto ao painel | APROVADO | mensagem informativa + Painel Público aberto, sem acesso administrativo |
| Responsividade | Telas novas no celular | Android (Pixel 7, toque) · Chrome | menu com Premiações visível; sem rolagem lateral | APROVADO | sem rolagem lateral (412px), menu inteiro visível com o novo item |

## Correções feitas durante a homologação

- Indicadores com valores em R$ alargavam a tela no celular (431 px numa tela de 412 px): agora quebram dentro do cartão.
- Com o item Premiações, o menu ficava escondido numa rolagem lateral entre 720 e 1279 px: agora vai para uma segunda linha.
- Filtros escondidos continuavam visíveis (regra de estilo anulava o `hidden`): corrigido para todas as telas.
- Admin: o link direto para uma aba (`admin.html#premiacoes`) não trocava de aba sem recarregar: corrigido.

## Não testado aqui

- Edge e Safari reais, câmera de aparelho físico, login Microsoft e link por e-mail (como na v1.2).
- Projeto Supabase real: as migrations 10 e 11 só serão aplicadas na produção depois da sua aprovação.

Capturas: `PRINTS_HOMOLOGACAO_v13/` (29 telas).
