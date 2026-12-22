// Premiacoes do Programa 5S: indicadores, linha do tempo, Trofeu Rotativo e historico.
// Tudo vem do banco (vw_premiacoes, vw_sorteios_premiacao, configuracao_premiacoes).
// A apuracao e feita pelo banco (apurar_premiacoes); periodos fechados nao mudam.
import {
  dados, h, trocar, aviso, mensagemErro, exigirLogin, montarCabecalho, local, abrirModal,
  fmtNota, fmtData, fmtCompetencia, fmtMoeda, classeNota, carregando, mascote, MESES_LONGOS, competenciaAtual,
  TELAS,
} from './comum.js';
import { registrarValoresNosGraficos } from './graficos.js';

registrarValoresNosGraficos();

const raiz = document.getElementById('conteudo');
const CORES = ['#0F234E', '#D98816', '#4A6FB5', '#F2B765', '#1E8A5A', '#8A95AE'];
const STATUS = {
  aguardando_avaliacao: 'Aguardando avaliação', elegivel: 'Elegível', nao_elegivel: 'Não elegível',
  aprovada: 'Premiação aprovada', pagamento_pendente: 'Pagamento pendente', pago: 'Pago',
};
// Conquistado = definido e nao reprovado (aguardando avaliacao nunca conta)
const CONQUISTADO = ['elegivel', 'aprovada', 'pagamento_pendente', 'pago'];
const PENDENTE_PAGAMENTO = ['elegivel', 'pagamento_pendente'];
// Premiacao paga e depois recalculada: o pagamento original fica, mas o que vale
// como conquistado e o resultado recalculado (a diferenca vai para regularizacao).
const recalculadaPaga = (x) => x.status === 'pago' && !!x.recalculado_status;
const conquistado = (x) => (recalculadaPaga(x) ? x.recalculado_status === 'elegivel' : CONQUISTADO.includes(x.status));
const valorConquistado = (x) => (recalculadaPaga(x) ? (x.recalculado_status === 'elegivel' ? Number(x.recalculado_valor || 0) : 0) : (CONQUISTADO.includes(x.status) ? Number(x.valor || 0) : 0));
const somaConquistado = (l) => l.reduce((t, x) => t + valorConquistado(x), 0);
const SITUACAO_REG = { pendente: 'Pendente', regularizada: 'Regularizada', dispensada: 'Dispensada', sem_diferenca: 'Sem diferença (encerrada)' };
const TRI = ['1º trimestre · janeiro a março', '2º trimestre · abril a junho', '3º trimestre · julho a setembro', '4º trimestre · outubro a dezembro'];

let perfil;
let ref = { unidades: [], setores: [], modalidades: [], classificacoes: [] };
let D = { prem: [], sorteios: [], comps: [], config: [], recalc: [], regs: [] };
let graficos = [];
let aba = 'geral';
const el = {};

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

async function iniciar() {
  trocar(raiz, carregando());
  perfil = await exigirLogin(raiz, TELAS.premiacoes);
  if (!perfil) return;
  montarCabecalho(perfil, 'premiacoes.html');
  Chart.defaults.font.family = getComputedStyle(document.documentElement).fontFamily;
  Chart.defaults.color = '#5B6782';
  const [u, s, m, c] = await Promise.all([
    dados.de('unidades').campos('id, nome').ordenar('nome'),
    dados.de('setores').campos('id, nome, unidade_id, classificacao').ordenar('nome'),
    dados.de('modalidades_premiacao').campos('*').ordenar('ordem'),
    dados.executar('classificacoes_area'),
  ]);
  for (const r of [u, s, m, c]) if (r.error) throw r.error;
  ref = { unidades: u.data.filter((x) => perfil.podeVerDetalhe(x.id)), setores: s.data, modalidades: m.data, classificacoes: c.data || [] };
  montarTela();
  await atualizar(true);
}

const opt = (v, t) => h('option', { value: v }, t);
const lbl = (t, c) => h('label', null, t, c);
const kpi = (r, v, dica) => h('div', { class: 'kpi', title: dica || null }, h('div', { class: 'rotulo' }, r), h('div', { class: 'valor' }, v));
const cartao = (t, ...c) => h('section', { class: 'cartao' }, t ? h('h2', null, t) : null, ...c);
const vazio = (t = 'Nenhuma premiação no filtro selecionado.') => h('p', { class: 'vazio' }, t);
const td = (r, v, num) => h('td', { 'data-rotulo': r, class: num ? 'num' : null }, v);
const soma = (l) => l.reduce((s, x) => s + Number(x.valor || 0), 0);
const nomeUn = (id) => ref.unidades.find((x) => x.id === id)?.nome || '';
const etiqueta = (st) => h('span', { class: `etiqueta premio-${st}` }, STATUS[st] || st);
function tabela(cab, linhas) {
  if (!linhas.length) return vazio();
  return h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
    h('thead', null, h('tr', null, cab.map(([t, n]) => h('th', { class: n ? 'num' : null }, t)))), h('tbody', null, linhas)));
}
function grafico(tipo, dadosG, extra = {}, altura = 280) {
  const canvas = h('canvas', { role: 'img', 'aria-label': 'Gráfico' });
  const caixa = h('div', { class: 'grafico' }, canvas);
  caixa.style.height = `${altura}px`;
  requestAnimationFrame(() => graficos.push(new Chart(canvas, { type: tipo, data: dadosG,
    options: { responsive: true, maintainAspectRatio: false, animation: { duration: 250 }, plugins: { legend: { position: 'bottom', labels: { boxWidth: 12, usePointStyle: true } } }, ...extra } })));
  return caixa;
}

