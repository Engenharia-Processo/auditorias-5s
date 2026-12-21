// Painel publico: acompanhamento do programa de auditorias, sem login.
// Le somente as views publicas (andamento, setores, datas e - quando liberadas
// pela administracao - as notas). Nada de nomes de pessoas, observacoes ou fotos.
import { CONFIG } from './config.js';
import { dados, h, trocar, aviso, mensagemErro, fmtNota, fmtPct, fmtData, fmtCompetencia, classeNota, mascote, carregando, local, competenciaAtual } from './comum.js';

const raiz = document.getElementById('conteudo');
const CORES = ['#0F234E', '#D98816', '#4A6FB5', '#F2B765', '#1E8A5A', '#8A95AE'];
const STATUS = ['Concluído', 'Em andamento', 'Agendado', 'Não auditado'];
let unidades = [];
let linhas = [];
let graficos = [];
const el = {};

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

async function iniciar() {
  trocar(raiz, carregando());
  montarCabecalho();
  Chart.defaults.font.family = getComputedStyle(document.documentElement).fontFamily;
  Chart.defaults.color = '#5B6782';
  const { data, error } = await dados.de('vw_publico_unidades').campos('id, nome').ordenar('nome');
  if (error) throw error;
  unidades = data;
  montarTela();
  await carregar();
  setInterval(() => { if (document.visibilityState === 'visible') carregar(true); }, 2 * 60 * 1000);
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') carregar(true); });
}

function montarCabecalho() {
  const cab = document.getElementById('cabecalho');
  trocar(cab,
    h('div', { class: 'marca' }, h('img', { src: CONFIG.LOGO, alt: '' }), h('div', null, CONFIG.EMPRESA, h('small', null, 'Programa 5S · acompanhamento'))),
    h('nav', null, h('a', { href: 'publico.html', class: 'ativo', 'aria-current': 'page' }, 'Painel público')),
    h('div', { class: 'usuario' }, h('a', { class: 'botao botao-leve', href: 'index.html' }, 'Entrar')));
}

function montarTela() {
  const salvo = local.ler('filtros-publico', {});
  el.unidade = h('select', null, h('option', { value: '' }, 'Todas as unidades'), unidades.map((u) => h('option', { value: u.id }, u.nome)));
  el.mes = h('select');
  el.classif = h('select', null, h('option', { value: '' }, 'Todas'), ['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais'].map((c) => h('option', { value: c }, c)));
  el.status = h('select', null, h('option', { value: '' }, 'Todos'), STATUS.map((s) => h('option', { value: s }, s)));
  el.unidade.value = salvo.unidade || '';
  el.classif.value = salvo.classif || '';
  el.mesSalvo = salvo.mes;
  for (const c of [el.unidade, el.mes, el.classif, el.status]) c.addEventListener('change', () => { salvar(); desenhar(); });
  el.info = h('p', { class: 'sutil' });
  el.saida = h('div');
  trocar(raiz,
    h('section', { class: 'boas-vindas' }, mascote('', ''),
      h('div', null, h('h1', null, 'Acompanhe o programa 5S'),
        h('p', null, 'Andamento das auditorias do mês, setores auditados e desempenho das unidades. Atualiza sozinho.'))),
    h('section', { class: 'cartao' }, h('div', { class: 'filtros' },
      lbl('Unidade', el.unidade), lbl('Mês', el.mes), lbl('Classificação', el.classif), lbl('Status', el.status))),
    el.info, el.saida);
}

const lbl = (t, c) => h('label', null, t, c);
const salvar = () => local.gravar('filtros-publico', { unidade: el.unidade.value, mes: el.mes.value, classif: el.classif.value });

