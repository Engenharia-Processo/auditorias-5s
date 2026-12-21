#!/usr/bin/env bash
# =====================================================================
# EXPORTACAO COMPLETA (backup e origem da migracao)
# Uso: ORIGEM="postgresql://..." bash scripts/migracao/exportar.sh pasta_destino [--com-senhas]
#
# Gera em pasta_destino/:
#   estrutura.sql           estrutura do esquema public (referencia)
#   dados/<tabela>.csv      dados com os identificadores originais
#   manifesto.json          linhas e checksum de cada tabela (para validar)
#   usuarios_login.csv      identidades do login (id, e-mail, datas), sem senha
#   usuarios_senhas.csv     SO com --com-senhas: hashes bcrypt (guardar com sigilo!)
#   fotos_inventario.csv    lista de fotos do armazenamento (caminho e tamanho)
# As fotos em si: node scripts/migracao/exportar_fotos.mjs pasta_destino
# A conexao vem da variavel ORIGEM (nunca escreva credenciais no script).
# =====================================================================
source "$(dirname "$0")/comum.sh"
: "${ORIGEM:?Defina ORIGEM com a conexao do banco de origem (postgresql://...)}"
DEST="${1:?Informe a pasta de destino}"
mkdir -p "$DEST/dados"

echo "1/4 Estrutura"
pg_dump "$ORIGEM" --schema-only --schema=public --no-owner --no-privileges > "$DEST/estrutura.sql"

echo "2/4 Dados e assinaturas"
{
  echo '{'
  echo "  \"gerado_em\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\","
  echo "  \"versao_app\": \"$(node -p "require('$PASTA_SCRIPTS/../../package.json').version" 2>/dev/null || echo '?')\","
  echo '  "tabelas": {'
} > "$DEST/manifesto.json"
primeira=1
while IFS='|' read -r tabela chave tipo; do
  cols=$(colunas "$ORIGEM" "$tabela")
  PGOPTIONS="-c timezone=UTC -c datestyle=ISO,YMD -c extra_float_digits=3" psql "$ORIGEM" -v ON_ERROR_STOP=1 -q \
    -c "\\copy (select $cols from public.$tabela order by $chave) to '$DEST/dados/$tabela.csv' with (format csv, header true)"
  IFS='|' read -r linhas soma <<< "$(assinatura "$ORIGEM" "$tabela" "$chave" "$cols")"
  [ $primeira -eq 1 ] || echo ',' >> "$DEST/manifesto.json"
  primeira=0
  printf '    "%s": { "linhas": %s, "checksum": "%s", "chave": "%s", "colunas": "%s" }' "$tabela" "$linhas" "$soma" "$chave" "$cols" >> "$DEST/manifesto.json"
  printf '   %-24s %8s linhas\n' "$tabela" "$linhas"
done <<< "$TABELAS"
printf '\n  }\n}\n' >> "$DEST/manifesto.json"

echo "3/4 Identidades do login"
if psql "$ORIGEM" -At -c "select to_regclass('auth.users') is not null" | grep -q t; then
  psql "$ORIGEM" -v ON_ERROR_STOP=1 -q -c "\\copy (select id, email, created_at, last_sign_in_at from auth.users order by id) to '$DEST/usuarios_login.csv' with (format csv, header true)"
  if [ "${2:-}" = "--com-senhas" ]; then
    psql "$ORIGEM" -v ON_ERROR_STOP=1 -q -c "\\copy (select id, email, encrypted_password from auth.users order by id) to '$DEST/usuarios_senhas.csv' with (format csv, header true)"
    chmod 600 "$DEST/usuarios_senhas.csv"
    echo "   ATENCAO: usuarios_senhas.csv contem hashes de senha. Guarde com sigilo e apague apos a migracao."
  fi
else
  echo "   (provedor sem auth.users: exporte as identidades pelo servico de autenticacao)"
fi

echo "4/4 Inventario das fotos"
if psql "$ORIGEM" -At -c "select to_regclass('storage.objects') is not null" | grep -q t; then
  psql "$ORIGEM" -v ON_ERROR_STOP=1 -q -c "\\copy (select name as caminho, (metadata->>'size')::bigint as tamanho from storage.objects where bucket_id = 'fotos' order by name) to '$DEST/fotos_inventario.csv' with (format csv, header true)"
else
  psql "$ORIGEM" -v ON_ERROR_STOP=1 -q -c "\\copy (select caminho, tamanho_bytes as tamanho from public.imagens order by caminho) to '$DEST/fotos_inventario.csv' with (format csv, header true)"
fi
echo "Exportacao concluida em $DEST"
