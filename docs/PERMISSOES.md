# Usuários, autenticação e permissões (v1.4.0)

## Hierarquia

| Tipo | Quem é | O que pode |
| --- | --- | --- |
| **Administrador principal** | Um único usuário, marcado em `usuarios.administrador_principal = true`. Na produção: o usuário de Edison Ferreira. | Tudo, em todas as unidades. É o único que concede ou retira permissões administrativas. |
| **Analista** | Quem consulta, analisa ou administra partes do app. | Só as permissões marcadas para ele, só nas unidades liberadas. |
| **Auditor** | Quem executa as auditorias. | Só as permissões marcadas para ele, nas unidades liberadas. Vê apenas as auditorias e agendamentos dele (regra da v1.3). |

O tipo **não dá nenhuma permissão sozinho**. Um usuário novo começa com tudo desmarcado. O Painel Público continua aberto, sem login.

## Proteção do administrador principal

Valem em qualquer caminho (tela, chamada direta à API ou SQL comum), por gatilho no banco (`tg_usuarios_protege_principal`):

- não pode ser desativado, bloqueado, rebaixado nem removido;
- não pode existir um segundo principal (índice único e gatilho);
- as permissões e unidades dele não são gravadas: ele tem todas;
- só ele mesmo altera o próprio nome, e só o nome;
- nenhuma outra pessoa vê o principal na lista de usuários dela, nem redefine a senha dele.

Uma transferência futura só pode ser feita por manutenção direta no banco, por quem administra o Supabase:

```sql
begin;
set local app.transferir_principal = 'sim';
update public.usuarios set administrador_principal = false, perfil = 'analista' where administrador_principal;
update public.usuarios set administrador_principal = true,  perfil = 'admin'    where login = 'novo.login';
commit;
```

## Permissões disponíveis

| Grupo | Permissão | Código | O que libera | Concessão |
| --- | --- | --- | --- | --- |
| Consultas | Gestão | `gestao.consultar` | Painel de gestão: indicadores, notas, conformidade e auditores das unidades liberadas. | Quem tem “Alterar permissões” e a própria permissão |
| Consultas | Relatórios | `relatorios.consultar` | Relatórios mensal, trimestral, semestral e anual, com fotos. | Quem tem “Alterar permissões” e a própria permissão |
| Consultas | Premiações (consultar) | `premiacoes.consultar` | Painel, linha do tempo, troféu e histórico das premiações. | Quem tem “Alterar permissões” e a própria permissão |
| Consultas | Detalhes e fotos das auditorias | `auditorias.detalhes` | Abrir cada auditoria: respostas, observações e fotos (Gestão, Relatórios e Auditar). | Quem tem “Alterar permissões” e a própria permissão |
| Auditorias | Realizar auditorias | `auditorias.realizar` | Fazer Auditoria do Mês programada e Auto Auditoria. | Quem tem “Alterar permissões” e a própria permissão |
| Auditorias | Cancelar auditorias | `auditorias.cancelar` | Cancelar uma auditoria registrada (com motivo). | Quem tem “Alterar permissões” e a própria permissão |
| Operação | Cronograma | `cronograma.gerenciar` | Programar, reagendar e cancelar auditorias do cronograma. | Quem tem “Alterar permissões” e a própria permissão |
| Operação | Fechamento do mês | `competencias.gerenciar` | Fechar o mês e publicar os resultados. | Quem tem “Alterar permissões” e a própria permissão |
| Operação | Reabrir mês fechado | `competencias.reabrir` | Reabrir um mês já fechado (com motivo). | Quem tem “Alterar permissões” e a própria permissão |
| Operação | Premiações (administrar) | `premiacoes.gerenciar` | Participantes, apuração, sorteio do troféu, aprovação e pagamento. | Quem tem “Alterar permissões” e a própria permissão |
| Operação | Áreas Padrinho | `padrinho.gerenciar` | Cadastrar, editar e desativar Áreas Padrinho. | Quem tem “Alterar permissões” e a própria permissão |
| Cadastros | Setores e áreas comuns | `cadastros.setores` | Setores, áreas comuns e parâmetros de penalização. | Quem tem “Alterar permissões” e a própria permissão |
| Cadastros | Auditores | `cadastros.auditores` | Cadastro de auditores e das unidades em que auditam. | Quem tem “Alterar permissões” e a própria permissão |
| Cadastros | Checklists e perguntas | `cadastros.checklists` | Perguntas dos checklists. | Quem tem “Alterar permissões” e a própria permissão |
| Cadastros | Unidades | `cadastros.unidades` | Cadastro de unidades. | Quem tem “Alterar permissões” e a própria permissão |
| Administração | Criar usuários | `usuarios.criar` | Cadastrar novos usuários (login e senha inicial ou convite por e-mail). | Só o principal concede |
| Administração | Editar e bloquear usuários | `usuarios.editar` | Alterar nome e vínculo de auditor, ativar, desativar e bloquear usuários. | Só o principal concede |
| Administração | Redefinir senhas | `usuarios.senhas` | Gerar uma nova senha temporária para outro usuário. | Só o principal concede |
| Administração | Alterar permissões | `usuarios.permissoes` | Alterar o tipo e as permissões não administrativas de outros usuários (só as que ele mesmo tem). | Só o principal concede |
| Administração | Liberar e bloquear unidades | `usuarios.unidades` | Liberar ou retirar unidades de outros usuários (só as unidades que ele mesmo tem). | Só o principal concede |
| Administração | Segurança e backups | `seguranca.configurar` | Backups, registro de ações e configurações de segurança. | Só o principal concede |
| Administração | Conceder permissões administrativas | `permissoes.conceder` | Exclusiva do administrador principal. Não pode ser concedida a outro usuário. | Exclusiva do principal (não pode ser concedida) |

