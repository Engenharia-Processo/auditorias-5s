#!/usr/bin/env bash
# Ambiente de homologacao da v1.4.0: banco limpo + dados de teste (v1.3 + analistas v1.4) + app com a faixa de homologacao
set -euo pipefail
cd "$(dirname "$0")/../.."
APP_AMBIENTE=homologacao bash testes/homologacao/iniciar.sh | tail -1
for f in dados_v13 dados_v14; do
  PGOPTIONS="-c role=dono" psql -h ${PGHOST:-/tmp} -p ${PGPORT_HOMOLOG:-5435} -U postgres -v ON_ERROR_STOP=1 -q -d homolog -f testes/homologacao/$f.sql > /dev/null
done
echo "Dados de teste da v1.4.0 carregados."
