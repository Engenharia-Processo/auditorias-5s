# Auditorias 5S · Hennings (multiunidades)

App web de auditorias 5S que substitui o app em Power Apps. Uma única aplicação atende todas as unidades, e todos os cadastros e parâmetros são mantidos pela tela **Admin**, sem alterar código.

- **Front:** HTML, CSS e JavaScript puro, responsivo e pensado primeiro para o celular.
- **Banco, login e fotos:** Supabase (PostgreSQL, Auth e Storage).
- **Código:** GitHub. **Hospedagem:** Vercel (build automático a cada push).

## Documentação técnica

| Documento | Conteúdo |
| --- | --- |
| [docs/ARQUITETURA.md](docs/ARQUITETURA.md) | Camadas, diretórios, módulos, contrato de dados, como criar um adaptador |
| [docs/MODELO_DE_DADOS.md](docs/MODELO_DE_DADOS.md) | Diagrama de relacionamentos, tabelas e campos (gerado do banco) |
| [docs/REGRAS_DE_NEGOCIO.md](docs/REGRAS_DE_NEGOCIO.md) | Regras, onde são garantidas e como são testadas |
| [docs/CONFIGURACAO.md](docs/CONFIGURACAO.md) | Variáveis de ambiente, GitHub, Supabase, armazenamento de imagens |
| [docs/MIGRACAO.md](docs/MIGRACAO.md) | Troca do banco, exportação e importação, retorno |
| [docs/BACKUP.md](docs/BACKUP.md) | Backup automático mensal, histórico, restauração |
| [docs/TESTES.md](docs/TESTES.md) | Testes automáticos e roteiro pós-migração |
| [docs/VERSOES.md](docs/VERSOES.md) | Versões estáveis, branches, reversão |
| [docs/HOMOLOGACAO.md](docs/HOMOLOGACAO.md) | Relatório de homologação (testes de ponta a ponta, desktop e celular) |
| [docs/IMPLANTACAO.md](docs/IMPLANTACAO.md) | Como iniciar os testes reais |
| [CHANGELOG.md](CHANGELOG.md) | Registro de alterações |

O Supabase é o **primeiro provedor**, não uma dependência definitiva: as telas falam com serviços neutros, e tudo o que é do Supabase fica num adaptador do front e num módulo de 6 funções no banco.

## Três ambientes

| Ambiente | Página | Quem acessa |
| --- | --- | --- |
| **Administração** | `admin.html` | Administrador geral (tudo) e administrador da unidade (só as unidades dele) |
| **Gestão e Análise** | `painel.html` e `relatorio.html` | Analistas e auditores, conforme as permissões individuais |
| **Acompanhamento Público** | `publico.html` | Qualquer pessoa, sem login. Só leitura e sem dados pessoais |

A página `index.html` é onde o auditor faz a auditoria, com a agenda dele do mês.

## Tabelas (19)

| Tabela | Uma linha é |
| --- | --- |
| `unidades` | Uma unidade da empresa |
| `setores` | Um setor, com a classificação (Áreas de Suporte, Comuns ou Operacionais), o checklist e se participa da penalização |
| `areas_comuns` | Um setor marcado como área comum da unidade, com nota mínima própria opcional |
| `parametros_penalizacao` | A regra de penalização de uma unidade: classificação que gatilha, nota mínima, pontos, vigência e status |
| `auditores` | Um auditor (ativo/inativo), ligado ao login dele |
| `auditores_unidades` | Uma unidade em que o auditor pode auditar |
| `usuarios` | Um usuário: nome, login ou e-mail, tipo, situação, Administrador Mestre, setor e unidade de trabalho, data de inclusão |
| `usuarios_permissoes` | Permissões individuais de cada usuário (catálogo em `permissoes`) |
| `usuarios_unidades` | Uma unidade liberada para um usuário |
| `perguntas` | Uma pergunta de checklist (seção, número, versão) |
| `competencias` | Um mês de uma unidade: aberto ou fechado, e se as notas já foram liberadas ao público |
| `cronograma` | Uma auditoria programada: setor, mês, data, auditor, tipo, status, reagendamentos |
| `auditorias` | Uma auditoria realizada (tabela mestra): nota, penalização, nota final, mês, vínculo com o cronograma |
| `respostas` | A resposta de cada pergunta, com observação |
| `imagens` | Uma foto de evidência |
| `penalizacao_ocorrencias` | Uma área comum que ficou abaixo da nota mínima no mês (a causa) |
| `penalizacoes` | O desconto aplicado em uma auditoria por causa de uma ocorrência |
| `registro_acoes` | Um acesso ou ação (login, auditoria, cadastro, fechamento de mês) |
| `configuracao_backup` | O agendamento do backup automático (dia, hora, tentativas, responsáveis) |
| `historico_backups` | Cada arquivo de backup gerado e cada teste de restauração ("Historico_Backups") |

## Regras de negócio

