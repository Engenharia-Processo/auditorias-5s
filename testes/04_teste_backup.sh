#!/usr/bin/env bash
# Teste do backup mensal automatico (roda depois de testes/rodar_testes.sh).
# Precisa de um SEGUNDO servidor PostgreSQL para a restauracao (ambiente separado):
#   PGPORT_RESTAURACAO (padrao 5434). Cobre: agendamento, execucao, arquivos,
#   historico, destino externo (pasta e rclone), validacao, restauracao separada,
#   falha + aviso + nova tentativa, limite de tentativas e pedido manual.
set -uo pipefail
cd "$(dirname "$0")/.."
H=${PGHOST:-/tmp}; PT=${PGPORT:-5433}; PR=${PGPORT_RESTAURACAO:-5434}
SQL="psql -h $H -p $PT -U postgres -d testes -At -v ON_ERROR_STOP=1"
TMP=$(mktemp -d); export AVISOS=$TMP/avisos.log PORTA=8799
node testes/mock_servicos.mjs > /dev/null & MOCK=$!; sleep 1
trap 'kill $MOCK 2>/dev/null; rm -rf "$TMP"' EXIT
export BACKUP_DATABASE_URL="postgresql://postgres@/testes?host=$H&port=$PT"
export BACKUP_RESTAURACAO_URL="postgresql://postgres@/postgres?host=$H&port=$PR"
export BACKUP_DESTINO_TIPO=pasta BACKUP_DESTINO=$TMP/destino BACKUP_AMBIENTE=teste
export SUPABASE_URL=http://127.0.0.1:$PORTA SUPABASE_SERVICE_ROLE_KEY=segredo BACKUP_WEBHOOK_URL=http://127.0.0.1:$PORTA/webhook
falhas=0
ok()  { echo "  OK    $1"; }
nok() { echo "  FALHA $1"; falhas=$((falhas+1)); }
conf() { [ "$1" = "$2" ] && ok "$3" || nok "$3 (esperado '$2', obtido '$1')"; }
ROBO="node scripts/backup/executar_backup.mjs"
$SQL -c "delete from historico_backups; update configuracao_backup set ativo = true, dia_do_mes = 1, hora = 0, max_tentativas = 3, solicitado_em = null" > /dev/null
DIA=$($SQL -c "select extract(day from now() at time zone 'America/Sao_Paulo')::int")

echo "1. Agendamento"
if [ "$DIA" -lt 28 ]; then
  $SQL -c "update configuracao_backup set dia_do_mes = 28, hora = 23" > /dev/null
  conf "$($ROBO --verificar 2>/dev/null | head -1)" "devido=false" "antes do dia programado nao executa"
  conf "$($SQL -c "select to_char(backup_proximo() at time zone 'America/Sao_Paulo', 'DD HH24')")" "28 23" "proximo backup = dia/hora configurados"
fi
$SQL -c "update configuracao_backup set dia_do_mes = 1, hora = 0" > /dev/null
conf "$($ROBO --verificar 2>/dev/null | head -1)" "devido=true" "depois do dia programado, sem backup no mes: executa"
$SQL -c "update configuracao_backup set ativo = false" > /dev/null
conf "$($ROBO --verificar 2>/dev/null | head -1)" "devido=false" "agendamento desativado nao executa"
$SQL -c "update configuracao_backup set ativo = true" > /dev/null

echo "2. Falha no destino: registra erro, nao conclui, avisa"
echo x > "$TMP/somente_leitura"   # um ARQUIVO no lugar da pasta: o destino fica inacessivel (vale ate para root)
BACKUP_DESTINO=$TMP/somente_leitura/x $ROBO > /dev/null 2>&1; conf "$?" "1" "robo sai com erro"
conf "$($SQL -c "select count(*) from historico_backups where status = 'falhou' and mensagem_erro is not null and tipo in ('banco_dump','banco_sql','imagens_zip')")" "3" "dump, sql e zip registrados como falhou, com a mensagem"
conf "$($SQL -c "select count(*) from historico_backups where status = 'concluido' and tipo <> 'teste_restauracao'")" "0" "nenhum arquivo marcado como concluido"
grep -q "FALHA no backup" "$AVISOS" && ok "aviso de falha enviado aos responsaveis (webhook)" || nok "aviso de falha nao enviado"
conf "$($ROBO --verificar 2>/dev/null | head -1)" "devido=true" "nova tentativa automatica liberada"

