# Manual do Administrador Mestre — Auditorias 5S v1.9

Dec 22, 2026 · @Edison

O Administrador Mestre é um único usuário (edison.ferreira@hennings.com.br) com acesso a tudo: cadastra pessoas, libera permissões, fecha meses, corrige respostas e cuida da segurança. Este manual mostra cada tarefa passo a passo.

## Primeiro acesso e o que só o Mestre faz

Entre em **index.html** com seu usuário e senha. O menu mostra Auditar, Gestão, Relatórios, Premiações e Admin; no Admin, uma faixa indica que você é o Administrador Mestre.

Só o Mestre pode:

- liberar as permissões administrativas (Usuários e Segurança) e a Concessão;
- mudar o perfil de alguém e as unidades autorizadas sem delegação;
- reabrir um mês fechado (a menos que tenha concedido Competências: Administrar);
- acompanhar os backups, pedir nova tentativa e ver o registro completo de ações (se não tiver concedido Segurança).

O perfil Mestre não pode ser excluído, bloqueado nem rebaixado por outra pessoa; o banco recusa.

## Usuários: Analistas, Auditores, Agentes 5S e permissões

Cada tipo de pessoa tem sua aba no Admin. Toda pessoa nova começa sem nenhuma permissão marcada.

| Aba | Para quem | Diferença |
| --- | --- | --- |
| Analistas | quem acompanha e administra partes do programa | recebe permissões conforme a função |
| Auditores | quem faz a Auditoria do Mês | ganha vínculo de auditor do cronograma; exige unidade e setor de trabalho |
| Agentes 5S | quem só consulta | nunca audita; no máximo Auditorias: Consultar |
| Permissões | todos | Gerenciar acessos de qualquer pessoa e catálogo das permissões |

Para cadastrar:

1. Abra a aba do tipo (por exemplo, **Auditores**) e preencha Nome completo, Login (nome + número do crachá), Senha inicial, Unidade e Setor de trabalho.
2. Clique em **Cadastrar**. A pessoa troca a senha no primeiro acesso.
3. Em **Permissões**, escolha Perfil e Usuário, marque **Liberar** em cada funcionalidade, escolha o **Tipo de acesso** e o **Status** (Ativa ou Suspensa) e clique em **Salvar acessos**.
4. Marque as **Unidades autorizadas**; a pessoa só vê dados dessas unidades.

Os tipos de acesso somam: Visualizar < Consultar < Cadastrar < Editar < Excluir < Administrar. Exemplo: Auditorias: Excluir também consulta e cadastra.

Duas permissões de conferência só você concede, cada uma separada: **Alterar alternativas das respostas** (corrigir respostas, que recalcula a nota) e **Consultar histórico de alterações** (ver as correções feitas). Para abrir as auditorias e conferir as respostas, a pessoa precisa também de **Auditorias: Consultar**. Nenhuma delas vem automaticamente para um Analista, e nenhum Analista consegue concedê-las. Para bloquear alguém sem apagar, use **Editar > Situação: Bloqueado**; para tirar uma permissão por um tempo, mude o status para **Suspensa**. Tudo fica no Registro de ações, com antes e depois.

## Cronograma, fechamento do mês e correção de respostas

**Cronograma.** Em Admin > Cronograma, programe a Auditoria do Mês de cada setor com data e auditor. O auditor só consegue fazer a Auditoria do Mês que estiver programada para ele, e só essas entram no ranking de auditores.

**Fechamento do mês.** Em Admin > Fechamento do mês, escolha a unidade. Cada linha mostra o mês, as auditorias feitas, programadas × realizadas, áreas abaixo da nota mínima e a situação.

1. Clique no número de **Auditorias do Mês** (botão “ver”) para abrir a lista das auditorias daquele mês.
2. Clique numa auditoria para ver o detalhe: notas, penalização, itens não conformes, fotos e histórico de correções.
3. **Liberar notas** mostra as notas no Painel Público; **Fechar mês** congela notas e penalizações; **Reabrir** exige motivo.

