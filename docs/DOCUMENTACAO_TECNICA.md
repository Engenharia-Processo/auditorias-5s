# Auditorias 5S Hennings — Documentação técnica v1.9

Dec 22, 2026 · @Edison

O aplicativo de auditorias 5S roda no navegador (GitHub Pages) e guarda tudo no Supabase (banco, login e fotos). Esta é a referência técnica da versão 1.9.0: como o sistema é montado, onde cada dado mora e quais regras o servidor garante.

## Arquitetura

O site é estático: o GitHub Pages entrega HTML, CSS e JavaScript, e o navegador conversa direto com o Supabase. Nenhuma regra de negócio, senha ou chave privada roda no navegador; o que vale é o que o banco aceita.

*Diagram: O navegador só fala com o Supabase; o servidor decide o que cada um vê (arquitetura · GitHub, navegador e Supabase)*

GitHub · Repositório · código e migrations · GitHub Pages · publica o site · Actions · testes e build · Backup mensal · destino fora do GitHub\
Navegador · Painel Público · sem login, só leitura · Autoauditoria · sem login, só suporte · App com login · auditar, gestão, admin · Relatórios · conforme permissão\
Supabase · Auth · login, senha com hash · PostgreSQL + RLS · regras e permissões · Storage · fotos privadas · Edge Function · cadastro de usuários\
entrega\
o site\
sessão\
\+ RLS

- **Chave pública (publishable)**: a única chave no código do site. Sozinha não lê nada: as tabelas só respondem pelas regras de RLS e pelas funções do servidor.
- **Sessão**: o login gera um token do Supabase Auth; o banco identifica a pessoa por ele (`auth.uid()`) e aplica as permissões dela.
- **Público sem login**: o papel `anon` só alcança as views `vw_publico_*` e três funções da autoauditoria.
- **Backups**: rodam pelo GitHub Actions, mas os arquivos vão para um destino externo (rclone), nunca para o repositório.
- **Camadas no front**: `web/js/infra/` isola o Supabase (dados, arquivos, autenticação), `web/js/regras/` tem as regras em JavaScript puro usadas só como referência e nos testes de equivalência.

## Módulos, páginas e arquivos

Cada página é um HTML com um módulo JavaScript próprio; o build (`scripts/build.mjs`) junta, versiona os arquivos e grava a configuração pública do ambiente.

| Página | Módulo | Quem acessa | O que faz |
| --- | --- | --- | --- |
| `publico.html` | `publico.js` | qualquer pessoa, sem login | andamento do mês, notas setoriais, resultados mensais e trimestrais, histórico, marcador Autoauditoria x Auditoria oficial, consolidação |
| `autoauditoria.html` | `autoauditoria.js` | qualquer pessoa, sem login | autoauditoria mensal das áreas de suporte, com o formulário oficial do setor, sem fotos |
| `index.html` | `auditar.js (tela de login)` | todos | login por usuário (nome + crachá), troca de senha no primeiro acesso |
| `auditar.html` | `auditar.js` | Mestre e quem tem Auditorias: Cadastrar | auditoria pelo cronograma, com fotos, rascunho local e envio |
| `painel.html` | `painel.js` | Gestão: Visualizar | Gestão: visão geral, notas setoriais, autoauditorias, semestres, auditores (ranking), conformidade, recorrência, penalizações, histórico |
| `relatorio.html` | `relatorio.js` | Relatórios: Visualizar | relatórios mensal, trimestral, semestral e anual, com fotos quando permitido |
| `premiacoes.html` | `premiacoes.js` | Premiações: Visualizar | ranking de premiação, sorteios e histórico |
| `admin.html` | `admin.js` | Mestre e permissões administrativas | cronograma, fechamento do mês, usuários, permissões, setores, padrinhos, parâmetros, unidades, perguntas, auditorias, registro de ações, backups, versões |

Arquivos de apoio:

