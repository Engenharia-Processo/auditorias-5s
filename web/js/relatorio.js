// Relatorios mensal, trimestral, semestral e anual com evidencias fotograficas.
// Organizado por unidade > setor > auditoria > pergunta. As fotos ficam sempre
// com a sua auditoria e pergunta (nunca misturadas). Imprime ou salva em PDF.
import {
  dados, h, trocar, aviso, mensagemErro, exigirLogin, montarCabecalho, local,
  fmtNota, fmtPontos, fmtData, fmtCompetencia, classeNota, carregando, mascote, urlsAssinadas, galeria, MESES_LONGOS,
  TELAS,
} from './comum.js';

const raiz = document.getElementById('conteudo');
const ROTULO = { C: 'Conforme', NC: 'Não conforme', NA: 'N/A' };
let perfil;
const el = {};

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

async function iniciar() {
  trocar(raiz, carregando());
  perfil = await exigirLogin(raiz, TELAS.relatorios);
  if (!perfil) return;
  montarCabecalho(perfil, 'relatorio.html');

  const [u, s, t, c] = await Promise.all([
    dados.de('unidades').campos('id, nome').ordenar('nome'),
    dados.de('setores').campos('id, nome, unidade_id, classificacao').ordenar('nome'),
    dados.executar('tipos_auditoria'),
    dados.executar('classificacoes_area'),
  ]);
  for (const r of [u, s, t, c]) if (r.error) throw r.error;
  const unidades = u.data.filter((x) => perfil.podeUnidade('relatorios.visualizar', x.id));
  const setores = s.data;
  const salvo = local.ler('filtros-relatorio', {});
  const hoje = new Date();
  const opt = (v, txt) => h('option', { value: v }, txt);

  el.periodo = h('select', null, opt('mensal', 'Mensal'), opt('trimestral', 'Trimestral'), opt('semestral', 'Semestral'), opt('anual', 'Anual'));
  el.ano = h('select', null, Array.from({ length: 6 }, (_, i) => hoje.getFullYear() - i).map((a) => opt(a, String(a))));
  el.mes = h('select', null, MESES_LONGOS.map((m, i) => opt(i + 1, m)));
  el.trimestre = h('select', null, opt(1, '1º trimestre (jan–mar)'), opt(2, '2º trimestre (abr–jun)'), opt(3, '3º trimestre (jul–set)'), opt(4, '4º trimestre (out–dez)'));
  el.semestre = h('select', null, opt(1, '1º semestre (jan–jun)'), opt(2, '2º semestre (jul–dez)'));
  el.unidade = h('select', null, opt('', 'Todas'), unidades.map((x) => opt(x.id, x.nome)));
  el.setor = h('select');
  el.classif = h('select', null, opt('', 'Todas'), (c.data || []).map((x) => opt(x, x)));
  el.tipo = h('select', null, opt('', 'Todos'), (t.data || []).map((x) => opt(x, x)));
  el.todas = h('input', { type: 'checkbox' });
  el.fotos = h('input', { type: 'checkbox', checked: true });
  el.periodo.value = salvo.periodo || 'mensal';
  el.ano.value = String(salvo.ano || hoje.getFullYear());
  el.mes.value = String(salvo.mes || hoje.getMonth() + 1);
  el.semestre.value = String(salvo.semestre || (hoje.getMonth() < 6 ? 1 : 2));
  el.trimestre.value = String(salvo.trimestre || Math.floor(hoje.getMonth() / 3) + 1);
  el.unidade.value = salvo.unidade || '';
  el.tipo.value = salvo.tipo || '';
  const caixaMes = lbl('Mês', el.mes);
  const caixaSem = lbl('Semestre', el.semestre);
  const caixaTri = lbl('Trimestre', el.trimestre);
  const ajustar = () => {
    caixaMes.hidden = el.periodo.value !== 'mensal';
    caixaSem.hidden = el.periodo.value !== 'semestral';
    caixaTri.hidden = el.periodo.value !== 'trimestral';
    if (el.fotos.dataset.tocado !== '1') el.fotos.checked = ['mensal', 'trimestral'].includes(el.periodo.value);
  };
  el.fotos.addEventListener('change', () => { el.fotos.dataset.tocado = '1'; });
  // sem "Detalhes e fotos das auditorias" o relatorio sai so com as notas
  if (!perfil.pode('auditorias.consultar')) { el.fotos.checked = false; el.fotos.disabled = true; el.fotos.dataset.tocado = '1'; }
  el.periodo.addEventListener('change', ajustar);
  const preencherSetores = () => {
    const lista = setores.filter((x) => unidades.some((un) => un.id === x.unidade_id) && (!el.unidade.value || String(x.unidade_id) === el.unidade.value)
      && (!el.classif.value || x.classificacao === el.classif.value));
    trocar(el.setor, opt('', 'Todos'), lista.map((x) => opt(x.id, x.nome)));
  };
  preencherSetores();
  el.unidade.addEventListener('change', preencherSetores);
  el.classif.addEventListener('change', preencherSetores);
  el.saida = h('div');
  ajustar();
  // Limpar filtros: tudo volta ao estado inicial da tela (mes atual, todas as unidades)
  limparFiltros = () => {
    local.apagar('filtros-relatorio');
    el.periodo.value = 'mensal';
    el.ano.value = String(hoje.getFullYear());
    el.mes.value = String(hoje.getMonth() + 1);
    el.semestre.value = String(hoje.getMonth() < 6 ? 1 : 2);
    el.trimestre.value = String(Math.floor(hoje.getMonth() / 3) + 1);
    el.unidade.value = ''; el.classif.value = ''; el.tipo.value = '';
    el.todas.checked = false;
    if (!el.fotos.disabled) { delete el.fotos.dataset.tocado; }
    ajustar();
    preencherSetores();
    gerar();
  };

  trocar(raiz,
    h('section', { class: 'boas-vindas nao-imprimir' }, mascote('', ''),
      h('div', null, h('h1', null, 'Relatórios'), h('p', null, 'Mensal, trimestral, semestral ou anual: notas, penalizações, não conformidades e evidências fotográficas.'))),
    h('form', { class: 'cartao nao-imprimir', onsubmit: (ev) => { ev.preventDefault(); gerar(); } },
      h('div', { class: 'filtros' }, lbl('Relatório', el.periodo), lbl('Ano', el.ano), caixaMes, caixaTri, caixaSem,
        lbl('Unidade', el.unidade), lbl('Classificação', el.classif), lbl('Setor', el.setor), lbl('Tipo', el.tipo)),
      h('div', { class: 'checks' },
        h('label', null, el.fotos, 'Incluir fotos'),
        h('label', null, el.todas, 'Mostrar todas as perguntas (não só as com não conformidade, observação ou foto)')),
      h('div', { class: 'acoes' },
        h('button', { class: 'botao botao-primario', type: 'submit' }, 'Gerar relatório'),
        h('button', { class: 'botao', type: 'button', onclick: limparFiltros }, 'Limpar filtros'),
        h('button', { class: 'botao', type: 'button', onclick: () => window.print() }, 'Imprimir / salvar PDF'))),
    el.saida);
  gerar();
}