async function carregar(silencioso = false) {
  if (!silencioso) trocar(el.info, 'Atualizando...');
  try {
    const desde = new Date(); desde.setMonth(desde.getMonth() - 12, 1);
    const ini = `${desde.getFullYear()}-${String(desde.getMonth() + 1).padStart(2, '0')}-01`;
    const todos = [];
    for (let de = 0; de < 50000; de += 1000) {
      const { data, error } = await dados.de('vw_publico_setores').campos('*').maiorIgual('competencia', ini).ordenar('competencia').ordenar('setor').faixa(de, de + 999);
      if (error) throw error;
      todos.push(...data);
      if (data.length < 1000) break;
    }
    linhas = todos;
    const meses = [...new Set(linhas.map((l) => l.competencia))].sort().reverse();
    const atual = el.mes.value || el.mesSalvo || (meses.includes(competenciaAtual()) ? competenciaAtual() : meses[0]);
    trocar(el.mes, meses.map((m) => h('option', { value: m }, fmtCompetencia(m))));
    if (meses.includes(atual)) el.mes.value = atual;
    desenhar();
    trocar(el.info, `Atualizado às ${new Date().toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })}.`);
  } catch (e) {
    trocar(el.info, '');
    aviso('Não foi possível carregar o painel: ' + mensagemErro(e), 'erro', 8000);
  }
}

const media = (arr) => { const v = arr.filter((x) => x !== null && x !== undefined).map(Number); return v.length ? v.reduce((a, b) => a + b, 0) / v.length : null; };
const kpi = (r, v, d) => h('div', { class: 'kpi', title: d || null }, h('div', { class: 'rotulo' }, r), h('div', { class: 'valor' }, v));
const cartao = (t, ...c) => h('section', { class: 'cartao' }, t ? h('h2', null, t) : null, ...c);
const vazio = (t) => h('p', { class: 'vazio' }, t);

function grafico(tipo, dados, extra = {}, altura = 260) {
  const canvas = h('canvas', { role: 'img', 'aria-label': 'Gráfico' });
  const caixa = h('div', { class: 'grafico' }, canvas);
  caixa.style.height = `${altura}px`;
  requestAnimationFrame(() => graficos.push(new Chart(canvas, { type: tipo, data: dados,
    options: { responsive: true, maintainAspectRatio: false, animation: { duration: 250 }, plugins: { legend: { position: 'bottom', labels: { boxWidth: 12, usePointStyle: true } } }, ...extra } })));
  return caixa;
}

function resumo(l) {
  const previstas = l.filter((x) => x.status !== 'Não auditado').length;
  const concl = l.filter((x) => x.status === 'Concluído');
  const pub = concl.filter((x) => x.resultados_publicados);
  const c = pub.reduce((s, x) => s + Number(x.qtd_conforme || 0), 0);
  const nc = pub.reduce((s, x) => s + Number(x.qtd_nao_conforme || 0), 0);
  return { previstas, realizadas: concl.length, pendentes: l.filter((x) => ['Agendado', 'Em andamento'].includes(x.status)).length,
    conclusao: previstas ? concl.length / previstas : null, auditados: concl.length, naoAuditados: l.length - concl.length,
    nota: media(pub.map((x) => x.nota_final)), conf: c + nc ? c / (c + nc) : null, nc, publicado: l.some((x) => x.resultados_publicados) };
}