- `web/js/comum.js`: menu, login exigido, perfil (`pode`, `podeUnidade`, `mestre`), detalhe da auditoria com histórico e **Ajustar nota**, formatação.
- `web/js/graficos.js`: plugin que escreve o valor em cada barra, fatia e ponto dos gráficos.
- `web/js/infra/supabase/`: única camada que conhece o Supabase (consultas, RPC, arquivos, sessão).
- `web/js/regras/index.js`: regras em JavaScript puro, comparadas com o servidor nos testes.
- `supabase/migrations/`: 13 migrations, nunca editadas depois de aplicadas; `supabase/functions/gerenciar-usuario/`: Edge Function de cadastro e senha.
- `scripts/`: build, backup, restauração, exportação/importação (`scripts/migracao/tabelas.txt` lista a ordem das tabelas).
- `testes/`: testes do banco (01 a 10), regras, camadas, migração, backup e homologação no navegador (`testes/homologacao/`).

## Banco de dados

São 36 tabelas e 20 views no esquema `public`, todas com RLS. A referência campo a campo fica em `docs/MODELO_DE_DADOS.md` (gerado do banco). As tabelas se agrupam assim:

| Grupo | Tabelas | Relacionamento principal |
| --- | --- | --- |
| Estrutura | `unidades`, `setores`, `areas_comuns`, `areas_padrinho`, `perguntas` | setor pertence a uma unidade e usa um checklist (`perguntas.checklist`) |
| Pessoas e acesso | `usuarios`, `usuarios_unidades`, `usuarios_permissoes`, `permissoes`, `niveis_acesso`, `trocas_senha_pendentes`, `auditores`, `auditores_unidades` | `usuarios.id` = `auth.users.id`; permissão = funcionalidade + nível + ativa/suspensa |
| Auditorias | `auditorias`, `respostas`, `imagens`, `historico_notas`, autoauditorias\_publicas\_envios | resposta e imagem pertencem à auditoria; `historico_notas` guarda os ajustes manuais de nota feitos até a v1.6; historico\_respostas guarda cada correção de resposta (v1.7) |
| Planejamento e mês | `cronograma`, `competencias`, `parametros_penalizacao`, `penalizacoes`, `penalizacao_ocorrencias` | agendamento liga setor, mês e auditor; `auditorias.cronograma_id` liga a auditoria ao agendamento |
| Consolidação | `consolidacoes`, `consolidacoes_setores` | Departamento Técnico = 4 setores da Matriz |
| Premiações | `modalidades_premiacao`, `configuracao_premiacoes`, `sorteios_premiacao`, `historico_premiacoes`, historico\_recalculos\_premiacoes, premiacoes\_regularizacoes, premiacoes\_fila | por unidade e período |
| Operação | `registro_acoes`, `versoes_sistema`, `configuracao_backup`, `historico_backups` | registro somente leitura de tudo que muda |

Campos novos da v1.5 em `auditorias`:

- `origem`: `app` ou `painel_publico`.
- `colaborador_nome`: quem fez a autoauditoria pelo Painel Público (nunca exposto no público).
- `nota_registrada`: a nota calculada no registro, que nunca muda.
- `nota_ajustada`: verdadeiro quando houve ajuste com justificativa.
- `usuario_id` e `auditor_id` passam a aceitar vazio só para a autoauditoria pública (regra `auditorias_origem_ck`).

Views usadas pelas telas:

| View | Usada em | Observação |
| --- | --- | --- |
| `vw_auditorias` | Gestão, Fechamento, filtros | inclui `origem`, `identificacao` (Autoauditoria ou Auditoria oficial do mês), notas registrada e ajustada |
| `vw_conformidade_perguntas` | Gestão (NC por item, conformidade) | C, NC e N/A por pergunta, por tipo de auditoria |
| `vw_cronograma` | Gestão, Admin | situação do agendamento no fuso de São Paulo |
| `vw_consolidacoes` | Gestão, Relatórios | nota, nota parcial, situação e composição por mês |
| `vw_historico_notas` | detalhe da auditoria | ajustes com responsável, data e justificativa |
| `vw_publico_setores` | Painel Público | sem nomes de pessoas; notas só de meses liberados; `origem_resultado`, `qtd_auto`, `nota_auto` |
| `vw_publico_historico` | Painel Público > Histórico | autoauditorias e oficiais, sem dados pessoais |
| `vw_publico_consolidacoes` | Painel Público | só meses com resultado liberado |

As views das telas internas filtram pelas unidades de quem consulta (`unidades_visiveis()`), por isso uma consulta sem sessão não devolve linhas.

