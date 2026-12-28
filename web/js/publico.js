// Painel publico: acompanhamento e resultados do programa de auditorias, sem login.
// Le somente as views publicas (andamento, setores, datas e - quando liberadas
// pela administracao - as notas). Nada de nomes de pessoas, observacoes ou fotos.
// Somente leitura. Abas: andamento do mes, notas setoriais, resultados mensais e trimestrais.
import { CONFIG } from './config.js';
import { dados, h, trocar, aviso, mensagemErro, fmtNota, fmtPct, fmtData, fmtCompetencia, classeNota, mascote, carregando, local, competenciaAtual } from './comum.js';
import { registrarValoresNosGraficos } from './graficos.js';
import { imprimirDocumento, documentoAuditoria, documentoIndicadores, situacaoLiberacao, MSG_BLOQUEIO } from './impressao.js';

registrarValoresNosGraficos();

const raiz = document.getElementById('conteudo');
const CORES = ['#0F234E', '#D98816', '#4A6FB5', '#F2B765', '#1E8A5A', '#8A95AE'];
const STATUS = ['Concluído', 'Em andamento', 'Agendado', 'Não auditado'];
let unidades = [];
let linhas = [];
let graficos = [];
let aba = 'andamento';
const el = {};
const ABAS = [['andamento', 'Andamento do mês'], ['setoriais', 'Notas setoriais'], ['mensal', 'Resultados mensais'], ['trimestral', 'Resultados trimestrais'], ['historico', 'Histórico']];
const TRI = ['1º trimestre (jan–mar)', '2º trimestre (abr–jun)', '3º trimestre (jul–set)', '4º trimestre (out–dez)'];
const triDe = (c) => Math.floor((Number(c.slice(5, 7)) - 1) / 3) + 1;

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
    h('nav', null, h('a', { href: 'publico.html', class: 'ativo', 'aria-current': 'page' }, 'Painel público'),
      h('a', { href: 'autoauditoria.html', class: 'destaque-auto' }, 'Realizar autoauditoria'),
      h('a', { href: 'padroes.html', class: 'destaque-auto' }, 'Padrões 5S')),
    h('div', { class: 'usuario' }, h('a', { class: 'botao botao-leve', href: 'index.html' }, 'Entrar')));
}

function montarTela() {
  const salvo = local.ler('filtros-publico', {});
  el.unidade = h('select', null, h('option', { value: '' }, 'Todas as unidades'), unidades.map((u) => h('option', { value: u.id }, u.nome)));
  const anoHoje = new Date().getFullYear();
  el.ano = h('select', null, Array.from({ length: 5 }, (_, i) => anoHoje - i).map((a) => h('option', { value: a }, String(a))));
  el.ano.value = String(salvo.ano || anoHoje);
  el.mes = h('select');
  el.tri = h('select', null, TRI.map((t, i) => h('option', { value: i + 1 }, t)));
  el.tri.value = String(salvo.tri || Math.floor(new Date().getMonth() / 3) + 1);
  el.classif = h('select', null, h('option', { value: '' }, 'Todas'), ['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais'].map((c) => h('option', { value: c }, c)));
  el.status = h('select', null, h('option', { value: '' }, 'Todos'), STATUS.map((s) => h('option', { value: s }, s)));
  el.unidade.value = salvo.unidade || '';
  el.classif.value = salvo.classif || '';
  el.mesSalvo = salvo.mes;
  for (const c of [el.unidade, el.mes, el.tri, el.classif, el.status]) c.addEventListener('change', () => { salvar(); desenhar(); });
  el.ano.addEventListener('change', () => { salvar(); el.mesSalvo = null; trocar(el.mes); carregar(); });
  el.info = h('p', { class: 'sutil' });
  el.docs = h('div', { class: 'barra-documentos nao-imprimir' });
  el.saida = h('div');
  el.cxMes = lbl('Mês', el.mes); el.cxTri = lbl('Trimestre', el.tri); el.cxStatus = lbl('Status', el.status);
  const botoes = ABAS.map(([id, nome]) => h('button', { class: 'botao', role: 'tab', 'aria-selected': String(id === aba), dataset: { aba: id },
    onclick: () => { aba = id; for (const b of botoes) b.setAttribute('aria-selected', String(b.dataset.aba === id)); desenhar(); } }, nome));
  el.abas = h('div', { class: 'abas', role: 'tablist' }, botoes);
  trocar(raiz,
    h('section', { class: 'boas-vindas' }, mascote('', ''),
      h('div', null, h('h1', null, 'Acompanhe o programa 5S'),
        h('p', null, 'Andamento das auditorias, notas setoriais e resultados mensais e trimestrais das unidades. Somente consulta; atualiza sozinho.'))),
    h('section', { class: 'cartao' }, h('div', { class: 'filtros' },
      lbl('Unidade', el.unidade), lbl('Ano', el.ano), el.cxMes, el.cxTri, lbl('Classificação', el.classif), el.cxStatus),
      h('div', { class: 'acoes' }, h('button', { class: 'botao', type: 'button', onclick: limparFiltros }, 'Limpar filtros'))),
    el.abas, el.docs, el.info, el.saida);
}