- **Tipos de auditoria:** Auto Auditoria e Auditoria do Mês.
- **Nota:** Conformes ÷ (Conformes + Não conformes) × 10, com 3 casas. N/A fica fora.
- **Penalização coletiva da unidade** (só Auditoria do Mês):
  - Se pelo menos uma área comum da unidade fechar o mês abaixo da nota mínima (8 por padrão), **todas as outras áreas da unidade** perdem os pontos da regra (1 por padrão).
  - O desconto é aplicado **uma vez** por unidade e mês, por mais áreas comuns que fiquem abaixo.
  - As áreas que causaram não são descontadas.
  - Setores marcados como "não participa" ficam de fora. Auto Auditoria nunca é penalizada.
  - Outras unidades não são afetadas.
  - A nota original fica preservada: a nota final é a nota menos a penalização.
  - Se uma área comum for auditada depois das outras, ou uma auditoria for cancelada, o mês é recalculado sozinho.
- **Fechamento do mês:** depois de fechado, o mês não recebe auditorias, não é recalculado e não muda se os parâmetros mudarem. Só o administrador geral reabre, informando o motivo. Ao reabrir, a regra vigente é aplicada de novo.
- **Cronograma:** cada mês tem seu próprio cronograma. Trocar o auditor de um mês não altera os anteriores. A auditoria feita pela agenda, ou do mesmo setor e tipo no mês, é vinculada automaticamente. Agendamento já realizado não é alterado.
- **Situação do agendamento:** Pendente, Em andamento, Realizada, Atrasada (data passou sem auditoria) ou Cancelada.
- **Auditor:** é sempre o usuário logado e só audita nas unidades em que está autorizado.
- **Fotos e observação:** toda pergunta aceita observação e até 20 fotos. Não conforme exige foto ou observação.
- **Rascunho:** respostas e fotos ficam no aparelho até finalizar.
- **Usuário desativado:** perde o acesso na hora. O histórico fica.
- **Pergunta já respondida:** não é editada. Cria-se uma nova versão.

## Perfis de acesso

| Perfil | Audita | Gestão e relatórios | Admin |
| --- | --- | --- | --- |
| Administrador geral | Todas as unidades | Todas, com fotos | Tudo, inclusive unidades, perguntas e reabrir mês |
| Administrador da unidade | Suas unidades | Suas unidades, com fotos | Cronograma, fechamento, usuários (gestor/auditor/leitor), auditores, setores, áreas comuns e parâmetros das suas unidades |
| Gestor / Auditor | Suas unidades | Suas unidades | Não |
| Leitor (e-mail cadastrado) | Não | Suas unidades | Não |
| Consulta (usuário genérico) | Não | Todas, sem fotos | Não |
| Público (sem login) | Não | Só o painel público | Não |

## Painel público

O `publico.html` abre sem login e se atualiza sozinho a cada 2 minutos. Ele mostra:

- andamento do cronograma;
- setores auditados e não auditados;
- datas;
- notas, conformidade e gráficos.

Ele lê só as views `vw_publico_unidades` e `vw_publico_setores`. Essas views não têm nomes de auditores ou responsáveis, observações nem fotos.

As **notas só aparecem depois que a administração libera o mês** (Admin > Fechamento do mês > Liberar resultados). Antes disso, aparece apenas o andamento.

## Instalação passo a passo

### 1. Supabase

1. Crie um projeto **novo** em supabase.com (região São Paulo).
2. Rode os arquivos de `supabase/migrations/` **em ordem** e depois o `supabase/seed.sql`, pelo SQL Editor (um de cada vez) ou pela CLI (`supabase link` e `supabase db push`).
   - Se você já tinha rodado migrations anteriores, rode só as que faltam (06, 07, 08 e 09). Elas preservam os dados existentes.
   - A 07 troca a regra antiga do "setor padrinho" pela penalização coletiva e recalcula os meses abertos.
3. Rode `supabase/verificar_estrutura.sql` e confira se todas as linhas estão OK. Até criar o primeiro administrador (passo 3), as linhas de administrador, auditor e usuário de consulta ainda aparecem como pendentes.

### 2. Login

Em **Authentication > Sign In / Providers**:

1. **Desligue** "Allow new users to sign up". Só o administrador cria usuários.
2. Deixe o provedor **Email** ligado, porque é ele que faz o login por usuário e senha.
3. Em **Password requirements**, exija no mínimo 8 caracteres, com letras e números.
4. **Opcional, para leitores com e-mail:**
   - Provedor Azure (Microsoft): a TI registra um app no Entra ID com a URL de retorno `https://SEU_PROJETO.supabase.co/auth/v1/callback`.
   - Em **URL Configuration**, coloque o endereço da Vercel.

**Login por usuário:** a pessoa digita só o usuário, que é o nome mais o número do crachá (ex.: `joao1234`). Internamente, isso vira o e-mail `joao1234@login.hennings.com.br`. Nenhum e-mail é enviado para esse endereço. O domínio está em `web/js/config.js` (`LOGIN_DOMINIO`) e no segredo da função, e os dois precisam ser iguais.