echo "3. Limite de tentativas e pedido manual"
BACKUP_DESTINO=$TMP/somente_leitura/x $ROBO > /dev/null 2>&1; BACKUP_DESTINO=$TMP/somente_leitura/x $ROBO > /dev/null 2>&1
conf "$($ROBO --verificar 2>/dev/null | head -1)" "devido=false" "apos 3 falhas para de tentar sozinho"
$SQL -c "update configuracao_backup set solicitado_em = now()" > /dev/null
conf "$($ROBO --verificar 2>/dev/null | head -1)" "devido=true" "pedido manual do administrador libera nova tentativa"

# v1.10: um padrao 5S com 2 versoes (foto antiga e foto atual) e uma etiqueta com original e imagem do modelo
$SQL -c "set session_replication_role = replica;
  insert into padroes_fotos (id, nome, categoria, imagens, versao) values ('aaaaaaaa-0000-4000-8000-000000000001', 'Sala', 'Ambiente', '[{\"caminho\": \"fotos/aaaaaaaa-0000-4000-8000-000000000001/v2/1.jpg\"}]', 2) on conflict do nothing;
  insert into padroes_versoes (tipo, padrao_id, versao, dados, motivo) values ('foto', 'aaaaaaaa-0000-4000-8000-000000000001', 1, '{\"imagens\": [{\"caminho\": \"fotos/aaaaaaaa-0000-4000-8000-000000000001/v1/1.jpg\"}]}', 'Cadastro') on conflict do nothing;
  insert into padroes_etiquetas (id, nome, categoria, largura_mm, altura_mm, orientacao, arquivo_caminho, arquivo_nome, arquivo_tipo, arquivo_tamanho, modelo, leitura)
    values ('bbbbbbbb-0000-4000-8000-000000000001', 'Etiqueta', 'Piso', 180, 30, 'retrato', 'etiquetas/bbbbbbbb-0000-4000-8000-000000000001/v1/original.xlsx', 'e.xlsx', 'xlsx', 10,
            '{\"elementos\": [{\"tipo\": \"texto\", \"id\": \"t1\"}], \"imagens\": [{\"id\": \"img1\", \"caminho\": \"etiquetas/bbbbbbbb-0000-4000-8000-000000000001/v1/img1.png\"}]}', '{\"status\": \"interpretado\"}') on conflict do nothing;" > /dev/null

