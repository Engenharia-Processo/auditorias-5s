#!/usr/bin/env bash
# Homologacao da v1.5: ambiente da v1.4 + vinculo das auditorias oficiais ao cronograma.
set -euo pipefail
cd "$(dirname "$0")/../.."
bash testes/homologacao/preparar_v14.sh
psql -h /tmp -p 5435 -U postgres -d homolog -v ON_ERROR_STOP=1 -q -At -f testes/homologacao/dados_v15.sql
