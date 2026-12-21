# Funcoes compartilhadas dos scripts de migracao (nao rodar direto).
set -euo pipefail
PASTA_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TABELAS=$(grep -v '^#' "$PASTA_SCRIPTS/tabelas.txt" | grep -v '^\s*$')

# Colunas exportaveis (sem colunas geradas pelo banco), na ordem da tabela
colunas() { # $1 conexao, $2 tabela
  psql "$1" -At -v ON_ERROR_STOP=1 -c "select string_agg(quote_ident(column_name), ', ' order by ordinal_position)
    from information_schema.columns where table_schema = 'public' and table_name = '$2' and is_generated = 'NEVER'"
}

# Quantidade de linhas e checksum (md5 de todas as linhas em ordem de chave, em UTC)
assinatura() { # $1 conexao, $2 tabela, $3 chave, $4 colunas
  PGOPTIONS="-c timezone=UTC -c datestyle=ISO,YMD -c extra_float_digits=3" psql "$1" -At -v ON_ERROR_STOP=1 -F '|' -c \
    "select count(*), coalesce(md5(string_agg(row($4)::text, E'\n' order by $3)), 'vazia') from public.$2"
}