const lbl = (t, c) => h('label', null, t, c);
let limparFiltros = () => {};

function intervalo() {
  const a = Number(el.ano.value);
  if (el.periodo.value === 'mensal') { const m = String(el.mes.value).padStart(2, '0'); return { de: `${a}-${m}-01`, ate: `${a}-${m}-01`, titulo: `${MESES_LONGOS[Number(m) - 1]} de ${a}` }; }
  if (el.periodo.value === 'trimestral') {
    const t = Number(el.trimestre.value); const m1 = String((t - 1) * 3 + 1).padStart(2, '0'); const m3 = String((t - 1) * 3 + 3).padStart(2, '0');
    return { de: `${a}-${m1}-01`, ate: `${a}-${m3}-01`, titulo: `${t}º trimestre de ${a}` };
  }
  if (el.periodo.value === 'semestral') {
    return el.semestre.value === '1' ? { de: `${a}-01-01`, ate: `${a}-06-01`, titulo: `1º semestre de ${a}` } : { de: `${a}-07-01`, ate: `${a}-12-01`, titulo: `2º semestre de ${a}` };
  }
  return { de: `${a}-01-01`, ate: `${a}-12-01`, titulo: `Ano de ${a}` };
}

function aplicar(q, campoComp = 'competencia') {
  const p = intervalo();
  q = q.maiorIgual(campoComp, p.de).menorIgual(campoComp, p.ate);
  if (el.unidade.value) q = q.igual('unidade_id', Number(el.unidade.value));
  if (el.setor.value) q = q.igual('setor_id', Number(el.setor.value));
  return q;
}

