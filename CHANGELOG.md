# Registro de alterações

## 1.10.0 - Padrões 5S e impressão no Painel Público

Só acrescenta; as telas, fórmulas, regras de fechamento e de liberação das notas não mudaram.

- **Padrões 5S no Painel Público** (botão ao lado de Realizar autoauditoria, sem login): Foto Padrão (consulta, ampliação, impressão e exportação; folha Padrão × Atual com a foto do próprio ambiente quando o Mestre libera, sem gravar a foto do usuário) e Etiqueta Padrão de Identificação (modelo oficial, tamanhos do arquivo, só os campos liberados, prévia, impressão no tamanho real).
- **Admin › Padrões 5S:** cadastrar, editar, consultar, ativar e desativar fotos e etiquetas; leitura do arquivo oficial (.xlsx e .pptx interpretados; .docx e .pdf guardados, mas não disponibilizados); versões com histórico; utilização; situação da impressão por unidade e mês. Permissão nova **Padrões 5S: gerenciar** (administrativa).
- **Painel Público › Imprimir/Exportar auditoria** (aba Histórico) e **Imprimir/Exportar indicadores** (demais abas, A4 paisagem, com PLANO DE AÇÃO de 4 linhas), liberados só quando todas as avaliações previstas do período estão concluídas e o resultado do mês foi liberado. Sem login, o documento não traz nomes nem observações; fotografias nunca entram.
- Banco: migration 18 (tabelas padroes_*, bucket privado `padroes`, funções públicas e de gravação; `vw_publico_historico` ganha `documento_id` no fim). Catálogo com 18 permissões.

## 1.9.0 - Gestão, Relatórios e Admin › Indicadores

Só o que foi aprovado no planejamento técnico; fórmulas de nota, penalizações, premiações, cronograma, formulários e demais telas não mudaram.

- **Gestão › Trimestres:** aba nova logo depois de Semestres, com a mesma estrutura (nota final média por trimestre e unidade, penalizações por trimestre e tabelas por unidade, classificação e setor com variação). A aba Semestres e o filtro Trimestre continuam iguais.
- **Gestão › Notas setoriais › Comparativo completo** (mapa de calor): a tabela Histórico mensal por setor passa a ter meses, trimestres, nota do período (ANO no ano inteiro), Média original (opcional), NC e taxa de NC, ordenada pela nota do período, com cores por faixas configuráveis e destaque dos melhores e piores. Faixas iniciais iguais às de antes (9 e 7).
- **Gestão › Auditores › Cumprimento do cronograma por auditor planejado (% feitas por ele):** gráfico novo e coluna Feitas por outro. Correção aprovada: o cumprimento conta só os agendamentos que o próprio auditor planejado realizou (antes, uma auditoria registrada com outro auditor contava para o planejado).
- **Relatórios › Indicadores de não conformidades:** NC por mês e por trimestre (ano inteiro escolhido) e rankings de setores por quantidade de NC e por taxa de NC (NC ÷ (C + NC) × 100, sem N/A) no período do relatório; seguem Unidade, Classificação, Setor e Tipo; aparecem na tela e na impressão.
- **Admin › Indicadores:** mostrar/ocultar, ordem, faixas e cores, quantidade nos rankings, valores nas barras e Restaurar padrão. Permissão nova **Indicadores: configurar** (administrativa: só o Administrador Mestre concede). Cada alteração vai para o Registro de ações.
- Banco: migration 17 só acrescenta a tabela `configuracao_indicadores`, duas funções e a permissão (catálogo com 17 permissões).

## 1.8.0 - Compartilhamento do aplicativo e acompanhamento na Autoauditoria

Só a inclusão pedida; login, cadastros, permissões, painéis, formulários, indicadores, gráficos, filtros e regras não mudaram.

