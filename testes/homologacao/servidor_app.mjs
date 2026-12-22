// Servidor estatico do build (dist/) para a homologacao local, com os mesmos
// cabecalhos de seguranca do vercel.json (exceto a CSP, que vem da pagina).
import http from 'node:http';
import { readFileSync, existsSync, statSync } from 'node:fs';
import { join, extname, resolve } from 'node:path';
const PASTA = resolve(process.argv[2] || 'dist');
const PORTA = Number(process.env.PORTA_APP || 8080);
const TIPOS = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.webp': 'image/webp', '.webmanifest': 'application/manifest+json', '.json': 'application/json' };
const vercel = JSON.parse(readFileSync('vercel.json', 'utf8'));
const cab = Object.fromEntries((vercel.headers?.[0]?.headers || []).filter((x) => x.key !== 'Content-Security-Policy').map((x) => [x.key, x.value]));
http.createServer((req, res) => {
  let p = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  if (p === '/') p = '/index.html';
  const arq = join(PASTA, p);
  if (!arq.startsWith(PASTA) || !existsSync(arq) || statSync(arq).isDirectory()) { res.writeHead(404); return res.end('nao encontrado'); }
  res.writeHead(200, { ...cab, 'Content-Type': TIPOS[extname(arq)] || 'application/octet-stream' });
  res.end(readFileSync(arq));
}).listen(PORTA, '127.0.0.1', () => console.log(`App em http://127.0.0.1:${PORTA}`));