## Fluxos de gravação, autenticação e permissões

Toda gravação que tem regra passa por uma função do servidor (`SECURITY DEFINER`), que confere a permissão, valida os dados, grava e registra em `registro_acoes`. O navegador nunca escreve direto nessas tabelas.

| Fluxo | Função no servidor | Quem pode | O que confere |
| --- | --- | --- | --- |
| Auditoria oficial | `registrar_auditoria` | Auditorias: Cadastrar, na unidade | auditor vinculado e autorizado; Auditoria do Mês só se programada para ele; todas as perguntas; NC com foto ou observação; mês aberto |
| Autoauditoria pública | `registrar_autoauditoria_publica` | qualquer pessoa (sem login) | área de suporte ativa; nome com 3+ letras; todas as perguntas; NC com descrição; até 20 fotos por pergunta, só da pasta aberta por iniciar\_autoauditoria\_publica; mês aberto; até 3 por setor por dia e 30 por unidade por hora |
| Cancelar auditoria | `cancelar_auditoria` | Auditorias: Excluir | motivo; mês aberto; recalcula penalização |
| Ajustar nota | `ajustar_nota_auditoria` | Mestre ou Auditorias: Administrar, na unidade | nota 0 a 10; justificativa de 10+ letras; recalcula penalização e premiações já apuradas, inclusive em mês fechado; grava histórico |
| Recálculo das premiações | gatilho auditorias\_fila\_premiacoes + processar\_fila\_premiacoes (no fim da transação) | automático | só premiações já apuradas da unidade, no mês e no trimestre da auditoria; grava só o que mudou, com histórico |
| Regularização de premiação paga | resolver\_regularizacao\_premiacao | Premiações: Administrar, na unidade | pendente; descrição do ajuste feito ou do motivo da dispensa; pagamento original intacto |
| Fechar / liberar mês | `fechar_competencia`, `publicar_resultados` | Competências: Editar | congela notas e penalizações |
| Reabrir mês | `reabrir_competencia` | Competências: Administrar | motivo; aplica a regra vigente |
| Usuários e acessos | `admin_salvar_usuario` + Edge Function `gerenciar-usuario` | Usuários: Cadastrar, Editar ou Administrar | administrativas só pelo Mestre; só concede o que tem e nas unidades dele |

**Autenticação.** O login usa o Supabase Auth com e-mail interno `<login>@login.hennings.com.br`; a senha fica só como hash no Auth. No primeiro acesso a pessoa troca a senha (`trocas_senha_pendentes`) e, até trocar, `meu_papel()` devolve vazio e nada é liberado. Usuário inativo ou bloqueado tem o login recusado (`banned_until`).

**Permissões.** Cada liberação tem funcionalidade, tipo de acesso e status. Os tipos são cumulativos: Visualizar < Consultar < Cadastrar < Editar < Excluir < Administrar. O banco confere com `tem_permissao('funcionalidade.nivel')` e `tem_permissao_unidade(...)`; o Administrador Mestre (um só, `edison.ferreira@hennings.com.br`) tem tudo. A lista completa fica em `docs/PERMISSOES.md`.

| Funcionalidade | Tipos disponíveis |
| --- | --- |
| Gestão, Relatórios | Visualizar |
| Premiações | Visualizar, Administrar |
| Auditorias | Consultar, Cadastrar, Excluir, Administrar (ajustar nota) |
| Cronograma, Padrinho, Setores, Auditores, Checklists, Unidades | Cadastrar, Editar |
| Competências (fechamento) | Editar, Administrar |
| Usuários (administrativa) | Visualizar, Cadastrar, Editar, Administrar |
| Segurança (administrativa) | Visualizar, Administrar |
| Concessão (exclusiva do Mestre) | Administrar |

Agente 5S só consulta (no máximo Auditorias: Consultar) e nunca vira auditor.

## Regras de negócio

Cada regra é garantida no servidor; a tela só mostra o resultado. Os testes citados ficam em `testes/` e rodam com `npm run testes`.