- **Admin > Compartilhamento** (só o Administrador Mestre): campo para o endereço oficial do aplicativo, botões Salvar link, Copiar link e Compartilhar aplicativo, e o link cadastrado com data e responsável.
- Validações: não salva vazio nem endereço inválido (exige endereço completo, `https://` ou `http://`); avisa quando não há link; o servidor confere de novo.
- Compartilhar usa o recurso do aparelho (WhatsApp, Teams, e-mail no celular); onde não existe, copia o link e avisa.
- O link fica guardado no banco até o Mestre trocar; cada troca vai para o Registro de ações com o antes e o depois.
- O link não libera nada: quem o abre passa pelo login e só vê o que as permissões dele permitem.
- **Autoauditoria (Painel Público):** a linha de contagem do topo virou a mesma barra fixa no rodapé da Auditoria do Mês, com total, respondidas, pendentes, C, NC, N/A, fotos e **nota parcial** em tempo real (mesma função de cálculo da auditoria oficial; o servidor continua calculando a nota gravada). Só a tela de autoauditoria mudou.
- **Cabeçalho:** o nome do usuário logado aparece também no celular, ao lado de Sair (o perfil fica oculto no celular por espaço; no computador continua "Nome · Perfil"). Telas públicas continuam só com Entrar. Sem mudança no banco nem no login.

## 1.7.0 - Correção de respostas, permissões de conferência, autoauditoria igual à oficial e Limpar filtros

Só os ajustes pedidos; fórmulas, pesos, critérios de N/A e de penalização foram preservados.

- **Autoauditoria igual à Auditoria oficial:** mesmas perguntas, alternativas e critérios. Agora também mostra a instrução das perguntas que têm uma, o campo de observação aparece em todas as perguntas e o Não conforme exige observação **ou** foto, como na auditoria oficial.
- **Fim do ajuste manual da nota** (decisão do Administrador Mestre): a nota vem sempre das respostas. Os ajustes já feitos continuam no histórico.
- **Corrigir respostas** (detalhe da auditoria, na Gestão e no Fechamento do mês): troca a alternativa de uma pergunta (Conforme, Não conforme ou N/A), com justificativa obrigatória. O servidor recalcula a nota com a mesma fórmula, a penalização coletiva da unidade (sem duplicar e sem manter desconto antigo) e as premiações. Vale em mês aberto ou fechado e em auditorias oficiais e autoauditorias.
- **Histórico de correções:** pergunta, alternativa, nota, penalização e nota final antes e depois, outros setores cuja penalização mudou, justificativa, responsável, data e se o mês estava fechado. Nada é apagado. A nota original do envio continua guardada.
- **Permissões novas, concedidas só pelo Administrador Mestre:** Alterar alternativas das respostas e Consultar histórico de alterações (independentes). "Visualizar auditorias para conferência" é a Auditorias: Consultar que já existia. Nenhuma vem automaticamente para Analistas.
- **Gestão > Correções:** aba com o histórico de correções, só para quem tem Consultar histórico de alterações.
- **Limpar filtros** também em Relatórios, Premiações e Painel Público.

## 1.6.0 - Fotos na autoauditoria e recálculo automático das premiações

Publicada junto com a 1.4.0 e a 1.5.0. Só as duas correções pedidas; telas, regras e cálculos aprovados foram preservados.

- **Fotos na autoauditoria do Painel Público:** câmera do celular ou galeria, até 20 fotos por pergunta, pré-visualização, legenda, trocar e remover antes de concluir. As fotos vão para o mesmo banco de imagens das auditorias (bucket `fotos` e tabela `imagens`), ligadas à pergunta, à autoauditoria, ao setor e à unidade. Aparecem no detalhe e nos relatórios para quem tem Auditorias: Consultar. Sem login, o servidor só aceita fotos na pasta de uma autoauditoria aberta por ele (válida por 2 horas, de uma área de suporte) e não permite ler nem apagar fotos.
- **Recálculo automático das premiações:** ajuste de nota, cancelamento, penalização recalculada ou nova auditoria refazem, no fim da mesma operação, as premiações já apuradas da unidade e do período (mês e trimestre), inclusive com o período fechado. Outras unidades e períodos não são tocados.
- **Premiação validada e ainda não paga:** continua validada se o resultado continuar o mesmo; se mudar, a validação é desfeita e o motivo fica anotado.
- **Premiação paga:** status, valor e data do pagamento original não mudam. O resultado recalculado fica ao lado e, se o valor devido mudar, abre uma regularização (diferença a pagar ou a devolver). O administrador registra o ajuste feito ou dispensa, com justificativa.
- **Histórico de recálculos:** cada mudança guarda premiação, unidade, setor, período, auditoria de origem, notas antes e depois, resultado e valores antes e depois, motivo, responsável e data. Nova aba **Recálculos e regularizações** em Premiações, e o indicador "Regularizações pendentes".
- **Sem duplicidade:** repetir o recálculo sem mudança nos dados não gera nada novo; continua um único resultado por setor, modalidade e período.
- **Painel de Premiações:** o "Valor conquistado" segue o resultado recalculado; o "Valor pago" continua sendo o que foi efetivamente pago.

