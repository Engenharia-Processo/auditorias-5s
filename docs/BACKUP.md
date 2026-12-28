# Backup automático mensal e restauração

O backup roda **fora do aplicativo**, num robô agendado. Ele funciona mesmo quando ninguém está usando o sistema. Cada execução:

1. gera os arquivos;
2. confere se eles são legíveis e íntegros;
3. **restaura tudo num servidor separado** e compara com a origem;
4. só depois envia para um destino independente do banco e do GitHub;
5. registra cada etapa no histórico.

Se algo falhar, nada é marcado como concluído, o erro fica registrado e os responsáveis recebem aviso.

## Arquivos gerados

O nome de cada arquivo leva o sistema, o ambiente, a data, a competência (o mês de referência fechado, ou seja, o mês anterior à data) e a versão:

| Arquivo | Conteúdo |
| --- | --- |
| `BACKUP_AUDITORIAS_PRODUCAO_2027-01-01_COMP-2026-12_v1.2.0.dump` | Banco completo no formato customizado do `pg_dump`: tabelas, colunas e tipos, chaves primárias e estrangeiras, índices, restrições, funções, visões, gatilhos, políticas de acesso e todos os dados |
| `BACKUP_AUDITORIAS_..._v1.2.0.sql` | Estrutura completa em SQL legível, com os comandos de restauração no cabeçalho |
| `BACKUP_IMAGENS_..._v1.2.0.zip` | Todas as fotografias, com os mesmos caminhos gravados na tabela `imagens`, mais um `fotos_manifesto.csv` (caminho, tamanho, sha256, auditoria e pergunta). Desde a v1.10 também os arquivos dos Padrões 5S (bucket `padroes`: originais e imagens de todas as versões guardadas) na pasta `padroes/`, com `padroes_manifesto.csv` (caminho, tamanho, sha256) |
| `BACKUP_IDENTIDADES_..._v1.2.0.csv` | Identidades do login (id, e-mail e datas), necessárias para restaurar os vínculos de `usuarios`. Por padrão, sem hash de senha. |
| `MANIFESTO_..._v1.2.0.json` | Identificação, sha256 e tamanho de cada arquivo, linhas e checksum de cada tabela, e o resultado da validação e do teste de restauração |

Ficam numa pasta própria no destino: `AUDITORIAS_5S/<AMBIENTE>/<ANO>/<DATA>_<execução>/`.

**Consistência:** contagens, checksums, lista de fotos e `.dump` vêm do **mesmo instante** do banco (snapshot), então o backup não mistura momentos diferentes.

## Validação (não basta o arquivo existir)

| Verificação | Como |
| --- | --- |
| `.dump` legível | `pg_restore --list` lê o arquivo e encontra os dados de **todas** as tabelas |
| `.sql` completo | Tem o `CREATE TABLE` de todas as tabelas, além das funções, visões e políticas |
| `.zip` íntegro | `unzip -t` sem erro, e a quantidade de fotos é igual à da tabela `imagens` |
| Tamanho | Nenhum arquivo vazio. Tamanho e sha256 ficam no histórico. |
| **Restauração** | O `.dump` é restaurado num banco temporário de um **servidor separado**, que é removido ao final. Confere:<br>• as 19 tabelas com o **mesmo checksum** da origem;<br>• todas as chaves estrangeiras sem órfãos;<br>• cada foto registrada presente no zip, com o mesmo tamanho e sha256;<br>• os históricos (auditorias, penalizações, cronograma, ações);<br>• **uma auditoria registrada de verdade** no banco restaurado (desfeita em seguida). |
| Cópia no destino | Depois do envio, cada arquivo é conferido **no destino** (sha256 na pasta, ou `rclone check --download`) |

O robô **recusa** o teste de restauração se o servidor de teste for o mesmo da produção.

## Agendamento