const lbl = (t, c) => h('label', null, t, c);

// Farol da origem do resultado: Auditoria oficial do mes (prevalece) ou Autoauditoria (provisoria)
function marcadorOrigem(x) {
  if (!x.origem_resultado) return h('span', { class: 'sutil' }, '—');
  const oficial = x.origem_resultado === 'Auditoria oficial do mês';
  return h('span', { class: `farol ${oficial ? 'farol-oficial' : 'farol-auto'}`, title: oficial ? 'Resultado oficial do mês'
    : `Autoauditoria em ${fmtData(x.data_auto)}${x.qtd_auto > 1 ? ` (${x.qtd_auto} no mês)` : ''}: resultado provisório até a Auditoria oficial do mês` },
    oficial ? 'Auditoria oficial do mês' : 'Autoauditoria');
}

// Autoauditorias realizadas x Auditorias oficiais programadas no cronograma, por unidade
function graficoAutoauditorias(doMes) {
  const us = [...new Set(doMes.map((x) => x.unidade))].sort();
  if (!us.length) return vazio('Sem informações para este filtro.');
  const auto = us.map((u) => doMes.filter((x) => x.unidade === u).reduce((s, x) => s + Number(x.qtd_auto || 0), 0));
  const prog = us.map((u) => doMes.filter((x) => x.unidade === u && x.data_programada).length);
  const sup = us.map((u) => doMes.filter((x) => x.unidade === u && x.classificacao === 'Áreas de Suporte'));
  const cumpr = sup.map((g) => (g.length ? g.filter((x) => x.qtd_auto > 0).length / g.length : null));
  return h('div', null,
    grafico('bar', { labels: us, datasets: [
      { label: 'Autoauditorias realizadas', data: auto, backgroundColor: '#D98816', borderRadius: 6 },
      { label: 'Auditorias oficiais programadas', data: prog, backgroundColor: '#0F234E', borderRadius: 6 }] }, { scales: { y: { beginAtZero: true, ticks: { precision: 0 } } } }),
    h('p', { class: 'sutil' }, us.map((u, i) => `${u}: ${sup[i].filter((x) => x.qtd_auto > 0).length} de ${sup[i].length} áreas de suporte com autoauditoria (${fmtPct(cumpr[i])})`).join(' · ')));
}

