// Confere a separacao em camadas do front (roda no build e nos testes):
//  - so web/js/infra/<provedor>/ pode conhecer a biblioteca de um fornecedor;
//  - regras/ nao importa nada (funcoes puras);
//  - servicos/ so fala com infra/provedores.js e infra/contrato.js;
//  - telas nao importam infra/ diretamente.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const RAIZ = 'web/js';
const PROIBIDO_FORA_DO_ADAPTADOR = [
  [/window\.supabase|createClient\(/, 'cliente do Supabase'],
  [/\bsb\./, 'cliente "sb" do fornecedor'],
  [/\.rpc\(|\.storage\.|functions\.invoke|\.auth\.(get|sign|update|onAuth)/, 'API do fornecedor'],
  [/\.(select|eq|neq|gte|lte|order|maybeSingle)\(/, 'sintaxe de consulta do fornecedor'],
];

function arquivos(dir) {
  return readdirSync(dir).flatMap((n) => {
    const p = join(dir, n);
    return statSync(p).isDirectory() ? arquivos(p) : p.endsWith('.js') ? [p] : [];
  });
}

export function verificarCamadas(raiz = RAIZ) {
  const problemas = [];
  for (const arq of arquivos(raiz)) {
    const rel = relative(raiz, arq).replace(/\\/g, '/');
    const codigo = readFileSync(arq, 'utf8').replace(/\/\/.*$/gm, '').replace(/\/\*[\s\S]*?\*\//g, '');
    const adaptador = /^infra\/[^/]+\//.test(rel);
    if (!adaptador && rel !== 'rascunho.js') {
      for (const [re, nome] of PROIBIDO_FORA_DO_ADAPTADOR) if (re.test(codigo)) problemas.push(`${rel}: usa ${nome} fora de infra/<provedor>/`);
    }
    const imports = [...codigo.matchAll(/from\s+'([^']+)'/g)].map((m) => m[1]);
    if (rel.startsWith('regras/') && imports.length) problemas.push(`${rel}: regras devem ser puras (sem import)`);
    if (rel.startsWith('servicos/') && imports.some((i) => i.includes('/infra/') && !/infra\/(provedores|contrato)\.js$/.test(i))) problemas.push(`${rel}: servico importando adaptador direto`);
    if (!rel.startsWith('servicos/') && !rel.startsWith('infra/') && imports.some((i) => i.includes('infra/'))) problemas.push(`${rel}: tela importando infra/ (use servicos/)`);
  }
  return problemas;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const p = verificarCamadas();
  if (p.length) { console.error('FALHOU:\n - ' + p.join('\n - ')); process.exit(1); }
  console.log('Camadas OK: nenhuma tela, servico ou regra depende do fornecedor.');
}