| Item | Padrão | Onde muda |
| --- | --- | --- |
| Dia e hora | Dia 1 às 03h (Brasília) | Admin > Backups (dia 1 a 28, hora 0 a 23) |
| Tentativas automáticas por mês após falha | 3 (uma por hora) | Admin > Backups |
| Execução fora de hora ou nova tentativa | — | Botão **Executar backup agora** em Admin > Backups (o robô atende em até 1 hora), ou "Run workflow" no GitHub |
| Desligar | — | Admin > Backups, "Backup automático ativo" |

O robô consulta o banco a cada hora (`backup_devido()`) e só executa quando:

- chegou a data programada e o mês ainda não tem backup concluído;
- uma tentativa anterior falhou e ainda há tentativas;
- ou o administrador pediu.

### Onde o robô roda

| Opção | Arquivo | Quando usar |
| --- | --- | --- |
| GitHub Actions (agendado) | `.github/workflows/backup-mensal.yml` | Fase atual (Supabase). O GitHub **só executa**: os arquivos vão para o destino externo e são apagados do executor. |
| Servidor Linux da empresa | `scripts/backup/servidor/backup-5s.service` + `.timer` | Depois da migração, ou para não depender do GitHub |
| Servidor Windows da empresa | `scripts/backup/servidor/backup-5s.ps1` (Agendador de Tarefas) | Idem |

> **Atenção ao GitHub:** em repositórios **públicos**, o GitHub pausa agendamentos depois de 60 dias sem atividade no repositório. Use um repositório privado. Em qualquer caso, a tela Admin > Backups mostra **"Backup do mês ATRASADO"** se passar 1 dia da data sem backup concluído.

## Destino dos arquivos (independente do Supabase e do GitHub)

| `BACKUP_DESTINO_TIPO` | `BACKUP_DESTINO` (exemplos) | Uso |
| --- | --- | --- |
| `pasta` | `/mnt/backups/5s`, `\\servidor\backups\5s` | Pasta local ou compartilhamento de rede da empresa (quando o robô roda no servidor) |
| `rclone` | `empresa:backups/5s` | Qualquer destino do rclone: SFTP ou SMB do servidor da empresa, SharePoint/OneDrive da Hennings, S3, Azure Blob e outros. A configuração (`rclone.conf`) fica num segredo. |

**Recomendação:** use uma pasta do SharePoint ou do servidor com acesso restrito à TI. Os arquivos contêm dados reais. Para criptografar no destino, configure um remoto `crypt` do rclone por cima do destino.

**Retenção:** o robô não apaga backups antigos. Defina a política no destino (sugestão: 12 mensais e 5 anuais).

## Variáveis e segredos do robô

Ficam nos segredos do GitHub (Settings > Secrets and variables > Actions) ou num arquivo `/etc/backup-5s.env` protegido no servidor. O modelo está em `.env.example`.

| Variável | O que é |
| --- | --- |
| `BACKUP_DATABASE_URL` | Conexão do banco de origem. No Supabase, é o "Session pooler" da página Connect, usando o usuário postgres. |
| `BACKUP_RESTAURACAO_URL` | Servidor PostgreSQL **separado e descartável** para o teste. No GitHub Actions já vem pronto, num contêiner próprio. |
| `BACKUP_DESTINO_TIPO` / `BACKUP_DESTINO` | Destino (tabela acima) |
| `RCLONE_CONF` | Conteúdo do `rclone.conf`, se o destino for rclone |
| `SUPABASE_URL` / `SUPABASE_SERVICE_ROLE_KEY` | Para baixar as fotos do Supabase Storage (só no robô) |
| `BACKUP_FOTOS_ORIGEM` | `supabase` (padrão), `pasta` (servidor da empresa, com `BACKUP_FOTOS_PASTA`) ou `nenhuma` |
| `BACKUP_WEBHOOK_URL` | Aviso de falha (Teams "Incoming Webhook", Slack ou outro que aceite JSON `{text}`) |
| `BACKUP_AMBIENTE` | Nome do ambiente nos arquivos (`PRODUCAO`, `HOMOLOGACAO`...) |
| `BACKUP_INCLUIR_SENHAS` | `sim` inclui o hash bcrypt das senhas nas identidades. Use só para migrar para um provedor que importe bcrypt. |

