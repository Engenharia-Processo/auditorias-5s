// Gestao e analise: indicadores do cronograma, notas setoriais, semestres,
// auditores, conformidade anual, recorrencia, penalizacoes e historico.
// Todos os numeros vem das views do banco, filtradas pela permissao do usuario.
import {
  dados, h, trocar, aviso, mensagemErro, exigirLogin, montarCabecalho, local, abrirModal,
  fmtNota, fmtPct, fmtData, fmtPontos, fmtCompetencia, classeNota, mostrarDetalheAuditoria, carregando, mascote, MESES_LONGOS,
  TELAS, lerConfigIndicadores, faixaDe,
} from './comum.js';
import { registrarValoresNosGraficos } from './graficos.js';

registrarValoresNosGraficos();

const raiz = document.getElementById('conteudo');
const CORES = ['#0F234E', '#D98816', '#4A6FB5', '#F2B765', '#1E8A5A', '#8A95AE', '#B36D0C', '#1B3470'];
const LOTE = 1000;

let perfil;
const ref = { unidades: [], setores: [], auditores: [], tipos: [], classificacoes: [] };
let D = { aud: [], perg: [], crono: [], pen: [], oc: [] };
let CFG = {};
let graficos = [];
let abaAtual = 'geral';
let carregandoAgora = false;
const el = {};

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

async function iniciar() {
  trocar(raiz, carregando());
  perfil = await exigirLogin(raiz, TELAS.gestao);
  if (!perfil) return;
  montarCabecalho(perfil, 'painel.html');
  Chart.defaults.font.family = getComputedStyle(document.documentElement).fontFamily;
  Chart.defaults.color = '#5B6782';

  const [u, s, a, t, c] = await Promise.all([
    dados.de('unidades').campos('id, nome').ordenar('nome'),
    dados.de('setores').campos('id, nome, unidade_id, classificacao, ativo').ordenar('nome'),
    dados.de('auditores').campos('id, nome, ativo').ordenar('nome'),
    dados.executar('tipos_auditoria'),
    dados.executar('classificacoes_area'),
  ]);
  for (const r of [u, s, a, t, c]) if (r.error) throw r.error;
  Object.assign(ref, { unidades: u.data, setores: s.data, auditores: a.data, tipos: t.data || [], classificacoes: c.data || [] });
  CFG = await lerConfigIndicadores();

  montarTela();
  await atualizar();
  setInterval(() => { if (document.visibilityState === 'visible') atualizar(true); }, 5 * 60 * 1000);
}

// ---------------------------------------------------------------------
// Filtros e abas
// ---------------------------------------------------------------------
const ABAS = [
  ['geral', 'Visão geral'], ['setores', 'Notas setoriais'], ['autoauditorias', 'Autoauditorias'], ['semestres', 'Semestres'], ['auditores', 'Auditores'],
  ['conformidade', 'Conformidade'], ['recorrencia', 'Recorrência'], ['penalizacoes', 'Penalizações'], ['historico', 'Histórico'], ['correcoes', 'Correções'],
];

function montarTela() {
  const salvo = local.ler('filtros-gestao', {});
  const anoAtual = new Date().getFullYear();
  const opt = (v, t) => h('option', { value: v }, t);
  el.unidade = h('select', null, opt('', 'Todas (consolidado)'), ref.unidades.map((x) => opt(x.id, x.nome)));
  el.ano = h('select', null, Array.from({ length: 6 }, (_, i) => anoAtual - i).map((a) => opt(a, String(a))));
  el.mes = h('select', null, opt('', 'Todos'), MESES_LONGOS.map((m, i) => opt(i + 1, m)));
  el.tri = h('select', null, opt('', 'Todos'), [1, 2, 3, 4].map((t) => opt(t, `${t}º trimestre (${['jan–mar', 'abr–jun', 'jul–set', 'out–dez'][t - 1]})`)));
  el.sem = h('select', null, opt('', 'Todos'), opt(1, '1º semestre (jan–jun)'), opt(2, '2º semestre (jul–dez)'));
  el.de = h('input', { type: 'month', 'aria-label': 'Período: de' });
  el.ate = h('input', { type: 'month', 'aria-label': 'Período: até' });
  el.setor = h('select');
  el.classif = h('select', null, opt('', 'Todas'), ref.classificacoes.map((c) => opt(c, c)));
  el.auditor = h('select', null, opt('', 'Todos'), ref.auditores.map((x) => opt(x.id, x.ativo ? x.nome : `${x.nome} (inativo)`)));
  el.tipo = h('select', null, opt('', 'Todos'), ref.tipos.map((x) => opt(x, x)));
  el.status = h('select', null, opt('', 'Todos'), ['Realizada', 'Pendente', 'Em andamento', 'Atrasada', 'Cancelada'].map((x) => opt(x, x)));
  for (const k of ['unidade', 'ano', 'mes', 'tri', 'sem', 'de', 'ate', 'classif', 'auditor', 'tipo', 'status']) if (salvo[k] !== undefined) el[k].value = salvo[k];
  if (!el.ano.value) el.ano.value = String(anoAtual);
  preencherSetores(salvo.setor || '');

  for (const c of [el.ano, el.de, el.ate, el.setor, el.auditor, el.tipo, el.status]) c.addEventListener('change', () => atualizar());
  // Mes, trimestre e semestre sao alternativos: escolher um limpa os outros
  const exclusivo = (atual) => () => { for (const k of ['mes', 'tri', 'sem']) if (el[k] !== atual) el[k].value = ''; atualizar(); };
  for (const k of ['mes', 'tri', 'sem']) el[k].addEventListener('change', exclusivo(el[k]));
  for (const c of [el.unidade, el.classif]) c.addEventListener('change', () => { preencherSetores(''); atualizar(); });

  el.info = h('p', { class: 'sutil' });
  el.conteudo = h('div');
  // a aba Correções so aparece para quem recebeu "Consultar histórico de alterações"
  const abasVisiveis = ABAS.filter(([id]) => id !== 'correcoes' || perfil.pode('historico_alteracoes.visualizar'));
  // v1.9: aba Trimestres (Admin > Indicadores: mostrar e posicao; ordem 1 = logo depois de Semestres)
  if (CFG.gestao_trimestres?.visivel !== false) {
    const iSem = abasVisiveis.findIndex(([id]) => id === 'semestres');
    const pos = Math.min(abasVisiveis.length, iSem + Math.max(1, Number(CFG.gestao_trimestres?.ordem) || 1));
    abasVisiveis.splice(pos, 0, ['trimestres', 'Trimestres']);
  }
  if (!abasVisiveis.some(([id]) => id === abaAtual)) abaAtual = 'geral';
  const botoes = abasVisiveis.map(([id, nome]) => h('button', {
    class: 'botao', role: 'tab', 'aria-selected': String(id === abaAtual), dataset: { aba: id },
    onclick: () => { abaAtual = id; for (const b of botoes) b.setAttribute('aria-selected', String(b.dataset.aba === id)); desenhar(); },
  }, nome));

  trocar(raiz,
    h('section', { class: 'boas-vindas' }, mascote('', ''),
      h('div', null, h('h1', null, 'Gestão das auditorias 5S'),
        h('p', null, perfil.mestre ? 'Consolidado de todas as unidades ou de uma unidade.' : 'Indicadores das suas unidades.'))),
    h('details', { class: 'cartao painel-filtros', open: window.matchMedia('(min-width: 720px)').matches },
      h('summary', { class: 'filtros-topo' }, h('h2', null, 'Filtros'), h('span', { class: 'botao botao-leve' }, 'Mostrar / ocultar')),
      h('div', { class: 'filtros' },
        lbl('Unidade', el.unidade), lbl('Ano', el.ano), lbl('Mês', el.mes), lbl('Trimestre', el.tri), lbl('Semestre', el.sem), lbl('Período: de', el.de), lbl('até', el.ate),
        lbl('Setor', el.setor), lbl('Classificação', el.classif), lbl('Auditor', el.auditor), lbl('Tipo', el.tipo), lbl('Status do cronograma', el.status),
        h('div', { class: 'acoes' }, h('button', { class: 'botao', onclick: limparFiltros }, 'Limpar filtros')))),
    el.info,
    h('div', { class: 'abas', role: 'tablist' }, botoes),
    el.conteudo);
}

const lbl = (t, c) => h('label', null, t, c);

function preencherSetores(valor) {
  const u = el.unidade.value; const c = el.classif.value;
  const lista = ref.setores.filter((s) => (!u || String(s.unidade_id) === u) && (!c || s.classificacao === c));
  const nomeU = Object.fromEntries(ref.unidades.map((x) => [x.id, x.nome]));
  trocar(el.setor, h('option', { value: '' }, 'Todos'), lista.map((s) => h('option', { value: s.id }, u ? s.nome : `${s.nome} (${nomeU[s.unidade_id] || ''})`)));
  el.setor.value = lista.some((s) => String(s.id) === String(valor)) ? valor : '';
}

function limparFiltros() {
  local.apagar('filtros-gestao');
  for (const k of ['unidade', 'mes', 'tri', 'sem', 'de', 'ate', 'classif', 'auditor', 'tipo', 'status']) el[k].value = '';
  el.ano.value = String(new Date().getFullYear());
  preencherSetores('');
  atualizar();
}