// ---------------------------------------------------------------- historico (autoauditorias e oficiais)
async function abaHistorico() {
  trocar(el.saida, carregando());
  let q = dados.de('vw_publico_historico').campos('unidade_id, unidade, setor, classificacao, competencia, data_realizacao, identificacao, nota, nota_a_liberar, documento_id')
    .maiorIgual('competencia', `${el.ano.value}-01-01`).menorIgual('competencia', `${el.ano.value}-12-01`);
  if (el.unidade.value) q = q.igual('unidade_id', Number(el.unidade.value));
  if (el.classif.value) q = q.igual('classificacao', el.classif.value);
  if (el.mes.value) q = q.igual('competencia', el.mes.value);
  const [{ data, error }, libs] = await Promise.all([q.ordenar('data_realizacao', { desc: true }).limite(2000), lerLiberacoes().catch(() => [])]);
  if (aba !== 'historico') return;
  if (error) { trocar(el.saida, h('p', { class: 'erro' }, mensagemErro(error))); return; }
  const liberado = new Set(libs.filter((l) => l.liberado).map((l) => `${l.unidade_id}|${l.competencia}`));
  const tipo = h('select', { 'aria-label': 'Origem' }, h('option', { value: '' }, 'Autoauditorias e oficiais'),
    h('option', { value: 'Autoauditoria' }, 'Só autoauditorias'), h('option', { value: 'Auditoria oficial do mês' }, 'Só auditorias oficiais'));
  const corpo = h('div');
  const desenharLista = () => {
    const l = data.filter((x) => !tipo.value || x.identificacao === tipo.value);
    trocar(corpo, tabela([['Data'], ['Unidade'], ['Setor'], ['Classificação'], ['Origem do resultado'], ['Nota', true], ['Documento']],
      l.map((x) => h('tr', null, td('Data', fmtData(x.data_realizacao)), td('Unidade', x.unidade), td('Setor', x.setor), td('Classificação', x.classificacao),
        td('Origem do resultado', marcadorOrigem({ origem_resultado: x.identificacao, data_auto: x.data_realizacao, qtd_auto: 1 })),
        td('Nota', x.nota !== null ? fmtNota(x.nota) : x.nota_a_liberar ? 'a liberar' : '—', true),
        td('Documento', liberado.has(`${x.unidade_id}|${x.competencia}`)
          ? h('div', { class: 'doc-botoes' }, h('button', { class: 'botao', type: 'button', onclick: () => documento(x, false) }, 'Imprimir auditoria'),
            h('button', { class: 'botao', type: 'button', onclick: () => documento(x, true) }, 'Exportar auditoria'))
          : h('span', { class: 'sutil', title: MSG_BLOQUEIO }, 'Bloqueado até concluir o mês'))))));
  };
  tipo.addEventListener('change', desenharLista);
  desenharLista();
  trocar(el.saida, cartao(`Histórico de autoauditorias e auditorias oficiais · ${el.mes.value ? fmtCompetencia(el.mes.value) : el.ano.value}`,
    h('p', { class: 'sutil' }, 'A Auditoria oficial do mês prevalece no resultado do mês. As autoauditorias continuam guardadas para consulta. Notas oficiais aparecem quando liberadas pela administração.'),
    h('p', { class: 'sutil' }, `Imprimir e exportar a auditoria: liberados quando todas as avaliações previstas do mês estão concluídas e o resultado do mês foi liberado. ${MSG_BLOQUEIO} O documento não traz fotografias e, sem login, não traz nomes nem observações.`),
    lbl('Origem', tipo), corpo));
}
// Limpar filtros: todas as unidades, ano e trimestre atuais, mes mais recente e o resto em "Todos"
function limparFiltros() {
  local.apagar('filtros-publico');
  el.unidade.value = ''; el.classif.value = ''; el.status.value = '';
  el.ano.value = String(new Date().getFullYear());
  el.tri.value = String(Math.floor(new Date().getMonth() / 3) + 1);
  el.mesSalvo = null; trocar(el.mes);
  carregar();
}
const salvar = () => local.gravar('filtros-publico', { unidade: el.unidade.value, ano: el.ano.value, mes: el.mes.value, tri: el.tri.value, classif: el.classif.value });

