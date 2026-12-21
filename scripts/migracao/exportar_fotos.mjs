// =====================================================================
// EXPORTACAO DAS FOTOS (arquivos) do Supabase Storage para uma pasta local
// Uso (rodar num computador da equipe, NUNCA no navegador):
//   SUPABASE_URL=https://xxx.supabase.co SUPABASE_SERVICE_ROLE_KEY=... \
//   node scripts/migracao/exportar_fotos.mjs pasta_exportada [bucket]
// Le pasta_exportada/fotos_inventario.csv (gerado por exportar.sh), baixa
// cada arquivo para pasta_exportada/fotos/<mesmo caminho>, confere o
// tamanho e grava fotos_checksums.csv (sha256). Pode ser rodado de novo:
// arquivos ja baixados com o tamanho certo sao pulados.
// A chave service_role e secreta: use so por variavel de ambiente local.
// =====================================================================
import { readFileSync, writeFileSync, mkdirSync, existsSync, statSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { dirname, join } from 'node:path';

const pasta = process.argv[2];
const bucket = process.argv[3] || 'fotos';
const url = process.env.SUPABASE_URL;
const chave = process.env.SUPABASE_SERVICE_ROLE_KEY;
if (!pasta || !url || !chave) {
  console.error('Uso: SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... node exportar_fotos.mjs pasta_exportada [bucket]');
  process.exit(2);
}

const linhas = readFileSync(join(pasta, 'fotos_inventario.csv'), 'utf8').split('\n').slice(1).filter(Boolean);
const itens = linhas.map((l) => {
  const i = l.lastIndexOf(',');
  return { caminho: l.slice(0, i).replace(/^"|"$/g, ''), tamanho: Number(l.slice(i + 1)) || null };
});

const checksums = [];
let baixadas = 0; let puladas = 0; const falhas = [];

async function baixar(it) {
  const destino = join(pasta, 'fotos', it.caminho);
  if (existsSync(destino) && (it.tamanho === null || statSync(destino).size === it.tamanho)) {
    puladas++;
    checksums.push([it.caminho, createHash('sha256').update(readFileSync(destino)).digest('hex')]);
    return;
  }
  const caminhoUrl = it.caminho.split('/').map(encodeURIComponent).join('/');
  for (let tentativa = 1; tentativa <= 3; tentativa++) {
    try {
      const r = await fetch(`${url}/storage/v1/object/${bucket}/${caminhoUrl}`, { headers: { Authorization: `Bearer ${chave}`, apikey: chave } });
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      const buf = Buffer.from(await r.arrayBuffer());
      if (it.tamanho !== null && buf.length !== it.tamanho) throw new Error(`tamanho ${buf.length} <> ${it.tamanho}`);
      mkdirSync(dirname(destino), { recursive: true });
      writeFileSync(destino, buf);
      checksums.push([it.caminho, createHash('sha256').update(buf).digest('hex')]);
      baixadas++;
      return;
    } catch (e) {
      if (tentativa === 3) falhas.push(`${it.caminho}: ${e.message}`);
      else await new Promise((ok) => setTimeout(ok, 1000 * tentativa));
    }
  }
}

// 4 downloads por vez
const fila = [...itens];
await Promise.all(Array.from({ length: 4 }, async () => { while (fila.length) await baixar(fila.shift()); }));

writeFileSync(join(pasta, 'fotos_checksums.csv'), 'caminho,sha256\n' + checksums.sort().map((c) => c.join(',')).join('\n') + '\n');
console.log(`Fotos: ${baixadas} baixadas, ${puladas} ja existiam, ${falhas.length} com erro, de ${itens.length}.`);
if (falhas.length) { console.error(' - ' + falhas.slice(0, 20).join('\n - ')); process.exit(1); }