async function buscarAuditorias() {
  const linhas = [];
  for (let de = 0; de < 10000; de += 200) {
    let q = aplicar(dados.de('auditorias')
      .campos('id, numero, unidade_id, setor_id, data_auditoria, competencia, tipo_auditoria, responsavel, nota, penalizacao, nota_final, qtd_conforme, qtd_nao_conforme, qtd_na, observacoes, unidades(nome), setores(nome, classificacao), auditores(nome), origem, colaborador_nome, nota_ajustada, nota_registrada, respostas(pergunta_id, resultado, observacao, perguntas(ordem, secao, texto))')
      .nulo('cancelada_em')).ordenar('competencia').ordenar('data_auditoria').ordenar('numero');
    if (el.tipo.value) q = q.igual('tipo_auditoria', el.tipo.value);
    const { data, error } = await q.faixa(de, de + 199);
    if (error) throw error;
    linhas.push(...data);
    if (data.length < 200) break;
  }
  // a consulta ja filtra no banco; a conferencia aqui garante que nada de outra unidade ou setor entre no relatorio
  return linhas.filter((a) => (!el.classif.value || a.setores?.classificacao === el.classif.value)
    && (!el.unidade.value || String(a.unidade_id) === el.unidade.value) && (!el.setor.value || String(a.setor_id) === el.setor.value));
}

async function emLotes(ids, montar) {
  const out = [];
  for (let i = 0; i < ids.length; i += 150) {
    const { data, error } = await montar(ids.slice(i, i + 150));
    if (error) throw error;
    out.push(...data);
  }
  return out;
}

async function gerar() {
  local.gravar('filtros-relatorio', { periodo: el.periodo.value, ano: el.ano.value, mes: el.mes.value, semestre: el.semestre.value, trimestre: el.trimestre.value, unidade: el.unidade.value, tipo: el.tipo.value });
  trocar(el.saida, carregando('Montando o relatório...'));
  try {
    const auds = await buscarAuditorias();
    const ids = auds.map((a) => a.id);
    const [imagens, penal, ocorr, cons] = await Promise.all([
      el.fotos.checked ? emLotes(ids, (lote) => dados.de('imagens').campos('auditoria_id, pergunta_id, caminho, legenda, criado_em').em('auditoria_id', lote).ordenar('criado_em')) : Promise.resolve([]),
      emLotes(ids, (lote) => dados.de('vw_penalizacoes').campos('auditoria_id, unidade, competencia, setor, classificacao, nota_original, pontos, nota_final, causas, competencia_status').em('auditoria_id', lote)),
      (async () => { const { data, error } = await aplicar(dados.de('vw_penalizacao_ocorrencias').campos('unidade, competencia, setor, nota, nota_minima, areas_penalizadas, competencia_status')); if (error) throw error; return data; })(),
      (async () => { const p = intervalo(); let q = dados.de('vw_consolidacoes').campos('nome, unidade, unidade_id, competencia, nota, nota_parcial, situacao, setores_total, setores_com_nota, composicao')
        .maiorIgual('competencia', p.de).menorIgual('competencia', p.ate); if (el.unidade.value) q = q.igual('unidade_id', Number(el.unidade.value));
        const { data, error } = await q.ordenar('competencia'); return error ? [] : data; })(),
    ]);
    const urls = imagens.length ? await urlsAssinadas(imagens.map((i) => i.caminho), 3600) : {};
    desenhar(auds, imagens, penal, ocorr, urls, cons);
  } catch (e) {
    trocar(el.saida, h('p', { class: 'erro' }, mensagemErro(e)));
  }
}