## 1.5.0 - Autoauditoria pelo Painel Público, indicadores gerenciais, ajuste de nota e documentação

Publicada junto com a 1.4.0. Telas, cálculos e regras anteriores foram preservados.

- **Realizar autoauditoria:** botão no Painel Público, sem login e sem código. Qualquer colaborador faz a autoauditoria mensal de uma área de suporte com o formulário oficial do setor, sem fotos. Fica como Auto Auditoria, origem Painel Público, com o nome de quem fez (nunca exposto no público). Limites contra abuso: 3 por setor por dia e 30 por unidade por hora.
- **Prevalência:** a Auditoria oficial do mês prevalece no resultado do setor; a autoauditoria continua guardada. O Painel Público mostra o marcador Autoauditoria ou Auditoria oficial do mês, a nota provisória da autoauditoria e a nova aba Histórico.
- **Gráficos novos:** Autoauditorias realizadas × Auditorias do mês (Painel Público e Gestão); Itens dos formulários com maior incidência de não conformidades (Gestão > Visão geral, só oficiais).
- **Gestão > Autoauditorias:** previstas, realizadas, % de cumprimento, áreas que fizeram e que não fizeram, comparação com as oficiais.
- **Ranking de auditorias realizadas por auditor:** só Auditorias do Mês programadas no cronograma e concluídas; empates na mesma posição.
- **Departamento Técnico:** média dos 4 setores técnicos da Matriz; pendente até todos terem nota (Gestão, Relatórios e Painel Público).
- **Fechamento do mês:** lista das auditorias do mês, que abrem em detalhe. **Ajustar nota** com justificativa obrigatória, também em mês fechado (Mestre ou permissão Auditorias: Administrar); a nota registrada fica preservada e cada ajuste entra no histórico e no Registro de ações, com recálculo da penalização.
- **Documentação:** documentação técnica com regras RN01 a RN15 e manuais do Administrador Mestre, dos Analistas e do Painel Público (docs/DOCUMENTACAO_TECNICA.md e docs/manuais/).

## 1.4.0 - Administrador Mestre, Analistas, Auditores, Agentes 5S e controle individual de acessos

Telas, cálculos, regras de auditoria, premiações e Painel Público foram preservados.

- **Administrador Mestre:** usuário único e protegido no banco, com acesso total. É o único que concede funcionalidades administrativas.
- **Áreas separadas no Admin:** Analistas, Auditores e Agentes 5S. Cada cadastro tem nome completo, login, senha inicial (digitada ou gerada), data de inclusão, situação (Ativo, Bloqueado ou Inativo), unidades autorizadas e permissões. Auditor e Agente 5S também têm setor e unidade de trabalho, que servem só para cadastro e consulta. O Agente 5S é independente dos Auditores: não realiza auditorias e não entra nas consultas de auditores.
- **Permissões:** funcionalidade + tipo de acesso (Visualizar, Consultar, Cadastrar, Editar, Excluir, Administrar) + status (Ativa ou Suspensa), tudo conferido no banco. Nova aba **Permissões** para gerenciar por usuário, com a relação das funcionalidades.
- **Regras:** ninguém amplia o próprio acesso nem concede o que não tem; funcionalidades administrativas só pelo Mestre; inativo ou bloqueado não faz login; primeiro acesso com troca obrigatória conferida no servidor; todo o histórico fica no Registro de ações, com o antes e depois.
- **Gráficos:** valores escritos em todos os gráficos de Gestão, Painel Público e Premiações (barras, linhas e rosca), sem sobreposição. As notas aparecem com 3 casas, como nos indicadores.
- **Correções:**
  - Gestão: trocar um filtro enquanto a tela carregava fazia a troca ser ignorada. Agora a busca é refeita;
  - Painel Público e Premiações: uma carga antiga não sobrescreve mais uma mais nova;
  - desempenho: as regras de acesso passaram a ser calculadas uma vez por consulta, e as consultas da Gestão ficaram de 5 a 90 vezes mais rápidas.
