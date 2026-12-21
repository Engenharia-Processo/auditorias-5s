# Substituição do banco de dados e migração

Este roteiro serve para levar o sistema do Supabase (provedor de desenvolvimento e testes) para outro banco ou infraestrutura **sem reconstruir o app e sem perder dados**. Ele foi escrito para quem não participou do desenvolvimento.

## 12. Procedimento para substituição do banco

### Primeiro, identifique o cenário

| Cenário | Exemplos | Esforço |
| --- | --- | --- |
| **A. Outro PostgreSQL** | Azure Database for PostgreSQL, Amazon RDS/Aurora, servidor próprio, outro Supabase | **Baixo.** As migrations rodam como estão. Reescrevem-se as 6 funções do módulo de compatibilidade e o adaptador do front. |
| **B. Banco de outro fornecedor** | SQL Server, Oracle, MySQL | **Médio.** Tabelas, chaves e visões se traduzem direto (tabela de tipos abaixo). As funções de servidor em PL/pgSQL viram procedures do novo banco ou um serviço de backend, provadas pelo teste de equivalência. |

> **Sobre o cenário B:** hoje as regras são garantidas por funções SQL do PostgreSQL. Isso é o que dá segurança: o navegador não consegue gravar nota nem penalização. Num banco que não é PostgreSQL, essas funções precisam ser reescritas ou trocadas por um backend. A arquitetura limita e prova esse trabalho de três formas:
>
> - as funções estão listadas no contrato (ARQUITETURA.md, "Operações de negócio no servidor");
> - a lógica de referência está em `web/js/regras/`, em JavaScript puro, que roda em Node;
> - o teste de equivalência compara o novo banco com essa referência em centenas de auditorias.
>
> **Telas, formulários, painéis e relatórios não mudam em nenhum dos dois cenários.**

### Roteiro recomendado: Supabase → PostgreSQL no servidor da empresa

Este é o cenário A, o mais simples, e segue a sequência pedida. Ele não reconstrói nada do aplicativo.

| # | Passo | Como fazer | Conferência |
| --- | --- | --- | --- |
| 1 | Criar o banco no servidor corporativo | PostgreSQL 15 ou mais recente. Criar o banco `auditorias5s` e um usuário dono sem superusuário. | `psql` conecta |
| 2 | Preparar a estrutura com os scripts versionados do GitHub | `psql -f scripts/backup/pre_restauracao.sql` (papéis e esquemas mínimos), depois as migrations em ordem e por fim reescrever o **módulo de compatibilidade** (6 funções, seção abaixo) para o login e o armazenamento escolhidos | `verificar_estrutura.sql` sem FALTA |
| 3 | Backup completo do Supabase | Admin > Backups > **Executar backup agora** (ou `node scripts/backup/executar_backup.mjs --forcar`). Guardar a pasta gerada. | Histórico "Concluído" com teste de restauração OK |
| 4 | Importar os dados | **Opção A:** restaurar o `.dump` do passo 3 num banco novo com `restaurar.sh`, que leva estrutura e dados juntos e dispensa o passo 2. **Opção B:** sobre a estrutura do passo 2, usar `scripts/migracao/importar.sh` com a exportação do `exportar.sh`. As duas preservam ids, datas e vínculos. | `validar_migracao.mjs` → **MIGRACAO VALIDADA** |
| 5 | Transferir as fotografias | Descompactar o `BACKUP_IMAGENS_*.zip` no armazenamento novo **com os mesmos caminhos** (pasta no servidor, servida pelo backend, ou SharePoint/Blob) | `fotos_manifesto.csv`: cada sha256 confere |
| 6 | Preservar identificadores e relacionamentos | Automático nos passos 4 e 5. Ids de usuários: importar as identidades no novo login com os mesmos ids (seção "Login"). | Teste 2 do validador: zero órfãos |
| 7 | Configurar o novo provedor | Front: adaptador em `web/js/infra/<novo>/` e as variáveis `DATABASE_*`, `STORAGE_*`, `AUTH_*`. Backup: `BACKUP_DATABASE_URL` apontando para o servidor, `BACKUP_FOTOS_ORIGEM=pasta`, destino `pasta`, e o robô no Agendador do servidor. | `npm run build` sem erro |
| 8 | Validar dados e funcionalidades | Equivalência das regras no novo banco (`PGHOST=... PGDATABASE=... node testes/regras/equivalencia_banco.mjs`) e conferência de relatórios e indicadores de um mês fechado contra o Supabase | Números iguais |
| 9 | Testes completos | Homologação (`docs/HOMOLOGACAO.md`) e roteiro de TESTES.md com um usuário de cada perfil | Tudo APROVADO |
| 10 | Aprovar antes de desativar o anterior | O Supabase continua ativo e **somente leitura** durante a validação (retorno abaixo). Desativar só depois do aceite formal e de um último backup. | Ata de aprovação |