function desenhar() {
  for (const g of graficos) g.destroy();
  graficos = [];
  const mes = el.mes.value;
  const base = linhas.filter((x) => (!el.unidade.value || String(x.unidade_id) === el.unidade.value) && (!el.classif.value || x.classificacao === el.classif.value));
  const doMes = base.filter((x) => x.competencia === mes);
  const lista = doMes.filter((x) => !el.status.value || x.status === el.status.value);
  if (!doMes.length) { trocar(el.saida, cartao(null, mascote(), vazio('Ainda não há informações para este filtro.'))); return; }
  const r = resumo(doMes);
  const porUnidade = [...new Set(doMes.map((x) => x.unidade))].sort().map((u) => ({ u, ...resumo(doMes.filter((x) => x.unidade === u)) }));
  const concluidos = doMes.filter((x) => x.status === 'Concluído' && x.nota_final !== null).sort((a, b) => b.nota_final - a.nota_final);
  const meses = [...new Set(base.map((x) => x.competencia))].sort().slice(-12);

  trocar(el.saida,
    h('div', { class: 'kpis' },
      kpi('Auditorias previstas', String(r.previstas)), kpi('Realizadas', String(r.realizadas)), kpi('Pendentes', String(r.pendentes)),
      kpi('Conclusão do cronograma', fmtPct(r.conclusao)), kpi('Setores auditados', String(r.auditados)), kpi('Setores não auditados', String(r.naoAuditados)),
      kpi('Nota média', r.publicado ? fmtNota(r.nota) : 'Aguardando', 'Notas aparecem quando a administração libera o resultado do mês'),
      kpi('% conformidade', r.publicado ? fmtPct(r.conf) : 'Aguardando'), kpi('Não conformidades', r.publicado ? String(r.nc) : 'Aguardando')),
    !r.publicado ? h('p', { class: 'aviso-agenda' }, 'As notas deste mês ainda não foram liberadas. O andamento já pode ser acompanhado.') : null,
    !el.unidade.value ? h('div', { class: 'cards-unidades' }, porUnidade.map((x) => h('button', {
      class: 'card-unidade', onclick: () => { el.unidade.value = String(unidades.find((u) => u.nome === x.u)?.id || ''); salvar(); desenhar(); },
    }, h('strong', null, x.u),
    h('div', { class: 'barra', role: 'progressbar', 'aria-valuenow': Math.round((x.conclusao || 0) * 100), 'aria-valuemin': '0', 'aria-valuemax': '100' },
      h('span', { class: 'barra-preenchida', dataset: { pct: Math.round((x.conclusao || 0) * 100) } })),
    h('span', { class: 'sutil' }, `${x.realizadas} de ${x.previstas} auditorias · ${fmtPct(x.conclusao)}`),
    x.publicado ? h('span', { class: `nota ${classeNota(x.nota)}` }, fmtNota(x.nota)) : h('span', { class: 'sutil' }, 'Notas a liberar')))) : null,
    h('div', { class: 'graficos' },
      cartao('Andamento: programadas × realizadas', grafico('bar', {
        labels: porUnidade.map((x) => x.u),
        datasets: [{ label: 'Programadas', data: porUnidade.map((x) => x.previstas), backgroundColor: '#C9D2E6', borderRadius: 6 },
          { label: 'Realizadas', data: porUnidade.map((x) => x.realizadas), backgroundColor: '#0F234E', borderRadius: 6 }],
      }, { scales: { y: { beginAtZero: true, ticks: { precision: 0 } } } })),
      cartao('Conclusão por unidade', grafico('bar', {
        labels: porUnidade.map((x) => x.u),
        datasets: [{ label: '% concluído', data: porUnidade.map((x) => Math.round((x.conclusao || 0) * 100)), backgroundColor: '#D98816', borderRadius: 6 }],
      }, { indexAxis: 'y', scales: { x: { min: 0, max: 100 } } })),
      cartao('Desempenho dos setores auditados', concluidos.length ? grafico('bar', {
        labels: concluidos.slice(0, 20).map((x) => (el.unidade.value ? x.setor : `${x.setor} · ${x.unidade}`).slice(0, 32)),
        datasets: [{ label: 'Nota final', data: concluidos.slice(0, 20).map((x) => x.nota_final), borderRadius: 5,
          backgroundColor: concluidos.slice(0, 20).map((x) => (x.nota_final >= 9 ? '#1E8A5A' : x.nota_final >= 7 ? '#D98816' : '#C2362F')) }],
      }, { indexAxis: 'y', plugins: { legend: { display: false } }, scales: { x: { min: 0, max: 10 }, y: { ticks: { autoSkip: false, font: { size: 11 } } } } }, Math.max(240, Math.min(20, concluidos.length) * 26 + 60))
        : vazio('Notas ainda não liberadas.')),
      cartao('Conformidade', r.publicado && (r.conf !== null) ? grafico('doughnut', {
        labels: ['Conformidades', 'Não conformidades'],
        datasets: [{ data: [doMes.filter((x) => x.resultados_publicados).reduce((s, x) => s + Number(x.qtd_conforme || 0), 0), r.nc], backgroundColor: ['#1E8A5A', '#C2362F'] }],
      }) : vazio('Aguardando liberação das notas.')),
      cartao('Evolução mensal da nota média', grafico('line', {
        labels: meses.map(fmtCompetencia),
        datasets: [...new Set(base.map((x) => x.unidade))].sort().map((u, i) => ({
          label: u, borderColor: CORES[i % CORES.length], backgroundColor: CORES[i % CORES.length], tension: 0.3, spanGaps: true,
          data: meses.map((m) => media(base.filter((x) => x.unidade === u && x.competencia === m && x.resultados_publicados).map((x) => x.nota_final))) })),
      }, { scales: { y: { suggestedMin: 5, max: 10 } } })),
      cartao('Desempenho por classificação da área', grafico('bar', {
        labels: ['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais'],
        datasets: [{ label: 'Nota média', borderRadius: 6, backgroundColor: ['#4A6FB5', '#D98816', '#0F234E'],
          data: ['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais'].map((c) => media(doMes.filter((x) => x.classificacao === c && x.resultados_publicados).map((x) => x.nota_final))) }],
      }, { plugins: { legend: { display: false } }, scales: { y: { min: 0, max: 10 } } }))),
    cartao(`Setores · ${fmtCompetencia(mes)}`,
      h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
        h('thead', null, h('tr', null, ['Setor', 'Unidade', 'Classificação', 'Status', 'Data'].map((t) => h('th', null, t)),
          ['Nota', 'Nota final', 'Desempenho'].map((t) => h('th', { class: 'num' }, t)))),
        h('tbody', null, lista.sort((a, b) => STATUS.indexOf(a.status) - STATUS.indexOf(b.status) || a.setor.localeCompare(b.setor)).map((x) => h('tr', null,
          h('td', { 'data-rotulo': 'Setor' }, x.setor), h('td', { 'data-rotulo': 'Unidade' }, x.unidade), h('td', { 'data-rotulo': 'Classificação' }, x.classificacao),
          h('td', { 'data-rotulo': 'Status' }, h('span', { class: `etiqueta situacao-${x.status.replace(/\s/g, '')}` }, x.status)),
          h('td', { 'data-rotulo': 'Data' }, x.data_realizacao ? fmtData(x.data_realizacao) : x.data_programada ? `prevista ${fmtData(x.data_programada)}` : '—'),
          h('td', { class: 'num', 'data-rotulo': 'Nota' }, x.nota !== null ? fmtNota(x.nota) : '—'),
          h('td', { class: 'num', 'data-rotulo': 'Nota final' }, x.nota_final !== null ? h('span', { class: `nota ${classeNota(x.nota_final)}`, title: Number(x.penalizacao) ? `Penalização coletiva: −${fmtNota(x.penalizacao)}` : null }, fmtNota(x.nota_final)) : '—'),
          h('td', { class: 'num', 'data-rotulo': 'Desempenho' }, x.desempenho || '—'))))))),
    cartao('Comparativo entre meses', h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
      h('thead', null, h('tr', null, h('th', null, 'Mês'), ['Previstas', 'Realizadas', 'Conclusão', 'Nota média'].map((t) => h('th', { class: 'num' }, t)))),
      h('tbody', null, [...meses].reverse().map((m) => { const rm = resumo(base.filter((x) => x.competencia === m)); return h('tr', null,
        h('td', { 'data-rotulo': 'Mês' }, fmtCompetencia(m)), h('td', { class: 'num', 'data-rotulo': 'Previstas' }, String(rm.previstas)),
        h('td', { class: 'num', 'data-rotulo': 'Realizadas' }, String(rm.realizadas)), h('td', { class: 'num', 'data-rotulo': 'Conclusão' }, fmtPct(rm.conclusao)),
        h('td', { class: 'num', 'data-rotulo': 'Nota média' }, rm.publicado ? fmtNota(rm.nota) : 'a liberar')); }))))));

  // largura das barras de progresso (via CSSOM, permitido pela CSP)
  for (const b of el.saida.querySelectorAll('.barra-preenchida')) b.style.width = `${b.dataset.pct}%`;
}