// ---------------------------------------------------------------------
// Filtros
// ---------------------------------------------------------------------
function montarTela() {
  const salvo = local.ler('filtros-premiacoes', {});
  const anoAtual = new Date().getFullYear();
  el.unidade = h('select', null, ref.unidades.length > 1 ? opt('', 'Todas (consolidado)') : null, ref.unidades.map((x) => opt(x.id, x.nome)));
  el.ano = h('select', null, Array.from({ length: 5 }, (_, i) => anoAtual - i).map((a) => opt(a, String(a))));
  el.mes = h('select', null, opt('', 'Todos'), MESES_LONGOS.map((m, i) => opt(i + 1, m)));
  el.tri = h('select', null, opt('', 'Todos'), [1, 2, 3, 4].map((t) => opt(t, `${t}º trimestre`)));
  el.classif = h('select', null, opt('', 'Todas'), ref.classificacoes.map((c) => opt(c, c)));
  el.setor = h('select');
  el.modalidade = h('select', null, opt('', 'Todas'), ref.modalidades.map((m) => opt(m.codigo, m.nome)));
  el.status = h('select', null, opt('', 'Todos'), Object.entries(STATUS).map(([k, v]) => opt(k, v)));
  for (const k of ['unidade', 'ano', 'mes', 'tri', 'classif', 'modalidade', 'status']) if (salvo[k] !== undefined && [...el[k].options].some((o) => o.value === String(salvo[k]))) el[k].value = String(salvo[k]);
  if (!el.ano.value) el.ano.value = String(anoAtual);
  preencherSetores(salvo.setor || '');
  el.ano.addEventListener('change', () => atualizar(true));
  for (const c of [el.setor, el.modalidade, el.status]) c.addEventListener('change', () => { gravar(); desenhar(); });
  for (const c of [el.unidade, el.classif]) c.addEventListener('change', () => { preencherSetores(''); gravar(); desenhar(); });
  const exclusivo = (atual) => () => { for (const k of ['mes', 'tri']) if (el[k] !== atual) el[k].value = ''; gravar(); desenhar(); };
  el.mes.addEventListener('change', exclusivo(el.mes));
  el.tri.addEventListener('change', exclusivo(el.tri));

  el.info = h('p', { class: 'sutil' });
  el.conteudo = h('div');
  const abas = [['geral', 'Painel'], ['linha', 'Linha do tempo'], ['trofeu', 'Troféu Rotativo'], ['historico', 'Histórico e pagamentos'], ['recalculos', 'Recálculos e regularizações']];
  const botoes = abas.map(([id, nome]) => h('button', { class: 'botao', role: 'tab', 'aria-selected': String(id === aba), dataset: { aba: id },
    onclick: () => { aba = id; for (const b of botoes) b.setAttribute('aria-selected', String(b.dataset.aba === id)); desenhar(); } }, nome));
  const admin = perfil.pode('premiacoes.administrar');
  trocar(raiz,
    h('section', { class: 'boas-vindas' }, mascote('', ''),
      h('div', null, h('h1', null, 'Premiações do Programa 5S'),
        h('p', null, 'Troféu Rotativo, premiações mensais e trimestrais por unidade: elegibilidade, valores, linha do tempo e pagamentos.'))),
    h('details', { class: 'cartao painel-filtros', open: window.matchMedia('(min-width: 720px)').matches },
      h('summary', { class: 'filtros-topo' }, h('h2', null, 'Filtros'), h('span', { class: 'botao botao-leve' }, 'Mostrar / ocultar')),
      h('div', { class: 'filtros' }, lbl('Unidade', el.unidade), lbl('Ano', el.ano), lbl('Mês', el.mes), lbl('Trimestre', el.tri),
        lbl('Classificação', el.classif), lbl('Setor', el.setor), lbl('Modalidade', el.modalidade), lbl('Status', el.status)),
      h('div', { class: 'acoes' },
        h('button', { class: 'botao', onclick: limparFiltros }, 'Limpar filtros'),
        admin ? h('button', { class: 'botao', onclick: () => atualizar(true) }, 'Atualizar apuração') : null,
        admin ? h('a', { class: 'botao botao-leve', href: 'admin.html#premiacoes' }, 'Setores participantes') : null)),
    el.info,
    h('div', { class: 'abas', role: 'tablist' }, botoes),
    el.conteudo);
}

function preencherSetores(valor) {
  const u = el.unidade.value; const c = el.classif.value;
  const lista = ref.setores.filter((s) => ref.unidades.some((x) => x.id === s.unidade_id) && (!u || String(s.unidade_id) === u) && (!c || s.classificacao === c));
  trocar(el.setor, opt('', 'Todos'), lista.map((s) => opt(s.id, u ? s.nome : `${s.nome} (${nomeUn(s.unidade_id)})`)));
  el.setor.value = lista.some((s) => String(s.id) === String(valor)) ? String(valor) : '';
}
// Limpar filtros: todas as unidades (ou a unica), ano atual e o resto em "Todos"
function limparFiltros() {
  local.apagar('filtros-premiacoes');
  el.unidade.value = el.unidade.options[0]?.value ?? '';
  el.ano.value = String(new Date().getFullYear());
  for (const k of ['mes', 'tri', 'classif', 'modalidade', 'status']) el[k].value = '';
  preencherSetores('');
  atualizar();
}
const gravar = () => local.gravar('filtros-premiacoes', Object.fromEntries(['unidade', 'ano', 'mes', 'tri', 'classif', 'setor', 'modalidade', 'status'].map((k) => [k, el[k].value])));