| Nº | Regra | Como funciona | Onde é garantida | Telas | Testes |
| --- | --- | --- | --- | --- | --- |
| RN01 | Nota da auditoria | Nota = C ÷ (C + NC) × 10, 3 casas; N/A fica fora; tudo N/A = sem nota | `registrar_auditoria`, `registrar_autoauditoria_publica` | Auditar, Autoauditoria, todas as notas | regras.test, 01 (9), 08 (2) |
| RN02 | Nota final | Nota final = nota − penalização, nunca abaixo de 0; a nota original fica guardada | `recalcular_penalizacao_unidade` | Gestão, Público, Relatórios | 01 (4 a 8) |
| RN03 | Penalização coletiva | Se uma área da classificação que dispara fica abaixo da nota mínima, as outras Auditorias do Mês da unidade perdem os pontos da regra, uma vez; Auto Auditorias ficam de fora | `recalcular_penalizacao_unidade`, `parametros_penalizacao` | Fechamento, Penalizações | 01 (4 a 8, 11) |
| RN04 | Mês fechado | Nada entra, sai ou muda no mês fechado; só a correção de respostas recalcula a nota e a penalização (RN19); reabrir exige motivo | `fechar_competencia`, `reabrir_competencia` | Fechamento do mês | 01 (13, 15), 08 (7) |
| RN05 | Resultado público | Notas só aparecem no Painel Público quando o mês é liberado; nunca nomes, observações ou fotos | views `vw_publico_*` | Painel Público | 01 (14), 08 (3, 8) |
| RN06 | Autoauditoria pública | Qualquer colaborador faz a autoauditoria mensal de uma área de suporte, sem login, com o formulário oficial do setor e fotos (RN16); fica como Auto Auditoria, origem Painel Público | `registrar_autoauditoria_publica`, `publico_formulario_autoauditoria` | Realizar autoauditoria | 08 (1, 2) |
| RN07 | Proteção contra abuso | Até 3 autoauditorias públicas por setor por dia e 30 por unidade por hora | `registrar_autoauditoria_publica` | Realizar autoauditoria | 08 (2), homologação 34 |
| RN08 | Prevalência da oficial | No mês, o resultado do setor é o da Auditoria do Mês; sem ela, o Painel Público mostra a autoauditoria como provisória; a autoauditoria nunca é apagada e continua no histórico | `vw_publico_setores` (`origem_resultado`), `vw_publico_historico` | Painel Público | 08 (4) |
| RN09 | Consolidação do Departamento Técnico | Nota = média aritmética das notas finais (Auditoria do Mês) de CQ Depto. Técnico, Depto. Técnico Interno, Depto. Técnico Externo e Retrabalho Depto. Técnico; definitiva só com os 4; senão pendente, com a parcial | `vw_consolidacoes`, `vw_publico_consolidacoes` | Gestão, Público, Relatórios | 08 (5) |
| RN10 | Ajuste de nota | Desativado na v1.7.0 por decisão do Administrador Mestre: a nota vem sempre das respostas (RN19). Os ajustes feitos até a v1.6 continuam no histórico, para consulta | `ajustar_nota_auditoria`, `historico_notas` | Fechamento, detalhe da auditoria | 08 (6, 7) |
| RN11 | Ranking de auditores | Conta só Auditorias do Mês programadas no cronograma e concluídas; fora autoauditorias, pendentes e canceladas; quantidades iguais ocupam a mesma posição | `vw_auditorias` (`cronograma_id`) | Gestão > Auditores | homologação 17, 18 |
| RN12 | NC por item | Gráfico com os 15 itens com mais não conformidades, só de Auditorias do Mês, nos filtros escolhidos | `vw_conformidade_perguntas` | Gestão > Visão geral | homologação 19 |
| RN13 | Auditoria oficial só pela agenda | O auditor só faz a Auditoria do Mês quando ela está programada para ele | `tg_auditorias_regra_auditor` | Auditar | 06 |
| RN14 | Permissões individuais | Funcionalidade + tipo + status, por unidade; Mestre único; administrativas só pelo Mestre | RLS, `tem_permissao*`, `admin_salvar_usuario` | todas | 07 (0 a 14) |
| RN15 | Pergunta respondida não muda | Mudança vira nova versão; o registro de ações é só leitura | `perguntas_protege_historico`, RLS | Perguntas, Registro | 01 (18) |
| RN16 | Fotos na autoauditoria pública | Até 20 fotos por pergunta, pela câmera ou galeria, no mesmo banco de imagens; sem login, só na pasta de uma autoauditoria aberta pelo servidor (2 horas, uso único, área de suporte); ninguém de fora lê ou apaga fotos | iniciar\_autoauditoria\_publica, pode\_enviar\_foto\_publica, política fotos\_enviar\_autoauditoria\_publica, registrar\_autoauditoria\_publica | Realizar autoauditoria, detalhe, Relatórios | 09 (1, 2), homologação v1.6 5.1 |
| RN17 | Recálculo automático das premiações | Correção de resposta, cancelamento, penalização recalculada ou nova auditoria refazem, no fim da operação, as premiações já apuradas da unidade no mês e no trimestre da auditoria, inclusive em período fechado; validada e não paga perde a validação se o resultado mudar; resultado igual não grava nada | gatilho auditorias\_fila\_premiacoes, processar\_fila\_premiacoes, gravar\_premiacao | Premiações | 09 (3 a 6, 8, 9), homologação v1.6 5.2 |
| RN18 | Premiação paga recalculada | O pagamento original não muda; o resultado recalculado fica ao lado; se o valor devido mudar, abre uma regularização (diferença a pagar ou devolver), resolvida com descrição por quem administra as premiações; cada mudança vai para o histórico de recálculos | gravar\_premiacao, premiacoes\_regularizacoes, resolver\_regularizacao\_premiacao, historico\_recalculos\_premiacoes | Premiações > Recálculos e regularizações | 09 (7), homologação v1.6 5.2-7 |
| RN19 | Correção de resposta | Só Mestre ou quem tem Alterar alternativas das respostas na unidade; só Conforme, Não conforme ou N/A; justificativa obrigatória (10+ letras); Não conforme exige observação ou foto; recalcula a nota (mesma fórmula), a penalização coletiva da unidade (sem duplicar nem manter desconto antigo) e as premiações, também em mês fechado; nota original do envio preservada | corrigir\_resposta\_auditoria, historico\_respostas | Detalhe da auditoria (Gestão e Fechamento) | 10 (4 a 7, 10), homologação v1.7 11.2 |
| RN20 | Histórico de correções | Cada correção grava pergunta, alternativa, nota, penalização e nota final antes e depois, outros setores afetados, justificativa, responsável, data e se o mês estava fechado; nunca é alterado nem apagado; leitura só com Consultar histórico de alterações | historico\_respostas, vw\_historico\_respostas | Detalhe da auditoria, Gestão > Correções | 10 (8), homologação v1.7 11.2-17 e 11.3-23 |
| RN21 | Permissões de conferência | Alterar alternativas das respostas e Consultar histórico de alterações são independentes e só o Mestre concede; nenhuma vem do tipo Analista; a conferência usa Auditorias: Consultar; o ajuste manual da nota foi desativado | permissoes, admin\_salvar\_usuario | Admin > Analistas | 10 (3, 9), homologação v1.7 11.3 |
| RN22 | Autoauditoria igual à oficial | Mesmas perguntas, alternativas, instruções e fórmula do checklist do setor; campo de observação em todas as perguntas; Não conforme exige observação ou foto | publico\_formulario\_autoauditoria, registrar\_autoauditoria\_publica | Realizar autoauditoria | 10 (1, 2), homologação v1.7 11.1 |
| RN23 | Link oficial do aplicativo | Só o Administrador Mestre lê e altera; não aceita vazio nem endereço inválido (exige https:// ou http:// completo); uma linha só; cada troca no Registro de ações com antes e depois; o link não concede acesso | configuracao\_compartilhamento, link\_aplicativo, salvar\_link\_aplicativo | Admin > Compartilhamento | 11 (1 a 5), homologação v1.8 |
| RN24 | Configuração dos indicadores novos | Leitura para quem tem login; gravação só pelas funções, com Indicadores: configurar (administrativa, só o Mestre concede); cores #RRGGBB, até 6 faixas em ordem decrescente com a última em 0, quantidade de 1 a 50; Restaurar padrão; cada alteração no Registro de ações; não guarda fórmulas | configuracao\_indicadores, salvar\_configuracao\_indicador, restaurar\_configuracao\_indicador, validar\_opcoes\_indicador | Admin > Indicadores | 12 (1 a 6), homologação v1.9 |
| RN25 | Cumprimento do cronograma por auditor planejado | Feitas = agendamentos não cancelados do auditor planejado cuja auditoria vinculada foi feita por ele mesmo; feita por outro auditor não conta e aparece em Feitas por outro; só na Gestão | vw\_cronograma (auditoria\_id) + vw\_auditorias (auditor\_id) | Gestão > Auditores | homologação v1.9 (G4) |
| RN26 | Taxa de NC | NC ÷ (conformes + não conformes) × 100, sem N/A; rankings da aba Relatórios no período do relatório; NC por mês e por trimestre no ano escolhido; seguem Unidade, Classificação, Setor e Tipo | auditorias (qtd\_conforme, qtd\_nao\_conforme) | Relatórios, Gestão > Comparativo completo | homologação v1.9 (G2, R1 a R3) |

A fórmula da nota:

```latex
\text{nota} = \frac{C}{C + NC} \times 10
```

A penalização coletiva passo a passo, com exemplo, segue em `docs/REGRAS_DE_NEGOCIO.md`.

## Indicadores, gráficos e filtros

Todo número na tela sai das views abaixo, filtradas por unidade, período (mês, trimestre, semestre, ano ou intervalo), setor, classificação, auditor, tipo e status do cronograma. Os gráficos mostram o valor em cada barra, fatia ou ponto (`graficos.js`). Na homologação, cada indicador abaixo foi comparado com uma consulta direta ao banco.

| Indicador | Tela | Origem | Cálculo |
| --- | --- | --- | --- |
| Programadas, realizadas, pendentes, atrasadas, cumprimento | Gestão > Visão geral | `vw_cronograma` | agendamentos não cancelados por situação; cumprimento = realizadas ÷ programadas |
| Nota média, conformidades, % conformidade | Gestão, Público, Relatórios | `vw_auditorias`, `vw_publico_setores` | média das notas finais; C ÷ (C + NC) |
| Itens com maior incidência de NC | Gestão > Visão geral | `vw_conformidade_perguntas` | soma de NC por pergunta, só Auditoria do Mês, 15 maiores |
| Autoauditorias previstas | Gestão > Autoauditorias | `setores` | áreas de suporte ativas × meses do período |
| Autoauditorias realizadas, % cumprimento | Gestão > Autoauditorias | `vw_auditorias` (tipo Auto Auditoria) | cumprimento = pares área × mês com ao menos uma autoauditoria ÷ previstas |
| Autoauditorias × Auditorias do mês | Painel Público, Gestão | `vw_publico_setores`, `vw_auditorias` | por unidade (Público) ou por mês (Gestão) |
| Ranking de auditores | Gestão > Auditores | `vw_auditorias` | RN11 |
| Consolidação | Gestão > Notas setoriais, Público, Relatórios | `vw_consolidacoes` | RN09 |
| Penalizações | Gestão > Penalizações, Fechamento | `vw_penalizacoes`, `vw_penalizacao_ocorrencias` | RN03 |

Regras dos filtros:

- Mês, trimestre e semestre são alternativos: escolher um limpa os outros; o intervalo De/Até tem prioridade.
- Trocar um filtro durante uma carga refaz a busca no fim (correção da v1.4).
- Em Notas setoriais, sem filtro de tipo, vale só a Auditoria do Mês; o filtro Tipo mostra as Auto Auditorias.
- Os filtros ficam salvos no navegador da pessoa (só preferência, sem dados).

## Segurança, backups, testes e implantação

A proteção vem da arquitetura, não de bloquear teclas: o F12 mostra só código de tela e a chave pública, que não dá acesso a nada sem as regras do banco.

- **No navegador não há**: senhas, chaves privadas, tokens de serviço, credenciais do banco ou regras que decidam algo.
- **Senhas**: só como hash no Supabase Auth; a Edge Function usa a chave de serviço, guardada como segredo do Supabase.
- **Fotos**: bucket privado; só links assinados e temporários para quem tem Auditorias: Consultar na unidade. Na autoauditoria pública, quem não tem login só consegue enviar foto para a pasta de uma autoauditoria aberta pelo servidor, e não lê nem apaga nenhuma foto.
- **Painel Público**: o papel `anon` só lê `vw_publico_*` e chama as três funções da autoauditoria; o teste 08 (8) confere que nada novo ficou exposto.
- **Backups**: mensais (`.dump`, `.sql` e `.zip` das fotos), validados e testados com restauração num servidor separado, nunca no banco de produção; o destino é externo e nunca o GitHub (`docs/BACKUP.md`).

| Bateria | Comando | Resultado na v1.7 |
| --- | --- | --- |
| Banco (01 a 10), regras, camadas, migração, backup | `npm run testes` | todos passaram |
| Homologação v1.7 (itens 1 a 43) | homologacao\_v17.py | 28 de 28 casos aprovados, 0 erro de JavaScript |
| Filtros de todas as telas | homologacao\_filtros.py | 32 de 32 grupos, 957 conferências tela × banco; com uma unidade escolhida, nenhum dado de outra unidade |
| Homologação v1.6 (fotos 5.1 e premiações 5.2) | homologacao\_v16.py | 20 de 20 casos aprovados, 0 erro de JavaScript (a nota muda por correção de respostas) |
| Homologação v1.5 (testes 1 a 34) | `testes/homologacao/homologacao_v15.py` | 20 de 20 aprovados; 7 casos do ajuste manual substituídos pela v1.7 |
| Regressão v1.4 | `homologacao_v14.py` | 23 de 23 |
| Regressão v1.3 | `homologacao_v13.py` | 22 de 22 |
| Regressão v1.2 | `homologacao.py` | 79 aprovados, 0 reprovados, 6 não testados (exigem aparelho real) |

Implantação de uma versão:

1. Homologar no ambiente local (`testes/homologacao/preparar_v15.sh`) e obter a aprovação do Administrador Mestre.
2. Aplicar as migrations novas no Supabase, na ordem, sem editar as antigas.
3. Publicar a Edge Function quando ela mudar.
4. Juntar o ramo de homologação no `main` do GitHub; o workflow “Publicar site (GitHub Pages)” faz o build e publica.
5. Conferir a versão em Admin > Versões e o site no ar.

## Histórico de versões da documentação

A documentação e os três manuais (Administrador Mestre, Analistas e Painel Público) são atualizados a cada versão do sistema. Cópias em Markdown ficam no repositório, em `docs/`.

| Data | Versão | O que mudou |
| --- | --- | --- |
| 28/12/2026 | 1.9.0 | Gestão: aba Trimestres, Comparativo completo (mapa de calor) e cumprimento por auditor planejado (RN25). Relatórios: 4 gráficos de NC (RN26). Admin > Indicadores (RN24). Migration 17 só acrescenta; manuais do Mestre e dos Analistas atualizados |
| 22/12/2026 | 1.8.0 | Compartilhamento do aplicativo (RN23): o Mestre cadastra, copia e compartilha o link oficial em Admin > Compartilhamento; manual do Mestre atualizado |
| 22/12/2026 | 1.7.0 | Correção de respostas com recálculo (RN19), histórico de correções (RN20), permissões de conferência (RN21), autoauditoria igual à oficial (RN22), fim do ajuste manual da nota e Limpar filtros em Relatórios, Premiações e Painel Público; manuais atualizados |
| 22/12/2026 | 1.6.0 | Fotos na autoauditoria do Painel Público (RN16), recálculo automático das premiações (RN17) e regularização de premiação paga (RN18); novas tabelas, fluxos, segurança das fotos sem login e testes; manuais do Mestre, dos Analistas e do Painel Público atualizados |
| 22/12/2026 | 1.5.0 | Primeira edição completa: arquitetura, módulos, banco, fluxos, regras RN01 a RN15, indicadores, segurança e testes; inclui autoauditoria pelo Painel Público, consolidação do Departamento Técnico, ranking de auditores, NC por item e ajuste de nota |
| 22/12/2026 | 1.4.0 | Administrador Mestre, Analistas, Auditores, Agentes 5S, permissões com tipo e status (descritas em `docs/PERMISSOES.md`) |
| 22/12/2026 | 1.3.0 | Acesso dos auditores pela agenda, Áreas Padrinho, Painel Público ampliado |

Versões anteriores do sistema estão em `CHANGELOG.md` e em Admin > Versões.
