# Manual do Administrador Mestre — Auditorias 5S v1.6

Dec 22, 2026 · @Edison

O Administrador Mestre é um único usuário (edison.ferreira@hennings.com.br) com acesso a tudo: cadastra pessoas, libera permissões, fecha meses, ajusta notas e cuida da segurança. Este manual mostra cada tarefa passo a passo.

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

Para permitir que um Analista ajuste notas, libere **Auditorias** com o tipo **Administrar**. Para bloquear alguém sem apagar, use **Editar > Situação: Bloqueado**; para tirar uma permissão por um tempo, mude o status para **Suspensa**. Tudo fica no Registro de ações, com antes e depois.

## Cronograma, fechamento do mês e ajuste de nota

**Cronograma.** Em Admin > Cronograma, programe a Auditoria do Mês de cada setor com data e auditor. O auditor só consegue fazer a Auditoria do Mês que estiver programada para ele, e só essas entram no ranking de auditores.

**Fechamento do mês.** Em Admin > Fechamento do mês, escolha a unidade. Cada linha mostra o mês, as auditorias feitas, programadas × realizadas, áreas abaixo da nota mínima e a situação.

1. Clique no número de **Auditorias do Mês** (botão “ver”) para abrir a lista das auditorias daquele mês.
2. Clique numa auditoria para ver o detalhe: notas, penalização, itens não conformes, fotos e histórico de ajustes.
3. **Liberar notas** mostra as notas no Painel Público; **Fechar mês** congela notas e penalizações; **Reabrir** exige motivo.

**Ajustar nota.** Use quando a nota registrada estiver errada (por exemplo, item avaliado errado).

1. No detalhe de uma Auditoria do Mês, clique em **Ajustar nota**.
2. Informe a nova nota (0 a 10) e a justificativa, com no mínimo 10 caracteres. Sem justificativa, o sistema não salva.
3. Clique em **Salvar ajuste**.

O que acontece depois:

- a nota registrada pelo auditor continua guardada e aparece no detalhe;
- a penalização coletiva da unidade é recalculada, **também em mês fechado**;
- o ajuste entra no **Histórico de ajustes da nota** (nota anterior, nova, responsável, data, justificativa) e no Registro de ações;
- Gestão, Relatórios e Painel Público passam a usar a nota ajustada.

**Premiações depois de um ajuste.** As premiações já apuradas da unidade, no mês e no trimestre da auditoria, são recalculadas na hora, mesmo com o período fechado. O mesmo vale para cancelamento, penalização recalculada ou nova auditoria.

| Situação da premiação | O que acontece |
| --- | --- |
| Ainda não validada | passa ao novo resultado |
| Aprovada, aguardando pagamento | continua aprovada se o resultado não mudar; se mudar, a validação é desfeita e o motivo fica anotado |
| Paga | o pagamento original não muda; se o valor devido mudar, abre uma regularização com a diferença |

Em **Premiações > Recálculos e regularizações** ficam o histórico de cada mudança (antes e depois, motivo e responsável) e as regularizações pendentes. Para cada uma, clique em **Registrar ajuste** (por exemplo, desconto ou pagamento complementar na próxima carga) ou **Dispensar**, sempre descrevendo o que foi feito.

A autoauditoria não tem botão de ajuste: ela não entra no resultado oficial.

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

## Segurança, backups e versões

- **Registro de ações** (Admin): toda mudança de usuário, permissão, nota, cancelamento e fechamento, com quem fez, quando e o que mudou. Não pode ser apagado.
- **Backups** (Admin): o backup mensal gera banco e fotos, é validado e testado com restauração num servidor separado. A tela mostra a situação do mês e permite pedir nova tentativa. Os arquivos ficam num destino externo, nunca no GitHub.
- **Versões** (Admin): versão do sistema e do banco, com o que mudou em cada uma.
- **Senhas**: ninguém, nem o Mestre, vê a senha de alguém. Use **Redefinir senha** no cadastro; a pessoa troca no próximo acesso.

Na publicação de uma nova versão, confira no Supabase: o segredo `SITE_URL` com o endereço do site e a opção **Allow new users to sign up** desligada (só o Admin cadastra pessoas).