// ---------------------------------------------------------------------
// Carga: apura (administrador) e le o resultado
// ---------------------------------------------------------------------
let carga = 0;
async function atualizar(apurar = false) {
  const minha = ++carga;   // so a carga mais recente desenha (troca rapida de filtros)
  gravar();
  trocar(el.info, apurar && perfil.pode('premiacoes.administrar') ? 'Apurando as premiações...' : 'Carregando...');
  try {
    const ano = Number(el.ano.value);
    if (apurar) {
      for (const u of ref.unidades.filter((x) => perfil.administra(x.id, 'premiacoes.administrar'))) {
        const { error } = await dados.executar('apurar_premiacoes', { p_unidade: u.id, p_ano: ano });
        if (error) throw error;
      }
    }
    const de = `${ano}-01-01`; const ate = `${ano}-12-01`;
    const [p, so, co, cf, rc, rg] = await Promise.all([
      dados.de('vw_premiacoes').campos('*').maiorIgual('competencia', de).menorIgual('competencia', ate).ordenar('competencia').ordenar('setor').limite(10000),
      dados.de('vw_sorteios_premiacao').campos('*').maiorIgual('competencia', de).menorIgual('competencia', ate).ordenar('realizado_em', { desc: true }),
      dados.de('competencias').campos('unidade_id, competencia, status, fechada_em').maiorIgual('competencia', de).menorIgual('competencia', ate),
      dados.de('vw_configuracao_premiacoes').campos('id, unidade_id, setor_id, modalidade, ativo, vigencia_inicio, vigencia_fim, valor'),
      dados.de('vw_recalculos_premiacoes').campos('*').maiorIgual('competencia', de).menorIgual('competencia', ate).ordenar('criado_em', { desc: true }).ordenar('id', { desc: true }).limite(5000),
      dados.de('vw_regularizacoes_premiacoes').campos('*').maiorIgual('competencia', de).menorIgual('competencia', ate).ordenar('criada_em', { desc: true }),
    ]);
    for (const r of [p, so, co, cf, rc, rg]) if (r.error) throw r.error;
    if (minha !== carga) return;
    D = { prem: p.data, sorteios: so.data, comps: co.data, config: cf.data, recalc: rc.data, regs: rg.data };
    desenhar();
    trocar(el.info, `Atualizado às ${new Date().toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' })} · ${D.prem.length} apuração(ões) em ${ano}.`);
  } catch (e) {
    trocar(el.info, '');
    aviso('Não foi possível carregar as premiações: ' + mensagemErro(e), 'erro', 8000);
  }
}

function filtrados() {
  return D.prem.filter((x) => (!el.unidade.value || String(x.unidade_id) === el.unidade.value)
    && (!el.mes.value || (x.periodicidade === 'mensal' ? x.mes === Number(el.mes.value) : x.trimestre === Math.floor((Number(el.mes.value) - 1) / 3) + 1))
    && (!el.tri.value || x.trimestre === Number(el.tri.value))
    && (!el.classif.value || x.classificacao === el.classif.value)
    && (!el.setor.value || String(x.setor_id) === el.setor.value)
    && (!el.modalidade.value || x.modalidade === el.modalidade.value)
    && (!el.status.value || x.status === el.status.value));
}

function desenhar() {
  for (const g of graficos) g.destroy();
  graficos = [];
  const fn = { geral: abaGeral, linha: abaLinha, trofeu: abaTrofeu, historico: abaHistorico, recalculos: abaRecalculos }[aba];
  trocar(el.conteudo, fn(filtrados()));
}