> **Opção sem reescrever nada no início:** instalar o **Supabase auto-hospedado** (Docker) no servidor da empresa. Ele tem as mesmas APIs, então o adaptador atual e o módulo de compatibilidade funcionam sem mudança, e a troca vira só mudar o endereço. Depois, se quiser, migra-se o login para o Microsoft Entra ID da Hennings e as fotos para o servidor de arquivos, trocando o adaptador.

### Passo a passo genérico (qualquer banco)


1. **Configurar o novo provedor.**
   - Crie o banco, o armazenamento de arquivos e o serviço de login.
   - Cenário A: crie os papéis `anon` e `authenticated` (e um "dono" sem superusuário) e rode `supabase/migrations/` em ordem.
   - Cenário B: traduza as migrations usando a tabela de tipos e o retrato da estrutura em `docs/referencia/estrutura_v1.0.0.sql`.
2. **Implementar ou ativar o adaptador.**
   - Banco: reescreva o **módulo de compatibilidade** (próxima seção).
   - Front: crie `web/js/infra/<novo>/index.js` (ARQUITETURA.md, "Como criar um adaptador") e registre em `web/js/infra/provedores.js`.
   - Se o novo provedor não tiver uma API REST automática como a do Supabase, publique um backend pequeno que receba a descrição neutra das consultas e chame as operações de negócio. O adaptador fala com esse backend.
3. **Configurar as credenciais e variáveis de ambiente.**
   - `DATABASE_PROVIDER`, `DATABASE_URL`, `DATABASE_PUBLIC_KEY`, `STORAGE_PROVIDER`, `STORAGE_BUCKET`, `AUTH_PROVIDER` na hospedagem.
   - Os segredos ficam só no servidor (CONFIGURACAO.md).
   - Atualize `connect-src` e `img-src` do `vercel.json` com o novo endereço. O build avisa se esquecer.
4. **Executar as migrações de estrutura.** Rode as migrations ou a tradução delas e depois o `verificar_estrutura.sql` (ou o equivalente) no destino.
5. **Transferir os dados.**
   - Exporte da origem e importe no destino (seção 13).
   - Copie a pasta `fotos/` para o novo armazenamento **mantendo os caminhos**.
   - Migre as identidades do login.
6. **Executar os testes de validação.**
   - `validar_migracao.mjs`;
   - equivalência das regras no destino;
   - roteiro manual de TESTES.md.
7. **Liberar o novo ambiente após aprovação.**
   - Troque as variáveis na hospedagem e publique.
   - Mantenha a origem **somente leitura** por pelo menos 30 dias (retorno, abaixo).

### Módulo de compatibilidade (banco)

Tudo o que o banco usa do Supabase está concentrado em 6 funções, na migration 08. As outras funções e políticas só chamam essas 6. O teste 20 e o `verificar_estrutura.sql` garantem isso.

| Função | Supabase (hoje) | Em outro provedor |
| --- | --- | --- |
| `usuario_atual()` | `auth.uid()` | Id do usuário que o backend grava na sessão a cada requisição (ex.: `current_setting('app.usuario')`; no SQL Server, `SESSION_CONTEXT(N'usuario')`) |
| `email_atual()` | e-mail do token | Idem, com o e-mail |
| `bucket_fotos()` | `'fotos'` | Nome do contêiner ou pasta das fotos (= `STORAGE_BUCKET`) |
| `arquivo_existe(caminho)` | `storage.objects` | Consulta ao serviço de arquivos ou a uma tabela de controle de uploads |
| `tamanho_arquivo(caminho)` | `storage.objects.metadata` | Idem |
| `ultimo_acesso_usuario(id)` | `auth.users.last_sign_in_at` | Serviço de login, ou o último "entrou no sistema" de `registro_acoes` |

Também são do Supabase, fora do esquema `public`:

- as políticas do bucket (migration 05);
- a função `gerenciar-usuario` (Edge Function);
- a chave estrangeira `usuarios.id → auth.users`, que aponta para a identidade no provedor de login.

### Tipos de dados em outros bancos

