#!/usr/bin/env bash
# =====================================================================
# RESTAURAR um backup .dump num banco NOVO (nunca sobre a producao)
# Uso: bash scripts/backup/restaurar.sh ARQUIVO.dump NOME_DO_BANCO_NOVO [BACKUP_IDENTIDADES_....csv]
# Conexao pelo padrao do PostgreSQL: PGHOST, PGPORT, PGUSER, PGPASSWORD.
# Depois: descompacte o .zip de imagens no armazenamento (mesmos caminhos)
# e rode a validacao (docs/BACKUP.md).
# =====================================================================
set -euo pipefail
DUMP="${1:?Informe o arquivo .dump}"; BANCO="${2:?Informe o nome do banco NOVO}"
AQUI="$(cd "$(dirname "$0")" && pwd)"
if psql -d postgres -Atc "select 1 from pg_database where datname = '$BANCO'" | grep -q 1; then
  echo "O banco $BANCO ja existe. Use um nome novo: a restauracao nunca e feita sobre um banco existente."; exit 1
fi
pg_restore --list "$DUMP" > /dev/null   # arquivo legivel?
# papeis citados nas permissoes precisam existir (criados sem login)
for papel in $(pg_restore --section=pre-data --section=post-data -f - "$DUMP" | grep -E '^(GRANT|REVOKE)' | sed -E 's/.* (TO|FROM) ([^;]+);.*/\2/' | tr ',' '\n' | tr -d ' "' | sort -u | grep -vi '^public$'); do
  psql -d postgres -q -c "do \$\$ begin if not exists (select 1 from pg_roles where rolname = '$papel') then create role \"$papel\" nologin; end if; end \$\$"
done
createdb "$BANCO"
psql -d "$BANCO" -q -v ON_ERROR_STOP=1 -f "$AQUI/pre_restauracao.sql"
if [ -n "${3:-}" ]; then   # identidades do login (usuarios.id referencia a identidade)
  psql -d "$BANCO" -q -v ON_ERROR_STOP=1 -c "\\copy auth.users ($(head -1 "$3")) from '$3' with (format csv, header true)"
fi
LISTA=$(mktemp)
pg_restore --list "$DUMP" | grep -v ' SCHEMA - public ' | grep -v ' COMMENT - SCHEMA public ' > "$LISTA"
pg_restore --no-owner --exit-on-error -L "$LISTA" -d "$BANCO" "$DUMP"
rm -f "$LISTA"
echo "Restaurado em $BANCO. Tabelas:"
psql -d "$BANCO" -At -c "select relname || ': ' || n_live_tup from pg_stat_user_tables where schemaname = 'public' order by 1" | head -30
