# Usuários, autenticação e permissões (v1.4.0)

## Hierarquia

| Tipo | Quem é | O que pode |
| --- | --- | --- |
| **Administrador Mestre** | Um único usuário (`usuarios.administrador_mestre = true`). Na produção: Edison Ferreira (edison.ferreira@hennings.com.br). | Tudo, em todas as unidades. Único que concede funcionalidades administrativas. |
| **Analista** | Consulta, analisa ou administra partes do app. | Só o que o Mestre liberar, nas unidades autorizadas. |
| **Auditor** | Executa as auditorias. Tem setor e unidade de trabalho. | Só o que o Mestre liberar, nas unidades autorizadas. Vê só as auditorias e agendamentos dele (regra da v1.3). |
| **Agente 5S** | Cadastro próprio, independente dos Auditores. Tem setor e unidade de trabalho. | Só o que o Mestre liberar. Não realiza auditorias e nunca é vinculado a um auditor do cronograma. |

O tipo de usuário **não libera nada sozinho**. Usuário novo começa sem nenhuma permissão. O Painel Público continua aberto, sem login.

## Como funciona uma permissão

Permissão = **funcionalidade liberada** + **tipo de acesso** + **status**.

- **Tipos de acesso**, do menor para o maior: Visualizar, Consultar, Cadastrar, Editar, Excluir, Administrar. Cada funcionalidade mostra só os tipos que fazem sentido nela, e cada tipo inclui os anteriores da mesma funcionalidade (Editar inclui Cadastrar).
- **Status**: Ativa ou Suspensa. Uma permissão suspensa continua cadastrada, mas não vale até ser reativada.
- Tudo é conferido no banco. Exemplo: com Setores › Cadastrar, a pessoa inclui um setor, mas o banco recusa a alteração de um setor existente.

## Funcionalidades e tipos de acesso

| Grupo | Funcionalidade | Tipos de acesso (o que cada um libera) | Concessão |
| --- | --- | --- | --- |
| Consultas | Gestão (painel principal) (`gestao`) | **Visualizar**: ver o painel, os gráficos e os indicadores | Livre |
| Consultas | Relatórios (`relatorios`) | **Visualizar**: gerar e imprimir relatórios | Livre |
| Consultas | Premiações (`premiacoes`) | **Visualizar**: ver as premiações<br>**Administrar**: participantes, apuração, sorteio, aprovação e pagamento | Livre |
| Auditorias | Auditorias (`auditorias`) | **Consultar**: abrir as auditorias com respostas, observações e fotos<br>**Cadastrar**: realizar auditorias<br>**Excluir**: cancelar auditorias registradas | Livre (Agente 5S: até Consultar) |
| Operação | Cronograma (`cronograma`) | **Cadastrar**: programar auditorias<br>**Editar**: reagendar, trocar o auditor e cancelar agendamentos | Livre |
| Operação | Fechamento do mês (`competencias`) | **Editar**: fechar o mês e liberar as notas<br>**Administrar**: reabrir um mês fechado | Livre |
| Operação | Áreas Padrinho (`padrinho`) | **Cadastrar**: cadastrar<br>**Editar**: editar, ativar e desativar | Livre |
| Cadastros | Setores, áreas comuns e parâmetros (`setores`) | **Cadastrar**: cadastrar<br>**Editar**: editar, ativar e desativar | Livre |
| Cadastros | Auditores do cronograma (`auditores`) | **Cadastrar**: cadastrar e liberar unidades<br>**Editar**: editar, ativar, desativar e retirar unidades | Livre |
| Cadastros | Checklists e perguntas (`checklists`) | **Cadastrar**: cadastrar<br>**Editar**: editar, ativar e desativar | Livre |
| Cadastros | Unidades (`unidades`) | **Cadastrar**: cadastrar<br>**Editar**: editar, ativar e desativar | Livre |
| Administração | Usuários e acessos (`usuarios`) | **Visualizar**: ver os usuários<br>**Cadastrar**: cadastrar usuários<br>**Editar**: editar, ativar, desativar, bloquear e redefinir senhas<br>**Administrar**: alterar permissões e liberar unidades (só as que ele mesmo tem) | Só o Mestre concede |
| Administração | Segurança e backups (`seguranca`) | **Visualizar**: consultar o histórico de alterações<br>**Administrar**: backups e configurações de segurança | Só o Mestre concede |
| Administração | Conceder funcionalidades administrativas (`concessao`) | **Administrar**: conceder funcionalidades administrativas | Exclusiva do Mestre |

## Regras de concessão (banco: `admin_salvar_usuario`)

