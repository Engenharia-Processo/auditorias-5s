#!/usr/bin/env bash
# Sobe o ambiente de HOMOLOGACAO local do zero:
#   banco novo (migrations + seed + primeiro administrador, como no README),
#   replica do Supabase (gateway), build de producao do app apontando para ela.
set -euo pipefail
cd "$(dirname "$0")/../.."
H=${PGHOST:-/tmp}; PH=${PGPORT_HOMOLOG:-5435}
P="psql -h $H -p $PH -U postgres -v ON_ERROR_STOP=1 -q"
pkill -f testes/homologacao/gateway.mjs 2>/dev/null || true
pkill -f testes/homologacao/servidor_app.mjs 2>/dev/null || true
$P -c "drop database if exists homolog with (force)" 2>/dev/null
for r in dono anon authenticated service_role; do $P -c "drop role if exists $r" 2>/dev/null || true; done
$P -c "create database homolog"
sed -e 's/on database testes/on database homolog/' testes/00_shim_supabase.sql | $P -d homolog -f - > /dev/null
$P -d homolog -c "create extension if not exists pgcrypto with schema public" -c "alter table auth.users add column if not exists encrypted_password text" > /dev/null
for f in supabase/migrations/*.sql supabase/seed.sql; do
  saida=$(PGOPTIONS="-c role=dono" $P -d homolog -f "$f" 2>&1) || { echo "ERRO em $f"; echo "$saida"; exit 1; }
done
# Como no Supabase: a chave de servico (service_role) tem acesso total ao esquema public
$P -d homolog -c "grant usage on schema public, auth, storage to service_role; grant all on all tables in schema public to service_role; grant all on all sequences in schema public to service_role; grant execute on all functions in schema public to service_role; grant all on storage.objects to service_role" > /dev/null
# Primeiro administrador (README, passo 3): usuario edison.admin / senha inicial
$P -d homolog <<'SQL'
insert into auth.users (id, email, encrypted_password, created_at)
values ('11111111-1111-1111-1111-111111111111', 'edison.admin@login.hennings.com.br', crypt('Homologa2026', gen_salt('bf')), now());
set app.transferir_principal = 'sim';
insert into public.usuarios (id, nome, login, perfil, administrador_principal)
select id, 'Edison (Administrador)', 'edison.admin', 'admin', true from auth.users where email = 'edison.admin@login.hennings.com.br';
reset app.transferir_principal;
insert into public.auditores (nome, usuario_id) select nome, id from public.usuarios where login = 'edison.admin';
insert into public.auditores_unidades (auditor_id, unidade_id)
select a.id, u.id from public.auditores a cross join public.unidades u join public.usuarios us on us.id = a.usuario_id where us.login = 'edison.admin';
SQL
rm -rf /tmp/homologacao-storage /tmp/homologacao-emails.log
HOMOLOGACAO_DB="postgresql://postgres@/homolog?host=$H&port=$PH" nohup node testes/homologacao/gateway.mjs > /tmp/homologacao-gateway.log 2>&1 &
for i in $(seq 1 30); do curl -sf http://127.0.0.1:54321/saude > /dev/null && break; sleep 0.5; done
ANON=$(node -p "require('./testes/homologacao/.chaves.json').anon")
APP_AMBIENTE=${APP_AMBIENTE:-homologacao} BUILD_HOMOLOGACAO_LOCAL=sim DATABASE_URL=http://127.0.0.1:54321 DATABASE_PUBLIC_KEY="$ANON" node scripts/build.mjs
nohup node testes/homologacao/servidor_app.mjs dist > /tmp/homologacao-app.log 2>&1 &
sleep 1
curl -sf http://127.0.0.1:8080/index.html > /dev/null && echo "Homologacao pronta: app http://127.0.0.1:8080 | replica Supabase http://127.0.0.1:54321"