// Periodo efetivo (competencias de/ate, primeiro dia do mes)
function periodo() {
  if (el.de.value || el.ate.value) {
    return { de: el.de.value ? `${el.de.value}-01` : '2000-01-01', ate: el.ate.value ? `${el.ate.value}-01` : '2100-12-01', rotulo: 'período' };
  }
  const a = el.ano.value;
  if (el.mes.value) { const m = String(el.mes.value).padStart(2, '0'); return { de: `${a}-${m}-01`, ate: `${a}-${m}-01`, rotulo: 'mês' }; }
  if (el.tri.value) {
    const t = Number(el.tri.value); const p2 = (n) => String(n).padStart(2, '0');
    return { de: `${a}-${p2((t - 1) * 3 + 1)}-01`, ate: `${a}-${p2((t - 1) * 3 + 3)}-01`, rotulo: 'trimestre' };
  }
  if (el.sem.value) return el.sem.value === '1' ? { de: `${a}-01-01`, ate: `${a}-06-01`, rotulo: 'semestre' } : { de: `${a}-07-01`, ate: `${a}-12-01`, rotulo: 'semestre' };
  return { de: `${a}-01-01`, ate: `${a}-12-01`, rotulo: 'ano' };
}

function filtrar(q, campoComp, { auditor = true, tipo = true } = {}) {
  const p = periodo();
  q = q.maiorIgual(campoComp, p.de).menorIgual(campoComp, p.ate);
  if (el.unidade.value) q = q.igual('unidade_id', Number(el.unidade.value));
  if (el.setor.value) q = q.igual('setor_id', Number(el.setor.value));
  if (el.classif.value) q = q.igual('classificacao', el.classif.value);
  if (auditor && el.auditor.value) q = q.igual('auditor_id', Number(el.auditor.value));
  if (tipo && el.tipo.value) q = q.igual('tipo_auditoria', el.tipo.value);
  return q;
}

async function buscarTudo(montar) {
  const linhas = [];
  for (let de = 0; de < 200000; de += LOTE) {
    const { data, error } = await montar().faixa(de, de + LOTE - 1);
    if (error) throw error;
    linhas.push(...data);
    if (data.length < LOTE) break;
  }
  return linhas;
}

let atualizarDeNovo = false;
async function atualizar(silencioso = false) {
  // Filtro trocado enquanto carregava: refaz a busca no fim (antes a troca era descartada)
  if (carregandoAgora) { atualizarDeNovo = true; return; }
  carregandoAgora = true;
  atualizarDeNovo = false;
  local.gravar('filtros-gestao', Object.fromEntries(['unidade', 'ano', 'mes', 'tri', 'sem', 'de', 'ate', 'setor', 'classif', 'auditor', 'tipo', 'status'].map((k) => [k, el[k].value])));
  if (!silencioso) trocar(el.info, 'Atualizando...');
  try {
    const [aud, perg, crono, pen, oc, cons, corr] = await Promise.all([
      buscarTudo(() => filtrar(dados.de('vw_auditorias').campos('id, numero, unidade_id, unidade, setor_id, setor, classificacao, checklist_nome, tipo_auditoria, auditor_id, auditor, responsavel, data_auditoria, competencia, ano, semestre, qtd_conforme, qtd_nao_conforme, qtd_na, nota, penalizacao, nota_final, competencia_status, cronograma_id, origem, identificacao, nota_ajustada'), 'competencia')
        .ordenar('data_auditoria', { desc: true }).ordenar('numero', { desc: true })),
      buscarTudo(() => filtrar(dados.de('vw_conformidade_perguntas').campos('unidade_id, unidade, setor_id, setor, classificacao, checklist, tipo_auditoria, competencia, pergunta_id, ordem, secao, pergunta, qtd_conforme, qtd_nao_conforme, qtd_na'), 'competencia').ordenar('pergunta_id')),
      perfil.papel === 'consulta' ? Promise.resolve([])
        : buscarTudo(() => { let q = filtrar(dados.de('vw_cronograma').campos('id, unidade_id, unidade, competencia, setor_id, setor, classificacao, data_programada, auditor_id, auditor, tipo_auditoria, status, situacao, data_realizacao, auditoria_id'), 'competencia'); if (el.status.value) q = q.igual('situacao', el.status.value); return q.ordenar('id'); }),
      buscarTudo(() => filtrar(dados.de('vw_penalizacoes').campos('id, auditoria_id, numero, unidade_id, unidade, competencia, setor_id, setor, classificacao, nota_original, pontos, nota_final, causas, competencia_status'), 'competencia', { auditor: false, tipo: false }).ordenar('id')),
      buscarTudo(() => { let q = dados.de('vw_penalizacao_ocorrencias').campos('id, unidade_id, unidade, competencia, setor_id, setor, classificacao, numero, nota, nota_minima, areas_penalizadas, competencia_status'); const p = periodo(); q = q.maiorIgual('competencia', p.de).menorIgual('competencia', p.ate); if (el.unidade.value) q = q.igual('unidade_id', Number(el.unidade.value)); return q.ordenar('id'); }),
      buscarTudo(() => { let q = dados.de('vw_consolidacoes').campos('consolidacao_id, nome, unidade_id, unidade, competencia, nota, nota_parcial, situacao, setores_total, setores_com_nota, composicao'); const p = periodo(); q = q.maiorIgual('competencia', p.de).menorIgual('competencia', p.ate); if (el.unidade.value) q = q.igual('unidade_id', Number(el.unidade.value)); return q.ordenar('competencia'); }),
      !perfil.pode('historico_alteracoes.visualizar') ? Promise.resolve([])
        : buscarTudo(() => { let q = dados.de('vw_historico_respostas').campos('id, auditoria_id, numero, unidade_id, unidade, setor_id, setor, competencia, pergunta_ordem, pergunta, resultado_anterior, resultado_novo, nota_anterior, nota_nova, penalizacao_anterior, penalizacao_nova, nota_final_anterior, nota_final_nova, setores_afetados, motivo, mes_fechado, responsavel, criado_em');
          const p = periodo(); q = q.maiorIgual('competencia', p.de).menorIgual('competencia', p.ate);
          if (el.unidade.value) q = q.igual('unidade_id', Number(el.unidade.value));
          if (el.setor.value) q = q.igual('setor_id', Number(el.setor.value));
          return q.ordenar('criado_em', { desc: true }).ordenar('id', { desc: true }); }),
    ]);
    D = { aud, perg, crono, pen, oc, cons, corr: el.classif.value ? corr.filter((x) => ref.setores.some((st) => st.id === x.setor_id && st.classificacao === el.classif.value)) : corr };
    desenhar();
    trocar(el.info, `Atualizado às ${new Date().toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })} · ${aud.length} auditoria(s) · ${crono.length} agendamento(s) no filtro.`);
  } catch (e) {
    trocar(el.info, '');
    aviso('Não foi possível carregar: ' + mensagemErro(e), 'erro', 8000);
  } finally {
    carregandoAgora = false;
    if (atualizarDeNovo) atualizar(true);
  }
}

// ---------------------------------------------------------------------
// Utilitarios
// ---------------------------------------------------------------------
const media = (arr) => { const v = arr.filter((x) => x !== null && x !== undefined).map(Number); return v.length ? v.reduce((a, b) => a + b, 0) / v.length : null; };
function agrupar(lista, chave) {
  const m = new Map();
  for (const x of lista) { const k = typeof chave === 'function' ? chave(x) : x[chave]; if (!m.has(k)) m.set(k, []); m.get(k).push(x); }
  return m;
}
const soma = (l, k) => l.reduce((s, x) => s + Number(x[k] || 0), 0);
const kpi = (r, v, dica) => h('div', { class: 'kpi', title: dica || null }, h('div', { class: 'rotulo' }, r), h('div', { class: 'valor' }, v));
const cartao = (titulo, ...c) => h('section', { class: 'cartao' }, titulo ? h('h2', null, titulo) : null, ...c);
const vazio = (t = 'Nenhum dado no filtro selecionado.') => h('p', { class: 'vazio' }, t);
const notaSpan = (n, titulo) => h('span', { class: `nota ${classeNota(n)}`, title: titulo || null }, fmtNota(n));
function tabela(cab, linhas, classe = 'responsiva') {
  if (!linhas.length) return vazio();
  return h('div', { class: 'tabela-rolagem' }, h('table', { class: classe },
    h('thead', null, h('tr', null, cab.map(([t, num]) => h('th', { class: num ? 'num' : null }, t)))), h('tbody', null, linhas)));
}
const td = (r, v, num) => h('td', { 'data-rotulo': r, class: num ? 'num' : null }, v);

// Escreve o valor em cima de cada barra (grafico vertical)

function grafico(tipo, dados, opcoes = {}, altura = 280) {
  const canvas = h('canvas', { role: 'img', 'aria-label': opcoes.titulo || 'Gráfico' });
  const caixa = h('div', { class: 'grafico' }, canvas);
  caixa.style.height = `${altura}px`;
  requestAnimationFrame(() => {
    graficos.push(new Chart(canvas, {
      type: tipo, data: dados, plugins: [],
      options: {
        responsive: true, maintainAspectRatio: false, animation: { duration: 250 },
        plugins: { legend: { position: 'bottom', labels: { boxWidth: 12, usePointStyle: true } }, ...(opcoes.plugins || {}) },
        ...(opcoes.extra || {}),
      },
    }));
  });
  return caixa;
}

const rotuloMes = (c) => fmtCompetencia(c);
function mesesDoPeriodo() {
  const p = periodo();
  const fimReal = p.ate > `${new Date().getFullYear() + 1}-01-01` ? `${new Date().getFullYear()}-12-01` : p.ate;
  const out = [];
  let d = new Date(Number(p.de.slice(0, 4)), Number(p.de.slice(5, 7)) - 1, 1);
  const f = new Date(Number(fimReal.slice(0, 4)), Number(fimReal.slice(5, 7)) - 1, 1);
  while (d <= f && out.length < 120) { out.push(`${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-01`); d = new Date(d.getFullYear(), d.getMonth() + 1, 1); }
  return out;
}

