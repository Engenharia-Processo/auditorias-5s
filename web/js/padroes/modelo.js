// =====================================================================
// MODELO DA ETIQUETA PADRAO (desenho em milimetros)
// O Administrador cadastra o arquivo oficial; o leitor (padroes/leitor.js)
// transforma o arquivo neste modelo. Aqui so desenhamos: formato, medidas,
// logotipo, cores, fonte, bordas e posicoes vem do modelo e nao mudam.
// O usuario so troca o texto dos campos liberados.
//
// modelo = { largura_mm, altura_mm, orientacao, folha: { copias, espaco_mm, margem_sup_mm, margem_esq_mm },
//            imagens: [{ id, caminho }],
//            elementos: [ {tipo:'caixa', x, y, w, h, fundo, cor, borda:{t,r,b,l}}
//                         {tipo:'imagem', x, y, w, h, imagem}
//                         {tipo:'texto', id, x, y, w, h, texto, fonte:{familia, pt, negrito, italico, cor},
//                          alinhar, vertical, quebra} ] }
// Cores e medidas entram por CSSOM (el.style), permitido pela CSP.
// =====================================================================
import { h } from '../comum.js';

const mm = (v) => `${Math.round(Number(v || 0) * 100) / 100}mm`;
const cor = (c, padrao) => (/^#[0-9A-Fa-f]{6}$/.test(c || '') ? c : padrao);
const FONTES_SEGURAS = 'Carlito, Calibri, Arial, Helvetica, sans-serif';

/** Familia CSS da fonte do modelo, com alternativas metricamente parecidas. */
export function familiaCss(nome) {
  const n = String(nome || '').replace(/[^\w \-]/g, '').trim();
  return n ? `"${n}", ${FONTES_SEGURAS}` : FONTES_SEGURAS;
}

/** Valor final de cada campo: texto do usuario (limitado ao modelo) ou o texto original. */
export function valoresDosCampos(modelo, campos, valores = {}) {
  const saida = {};
  for (const el of modelo.elementos || []) if (el.tipo === 'texto') saida[el.id] = el.texto || '';
  for (const c of campos || []) {
    if (!(c.id in valores)) continue;
    let v = String(valores[c.id] ?? '').replace(/[\r\n\t]+/g, ' ');
    if (c.maiusculas) v = v.toLocaleUpperCase('pt-BR');
    saida[c.id] = v.slice(0, c.max);
  }
  return saida;
}

/**
 * Desenha uma etiqueta em tamanho real (mm).
 * urls: { caminhoDaImagem: url } ; textos: { idDoTexto: valor }
 */
export function desenharEtiqueta(modelo, textos, urls) {
  const raiz = h('div', { class: 'etiqueta-modelo', role: 'img', 'aria-label': 'Etiqueta padrão' });
  raiz.style.width = mm(modelo.largura_mm);
  raiz.style.height = mm(modelo.altura_mm);
  const imagens = new Map((modelo.imagens || []).map((i) => [i.id, i.caminho]));
  for (const el of modelo.elementos || []) {
    const no = h('div', { class: `etq-${el.tipo}` });
    no.style.left = mm(el.x); no.style.top = mm(el.y); no.style.width = mm(el.w); no.style.height = mm(el.h);
    if (el.tipo === 'caixa') {
      if (el.fundo) no.style.backgroundColor = cor(el.fundo, 'transparent');
      const b = el.borda || {};
      const c = cor(el.cor, '#000000');
      if (b.t) no.style.borderTop = `${mm(b.t)} solid ${c}`;
      if (b.r) no.style.borderRight = `${mm(b.r)} solid ${c}`;
      if (b.b) no.style.borderBottom = `${mm(b.b)} solid ${c}`;
      if (b.l) no.style.borderLeft = `${mm(b.l)} solid ${c}`;
      if (el.raio) no.style.borderRadius = mm(el.raio);
    } else if (el.tipo === 'imagem') {
      const url = urls?.[imagens.get(el.imagem)];
      if (url) no.appendChild(h('img', { src: url, alt: '', draggable: 'false' }));
    } else if (el.tipo === 'texto') {
      const f = el.fonte || {};
      no.style.fontFamily = familiaCss(f.familia);
      no.style.fontSize = `${Number(f.pt || 11)}pt`;
      no.style.fontWeight = f.negrito ? '700' : '400';
      no.style.fontStyle = f.italico ? 'italic' : 'normal';
      no.style.color = cor(f.cor, '#000000');
      no.style.justifyContent = el.vertical === 'top' ? 'flex-start' : el.vertical === 'bottom' ? 'flex-end' : 'center';
      no.style.textAlign = ['left', 'right', 'center'].includes(el.alinhar) ? el.alinhar : 'center';
      if (el.quebra) no.classList.add('etq-quebra');
      no.dataset.campo = el.id;
      const linhas = String(textos?.[el.id] ?? el.texto ?? '').split('\n');
      for (const l of linhas) no.appendChild(h('span', null, l || '\u00a0'));
    }
    raiz.appendChild(no);
  }
  return raiz;
}

/** Algum texto passou do espaco do modelo? (medido no proprio desenho, ja na tela) */
export function textosQueNaoCabem(desenho) {
  const fora = [];
  for (const no of desenho.querySelectorAll('.etq-texto')) {
    if (no.scrollWidth > no.clientWidth + 1 || no.scrollHeight > no.clientHeight + 1) fora.push(no.dataset.campo);
  }
  return fora;
}

/** Folha A4 com as copias do modelo (mesma medida e espacamento do arquivo oficial). */
export function folhaDeEtiquetas(modelo, textos, urls, copias) {
  const folha = h('div', { class: 'folha-etiquetas' });
  const f = modelo.folha || {};
  folha.style.paddingTop = mm(f.margem_sup_mm ?? 10);
  folha.style.paddingLeft = mm(f.margem_esq_mm ?? 10);
  for (let i = 0; i < copias; i++) {
    const e = desenharEtiqueta(modelo, textos, urls);
    if (i) e.style.marginTop = mm(f.espaco_mm ?? 3);
    folha.appendChild(e);
  }
  return folha;
}

/** Medida para exibir: "18,3 × 3,0 cm" */
export function medidaTexto(largura, altura, unidade = 'cm') {
  const f = (v) => (unidade === 'mm' ? Math.round(v) : Math.round(v) / 10).toLocaleString('pt-BR', { maximumFractionDigits: 1 });
  return `${f(Number(largura))} × ${f(Number(altura))} ${unidade}`;
}
