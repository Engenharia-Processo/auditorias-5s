#!/usr/bin/env bash
# Roda migrations + seed + testes num Postgres local (porta 5433, socket /tmp).
set -euo pipefail
cd "$(dirname "$0")/.."
P="psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -v ON_ERROR_STOP=1 -q"
$P -U postgres -c "drop database if exists destino" -c "drop database if exists testes" -c "drop database if exists premiacoes" -c "drop database if exists acessos" -c "drop database if exists v15" -c "drop database if exists v16" -c "drop database if exists v17" -c "drop database if exists v18" -c "drop database if exists v19" -c "drop database if exists v110" -c "drop role if exists dono" \
   -c "drop role if exists anon" -c "drop role if exists authenticated" -c "drop role if exists service_role" 2>/dev/null || true
$P -U postgres -c "create database testes"
$P -U postgres -d testes -f testes/00_shim_supabase.sql
for f in supabase/migrations/*.sql supabase/seed.sql; do
  saida=$(PGOPTIONS="-c role=dono" $P -U postgres -d testes -f "$f" 2>&1) || { echo "ERRO ao aplicar $f:"; echo "$saida"; exit 1; }
  echo "$saida" | grep -v "no privileges could be revoked" | grep -v '^$' || true
done
PGOPTIONS="-c role=dono" $P -U postgres -d testes -f testes/01_testes_seguranca.sql

# Cenarios aleatorios + equivalencia entre o banco e as regras de referencia
$P -U postgres -d testes -At -f testes/02_cenarios_aleatorios.sql | tail -1
PGHOST=${PGHOST:-/tmp} PGPORT=${PGPORT:-5433} node testes/regras/equivalencia_banco.mjs

# Premiacoes (banco separado e limpo)
$P -U postgres -c "drop database if exists premiacoes" -c "create database premiacoes"
for f in testes/00_shim_supabase.sql; do $P -U postgres -d premiacoes -f "$f" >/dev/null 2>&1 || psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -q -U postgres -d premiacoes -f "$f" >/dev/null 2>&1 || true; done
for f in supabase/migrations/*.sql supabase/seed.sql; do
  PGOPTIONS="-c role=dono" $P -U postgres -d premiacoes -f "$f" >/dev/null 2>&1 || { echo "ERRO ao aplicar $f (premiacoes)"; exit 1; }
done
PGOPTIONS="-c role=dono" $P -U postgres -d premiacoes -f testes/05_testes_premiacoes.sql | grep -E '^[0-9]\.|OK|PASSARAM|FALHA'
PGOPTIONS="-c role=dono" $P -U postgres -d premiacoes -f testes/06_testes_acesso_auditor.sql | grep -E '^[0-9]+\.|OK|PASSARAM|FALHA'

# Usuarios, autenticacao e permissoes individuais (banco separado e limpo)
$P -U postgres -c "drop database if exists acessos" -c "create database acessos"
psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -q -U postgres -d acessos -f testes/00_shim_supabase.sql >/dev/null 2>&1 || true
for f in supabase/migrations/*.sql supabase/seed.sql; do
  PGOPTIONS="-c role=dono" $P -U postgres -d acessos -f "$f" >/dev/null 2>&1 || { echo "ERRO ao aplicar $f (acessos)"; exit 1; }
done
PGOPTIONS="-c role=dono" $P -U postgres -d acessos -f testes/07_testes_permissoes.sql | grep -E '^[0-9]+\.|OK|PASSARAM|FALHA'

# v1.5: autoauditoria publica, consolidacao e ajuste de nota (banco separado e limpo)
$P -U postgres -c "drop database if exists v15" -c "create database v15"
psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -q -U postgres -d v15 -f testes/00_shim_supabase.sql >/dev/null 2>&1 || true
for f in $(ls supabase/migrations/*.sql | grep -v 20261222000015) supabase/seed.sql; do
  PGOPTIONS="-c role=dono" $P -U postgres -d v15 -f "$f" >/dev/null 2>&1 || { echo "ERRO ao aplicar $f (v15)"; exit 1; }
done
PGOPTIONS="-c role=dono" $P -U postgres -d v15 -f testes/08_testes_autoauditoria.sql | grep -E '^[0-9]+\.|OK|PASSARAM|FALHA'

# v1.6: fotos na autoauditoria publica e recalculo automatico das premiacoes
$P -U postgres -c "drop database if exists v16" -c "create database v16"
psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -q -U postgres -d v16 -f testes/00_shim_supabase.sql >/dev/null 2>&1 || true
for f in $(ls supabase/migrations/*.sql | grep -v 20261222000015) supabase/seed.sql; do
  PGOPTIONS="-c role=dono" $P -U postgres -d v16 -f "$f" >/dev/null 2>&1 || { echo "ERRO ao aplicar $f (v16)"; exit 1; }
done
PGOPTIONS="-c role=dono" $P -U postgres -d v16 -f testes/09_testes_fotos_recalculo.sql | grep -E '^[0-9]+\.|OK|PASSARAM|FALHA'

# v1.7: correcao de respostas com recalculo, permissoes de conferencia e autoauditoria
$P -U postgres -c "drop database if exists v17" -c "create database v17"
psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -q -U postgres -d v17 -f testes/00_shim_supabase.sql >/dev/null 2>&1 || true
for f in supabase/migrations/*.sql supabase/seed.sql; do
  PGOPTIONS="-c role=dono" $P -U postgres -d v17 -f "$f" >/dev/null 2>&1 || { echo "ERRO ao aplicar $f (v17)"; exit 1; }
done
PGOPTIONS="-c role=dono" $P -U postgres -d v17 -f testes/10_testes_correcao_respostas.sql | grep -E '^[0-9]+\.|OK|PASSARAM|FALHA'

# v1.8: compartilhamento do aplicativo
$P -U postgres -c "drop database if exists v18" -c "create database v18"
psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -q -U postgres -d v18 -f testes/00_shim_supabase.sql >/dev/null 2>&1 || true
for f in supabase/migrations/*.sql supabase/seed.sql; do
  PGOPTIONS="-c role=dono" $P -U postgres -d v18 -f "$f" >/dev/null 2>&1 || { echo "ERRO ao aplicar $f (v18)"; exit 1; }
done
PGOPTIONS="-c role=dono" $P -U postgres -d v18 -f testes/11_testes_compartilhamento.sql | grep -E '^[0-9]+\.|OK|PASSARAM|FALHA'

# v1.9: configuracao dos indicadores
$P -U postgres -c "drop database if exists v19" -c "create database v19"
psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -q -U postgres -d v19 -f testes/00_shim_supabase.sql >/dev/null 2>&1 || true
for f in supabase/migrations/*.sql supabase/seed.sql; do
  PGOPTIONS="-c role=dono" $P -U postgres -d v19 -f "$f" >/dev/null 2>&1 || { echo "ERRO ao aplicar $f (v19)"; exit 1; }
done
PGOPTIONS="-c role=dono" $P -U postgres -d v19 -f testes/12_testes_indicadores.sql | grep -E '^[0-9]+\.|OK|PASSARAM|FALHA'

# v1.10: Padroes 5S, documento da auditoria e liberacao da impressao
$P -U postgres -c "drop database if exists v110" -c "create database v110"
psql -h ${PGHOST:-/tmp} -p ${PGPORT:-5433} -q -U postgres -d v110 -f testes/00_shim_supabase.sql >/dev/null 2>&1 || true
for f in supabase/migrations/*.sql supabase/seed.sql; do
  PGOPTIONS="-c role=dono" $P -U postgres -d v110 -f "$f" >/dev/null 2>&1 || { echo "ERRO ao aplicar $f (v110)"; exit 1; }
done
PGOPTIONS="-c role=dono" $P -U postgres -d v110 -f testes/13_testes_padroes.sql | grep -E '^[0-9]+\.|OK|PASSARAM|FALHA'
