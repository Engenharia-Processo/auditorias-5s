# Alternativa para servidor WINDOWS (Agendador de Tarefas), a cada hora:
#   schtasks /Create /TN "Backup 5S" /SC HOURLY /MO 1 /ST 00:07 /RU SYSTEM `
#     /TR "powershell -NoProfile -ExecutionPolicy Bypass -File C:\auditorias-5s\scripts\backup\servidor\backup-5s.ps1"
# Requisitos: Node 20+, PostgreSQL client (pg_dump/pg_restore/psql) na versao do servidor, 7-Zip ou zip, rclone (se usar).
# As variaveis (BACKUP_DATABASE_URL, BACKUP_DESTINO=\\servidor\backups\5s, ...) ficam nas
# variaveis de ambiente da conta que executa a tarefa, nunca neste arquivo.
Set-Location "C:\auditorias-5s"
node scripts\backup\executar_backup.mjs *>> "C:\auditorias-5s\logs\backup-5s.log"
exit $LASTEXITCODE