function desenhar() {
  for (const g of graficos) g.destroy();
  graficos = [];
  const fn = { geral: abaGeral, setores: abaSetores, semestres: abaSemestres, auditores: abaAuditores, conformidade: abaConformidade,
    recorrencia: abaRecorrencia, penalizacoes: abaPenalizacoes, historico: abaHistorico, autoauditorias: abaAutoauditorias, correcoes: abaCorrecoes, trimestres: abaTrimestres }[abaAtual];
  trocar(el.conteudo, fn());
}

// ---------------------------------------------------------------------
// 1. VISAO GERAL
// ---------------------------------------------------------------------
function indicadoresCronograma(C) {
  const ativos = C.filter((c) => c.status !== 'cancelada');
  const n = (s) => ativos.filter((c) => c.situacao === s).length;
  return { prog: ativos.length, real: n('Realizada'), pend: n('Pendente') + n('Em andamento'), atras: n('Atrasada'), cumpr: ativos.length ? n('Realizada') / ativos.length : null };
}

function abaGeral() {
  const A = D.aud.filter((a) => !el.status.value);
  const ic = indicadoresCronograma(D.crono);
  const c = soma(D.aud, 'qtd_conforme'); const nc = soma(D.aud, 'qtd_nao_conforme');
  const porUnidade = [...agrupar(D.aud, 'unidade')].sort((a, b) => a[0].localeCompare(b[0]));
  const meses = mesesDoPeriodo();
  const pm = agrupar(D.aud, 'competencia');
  return h('div', null,
    h('div', { class: 'kpis' },
      perfil.papel !== 'consulta' ? [
        kpi('Auditorias programadas', String(ic.prog)), kpi('Realizadas (agenda)', String(ic.real)), kpi('Pendentes', String(ic.pend)),
        kpi('Atrasadas', String(ic.atras)), kpi('Cumprimento do cronograma', fmtPct(ic.cumpr))] : null,
      kpi('Auditorias registradas', String(D.aud.length)),
      kpi('Nota média geral (final)', fmtNota(media(D.aud.map((a) => a.nota_final)))),
      kpi('Conformidades', String(c)), kpi('Não conformidades', String(nc)),
      kpi('% conformidade', fmtPct(c + nc ? c / (c + nc) : null)), kpi('% não conformidade', fmtPct(c + nc ? nc / (c + nc) : null))),
    h('div', { class: 'graficos' },
      cartao('Nota média por unidade',
        porUnidade.length ? grafico('bar', {
          labels: porUnidade.map(([u]) => u),
          datasets: [
            { label: 'Nota original', data: porUnidade.map(([, l]) => media(l.map((a) => a.nota))), backgroundColor: '#8A95AE', borderRadius: 6 },
            { label: 'Nota final', data: porUnidade.map(([, l]) => media(l.map((a) => a.nota_final))), backgroundColor: '#0F234E', borderRadius: 6 }],
        }, { extra: { scales: { y: { min: 0, max: 10 } } } }) : vazio()),
      cartao('Evolução mensal da nota',
        D.aud.length ? grafico('line', {
          labels: meses.map(rotuloMes),
          datasets: [
            { label: 'Nota original', data: meses.map((m) => media((pm.get(m) || []).map((a) => a.nota))), borderColor: '#8A95AE', backgroundColor: '#8A95AE', spanGaps: true, tension: 0.3 },
            { label: 'Nota final', data: meses.map((m) => media((pm.get(m) || []).map((a) => a.nota_final))), borderColor: '#D98816', backgroundColor: '#D98816', spanGaps: true, tension: 0.3, borderWidth: 3 }],
        }, { extra: { scales: { y: { suggestedMin: 5, max: 10 } } } }) : vazio()),
      perfil.papel !== 'consulta' ? cartao('Andamento do cronograma por unidade', (() => {
        const pu = [...agrupar(D.crono.filter((x) => x.status !== 'cancelada'), 'unidade')].sort((a, b) => a[0].localeCompare(b[0]));
        return pu.length ? grafico('bar', {
          labels: pu.map(([u]) => u),
          datasets: ['Realizada', 'Pendente', 'Em andamento', 'Atrasada'].map((s, i) => ({
            label: s, data: pu.map(([, l]) => l.filter((x) => x.situacao === s).length), backgroundColor: ['#1E8A5A', '#4A6FB5', '#D98816', '#C2362F'][i], stack: 'a' })),
        }, { extra: { scales: { x: { stacked: true }, y: { stacked: true, ticks: { precision: 0 } } } } }) : vazio('Nenhum agendamento no filtro.');
      })()) : null,
      cartao('Conformidade', (c + nc) ? grafico('doughnut', {
        labels: ['Conformes', 'Não conformes'], datasets: [{ data: [c, nc], backgroundColor: ['#1E8A5A', '#C2362F'] }],
      }) : vazio())),
    graficoNcPorItem());
}

// Itens dos formularios com maior incidencia de NC: somente auditorias oficiais
// (Auditoria do Mes); respeita unidade, periodo, setor, classificacao e auditor.
function graficoNcPorItem() {
  const P = D.perg.filter((x) => x.tipo_auditoria === 'Auditoria do Mês');
  const itens = [...agrupar(P, 'pergunta_id').values()].map((l) => ({ p: l[0], nc: soma(l, 'qtd_nao_conforme'), c: soma(l, 'qtd_conforme') }))
    .filter((x) => x.nc > 0).sort((a, b) => b.nc - a.nc || a.p.ordem - b.p.ordem).slice(0, 15);
  const total = soma(P, 'qtd_nao_conforme');
  const curto = (t) => (t.length > 28 ? `${t.slice(0, 27)}…` : t);
  return cartao('Itens dos formulários com maior incidência de não conformidades',
    h('p', { class: 'sutil' }, `Somente auditorias oficiais (Auditoria do Mês) · ${rotuloPeriodo()}. Os 15 itens com mais não conformidades; passe o mouse para ver o texto completo.`),
    itens.length ? grafico('bar', {
      labels: itens.map((x) => `${x.p.ordem}. ${curto(x.p.pergunta)}`),
      datasets: [{ label: 'Não conformidades', data: itens.map((x) => x.nc), backgroundColor: '#C2362F', borderRadius: 5, maxBarThickness: 48 }],
    }, { plugins: { legend: { display: false }, tooltip: { callbacks: {
      title: (ctx) => { const x = itens[ctx[0].dataIndex]; return `${x.p.ordem}. ${x.p.pergunta}`; },
      afterLabel: (ctx) => { const x = itens[ctx.dataIndex]; return [`Seção: ${x.p.secao || '—'} · Formulário: ${x.p.checklist}`, `${fmtPct(total ? x.nc / total : null)} do total de NC · ${fmtPct(x.nc + x.c ? x.nc / (x.nc + x.c) : null)} de NC no item`]; } } } },
    extra: { scales: { y: { beginAtZero: true, ticks: { precision: 0 }, title: { display: true, text: 'Não conformidades' } }, x: { ticks: { autoSkip: false, maxRotation: 60, minRotation: 40, font: { size: 10 } } } } } }, 420)
      : vazio('Nenhuma não conformidade em auditorias oficiais no filtro.'),
    itens.length ? tabela([['Item'], ['Seção'], ['Formulário'], ['Não conformidades', true], ['% do total de NC', true]],
      itens.map((x) => h('tr', null, h('td', { class: 'texto-longo', 'data-rotulo': 'Item' }, `${x.p.ordem}. ${x.p.pergunta}`), td('Seção', x.p.secao || '—'), td('Formulário', x.p.checklist),
        td('Não conformidades', String(x.nc), true), td('% do total de NC', fmtPct(total ? x.nc / total : null), true)))) : null);
}