**Corrigir respostas.** Use quando uma pergunta foi respondida errado (por exemplo, marcada Não conforme quando estava conforme). A nota não é mais digitada à mão: ela é sempre calculada pelas respostas, com a mesma fórmula da auditoria.

1. Abra o detalhe da auditoria (Fechamento do mês ou Gestão > Histórico) e clique em **Corrigir respostas**.
2. Escolha a **Pergunta**. A tela mostra a resposta atual, a observação e se o item tem foto.
3. Escolha a nova alternativa: **Conforme**, **Não conforme** ou **N/A**. Para Não conforme sem observação nem foto, descreva o problema na observação do item.
4. Escreva o **Motivo da alteração**, com no mínimo 10 caracteres. Sem motivo, o sistema não salva.
5. Clique em **Salvar correção**. Para corrigir outra pergunta, repita.

O que acontece depois:

- a nota é recalculada (conformes ÷ (conformes + não conformes) × 10; N/A fica fora da conta);
- a penalização coletiva da unidade é recalculada, **também em mês fechado**: se a área comum que causou o −1 passar de 8,000, o desconto sai de todos os setores; se cair abaixo, volta uma vez só em cada setor;
- a nota original do envio continua guardada e aparece no detalhe como Nota original;
- a correção entra no **Histórico de correções** (pergunta, alternativa, nota, penalização e nota final antes e depois, outros setores afetados, motivo, responsável e data), na aba **Gestão > Correções** e no Registro de ações;
- Gestão, Relatórios, Fechamento, Painel Público e Premiações passam a usar a nota corrigida.

Vale para Auditorias do Mês e autoauditorias. Os ajustes manuais de nota feitos antes da v1.7 continuam no histórico, para consulta.

**Premiações depois de uma correção.** As premiações já apuradas da unidade, no mês e no trimestre da auditoria, são recalculadas na hora, mesmo com o período fechado. O mesmo vale para cancelamento, penalização recalculada ou nova auditoria.

| Situação da premiação | O que acontece |
| --- | --- |
| Ainda não validada | passa ao novo resultado |
| Aprovada, aguardando pagamento | continua aprovada se o resultado não mudar; se mudar, a validação é desfeita e o motivo fica anotado |
| Paga | o pagamento original não muda; se o valor devido mudar, abre uma regularização com a diferença |

Em **Premiações > Recálculos e regularizações** ficam o histórico de cada mudança (antes e depois, motivo e responsável) e as regularizações pendentes. Para cada uma, clique em **Registrar ajuste** (por exemplo, desconto ou pagamento complementar na próxima carga) ou **Dispensar**, sempre descrevendo o que foi feito.

## Autoauditorias, consolidação e indicadores da Gestão

A autoauditoria é a obrigação mensal das **áreas de suporte**. Qualquer colaborador faz pelo botão **Realizar autoauditoria** do Painel Público, sem login. Ela nunca substitui a Auditoria do Mês: quando a oficial é feita, a nota dela prevalece, e a autoauditoria continua no histórico.

Onde acompanhar na Gestão:

| Aba | O que mostra |
| --- | --- |
| Visão geral | indicadores do cronograma e o gráfico **Itens dos formulários com maior incidência de não conformidades** (só auditorias oficiais) |
| Notas setoriais | ranking de setores, histórico mensal e **Resultados consolidados** (Departamento Técnico) |
| Autoauditorias | previstas, realizadas, % de cumprimento, áreas que fizeram e que não fizeram, comparativo com as oficiais |
| Auditores | **Ranking de auditorias realizadas por auditor** (só oficiais programadas e concluídas; empates na mesma posição) |

**Departamento Técnico.** A nota consolidada é a média das notas finais da Auditoria do Mês dos 4 setores: CQ Depto. Técnico, Depto. Técnico Interno, Depto. Técnico Externo e Retrabalho Depto. Técnico. Enquanto algum dos 4 não tiver nota no mês, aparece **pendente**, com a nota parcial.

