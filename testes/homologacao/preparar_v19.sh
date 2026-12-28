#!/usr/bin/env bash
# Homologacao da v1.9: ambiente da v1.7 (com todas as migrations) + casos do cumprimento por auditor.
set -euo pipefail
cd "$(dirname "$0")/../.."
bash testes/homologacao/preparar_v17.sh
psql -h /tmp -p 5435 -U postgres -d homolog -v ON_ERROR_STOP=1 -q -At -f testes/homologacao/dados_v19.sql