// ---------------------------------------------------------------------
// 1. PAINEL
// ---------------------------------------------------------------------
function abaGeral(P) {
  const fin = P.filter((x) => x.tipo_premio === 'financeiro');
  const conq = P.filter(conquistado);
  const conqFin = fin.filter(conquistado);
  const porUn = [...new Set(P.map((x) => x.unidade))].sort();
  const meses = Array.from({ length: 12 }, (_, i) => i + 1);
  return h('div', null,
    h('div', { class: 'kpis' },
      kpi('Premiações mensais', String(conq.filter((x) => x.periodicidade === 'mensal').length), 'Conquistadas (elegíveis, aprovadas ou pagas), inclui o Troféu Rotativo'),
      kpi('Premiações trimestrais', String(conq.filter((x) => x.periodicidade === 'trimestral').length)),
      kpi('Setores premiados', String(new Set(conq.map((x) => x.setor_id)).size)),
      kpi('Valor total previsto', fmtMoeda(soma(fin)), 'Soma dos valores de todos os setores participantes nos períodos apurados'),
      kpi('Valor conquistado', fmtMoeda(somaConquistado(conqFin)), 'Elegíveis, aprovadas e pagas. Aguardando avaliação não conta.'),
      kpi('Pendente de pagamento', fmtMoeda(soma(fin.filter((x) => PENDENTE_PAGAMENTO.includes(x.status)))), 'Elegíveis ainda não pagas e aprovadas aguardando pagamento'),
      kpi('Valor pago', fmtMoeda(soma(fin.filter((x) => x.status === 'pago')))),
      kpi('Aguardando avaliação', String(P.filter((x) => x.status === 'aguardando_avaliacao').length)),
      kpi('Regularizações pendentes', `${P.filter((x) => x.regularizacao_id).length} · ${fmtMoeda(P.reduce((t, x) => t + Number(x.regularizacao_diferenca || 0), 0))}`, 'Premiações pagas cujo recálculo mudou o valor devido: diferença a pagar (+) ou a devolver (−)')),
    P.length ? null : cartao(null, mascote(), vazio('Nenhuma premiação apurada para este filtro. O administrador escolhe os setores participantes em Admin › Premiações.')),
    P.length ? h('div', { class: 'graficos' },
      cartao('Distribuição dos valores por unidade', grafico('bar', {
        labels: porUn,
        datasets: [
          { label: 'Previsto', data: porUn.map((u) => soma(fin.filter((x) => x.unidade === u))), backgroundColor: '#C9D2E6', borderRadius: 6 },
          { label: 'Conquistado', data: porUn.map((u) => somaConquistado(conqFin.filter((x) => x.unidade === u))), backgroundColor: '#0F234E', borderRadius: 6 },
          { label: 'Pago', data: porUn.map((u) => soma(fin.filter((x) => x.unidade === u && x.status === 'pago'))), backgroundColor: '#1E8A5A', borderRadius: 6 }],
      }, { scales: { y: { beginAtZero: true, ticks: { callback: (v) => fmtMoeda(v) } } } })),
      cartao('Valor conquistado por mês', grafico('bar', {
        labels: MESES_LONGOS.map((m) => m.slice(0, 3)),
        datasets: ref.modalidades.filter((m) => m.tipo_premio === 'financeiro').map((m, i) => ({
          label: m.nome, backgroundColor: CORES[(i + 1) % CORES.length], borderRadius: 4, stack: 'v',
          data: meses.map((mm) => somaConquistado(conqFin.filter((x) => x.modalidade === m.codigo && Number(x.periodo_fim.slice(5, 7)) === mm))) })),
      }, { scales: { x: { stacked: true }, y: { stacked: true, beginAtZero: true, ticks: { callback: (v) => fmtMoeda(v) } } } })),
      cartao('Situação das apurações', grafico('doughnut', {
        labels: Object.values(STATUS),
        datasets: [{ data: Object.keys(STATUS).map((k) => P.filter((x) => x.status === k).length), backgroundColor: ['#8A95AE', '#4A6FB5', '#C2362F', '#0F234E', '#D98816', '#1E8A5A'] }],
      }))) : null,
    cartao('Modalidades e valores previstos', tabela([['Modalidade'], ['Periodicidade'], ['Valor'], ['Regra']],
      ref.modalidades.map((m) => h('tr', null, td('Modalidade', h('strong', null, m.nome)), td('Periodicidade', m.periodicidade === 'mensal' ? 'Mensal' : 'Trimestral'),
        td('Valor', m.tipo_premio === 'trofeu' ? 'Premiação não financeira' : m.valor_padrao === null ? 'Parametrizável' : fmtMoeda(m.valor_padrao)),
        h('td', { class: 'texto-longo', 'data-rotulo': 'Regra' }, m.descricao))))));
}

// ---------------------------------------------------------------------
// 2. LINHA DO TEMPO (trimestres)
// ---------------------------------------------------------------------
function abaLinha(P) {
  const ano = Number(el.ano.value);
  const comp = competenciaAtual();
  const fechamento = (t) => {
    const ultimo = `${ano}-${String(t * 3).padStart(2, '0')}-01`;
    const un = el.unidade.value ? [Number(el.unidade.value)] : ref.unidades.map((x) => x.id);
    const cs = D.comps.filter((c) => c.competencia === ultimo && un.includes(c.unidade_id));
    if (cs.length === un.length && cs.every((c) => c.status === 'fechada')) return `Fechado em ${fmtData(cs.map((c) => c.fechada_em).sort().at(-1))}`;
    return ultimo < comp ? 'Aguardando fechamento do mês' : `Apuração até ${fmtCompetencia(ultimo)}`;
  };
  const blocos = [1, 2, 3, 4].map((t) => {
    const l = P.filter((x) => x.trimestre === t);
    const grupos = [
      ['Premiações mensais · áreas produtivas/operacionais', l.filter((x) => x.modalidade === 'operacional_mensal')],
      ['Troféu Rotativo 5S (mensal)', l.filter((x) => x.modalidade === 'trofeu_rotativo')],
      ['Premiação trimestral · áreas administrativas', l.filter((x) => x.modalidade === 'administrativa_trimestral')],
      ['Premiação trimestral · áreas de suporte', l.filter((x) => x.modalidade === 'suporte_trimestral')],
    ];
    const pagos = l.filter((x) => x.status === 'pago');
    const futuro = `${ano}-${String((t - 1) * 3 + 1).padStart(2, '0')}-01` > comp;
    return h('article', { class: `linha-tempo-item ${futuro ? 'futuro' : ''}` },
      h('div', { class: 'linha-tempo-marco' }, h('strong', null, `${t}º tri`)),
      h('div', { class: 'cartao' },
        h('div', { class: 'filtros-topo' }, h('h3', null, TRI[t - 1]), h('span', { class: 'sutil' }, futuro ? 'Período ainda não iniciado' : fechamento(t))),
        h('div', { class: 'kpis compactos' },
          kpi('Participantes', String(new Set(l.map((x) => `${x.setor_id}|${x.modalidade}`)).size)),
          kpi('Elegíveis', String(l.filter(conquistado).length)),
          kpi('Previsto', fmtMoeda(soma(l.filter((x) => x.tipo_premio === 'financeiro')))),
          kpi('Conquistado', fmtMoeda(somaConquistado(l.filter((x) => x.tipo_premio === 'financeiro')))),
          kpi('Pago', fmtMoeda(soma(pagos)))),
        h('ul', { class: 'linha-tempo-grupos' }, grupos.map(([nome, g]) => h('li', null,
          h('strong', null, nome), ' · ',
          g.length ? `${new Set(g.map((x) => x.setor_id)).size} participante(s), ${g.filter(conquistado).length} elegível(is)${g[0].tipo_premio === 'financeiro' ? `, ${fmtMoeda(somaConquistado(g))} conquistado` : ''}`
            : h('span', { class: 'sutil' }, 'sem participantes'),
          g.some((x) => x.status === 'aguardando_avaliacao') ? h('span', { class: 'sutil' }, ` · ${g.filter((x) => x.status === 'aguardando_avaliacao').length} aguardando avaliação`) : null))),
        pagos.length ? h('details', null, h('summary', null, `Pagamentos registrados (${pagos.length})`),
          h('ul', null, pagos.map((x) => h('li', null, `${fmtData(x.pago_em)} · ${x.setor} (${x.unidade}) · ${x.modalidade_nome} · ${fmtMoeda(x.valor)}`)))) : null));
  });
  return h('div', null,
    h('p', { class: 'sutil' }, 'Períodos de apuração do ano, com participantes, elegíveis e valores. Premiações aguardando avaliação não entram como conquistadas.'),
    h('div', { class: 'linha-tempo' }, blocos));
}