// ---------------------------------------------------------------------
// AUTOAUDITORIAS (areas de suporte: obrigacao mensal)
// ---------------------------------------------------------------------
function abaAutoauditorias() {
  const meses = mesesDoPeriodo();
  const sup = ref.setores.filter((s) => s.ativo !== false && s.classificacao === 'Áreas de Suporte'
    && (!el.unidade.value || String(s.unidade_id) === el.unidade.value) && (!el.setor.value || String(s.id) === el.setor.value)
    && (!el.classif.value || el.classif.value === 'Áreas de Suporte'));
  const auto = D.aud.filter((a) => a.tipo_auditoria === 'Auto Auditoria' && sup.some((s) => s.id === a.setor_id));
  const ofic = D.aud.filter((a) => a.tipo_auditoria === 'Auditoria do Mês');
  const feitas = new Set(auto.map((a) => `${a.setor_id}|${a.competencia}`));
  const previstas = sup.length * meses.length;
  const cumpridas = sup.reduce((n, s) => n + meses.filter((m) => feitas.has(`${s.id}|${m}`)).length, 0);
  const nomeU = Object.fromEntries(ref.unidades.map((u) => [u.id, u.nome]));
  const linhas = sup.map((s) => {
    const l = auto.filter((a) => a.setor_id === s.id);
    const o = ofic.filter((a) => a.setor_id === s.id);
    return { s, n: l.length, meses: meses.filter((m) => feitas.has(`${s.id}|${m}`)).length, ultima: l.map((a) => a.data_auditoria).sort().at(-1),
      nota: media(l.map((a) => a.nota)), oficial: media(o.map((a) => a.nota_final)), publico: l.filter((a) => a.origem === 'painel_publico').length };
  }).sort((a, b) => a.meses - b.meses || a.s.nome.localeCompare(b.s.nome));
  const porMes = meses.map((m) => ({ m, auto: auto.filter((a) => a.competencia === m).length, ofic: ofic.filter((a) => a.competencia === m).length,
    areas: sup.filter((s) => feitas.has(`${s.id}|${m}`)).length }));
  const nao = linhas.filter((x) => x.meses < meses.length);
  return h('div', null,
    h('p', { class: 'sutil' }, `Autoauditoria mensal obrigatória das áreas de suporte (${sup.length} área(s) no filtro · ${rotuloPeriodo()}). Feita pelo Painel Público ou pelo app. Não substitui a Auditoria do Mês.`),
    h('div', { class: 'kpis' },
      kpi('Autoauditorias previstas', String(previstas), 'Áreas de suporte ativas × meses do período'),
      kpi('Autoauditorias realizadas', String(auto.length), 'Pode haver mais de uma por área no mês'),
      kpi('Áreas × meses cumpridos', `${cumpridas} de ${previstas}`), kpi('% de cumprimento', fmtPct(previstas ? cumpridas / previstas : null)),
      kpi('Áreas que realizaram', String(linhas.filter((x) => x.n > 0).length)), kpi('Áreas com pendência', String(nao.length)),
      kpi('Nota média das autoauditorias', fmtNota(media(auto.map((a) => a.nota)))), kpi('Nota média oficial (mesmas áreas)', fmtNota(media(linhas.map((x) => x.oficial))))),
    h('div', { class: 'graficos' },
      cartao('Autoauditorias realizadas × Auditorias do mês', porMes.length ? grafico('bar', { labels: porMes.map((x) => rotuloMes(x.m)), datasets: [
        { label: 'Autoauditorias realizadas', data: porMes.map((x) => x.auto), backgroundColor: '#D98816', borderRadius: 5 },
        { label: 'Auditorias do mês realizadas', data: porMes.map((x) => x.ofic), backgroundColor: '#0F234E', borderRadius: 5 }] },
      { extra: { scales: { y: { beginAtZero: true, ticks: { precision: 0 } } } } }) : vazio()),
      cartao('Cumprimento mensal (áreas de suporte)', porMes.length ? grafico('line', { labels: porMes.map((x) => rotuloMes(x.m)), datasets: [
        { label: '% cumprimento', data: porMes.map((x) => (sup.length ? (x.areas / sup.length) * 100 : null)), borderColor: '#1E8A5A', backgroundColor: '#1E8A5A', tension: 0.3, formato: 'pct' }] },
      { extra: { scales: { y: { min: 0, max: 100 } } } }) : vazio())),
    cartao('Situação por área de suporte', tabela([['Área'], ['Unidade'], ['Meses cumpridos', true], ['Autoauditorias', true], ['Pelo Painel Público', true], ['Última', true], ['Nota média (auto)', true], ['Nota oficial média', true], ['Situação']],
      linhas.map((x) => h('tr', null, td('Área', x.s.nome), td('Unidade', nomeU[x.s.unidade_id] || ''), td('Meses cumpridos', `${x.meses} de ${meses.length}`, true),
        td('Autoauditorias', String(x.n), true), td('Pelo Painel Público', String(x.publico), true), td('Última', x.ultima ? fmtData(x.ultima) : '—', true),
        td('Nota média (auto)', fmtNota(x.nota), true), td('Nota oficial média', fmtNota(x.oficial), true),
        td('Situação', h('span', { class: `etiqueta ${x.meses >= meses.length ? 'situacao-Concluído' : x.n ? 'situacao-Emandamento' : 'situacao-Nãoauditado'}` },
          x.meses >= meses.length ? 'Em dia' : x.n ? 'Parcial' : 'Não realizou')))))));
}

// ---------------------------------------------------------------------
// 2. NOTAS SETORIAIS
// ---------------------------------------------------------------------
let modoRanking = 'piores';
function abaSetores() {
  const A = D.aud.filter((a) => a.tipo_auditoria === 'Auditoria do Mês' || el.tipo.value);
  const meses = mesesDoPeriodo();
  const porSetor = [...agrupar(A, 'setor_id').values()].map((l) => {
    const pm = agrupar(l, 'competencia');
    return { id: l[0].setor_id, setor: l[0].setor, unidade: l[0].unidade, classif: l[0].classificacao, original: media(l.map((a) => a.nota)), final: media(l.map((a) => a.nota_final)), n: l.length,
      mes: Object.fromEntries(meses.map((m) => [m, pm.has(m) ? { o: media(pm.get(m).map((a) => a.nota)), f: media(pm.get(m).map((a) => a.nota_final)) } : null])) };
  }).filter((x) => x.final !== null);
  const ord = [...porSetor].sort((a, b) => a.final - b.final);
  const rank = modoRanking === 'piores' ? ord.slice(0, 10) : ord.slice(-10).reverse();
  const variasU = new Set(A.map((a) => a.unidade_id)).size > 1;
  const btn = (m, t) => h('button', { class: 'botao botao-leve alternar', 'aria-pressed': String(modoRanking === m), onclick: () => { modoRanking = m; desenhar(); } }, t);

  // Comparativo entre unidades por classificacao
  const unidadesL = [...new Set(A.map((a) => a.unidade))].sort();
  const chave = agrupar(A, (a) => `${a.unidade}|${a.classificacao}`);
  // Evolucao anual
  const anos = agrupar(D.aud, 'ano');

  return h('div', null,
    h('p', { class: 'sutil' }, el.tipo.value ? `Tipo: ${el.tipo.value}.` : 'Considera a Auditoria do Mês (use o filtro Tipo para ver as Auto Auditorias).'),
    h('div', { class: 'graficos' },
      cartao(null, h('div', { class: 'filtros-topo' }, h('h2', null, modoRanking === 'piores' ? 'Setores que precisam melhorar' : 'Melhores setores'),
        h('div', { class: 'acoes' }, btn('piores', 'Precisam melhorar'), btn('melhores', 'Melhores'))),
      rank.length ? grafico('bar', {
        labels: rank.map((x) => (variasU ? `${x.setor} · ${x.unidade}` : x.setor).slice(0, 34)),
        datasets: [{ label: 'Nota original', data: rank.map((x) => x.original), backgroundColor: '#C9D2E6', borderRadius: 5 },
          { label: 'Nota final', data: rank.map((x) => x.final), backgroundColor: rank.map((x) => (x.final >= 9 ? '#1E8A5A' : x.final >= 7 ? '#D98816' : '#C2362F')), borderRadius: 5 }],
      }, { extra: { indexAxis: 'y', scales: { x: { min: 0, max: 10 }, y: { ticks: { autoSkip: false, font: { size: 11 } } } } } }, Math.max(260, rank.length * 34 + 70)) : vazio()),
      cartao('Comparativo entre unidades por classificação', unidadesL.length ? grafico('bar', {
        labels: ref.classificacoes,
        datasets: unidadesL.map((u, i) => ({ label: u, backgroundColor: CORES[i % CORES.length], borderRadius: 5,
          data: ref.classificacoes.map((c) => (chave.has(`${u}|${c}`) ? media(chave.get(`${u}|${c}`).map((a) => a.nota_final)) : null)) })),
      }, { extra: { scales: { y: { min: 0, max: 10 } } } }) : vazio()),
      anos.size > 1 ? cartao('Evolução anual (nota final média)', grafico('bar', {
        labels: [...anos.keys()].sort(), datasets: [{ label: 'Nota final', data: [...anos.keys()].sort().map((a) => media(anos.get(a).map((x) => x.nota_final))), backgroundColor: '#0F234E', borderRadius: 6 }],
      }, { extra: { scales: { y: { min: 0, max: 10 } } } })) : null),
    cartaoConsolidacoes(meses),
    cfgVisivel('gestao_comparativo') ? comparativoCompleto(porSetor, meses, A, variasU) : null);
}