| PostgreSQL | SQL Server | MySQL | Oracle |
| --- | --- | --- | --- |
| `uuid` | `uniqueidentifier` | `char(36)` | `raw(16)` / `varchar2(36)` |
| `smallint` / `integer` / `bigint` | iguais | iguais | `number(5/10/19)` |
| `generated always as identity` | `identity(1,1)` | `auto_increment` | `generated always as identity` |
| `numeric(6,3)` | `decimal(6,3)` | `decimal(6,3)` | `number(6,3)` |
| `text` | `nvarchar(max)` | `text` | `clob` / `varchar2(4000)` |
| `boolean` | `bit` | `tinyint(1)` | `number(1)` |
| `date` / `timestamptz` | `date` / `datetimeoffset` | `date` / `datetime` (gravar em UTC) | `date` / `timestamp with time zone` |
| `jsonb` (só em `registro_acoes.detalhes`) | `nvarchar(max)` + `isjson` | `json` | `json` / `clob` |
| `smallint[]` (só no retorno de `admin_listar_usuarios`) | tabela de apoio / JSON | JSON | JSON |
| Coluna gerada (`auditorias.status`, `cronograma.ano/mes`) | computed column | generated column | virtual column |
| Visões `vw_*` | views | views | views |
| Row Level Security | Security Policies (RLS do SQL Server) ou filtro no backend | filtro no backend | VPD ou filtro no backend |

### Login: identidades e senhas

- **Os ids não mudam.** O `usuarios.id` é o mesmo id do provedor de login, e todas as auditorias, ações e históricos apontam para ele. O novo provedor precisa **aceitar a importação de usuários com o mesmo id**, ou manter uma tabela de correspondência.
- **Senhas:** o Supabase guarda hash bcrypt. `exportar.sh --com-senhas` gera `usuarios_senhas.csv` (sigiloso) para provedores que importam bcrypt, como Auth0, Keycloak e Firebase. Se o novo provedor não importar hashes (por exemplo, o Microsoft Entra ID), use **Redefinir senha** (Admin > Usuários) para cada usuário no primeiro acesso. Senhas nunca são exportadas em texto aberto.
- Quem entra com conta Microsoft ou link por e-mail não tem senha a migrar.

## 13. Exportação e importação

Os scripts ficam em `scripts/migracao/`. A ordem das tabelas, de pais para filhos, está em `tabelas.txt`.

```bash
# 1. Exportar a origem (estrutura, dados com ids originais, manifesto com checksums, identidades e inventário de fotos)
ORIGEM="postgresql://usuario:senha@host:5432/postgres" bash scripts/migracao/exportar.sh ./exportacao

# 2. Baixar as fotos (mantém os caminhos e confere o tamanho de cada uma)
SUPABASE_URL=https://xxx.supabase.co SUPABASE_SERVICE_ROLE_KEY=... node scripts/migracao/exportar_fotos.mjs ./exportacao

# 3. Copiar ./exportacao/fotos/ para o novo armazenamento mantendo os caminhos
#    (ex.: Azure: az storage blob upload-batch -d fotos -s ./exportacao/fotos)

# 4. Importar no destino (estrutura já criada; recusa se houver dados, a menos que use --substituir)
DESTINO="postgresql://..." bash scripts/migracao/importar.sh ./exportacao

# 5. Validar
DESTINO="postgresql://..." node scripts/migracao/validar_migracao.mjs ./exportacao
```

**O que é preservado e como:**

| Item | Como |
| --- | --- |
| Identificadores | Ids, números de auditoria e UUIDs são exportados e importados como estão (`overriding system value`). Os contadores continuam depois do maior id. |
| Datas | Exportadas em UTC e formato ISO. Comparadas por checksum. |
| Relacionamentos | A validação percorre **todas** as chaves estrangeiras procurando registros órfãos. |
| Histórico | Notas, penalizações, ocorrências, cancelamentos e registro de ações entram **exatamente** como estavam. Os gatilhos ficam desligados durante a carga, então nada é recalculado. |
| Fotos | O caminho fica gravado em `imagens`. A validação confere se cada foto registrada tem arquivo e o tamanho certo. `fotos_checksums.csv` guarda o sha256 de cada uma. |
| Atomicidade | A importação é uma transação única: se falhar, o destino fica como estava. |

**Para cenário B (não PostgreSQL):**

- os CSVs de `dados/` (com cabeçalho e as mesmas colunas) são carregados pela ferramenta do banco (`bcp` ou `BULK INSERT` no SQL Server, por exemplo);
- a validação muda: compare quantidade de linhas e checksum por tabela com o `manifesto.json`, usando a mesma regra de ordenação pela chave.

### Retorno ao ambiente anterior

Para voltar, enquanto a origem estiver preservada (somente leitura, sem apagar):

1. Volte as variáveis de ambiente da hospedagem para os valores antigos (guarde-os antes de trocar) e publique de novo. O app volta a usar a origem na hora.
2. Se houve uso do novo ambiente nesse meio tempo, exporte o destino com `exportar.sh` e importe na origem com `importar.sh --substituir`. Faça isso **depois** de um backup da origem.
3. Rode `validar_migracao.mjs` contra a origem.

O teste automático `testes/03_teste_migracao.sh` faz a ida e volta completa a cada mudança: exporta, cria um banco novo só com a estrutura, importa, valida e roda a equivalência das regras no destino.