**Avisos de falha chegam por três caminhos:**

- o webhook (Teams);
- o e-mail automático do GitHub quando o workflow falha;
- o aviso em vermelho em Admin > Backups.

## Histórico (tabela `historico_backups`)

Cada execução gera uma linha por arquivo e uma linha para o teste de restauração, agrupadas por `execucao_id`. Cada linha tem:

- data e hora de execução e de conclusão;
- tipo (`banco_dump`, `banco_sql`, `imagens_zip`, `identidades`, `teste_restauracao`);
- provedor de origem, ambiente, competência e versão;
- nome do arquivo, local no destino, tamanho e sha256;
- status (`em_andamento`, `concluido`, `falhou`);
- resultado da validação e mensagem de erro.

O banco não aceita "concluído" sem data de conclusão, nem "falhou" sem mensagem de erro.

Consulta em **Admin > Backups** (só o administrador geral):

- último backup;
- próximo backup;
- falhas do mês;
- último teste de restauração;
- histórico com filtro (concluídos, com falha);
- local de cada arquivo.

O histórico também fica no **manifesto** de cada backup, no destino. Assim ele continua disponível se o banco estiver fora do ar.

## Restauração (procedimento documentado)

> **Nunca restaure sobre o banco de produção.** Sempre num banco novo. O script recusa banco existente.

1. Baixe do destino a pasta do backup escolhido.
2. Confira os arquivos: `sha256sum` de cada um precisa bater com o `MANIFESTO_*.json`.
3. Restaure o banco num servidor PostgreSQL (versão igual ou superior à da origem):

   ```bash
   PGHOST=servidor PGUSER=postgres PGPASSWORD=... \
   bash scripts/backup/restaurar.sh BACKUP_AUDITORIAS_...dump auditorias_restaurado BACKUP_IDENTIDADES_...csv
   ```

   O script:
   - cria os papéis usados nas permissões;
   - cria os esquemas mínimos de login e armazenamento (`pre_restauracao.sql`);
   - carrega as identidades;
   - restaura tudo, parando no primeiro erro.
4. Restaure as fotos: descompacte o `.zip` e copie a pasta `fotos/` para o armazenamento, mantendo os caminhos.
5. Valide:
   - rode o teste funcional `psql -d auditorias_restaurado -f scripts/backup/teste_funcional.sql`, que precisa mostrar `FUNCIONAL_OK`;
   - siga o roteiro de TESTES.md.
6. Só então aponte o app para o banco restaurado (variáveis de ambiente) e publique.

## Testes deste mecanismo

`npm run testes-backup` (`testes/04_teste_backup.sh`) prova, a cada mudança:

- **Agendamento:** não executa antes da data, executa depois dela e respeita quando está desativado.
- **Falha no destino:**
  - erro registrado e nada concluído;
  - aviso enviado ao webhook;
  - nova tentativa liberada;
  - após 3 falhas, para;
  - o pedido manual libera de novo.
- **Execução completa:**
  - nomes corretos;
  - `.dump` legível e `.zip` íntegro;
  - todas as fotos no zip;
  - histórico completo com tamanho, sha256 e local;
  - restauração com registros idênticos;
  - banco temporário removido;
  - não repete no mesmo mês.
- **Restauração pelo `restaurar.sh`:** funciona e recusa banco existente.
- **Segurança:** recusa servidor de teste igual ao de produção.
- **Destino rclone:** envio e conferência.

O teste 21 do banco confere as permissões: só o administrador geral consulta e configura, e ninguém grava o histórico pelo app.
