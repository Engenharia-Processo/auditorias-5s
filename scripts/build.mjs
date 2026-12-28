// Build de producao: junta e minifica o JavaScript e o CSS em dist/.
// - Remove comentarios, nomes internos e console.* do codigo
// - Nao gera sourcemaps (o codigo original nao vai para o navegador)
// - Injeta a configuracao central (provedores, URL publica, chave publica)
//   a partir das variaveis de ambiente (ver .env.example e docs/CONFIGURACAO.md)
// - Confere a separacao em camadas antes de gerar (scripts/verificar_camadas.mjs)
// Uso: DATABASE_URL=... DATABASE_PUBLIC_KEY=... node scripts/build.mjs
import { build } from 'esbuild';
import { cpSync, mkdirSync, rmSync, existsSync, readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { execSync } from 'node:child_process';
import { verificarCamadas } from './verificar_camadas.mjs';

const env = process.env;
// Nomes antigos (SUPABASE_URL / SUPABASE_ANON_KEY) continuam aceitos
const cfg = {
  DATABASE_PROVIDER: env.DATABASE_PROVIDER || 'supabase',
  DATABASE_URL: env.DATABASE_URL || env.SUPABASE_URL,
  DATABASE_PUBLIC_KEY: env.DATABASE_PUBLIC_KEY || env.SUPABASE_ANON_KEY,
  DATABASE_SCHEMA: env.DATABASE_SCHEMA || 'public',
  STORAGE_PROVIDER: env.STORAGE_PROVIDER || env.DATABASE_PROVIDER || 'supabase',
  STORAGE_BUCKET: env.STORAGE_BUCKET || 'fotos',
  AUTH_PROVIDER: env.AUTH_PROVIDER || env.DATABASE_PROVIDER || 'supabase',
};
// Identificacao da versao (Admin > Versoes)
const pacote = JSON.parse(readFileSync('package.json', 'utf8'));
let commit = (env.GITHUB_SHA || '').slice(0, 7);
if (!commit) { try { commit = execSync('git rev-parse --short HEAD', { stdio: ['ignore', 'pipe', 'ignore'] }).toString().trim(); } catch { commit = ''; } }
const app = {
  APP_VERSAO: pacote.version,
  APP_COMMIT: commit,
  APP_BUILD: new Date().toISOString(),
  APP_AMBIENTE: env.APP_AMBIENTE || 'producao',
};
const url = cfg.DATABASE_URL;
const chave = cfg.DATABASE_PUBLIC_KEY;
if (!url || !chave) {
  console.error('Defina DATABASE_URL e DATABASE_PUBLIC_KEY (Vercel > Settings > Environment Variables). Veja .env.example.');
  process.exit(1);
}
if (/^postgres(ql)?:\/\//i.test(url)) {
  console.error('ERRO: DATABASE_URL do front e a URL PUBLICA da API, nunca a conexao direta do banco (postgres://).');
  process.exit(1);
}
if (/service_role/.test(Buffer.from((chave.split('.')[1] || ''), 'base64').toString()) || chave.startsWith('sb_secret_')) {
  console.error('ERRO: a chave informada e a service_role/secret. Use a chave anon/publishable.');
  process.exit(1);
}

// CSP: o endereco do provedor precisa estar liberado nos cabecalhos da hospedagem
const origem = new URL(url).origin;
const permitido = (fonte) => fonte === origem || (fonte.includes('*.') && new RegExp('^' + fonte.replace(/[.]/g, '\\.').replace('*', '[^.]+') + '$').test(origem));
try {
  if (env.BUILD_HOMOLOGACAO_LOCAL === 'sim') throw Object.assign(new Error('homologacao local'), { code: 'ENOENT' });
  const vercel = JSON.parse(readFileSync('vercel.json', 'utf8'));
  const csp = JSON.stringify(vercel).match(/connect-src ([^;"]+)/);
  if (csp && !csp[1].split(/\s+/).some(permitido)) {
    console.error(`ERRO: ${origem} nao esta liberado em connect-src do vercel.json (Content-Security-Policy). Inclua-o antes de publicar.`);
    process.exit(1);
  }
} catch (e) { if (e.code !== 'ENOENT') throw e; }

const problemas = verificarCamadas();
if (problemas.length) {
  console.error('Separacao de camadas violada:\n - ' + problemas.join('\n - '));
  process.exit(1);
}

rmSync('dist', { recursive: true, force: true });
mkdirSync('dist/js', { recursive: true });

// JavaScript: um arquivo por pagina, minificado
const entradas = ['auditar', 'painel', 'admin', 'relatorio', 'publico', 'premiacoes', 'autoauditoria', 'padroes'];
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
  define: Object.fromEntries(Object.entries({ ...cfg, ...app }).map(([k, v]) => [`__${k}__`, JSON.stringify(v)])),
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

for (const pagina of ['index.html', 'painel.html', 'admin.html', 'relatorio.html', 'publico.html', 'premiacoes.html', 'autoauditoria.html', 'padroes.html']) {
  let html = readFileSync(`web/${pagina}`, 'utf8');
  for (const [orig, novo] of saidaJs) html = html.replace(`js/${orig}`, novo);
  html = html.replace('css/app.css', saidaCss);
  // CSP da pagina: troca o curinga do provedor de desenvolvimento pelo endereco exato configurado
  html = html.replaceAll('https://*.supabase.co', origem).replaceAll('wss://*.supabase.co', origem.replace(/^http/, 'ws'));
  html = html.replace(/\n\s*\n/g, '\n');
  writeFileSync(`dist/${pagina}`, html);
}

// Impressao digital do build (sem dados internos)
const hash = createHash('sha256').update(JSON.stringify(saidaJs)).digest('hex').slice(0, 10);
console.log(`Build pronto em dist/ (versao ${hash}).`);
if (!existsSync('web/img/leao.webp')) console.log('Aviso: web/img/leao.webp nao encontrado; o app usa o logo no lugar do mascote.');