Regras de concessão, conferidas no banco por `admin_salvar_usuario`:

1. Ninguém altera o próprio acesso.
2. Cada parte da edição exige a sua permissão administrativa:
   - nome, situação (Ativo, Bloqueado, Inativo) e vínculo de auditor: "Editar e bloquear usuários";
   - tipo e permissões: "Alterar permissões";
   - unidades: "Liberar e bloquear unidades".
3. Permissões administrativas: só o principal concede ou retira.
4. Quem não é o principal só concede permissões e unidades que ele mesmo tem, e só gerencia usuários das suas unidades.
5. "Conceder permissões administrativas" não pode ser concedida a ninguém.

## Estrutura de dados (migration 12)

| Tabela | O que guarda |
| --- | --- |
| `permissoes` (nova) | Catálogo: código, grupo, nome, descrição, se é administrativa e se é exclusiva. |
| `usuarios_permissoes` (nova) | Permissões de cada usuário, com quem concedeu e quando. Sem escrita direta pela API. |
| `trocas_senha_pendentes` (nova) | Senha temporária aguardando troca. Guarda só a impressão (md5) do hash, nunca a senha. Sem acesso pelo app. |
| `usuarios` (ajustada) | + `administrador_principal`, `bloqueado`, `bloqueado_em`. Tipo (`perfil`): `admin`, `analista` ou `auditor`. Sem escrita direta pela API. |
| `usuarios_unidades` (já existia) | Unidades liberadas para cada usuário. O principal vê todas. |
| `registro_acoes` (já existia) | Toda alteração de acesso, com responsável, antes e depois, e data. |

Funções de acesso usadas pelas políticas: `e_principal`, `tem_permissao`, `tem_permissao_unidade`, `minhas_permissoes`, `minhas_unidades`, `pode_ver_unidade`, `pode_registrar`, `pode_ver_premiacoes` e `gerencia_usuarios`.

## Login e senha

- **Senhas:** só no serviço de autenticação, com hash bcrypt. O app nunca guarda nem mostra uma senha depois de criada.
- **Senha inicial:** digitada pelo administrador (8 a 72 caracteres, com letras e números) ou gerada pelo app. A troca no primeiro acesso é obrigatória para Analistas e Auditores. Enquanto ela não acontece, o banco não entrega nenhum dado (`meu_papel` vazio). `confirmar_troca_senha` só libera se a senha realmente mudou.
- **Inativo ou bloqueado:** o login é bloqueado na conta de autenticação (`banned_until`) e o banco não entrega nenhum dado, mesmo com uma sessão aberta. Ao reativar, o login volta com as mesmas permissões e unidades.

## Conversão dos perfis antigos

| Perfil antigo | Novo tipo | Permissões |
| --- | --- | --- |
| Administrador geral (o primeiro cadastrado) | Administrador principal | Todas |
| Administrador geral (outros) | Analista | Todas as não administrativas, em todas as unidades |
| Administrador da unidade | Analista | Gestão, Relatórios, Premiações (consultar e administrar), Detalhes e fotos, Realizar e cancelar auditorias, Cronograma, Fechamento do mês, Áreas Padrinho, Setores e Auditores |
| Gestor | Analista | Gestão, Relatórios, Premiações (consultar), Detalhes e fotos, Realizar auditorias |
| Leitor | Analista | Gestão, Relatórios, Premiações (consultar), Detalhes e fotos |
| Consulta | Analista | Gestão, em todas as unidades (sem fotos, como antes) |
| Auditor | Auditor | Gestão, Relatórios, Detalhes e fotos, Realizar auditorias |

Gerenciar usuários, Backups e Registro de ações passam a ser só do principal, até que ele conceda essas permissões a alguém.
