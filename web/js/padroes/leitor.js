// =====================================================================
// LEITOR DOS ARQUIVOS OFICIAIS (Admin › Padroes 5S)
// Le o arquivo no proprio navegador do Administrador (nada sai antes de
// gravar) e monta o modelo da etiqueta em milimetros (ver padroes/modelo.js).
//   .xlsx  -> celulas, mesclagens, larguras, alturas, fontes, bordas e imagens
//   .pptx  -> 1o slide: caixas de texto, formas e imagens
//   .docx / .pdf -> nao e possivel garantir a mesma aparencia: o arquivo fica
//                   guardado, mas o modelo nao e disponibilizado (aviso).
// Se algo nao puder ser interpretado com seguranca, devolve
// { status: 'nao_interpretado', mensagem } e o modelo nao vai ao ar.
// =====================================================================
import { unzipSync, strFromU8 } from 'fflate';

const EMU_MM = 1 / 36000;
const PT_MM = 25.4 / 72;
const PX_MM = 25.4 / 96;
const BORDAS_MM = { hair: 0.1, thin: 0.26, dotted: 0.26, dashed: 0.26, dashDot: 0.26, dashDotDot: 0.26, medium: 0.53, mediumDashed: 0.53,
  mediumDashDot: 0.53, mediumDashDotDot: 0.53, slantDashDot: 0.53, thick: 0.79, double: 0.79 };
