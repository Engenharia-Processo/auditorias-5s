#!/usr/bin/env bash
# Teste de ida e volta da migracao: exporta o banco de testes, cria um banco
# novo do zero (estrutura pelas migrations), importa e valida tudo.
# Roda depois de testes/rodar_testes.sh. Simula a troca de provedor/servidor.
set -euo pipefail
cd "$(dirname "$0")/.."
H=${PGHOST:-/tmp}; PT=${PGPORT:-5433}
export ORIGEM="postgresql://postgres@/testes?host=$H&port=$PT"
export DESTINO="postgresql://postgres@/destino?host=$H&port=$PT"
P="psql -h $H -p $PT -U postgres -v ON_ERROR_STOP=1 -q"
EXP=$(mktemp -d)

echo "== Exportando origem"
bash scripts/migracao/exportar.sh "$EXP" > /dev/null

echo "== Criando destino vazio (estrutura pelas migrations, sem dados)"
$P -c "drop database if exists destino" -c "create database destino"
sed -e '/^create role/d' -e '/^grant anon, authenticated to dono/d' -e 's/on database testes/on database destino/' testes/00_shim_supabase.sql | $P -d destino -f - > /dev/null
for f in supabase/migrations/*.sql; do
  saida=$(PGOPTIONS="-c role=dono" $P -d destino -f "$f" 2>&1) || { echo "ERRO ao aplicar $f:"; echo "$saida"; exit 1; }
done

echo "== Identidades do login e fotos no novo provedor (simulado)"
$P -d destino -c "\\copy auth.users (id, email, created_at, last_sign_in_at) from '$EXP/usuarios_login.csv' with (format csv, header true)"
$P -d destino -c "create temp table inv (caminho text, tamanho bigint)" \
  -c "\\copy inv from '$EXP/fotos_inventario.csv' with (format csv, header true)" \
  -c "insert into storage.objects (bucket_id, name, metadata) select 'fotos', caminho, jsonb_build_object('size', tamanho) from inv"

echo "== Importando"
bash scripts/migracao/importar.sh "$EXP" > /dev/null

echo "== Segunda importacao sem --substituir deve ser recusada"
if bash scripts/migracao/importar.sh "$EXP" > /dev/null 2>&1; then echo "FALHA: importou sobre dados existentes"; exit 1; fi

echo "== Validando"
node scripts/migracao/validar_migracao.mjs "$EXP"

echo "== Regras continuam funcionando no destino (recalculo bate com o importado)"
PGDATABASE=destino node testes/regras/equivalencia_banco.mjs
rm -rf "$EXP"
echo "TESTE DE MIGRACAO OK"
