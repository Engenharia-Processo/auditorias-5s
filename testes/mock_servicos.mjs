// Servicos simulados para os testes de backup (nao usar em producao):
//   GET  /storage/v1/object/fotos/<caminho>  -> 150000 bytes deterministicos (como o Storage)
//   GET  /storage/v1/object/padroes/<caminho> -> idem (Padroes 5S, v1.10)
//   POST /webhook                            -> grava o aviso recebido em $AVISOS
import http from 'node:http';
import { createHash } from 'node:crypto';
import { appendFileSync } from 'node:fs';
const porta = Number(process.env.PORTA || 8765);
http.createServer((req, res) => {
  if (req.method === 'POST' && req.url === '/webhook') {
    let corpo = ''; req.on('data', (c) => { corpo += c; });
    req.on('end', () => { appendFileSync(process.env.AVISOS || '/tmp/avisos.log', corpo + '\n'); res.writeHead(200); res.end('ok'); });
    return;
  }
  if (req.headers.authorization !== 'Bearer segredo') { res.writeHead(401); return res.end(); }
  const m = req.url.match(/^\/storage\/v1\/object\/(?:fotos|padroes)\/(.+)$/);
  if (!m) { res.writeHead(404); return res.end(); }
  const b = Buffer.alloc(150000); createHash('sha256').update(decodeURIComponent(m[1])).digest().copy(b);
  res.writeHead(200); res.end(b);
}).listen(porta, () => console.log(`mock em ${porta}`));