// ---------------------------------------------------------------------
// 3. TROFEU ROTATIVO (por unidade e mes)
// ---------------------------------------------------------------------
function abaTrofeu(P) {
  const T = P.filter((x) => x.modalidade === 'trofeu_rotativo');
  const un = [...new Set(T.map((x) => x.unidade_id))].sort((a, b) => nomeUn(a).localeCompare(nomeUn(b)));
  if (!T.length) return cartao(null, mascote(), vazio('Nenhum setor participa do Troféu Rotativo neste filtro.'));
  return h('div', null,
    h('p', { class: 'sutil' }, 'Concorrem as áreas com nota final igual ou acima da mínima (8) na Auditoria do Mês. A maior nota fica com a tutela mensal; empate vai para sorteio entre as áreas empatadas.'),
    un.map((uid) => {
      const lu = T.filter((x) => x.unidade_id === uid);
      const meses = [...new Set(lu.map((x) => x.competencia))].sort().reverse();
      return cartao(`Troféu Rotativo · ${nomeUn(uid)}`, tabela([['Mês'], ['Vencedor'], ['Nota', true], ['Concorrentes (≥ 8)', true], ['Situação'], ['']],
        meses.map((m) => {
          const lm = lu.filter((x) => x.competencia === m);
          const venc = lm.find(conquistado);
          const empate = lm.filter((x) => x.status === 'aguardando_avaliacao' && (x.criterios_pendentes || [])[0]?.startsWith('Empate'));
          const sorteio = D.sorteios.find((s) => s.unidade_id === uid && s.competencia === m);
          const concorrentes = lm.filter((x) => (x.criterios_atendidos || []).some((c) => c.startsWith('Nota igual ou acima'))).length;
          return h('tr', null, td('Mês', fmtCompetencia(m)),
            td('Vencedor', venc ? h('strong', null, `🏆 ${venc.setor}`) : empate.length ? `Empate: ${empate.map((x) => x.setor).join(', ')}` : h('span', { class: 'sutil' }, lm.every((x) => x.status === 'aguardando_avaliacao') ? 'Aguardando auditorias' : 'Sem área elegível')),
            td('Nota', venc ? h('span', { class: `nota ${classeNota(venc.nota)}` }, fmtNota(venc.nota)) : empate.length ? fmtNota(empate[0].nota) : '—', true),
            td('Concorrentes (≥ 8)', String(concorrentes), true),
            td('Situação', venc ? h('span', null, etiqueta(venc.status), sorteio ? h('span', { class: 'sutil bloco' }, `Sorteio ${sorteio.metodo === 'eletronico' ? 'eletrônico' : 'presencial'} em ${fmtData(sorteio.realizado_em)} por ${sorteio.realizado_por || '—'}`) : null)
              : empate.length ? etiqueta('aguardando_avaliacao') : '—'),
            td('', empate.length && perfil.administra(uid, 'premiacoes.administrar') ? h('button', { class: 'botao botao-primario', onclick: () => formSorteio(uid, m, empate) }, 'Registrar sorteio') : null));
        })));
    }),
    D.sorteios.length ? cartao('Sorteios registrados', tabela([['Mês'], ['Unidade'], ['Participantes'], ['Nota empatada', true], ['Resultado'], ['Método'], ['Data'], ['Responsável'], ['Observações']],
      D.sorteios.filter((s) => !el.unidade.value || String(s.unidade_id) === el.unidade.value).map((s) => h('tr', null, td('Mês', fmtCompetencia(s.competencia)), td('Unidade', s.unidade),
        h('td', { class: 'texto-longo', 'data-rotulo': 'Participantes' }, s.participantes), td('Nota empatada', fmtNota(s.nota_empate), true), td('Resultado', h('strong', null, s.vencedor)),
        td('Método', s.metodo === 'eletronico' ? 'Eletrônico (sistema)' : 'Presencial'), td('Data', fmtData(s.realizado_em)), td('Responsável', s.realizado_por || '—'), td('Observações', s.observacoes || '—'))))) : null);
}

