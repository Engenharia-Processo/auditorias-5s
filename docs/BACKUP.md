# 14. Backup e restauração

O backup usa os mesmos scripts da migração. Assim, todo backup é também um pacote de migração testado.

## O que entra no backup

| Arquivo | Conteúdo |
| --- | --- |
| `estrutura.sql` | Estrutura do esquema `public` no momento do backup |
| `dados/*.csv` | Todas as 17 tabelas, com ids originais |
| `manifesto.json` | Linhas e checksum de cada tabela, data e versão do app |
| `usuarios_login.csv` | Identidades do login (id, e-mail, datas), sem senha |
| `fotos_inventario.csv` | Lista das fotos com tamanho |
| `fotos/` e `fotos_checksums.csv` | As fotos, se você rodar `exportar_fotos.mjs` |

## Rotina recomendada

| Quando | O quê | Onde guardar |
| --- | --- | --- |
| Diário (automático) | Backup do próprio provedor. No Supabase, plano Pro tem backup diário com 7 dias. | Provedor |
| Semanal | `exportar.sh` + `exportar_fotos.mjs` (as fotos já baixadas são puladas) | SharePoint ou OneDrive da empresa, pasta restrita |
| Antes de toda mudança de estrutura ou migração | `exportar.sh` completo | Idem, com o nome da versão |
| Mensal, após o fechamento do mês | `exportar.sh` completo | Idem, guardar por 5 anos |

```bash
DATA=$(date +%Y-%m-%d)
ORIGEM="postgresql://..." bash scripts/migracao/exportar.sh "backup_$DATA"
SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... node scripts/migracao/exportar_fotos.mjs "backup_$DATA"
```

> As conexões e chaves vêm de variáveis de ambiente do computador que faz o backup. Nunca as grave em arquivo dentro do projeto.

## Restauração

1. **Ambiente:** restaure num banco **novo ou de testes** primeiro, nunca direto em produção. Crie a estrutura rodando as migrations.
2. **Dados:** `DESTINO=... bash scripts/migracao/importar.sh backup_AAAA-MM-DD`. Em banco que já tem dados, use `--substituir`, só depois de um backup do estado atual.
3. **Fotos:** copie `backup_.../fotos/` para o armazenamento, mantendo os caminhos.
4. **Conferência:** `DESTINO=... node scripts/migracao/validar_migracao.mjs backup_AAAA-MM-DD` precisa terminar em **MIGRACAO VALIDADA**.
5. **Testes manuais:** siga o roteiro de TESTES.md.
6. **Produção:** só então aponte o app para o banco restaurado.

## Testar o backup

Um backup só vale se restaurar. Uma vez por trimestre:

1. restaure o último backup semanal num banco de testes;
2. rode o validador;
3. registre o resultado no CHANGELOG.

O teste automático `testes/03_teste_migracao.sh` já faz isso a cada mudança no código, com os dados de teste.