- **Conversão dos perfis antigos:** mesmas funções de antes (ver docs/PERMISSOES.md). Gerenciar usuários, Backups e Registro de ações passam a ser do Mestre.

## 1.3.0 - Premiações, filtro trimestral, acesso individual dos auditores, Painel Público ampliado e Áreas Padrinho

Só acréscimos, mais as restrições de acesso pedidas. Identidade visual, formulários, pontuação, penalização coletiva, cronograma, fotos e relatórios existentes foram preservados.

- **Relatórios:** opção **Trimestral** (1º jan–mar, 2º abr–jun, 3º jul–set, 4º out–dez), com os blocos de resultados por unidade e notas por setor e mês. Fotos, penalizações e impressão em PDF continuam iguais.
- **Gestão:** filtros **Trimestre** e **Semestre** integrados aos demais (mês, trimestre e semestre se excluem). Novo gráfico vertical **Auditorias realizadas por auditor**: total sobre cada barra e tabela com auditor, quantidade, unidade e período. Conta só auditorias concluídas, sem agendamentos pendentes e sem canceladas.
- **Premiações** (novo acesso ao lado de Relatórios):
  - painel com indicadores, filtros, gráficos e tabela de modalidades;
  - linha do tempo dos 4 trimestres;
  - Troféu Rotativo: um vencedor por mês e unidade, empate com sorteio eletrônico ou presencial registrado;
  - histórico com aprovação, pagamento (data), observação, reabertura e exportação para Excel.
- **Regras de premiação (banco):**
  - Troféu Rotativo: nota ≥ 8, maior nota vence, empate vai a sorteio;
  - mensal operacional: R$ 50 para nota 10;
  - trimestral administrativa: R$ 100 para nota 10 na auditoria oficial do trimestre, sem área comum abaixo de 8 no último mês e com autoauditorias mensais (exigência que pode ser ligada ou desligada);
  - suporte trimestral: valor e nota parametrizáveis; sem critério definido, fica "Aguardando avaliação";
  - períodos fechados e premiações validadas nunca são recalculados.
- **Admin › Premiações:** setores participantes escolhidos livremente por modalidade e unidade (tabela `configuracao_premiacoes`), com vigência e histórico. Nada fica fixo no código.
- **Acesso individual dos auditores** (perfil Auditor):
  - vê e realiza só o que está programado para ele, em qualquer unidade (vínculo por ID usuário → auditor);
  - a Auditoria do Mês exige agendamento dele; a Auto Auditoria continua livre;
  - auditorias, respostas, fotos e indicadores de outros auditores ficam bloqueados no banco (RLS, funções e gatilhos), não só escondidos;
  - a tela inicial vira **Minhas auditorias**; sem agendamentos, mostra uma mensagem e o botão do Painel Público.
- **Painel Público ampliado** (continua sem login e somente leitura):
  - abas Notas setoriais, Resultados mensais e Resultados trimestrais;
  - filtros Unidade, Ano, Mês e Trimestre;
  - notas só dos meses liberados pela administração, como antes.
- **Áreas Padrinho:** tabela `areas_padrinho` por unidade. Admin › Áreas padrinho permite cadastrar, editar, ativar e desativar, filtrar, pesquisar e ver o histórico. Os auditores consultam as ativas das suas unidades.
- **Controle de versões:** tabela `versoes_sistema`; Admin › Versões mostra a versão do app, do banco, o ambiente, o código publicado e o histórico.
- **Mascote Léo 5S:** selo "Programa 5S" tratado (recorte, bordas, resolução), usado nos cabeçalhos das telas.
- **Banco:** migrations 10 e 11. Tabelas novas: `modalidades_premiacao`, `configuracao_premiacoes`, `historico_premiacoes`, `sorteios_premiacao`, `versoes_sistema`, `areas_padrinho`. Views de gestão recriadas com a restrição do auditor.
- **Celular e telas médias:** indicadores em R$ não alargam a tela; entre 720 e 1279 px o menu vai para uma segunda linha.
- **Testes novos:**
  - `05_testes_premiacoes.sql` (7 grupos);
  - `06_testes_acesso_auditor.sql` (4 grupos);
  - homologação de tela da v1.3: 22 casos em desktop e Android, conferidos com o banco;
  - homologação da v1.2 repetida: 79 aprovados.

