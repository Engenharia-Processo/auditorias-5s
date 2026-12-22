# Registro de alterações

## 1.4.0 - Usuários, autenticação e controle individual de acessos

Só as alterações do controle de acesso. Telas, cálculos, regras de auditoria, premiações e Painel Público foram preservados.

- **Administrador principal:** um único usuário (marcado em `usuarios.administrador_principal`), com acesso total a todas as unidades e funcionalidades. É o único que concede permissões administrativas. Nenhum caminho (tela, API ou SQL comum) consegue desativá-lo, bloqueá-lo, rebaixá-lo, removê-lo ou criar outro principal.
- **Tipos de usuário:** Administrador principal, Analista e Auditor. O tipo não dá nenhuma permissão sozinho.
- **Permissões individuais** (tabelas `permissoes` e `usuarios_permissoes`): 22 permissões em 5 grupos (Consultas, Auditorias, Operação, Cadastros e Administração), marcadas uma a uma em caixas de seleção. Um usuário novo começa com tudo desmarcado.
- **Regras no servidor** (banco e função `gerenciar-usuario`):
  - cada tela e cada ação exige a sua permissão;
  - ninguém altera o próprio acesso;
  - ninguém concede uma permissão ou unidade que não tem;
  - permissões administrativas só pelo administrador principal; "Conceder permissões administrativas" não pode ser concedida.
- **Unidades por usuário:** a liberação vale em todas as consultas, relatórios, auditorias e cadastros.
- **Situação do usuário:** Ativo, Bloqueado (temporário, mantém permissões) ou Inativo. Bloqueado e inativo não fazem login (bloqueio na conta de autenticação) e não leem nenhum dado.
- **Primeiro acesso:** a senha inicial (digitada pelo administrador ou gerada pelo app) precisa ser trocada. Até a troca, o banco não entrega nenhum dado. A troca é conferida no servidor pela impressão do hash (a senha nunca é guardada).
- **Registro:** toda alteração de tipo, situação, unidades e permissões fica em Registro de ações, com o responsável, o antes e depois e a data.
- **Admin:** abas por permissão; Usuários com tipo, situação, unidades e permissões; nova aba **Permissões** com a relação das permissões e de quem tem cada uma.
- **Conversão dos perfis antigos** (mesmas funções de antes):
  - Administrador geral → Administrador principal;
  - Administrador da unidade, Gestor, Leitor e Consulta → Analista;
  - gerenciar usuários e o Registro de ações passam a ser só do administrador principal;
  - o antigo perfil Consulta continua sem fotos: nova permissão "Detalhes e fotos das auditorias".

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