function formSorteio(uid, comp, empatados) {
  const metodo = h('select', null, opt('eletronico', 'Sorteio eletrônico (o sistema sorteia agora)'), opt('manual', 'Registrar resultado de sorteio presencial'));
  const vencedor = h('select', null, empatados.map((x) => opt(x.setor_id, x.setor)));
  const caixaV = lbl('Área sorteada', vencedor);
  const obs = h('textarea', { rows: '2', maxlength: '500', placeholder: 'Ex.: sorteio na reunião de 5S com os responsáveis' });
  const ajustar = () => { caixaV.hidden = metodo.value !== 'manual'; };
  metodo.addEventListener('change', ajustar);
  ajustar();
  const fechar = abrirModal(`Sorteio do Troféu · ${nomeUn(uid)} · ${fmtCompetencia(comp)}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const { data, error } = await dados.executar('registrar_sorteio_trofeu', {
        p_unidade: uid, p_competencia: comp, p_metodo: metodo.value, p_vencedor: metodo.value === 'manual' ? Number(vencedor.value) : null, p_observacoes: obs.value || null });
      if (error) { aviso(mensagemErro(error), 'erro', 7000); return; }
      const nome = empatados.find((x) => x.setor_id === Number(data))?.setor || '';
      aviso(`Sorteio registrado. Vencedor: ${nome}.`, 'ok', 7000);
      fechar();
      atualizar(false);
    },
  }, h('p', null, `Empate na maior nota (${fmtNota(empatados[0].nota)}) entre: `, h('strong', null, empatados.map((x) => x.setor).join(', ')), '.'),
  lbl('Como foi o sorteio', metodo), caixaV, lbl('Observações', obs),
  h('p', { class: 'sutil' }, 'Ficam registrados a data, os participantes, o resultado e o responsável.'),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Registrar sorteio')));
}

// ---------------------------------------------------------------------
// 4. HISTORICO E PAGAMENTOS
// ---------------------------------------------------------------------
let limite = 60;
function abaHistorico(P) {
  const lista = [...P].sort((a, b) => b.competencia.localeCompare(a.competencia) || a.unidade.localeCompare(b.unidade) || a.setor.localeCompare(b.setor));
  const periodo = (x) => (x.periodicidade === 'mensal' ? fmtCompetencia(x.competencia) : `${x.trimestre}º tri/${x.ano}`);
  return cartao(null,
    h('div', { class: 'filtros-topo' }, h('h2', null, `Histórico de premiações (${lista.length})`), h('button', { class: 'botao', onclick: () => exportar(lista) }, 'Exportar para Excel')),
    tabela([['Período'], ['Unidade'], ['Setor'], ['Modalidade'], ['Nota', true], ['Critérios'], ['Valor', true], ['Status'], ['Validação / pagamento'], ['']],
      lista.slice(0, limite).map((x) => h('tr', null,
        td('Período', periodo(x)), td('Unidade', x.unidade), td('Setor', h('span', null, x.setor, h('span', { class: 'sutil bloco' }, x.classificacao))), td('Modalidade', x.modalidade_nome),
        td('Nota', x.nota === null ? '—' : h('span', { class: `nota ${classeNota(x.nota)}` }, fmtNota(x.nota)), true),
        h('td', { class: 'texto-longo', 'data-rotulo': 'Critérios' }, criterios(x)),
        td('Valor', x.tipo_premio === 'trofeu' ? 'Troféu' : x.valor === null ? 'A definir' : fmtMoeda(x.valor), true),
        td('Status', h('span', null, etiqueta(x.status), x.periodo_fechado ? null : h('span', { class: 'sutil bloco' }, 'período aberto'))),
        td('Validação / pagamento', h('span', null, [x.validado_em ? `Validado em ${fmtData(x.validado_em)} por ${x.validado_por || '—'}` : null, x.pago_em ? `Pago em ${fmtData(x.pago_em)}` : null, x.observacoes].filter(Boolean).join(' · ') || '—',
          recalculadaPaga(x) ? h('span', { class: 'bloco aviso-recalculo' }, `Recalculado em ${fmtData(x.recalculado_em)}: ${STATUS[x.recalculado_status]}, nota ${fmtNota(x.recalculado_nota)}${x.regularizacao_id ? ` · regularização pendente ${fmtMoeda(x.regularizacao_diferenca)}` : ''}`) : null,
          x.qtd_recalculos ? h('button', { class: 'botao botao-leve bloco', onclick: () => verRecalculos(x) }, `Ver ${x.qtd_recalculos} recálculo(s)`) : null)),
        td('', perfil.administra(x.unidade_id, 'premiacoes.administrar') ? acoes(x) : null)))),
    lista.length > limite ? h('div', { class: 'acoes' }, h('button', { class: 'botao', onclick: () => { limite += 60; desenhar(); } }, `Mostrar mais (${limite} de ${lista.length})`)) : null);
}

function criterios(x) {
  const li = (c, cls) => h('li', { class: cls }, c);
  return h('ul', { class: 'criterios' },
    (x.criterios_atendidos || []).map((c) => li(`✓ ${c}`, 'ok')),
    (x.criterios_nao_atendidos || []).map((c) => li(`✗ ${c}`, 'falhou')),
    (x.criterios_pendentes || []).map((c) => li(`… ${c}`, 'pendente')));
}

function acoes(x) {
  const b = [];
  if (x.status === 'elegivel') b.push(h('button', { class: 'botao botao-primario', disabled: !x.periodo_fechado, title: x.periodo_fechado ? null : 'Feche o mês no Fechamento do mês para aprovar', onclick: () => acao(x, 'aprovar') }, 'Aprovar'));
  if (x.status === 'pagamento_pendente') b.push(h('button', { class: 'botao botao-primario', onclick: () => formPagamento(x) }, 'Registrar pagamento'));
  b.push(h('button', { class: 'botao botao-leve', onclick: () => formObservacao(x) }, 'Observação'));
  if (perfil.mestre && ['aprovada', 'pagamento_pendente', 'pago', 'elegivel', 'nao_elegivel'].includes(x.status) && x.periodo_fechado) {
    b.push(h('button', { class: 'botao botao-leve', onclick: () => formReabrir(x) }, 'Reabrir'));
  }
  return h('div', { class: 'acoes-linha' }, b);
}

async function acao(x, nome, extra = {}) {
  const { error } = await dados.executar('atualizar_premiacao', { p_id: x.id, p_acao: nome, p_data: extra.data || null, p_observacoes: extra.obs || null });
  if (error) { aviso(mensagemErro(error), 'erro', 7000); return false; }
  aviso({ aprovar: 'Premiação aprovada.', pagar: 'Pagamento registrado.', reabrir: 'Premiação reaberta e recalculada.', observacao: 'Observação salva.' }[nome], 'ok');
  await atualizar(false);
  return true;
}
function formPagamento(x) {
  const data = h('input', { type: 'date', required: true, value: new Date().toISOString().slice(0, 10) });
  const obs = h('input', { type: 'text', maxlength: '200', placeholder: 'Ex.: carga Alelo' });
  const fechar = abrirModal(`Pagamento · ${x.setor} · ${fmtMoeda(x.valor)}`, h('form', { onsubmit: async (ev) => { ev.preventDefault(); if (await acao(x, 'pagar', { data: data.value, obs: obs.value })) fechar(); } },
    lbl('Data do pagamento', data), lbl('Observação', obs), h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Registrar pagamento')));
}
function formObservacao(x) {
  const obs = h('textarea', { rows: '3', maxlength: '1000' }, x.observacoes || '');
  const fechar = abrirModal(`Observação · ${x.setor}`, h('form', { onsubmit: async (ev) => { ev.preventDefault(); if (await acao(x, 'observacao', { obs: obs.value })) fechar(); } },
    lbl('Observação', obs), h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}
function formReabrir(x) {
  const obs = h('textarea', { rows: '2', maxlength: '1000', required: true, minlength: '5' });
  const fechar = abrirModal(`Reabrir · ${x.setor}`, h('form', { onsubmit: async (ev) => { ev.preventDefault(); if (await acao(x, 'reabrir', { obs: obs.value })) fechar(); } },
    h('p', null, 'A premiação volta para apuração e é recalculada com os dados atuais. Use só para corrigir um erro.'),
    lbl('Motivo', obs), h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Reabrir')));
}

// ---------------------------------------------------------------------
// 5. RECALCULOS E REGULARIZACOES
// ---------------------------------------------------------------------
const periodoTxt = (x) => (x.periodicidade === 'trimestral' || x.modalidade?.includes('trimestral') ? `${Math.floor((Number(x.competencia.slice(5, 7)) - 1) / 3) + 1}º tri/${x.competencia.slice(0, 4)}` : fmtCompetencia(x.competencia));
function linhaRecalculo(r) {
  return h('tr', null,
    td('Data', new Date(r.criado_em).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' })),
    td('Período', periodoTxt(r)), td('Unidade', r.unidade), td('Setor', r.setor), td('Modalidade', r.modalidade_nome),
    td('Auditoria de origem', r.auditoria_origem_numero ? `nº ${r.auditoria_origem_numero} · ${r.auditoria_origem_setor} · ${r.tipo_auditoria_origem}${r.nota_auditoria_anterior !== null || r.nota_auditoria_nova !== null ? ` · ${fmtNota(r.nota_auditoria_anterior)} → ${fmtNota(r.nota_auditoria_nova)}` : ''}` : '—'),
    td('Resultado', h('span', null, etiqueta(r.status_anterior), ' → ', etiqueta(r.status_novo), r.validacao_desfeita ? h('span', { class: 'sutil bloco' }, 'validação desfeita') : null, r.premiacao_paga ? h('span', { class: 'sutil bloco' }, 'premiação já paga: pagamento preservado') : null)),
    td('Valor conquistado', r.tipo_premio === 'trofeu' ? 'Troféu' : `${fmtMoeda(r.conquistado_anterior)} → ${fmtMoeda(r.conquistado_novo)}`, true),
    h('td', { class: 'texto-longo', 'data-rotulo': 'Motivo' }, r.motivo), td('Responsável', r.responsavel));
}
const CAB_RECALC = [['Data'], ['Período'], ['Unidade'], ['Setor'], ['Modalidade'], ['Auditoria de origem'], ['Resultado'], ['Valor conquistado', true], ['Motivo'], ['Responsável']];
function verRecalculos(x) {
  const l = D.recalc.filter((r) => r.premiacao_id === x.id);
  abrirModal(`Recálculos · ${x.setor} · ${x.modalidade_nome}`, h('div', null,
    h('p', { class: 'sutil' }, 'Cada mudança no resultado desta premiação, da mais recente para a mais antiga. As apurações anteriores ficam guardadas.'),
    l.length ? tabela(CAB_RECALC, l.map(linhaRecalculo)) : vazio('Nenhum recálculo no ano carregado.')));
}
function abaRecalculos(P) {
  const ids = new Set(P.map((x) => x.id));
  const regs = D.regs.filter((g) => ids.has(g.premiacao_id));
  const rec = D.recalc.filter((r) => ids.has(r.premiacao_id));
  const pend = regs.filter((g) => g.situacao === 'pendente');
  return h('div', null,
    h('div', { class: 'kpis' },
      kpi('Recálculos com mudança', String(rec.length), 'Cada vez que uma alteração de nota mudou o resultado de uma premiação'),
      kpi('Premiações recalculadas', String(new Set(rec.map((r) => r.premiacao_id)).size)),
      kpi('Regularizações pendentes', String(pend.length)),
      kpi('Diferença pendente', fmtMoeda(pend.reduce((t, g) => t + Number(g.diferenca || 0), 0)), 'Positiva: pagar a mais. Negativa: valor pago a mais, a devolver ou descontar.')),
    cartao('Regularizações de premiações já pagas',
      h('p', { class: 'sutil' }, 'Quando uma nota muda depois do pagamento, o pagamento original não é alterado. O sistema mostra o resultado original, o recalculado e a diferença; o administrador registra o ajuste feito ou dispensa com justificativa.'),
      regs.length ? tabela([['Período'], ['Unidade'], ['Setor'], ['Modalidade'], ['Pago', true], ['Recalculado'], ['Devido', true], ['Diferença', true], ['Motivo'], ['Situação'], ['']],
        regs.map((g) => h('tr', null, td('Período', periodoTxt(g)), td('Unidade', g.unidade), td('Setor', g.setor), td('Modalidade', g.modalidade_nome),
          td('Pago', `${fmtMoeda(g.valor_pago)}${g.pago_em ? ` em ${fmtData(g.pago_em)}` : ''}`, true), td('Recalculado', etiqueta(g.status_recalculado)),
          td('Devido', fmtMoeda(g.valor_devido), true), td('Diferença', h('strong', { class: Number(g.diferenca) < 0 ? 'texto-erro' : null }, fmtMoeda(g.diferenca)), true),
          h('td', { class: 'texto-longo', 'data-rotulo': 'Motivo' }, g.motivo),
          td('Situação', h('span', null, SITUACAO_REG[g.situacao], g.resolvida_em ? h('span', { class: 'sutil bloco' }, `${fmtData(g.resolvida_em)}${g.resolvida_por ? ` · ${g.resolvida_por}` : ''}${g.observacao ? ` · ${g.observacao}` : ''}`) : null)),
          td('', g.situacao === 'pendente' && perfil.administra(g.unidade_id, 'premiacoes.administrar') ? h('div', { class: 'acoes-linha' },
            h('button', { class: 'botao botao-primario', onclick: () => formRegularizar(g, 'regularizar') }, 'Registrar ajuste'),
            h('button', { class: 'botao botao-leve', onclick: () => formRegularizar(g, 'dispensar') }, 'Dispensar')) : null))))
        : vazio('Nenhuma regularização no filtro.')),
    cartao('Histórico de recálculos',
      h('p', { class: 'sutil' }, 'Toda vez que uma resposta é corrigida (ou, antes da v1.7, uma nota foi ajustada), uma auditoria é cancelada, a penalização muda ou uma nova auditoria entra, o sistema refaz as premiações já apuradas da unidade e do período e registra aqui o que mudou.'),
      rec.length ? tabela(CAB_RECALC, rec.slice(0, 300).map(linhaRecalculo)) : vazio('Nenhum recálculo no filtro.')));
}
function formRegularizar(g, acaoReg) {
  const obs = h('textarea', { rows: '3', maxlength: '1000', required: true, minlength: '5', placeholder: acaoReg === 'regularizar' ? 'Ex.: desconto de R$ 50 na carga de agosto' : 'Motivo da dispensa' });
  const fechar = abrirModal(`${acaoReg === 'regularizar' ? 'Registrar ajuste' : 'Dispensar regularização'} · ${g.setor}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const { error } = await dados.executar('resolver_regularizacao_premiacao', { p_id: g.id, p_acao: acaoReg, p_observacao: obs.value });
      if (error) { aviso(mensagemErro(error), 'erro', 7000); return; }
      aviso(acaoReg === 'regularizar' ? 'Ajuste registrado.' : 'Regularização dispensada.', 'ok');
      fechar(); await atualizar(false);
    },
  },
  h('p', null, `Pago ${fmtMoeda(g.valor_pago)} · devido após o recálculo ${fmtMoeda(g.valor_devido)} · diferença ${fmtMoeda(g.diferenca)}.`),
  lbl(acaoReg === 'regularizar' ? 'O que foi feito' : 'Justificativa', obs),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}

