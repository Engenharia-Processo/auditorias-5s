#!/usr/bin/env bash
# =====================================================================
# IMPORTACAO NO NOVO BANCO (restauracao de backup ou migracao)
# Uso: DESTINO="postgresql://..." bash scripts/migracao/importar.sh pasta_exportada [--substituir]
#
# Pre-requisito: estrutura criada no destino (migrations + modulo de
# compatibilidade do novo provedor). Ver docs/MIGRACAO.md.
# - Mantem os identificadores originais (ids, numeros de auditoria, uuids)
# - Desliga gatilhos durante a carga: notas, penalizacoes e historico
#   entram exatamente como estavam (nada e recalculado)
# - Ajusta os contadores de id para continuar depois do maior id
# - Tudo numa transacao: se algo falhar, nada fica pela metade
# - Sem --substituir, recusa se o destino ja tiver dados
# =====================================================================
source "$(dirname "$0")/comum.sh"
: "${DESTINO:?Defina DESTINO com a conexao do banco de destino (postgresql://...)}"
ORIG="${1:?Informe a pasta exportada}"
[ -f "$ORIG/manifesto.json" ] || { echo "manifesto.json nao encontrado em $ORIG"; exit 1; }

ocupadas=""
while IFS='|' read -r tabela chave tipo; do
  [ "${tipo:-}" = "semeada" ] && continue   # linha padrao da migration: substituida abaixo
  n=$(psql "$DESTINO" -At -c "select count(*) from public.$tabela")
  [ "$n" = "0" ] || ocupadas="$ocupadas $tabela($n)"
done <<< "$TABELAS"
if [ -n "$ocupadas" ] && [ "${2:-}" != "--substituir" ]; then
  echo "O destino ja tem dados em:$ocupadas"
  echo "Use --substituir para apagar e recarregar (faca backup antes)."
  exit 1
fi

SQL=$(mktemp)
{
  echo "\\set ON_ERROR_STOP on"
  echo "begin;"
  echo "set local session_replication_role = replica;"
  echo "set local timezone = 'UTC';"
  if [ -n "$ocupadas" ]; then
    echo "truncate $(echo "$TABELAS" | cut -d'|' -f1 | sed 's/^/public./' | paste -sd, -) cascade;"
  fi
  while IFS='|' read -r tabela chave tipo; do
    cols=$(node -e "const m=require('$(realpath "$ORIG")/manifesto.json');process.stdout.write(m.tabelas['$tabela'].colunas)")
    [ "${tipo:-}" = "semeada" ] && echo "delete from public.$tabela;"
    echo "create temp table _carga_$tabela as select $cols from public.$tabela with no data;"
    echo "\\copy _carga_$tabela from '$(realpath "$ORIG")/dados/$tabela.csv' with (format csv, header true)"
    echo "insert into public.$tabela ($cols) overriding system value select $cols from _carga_$tabela;"
  done <<< "$TABELAS"
  # contadores de identidade continuam do maior valor importado
  cat <<'SQLFIM'
do $$
declare r record;
begin
  for r in select c.table_name, c.column_name from information_schema.columns c
           where c.table_schema = 'public' and c.is_identity = 'YES' loop
    execute format('select setval(pg_get_serial_sequence(%L, %L), coalesce((select max(%I) from public.%I), 0) + 1, false)',
                   'public.' || r.table_name, r.column_name, r.column_name, r.table_name);
  end loop;
end $$;
commit;
SQLFIM
} > "$SQL"
psql "$DESTINO" -q -f "$SQL"
rm -f "$SQL"
echo "Importacao concluida. Agora rode: DESTINO=... node scripts/migracao/validar_migracao.mjs $ORIG"