function desenhar(auds, imagens, penal, ocorr, urls, cons = []) {
  const p = intervalo();
  const titulo = `Relatório 5S · ${p.titulo}`;
  if (!auds.length) {
    trocar(el.saida, h('section', { class: 'cartao centro' }, mascote(), h('h2', null, titulo), h('p', null, 'Nenhuma auditoria no período e filtros escolhidos.')));
    return;
  }
  const imgPor = new Map();
  for (const im of imagens) { const k = `${im.auditoria_id}|${im.pergunta_id}`; if (!imgPor.has(k)) imgPor.set(k, []); imgPor.get(k).push(im); }
  const penPor = new Map();
  for (const x of penal) { if (!penPor.has(x.auditoria_id)) penPor.set(x.auditoria_id, []); penPor.get(x.auditoria_id).push(x); }
  const notas = auds.map((a) => a.nota_final).filter((n) => n !== null).map(Number);
  const c = auds.reduce((s, a) => s + a.qtd_conforme, 0);
  const nc = auds.reduce((s, a) => s + a.qtd_nao_conforme, 0);
  const meses = [...new Set(auds.map((a) => a.competencia))].sort();
  const multiMes = meses.length > 1 || el.periodo.value !== 'mensal';

  // Resumo por setor x mes (semestral/anual)
  const resumoSetores = () => {
    const grupos = new Map();
    for (const a of auds.filter((x) => x.tipo_auditoria === 'Auditoria do Mês' || el.tipo.value)) {
      const k = `${a.unidades?.nome}|${a.setores?.nome}`;
      if (!grupos.has(k)) grupos.set(k, []);
      grupos.get(k).push(a);
    }
    const media = (l) => { const v = l.map((x) => x.nota_final).filter((x) => x !== null).map(Number); return v.length ? v.reduce((s, x) => s + x, 0) / v.length : null; };
    return h('section', { class: 'cartao' }, h('h2', null, 'Notas finais por setor e mês'),
      h('div', { class: 'tabela-rolagem' }, h('table', { class: 'matriz' },
        h('thead', null, h('tr', null, h('th', null, 'Unidade / setor'), meses.map((m) => h('th', { class: 'num' }, fmtCompetencia(m))), h('th', { class: 'num' }, 'Média'))),
        h('tbody', null, [...grupos].sort((x, y) => x[0].localeCompare(y[0])).map(([k, l]) => h('tr', null,
          h('td', null, k.replace('|', ' / ')),
          meses.map((m) => { const lm = l.filter((x) => x.competencia === m); const v = media(lm);
            return h('td', { class: 'num' }, v === null ? '—' : h('span', { class: `nota ${classeNota(v)}`, title: lm.some((x) => Number(x.penalizacao)) ? `Original ${fmtNota(media(lm.map((x) => ({ nota_final: x.nota }))))}` : null }, fmtNota(v))); }),
          h('td', { class: 'num' }, h('strong', null, fmtNota(media(l))))))))));
  };

  // Resultados por unidade (trimestral)
  const resumoUnidades = () => {
    const media = (l, k) => { const v = l.map((x) => x[k]).filter((x) => x !== null).map(Number); return v.length ? v.reduce((s, x) => s + x, 0) / v.length : null; };
    const grupos = new Map();
    for (const a of auds) { const k = a.unidades?.nome ?? '—'; if (!grupos.has(k)) grupos.set(k, []); grupos.get(k).push(a); }
    const penPorUn = new Map();
    for (const x of penal) penPorUn.set(x.unidade, (penPorUn.get(x.unidade) || 0) + 1);
    const cab = ['Unidade', 'Auditorias', 'Nota original média', 'Nota final média', 'Conformidades', 'Não conformidades', 'Áreas penalizadas'];
    return h('section', { class: 'cartao' }, h('h2', null, 'Resultados por unidade'),
      h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
        h('thead', null, h('tr', null, cab.map((x, i) => h('th', { class: i ? 'num' : null }, x)))),
        h('tbody', null, [...grupos].sort((x, y) => x[0].localeCompare(y[0])).map(([un, l]) => {
          const nf = media(l, 'nota_final');
          return h('tr', null, h('td', { 'data-rotulo': cab[0] }, un), h('td', { class: 'num', 'data-rotulo': cab[1] }, String(l.length)),
            h('td', { class: 'num', 'data-rotulo': cab[2] }, fmtNota(media(l, 'nota'))),
            h('td', { class: 'num', 'data-rotulo': cab[3] }, h('span', { class: `nota ${classeNota(nf)}` }, fmtNota(nf))),
            h('td', { class: 'num', 'data-rotulo': cab[4] }, String(l.reduce((s, a) => s + a.qtd_conforme, 0))),
            h('td', { class: 'num', 'data-rotulo': cab[5] }, String(l.reduce((s, a) => s + a.qtd_nao_conforme, 0))),
            h('td', { class: 'num', 'data-rotulo': cab[6] }, String(penPorUn.get(un) || 0)));
        })))));
  };

  // Penalizacoes do periodo
  const blocoPenalizacoes = (ocorr.length || penal.length) ? h('section', { class: 'cartao' },
    h('h2', null, 'Penalização coletiva'),
    h('h3', null, 'Áreas abaixo da nota mínima e unidades impactadas'),
    ocorr.length ? h('ul', null, ocorr.map((o) => h('li', null,
      `${fmtCompetencia(o.competencia)} · ${o.unidade}: ${o.setor} com ${fmtNota(o.nota)} (mínima ${fmtNota(o.nota_minima)}) → ${o.areas_penalizadas} área(s) penalizada(s)${o.competencia_status === 'fechada' ? '' : ' (mês aberto)'}`)))
      : h('p', { class: 'sutil' }, 'Nenhuma.'),
    h('h3', null, 'Áreas penalizadas'),
    h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
      h('thead', null, h('tr', null, ['Mês', 'Unidade', 'Setor', 'Classificação'].map((x) => h('th', null, x)), ['Nota original', 'Desconto', 'Nota final'].map((x) => h('th', { class: 'num' }, x)))),
      h('tbody', null, penal.sort((x, y) => x.competencia.localeCompare(y.competencia) || x.setor.localeCompare(y.setor)).map((x) => h('tr', null,
        h('td', { 'data-rotulo': 'Mês' }, fmtCompetencia(x.competencia)), h('td', { 'data-rotulo': 'Unidade' }, x.unidade), h('td', { 'data-rotulo': 'Setor' }, x.setor),
        h('td', { 'data-rotulo': 'Classificação' }, x.classificacao), h('td', { class: 'num', 'data-rotulo': 'Nota original' }, fmtNota(x.nota_original)),
        h('td', { class: 'num', 'data-rotulo': 'Desconto' }, `−${fmtPontos(x.pontos)}`), h('td', { class: 'num', 'data-rotulo': 'Nota final' }, fmtNota(x.nota_final)))))))) : null;

  // Detalhe: unidade > setor > auditoria
  const arvore = new Map();
  for (const a of auds) {
    const un = a.unidades?.nome ?? '—';
    if (!arvore.has(un)) arvore.set(un, new Map());
    const st = arvore.get(un);
    const sn = a.setores?.nome ?? '—';
    if (!st.has(sn)) st.set(sn, []);
    st.get(sn).push(a);
  }
  const blocos = [];
  for (const [un, st] of [...arvore].sort((x, y) => x[0].localeCompare(y[0]))) {
    blocos.push(h('h2', { class: 'rel-unidade' }, un));
    for (const [sn, lista] of [...st].sort((x, y) => x[0].localeCompare(y[0]))) {
      blocos.push(h('section', { class: 'cartao rel-setor' }, h('h3', null, sn, h('span', { class: 'sutil' }, ` · ${lista[0].setores?.classificacao ?? ''}`)),
        lista.map((a) => blocoAuditoria(a, imgPor, penPor.get(a.id) || [], urls, multiMes))));
    }
  }

  trocar(el.saida,
    h('section', { class: 'cartao rel-capa' },
      h('div', { class: 'logo-topo' }, h('img', { src: 'img/logo-h.svg', alt: 'Hennings', width: '40', height: '44' }), h('h2', null, titulo)),
      h('p', { class: 'sutil' }, [el.unidade.value ? el.unidade.selectedOptions[0].textContent : 'Todas as unidades', el.classif.value || null,
        el.setor.value ? el.setor.selectedOptions[0].textContent : null, el.tipo.value || 'Todos os tipos'].filter(Boolean).join(' · ')),
      h('div', { class: 'kpis' },
        kpi('Auditorias', String(auds.length)), kpi('Nota final média', fmtNota(notas.length ? notas.reduce((s, n) => s + n, 0) / notas.length : null)),
        kpi('Conformidades', String(c)), kpi('Não conformidades', String(nc)),
        kpi('Fotos', el.fotos.checked ? String(imagens.length) : '—'), kpi('Áreas penalizadas', String(penal.length)))),
    el.periodo.value === 'trimestral' ? resumoUnidades() : null,
    multiMes ? resumoSetores() : null,
    cons.length ? h('section', { class: 'cartao' }, h('h2', null, 'Resultados consolidados'),
      h('p', { class: 'sutil' }, 'Departamento Técnico: média das notas finais (Auditoria do Mês) dos setores que o compõem; pendente enquanto algum setor não tiver nota no mês.'),
      h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
        h('thead', null, h('tr', null, ['Consolidação', 'Unidade', 'Mês', 'Setores com nota', 'Situação', 'Nota'].map((t, i) => h('th', { class: i >= 3 && i !== 4 ? 'num' : null }, t)))),
        h('tbody', null, cons.map((x) => h('tr', null, h('td', { 'data-rotulo': 'Consolidação' }, x.nome), h('td', { 'data-rotulo': 'Unidade' }, x.unidade),
          h('td', { 'data-rotulo': 'Mês' }, fmtCompetencia(x.competencia)), h('td', { class: 'num', 'data-rotulo': 'Setores com nota' }, `${x.setores_com_nota} de ${x.setores_total}`),
          h('td', { 'data-rotulo': 'Situação' }, x.situacao),
          h('td', { class: 'num', 'data-rotulo': 'Nota' }, x.situacao === 'Definitiva' ? h('span', { class: `nota ${classeNota(x.nota)}` }, fmtNota(x.nota))
            : x.nota_parcial !== null ? `parcial ${fmtNota(x.nota_parcial)}` : '—'))))))) : null,
    blocoPenalizacoes,
    blocos,
    h('p', { class: 'sutil centro' }, `Gerado em ${new Date().toLocaleString('pt-BR')} por ${perfil.nome}.`));
}

