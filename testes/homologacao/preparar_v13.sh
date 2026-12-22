#!/usr/bin/env bash
# Ambiente de homologacao da v1.3.0: banco limpo + dados de teste + app com a faixa de homologacao
set -euo pipefail
cd "$(dirname "$0")/../.."
APP_AMBIENTE=homologacao bash testes/homologacao/iniciar.sh | tail -1
PGOPTIONS="-c role=dono" psql -h ${PGHOST:-/tmp} -p ${PGPORT_HOMOLOG:-5435} -U postgres -v ON_ERROR_STOP=1 -q -d homolog -f testes/homologacao/dados_v13.sql > /dev/null
echo "Dados de teste da v1.3.0 carregados."