## 1.2.0 - Backup automático mensal e homologação

- **Backup mensal automático** fora do app:
  - gera `.dump` (pg_dump customizado), `.sql` (estrutura e comandos de restauração), `.zip` das fotografias e as identidades, com nomes que identificam sistema, ambiente, data, competência e versão;
  - instantâneo consistente;
  - valida os arquivos;
  - **testa a restauração num servidor separado** (checksums, relacionamentos, fotos e uma auditoria registrada no banco restaurado);
  - envia a um destino independente (pasta ou compartilhamento de rede, ou qualquer destino rclone: servidor da empresa, SharePoint, nuvem) e confere a cópia.
- **Falhas:** registradas, não marcam concluído, avisam no Teams e no Admin, têm novas tentativas automáticas limitadas e aceitam pedido manual.
- **Tabelas novas** `configuracao_backup` e `historico_backups` (migration 09). Nenhuma tabela existente foi alterada.
- **Tela Admin > Backups:** último, próximo, falhas, teste de restauração, histórico com filtro, local dos arquivos e agendamento editável.
- **Execução:** GitHub Actions horário e leve (só executa quando está na hora), com alternativas para servidor Linux (systemd) e Windows (Agendador).
- **Homologação de ponta a ponta:** réplica local do Supabase (mesmas APIs, RLS real, função real), roteiro completo nas telas de desktop e celular, cenários de penalização entre unidades e acesso indevido. Resultado: 79 aprovados, 0 reprovados e 6 não testados (dependem das contas reais ou de aparelho). Correções: tabela do histórico de backups e menu/abas no celular.
- **Documentos:** IMPLANTACAO.md e HOMOLOGACAO.md; BACKUP.md e MIGRACAO.md (roteiro para o servidor da empresa) reescritos.

## 1.1.0 - Arquitetura modular (branch `arquitetura-modular`)

Sem mudança visual nem funcional: telas, identidade, campos, regras, histórico e fluxos preservados.

- **Front em camadas:** telas → serviços (`dados`, `arquivos`, `autenticacao`) → contrato neutro → adaptador do provedor (`web/js/infra/supabase/`). Nenhuma tela usa mais a biblioteca do Supabase; a biblioteca é carregada só pelo adaptador.
- **Configuração central:** `DATABASE_PROVIDER`, `DATABASE_URL`, `DATABASE_PUBLIC_KEY`, `DATABASE_SCHEMA`, `STORAGE_PROVIDER`, `STORAGE_BUCKET`, `AUTH_PROVIDER` (nomes antigos `SUPABASE_URL`/`SUPABASE_ANON_KEY` continuam aceitos). `.env.example` documentado.
- **Regras de negócio puras** em `web/js/regras/` (nota, penalização coletiva, validação, cronograma, desempenho), usadas pela tela e pelos testes.
- **Banco:** migration 08 cria o módulo de compatibilidade (6 funções) e faz todas as funções e políticas usarem ele; nenhuma tabela ou dado alterado. Funções internas do módulo não ficam expostas.
- **Migração e backup:** `scripts/migracao/` (exportar, baixar fotos, importar com ids preservados e em transação, validar com checksums, órfãos, fotos e contadores).
- **Testes novos:** verificação de camadas no build; 9 testes de regras; 237 auditorias aleatórias com equivalência banco × regras; ida e volta de migração; teste 20 (portabilidade).
- **Documentação:** `docs/` (arquitetura, modelo de dados gerado do banco, regras, configuração, migração, backup, testes, versões).

## 1.0.0 - Versão estável de referência (tag `v1.0.0-estavel`)

- 17 tabelas, cronograma, penalização coletiva por unidade, fechamento do mês, administrador da unidade, gestão com 8 análises, relatórios mensal/semestral/anual, painel público sem login.