Use o filtro **Tipo** para separar Auto Auditoria e Auditoria do Mês em qualquer aba; nos detalhes, a autoauditoria do Painel Público mostra quem a fez.

## Indicadores (Admin › Indicadores)

A aba define como aparecem os indicadores novos da v1.9, para todos os usuários e todas as unidades. Ela não muda fórmulas nem regras.

| Indicador | Onde aparece | O que dá para configurar |
| --- | --- | --- |
| Aba Trimestres | Gestão | Mostrar ou ocultar e a posição (1 = logo depois de Semestres) |
| Comparativo completo (mapa de calor) | Gestão › Notas setoriais | Faixas de nota e cores (até 6, a última começa em 0), quantos melhores e piores destacar, ordenação, coluna Média original |
| Cumprimento por auditor planejado | Gestão › Auditores | Mostrar ou ocultar e as faixas de percentual e cores |
| NC por mês, NC por trimestre, Setores com mais NC, Setores com maior taxa de NC | Relatórios | Mostrar ou ocultar, ordem, cor das barras, valores nas barras e quantidade de setores nos rankings |

1. Abra **Admin › Indicadores** e ajuste o indicador.
2. Clique em **Salvar**. A mudança vale na próxima vez que a tela for aberta ou atualizada.
3. Para voltar ao início, clique em **Restaurar padrão** no indicador.

Os valores iniciais são os de antes da v1.9 (notas: verde a partir de 9, amarelo a partir de 7; cumprimento: 90% e 70%). Cada alteração fica no Registro de ações. Para liberar a aba a um Analista, conceda **Indicadores: configurar** em Admin › Permissões: ninguém recebe essa permissão automaticamente.

**Regra do cumprimento por auditor:** conta só o que o próprio auditor planejado fez. Se a auditoria for registrada com outro auditor, ela aparece em Feitas por outro e não entra no percentual do planejado.

## Compartilhamento do aplicativo

Em **Admin > Compartilhamento** (só o Mestre vê esta aba) fica o endereço oficial do aplicativo, para enviar aos colaboradores.

1. Digite o endereço completo em **Endereço (URL) do aplicativo**, começando com https:// (por exemplo, o endereço que aparece no navegador quando você abre o app).
2. Clique em **Salvar link**. O link aparece em Link cadastrado, com a data e quem salvou.
3. Use **Copiar link** para colar no e-mail ou no Teams, ou **Compartilhar aplicativo** para abrir o compartilhar do celular (WhatsApp, Teams, e-mail). Onde o aparelho não tem esse recurso, o link é copiado.
4. Se o endereço mudar (por exemplo, um domínio da empresa), digite o novo e salve de novo.

O sistema não salva endereço vazio ou incompleto. Cada troca fica no Registro de ações, com o antes e o depois. Compartilhar o link não libera acesso: quem abre passa pelo login e só vê o que as permissões dele permitem.

## Segurança, backups e versões

- **Registro de ações** (Admin): toda mudança de usuário, permissão, nota, cancelamento e fechamento, com quem fez, quando e o que mudou. Não pode ser apagado.
- **Backups** (Admin): o backup mensal gera banco e fotos, é validado e testado com restauração num servidor separado. A tela mostra a situação do mês e permite pedir nova tentativa. Os arquivos ficam num destino externo, nunca no GitHub.
- **Versões** (Admin): versão do sistema e do banco, com o que mudou em cada uma.
- **Senhas**: ninguém, nem o Mestre, vê a senha de alguém. Use **Redefinir senha** no cadastro; a pessoa troca no próximo acesso.

Na publicação de uma nova versão, confira no Supabase: o segredo `SITE_URL` com o endereço do site e a opção **Allow new users to sign up** desligada (só o Admin cadastra pessoas).