// v1.9: Comparativo completo (mapa de calor). Mesmos dados da tabela antiga
// (Historico mensal por setor) + trimestres, nota do periodo, NC e taxa de NC.
// Cores e destaques vem de Admin > Indicadores.
const cfgVisivel = (cod) => CFG[cod]?.visivel !== false;
// Cores pelo CSSOM (el.style): a politica de seguranca da pagina bloqueia o atributo style.
function pintar(el, f) { if (f) { el.style.backgroundColor = f.fundo; el.style.color = f.texto; } return el; }
function notaFaixa(n, faixas, titulo) {
  return pintar(h('span', { class: 'nota', title: titulo || null }, fmtNota(n)), faixaDe(n, faixas));
}
function comparativoCompleto(porSetor, meses, A, variasU) {
  const op = CFG.gestao_comparativo?.opcoes || {};
  const faixas = op.faixas || [];
  const tris = [...new Map(meses.map((m) => [`${m.slice(0, 4)}|${triDe(m)}`, { ano: m.slice(0, 4), t: triDe(m) }])).values()];
  const varAnos = new Set(meses.map((m) => m.slice(0, 4))).size > 1;
  const rotTri = (x) => (varAnos ? `${x.t}º tri/${x.ano}` : `${x.t}º TRI`);
  const p = periodo();
  const rotPeriodo = p.rotulo === 'ano' ? 'ANO' : 'Período';
  const porId = agrupar(A, 'setor_id');
  const linhas = porSetor.map((x) => {
    const l = porId.get(x.id) || [];
    const c = soma(l, 'qtd_conforme'); const nc = soma(l, 'qtd_nao_conforme');
    const tri = tris.map((t) => { const lt = l.filter((a) => String(a.ano) === t.ano && triDe(a.competencia) === t.t);
      return lt.length ? { o: media(lt.map((a) => a.nota)), f: media(lt.map((a) => a.nota_final)) } : null; });
    return { ...x, tri, nc, taxa: c + nc ? nc / (c + nc) : null };
  });
  const ord = op.ordenacao || 'nota_desc';
  linhas.sort((a, b) => (ord === 'nome' ? a.setor.localeCompare(b.setor)
    : ord === 'nota_asc' ? a.final - b.final || a.setor.localeCompare(b.setor) : b.final - a.final || a.setor.localeCompare(b.setor)));
  const n = Math.max(0, Number(op.destaque) || 0);
  const porNota = [...linhas].sort((a, b) => b.final - a.final);
  const melhores = new Set(porNota.slice(0, Math.min(n, Math.floor(linhas.length / 2))).map((x) => x.id));
  const piores = new Set(porNota.slice(-Math.min(n, Math.floor(linhas.length / 2))).map((x) => x.id).filter(() => n > 0));
  const comOriginal = op.media_original !== false;
  const marca = (x) => (melhores.has(x.id) ? h('span', { class: 'etiqueta destaque-melhor' }, 'melhor') : piores.has(x.id) ? h('span', { class: 'etiqueta destaque-pior' }, 'pior') : null);
  const cel = (v, titulo) => (v ? notaFaixa(v.f, faixas, titulo || `Original ${fmtNota(v.o)}`) : '—');
  return cartao(`Comparativo completo (ordenado pela nota do ${p.rotulo === 'ano' ? 'ano' : 'período'})`,
    h('p', { class: 'sutil' }, 'Nota final de cada mês e trimestre; passe o mouse sobre a nota para ver a original. NC = não conformidades; taxa de NC = NC ÷ (conformes + não conformes) × 100, sem os N/A.'),
    h('div', { class: 'legenda-faixas' }, faixas.map((f, i) => pintar(h('span', { class: 'nota' },
      i === 0 ? `${fmtNota(f.de)} ou mais` : `${fmtNota(f.de)} a ${fmtNota(faixas[i - 1].de)}`), f))),
    tabela([['Setor'], ['Grupo'], ...meses.map((m) => [rotuloMes(m), true]), ...tris.map((t) => [rotTri(t), true]), [rotPeriodo, true],
      ...(comOriginal ? [['Média original', true]] : []), ['NC', true], ['Taxa NC', true]],
    linhas.map((x) => h('tr', { class: melhores.has(x.id) ? 'linha-melhor' : piores.has(x.id) ? 'linha-pior' : null },
      td('Setor', h('span', null, variasU ? `${x.setor} · ${x.unidade}` : x.setor, marca(x) ? ' ' : null, marca(x))), td('Grupo', x.classif),
      meses.map((m) => td(rotuloMes(m), cel(x.mes[m]), true)),
      x.tri.map((t, i) => td(rotTri(tris[i]), cel(t), true)),
      td(rotPeriodo, notaFaixa(x.final, faixas, `Original ${fmtNota(x.original)}`), true),
      comOriginal ? td('Média original', fmtNota(x.original), true) : null,
      td('NC', String(x.nc), true), td('Taxa NC', fmtPct(x.taxa), true))), 'matriz'));
}

function cartaoConsolidacoes(meses) {
  if (!D.cons.length) return null;
  const grupos = [...agrupar(D.cons, (x) => `${x.nome} · ${x.unidade}`)];
  return cartao('Resultados consolidados',
    h('p', { class: 'sutil' }, 'Departamento Técnico: média aritmética das notas finais (Auditoria do Mês) dos setores que o compõem. Definitiva quando todos os setores têm nota no mês; senão, pendente (com a nota parcial).'),
    tabela([['Consolidação'], ['Setores'], ...meses.map((m) => [rotuloMes(m), true])], grupos.map(([nome, g]) => h('tr', null, td('Consolidação', nome),
      td('Setores', g[0].composicao || ''),
      ...meses.map((m) => { const x = g.find((y) => y.competencia === m); return td(rotuloMes(m), !x ? '—' : x.situacao === 'Definitiva' ? notaSpan(x.nota)
        : h('span', { class: 'sutil', title: `${x.setores_com_nota} de ${x.setores_total} setores com nota` }, x.nota_parcial !== null ? `pendente (parcial ${fmtNota(x.nota_parcial)})` : 'pendente'), true); })))));
}

// ---------------------------------------------------------------------
// 3. SEMESTRES
// ---------------------------------------------------------------------
function abaSemestres() {
  const A = D.aud.filter((a) => a.tipo_auditoria === 'Auditoria do Mês' || el.tipo.value);
  const anos = [...new Set(A.map((a) => a.ano))].sort();
  const colunas = anos.flatMap((ano) => [1, 2].map((s) => ({ ano, s, rotulo: `${s}º sem/${ano}` })));
  const linhaPor = (grupoKey, rotulo) => [...agrupar(A, grupoKey).values()].map((l) => {
    const v = colunas.map((c) => media(l.filter((a) => a.ano === c.ano && a.semestre === c.s).map((a) => a.nota_final)));
    const validos = v.filter((x) => x !== null);
    const variacao = validos.length >= 2 ? validos.at(-1) - validos.at(-2) : null;
    return { nome: rotulo(l[0]), v, variacao };
  }).sort((a, b) => a.nome.localeCompare(b.nome));
  const tab = (titulo, linhas) => cartao(titulo, tabela([[titulo.split(' ')[2] || 'Item'], ...colunas.map((c) => [c.rotulo, true]), ['Variação', true]],
    linhas.map((x) => h('tr', null, td('Item', x.nome), x.v.map((n, i) => td(colunas[i].rotulo, n === null ? '—' : notaSpan(n), true)),
      td('Variação', x.variacao === null ? '—' : h('span', { class: x.variacao >= 0 ? 'positivo' : 'negativo' }, `${x.variacao >= 0 ? '+' : ''}${fmtNota(x.variacao)}`), true)))));
  const penSem = [...agrupar(D.pen, (p) => `${p.competencia.slice(0, 4)}|${Number(p.competencia.slice(5, 7)) <= 6 ? 1 : 2}`)];
  return h('div', null,
    h('p', { class: 'sutil' }, '1º semestre: janeiro a junho. 2º semestre: julho a dezembro. Use o filtro de período para comparar vários anos.'),
    h('div', { class: 'graficos' },
      cartao('Nota final média por semestre e unidade', colunas.length ? grafico('bar', {
        labels: colunas.map((c) => c.rotulo),
        datasets: [...agrupar(A, 'unidade')].sort((a, b) => a[0].localeCompare(b[0])).map(([u, l], i) => ({
          label: u, backgroundColor: CORES[i % CORES.length], borderRadius: 5,
          data: colunas.map((c) => media(l.filter((a) => a.ano === c.ano && a.semestre === c.s).map((a) => a.nota_final))) })),
      }, { extra: { scales: { y: { min: 0, max: 10 } } } }) : vazio()),
      cartao('Penalizações por semestre', penSem.length ? tabela([['Semestre'], ['Áreas penalizadas', true], ['Pontos descontados', true], ['Unidades', false]],
        penSem.sort().map(([k, l]) => h('tr', null, td('Semestre', `${k.split('|')[1]}º sem/${k.split('|')[0]}`), td('Áreas penalizadas', String(l.length), true),
          td('Pontos descontados', fmtNota(soma(l, 'pontos')), true), td('Unidades', [...new Set(l.map((p) => p.unidade))].join(', '))))) : vazio('Nenhuma penalização no período.'))),
    tab('Nota por unidade', linhaPor('unidade', (a) => a.unidade)),
    tab('Nota por classificação', linhaPor('classificacao', (a) => a.classificacao)),
    tab('Nota por setor', linhaPor('setor_id', (a) => `${a.setor} · ${a.unidade}`)));
}

// ---------------------------------------------------------------------
// 3b. TRIMESTRES (v1.9): mesma estrutura da aba Semestres, por trimestre
// ---------------------------------------------------------------------
const triDe = (comp) => Math.ceil(Number(comp.slice(5, 7)) / 3);
function abaTrimestres() {
  const A = D.aud.filter((a) => a.tipo_auditoria === 'Auditoria do Mês' || el.tipo.value);
  const anos = [...new Set(A.map((a) => a.ano))].sort();
  const colunas = anos.flatMap((ano) => [1, 2, 3, 4].map((t) => ({ ano, t, rotulo: `${t}º tri/${ano}` })))
    .filter((c) => A.some((a) => a.ano === c.ano && triDe(a.competencia) === c.t));
  const linhaPor = (grupoKey, rotulo) => [...agrupar(A, grupoKey).values()].map((l) => {
    const v = colunas.map((c) => media(l.filter((a) => a.ano === c.ano && triDe(a.competencia) === c.t).map((a) => a.nota_final)));
    const validos = v.filter((x) => x !== null);
    const variacao = validos.length >= 2 ? validos.at(-1) - validos.at(-2) : null;
    return { nome: rotulo(l[0]), v, variacao };
  }).sort((a, b) => a.nome.localeCompare(b.nome));
  const tab = (titulo, linhas) => cartao(titulo, tabela([[titulo.split(' ')[2] || 'Item'], ...colunas.map((c) => [c.rotulo, true]), ['Variação', true]],
    linhas.map((x) => h('tr', null, td('Item', x.nome), x.v.map((n, i) => td(colunas[i].rotulo, n === null ? '—' : notaSpan(n), true)),
      td('Variação', x.variacao === null ? '—' : h('span', { class: x.variacao >= 0 ? 'positivo' : 'negativo' }, `${x.variacao >= 0 ? '+' : ''}${fmtNota(x.variacao)}`), true)))));
  const penTri = [...agrupar(D.pen, (p) => `${p.competencia.slice(0, 4)}|${triDe(p.competencia)}`)];
  return h('div', null,
    h('p', { class: 'sutil' }, '1º trimestre: janeiro a março. 2º: abril a junho. 3º: julho a setembro. 4º: outubro a dezembro. Variação: em relação ao trimestre anterior com nota.'),
    h('div', { class: 'graficos' },
      cartao('Nota final média por trimestre e unidade', colunas.length ? grafico('bar', {
        labels: colunas.map((c) => c.rotulo),
        datasets: [...agrupar(A, 'unidade')].sort((a, b) => a[0].localeCompare(b[0])).map(([u, l], i) => ({
          label: u, backgroundColor: CORES[i % CORES.length], borderRadius: 5,
          data: colunas.map((c) => media(l.filter((a) => a.ano === c.ano && triDe(a.competencia) === c.t).map((a) => a.nota_final))) })),
      }, { extra: { scales: { y: { min: 0, max: 10 } } } }) : vazio()),
      cartao('Penalizações por trimestre', penTri.length ? tabela([['Trimestre'], ['Áreas penalizadas', true], ['Pontos descontados', true], ['Unidades', false]],
        penTri.sort().map(([k, l]) => h('tr', null, td('Trimestre', `${k.split('|')[1]}º tri/${k.split('|')[0]}`), td('Áreas penalizadas', String(l.length), true),
          td('Pontos descontados', fmtNota(soma(l, 'pontos')), true), td('Unidades', [...new Set(l.map((p) => p.unidade))].join(', '))))) : vazio('Nenhuma penalização no período.'))),
    tab('Nota por unidade', linhaPor('unidade', (a) => a.unidade)),
    tab('Nota por classificação', linhaPor('classificacao', (a) => a.classificacao)),
    tab('Nota por setor', linhaPor('setor_id', (a) => `${a.setor} · ${a.unidade}`)));
}

