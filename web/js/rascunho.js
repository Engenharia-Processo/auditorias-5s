// Rascunho da auditoria no proprio aparelho (IndexedDB), INCLUINDO as fotos.
// Assim nada se perde ao trocar de tela, fechar o navegador ou perder o sinal.
// Se o navegador nao permitir (modo privado antigo), o app segue sem rascunho.
const BANCO = 'auditorias-5s';
const LOJA = 'rascunhos';

function abrir() {
  return new Promise((ok, falha) => {
    if (!('indexedDB' in window)) { falha(new Error('sem IndexedDB')); return; }
    const req = indexedDB.open(BANCO, 1);
    req.onupgradeneeded = () => req.result.createObjectStore(LOJA);
    req.onsuccess = () => ok(req.result);
    req.onerror = () => falha(req.error);
  });
}

async function operar(modo, fn) {
  const db = await abrir();
  return new Promise((ok, falha) => {
    const tx = db.transaction(LOJA, modo);
    const req = fn(tx.objectStore(LOJA));
    tx.oncomplete = () => { db.close(); ok(req?.result); };
    tx.onerror = () => { db.close(); falha(tx.error); };
    tx.onabort = () => { db.close(); falha(tx.error); };
  });
}

export const rascunho = {
  async ler(chave) {
    try { return (await operar('readonly', (s) => s.get(chave))) ?? null; } catch { return null; }
  },
  async gravar(chave, valor) {
    try { await operar('readwrite', (s) => s.put(valor, chave)); return true; } catch { return false; }
  },
  async apagar(chave) {
    try { await operar('readwrite', (s) => s.delete(chave)); } catch { /* ignore */ }
  },
};