function exportar(lista) {
  if (!lista.length) { aviso('Nada para exportar.', 'alerta'); return; }
  const cel = (v) => { let s = v === null || v === undefined ? '' : String(v); if (/^[=+\-@\t\r]/.test(s)) s = "'" + s; return '"' + s.replace(/"/g, '""') + '"'; };
  const num = (v) => (v === null || v === undefined ? '' : String(v).replace('.', ','));
  const cab = ['Periodo', 'Periodicidade', 'Unidade', 'Setor', 'Classificacao', 'Modalidade', 'Nota', 'Criterios atendidos', 'Criterios nao atendidos', 'Pendencias', 'Valor', 'Status', 'Validado em', 'Validado por', 'Pago em', 'Observacoes'];
  const linhas = lista.map((x) => [x.periodicidade === 'mensal' ? fmtCompetencia(x.competencia) : `${x.trimestre}o tri/${x.ano}`, x.periodicidade, x.unidade, x.setor, x.classificacao, x.modalidade_nome,
    num(x.nota), (x.criterios_atendidos || []).join(' | '), (x.criterios_nao_atendidos || []).join(' | '), (x.criterios_pendentes || []).join(' | '), num(x.valor), STATUS[x.status],
    x.validado_em ? fmtData(x.validado_em) : '', x.validado_por || '', x.pago_em ? fmtData(x.pago_em) : '', x.observacoes || ''].map(cel).join(';'));
  const blob = new Blob(['\ufeff' + [cab.map(cel).join(';'), ...linhas].join('\r\n')], { type: 'text/csv;charset=utf-8' });
  const url = URL.createObjectURL(blob);
  const a = h('a', { href: url, download: `premiacoes_5s_${el.ano.value}.csv` });
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