// ---------------------------------------------------------------------
// 4. AUDITORES (produtividade; nao confundir com a nota do setor)
// ---------------------------------------------------------------------
function abaAuditores() {
  if (perfil.papel === 'consulta') return vazio('Indicadores de auditores não estão disponíveis para o acesso de consulta.');
  const nomes = Object.fromEntries(ref.auditores.map((a) => [a.id, a.nome]));
  const audPorId = new Map(D.aud.map((a) => [a.id, a]));
  const ids = [...new Set([...D.crono.map((c) => c.auditor_id), ...D.aud.map((a) => a.auditor_id)])].filter((x) => x !== null && x !== undefined);
  const linhas = ids.map((id) => {
    const C = D.crono.filter((c) => c.auditor_id === id && c.status !== 'cancelada');
    const A = D.aud.filter((a) => a.auditor_id === id);
    const n = (s) => C.filter((c) => c.situacao === s).length;
    // v1.9: cumprimento = agendamentos do auditor planejado feitos por ele mesmo
    const realizadas = C.filter((c) => c.situacao === 'Realizada');
    const feitas = realizadas.filter((c) => audPorId.get(c.auditoria_id)?.auditor_id === id).length;
    return { id, nome: nomes[id] || '—', prog: C.length, real: n('Realizada'), pend: n('Pendente') + n('Em andamento'), atras: n('Atrasada'),
      feitas, outro: realizadas.length - feitas, cumpr: C.length ? feitas / C.length : null, total: A.length, fora: A.filter((a) => !D.crono.some((c) => c.auditor_id === id && c.setor_id === a.setor_id && c.competencia === a.competencia)).length,
      setores: new Set(A.map((a) => a.setor_id)).size, unidades: new Set(A.map((a) => a.unidade_id)).size };
  }).sort((a, b) => b.real - a.real || b.total - a.total);
  const meses = mesesDoPeriodo();
  const top = linhas.slice(0, 8);
  return h('div', null,
    h('p', { class: 'sutil' }, 'Produtividade e cumprimento do cronograma. A nota é do setor auditado, não do auditor, por isso não aparece aqui.'),
    auditoriasPorAuditor(),
    cfgVisivel('gestao_cumprimento_auditor') ? cumprimentoPorAuditor(linhas) : null,
    cartao('Desempenho dos auditores', tabela([['Auditor'], ['Programadas', true], ['Realizadas', true], ['Feitas por outro', true], ['Pendentes', true], ['Atrasadas', true], ['Cumprimento', true],
      ['Total registradas', true], ['Sem agendamento', true], ['Setores', true], ['Unidades', true]],
    linhas.map((x) => h('tr', null, td('Auditor', x.nome), td('Programadas', String(x.prog), true), td('Realizadas', String(x.real), true), td('Feitas por outro', String(x.outro), true),
      td('Pendentes', String(x.pend), true), td('Atrasadas', String(x.atras), true),
      td('Cumprimento', corCumprimento(x.cumpr), true),
      td('Total registradas', String(x.total), true), td('Sem agendamento', String(x.fora), true), td('Setores', String(x.setores), true), td('Unidades', String(x.unidades), true))))),
    h('div', { class: 'graficos' },
      cartao('Comparativo de produtividade', top.length ? grafico('bar', {
        labels: top.map((x) => x.nome),
        datasets: [{ label: 'Programadas', data: top.map((x) => x.prog), backgroundColor: '#C9D2E6', borderRadius: 5 },
          { label: 'Realizadas', data: top.map((x) => x.real), backgroundColor: '#0F234E', borderRadius: 5 }],
      }, { extra: { scales: { y: { ticks: { precision: 0 } } } } }) : vazio()),
      cartao('Histórico mensal de auditorias realizadas', top.length ? grafico('line', {
        labels: meses.map(rotuloMes),
        datasets: top.map((x, i) => ({ label: x.nome, borderColor: CORES[i % CORES.length], backgroundColor: CORES[i % CORES.length], tension: 0.3,
          data: meses.map((m) => D.aud.filter((a) => a.auditor_id === x.id && a.competencia === m).length) })),
      }, { extra: { scales: { y: { ticks: { precision: 0 }, beginAtZero: true } } } }) : vazio())));
}

// v1.9: cumprimento do cronograma por auditor planejado (% feitas por ele).
// So na Gestao. Faixas e cores: Admin > Indicadores.
function corCumprimento(v) {
  const f = v === null ? null : faixaDe(v * 100, CFG.gestao_cumprimento_auditor?.opcoes?.faixas || []);
  return pintar(h('span', { class: `nota${f ? '' : ' nota-sem'}` }, fmtPct(v)), f);
}
function cumprimentoPorAuditor(linhas) {
  const faixas = CFG.gestao_cumprimento_auditor?.opcoes?.faixas || [];
  const L = linhas.filter((x) => x.prog > 0).sort((a, b) => b.prog - a.prog || a.nome.localeCompare(b.nome));
  return cartao('Cumprimento do cronograma por auditor planejado (% feitas por ele)',
    h('p', { class: 'sutil' }, `Período: ${rotuloPeriodo()}. Feitas = agendamentos do auditor que ele mesmo realizou; auditoria feita por outra pessoa não conta para ele. Cancelados não entram.`),
    L.length ? grafico('bar', {
      labels: L.map((x) => `${x.nome} · ${x.feitas}/${x.prog}`),
      datasets: [{ label: '% feitas por ele', formato: 'pct', data: L.map((x) => (x.cumpr === null ? null : Math.round(x.cumpr * 1000) / 10)),
        backgroundColor: L.map((x) => faixaDe(x.cumpr * 100, faixas)?.texto || '#8A95AE'), borderRadius: 5, maxBarThickness: 26 }],
    }, { plugins: { legend: { display: false }, tooltip: { callbacks: { afterLabel: (ctx) => { const x = L[ctx.dataIndex]; return `${x.feitas} feitas por ele de ${x.prog} planejadas · ${x.outro} feitas por outro · ${x.pend + x.atras} em aberto`; } } } },
      extra: { indexAxis: 'y', scales: { x: { min: 0, max: 100, ticks: { callback: (v) => `${v}%` } }, y: { ticks: { autoSkip: false } } } } }, Math.max(220, L.length * 34 + 60))
      : vazio('Nenhum agendamento no filtro.'));
}

// Auditorias realizadas por auditor: so auditorias concluidas (registradas e nao
// canceladas), sem agendamentos; cada auditoria conta uma vez, para o auditor que a fez.
function rotuloPeriodo() {
  const p = periodo();
  const f = (c) => fmtCompetencia(c);
  if (p.rotulo === 'mês') return f(p.de);
  if (p.rotulo === 'trimestre') return `${el.tri.value}º trimestre/${el.ano.value}`;
  if (p.rotulo === 'semestre') return `${el.sem.value}º semestre/${el.ano.value}`;
  if (p.rotulo === 'ano') return `Ano ${el.ano.value}`;
  return `${el.de.value ? f(p.de) : 'início'} a ${el.ate.value ? f(p.ate) : 'hoje'}`;
}
// Ranking: so auditorias oficiais (Auditoria do Mes) programadas no cronograma e
// concluidas; fora autoauditorias, auditorias sem cronograma, pendentes e canceladas.
// Empates recebem a mesma posicao (ranking denso).
function auditoriasPorAuditor() {
  const unicos = [...new Map(D.aud.filter((a) => a.tipo_auditoria === 'Auditoria do Mês' && a.cronograma_id && a.auditor_id).map((a) => [a.id, a])).values()];
  const linhas = [...agrupar(unicos, 'auditor_id')].map(([id, l]) => ({
    id, nome: l[0].auditor || '—', total: l.length,
    unidades: [...new Set(l.map((a) => a.unidade))].sort().join(', '),
  })).sort((a, b) => b.total - a.total || a.nome.localeCompare(b.nome));
  let pos = 0; let ant = null;
  for (const x of linhas) { if (x.total !== ant) { pos += 1; ant = x.total; } x.pos = pos; }
  const per = rotuloPeriodo();
  return h('div', null,
    cartao('Ranking de auditorias realizadas por auditor',
      h('p', { class: 'sutil' }, `Período: ${per}. Conta só auditorias oficiais (Auditoria do Mês) programadas no cronograma e concluídas; não entram autoauditorias, agendamentos pendentes nem auditorias canceladas. Quantidades iguais ocupam a mesma posição.`),
      linhas.length ? grafico('bar', {
        labels: linhas.map((x) => `${x.pos}º ${x.nome}`),
        datasets: [{ label: 'Auditorias realizadas', data: linhas.map((x) => x.total), backgroundColor: linhas.map((_, i) => (i % 2 ? '#D98816' : '#0F234E')), borderRadius: 6, maxBarThickness: 56 }],
      }, { rotulos: true, plugins: { legend: { display: false } },
        extra: { layout: { padding: { top: 22 } }, scales: { y: { beginAtZero: true, ticks: { precision: 0 }, title: { display: true, text: 'Auditorias' } }, x: { ticks: { autoSkip: false, maxRotation: 50 } } } } },
      Math.max(300, 260 + (linhas.length > 8 ? 40 : 0))) : vazio('Nenhuma auditoria concluída no período.'),
      tabela([['Posição', true], ['Auditor'], ['Auditorias realizadas', true], ['Unidade'], ['Período analisado']],
        linhas.map((x) => h('tr', null, td('Posição', `${x.pos}º${linhas.filter((y) => y.pos === x.pos).length > 1 ? ' (empate)' : ''}`, true), td('Auditor', x.nome), td('Auditorias realizadas', String(x.total), true), td('Unidade', x.unidades), td('Período analisado', per))))));
}