1. Ninguém altera o próprio acesso.
2. Nome, situação, unidade e setor de trabalho e vínculo de auditor exigem **Usuários e acessos › Editar**. Tipo de usuário, permissões e unidades exigem **› Administrar**.
3. Funcionalidades administrativas só o Mestre concede ou retira. "Conceder funcionalidades administrativas" não pode ser concedida a ninguém.
4. Quem não é o Mestre só concede o que ele mesmo tem (funcionalidade e tipo), só nas suas unidades, e só gerencia usuários dessas unidades.
5. Agente 5S: no máximo "Consultar" em Auditorias.
6. Auditor e Agente 5S exigem unidade e setor de trabalho, e o setor precisa ser da unidade.

## Proteção do Administrador Mestre

Um gatilho no banco (`tg_usuarios_protege_mestre`) garante que o Mestre não pode ser criado, alterado, desativado, bloqueado nem removido pelo app ou por SQL comum. Ele também não pode ser rebaixado nem duplicado. Só o próprio Mestre altera o próprio nome. A transferência só pode ser feita por manutenção direta no banco:

```sql
begin;
set local app.transferir_mestre = 'sim';
update public.usuarios set administrador_mestre = false, perfil = 'analista' where administrador_mestre;
update public.usuarios set administrador_mestre = true,  perfil = 'admin'    where login = 'novo.login';
commit;
```

## Como fazer (Admin)

- **Cadastrar Analistas, Auditores e Agentes 5S:** Admin › aba do tipo › formulário "Novo…". Preencha nome completo e login (ou e-mail). Informe a senha inicial ou deixe o app gerar uma. Para Auditor e Agente 5S, informe a unidade e o setor de trabalho. Depois marque as unidades autorizadas, libere as funcionalidades e escolha o tipo de acesso e o status de cada uma. A data de inclusão é gravada automaticamente.
- **Editar, ativar, desativar, bloquear e redefinir senha:** na lista do tipo › Editar.
- **Configurar permissões e liberar unidades de um usuário já cadastrado:** Admin › Permissões. Escolha o perfil e o usuário, ajuste e clique em **Salvar acessos**. A mesma aba mostra todas as funcionalidades e quem tem cada uma.
- **Histórico:** Admin › Registro de ações. A coluna "O que mudou" mostra o antes e depois.

## Estrutura de dados (migration 12)

| Tabela | Situação | O que guarda |
| --- | --- | --- |
| `niveis_acesso` | nova | Os 6 tipos de acesso e a ordem. |
| `permissoes` | nova | Funcionalidades, tipos aplicáveis, o que cada tipo libera, se é administrativa, exclusiva e o limite do Agente 5S. |
| `usuarios_permissoes` | nova | Permissão de cada usuário: funcionalidade, tipo, status, quem concedeu, quando concedeu e quando alterou. Sem escrita direta pela API. |
| `trocas_senha_pendentes` | nova | Senha temporária aguardando troca. Guarda só a impressão do hash, nunca a senha. |
| `usuarios` | ajustada | + `administrador_mestre`, `bloqueado`, `bloqueado_em`, `unidade_trabalho_id`, `setor_trabalho_id`. `perfil`: admin, analista, auditor ou agente. `criado_em` = data de inclusão. |
| `usuarios_unidades` | já existia | Unidades autorizadas. O Mestre vê todas. |
| `registro_acoes` | já existia | Toda alteração de acesso, com responsável, antes e depois, e data. |

## Login e senha

- **Senhas:** só no serviço de autenticação, com hash bcrypt. Nada de senha no app nem no banco do app.
- **Primeiro acesso:** obrigatório para todos. Enquanto a senha temporária não for trocada, o banco não entrega nenhum dado. A troca é conferida no servidor.
- **Inativo ou bloqueado:** o login é bloqueado na conta de autenticação, e o banco não entrega dados mesmo com uma sessão aberta.

## Conversão dos perfis antigos

| Antes | Depois |
| --- | --- |
| Administrador geral (o primeiro) | Administrador Mestre |
| Administrador da unidade | Analista: Gestão, Relatórios (Visualizar); Premiações (Administrar); Auditorias (Excluir); Cronograma, Fechamento do mês, Áreas Padrinho, Setores e Auditores do cronograma (Editar) |
| Gestor | Analista: Gestão, Relatórios, Premiações (Visualizar); Auditorias (Cadastrar) |
| Leitor | Analista: Gestão, Relatórios, Premiações (Visualizar); Auditorias (Consultar) |
| Consulta | Analista: Gestão (Visualizar), em todas as unidades, sem fotos |
| Auditor | Auditor: Gestão, Relatórios (Visualizar); Auditorias (Cadastrar) |