echo "4. Execucao completa (destino em pasta / compartilhamento de rede)"
$ROBO > "$TMP/exec.log" 2>&1; conf "$?" "0" "robo conclui"
D=$(find "$TMP/destino" -name '*.dump' -printf '%h\n' | head -1)
for ext in dump sql; do ls "$D"/BACKUP_AUDITORIAS_TESTE_*_COMP-*_v*.$ext > /dev/null 2>&1 && ok "arquivo .$ext com sistema, ambiente, data, competencia e versao" || nok "arquivo .$ext ausente"; done
ls "$D"/BACKUP_IMAGENS_TESTE_*.zip > /dev/null 2>&1 && ok "arquivo .zip das fotografias" || nok "zip ausente"
pg_restore --list "$D"/*.dump > /dev/null 2>&1 && ok ".dump legivel pelo pg_restore" || nok ".dump ilegivel"
unzip -tq "$D"/BACKUP_IMAGENS_*.zip > /dev/null && ok ".zip integro" || nok ".zip corrompido"
conf "$(unzip -Z1 "$D"/BACKUP_IMAGENS_*.zip | grep -c '^fotos/.*\.jpg$')" "$($SQL -c 'select count(*) from imagens')" "todas as fotografias registradas estao no zip"
conf "$(unzip -Z1 "$D"/BACKUP_IMAGENS_*.zip | grep '^padroes/' | grep -v '/$' | sort | tr '\n' ' ')" "padroes/etiquetas/bbbbbbbb-0000-4000-8000-000000000001/v1/img1.png padroes/etiquetas/bbbbbbbb-0000-4000-8000-000000000001/v1/original.xlsx padroes/fotos/aaaaaaaa-0000-4000-8000-000000000001/v1/1.jpg padroes/fotos/aaaaaaaa-0000-4000-8000-000000000001/v2/1.jpg " "Padroes 5S: originais e imagens de todas as versoes no zip (v1.10)"
conf "$(unzip -p "$D"/BACKUP_IMAGENS_*.zip padroes_manifesto.csv | grep -c ',150000,')" "4" "manifesto dos Padroes 5S com tamanho e sha256"
conf "$($SQL -c "select count(*) from historico_backups h join (select execucao_id from historico_backups where status='concluido' and tipo='banco_dump' order by id desc limit 1) e using (execucao_id) where h.status='concluido'")" "5" "historico: dump, sql, zip, identidades e teste de restauracao concluidos"
conf "$($SQL -c "select count(*) from historico_backups where status='concluido' and tipo in ('banco_dump','banco_sql','imagens_zip') and sha256 is not null and tamanho_bytes > 0 and caminho like '$TMP/destino/%'")" "3" "historico com tamanho, sha256 e local de armazenamento"
$SQL -c "select resultado_validacao from historico_backups where tipo='teste_restauracao' and status='concluido'" | grep -q "registros identicos" && ok "restauracao em servidor separado com registros identicos" || nok "teste de restauracao sem confirmacao"
conf "$($SQL -c "select status_ultima_execucao || '/' || concluido_no_mes || '/' || atrasado from vw_backup_situacao")" "concluido/true/false" "situacao: ultimo concluido, mes ok, nao atrasado"
conf "$($ROBO --verificar 2>/dev/null | head -1)" "devido=false" "backup do mes concluido: nao repete"
conf "$(psql -h $H -p $PR -U postgres -Atc "select count(*) from pg_database where datname like 'restauracao_teste_%'")" "0" "banco temporario de restauracao removido"

echo "5. Restauracao manual (procedimento documentado) em servidor separado"
PGHOST=$H PGPORT=$PR PGUSER=postgres bash scripts/backup/restaurar.sh "$D"/BACKUP_AUDITORIAS_*.dump restaurado_manual "$D"/BACKUP_IDENTIDADES_*.csv > /dev/null 2>&1 && ok "restaurar.sh restaurou" || nok "restaurar.sh falhou"
conf "$(psql -h $H -p $PR -U postgres -d restaurado_manual -Atc 'select count(*) from auditorias')" "$($SQL -c 'select count(*) from auditorias where id in (select id from auditorias)')" "auditorias recuperadas"
PGHOST=$H PGPORT=$PR PGUSER=postgres bash scripts/backup/restaurar.sh "$D"/BACKUP_AUDITORIAS_*.dump restaurado_manual > /dev/null 2>&1 && nok "restaurou sobre banco existente" || ok "recusa restaurar sobre banco existente"
psql -h $H -p $PR -U postgres -qc "drop database restaurado_manual" > /dev/null

echo "6. Servidor de restauracao igual ao de producao e recusado"
$SQL -c "update configuracao_backup set solicitado_em = now()" > /dev/null
BACKUP_RESTAURACAO_URL="$BACKUP_DATABASE_URL" $ROBO > "$TMP/mesmo.log" 2>&1; conf "$?" "1" "robo recusa"
grep -q "SEPARADO" "$TMP/mesmo.log" && ok "mensagem: precisa de servidor separado" || nok "sem mensagem clara"

echo "7. Destino rclone (ex.: servidor da empresa via SFTP/SMB, SharePoint, nuvem)"
if command -v rclone > /dev/null; then
  $SQL -c "update configuracao_backup set solicitado_em = now()" > /dev/null
  RCLONE_CONFIG_EMPRESA_TYPE=local BACKUP_DESTINO_TIPO=rclone BACKUP_DESTINO="empresa:$TMP/rclone" $ROBO > "$TMP/rclone.log" 2>&1; conf "$?" "0" "backup enviado e conferido via rclone"
  conf "$(find "$TMP/rclone" -type f | wc -l | tr -d ' ')" "5" "5 arquivos no destino rclone"
else
  echo "  NAO TESTADO rclone nao instalado"
fi

echo
[ $falhas -eq 0 ] && echo "TESTE DE BACKUP OK" || { echo "TESTE DE BACKUP COM $falhas FALHA(S)"; exit 1; }