// ---------------------------------------------------------------------
// 5. CONFORMIDADE (analise anual)
// ---------------------------------------------------------------------
function abaConformidade() {
  const P = D.perg;
  const c = soma(P, 'qtd_conforme'); const nc = soma(P, 'qtd_nao_conforme');
  const resumo = (l) => { const cc = soma(l, 'qtd_conforme'); const nn = soma(l, 'qtd_nao_conforme'); return { cc, nn, taxa: cc + nn ? nn / (cc + nn) : null }; };
  const porUni = [...agrupar(P, 'unidade')].map(([k, l]) => ({ k, ...resumo(l) })).sort((a, b) => b.nn - a.nn);
  const porSetor = [...agrupar(P, (x) => `${x.setor} · ${x.unidade}`)].map(([k, l]) => ({ k, id: l[0].setor_id, ...resumo(l) })).sort((a, b) => b.nn - a.nn);
  const porPerg = [...agrupar(P, 'pergunta_id')].map(([k, l]) => ({ k, l0: l[0], ...resumo(l), meses: new Set(l.filter((x) => Number(x.qtd_nao_conforme) > 0).map((x) => x.competencia)).size, setores: new Set(l.filter((x) => Number(x.qtd_nao_conforme) > 0).map((x) => x.setor_id)).size }))
    .filter((x) => x.nn > 0).sort((a, b) => b.nn - a.nn);
  const porItem = [...agrupar(P, (x) => `${x.checklist}|${x.secao}`)].map(([k, l]) => ({ k: `${l[0].secao}`, ck: l[0].checklist, ...resumo(l) })).sort((a, b) => b.nn - a.nn);
  const meses = mesesDoPeriodo();
  const pm = agrupar(P, 'competencia');
  const pode = perfil.papel !== 'consulta';
  return h('div', null,
    h('div', { class: 'kpis' }, kpi('Conformidades', String(c)), kpi('Não conformidades', String(nc)),
      kpi('% conformidade', fmtPct(c + nc ? c / (c + nc) : null)), kpi('% não conformidade', fmtPct(c + nc ? nc / (c + nc) : null)),
      kpi('Perguntas com NC', String(porPerg.length)), kpi('Setores com NC', String(porSetor.filter((x) => x.nn > 0).length))),
    h('div', { class: 'graficos' },
      cartao('Evolução mensal', grafico('bar', {
        labels: meses.map(rotuloMes),
        datasets: [{ label: 'Não conformidades', data: meses.map((m) => soma(pm.get(m) || [], 'qtd_nao_conforme')), backgroundColor: '#C2362F', borderRadius: 4, yAxisID: 'y' },
          { type: 'line', label: '% conformidade', data: meses.map((m) => { const r = resumo(pm.get(m) || []); return r.taxa === null ? null : (1 - r.taxa) * 100; }), borderColor: '#1E8A5A', backgroundColor: '#1E8A5A', yAxisID: 'y1', tension: 0.3, spanGaps: true }],
      }, { extra: { scales: { y: { beginAtZero: true, ticks: { precision: 0 } }, y1: { position: 'right', min: 0, max: 100, grid: { drawOnChartArea: false } } } } })),
      cartao('Por unidade', tabela([['Unidade'], ['Conformes', true], ['Não conformes', true], ['% NC', true]],
        porUni.map((x) => h('tr', null, td('Unidade', x.k), td('Conformes', String(x.cc), true), td('Não conformes', String(x.nn), true), td('% NC', fmtPct(x.taxa), true)))))),
    cartao('Itens que mais geraram não conformidades', h('p', { class: 'sutil' }, pode ? 'Clique numa pergunta para ver as ocorrências e as fotos.' : ''),
      tabela([['Pergunta'], ['Seção'], ['Não conformes', true], ['% NC', true], ['Meses com NC', true], ['Setores', true]],
        porPerg.slice(0, 20).map((x) => h('tr', { class: pode ? 'clicavel' : null, onclick: pode ? () => ocorrenciasPergunta(x.k, x.l0) : null },
          h('td', { class: 'texto-longo', 'data-rotulo': 'Pergunta' }, `${x.l0.ordem}. ${x.l0.pergunta}`), td('Seção', x.l0.secao),
          td('Não conformes', String(x.nn), true), td('% NC', fmtPct(x.taxa), true), td('Meses com NC', String(x.meses), true), td('Setores', String(x.setores), true))))),
    h('div', { class: 'graficos' },
      cartao('Áreas com maior concentração de problemas', tabela([['Setor'], ['Não conformes', true], ['% NC', true]],
        porSetor.slice(0, 15).map((x) => h('tr', null, td('Setor', x.k), td('Não conformes', String(x.nn), true), td('% NC', fmtPct(x.taxa), true))))),
      cartao('Não conformidades por item avaliado (seção)', tabela([['Seção'], ['Não conformes', true], ['% NC', true]],
        porItem.slice(0, 15).map((x) => h('tr', null, td('Seção', x.k), td('Não conformes', String(x.nn), true), td('% NC', fmtPct(x.taxa), true)))))));
}

async function ocorrenciasPergunta(perguntaId, p) {
  const corpo = h('div', null, carregando());
  abrirModal(`${p.ordem}. ${p.pergunta}`, corpo);
  const ids = D.aud.map((a) => a.id);
  const linhas = [];
  for (let i = 0; i < ids.length && linhas.length < 200; i += 150) {
    const { data, error } = await dados.de('respostas').campos('auditoria_id, observacao').igual('pergunta_id', perguntaId).igual('resultado', 'NC').em('auditoria_id', ids.slice(i, i + 150));
    if (error) { trocar(corpo, h('p', { class: 'erro' }, mensagemErro(error))); return; }
    linhas.push(...data);
  }
  const porId = Object.fromEntries(D.aud.map((a) => [a.id, a]));
  trocar(corpo, linhas.length ? h('ul', { class: 'lista-nc' }, linhas.map((r) => {
    const a = porId[r.auditoria_id];
    return h('li', { class: 'nc' }, h('strong', null, `${a.setor} · ${a.unidade} · ${fmtData(a.data_auditoria)}`),
      r.observacao ? h('p', { class: 'comentario' }, r.observacao) : null,
      h('button', { class: 'botao botao-leve', onclick: () => mostrarDetalheAuditoria(a.id, { aoCorrigir: () => atualizar(true) }) }, `Abrir auditoria nº ${a.numero} (fotos)`));
  })) : vazio('Nenhuma ocorrência visível para você.'));
}