const MIME = { png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', gif: 'image/gif', webp: 'image/webp' };
const r2 = (v) => Math.round(v * 100) / 100;

export const TIPOS_ACEITOS = '.xlsx,.pptx,.docx,.pdf';
export const MIME_ARQUIVO = {
  xlsx: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  pptx: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  pdf: 'application/pdf',
};

class NaoInterpretado extends Error {}
const falhar = (m) => { throw new NaoInterpretado(m); };

const xml = (texto) => {
  const d = new DOMParser().parseFromString(texto, 'application/xml');
  if (d.getElementsByTagName('parsererror').length) falhar('O arquivo tem uma parte que não pôde ser lida.');
  return d;
};
// procura por nome local (ignora prefixos de namespace)
const filhos = (no, nome) => (no ? [...no.children].filter((c) => c.localName === nome) : []);
const filho = (no, nome) => filhos(no, nome)[0] || null;
const todos = (no, nome) => (no ? [...no.getElementsByTagNameNS('*', nome)] : []);
const um = (no, nome) => todos(no, nome)[0] || null;
const num = (v, p = 0) => (v === null || v === undefined || v === '' || Number.isNaN(Number(v)) ? p : Number(v));

function abrirZip(bytes) {
  try { return unzipSync(bytes); } catch { return falhar('O arquivo não é um documento Office válido (não foi possível abrir).'); }
}
const ler = (zip, caminho) => (zip[caminho] ? strFromU8(zip[caminho]) : null);
function rels(zip, caminhoParte) {
  const i = caminhoParte.lastIndexOf('/');
  const r = ler(zip, `${caminhoParte.slice(0, i)}/_rels/${caminhoParte.slice(i + 1)}.rels`);
  const mapa = {};
  if (!r) return mapa;
  for (const x of todos(xml(r), 'Relationship')) mapa[x.getAttribute('Id')] = resolver(caminhoParte, x.getAttribute('Target'));
  return mapa;
}
function resolver(base, alvo) {
  if (alvo.startsWith('/')) return alvo.slice(1);
  const partes = base.split('/').slice(0, -1);
  for (const p of alvo.split('/')) { if (p === '..') partes.pop(); else if (p !== '.') partes.push(p); }
  return partes.join('/');
}

// Cores do tema (clrScheme) -> #RRGGBB
function coresDoTema(zip, caminho) {
  const t = ler(zip, caminho);
  const c = {};
  if (!t) return c;
  const esquema = um(xml(t), 'clrScheme');
  for (const n of esquema ? [...esquema.children] : []) {
    const v = um(n, 'srgbClr')?.getAttribute('val') || um(n, 'sysClr')?.getAttribute('lastClr');
    if (v) c[n.localName] = `#${v.toUpperCase()}`;
  }
  return c;
}

/** Le o arquivo e devolve { status, mensagem, modelo, imagens: [{id, ext, bytes}], textos: [...], avisos: [] } */
export async function lerArquivoModelo(arquivo) {
  const ext = (arquivo.name.split('.').pop() || '').toLowerCase();
  const base = { tipo: ext, nome: arquivo.name, tamanho: arquivo.size };
  if (!MIME_ARQUIVO[ext]) return { ...base, status: 'nao_interpretado', mensagem: 'Formato não aceito. Use .xlsx, .pptx, .docx ou .pdf.' };
  if (arquivo.size > 10 * 1024 * 1024) return { ...base, status: 'nao_interpretado', mensagem: 'Arquivo maior que 10 MB.' };
  if (ext === 'docx' || ext === 'pdf') {
    return { ...base, status: 'nao_interpretado',
      mensagem: `Não foi possível interpretar o arquivo ${ext === 'pdf' ? 'PDF' : 'Word'} com segurança: este formato não informa a posição exata de cada elemento. `
        + 'O original fica guardado, mas o modelo não será disponibilizado. Para usar a etiqueta, envie o modelo em Excel (.xlsx) ou PowerPoint (.pptx).' };
  }
  try {
    const bytes = new Uint8Array(await arquivo.arrayBuffer());
    const zip = abrirZip(bytes);
    const r = ext === 'xlsx' ? lerXlsx(zip) : lerPptx(zip);
    return { ...base, status: 'interpretado', ...r };
  } catch (e) {
    if (e instanceof NaoInterpretado) return { ...base, status: 'nao_interpretado', mensagem: `Não foi possível interpretar o arquivo: ${e.message} O modelo não será disponibilizado.` };
    return { ...base, status: 'nao_interpretado', mensagem: 'Não foi possível interpretar o arquivo com segurança. O modelo não será disponibilizado.' };
  }
}

/** Fotos de um PowerPoint (para a Foto Padrao): [{ nome, blob }] */
export async function fotosDoPowerPoint(arquivo) {
  const zip = abrirZip(new Uint8Array(await arquivo.arrayBuffer()));
  const saida = [];
  const vistos = new Set();
  for (const slide of slidesEmOrdem(zip)) {
    const rs = rels(zip, slide);
    const d = xml(ler(zip, slide));
    for (const pic of todos(d, 'pic')) {
      const alvo = rs[um(pic, 'blip')?.getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships', 'embed')];
      const e = (alvo || '').split('.').pop().toLowerCase();
      if (!alvo || !MIME[e] || vistos.has(alvo) || !zip[alvo]) continue;
      vistos.add(alvo);
      saida.push({ nome: alvo.split('/').pop(), blob: new Blob([zip[alvo]], { type: MIME[e] }) });
    }
  }
  return saida;
}

// ---------------------------------------------------------------------
// EXCEL
// ---------------------------------------------------------------------
function letraParaColuna(l) { let n = 0; for (const c of l) n = n * 26 + (c.charCodeAt(0) - 64); return n; }
function refParaRC(ref) { const m = /^([A-Z]+)(\d+)$/.exec(ref); return m ? { c: letraParaColuna(m[1]), r: Number(m[2]) } : null; }

function lerXlsx(zip) {
  const wb = xml(ler(zip, 'xl/workbook.xml') || falhar('Planilha sem a parte principal.'));
  const relsWb = rels(zip, 'xl/workbook.xml');
  const planilhas = todos(wb, 'sheet');
  if (!planilhas.length) falhar('A planilha não tem abas.');
  const caminhoAba = relsWb[planilhas[0].getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships', 'id')];
  const aba = xml(ler(zip, caminhoAba) || falhar('Aba não encontrada.'));
  const avisos = planilhas.length > 1 ? ['A planilha tem mais de uma aba: foi usada a primeira.'] : [];

  // textos compartilhados
  const textos = [];
  const sst = ler(zip, 'xl/sharedStrings.xml');
  if (sst) for (const si of todos(xml(sst), 'si')) textos.push(todos(si, 't').map((t) => t.textContent).join(''));

  // estilos
  const tema = coresDoTema(zip, 'xl/theme/theme1.xml');
  const ordemTema = ['lt1', 'dk1', 'lt2', 'dk2', 'accent1', 'accent2', 'accent3', 'accent4', 'accent5', 'accent6', 'hlink', 'folHlink'];
  const corXl = (n, padrao) => {
    if (!n) return padrao;
    const rgb = n.getAttribute('rgb');
    if (rgb) return `#${rgb.slice(-6).toUpperCase()}`;
    const th = n.getAttribute('theme');
    if (th !== null) return tema[ordemTema[Number(th)]] || (Number(th) === 1 ? '#000000' : Number(th) === 0 ? '#FFFFFF' : padrao);
    if (n.getAttribute('indexed') === '64' || n.getAttribute('auto') === '1') return '#000000';
    return padrao;
  };
  const est = xml(ler(zip, 'xl/styles.xml') || falhar('Planilha sem estilos.'));
  const fontes = filhos(um(est, 'fonts'), 'font').map((f) => ({
    pt: num(filho(f, 'sz')?.getAttribute('val'), 11), negrito: !!filho(f, 'b') && filho(f, 'b').getAttribute('val') !== '0',
    italico: !!filho(f, 'i') && filho(f, 'i').getAttribute('val') !== '0', familia: filho(f, 'name')?.getAttribute('val') || 'Calibri',
    cor: corXl(filho(f, 'color'), '#000000') }));
  const preench = filhos(um(est, 'fills'), 'fill').map((f) => {
    const p = filho(f, 'patternFill');
    return p && p.getAttribute('patternType') === 'solid' ? corXl(filho(p, 'fgColor'), null) : null;
  });
  const bordas = filhos(um(est, 'borders'), 'border').map((b) => {
    const lado = (n) => { const x = filho(b, n); const s = x?.getAttribute('style'); return s ? { mm: BORDAS_MM[s] || 0.26, cor: corXl(filho(x, 'color'), '#000000') } : null; };
    return { t: lado('top'), r: lado('right'), b: lado('bottom'), l: lado('left') };
  });
  const xfs = filhos(um(est, 'cellXfs'), 'xf').map((x) => {
    const al = filho(x, 'alignment');
    return { fonte: fontes[num(x.getAttribute('fontId'))] || fontes[0], fundo: preench[num(x.getAttribute('fillId'))] || null,
      borda: bordas[num(x.getAttribute('borderId'))] || {}, h: al?.getAttribute('horizontal') || 'general',
      v: al?.getAttribute('vertical') || 'bottom', quebra: al?.getAttribute('wrapText') === '1' };
  });

  // colunas e linhas
  const fmt = um(aba, 'sheetFormatPr');
  const largPadrao = num(fmt?.getAttribute('defaultColWidth'), num(fmt?.getAttribute('baseColWidth'), 8) + 0.43);
  const altPadrao = num(fmt?.getAttribute('defaultRowHeight'), 15);
  const larguraCol = new Map();
  for (const c of todos(aba, 'col')) {
    const w = c.getAttribute('hidden') === '1' ? 0 : num(c.getAttribute('width'), largPadrao);
    for (let i = num(c.getAttribute('min')); i <= Math.min(num(c.getAttribute('max')), 200); i++) larguraCol.set(i, w);
  }
  const colMm = (c) => { const w = larguraCol.has(c) ? larguraCol.get(c) : largPadrao; return w > 0 ? Math.round(w * 7 + 5) * PX_MM : 0; };
  const linhas = new Map();
  const celulas = new Map(); // "r,c" -> {valor, xf}
  for (const row of todos(aba, 'row')) {
    const r = num(row.getAttribute('r'));
    linhas.set(r, row.getAttribute('hidden') === '1' ? 0 : num(row.getAttribute('ht'), altPadrao) * PT_MM);
    for (const c of filhos(row, 'c')) {
      const rc = refParaRC(c.getAttribute('r'));
      if (!rc || rc.c > 200) continue;
      const t = c.getAttribute('t');
      const v = filho(c, 'v')?.textContent;
      let valor = '';
      if (t === 's') valor = textos[num(v)] ?? '';
      else if (t === 'inlineStr') valor = todos(c, 't').map((x) => x.textContent).join('');
      else if (v !== undefined && v !== null) valor = String(v);
      celulas.set(`${rc.r},${rc.c}`, { valor, xf: xfs[num(c.getAttribute('s'))] || xfs[0] });
    }
  }
  const linMm = (r) => (linhas.has(r) ? linhas.get(r) : altPadrao * PT_MM);

  // mesclagens
  const mescl = todos(aba, 'mergeCell').map((m) => {
    const [a, b] = m.getAttribute('ref').split(':').map(refParaRC);
    return { r1: a.r, c1: a.c, r2: (b || a).r, c2: (b || a).c };
  });
  const regiaoDe = (r, c) => mescl.find((m) => r >= m.r1 && r <= m.r2 && c >= m.c1 && c <= m.c2) || { r1: r, c1: c, r2: r, c2: c };

  // imagens (desenho da aba)
  const relsAba = rels(zip, caminhoAba);
  const desenhoEl = um(aba, 'drawing');
  const imagensAncora = [];
  const arquivosImg = [];
  if (desenhoEl) {
    const caminhoDesenho = relsAba[desenhoEl.getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships', 'id')];
    const des = xml(ler(zip, caminhoDesenho) || '<x/>');
    const relsDes = rels(zip, caminhoDesenho);
    for (const ancora of [...todos(des, 'oneCellAnchor'), ...todos(des, 'twoCellAnchor'), ...todos(des, 'absoluteAnchor')]) {
      const pic = filho(ancora, 'pic');
      if (!pic) continue; // formas vazias (ex.: AutoShape sem imagem) ficam de fora
      const alvo = relsDes[um(pic, 'blip')?.getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships', 'embed')];
      const e = (alvo || '').split('.').pop().toLowerCase();
      if (!alvo || !zip[alvo] || !MIME[e]) { avisos.push('Uma imagem do arquivo não pôde ser lida e ficou de fora.'); continue; }
      const de = filho(ancora, 'from');
      const ext = filho(ancora, 'ext') || um(pic, 'ext');
      let id = arquivosImg.find((a) => a.alvo === alvo)?.id;
      if (!id) { id = `img${arquivosImg.length + 1}`; arquivosImg.push({ id, alvo, ext: e === 'jpeg' ? 'jpg' : e, bytes: zip[alvo] }); }
      const ate = filho(ancora, 'to');
      const dados = {
        col: num(filho(de, 'col')?.textContent) + 1, colOff: num(filho(de, 'colOff')?.textContent) * EMU_MM,
        row: num(filho(de, 'row')?.textContent) + 1, rowOff: num(filho(de, 'rowOff')?.textContent) * EMU_MM,
        w: num(ext?.getAttribute('cx')) * EMU_MM, h: num(ext?.getAttribute('cy')) * EMU_MM, id,
      };
      if ((!dados.w || !dados.h) && ate) {
        dados.ateCol = num(filho(ate, 'col')?.textContent) + 1; dados.ateColOff = num(filho(ate, 'colOff')?.textContent) * EMU_MM;
        dados.ateRow = num(filho(ate, 'row')?.textContent) + 1; dados.ateRowOff = num(filho(ate, 'rowOff')?.textContent) * EMU_MM;
      }
      imagensAncora.push(dados);
    }
  }

  // area usada: colunas com texto, mesclagens com texto e imagens
  const comTexto = [...celulas].filter(([, x]) => x.valor !== '').map(([k]) => k.split(',').map(Number));
  if (!comTexto.length && !imagensAncora.length) falhar('A planilha está vazia.');
  let cMin = Infinity; let cMax = 0;
  for (const [r, c] of comTexto) { const g = regiaoDe(r, c); cMin = Math.min(cMin, g.c1); cMax = Math.max(cMax, g.c2); }
  for (const im of imagensAncora) { cMin = Math.min(cMin, im.col); cMax = Math.max(cMax, im.ateCol || im.col); }
  const xDe = (c) => { let x = 0; for (let i = cMin; i < c; i++) x += colMm(i); return x; };

  // linhas com conteudo (texto ou inicio de imagem); as demais separam as etiquetas
  const linhasConteudo = new Set();
  for (const [r, c] of comTexto) { const g = regiaoDe(r, c); for (let i = g.r1; i <= g.r2; i++) linhasConteudo.add(i); }
  for (const im of imagensAncora) linhasConteudo.add(im.row);
  const ordenadas = [...linhasConteudo].sort((a, b) => a - b);
  const blocos = [];
  for (const r of ordenadas) { const b = blocos.at(-1); if (b && r === b.at(-1) + 1) b.push(r); else blocos.push([r]); }
  if (blocos.length > 60) falhar('A planilha tem conteúdo demais para ser uma etiqueta.');

  // todas as etiquetas da folha precisam ter o mesmo formato
  const assinatura = (b) => JSON.stringify(b.map((r) => {
    const cels = [];
    for (let c = cMin; c <= cMax; c++) { const g = regiaoDe(r, c); const x = celulas.get(`${r},${c}`); cels.push([g.c1, g.c2, g.r2 - g.r1, x ? JSON.stringify([x.xf.fonte, x.xf.borda, x.xf.fundo, x.xf.h]) : '']); }
    return [Math.round(linMm(r) * 10), cels];
  }));
  // estrutura (linhas e mesclagens) precisa ser a mesma; altura de linha ou fonte diferente em
  // alguma etiqueta vira aviso e o modelo usa o formato da maioria das etiquetas do arquivo
  const estrutura = (bl) => JSON.stringify(bl.map((r) => { const c = []; for (let k = cMin; k <= cMax; k++) { const g = regiaoDe(r, k); c.push([g.c1, g.c2, g.r2 - g.r1]); } return c; }));
  const est0 = estrutura(blocos[0]);
  if (blocos.some((bl) => estrutura(bl) !== est0)) falhar('As etiquetas da planilha não têm todas a mesma estrutura (linhas ou mesclagens diferentes).');
  const imgsPorBloco = blocos.map((bl) => imagensAncora.filter((im) => im.row >= bl[0] && im.row <= bl.at(-1)));
  if (imgsPorBloco.some((l) => l.length !== imgsPorBloco[0].length)) falhar('O logotipo não aparece igual em todas as etiquetas da planilha.');
  const grupos = new Map();
  blocos.forEach((bl, i) => { const k = assinatura(bl); if (!grupos.has(k)) grupos.set(k, []); grupos.get(k).push(i); });
  const maioria = [...grupos.values()].sort((a, b) => b.length - a.length || a[0] - b[0])[0];
  if (maioria.length < blocos.length) {
    const fora = blocos.map((_, i) => i).filter((i) => !maioria.includes(i)).map((i) => i + 1);
    avisos.push(`As etiquetas ${fora.join(', ')} do arquivo têm pequenas diferenças (altura da linha ou tamanho da fonte). O modelo usa o formato da maioria (etiquetas ${maioria.map((i) => i + 1).join(', ')}).`);
  }

  const b0 = blocos[maioria[0]];
  const yDe = (r) => { let y = 0; for (let i = b0[0]; i < r; i++) y += linMm(i); return y; };
  const largura = xDe(cMax + 1);
  const altura = b0.reduce((s, r) => s + linMm(r), 0);
  if (largura < 5 || altura < 5) falhar('A medida da etiqueta não pôde ser calculada.');

  // elementos: caixas (bordas/fundo), textos e imagens
  const elementos = [];
  const feitas = new Set();
  const textosEtq = [];
  for (const r of b0) for (let c = cMin; c <= cMax; c++) {
    const g = regiaoDe(r, c);
    const chave = `${g.r1},${g.c1}`;
    if (feitas.has(chave) || g.c1 < cMin) continue;
    feitas.add(chave);
    const x = xDe(g.c1); const y = yDe(g.r1);
    let w = 0; for (let i = g.c1; i <= Math.min(g.c2, cMax); i++) w += colMm(i);
    let hh = 0; for (let i = g.r1; i <= g.r2; i++) hh += linMm(i);
    if (w <= 0 || hh <= 0) continue;
    // borda da regiao = bordas das celulas da beirada
    const lado = (pred, nome) => { for (let rr = g.r1; rr <= g.r2; rr++) for (let cc = g.c1; cc <= g.c2; cc++) { if (!pred(rr, cc)) continue; const s = celulas.get(`${rr},${cc}`)?.xf.borda?.[nome]; if (s) return s; } return null; };
    const bt = lado((rr) => rr === g.r1, 't'); const bb = lado((rr) => rr === g.r2, 'b');
    const bl = lado((rr, cc) => cc === g.c1, 'l'); const br = lado((rr, cc) => cc === g.c2, 'r');
    const cel = celulas.get(chave);
    const fundo = cel?.xf.fundo || null;
    if (bt || bb || bl || br || fundo) {
      elementos.push({ tipo: 'caixa', x: r2(x), y: r2(y), w: r2(w), h: r2(hh), fundo, cor: (bt || bb || bl || br).cor || '#000000',
        borda: { t: bt?.mm || 0, r: br?.mm || 0, b: bb?.mm || 0, l: bl?.mm || 0 } });
    }
    if (cel && cel.valor !== '') {
      const id = `t${textosEtq.length + 1}`;
      const valores = blocos.map((b) => celulas.get(`${b[0] + (g.r1 - b0[0])},${g.c1}`)?.valor ?? '');
      const variavel = new Set(valores).size > 1;
      const f = cel.xf.fonte;
      const alinhar = cel.xf.h === 'left' ? 'left' : cel.xf.h === 'right' ? 'right' : cel.xf.h === 'general' ? (Number.isNaN(Number(cel.valor)) ? 'left' : 'right') : 'center';
      const vertical = cel.xf.v === 'top' ? 'top' : cel.xf.v === 'center' ? 'middle' : 'bottom';
      elementos.push({ tipo: 'texto', id, x: r2(x), y: r2(y), w: r2(w), h: r2(hh), texto: cel.valor,
        fonte: { familia: f.familia, pt: f.pt, negrito: f.negrito, italico: f.italico, cor: f.cor }, alinhar, vertical, quebra: cel.xf.quebra });
      textosEtq.push({ id, texto: cel.valor, exemplos: [...new Set(valores)].slice(0, 10), variavel, pt: f.pt, negrito: f.negrito,
        maiusculas: cel.valor === cel.valor.toLocaleUpperCase('pt-BR') && /[A-ZÀ-Ý]/.test(cel.valor), largura_mm: r2(w) });
    }
  }
  for (const im of imgsPorBloco[maioria[0]]) {
    const x = xDe(im.col) + im.colOff; const y = yDe(im.row) + im.rowOff;
    let w = im.w; let hh = im.h;
    if ((!w || !hh) && im.ateCol) { w = xDe(im.ateCol) + im.ateColOff - x; hh = yDe(im.ateRow) + im.ateRowOff - y; }
    elementos.push({ tipo: 'imagem', x: r2(x), y: r2(y), w: r2(w), h: r2(hh), imagem: im.id });
  }
  if (!elementos.some((e) => e.tipo === 'texto')) falhar('Não há texto na etiqueta para preencher.');

  // folha: copias, espacamento e margens como na planilha
  const gap = blocos.length > 1 ? (() => { let t = 0; for (let r = blocos[0].at(-1) + 1; r < blocos[1][0]; r++) t += linMm(r); return t; })() : 3;
  const margens = um(aba, 'pageMargins');
  const ps = um(aba, 'pageSetup');
  const orientacao = ps?.getAttribute('orientation') === 'landscape' ? 'paisagem' : 'retrato';
  return {
    modelo: { fonte: 'xlsx', largura_mm: r2(largura), altura_mm: r2(altura), orientacao,
      folha: { copias: blocos.length, espaco_mm: r2(gap), margem_sup_mm: r2(num(margens?.getAttribute('top'), 0.75) * 25.4), margem_esq_mm: r2(num(margens?.getAttribute('left'), 0.7) * 25.4) },
      imagens: arquivosImg.map((a) => ({ id: a.id, ext: a.ext })), elementos },
    imagens: arquivosImg.map((a) => ({ id: a.id, ext: a.ext, bytes: a.bytes, mime: MIME[a.ext] })),
    textos: textosEtq, avisos,
    resumo: `1 página, ${blocos.length} etiqueta(s), ${arquivosImg.length} imagem(ns), ${textosEtq.length} texto(s), medida ${(largura / 10).toLocaleString('pt-BR', { maximumFractionDigits: 1 })} × ${(altura / 10).toLocaleString('pt-BR', { maximumFractionDigits: 1 })} cm`,
  };
}

// ---------------------------------------------------------------------
// POWERPOINT
// ---------------------------------------------------------------------
function slidesEmOrdem(zip) {
  const pres = ler(zip, 'ppt/presentation.xml');
  if (!pres) falhar('Apresentação sem a parte principal.');
  const rs = rels(zip, 'ppt/presentation.xml');
  return todos(xml(pres), 'sldId').map((s) => rs[s.getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships', 'id')]).filter((p) => p && zip[p]);
}

function lerPptx(zip) {
  const pres = xml(ler(zip, 'ppt/presentation.xml'));
  const tam = um(pres, 'sldSz');
  const largura = num(tam?.getAttribute('cx')) * EMU_MM;
  const altura = num(tam?.getAttribute('cy')) * EMU_MM;
  if (!largura || !altura) falhar('A medida do slide não pôde ser lida.');
  const slides = slidesEmOrdem(zip);
  if (!slides.length) falhar('A apresentação não tem slides.');
  const avisos = slides.length > 1 ? ['A apresentação tem mais de um slide: foi usado o primeiro.'] : [];
  const slide = slides[0];
  const d = xml(ler(zip, slide));
  const rs = rels(zip, slide);
  const tema = coresDoTema(zip, 'ppt/theme/theme1.xml');
  const mapaTema = { tx1: 'dk1', bg1: 'lt1', tx2: 'dk2', bg2: 'lt2' };
  const corPpt = (no) => {
    if (!no) return null;
    const s = filho(no, 'srgbClr')?.getAttribute('val');
    if (s) return `#${s.toUpperCase()}`;
    const sc = filho(no, 'schemeClr')?.getAttribute('val');
    if (sc) return tema[mapaTema[sc] || sc] || null;
    return null;
  };
  const elementos = [];
  const arquivosImg = [];
  const textosEtq = [];

  const percorrer = (container, tr) => {
    for (const no of [...container.children]) {
      const nome = no.localName;
      if (nome === 'grpSp') {
        const x = um(filho(no, 'grpSpPr'), 'xfrm');
        const off = filho(x, 'off'); const ext = filho(x, 'ext'); const cOff = filho(x, 'chOff'); const cExt = filho(x, 'chExt');
        const sx = num(cExt?.getAttribute('cx')) ? num(ext?.getAttribute('cx')) / num(cExt.getAttribute('cx')) : 1;
        const sy = num(cExt?.getAttribute('cy')) ? num(ext?.getAttribute('cy')) / num(cExt.getAttribute('cy')) : 1;
        const t2 = (px, py) => tr(num(off?.getAttribute('x')) + (px - num(cOff?.getAttribute('x'))) * sx, num(off?.getAttribute('y')) + (py - num(cOff?.getAttribute('y'))) * sy);
        const esc = { sx: tr.sx * sx, sy: tr.sy * sy };
        const trG = Object.assign((px, py) => t2(px, py), esc);
        percorrer(no, trG);
        continue;
      }
      if (nome !== 'sp' && nome !== 'pic' && nome !== 'cxnSp') continue;
      const spPr = filho(no, 'spPr');
      const xf = filho(spPr, 'xfrm');
      if (!xf) continue;
      if (xf.getAttribute('rot') && num(xf.getAttribute('rot')) % 21600000 !== 0) avisos.push('Há um elemento girado no slide: ele foi desenhado sem o giro.');
      const off = filho(xf, 'off'); const ext = filho(xf, 'ext');
      const [x0, y0] = tr(num(off?.getAttribute('x')), num(off?.getAttribute('y')));
      const pos = { x: r2(x0 * EMU_MM), y: r2(y0 * EMU_MM), w: r2(num(ext?.getAttribute('cx')) * tr.sx * EMU_MM), h: r2(num(ext?.getAttribute('cy')) * tr.sy * EMU_MM) };
      if (nome === 'pic') {
        const alvo = rs[um(no, 'blip')?.getAttributeNS('http://schemas.openxmlformats.org/officeDocument/2006/relationships', 'embed')];
        const e = (alvo || '').split('.').pop().toLowerCase();
        if (!alvo || !zip[alvo] || !MIME[e]) { avisos.push('Uma imagem do slide não pôde ser lida e ficou de fora.'); continue; }
        let id = arquivosImg.find((a) => a.alvo === alvo)?.id;
        if (!id) { id = `img${arquivosImg.length + 1}`; arquivosImg.push({ id, alvo, ext: e === 'jpeg' ? 'jpg' : e, bytes: zip[alvo] }); }
        elementos.push({ tipo: 'imagem', ...pos, imagem: id });
        continue;
      }
      // forma: fundo e contorno
      const geo = filho(spPr, 'prstGeom')?.getAttribute('prst');
      const semFundo = !!filho(spPr, 'noFill');
      const fundo = semFundo ? null : corPpt(filho(spPr, 'solidFill'));
      const ln = filho(spPr, 'ln');
      const corLinha = ln && !filho(ln, 'noFill') ? corPpt(filho(ln, 'solidFill')) : null;
      const espLinha = corLinha ? r2(Math.max(num(ln.getAttribute('w'), 9525) * EMU_MM, 0.1)) : 0;
      if (geo && !['rect', 'roundRect', 'line'].includes(geo) && (fundo || corLinha)) avisos.push(`Forma "${geo}" desenhada como retângulo.`);
      if (fundo || corLinha) {
        if (geo === 'line' || nome === 'cxnSp') elementos.push({ tipo: 'caixa', ...pos, h: Math.max(pos.h, espLinha), fundo: null, cor: corLinha, borda: { t: espLinha, r: 0, b: 0, l: 0 } });
        else elementos.push({ tipo: 'caixa', ...pos, fundo, cor: corLinha || '#000000', borda: { t: espLinha, r: espLinha, b: espLinha, l: espLinha }, raio: geo === 'roundRect' ? r2(Math.min(pos.w, pos.h) * 0.1667) : 0 });
      }
      // texto
      const corpo = filho(no, 'txBody');
      if (!corpo) continue;
      const paragrafos = filhos(corpo, 'p');
      const texto = paragrafos.map((p) => [...p.children].filter((c) => c.localName === 'r' || c.localName === 'fld' || c.localName === 'br')
        .map((c) => (c.localName === 'br' ? '\n' : filho(c, 't')?.textContent || '')).join('')).join('\n').replace(/\n+$/, '');
      if (!texto.trim()) continue;
      const rPr = um(corpo, 'rPr') || um(corpo, 'defRPr') || um(corpo, 'endParaRPr');
      const pPr = um(corpo, 'pPr');
      const body = filho(corpo, 'bodyPr');
      const latin = rPr ? filho(rPr, 'latin')?.getAttribute('typeface') : null;
      const fonte = { familia: latin && !latin.startsWith('+') ? latin : 'Calibri', pt: num(rPr?.getAttribute('sz'), 1800) / 100,
        negrito: rPr?.getAttribute('b') === '1', italico: rPr?.getAttribute('i') === '1', cor: corPpt(rPr ? filho(rPr, 'solidFill') : null) || '#000000' };
      const algn = pPr?.getAttribute('algn');
      const anc = body?.getAttribute('anchor');
      const id = `t${textosEtq.length + 1}`;
      // margens internas da caixa de texto (padrao do PowerPoint: 2,54 mm nas laterais, 1,27 mm em cima e embaixo)
      const mE = num(body?.getAttribute('lIns'), 91440) * EMU_MM; const mD = num(body?.getAttribute('rIns'), 91440) * EMU_MM;
      const mS = num(body?.getAttribute('tIns'), 45720) * EMU_MM; const mI = num(body?.getAttribute('bIns'), 45720) * EMU_MM;
      const caixa = { x: r2(pos.x + mE), y: r2(pos.y + mS), w: r2(Math.max(1, pos.w - mE - mD)), h: r2(Math.max(1, pos.h - mS - mI)) };
      elementos.push({ tipo: 'texto', id, ...caixa, texto, fonte, alinhar: algn === 'ctr' ? 'center' : algn === 'r' ? 'right' : 'left',
        vertical: anc === 'ctr' ? 'middle' : anc === 'b' ? 'bottom' : 'top', quebra: body?.getAttribute('wrap') !== 'none' });
      textosEtq.push({ id, texto, exemplos: [texto], variavel: false, pt: fonte.pt, negrito: fonte.negrito,
        maiusculas: texto === texto.toLocaleUpperCase('pt-BR') && /[A-ZÀ-Ý]/.test(texto), largura_mm: caixa.w });
    }
  };
  const arvore = um(d, 'spTree');
  if (!arvore) falhar('O slide está vazio.');
  percorrer(arvore, Object.assign((x, y) => [x, y], { sx: 1, sy: 1 }));
  if (!elementos.length) falhar('O slide está vazio.');
  return {
    modelo: { fonte: 'pptx', largura_mm: r2(largura), altura_mm: r2(altura), orientacao: largura >= altura ? 'paisagem' : 'retrato',
      folha: { copias: 1, espaco_mm: 0, margem_sup_mm: 0, margem_esq_mm: 0 },
      imagens: arquivosImg.map((a) => ({ id: a.id, ext: a.ext })), elementos },
    imagens: arquivosImg.map((a) => ({ id: a.id, ext: a.ext, bytes: a.bytes, mime: MIME[a.ext] })),
    textos: textosEtq, avisos: [...new Set(avisos)],
    resumo: `1 slide, ${arquivosImg.length} imagem(ns), ${textosEtq.length} texto(s), medida ${(largura / 10).toLocaleString('pt-BR', { maximumFractionDigits: 1 })} × ${(altura / 10).toLocaleString('pt-BR', { maximumFractionDigits: 1 })} cm`,
  };
}

/** Limite de caracteres sugerido: quantos cabem na largura com a fonte do modelo (aprox. 0,6 em por letra maiuscula). */
export function limiteSugerido(t) {
  const porLetra = t.pt * PT_MM * (t.maiusculas ? 0.58 : 0.5) * (t.negrito ? 1.04 : 1);
  return Math.max(1, Math.min(200, Math.floor(t.largura_mm / porLetra)));
}
