// =====================================================================
// IMPRESSAO E EXPORTACAO EM PDF (Painel Publico e Padroes 5S)
// O documento e montado numa area propria (#area-impressao) e impresso pelo
// navegador. "Exportar PDF" usa a mesma folha e o destino "Salvar como PDF"
// da janela de impressao (funciona no computador e no celular, sem enviar
// nada a outro servidor).
// Tamanho e orientacao da folha: classes pagina-retrato, pagina-paisagem e
// pagina-etiqueta (paginas nomeadas no app.css).
// =====================================================================
import { CONFIG } from './config.js';
import { h, trocar, aviso, fmtNota, fmtData, fmtCompetencia } from './comum.js';

let area = null;

/** Imprime (ou exporta) o conteudo. pagina: 'retrato' | 'paisagem' | 'etiqueta' */
export function imprimirDocumento(conteudo, { pagina = 'retrato', titulo = 'Documento', exportar = false } = {}) {
  if (!area) { area = h('div', { id: 'area-impressao', 'aria-hidden': 'true' }); document.body.appendChild(area); }
  trocar(area, h('div', { class: `pagina-${pagina}` }, conteudo));
  const tituloAntes = document.title;
  // nome sugerido do arquivo PDF
  document.title = titulo.replace(/[\\/:*?"<>|#&']+/g, ' ').replace(/\s+/g, ' ').trim().slice(0, 120);
  document.body.classList.add('imprimindo');
  if (exportar) aviso('Na janela que abrir, escolha "Salvar como PDF" como destino.', 'info', 7000);
  // a classe so vale para a impressao (na tela nao muda nada): sai no afterprint.
  // Onde o navegador nao avisa o fim (alguns celulares), o titulo volta no proximo toque na tela.
  const fim = () => {
    document.body.classList.remove('imprimindo');
    document.title = tituloAntes;
    window.removeEventListener('afterprint', fim);
    document.removeEventListener('pointerdown', voltarTitulo);
  };
  const voltarTitulo = () => { document.title = tituloAntes; };
  window.addEventListener('afterprint', fim);
  document.addEventListener('pointerdown', voltarTitulo, { once: true });
  // espera as imagens da folha carregarem antes de abrir a janela de impressao
  const imgs = [...area.querySelectorAll('img')].filter((i) => !i.complete);
  Promise.all(imgs.map((i) => new Promise((ok) => { i.addEventListener('load', ok, { once: true }); i.addEventListener('error', ok, { once: true }); setTimeout(ok, 8000); })))
    .then(() => requestAnimationFrame(() => window.print()));
}

export const MSG_BLOQUEIO = 'A impressão e exportação estarão disponíveis após a conclusão de todas as auditorias previstas para o período.';

/** Detalhe do bloqueio a partir das linhas de liberacao (publico_liberacao_impressao). */
export function situacaoLiberacao(linhas) {
  if (!linhas.length) return { liberado: false, detalhe: 'Não há avaliações previstas no período escolhido.' };
  const of = linhas.reduce((s, l) => s + Number(l.faltam_oficiais || 0), 0);
  const au = linhas.reduce((s, l) => s + Number(l.faltam_autoauditorias || 0), 0);
  const prev = linhas.reduce((s, l) => s + Number(l.previstas || 0), 0);
  const conc = linhas.reduce((s, l) => s + Number(l.concluidas || 0), 0);
  if (linhas.every((l) => l.liberado)) return { liberado: true, detalhe: `Período concluído (${conc} de ${prev} avaliações).` };
  const partes = [];
  if (of) partes.push(`${of} auditoria${of > 1 ? 's' : ''} oficia${of > 1 ? 'is' : 'l'} programada${of > 1 ? 's' : ''}`);
  if (au) partes.push(`${au} autoauditoria${au > 1 ? 's' : ''} de área de suporte`);
  const faltam = of + au;
  const semPub = linhas.filter((l) => !l.resultados_publicados && !Number(l.faltam_oficiais) && !Number(l.faltam_autoauditorias)).length;
  let detalhe = faltam ? `${faltam > 1 ? 'Faltam' : 'Falta'} ${faltam} avaliaç${faltam > 1 ? 'ões obrigatórias' : 'ão obrigatória'}: ${partes.join(' e ')} (${conc} de ${prev} concluídas). Veja quais na aba Andamento do mês.` : '';
  if (semPub) detalhe += `${detalhe ? ' ' : ''}O resultado do mês ainda não foi liberado pela administração.`;
  if (!prev) detalhe = 'Não há avaliações previstas no período escolhido.';
  return { liberado: false, detalhe };
}

const RES = { C: 'Conforme', NC: 'Não conforme', NA: 'N/A' };

/** Documento da auditoria (sem fotografias). d = resposta de publico_documento_auditoria */
export function documentoAuditoria(d) {
  const secoes = [];
  for (const it of d.itens || []) { const s = secoes.at(-1); if (s && s.nome === it.secao) s.itens.push(it); else secoes.push({ nome: it.secao, itens: [it] }); }
  const ncs = (d.itens || []).map((it, i) => ({ ...it, n: i + 1 })).filter((it) => it.resultado === 'NC');
  const obsCol = d.completo;
  let n = 0;
  return h('article', { class: 'doc doc-auditoria' },
    h('header', { class: 'doc-topo' },
      h('div', null, h('strong', null, `Programa 5S · ${CONFIG.EMPRESA}`), h('div', { class: 'sutil' }, 'Registro de avaliação · documento gerado pelo app Auditorias 5S')),
      h('span', { class: `doc-tipo ${d.tipo === 'AUTOAUDITORIA' ? 'doc-tipo-auto' : ''}` }, d.tipo)),
    h('dl', { class: 'doc-dados' },
      par('Unidade', d.unidade), par('Setor', `${d.setor} · ${d.classificacao}`), par('Período', fmtCompetencia(d.competencia)),
      par('Data da realização', fmtData(d.data)),
      par(d.rotulo_pessoa, d.completo ? (d.pessoa || '—') : 'não exibido no Painel Público'),
      par('Formulário', `${d.checklist || 'Checklist do setor'} · ${(d.itens || []).length} itens`)),
    h('section', { class: 'doc-resultado' },
      h('div', null, h('span', { class: 'sutil' }, 'Resultado final'), h('strong', { class: 'doc-nota' }, fmtNota(d.nota_final))),
      h('div', null, `${d.qtd_conforme} Conformes · ${d.qtd_nao_conforme} Não conformes · ${d.qtd_na} N/A`,
        d.tipo !== 'AUTOAUDITORIA' && Number(d.penalizacao) ? h('div', null, `Nota da auditoria ${fmtNota(d.nota)} · penalização coletiva −${fmtNota(d.penalizacao)}`) : null,
        h('div', { class: 'sutil' }, 'Critério: nota = Conformes ÷ (Conformes + Não conformes) × 10. N/A não entra na conta.'))),
    h('table', { class: 'doc-tabela' },
      h('thead', null, h('tr', null, h('th', null, 'Nº'), h('th', null, 'Item avaliado'), h('th', null, 'Resposta'), obsCol ? h('th', null, 'Observação') : null)),
      h('tbody', null, secoes.map((s) => [
        h('tr', { class: 'doc-secao' }, h('td', { colspan: obsCol ? '4' : '3' }, s.nome)),
        s.itens.map((it) => { n += 1; return h('tr', null, h('td', null, String(n)), h('td', null, it.texto),
          h('td', { class: `doc-res doc-res-${it.resultado}` }, RES[it.resultado] || it.resultado), obsCol ? h('td', null, it.observacao || '') : null); })]))),
    h('section', { class: 'doc-bloco' }, h('h3', null, `Não conformidades identificadas (${ncs.length})`),
      ncs.length ? h('ul', null, ncs.map((it) => h('li', null, `Item ${it.n} · ${it.texto}${obsCol && it.observacao ? ` — ${it.observacao}` : ''}`))) : h('p', null, 'Nenhuma não conformidade.')),
    h('section', { class: 'doc-bloco' }, h('h3', null, 'Observações gerais'),
      h('p', null, d.completo ? (d.observacoes || 'Sem observações.') : 'Não exibidas no Painel Público. Disponíveis no app, com login.')),
    h('footer', { class: 'doc-rodape' }, `Fotografias anexadas não fazem parte deste documento. Nº do registro: ${d.numero}. Gerado em ${new Date().toLocaleString('pt-BR')}.`));
}
const par = (t, v) => [h('dt', null, t), h('dd', null, v)];

/**
 * Relatorio de indicadores (A4 paisagem): cabecalho com filtros e data,
 * os indicadores exatamente como estao no painel e o PLANO DE ACAO (4 linhas).
 */
export function documentoIndicadores({ titulo, filtros, conteudo }) {
  const copia = conteudo.cloneNode(true);
  // graficos: a copia do canvas vem vazia; vira imagem do grafico desenhado
  const origem = [...conteudo.querySelectorAll('canvas')];
  [...copia.querySelectorAll('canvas')].forEach((c, i) => {
    try { const img = h('img', { src: origem[i].toDataURL('image/png'), alt: 'Gráfico', class: 'doc-grafico' }); c.replaceWith(img); } catch { /* grafico indisponivel */ }
  });
  for (const b of copia.querySelectorAll('select, input, .nao-imprimir')) b.remove();
  // cartoes clicaveis do painel viram blocos comuns (mesmo conteudo)
  for (const b of copia.querySelectorAll('button')) { const s = h('div', { class: b.className }); s.append(...b.childNodes); b.replaceWith(s); }
  // barras de progresso: a largura vem do CSSOM e nao e copiada
  const barrasO = [...conteudo.querySelectorAll('.barra-preenchida')];
  [...copia.querySelectorAll('.barra-preenchida')].forEach((b, i) => { b.style.width = barrasO[i]?.style.width || '0%'; });
  return h('article', { class: 'doc doc-indicadores' },
    h('header', { class: 'doc-topo' },
      h('div', null, h('strong', null, `Programa 5S · ${titulo}`),
        h('div', { class: 'sutil' }, `${filtros.join(' · ')} · Gerado em ${new Date().toLocaleString('pt-BR')}`))),
    copia,
    h('section', { class: 'doc-plano' }, h('h3', null, 'PLANO DE AÇÃO'),
      h('table', { class: 'doc-tabela' }, h('thead', null, h('tr', null, h('th', null, 'Nº'), h('th', null, 'Ação / Descrição'))),
        h('tbody', null, [1, 2, 3, 4].map((i) => h('tr', null, h('td', null, String(i)), h('td', null, '\u00a0')))))));
}