### 3. Primeiro administrador

1. **Authentication > Users > Add user > Create new user**:
   - e-mail `seulogin@login.hennings.com.br`;
   - uma senha;
   - marque **Auto Confirm User**.
2. No SQL Editor:

```sql
-- o Administrador Mestre e unico e protegido: so pode ser criado nesta manutencao direta
set app.transferir_mestre = 'sim';
insert into public.usuarios (id, nome, login, perfil, administrador_mestre)
select id, 'Seu Nome Completo', 'seulogin', 'admin', true from auth.users where email = 'seulogin@login.hennings.com.br';
reset app.transferir_mestre;

insert into public.auditores (nome, usuario_id)
select nome, id from public.usuarios where login = 'seulogin';

-- autoriza o auditor em todas as unidades
insert into public.auditores_unidades (auditor_id, unidade_id)
select a.id, u.id from public.auditores a cross join public.unidades u
join public.usuarios us on us.id = a.usuario_id where us.login = 'seulogin';
```

Daí em diante, cadastre todo mundo pela tela **Admin**.

### 4. Função de usuários (obrigatória)

```bash
supabase functions deploy gerenciar-usuario
supabase secrets set SITE_URL=https://SEU-APP.vercel.app LOGIN_DOMINIO=login.hennings.com.br
```

Nas abas **Admin › Analistas, Auditores e Agentes 5S**, o Administrador Mestre informa o nome completo, o login, a senha inicial (ou deixa o app gerar), a unidade e o setor de trabalho (Auditor e Agente 5S), as unidades autorizadas e as permissões, com o tipo de acesso e o status de cada uma. O app mostra a senha inicial uma única vez, e a pessoa cria a própria senha no primeiro acesso. **Redefinir senha** gera uma nova senha temporária. Veja `docs/PERMISSOES.md`.

### 5. Publicar na Vercel

1. Suba esta pasta para um repositório no GitHub.
2. Na Vercel, **Add New > Project** e escolha o repositório.
3. Em **Settings > Environment Variables**, crie (modelo em `.env.example`):
   - `DATABASE_URL` (a URL do projeto Supabase);
   - `DATABASE_PUBLIC_KEY` (a chave anon/publishable, nunca a service_role).

   Quem já tinha `SUPABASE_URL` e `SUPABASE_ANON_KEY` não precisa mudar: os nomes antigos continuam aceitos.
4. Faça o deploy.

### 6. Mascote

Coloque a imagem oficial do leão em `web/img/leao.png` (fundo transparente, cerca de 512 px). Enquanto o arquivo não existir, o app usa o logo no lugar.

## Fotos e armazenamento

- **Tamanho:** o app reduz cada foto para no máximo 1280 px, o que dá cerca de 150 a 300 KB por foto.
- **Exemplo de volume:** uma auditoria de 34 perguntas com 3 fotos em 5 perguntas ocupa cerca de 3 MB.
- **Onde ficam:** as fotos ficam no Storage, em pasta privada por unidade. A tabela `imagens` guarda o caminho e os dados de cada foto.
- **Plano do Supabase:** acompanhe o uso de espaço no painel. O plano pago inclui mais espaço e backup diário.

## Segurança

- **Regras críticas no servidor:**
  - toda auditoria é gravada pela função `registrar_auditoria`, que confere permissão, auditor vinculado, perguntas completas, evidências e fotos, e calcula nota e penalizações;
  - o navegador não grava direto nas tabelas.
- **Permissões lidas da tabela `usuarios` a cada acesso:** desativar um usuário bloqueia na hora.
- **Row Level Security em todas as tabelas:** cada usuário só lê o que as suas permissões e unidades liberam. O anônimo não lê nenhuma tabela: acessa apenas as duas views públicas, sem dados pessoais.
- **Senhas:** só no Supabase Auth, criptografadas. A tabela `usuarios` não guarda senha.
- **Registro de ações:** guarda acessos e toda inclusão ou alteração de cadastro. Só o administrador lê, e ninguém altera.
- **Front:**
  - sem `innerHTML`;
  - CSP rígida;
  - cabeçalhos de segurança na Vercel;
  - build minificado, sem sourcemaps;
  - credenciais nas variáveis da Vercel.
- **Limite de qualquer app web:** o navegador sempre recebe o código e a chave pública do Supabase. A chave pública foi feita para isso e não abre nada que o RLS não libere.

## Testes

```bash
npm run testes        # camadas + regras + banco (21 grupos) + equivalência + migração + backup
npm run homologacao   # ponta a ponta nas telas (desktop e celular) com banco real; gera docs/HOMOLOGACAO.md
```

Detalhes e roteiro manual pós-migração em [docs/TESTES.md](docs/TESTES.md). O GitHub Actions roda os mesmos testes a cada mudança.