const kpi = (r, v) => h('div', { class: 'kpi' }, h('div', { class: 'rotulo' }, r), h('div', { class: 'valor' }, v));

function blocoAuditoria(a, imgPor, penalizacoes, urls, multiMes) {
  const resp = (a.respostas || []).slice().sort((x, y) => x.perguntas.ordem - y.perguntas.ordem)
    .filter((r) => el.todas.checked || r.resultado === 'NC' || r.observacao || imgPor.has(`${a.id}|${r.pergunta_id}`));
  return h('article', { class: 'rel-auditoria' },
    h('div', { class: 'rel-cabecalho' },
      h('div', null,
        h('strong', null, `${multiMes ? fmtCompetencia(a.competencia) + ' · ' : ''}Nº ${a.numero} · ${a.tipo_auditoria}`),
        h('div', { class: 'sutil' }, `${fmtData(a.data_auditoria)} · ${a.origem === 'painel_publico' ? `Autoauditoria pelo Painel Público: ${a.colaborador_nome ?? '—'}` : `Auditor: ${a.auditores?.nome ?? '—'}`}${a.nota_registrada !== null && Number(a.nota_registrada) !== Number(a.nota) ? ` · Nota corrigida (original no envio: ${fmtNota(a.nota_registrada)})` : ''} · Responsável: ${a.responsavel} · ${a.qtd_conforme} C / ${a.qtd_nao_conforme} NC`)),
      h('div', { class: 'rel-notas' },
        Number(a.penalizacao) ? h('span', { class: 'sutil' }, `Original ${fmtNota(a.nota)} − ${fmtPontos(a.penalizacao)}`) : null,
        h('span', { class: `nota ${classeNota(a.nota_final)}` }, fmtNota(a.nota_final)))),
    penalizacoes.length ? h('div', { class: 'penalizacoes' }, h('strong', null, 'Penalização coletiva: '), penalizacoes.map((p) => `−${fmtPontos(p.pontos)} (${p.causas})`).join(' · ')) : null,
    a.observacoes ? h('p', { class: 'comentario' }, 'Observações gerais: ', a.observacoes) : null,
    resp.length ? h('ol', { class: 'lista-nc' }, resp.map((r) => h('li', { class: r.resultado === 'NC' ? 'nc' : null },
      h('div', null, h('span', { class: `etiqueta res-${r.resultado}` }, ROTULO[r.resultado]), ' ',
        h('span', { class: 'sutil' }, `${r.perguntas.secao} · `), h('strong', null, `${r.perguntas.ordem}. `), r.perguntas.texto),
      r.observacao ? h('p', { class: 'comentario' }, r.observacao) : null,
      galeria(imgPor.get(`${a.id}|${r.pergunta_id}`) || [], urls))))
      : h('p', { class: 'sutil' }, 'Sem não conformidades, observações ou fotos.'));
}