// ---------------------------------------------------------------------
// 6. RECORRENCIA
// ---------------------------------------------------------------------
function abaRecorrencia() {
  const meses = mesesDoPeriodo();
  const idx = Object.fromEntries(meses.map((m, i) => [m, i]));
  const grupos = [...agrupar(D.perg, (x) => `${x.setor_id}|${x.pergunta_id}`).values()].map((l) => {
    const avaliados = [...new Set(l.map((x) => x.competencia))].sort();
    const comNc = [...new Set(l.filter((x) => Number(x.qtd_nao_conforme) > 0).map((x) => x.competencia))].sort();
    // maior sequencia de meses consecutivos com NC
    let seq = 0; let melhor = 0; let ant = null;
    for (const m of comNc) { seq = ant !== null && idx[m] === idx[ant] + 1 ? seq + 1 : 1; melhor = Math.max(melhor, seq); ant = m; }
    const ultimaNc = comNc.at(-1);
    const depois = ultimaNc ? avaliados.filter((m) => m > ultimaNc).length : 0;
    return { setor: `${l[0].setor} · ${l[0].unidade}`, setorId: l[0].setor_id, pergunta: `${l[0].ordem}. ${l[0].pergunta}`, meses: comNc.length, seq: melhor, ultimaNc, depois };
  }).filter((x) => x.meses >= 2).sort((a, b) => b.seq - a.seq || b.meses - a.meses);
  const porSetor = [...agrupar(grupos, 'setor')].map(([k, l]) => ({ k, n: l.length, persist: l.filter((x) => x.seq >= 3).length })).sort((a, b) => b.n - a.n);
  const porMes = meses.map((m) => D.perg.filter((x) => x.competencia === m && Number(x.qtd_nao_conforme) > 0
    && grupos.some((g) => g.setorId === x.setor_id && g.pergunta.startsWith(`${x.ordem}. `))).length);
  return h('div', null,
    h('div', { class: 'kpis' }, kpi('Problemas recorrentes', String(grupos.length), 'Mesma pergunta não conforme no mesmo setor em 2 ou mais meses'),
      kpi('Persistentes (3+ meses seguidos)', String(grupos.filter((x) => x.seq >= 3).length)),
      kpi('Setores com reincidência', String(porSetor.length)),
      kpi('Resolvidos depois', String(grupos.filter((x) => x.depois >= 2).length), 'Sem NC nas 2 ou mais últimas auditorias depois da última ocorrência')),
    h('div', { class: 'graficos' },
      cartao('Evolução das ocorrências recorrentes', grafico('line', {
        labels: meses.map(rotuloMes), datasets: [{ label: 'Itens recorrentes com NC no mês', data: porMes, borderColor: '#C2362F', backgroundColor: '#C2362F', tension: 0.3 }],
      }, { extra: { scales: { y: { beginAtZero: true, ticks: { precision: 0 } } } } })),
      cartao('Setores com reincidência', tabela([['Setor'], ['Itens recorrentes', true], ['Persistentes', true]],
        porSetor.slice(0, 15).map((x) => h('tr', null, td('Setor', x.k), td('Itens recorrentes', String(x.n), true), td('Persistentes', String(x.persist), true)))))),
    cartao('Perguntas com problemas recorrentes',
      h('p', { class: 'sutil' }, '"Depois da última NC" = auditorias seguintes sem não conformidade nessa pergunta (indica o resultado das ações corretivas).'),
      tabela([['Setor'], ['Pergunta'], ['Meses com NC', true], ['Maior sequência', true], ['Última NC', true], ['Depois da última NC', true]],
        grupos.slice(0, 40).map((x) => h('tr', null, td('Setor', x.setor), h('td', { class: 'texto-longo', 'data-rotulo': 'Pergunta' }, x.pergunta),
          td('Meses com NC', String(x.meses), true), td('Maior sequência', `${x.seq} ${x.seq === 1 ? 'mês' : 'meses'}`, true),
          td('Última NC', rotuloMes(x.ultimaNc), true),
          td('Depois da última NC', x.depois ? `${x.depois} sem NC` : 'ainda sem nova auditoria', true))))));
}

// ---------------------------------------------------------------------
// 7. PENALIZACOES
// ---------------------------------------------------------------------
function abaPenalizacoes() {
  const unidadesImpactadas = [...agrupar(D.oc, (o) => `${o.unidade}|${o.competencia}`)];
  return h('div', null,
    h('div', { class: 'kpis' }, kpi('Áreas abaixo da nota mínima', String(D.oc.length)), kpi('Unidade/mês impactados', String(unidadesImpactadas.length)),
      kpi('Áreas penalizadas', String(D.pen.length)), kpi('Pontos descontados', fmtNota(soma(D.pen, 'pontos')))),
    cartao('Áreas comuns abaixo da nota mínima (causas)', tabela([['Mês'], ['Unidade'], ['Área'], ['Nota', true], ['Mínima', true], ['Áreas penalizadas', true], ['Mês fechado']],
      D.oc.sort((a, b) => b.competencia.localeCompare(a.competencia)).map((o) => h('tr', null, td('Mês', rotuloMes(o.competencia)), td('Unidade', o.unidade), td('Área', o.setor),
        td('Nota', notaSpan(o.nota), true), td('Mínima', fmtNota(o.nota_minima), true), td('Áreas penalizadas', String(o.areas_penalizadas), true),
        td('Mês fechado', o.competencia_status === 'fechada' ? 'Sim' : 'Não (pode mudar)')))), ),
    cartao('Áreas penalizadas', tabela([['Mês'], ['Unidade'], ['Setor'], ['Classificação'], ['Nota original', true], ['Desconto', true], ['Nota final', true], ['Causa']],
      D.pen.sort((a, b) => b.competencia.localeCompare(a.competencia) || a.setor.localeCompare(b.setor)).map((p) => h('tr', null,
        td('Mês', rotuloMes(p.competencia)), td('Unidade', p.unidade), td('Setor', p.setor), td('Classificação', p.classificacao),
        td('Nota original', fmtNota(p.nota_original), true), td('Desconto', `−${fmtPontos(p.pontos)}`, true), td('Nota final', notaSpan(p.nota_final), true),
        h('td', { class: 'texto-longo', 'data-rotulo': 'Causa' }, p.causas))))));
}

// ---------------------------------------------------------------------
// 8. HISTORICO
// ---------------------------------------------------------------------
let limite = window.matchMedia('(max-width: 719px)').matches ? 10 : 50;
function abaHistorico() {
  const A = D.aud;
  const lista = A.slice(0, limite);
  return cartao(null,
    h('div', { class: 'filtros-topo' }, h('h2', null, `Histórico (${A.length})`), h('button', { class: 'botao', onclick: exportarCsv }, 'Exportar para Excel')),
    tabela([['Nº'], ['Data'], ['Mês'], ['Unidade'], ['Setor'], ['Classificação'], ['Tipo'], ['Auditor'], ['Nota', true], ['Penal.', true], ['Nota final', true]],
      lista.map((a) => {
        const pode = perfil.podeVerDetalhe(a.unidade_id);
        return h('tr', { class: pode ? 'clicavel' : null, tabindex: pode ? '0' : null, onclick: pode ? () => mostrarDetalheAuditoria(a.id, { aoCorrigir: () => atualizar(true) }) : null },
          td('Nº', String(a.numero)), td('Data', fmtData(a.data_auditoria)), td('Mês', rotuloMes(a.competencia)), td('Unidade', a.unidade), td('Setor', a.setor),
          td('Classificação', a.classificacao), td('Tipo', a.tipo_auditoria), td('Auditor', a.auditor),
          td('Nota', fmtNota(a.nota), true), td('Penal.', Number(a.penalizacao) ? `−${fmtNota(a.penalizacao)}` : '—', true), td('Nota final', notaSpan(a.nota_final), true));
      })),
    A.length > limite ? h('div', { class: 'acoes' }, h('button', { class: 'botao', onclick: () => { limite += 50; desenhar(); } }, `Mostrar mais (${limite} de ${A.length})`)) : null);
}

// ---------------------------------------------------------------------
// 9. CORRECOES (historico de alteracoes das respostas; permissao propria)
// ---------------------------------------------------------------------
const ROT = { C: 'Conforme', NC: 'Não conforme', NA: 'N/A' };
function abaCorrecoes() {
  const L = D.corr || [];
  const pen = (v) => (Number(v) ? `−${fmtNota(v)}` : '—');
  return cartao(`Histórico de correções das respostas (${L.length})`,
    h('p', { class: 'sutil' }, 'Cada correção de alternativa feita nas auditorias, em ordem: o que mudou, nota, penalização e nota final antes e depois, justificativa, responsável e data. Nada é apagado.'),
    tabela([['Data'], ['Nº'], ['Unidade'], ['Setor'], ['Mês'], ['Item'], ['Alternativa'], ['Nota'], ['Penal.'], ['Nota final'], ['Outros setores'], ['Justificativa'], ['Responsável']],
      L.map((x) => h('tr', null,
        td('Data', new Date(x.criado_em).toLocaleString('pt-BR')), td('Nº', String(x.numero)), td('Unidade', x.unidade), td('Setor', x.setor),
        td('Mês', `${rotuloMes(x.competencia)}${x.mes_fechado ? ' (fechado)' : ''}`), td('Item', h('span', { title: x.pergunta }, String(x.pergunta_ordem))),
        td('Alternativa', `${ROT[x.resultado_anterior]} → ${ROT[x.resultado_novo]}`),
        td('Nota', `${fmtNota(x.nota_anterior)} → ${fmtNota(x.nota_nova)}`), td('Penal.', `${pen(x.penalizacao_anterior)} → ${pen(x.penalizacao_nova)}`),
        td('Nota final', `${fmtNota(x.nota_final_anterior)} → ${fmtNota(x.nota_final_nova)}`),
        td('Outros setores', (x.setores_afetados || []).length ? x.setores_afetados.map((s) => `${s.setor} (${fmtNota(s.nota_final_anterior)} → ${fmtNota(s.nota_final_nova)})`).join(', ') : '—'),
        td('Justificativa', x.motivo), td('Responsável', x.responsavel)))));
}

function exportarCsv() {
  const A = D.aud;
  if (!A.length) { aviso('Nada para exportar.', 'alerta'); return; }
  const cel = (v) => { let s = v === null || v === undefined ? '' : String(v); if (/^[=+\-@\t\r]/.test(s)) s = "'" + s; return '"' + s.replace(/"/g, '""') + '"'; };
  const num = (v) => (v === null || v === undefined ? '' : String(v).replace('.', ','));
  const cab = ['Numero', 'Data', 'Mes', 'Unidade', 'Setor', 'Classificacao', 'Checklist', 'Tipo', 'Auditor', 'Responsavel', 'Conformes', 'Nao conformes', 'N/A', 'Nota original', 'Penalizacao', 'Nota final'];
  const linhas = A.map((a) => [a.numero, fmtData(a.data_auditoria), rotuloMes(a.competencia), a.unidade, a.setor, a.classificacao, a.checklist_nome, a.tipo_auditoria,
    a.auditor, a.responsavel, a.qtd_conforme, a.qtd_nao_conforme, a.qtd_na, num(a.nota), num(a.penalizacao), num(a.nota_final)].map(cel).join(';'));
  const blob = new Blob(['\ufeff' + [cab.map(cel).join(';'), ...linhas].join('\r\n')], { type: 'text/csv;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = h('a', { href: url, download: `auditorias_5s_${new Date().toISOString().slice(0, 10)}.csv` });
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
