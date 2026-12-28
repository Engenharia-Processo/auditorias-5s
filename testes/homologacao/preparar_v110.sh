#!/usr/bin/env bash
# Homologacao da v1.10: ambiente da v1.9 (com todas as migrations) + casos dos Padroes 5S e da liberacao da impressao.
set -euo pipefail
cd "$(dirname "$0")/../.."
bash testes/homologacao/preparar_v19.sh
psql -h /tmp -p 5435 -U postgres -d homolog -v ON_ERROR_STOP=1 -q -At -f testes/homologacao/dados_v110.sql