let carga = 0;
async function carregar(silencioso = false) {
  const minha = ++carga;   // so a carga mais recente desenha (troca rapida de ano)
  if (!silencioso) trocar(el.info, 'Atualizando...');
  try {
    // ano escolhido + ano anterior (comparativos com meses e trimestres anteriores)
    const ano = Number(el.ano.value);
    const ini = `${ano - 1}-01-01`; const fim = `${ano}-12-01`;
    const todos = [];
    for (let de = 0; de < 50000; de += 1000) {
      const { data, error } = await dados.de('vw_publico_setores').campos('*').maiorIgual('competencia', ini).menorIgual('competencia', fim).ordenar('competencia').ordenar('setor').faixa(de, de + 999);
      if (error) throw error;
      todos.push(...data);
      if (data.length < 1000) break;
    }
    if (minha !== carga) return;
    linhas = todos;
    const meses = [...new Set(linhas.map((l) => l.competencia))].filter((m) => m.startsWith(el.ano.value)).sort().reverse();
    const atual = el.mes.value || el.mesSalvo || (meses.includes(competenciaAtual()) ? competenciaAtual() : meses[0]);
    // "Todos os meses" so vale na aba Historico (as outras abas mostram um mes)
    el.opTodosMeses = h('option', { value: '' }, 'Todos os meses');
    trocar(el.mes, el.opTodosMeses, meses.map((m) => h('option', { value: m }, fmtCompetencia(m))));
    el.mesPadrao = meses.includes(atual) ? atual : (meses[0] || '');
    el.mes.value = el.mes.value === '' && aba === 'historico' ? '' : el.mesPadrao;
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
  el.cxMes.hidden = !['andamento', 'mensal', 'historico'].includes(aba);
  el.cxTri.hidden = aba !== 'trimestral';
  el.cxStatus.hidden = aba !== 'andamento';
  if (el.opTodosMeses) {
    el.opTodosMeses.hidden = aba !== 'historico'; el.opTodosMeses.disabled = aba !== 'historico';
    if (aba !== 'historico' && !el.mes.value && el.mesPadrao) el.mes.value = el.mesPadrao;
  }
  atualizarBarraDocumentos();
  if (aba === 'setoriais') return abaSetoriais();
  if (aba === 'mensal') return abaMensal();
  if (aba === 'trimestral') return abaTrimestral();
  if (aba === 'historico') return abaHistorico();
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
      cartao(`Autoauditorias realizadas × Auditorias do mês · ${fmtCompetencia(mes)}`, graficoAutoauditorias(doMes)),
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
        h('thead', null, h('tr', null, ['Setor', 'Unidade', 'Classificação', 'Origem do resultado', 'Status', 'Data'].map((t) => h('th', null, t)),
          ['Nota', 'Nota final', 'Desempenho'].map((t) => h('th', { class: 'num' }, t)))),
        h('tbody', null, lista.sort((a, b) => STATUS.indexOf(a.status) - STATUS.indexOf(b.status) || a.setor.localeCompare(b.setor)).map((x) => h('tr', null,
          h('td', { 'data-rotulo': 'Setor' }, x.setor), h('td', { 'data-rotulo': 'Unidade' }, x.unidade), h('td', { 'data-rotulo': 'Classificação' }, x.classificacao),
          h('td', { 'data-rotulo': 'Origem do resultado' }, marcadorOrigem(x)),
          h('td', { 'data-rotulo': 'Status' }, h('span', { class: `etiqueta situacao-${x.status.replace(/\s/g, '')}` }, x.status)),
          h('td', { 'data-rotulo': 'Data' }, x.data_realizacao ? fmtData(x.data_realizacao) : x.data_programada ? `prevista ${fmtData(x.data_programada)}` : '—'),
          h('td', { class: 'num', 'data-rotulo': 'Nota' }, x.nota !== null ? fmtNota(x.nota)
            : x.origem_resultado === 'Autoauditoria' && x.nota_auto !== null ? h('span', { class: 'nota-provisoria', title: 'Autoauditoria: resultado provisório até a Auditoria oficial do mês' }, fmtNota(x.nota_auto)) : '—'),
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

// =====================================================================
// RESULTADOS (somente meses com notas liberadas; Auditoria do Mes concluida)
// =====================================================================
const fUn = (x) => (!el.unidade.value || String(x.unidade_id) === el.unidade.value) && (!el.classif.value || x.classificacao === el.classif.value);
const publicados = () => linhas.filter((x) => fUn(x) && x.status === 'Concluído' && x.resultados_publicados && x.nota_final !== null);
const doAno = (l, ano = el.ano.value) => l.filter((x) => x.competencia.startsWith(String(ano)));
const notaSp = (n) => (n === null || n === undefined ? '—' : h('span', { class: `nota ${classeNota(n)}` }, fmtNota(n)));
const desempenho = (n) => (n === null ? '—' : n >= 9 ? 'Excelente' : n >= 8 ? 'Bom' : n >= 7 ? 'Regular' : 'Precisa melhorar');
const rotSetor = (x) => (el.unidade.value ? x.setor : `${x.setor} · ${x.unidade}`);
const td = (r, v, num) => h('td', { 'data-rotulo': r, class: num ? 'num' : null }, v);
function tabela(cab, linhasT) {
  if (!linhasT.length) return vazio('Nenhum resultado liberado para este filtro.');
  return h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
    h('thead', null, h('tr', null, cab.map(([t, n]) => h('th', { class: n ? 'num' : null }, t)))), h('tbody', null, linhasT)));
}

// Indicadores de um conjunto de resultados
function indicadores(l) {
  const c = l.reduce((s, x) => s + Number(x.qtd_conforme || 0), 0);
  const nc = l.reduce((s, x) => s + Number(x.qtd_nao_conforme || 0), 0);
  const porSetor = [...agrupar(l, 'setor_id').values()].map((g) => media(g.map((x) => x.nota_final)));
  return { geral: media(l.map((x) => x.nota_final)), setorial: media(porSetor), setores: porSetor.length, auditorias: l.length, c, nc, conf: c + nc ? c / (c + nc) : null };
}
function agrupar(lista, chave) {
  const m = new Map();
  for (const x of lista) { const k = typeof chave === 'function' ? chave(x) : x[chave]; if (!m.has(k)) m.set(k, []); m.get(k).push(x); }
  return m;
}
const kpisResultado = (r) => h('div', { class: 'kpis' },
  kpi('Nota geral média', fmtNota(r.geral), 'Média das notas finais de todas as auditorias do período'),
  kpi('Média das notas setoriais', fmtNota(r.setorial), 'Média das médias de cada setor'),
  kpi('Setores avaliados', String(r.setores)), kpi('Auditorias realizadas', String(r.auditorias)),
  kpi('Conformidades', String(r.c)), kpi('Não conformidades', String(r.nc)), kpi('% conformidade', fmtPct(r.conf)));
const avisoLiberacao = () => h('p', { class: 'sutil' }, 'Considera a Auditoria do Mês concluída e somente os meses com resultado liberado pela administração.');

function porSetorTabela(l, colunas) {
  const linhasS = [...agrupar(l, 'setor_id').values()].map((g) => ({ x: g[0], orig: media(g.map((y) => y.nota)), fin: media(g.map((y) => y.nota_final)), n: g.length, g }))
    .sort((a, b) => b.fin - a.fin);
  return tabela([['Setor'], ['Unidade'], ['Classificação'], ['Nota original', true], ['Nota final', true], ['Desempenho'], ...(colunas || []).map((c) => [c.rotulo, true])],
    linhasS.map((s) => h('tr', null, td('Setor', s.x.setor), td('Unidade', s.x.unidade), td('Classificação', s.x.classificacao),
      td('Nota original', fmtNota(s.orig), true), td('Nota final', notaSp(s.fin), true), td('Desempenho', desempenho(s.fin)),
      ...(colunas || []).map((c) => td(c.rotulo, c.valor(s.g), true)))));
}
function porUnidadeTabela(l) {
  return tabela([['Unidade'], ['Nota geral média', true], ['Média setorial', true], ['Setores', true], ['Auditorias', true], ['% conformidade', true]],
    [...agrupar(l, 'unidade')].sort((a, b) => a[0].localeCompare(b[0])).map(([u, g]) => { const r = indicadores(g); return h('tr', null,
      td('Unidade', u), td('Nota geral média', notaSp(r.geral), true), td('Média setorial', fmtNota(r.setorial), true), td('Setores', String(r.setores), true),
      td('Auditorias', String(r.auditorias), true), td('% conformidade', fmtPct(r.conf), true)); }));
}
function graficoConformidade(r) {
  return (r.c + r.nc) ? grafico('doughnut', { labels: ['Conformidades', 'Não conformidades'], datasets: [{ data: [r.c, r.nc], backgroundColor: ['#1E8A5A', '#C2362F'] }] }) : vazio('Sem resultados liberados.');
}
function graficoSetores(l) {
  const ss = [...agrupar(l, 'setor_id').values()].map((g) => ({ nome: rotSetor(g[0]), n: media(g.map((x) => x.nota_final)) })).sort((a, b) => b.n - a.n).slice(0, 25);
  return ss.length ? grafico('bar', { labels: ss.map((x) => x.nome.slice(0, 34)), datasets: [{ label: 'Nota final', data: ss.map((x) => x.n), borderRadius: 5,
    backgroundColor: ss.map((x) => (x.n >= 9 ? '#1E8A5A' : x.n >= 7 ? '#D98816' : '#C2362F')) }] },
  { indexAxis: 'y', plugins: { legend: { display: false } }, scales: { x: { min: 0, max: 10 }, y: { ticks: { autoSkip: false, font: { size: 11 } } } } }, Math.max(240, ss.length * 26 + 60)) : vazio('Sem resultados liberados.');
}
function graficoUnidades(l) {
  const us = [...agrupar(l, 'unidade')].sort((a, b) => a[0].localeCompare(b[0]));
  return us.length ? grafico('bar', { labels: us.map(([u]) => u), datasets: [
    { label: 'Nota original média', data: us.map(([, g]) => media(g.map((x) => x.nota))), backgroundColor: '#8A95AE', borderRadius: 6 },
    { label: 'Nota final média', data: us.map(([, g]) => media(g.map((x) => x.nota_final))), backgroundColor: '#0F234E', borderRadius: 6 }] },
  { scales: { y: { min: 0, max: 10 } } }) : vazio('Sem resultados liberados.');
}
const mesesDoAno = (ano) => Array.from({ length: 12 }, (_, i) => `${ano}-${String(i + 1).padStart(2, '0')}-01`);

// ---------------------------------------------------------------- notas setoriais
function abaSetoriais() {
  const P = doAno(publicados());
  if (!P.length) { trocar(el.saida, cartao(null, mascote(), vazio('Ainda não há notas liberadas para este filtro e ano.'))); return; }
  const meses = mesesDoAno(el.ano.value).filter((m) => P.some((x) => x.competencia === m));
  const r = indicadores(P);
  const evolucao = (g) => {
    const ord = [...g].sort((a, b) => a.competencia.localeCompare(b.competencia));
    if (ord.length < 2) return '—';
    const v = Number(ord.at(-1).nota_final) - Number(ord.at(-2).nota_final);
    return h('span', { class: v >= 0 ? 'positivo' : 'negativo' }, `${v >= 0 ? '+' : ''}${fmtNota(v)}`);
  };
  trocar(el.saida,
    avisoLiberacao(), kpisResultado(r),
    h('div', { class: 'graficos' },
      cartao(el.unidade.value ? 'Comparação entre os setores da unidade' : 'Comparação entre setores (25 maiores médias)', graficoSetores(P)),
      cartao('Evolução da nota média por classificação', grafico('line', { labels: meses.map(fmtCompetencia),
        datasets: ['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais'].map((c, i) => ({ label: c, borderColor: CORES[i], backgroundColor: CORES[i], tension: 0.3, spanGaps: true,
          data: meses.map((m) => media(P.filter((x) => x.classificacao === c && x.competencia === m).map((x) => x.nota_final))) })) },
      { scales: { y: { suggestedMin: 5, max: 10 } } }))),
    el.consolid = h('div'),
    cartao(`Notas setoriais · ${el.ano.value}`,
      h('p', { class: 'sutil' }, 'Nota original e nota final após penalizações; média de desempenho do ano, histórico mês a mês e evolução em relação à auditoria anterior.'),
      porSetorTabela(P, [
        ...meses.map((m) => ({ rotulo: fmtCompetencia(m), valor: (g) => { const x = g.find((y) => y.competencia === m); return x ? notaSp(x.nota_final) : '—'; } })),
        { rotulo: 'Evolução', valor: evolucao },
      ])));
  consolidacoesPublicas(meses);
}

async function consolidacoesPublicas(meses) {
  let q = dados.de('vw_publico_consolidacoes').campos('nome, unidade_id, unidade, competencia, nota, situacao')
    .maiorIgual('competencia', `${el.ano.value}-01-01`).menorIgual('competencia', `${el.ano.value}-12-01`);
  if (el.unidade.value) q = q.igual('unidade_id', Number(el.unidade.value));
  const { data } = await q.ordenar('competencia');
  if (!data?.length || !el.consolid) return;
  const grupos = [...agrupar(data, (x) => `${x.nome} · ${x.unidade}`)];
  trocar(el.consolid, cartao('Resultados consolidados',
    h('p', { class: 'sutil' }, 'Departamento Técnico = média das notas finais dos setores que o compõem. Fica pendente enquanto algum setor não tiver nota no mês.'),
    tabela([['Consolidação'], ...meses.map((m) => [fmtCompetencia(m), true])], grupos.map(([nome, g]) => h('tr', null, td('Consolidação', nome),
      ...meses.map((m) => { const x = g.find((y) => y.competencia === m); return td(fmtCompetencia(m), !x ? '—' : x.situacao === 'Definitiva' ? notaSp(x.nota) : h('span', { class: 'sutil' }, 'pendente'), true); }))))));
}

// ---------------------------------------------------------------- mensal
function abaMensal() {
  const mes = el.mes.value;
  if (!mes) { trocar(el.saida, cartao(null, mascote(), vazio('Ainda não há meses com informações neste ano.'))); return; }
  const P = publicados();
  const doMes = P.filter((x) => x.competencia === mes);
  const meses = mesesDoAno(el.ano.value);
  const r = indicadores(doMes);
  const anterior = (() => { const d = new Date(Number(mes.slice(0, 4)), Number(mes.slice(5, 7)) - 2, 1); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-01`; })();
  const rAnt = indicadores(P.filter((x) => x.competencia === anterior));
  const unidadesL = [...new Set(P.map((x) => x.unidade))].sort();
  trocar(el.saida,
    avisoLiberacao(),
    h('h2', null, `Resultados de ${mes ? fmtCompetencia(mes) : '—'}`),
    doMes.length ? kpisResultado(r) : h('p', { class: 'aviso-agenda' }, 'As notas deste mês ainda não foram liberadas.'),
    doMes.length && rAnt.geral !== null ? h('p', { class: 'sutil' }, `Mês anterior (${fmtCompetencia(anterior)}): nota geral ${fmtNota(rAnt.geral)} · variação `,
      h('strong', { class: r.geral - rAnt.geral >= 0 ? 'positivo' : 'negativo' }, `${r.geral - rAnt.geral >= 0 ? '+' : ''}${fmtNota(r.geral - rAnt.geral)}`)) : null,
    h('div', { class: 'graficos' },
      cartao('Média geral mensal', grafico('bar', { labels: meses.map(fmtCompetencia), datasets: [
        { label: 'Nota geral média', data: meses.map((m) => indicadores(P.filter((x) => x.competencia === m)).geral), backgroundColor: meses.map((m) => (m === mes ? '#D98816' : '#0F234E')), borderRadius: 5 }] },
      { plugins: { legend: { display: false } }, scales: { y: { min: 0, max: 10 } } })),
      cartao('Evolução mensal das notas por unidade', grafico('line', { labels: meses.map(fmtCompetencia),
        datasets: unidadesL.map((u, i) => ({ label: u, borderColor: CORES[i % CORES.length], backgroundColor: CORES[i % CORES.length], tension: 0.3, spanGaps: true,
          data: meses.map((m) => media(P.filter((x) => x.unidade === u && x.competencia === m).map((x) => x.nota_final))) })) },
      { scales: { y: { suggestedMin: 5, max: 10 } } })),
      cartao('Comparação entre unidades', graficoUnidades(doMes)),
      cartao('Conformidade do mês', graficoConformidade(r))),
    cartao('Resultado por unidade', porUnidadeTabela(doMes)),
    cartao('Resultado individual de cada setor', porSetorTabela(doMes)),
    cartao('Comparativo com os meses anteriores', tabela([['Mês'], ['Nota geral média', true], ['Média setorial', true], ['Setores', true], ['Auditorias', true], ['% conformidade', true]],
      meses.filter((m) => m <= mes).reverse().map((m) => { const rm = indicadores(P.filter((x) => x.competencia === m)); return h('tr', { class: m === mes ? 'destaque' : null },
        td('Mês', fmtCompetencia(m)), td('Nota geral média', rm.auditorias ? notaSp(rm.geral) : 'a liberar', true), td('Média setorial', rm.auditorias ? fmtNota(rm.setorial) : '—', true),
        td('Setores', String(rm.setores), true), td('Auditorias', String(rm.auditorias), true), td('% conformidade', fmtPct(rm.conf), true)); }))));
}

// ---------------------------------------------------------------- trimestral
function abaTrimestral() {
  const ano = el.ano.value; const t = Number(el.tri.value);
  const P = publicados();
  const doTri = doAno(P).filter((x) => triDe(x.competencia) === t);
  const r = indicadores(doTri);
  const tris = [1, 2, 3, 4];
  const unidadesL = [...new Set(P.map((x) => x.unidade))].sort();
  const deTri = (l, a, q) => l.filter((x) => x.competencia.startsWith(String(a)) && triDe(x.competencia) === q);
  const mesesTri = [0, 1, 2].map((i) => `${ano}-${String((t - 1) * 3 + 1 + i).padStart(2, '0')}-01`);
  trocar(el.saida,
    avisoLiberacao(),
    h('h2', null, `${TRI[t - 1]} de ${ano}`),
    doTri.length ? kpisResultado(r) : h('p', { class: 'aviso-agenda' }, 'Ainda não há notas liberadas neste trimestre.'),
    h('div', { class: 'graficos' },
      cartao('Média geral trimestral', grafico('bar', { labels: tris.map((q) => `${q}º tri`), datasets: [
        { label: `${ano - 1}`, data: tris.map((q) => indicadores(deTri(P, ano - 1, q)).geral), backgroundColor: '#C9D2E6', borderRadius: 5 },
        { label: `${ano}`, data: tris.map((q) => indicadores(deTri(P, ano, q)).geral), backgroundColor: tris.map((q) => (q === t ? '#D98816' : '#0F234E')), borderRadius: 5 }] },
      { scales: { y: { min: 0, max: 10 } } })),
      cartao('Comparação entre os trimestres por unidade', grafico('bar', { labels: tris.map((q) => `${q}º tri/${ano}`),
        datasets: unidadesL.map((u, i) => ({ label: u, backgroundColor: CORES[i % CORES.length], borderRadius: 5,
          data: tris.map((q) => indicadores(deTri(P, ano, q).filter((x) => x.unidade === u)).geral) })) },
      { scales: { y: { min: 0, max: 10 } } })),
      cartao('Evolução do desempenho no trimestre', grafico('line', { labels: mesesTri.map(fmtCompetencia),
        datasets: [{ label: 'Nota geral média', data: mesesTri.map((m) => indicadores(P.filter((x) => x.competencia === m)).geral), borderColor: '#D98816', backgroundColor: '#D98816', tension: 0.3, spanGaps: true, borderWidth: 3 },
          { label: 'Média setorial', data: mesesTri.map((m) => indicadores(P.filter((x) => x.competencia === m)).setorial), borderColor: '#0F234E', backgroundColor: '#0F234E', tension: 0.3, spanGaps: true }] },
      { scales: { y: { suggestedMin: 5, max: 10 } } })),
      cartao('Conformidade do trimestre', graficoConformidade(r))),
    cartao('Resultado por unidade', porUnidadeTabela(doTri)),
    cartao('Resultado individual de cada setor (média do trimestre)', porSetorTabela(doTri,
      mesesTri.map((m) => ({ rotulo: fmtCompetencia(m), valor: (g) => { const x = g.find((y) => y.competencia === m); return x ? notaSp(x.nota_final) : '—'; } })))));
}

// =====================================================================
// IMPRIMIR / EXPORTAR (v1.10): liberados so com todas as avaliacoes previstas
// do periodo concluidas e o resultado do mes liberado pela administracao.
// =====================================================================
let liberacoes = { chave: null, linhas: [], em: 0 };
async function lerLiberacoes() {
  const chave = `${el.ano.value}|${el.unidade.value}`;
  if (liberacoes.chave === chave && Date.now() - liberacoes.em < 60000) return liberacoes.linhas;
  const { data, error } = await dados.executar('publico_liberacao_impressao', { p_ano: Number(el.ano.value), p_unidade: el.unidade.value ? Number(el.unidade.value) : null, p_mes: null });
  if (error) throw error;
  liberacoes = { chave, linhas: data || [], em: Date.now() };
  return liberacoes.linhas;
}
function mesesDoEscopo() {
  const ano = el.ano.value;
  if (aba === 'andamento' || aba === 'mensal') return el.mes.value ? [el.mes.value] : [];
  if (aba === 'trimestral') { const t = Number(el.tri.value); return [0, 1, 2].map((i) => `${ano}-${String((t - 1) * 3 + 1 + i).padStart(2, '0')}-01`); }
  return mesesDoAno(ano).filter((m) => m <= competenciaAtual());
}
let barraVez = 0;
async function atualizarBarraDocumentos() {
  const vez = ++barraVez;
  if (aba === 'historico') { trocar(el.docs); return; }
  const meses = mesesDoEscopo();
  let linhasL = [];
  try { linhasL = (await lerLiberacoes()).filter((l) => meses.includes(l.competencia) && Number(l.previstas) > 0); } catch { linhasL = []; }
  if (vez !== barraVez) return;
  const sit = situacaoLiberacao(linhasL);
  const b1 = h('button', { class: 'botao', type: 'button', disabled: !sit.liberado, onclick: () => imprimirIndicadores(false) }, 'Imprimir indicadores');
  const b2 = h('button', { class: 'botao botao-primario', type: 'button', disabled: !sit.liberado, onclick: () => imprimirIndicadores(true) }, 'Exportar indicadores (PDF)');
  trocar(el.docs, b1, b2, sit.liberado ? h('span', { class: 'sutil' }, sit.detalhe)
    : h('p', { class: 'aviso-bloqueio', role: 'status' }, h('strong', null, MSG_BLOQUEIO), sit.detalhe));
}
function filtrosTexto() {
  const nomeAba = ABAS.find(([id]) => id === aba)?.[1] || '';
  const un = el.unidade.value ? el.unidade.selectedOptions[0]?.textContent : 'Todas as unidades';
  const periodo = aba === 'trimestral' ? `${TRI[Number(el.tri.value) - 1]} de ${el.ano.value}`
    : aba === 'setoriais' ? `Ano ${el.ano.value}` : el.mes.value ? fmtCompetencia(el.mes.value) : el.ano.value;
  const f = [`Unidade: ${un}`, `Período: ${periodo}`, `Classificação: ${el.classif.value || 'Todas'}`];
  if (aba === 'andamento') f.push(`Status: ${el.status.value || 'Todos'}`);
  return { nomeAba, filtros: [nomeAba, ...f] };
}
async function imprimirIndicadores(exportar) {
  // confere de novo no servidor antes de gerar (a situacao pode ter mudado)
  liberacoes.em = 0;
  const meses = mesesDoEscopo();
  const linhasL = (await lerLiberacoes().catch(() => [])).filter((l) => meses.includes(l.competencia) && Number(l.previstas) > 0);
  const sit = situacaoLiberacao(linhasL);
  if (!sit.liberado) { aviso(`${MSG_BLOQUEIO} ${sit.detalhe}`, 'erro', 8000); atualizarBarraDocumentos(); return; }
  const { nomeAba, filtros } = filtrosTexto();
  imprimirDocumento(documentoIndicadores({ titulo: `Relatório de indicadores · ${nomeAba}`, filtros, conteudo: el.saida }),
    { pagina: 'paisagem', titulo: `Indicadores 5S - ${nomeAba} - ${filtros[2].replace('Período: ', '')}`, exportar });
}
async function documento(x, exportar) {
  const { data, error } = await dados.executar('publico_documento_auditoria', { p_auditoria: x.documento_id });
  if (error) { aviso(mensagemErro(error), 'erro', 8000); return; }
  imprimirDocumento(documentoAuditoria(data), { pagina: 'retrato', titulo: `Auditoria 5S - ${x.setor} - ${fmtCompetencia(x.competencia)} - ${x.identificacao}`, exportar });
}
