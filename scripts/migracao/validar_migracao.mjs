// =====================================================================
// VALIDACAO POS-MIGRACAO (ou pos-restauracao de backup)
// Uso: DESTINO="postgresql://..." node scripts/migracao/validar_migracao.mjs pasta_exportada
// Confere no destino:
//   1. linhas e checksum de cada tabela = manifesto da origem
//   2. integridade referencial: nenhum registro orfao em nenhuma chave estrangeira
//   3. fotos: toda imagem registrada tem arquivo (pasta exportada ou inventario)
//   4. contadores de id a frente do maior id
// Sai com codigo 1 se houver qualquer diferenca.
// =====================================================================
import { execFileSync } from 'node:child_process';
import { readFileSync, existsSync, statSync } from 'node:fs';
import { join } from 'node:path';

const destino = process.env.DESTINO;
const pasta = process.argv[2];
if (!destino || !pasta) { console.error('Uso: DESTINO="postgresql://..." node validar_migracao.mjs pasta_exportada'); process.exit(2); }
const manifesto = JSON.parse(readFileSync(join(pasta, 'manifesto.json'), 'utf8'));

const psql = (q) => execFileSync('psql', [destino, '-At', '-F', '|', '-v', 'ON_ERROR_STOP=1', '-c', q], {
  encoding: 'utf8', env: { ...process.env, PGOPTIONS: '-c timezone=UTC -c datestyle=ISO,YMD -c extra_float_digits=3' },
}).trim();

const falhas = [];
const ok = (m) => console.log(`  OK  ${m}`);

console.log('1. Linhas e checksums');
for (const [tabela, m] of Object.entries(manifesto.tabelas)) {
  const [linhas, soma] = psql(`select count(*), coalesce(md5(string_agg(row(${m.colunas})::text, E'\\n' order by ${m.chave})), 'vazia') from public.${tabela}`).split('|');
  if (Number(linhas) !== m.linhas || soma !== m.checksum) falhas.push(`${tabela}: origem ${m.linhas} linhas/${m.checksum}, destino ${linhas}/${soma}`);
  else ok(`${tabela.padEnd(24)} ${String(linhas).padStart(7)} linhas, conteudo identico`);
}

console.log('2. Integridade referencial');
const fks = psql(`select c.conrelid::regclass::text, c.confrelid::regclass::text,
    (select string_agg(quote_ident(a.attname), ',' order by k.i) from unnest(c.conkey) with ordinality k(n, i) join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.n),
    (select string_agg(quote_ident(a.attname), ',' order by k.i) from unnest(c.confkey) with ordinality k(n, i) join pg_attribute a on a.attrelid = c.confrelid and a.attnum = k.n)
  from pg_constraint c where c.contype = 'f' and c.connamespace = 'public'::regnamespace order by 1`).split('\n').filter(Boolean);
let orfaosTotal = 0;
for (const linha of fks) {
  const [filho, pai, cf, cp] = linha.split('|');
  const colsF = cf.split(','); const colsP = cp.split(',');
  const naoNulo = colsF.map((c) => `f.${c} is not null`).join(' and ');
  const liga = colsF.map((c, i) => `p.${colsP[i]} = f.${c}`).join(' and ');
  const n = Number(psql(`select count(*) from ${filho} f where ${naoNulo} and not exists (select 1 from ${pai} p where ${liga})`));
  orfaosTotal += n;
  if (n) falhas.push(`${n} registro(s) de ${filho}(${cf}) sem correspondente em ${pai}(${cp})`);
}
if (!orfaosTotal) ok(`${fks.length} chaves estrangeiras sem registros orfaos`);

console.log('3. Fotos');
const caminhos = psql('select caminho || \'|\' || coalesce(tamanho_bytes::text, \'\') from public.imagens order by caminho').split('\n').filter(Boolean)
  .map((l) => { const [c, t] = l.split('|'); return { caminho: c, tamanho: t ? Number(t) : null }; });
const pastaFotos = join(pasta, 'fotos');
if (existsSync(pastaFotos)) {
  let faltam = 0; let tamanhoDiferente = 0;
  for (const im of caminhos) {
    const arq = join(pastaFotos, im.caminho);
    if (!existsSync(arq)) faltam++;
    else if (im.tamanho !== null && statSync(arq).size !== im.tamanho) tamanhoDiferente++;
  }
  if (faltam) falhas.push(`${faltam} foto(s) registradas sem arquivo em ${pastaFotos}`);
  if (tamanhoDiferente) falhas.push(`${tamanhoDiferente} foto(s) com tamanho diferente do registrado`);
  if (!faltam && !tamanhoDiferente) ok(`${caminhos.length} fotos registradas, todas com arquivo e tamanho conferido`);
} else if (existsSync(join(pasta, 'fotos_inventario.csv'))) {
  const inv = new Set(readFileSync(join(pasta, 'fotos_inventario.csv'), 'utf8').split('\n').slice(1).filter(Boolean)
    .map((l) => l.split(',')[0].replace(/^"|"$/g, '')));
  const faltam = caminhos.filter((im) => !inv.has(im.caminho)).length;
  if (faltam) falhas.push(`${faltam} foto(s) registradas fora do inventario do armazenamento`);
  else ok(`${caminhos.length} fotos registradas presentes no inventario (baixe os arquivos com exportar_fotos.mjs)`);
}

console.log('4. Contadores de id');
const ids = psql(`select c.table_name || '|' || c.column_name || '|' || pg_get_serial_sequence('public.' || c.table_name, c.column_name)
  from information_schema.columns c where c.table_schema = 'public' and c.is_identity = 'YES'`).split('\n').filter(Boolean);
let contadoresOk = true;
for (const l of ids) {
  const [t, c, seq] = l.split('|');
  // proximo valor que o banco vai gerar precisa ser maior que o maior id existente
  const r = psql(`select (select case when is_called then last_value + 1 else last_value end from ${seq}) > coalesce((select max(${c}) from public.${t}), 0)`);
  if (r !== 't') { contadoresOk = false; falhas.push(`contador de ${t}.${c} atras do maior valor`); }
}
if (contadoresOk) ok(`${ids.length} contadores de id a frente dos dados`);

if (falhas.length) {
  console.error('\nMIGRACAO COM DIFERENCAS:\n - ' + falhas.join('\n - '));
  process.exit(1);
}
console.log('\nMIGRACAO VALIDADA: dados, relacionamentos e fotos preservados.');
