// Build de producao: junta e minifica o JavaScript e o CSS em dist/.
// - Remove comentarios, nomes internos e console.* do codigo
// - Nao gera sourcemaps (o codigo original nao vai para o navegador)
// - Injeta SUPABASE_URL e SUPABASE_ANON_KEY das variaveis de ambiente
// Uso: SUPABASE_URL=... SUPABASE_ANON_KEY=... node scripts/build.mjs
import { build } from 'esbuild';
import { cpSync, mkdirSync, rmSync, existsSync, readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const url = process.env.SUPABASE_URL;
const chave = process.env.SUPABASE_ANON_KEY;
if (!url || !chave) {
  console.error('Defina SUPABASE_URL e SUPABASE_ANON_KEY (Vercel > Settings > Environment Variables).');
  process.exit(1);
}
if (/service_role/.test(Buffer.from((chave.split('.')[1] || ''), 'base64').toString()) || chave.startsWith('sb_secret_')) {
  console.error('ERRO: a chave informada e a service_role/secret. Use a chave anon/publishable.');
  process.exit(1);
}

rmSync('dist', { recursive: true, force: true });
mkdirSync('dist/js', { recursive: true });

// JavaScript: um arquivo por pagina, minificado
const entradas = ['auditar', 'painel', 'admin', 'relatorio', 'publico'];
const js = await build({
  entryPoints: entradas.map((e) => `web/js/${e}.js`),
  bundle: true,
  format: 'esm',
  splitting: true,
  outdir: 'dist/js',
  entryNames: '[name]-[hash]',
  chunkNames: 'comum-[hash]',
  minify: true,
  legalComments: 'none',
  drop: ['console', 'debugger'],
  target: ['es2020', 'safari15', 'chrome90', 'firefox90'],
  sourcemap: false,
  metafile: true,
  define: {
    __SUPABASE_URL__: JSON.stringify(url),
    __SUPABASE_ANON_KEY__: JSON.stringify(chave),
  },
});

// CSS minificado
const css = await build({
  entryPoints: ['web/css/app.css'], bundle: true, minify: true, outdir: 'dist/css',
  entryNames: '[name]-[hash]', legalComments: 'none', metafile: true,
});

// Arquivos estaticos
for (const pasta of ['img', 'vendor']) cpSync(`web/${pasta}`, `dist/${pasta}`, { recursive: true });
cpSync('web/manifest.webmanifest', 'dist/manifest.webmanifest');

// HTML apontando para os arquivos com hash (cache longo e seguro)
const saidaJs = Object.entries(js.metafile.outputs)
  .filter(([, o]) => o.entryPoint)
  .map(([arq, o]) => [o.entryPoint.split('/').pop(), arq.replace(/^dist\//, '')]);
const saidaCss = Object.keys(css.metafile.outputs).find((f) => f.endsWith('.css')).replace(/^dist\//, '');

for (const pagina of ['index.html', 'painel.html', 'admin.html', 'relatorio.html', 'publico.html']) {
  let html = readFileSync(`web/${pagina}`, 'utf8');
  for (const [orig, novo] of saidaJs) html = html.replace(`js/${orig}`, novo);
  html = html.replace('css/app.css', saidaCss);
  html = html.replace(/\n\s*\n/g, '\n');
  writeFileSync(`dist/${pagina}`, html);
}

// Impressao digital do build (sem dados internos)
const hash = createHash('sha256').update(JSON.stringify(saidaJs)).digest('hex').slice(0, 10);
console.log(`Build pronto em dist/ (versao ${hash}).`);
if (!existsSync('web/img/leao.png')) console.log('Aviso: web/img/leao.png nao encontrado; o app usa o logo no lugar do mascote.');
