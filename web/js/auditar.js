// Fluxo de auditoria: unidade -> setor -> (historico) -> tipo/responsavel -> formulario -> envio
import { CONFIG } from './config.js';
import {
  dados, arquivos, h, trocar, aviso, mensagemErro, exigirLogin, montarCabecalho, local,
  fmtNota, fmtPontos, fmtData, classeNota, mostrarDetalheAuditoria, mascote, carregando, fmtCompetencia, competenciaAtual,
} from './comum.js';
import { rascunho } from './rascunho.js';
import { contarResultados, calcularNota, validarAuditoria, MAX_FOTOS_POR_PERGUNTA } from './regras/index.js';

const raiz = document.getElementById('conteudo');
let perfil;
let unidades = [];
let tipos = [];

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

async function iniciar() {
  trocar(raiz, carregando());
  perfil = await exigirLogin(raiz, ['admin', 'gestor', 'auditor']);
  if (!perfil) return;
  montarCabecalho(perfil, 'index.html');

  const [u, t] = await Promise.all([
    dados.de('unidades').campos('id, nome').igual('ativo', true).ordenar('nome'),
    dados.executar('tipos_auditoria'),
  ]);
  if (u.error) throw u.error;
  if (t.error) throw t.error;
  unidades = u.data.filter((x) => perfil.podeRegistrar(x.id));
  tipos = t.data || [];

  if (!unidades.length) {
    trocar(raiz, h('section', { class: 'cartao' }, h('p', null, 'Nenhuma unidade liberada para você registrar auditorias.')));
    return;
  }
  // Auditor: abre direto nas auditorias programadas para ele (todas as unidades)
  if (perfil.papel === 'auditor') { telaMinhas(); return; }
  const ultima = local.ler('unidade');
  const inicial = unidades.find((x) => x.id === ultima) || (unidades.length === 1 ? unidades[0] : null);
  if (inicial) telaSetores(inicial);
  else telaUnidades();
}

// ---------------------------------------------------------------------
// 0. Auditor: minhas auditorias (o banco so devolve as dele) + Areas Padrinho
// ---------------------------------------------------------------------
const ABERTAS = ['Pendente', 'Atrasada', 'Em andamento'];
let timerPadrinho;

async function telaMinhas() {
  clearInterval(timerPadrinho);
  trocar(raiz, carregando('Carregando suas auditorias...'));
  const hoje = new Date();
  const desde = new Date(hoje.getFullYear(), hoje.getMonth() - 5, 1);
  const ini = `${desde.getFullYear()}-${String(desde.getMonth() + 1).padStart(2, '0')}-01`;
  const { data: agenda, error } = await dados.de('vw_cronograma')
    .campos('id, unidade_id, unidade, competencia, setor_id, setor, classificacao, data_programada, tipo_auditoria, status, situacao, data_realizacao, auditoria_id, nota_final')
    .maiorIgual('competencia', ini).diferente('status', 'cancelada').ordenar('data_programada');
  if (error) { trocar(raiz, h('p', { class: 'erro' }, mensagemErro(error))); return; }
  const abertas = agenda.filter((c) => ABERTAS.includes(c.situacao));
  const feitas = agenda.filter((c) => c.situacao === 'Realizada').reverse();
  const ids = [...new Set(abertas.map((c) => c.setor_id))];
  const setores = {};
  if (ids.length) {
    const { data } = await dados.de('setores').campos('id, nome, codigo, checklist, responsavel_padrao, classificacao, unidade_id').em('id', ids);
    for (const x of data || []) setores[x.id] = x;
  }
  const iniciar = (c) => {
    const setor = setores[c.setor_id];
    const unidade = unidades.find((u) => u.id === c.unidade_id) || { id: c.unidade_id, nome: c.unidade };
    if (!setor) { aviso('Setor indisponível. Fale com o administrador do 5S.', 'erro'); return; }
    telaInicioFormulario(unidade, setor, c, telaMinhas);
  };
  const item = (c, aberta) => h('button', { class: 'item-agenda', disabled: !aberta, onclick: aberta ? () => iniciar(c) : null },
    h('span', null, h('strong', null, c.setor),
      h('span', { class: 'sutil bloco' }, `${c.unidade} · ${c.tipo_auditoria}`),
      h('span', { class: 'sutil bloco' }, aberta ? `Programada para ${fmtData(c.data_programada)}` : `Realizada em ${fmtData(c.data_realizacao)}`)),
    aberta ? h('span', { class: `etiqueta situacao-${c.situacao.replace(/\s/g, '')}` }, c.situacao)
      : h('span', { class: `nota ${classeNota(c.nota_final)}` }, fmtNota(c.nota_final)));
  const contar = (s) => abertas.filter((c) => c.situacao === s).length;

  const blocoPadrinho = h('div', null, carregando('Carregando áreas padrinho...'));
  trocar(raiz,
    h('section', { class: 'boas-vindas' }, mascote('', ''),
      h('div', null, h('h1', null, `Olá, ${String(perfil.nome || '').split(/[\s@]/)[0]}!`),
        h('p', null, abertas.length ? 'Estas são as auditorias programadas para você.' : 'Acompanhe suas auditorias e os resultados do programa 5S.'))),
    abertas.length ? h('div', { class: 'kpis' }, kpiA('Para fazer', String(abertas.length)), kpiA('Pendentes', String(contar('Pendente'))),
      kpiA('Atrasadas', String(contar('Atrasada'))), kpiA('Em andamento', String(contar('Em andamento'))), kpiA('Concluídas (6 meses)', String(feitas.length))) : null,
    abertas.length
      ? h('section', { class: 'cartao agenda' }, h('h2', null, 'Minhas auditorias programadas'), h('div', { class: 'lista-agenda' }, abertas.map((c) => item(c, true))))
      : h('section', { class: 'cartao centro sem-agenda' }, mascote('', ''),
        h('h2', null, 'Nenhuma auditoria programada'),
        h('p', null, 'Você não possui auditorias programadas no momento. Enquanto isso, consulte os resultados e indicadores do programa 5S no Painel Público.'),
        h('a', { class: 'botao botao-primario', href: 'publico.html' }, 'Abrir o Painel Público')),
    feitas.length ? h('section', { class: 'cartao agenda' }, h('h2', null, 'Concluídas'), h('div', { class: 'lista-agenda' }, feitas.slice(0, 20).map((c) => item(c, false)))) : null,
    h('section', { class: 'cartao' }, h('h2', null, 'Auto Auditoria'),
      h('p', { class: 'sutil' }, 'A Auto Auditoria da área pode ser feita sem agendamento. A Auditoria do Mês só pode ser feita quando estiver programada para você.'),
      h('button', { class: 'botao', onclick: () => (unidades.length === 1 ? telaSetores(unidades[0]) : telaUnidades()) }, 'Fazer uma Auto Auditoria')),
    blocoPadrinho);
  await desenharPadrinho(blocoPadrinho);
  timerPadrinho = setInterval(() => { if (document.visibilityState === 'visible' && blocoPadrinho.isConnected) desenharPadrinho(blocoPadrinho, true); else if (!blocoPadrinho.isConnected) clearInterval(timerPadrinho); }, 2 * 60 * 1000);
}
const kpiA = (r, v) => h('div', { class: 'kpi' }, h('div', { class: 'rotulo' }, r), h('div', { class: 'valor' }, v));

// Areas Padrinho (somente consulta; so ativas das unidades do usuario)
let filtroPadrinho = '';
async function desenharPadrinho(caixa, silencioso = false) {
  const { data, error } = await dados.de('vw_areas_padrinho').campos('id, unidade_id, unidade, nome, setor, classificacao, descricao, responsavel, ativo')
    .igual('ativo', true).ordenar('unidade').ordenar('nome');
  if (error) { if (!silencioso) trocar(caixa, h('p', { class: 'erro' }, mensagemErro(error))); return; }
  const unidadesP = [...new Map(data.map((x) => [x.unidade_id, x.unidade])).entries()];
  const sel = h('select', { 'aria-label': 'Unidade' }, h('option', { value: '' }, 'Todas as minhas unidades'), unidadesP.map(([id, n]) => h('option', { value: id }, n)));
  sel.value = unidadesP.some(([id]) => String(id) === filtroPadrinho) ? filtroPadrinho : '';
  const lista = h('div');
  const desenhar = () => {
    filtroPadrinho = sel.value;
    const l = data.filter((x) => !sel.value || String(x.unidade_id) === sel.value);
    trocar(lista, l.length ? h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
      h('thead', null, h('tr', null, ['Área padrinho', 'Unidade', 'Setor correspondente', 'Descrição', 'Responsável', 'Status'].map((t) => h('th', null, t)))),
      h('tbody', null, l.map((x) => h('tr', null,
        h('td', { 'data-rotulo': 'Área padrinho' }, h('strong', null, x.nome)), h('td', { 'data-rotulo': 'Unidade' }, x.unidade),
        h('td', { 'data-rotulo': 'Setor correspondente' }, x.setor || '—'), h('td', { class: 'texto-longo', 'data-rotulo': 'Descrição' }, x.descricao || '—'),
        h('td', { 'data-rotulo': 'Responsável' }, x.responsavel || '—'), h('td', { 'data-rotulo': 'Status' }, h('span', { class: 'etiqueta' }, 'Ativa')))))))
      : h('p', { class: 'vazio' }, 'Ainda não há áreas padrinho cadastradas para as suas unidades.'));
  };
  sel.addEventListener('change', desenhar);
  trocar(caixa, h('section', { class: 'cartao' },
    h('div', { class: 'filtros-topo' }, h('h2', null, 'Áreas Padrinho'), unidadesP.length > 1 ? h('label', null, 'Unidade', sel) : null),
    lista));
  desenhar();
}

function boasVindas() {
  const primeiro = String(perfil.nome || '').split(/[\s@]/)[0];
  return h('section', { class: 'boas-vindas' }, mascote('', ''),
    h('div', null, h('h1', null, `Olá, ${primeiro}!`), h('p', null, 'Escolha onde a auditoria 5S será realizada.')));
}

// ---------------------------------------------------------------------
// 1. Unidade
// ---------------------------------------------------------------------
function telaUnidades() {
  trocar(raiz,
    perfil.papel === 'auditor' ? h('div', { class: 'trilha' }, h('button', { class: 'botao botao-leve', onclick: telaMinhas }, '← Minhas auditorias')) : null,
    boasVindas(),
    h('h1', null, 'Selecione a unidade'),
    h('div', { class: 'grade-botoes' }, unidades.map((u) =>
      h('button', { class: 'botao-grande', onclick: () => { local.gravar('unidade', u.id); telaSetores(u); } }, u.nome))));
}

// ---------------------------------------------------------------------
// 2. Setor
// ---------------------------------------------------------------------
async function telaSetores(unidade) {
  trocar(raiz, carregando('Carregando setores...'));
  const comp = competenciaAtual();
  const [rs, rc] = await Promise.all([
    dados.de('setores').campos('id, nome, codigo, checklist, responsavel_padrao, classificacao')
      .igual('unidade_id', unidade.id).igual('ativo', true).ordenar('nome'),
    dados.de('vw_cronograma').campos('id, setor_id, setor, data_programada, auditor_id, auditor, tipo_auditoria, situacao')
      .igual('unidade_id', unidade.id).igual('competencia', comp).diferente('status', 'cancelada').ordenar('data_programada'),
  ]);
  if (rs.error) { trocar(raiz, h('p', { class: 'erro' }, mensagemErro(rs.error))); return; }
  const data = rs.data;
  const agenda = rc.data || [];
  const agendaDoSetor = (sid) => agenda.find((c) => c.setor_id === sid && !['Realizada', 'Cancelada'].includes(c.situacao));

  const nomesChecklist = await carregarNomesChecklist();
  const lista = h('div', { class: 'lista-setores' });
  const busca = h('input', {
    type: 'search', placeholder: 'Buscar setor...', 'aria-label': 'Buscar setor',
    oninput: () => desenhar(busca.value),
  });

  function desenhar(filtro = '') {
    const f = normalizar(filtro);
    const itens = data.filter((s) => normalizar(`${s.codigo || ''} ${s.nome} ${s.classificacao}`).includes(f));
    trocar(lista, itens.length ? itens.map((s) => {
      const ag = agendaDoSetor(s.id);
      return h('button', { class: 'item-setor', onclick: () => telaSetor(unidade, s, nomesChecklist[s.checklist]) },
        h('span', { class: 'nome' }, s.codigo ? `${s.codigo} - ${s.nome}` : s.nome,
          h('span', { class: 'sutil bloco' }, s.classificacao)),
        ag ? h('span', { class: `etiqueta situacao-${ag.situacao.replace(/\s/g, '')}` }, `${ag.situacao} · ${fmtData(ag.data_programada).slice(0, 5)}`)
          : h('span', { class: 'sutil' }, nomesChecklist[s.checklist] || s.checklist));
    }) : h('p', { class: 'sutil' }, 'Nenhum setor encontrado.'));
  }

  // Agenda do auditor no mes (cronograma)
  const minhas = agenda.filter((c) => c.auditor_id === perfil.auditorId);
  const blocoAgenda = h('section', { class: 'cartao agenda' },
    h('div', { class: 'filtros-topo' }, h('h2', null, `Minha agenda · ${fmtCompetencia(comp)}`),
      h('span', { class: 'sutil' }, `${minhas.filter((c) => c.situacao === 'Realizada').length} de ${minhas.length} realizadas`)),
    minhas.length ? h('div', { class: 'lista-agenda' }, minhas.map((c) => {
      const setor = data.find((s) => s.id === c.setor_id);
      const aberto = !['Realizada', 'Cancelada'].includes(c.situacao);
      return h('button', {
        class: 'item-agenda', disabled: !aberto || !setor,
        onclick: () => setor && telaInicioFormulario(unidade, setor, c),
      },
      h('span', null, h('strong', null, c.setor), h('span', { class: 'sutil bloco' }, `${fmtData(c.data_programada)} · ${c.tipo_auditoria}`)),
      h('span', { class: `etiqueta situacao-${c.situacao.replace(/\s/g, '')}` }, c.situacao));
    })) : h('p', { class: 'sutil' }, perfil.papel === 'auditor' ? 'Nenhuma auditoria programada para você nesta unidade neste mês. Escolha abaixo o setor da Auto Auditoria.'
      : 'Nenhuma auditoria programada para você neste mês. Você também pode auditar qualquer setor abaixo.'));

  trocar(raiz,
    h('div', { class: 'trilha' },
      perfil.papel === 'auditor' ? h('button', { class: 'botao botao-leve', onclick: telaMinhas }, '← Minhas auditorias') : null,
      unidades.length > 1 ? h('button', { class: 'botao botao-leve', onclick: telaUnidades }, '← Unidades') : null,
      h('strong', null, unidade.nome)),
    blocoAgenda,
    h('h1', null, 'Setores'),
    busca, lista);
  desenhar();
}

let cacheChecklist;
async function carregarNomesChecklist() {
  if (cacheChecklist) return cacheChecklist;
  const { data } = await dados.de('perguntas').campos('checklist, checklist_nome').igual('ativo', true);
  cacheChecklist = {};
  for (const p of data || []) cacheChecklist[p.checklist] = p.checklist_nome;
  return cacheChecklist;
}

function normalizar(t) {
  return String(t).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
}

// ---------------------------------------------------------------------
// 3. Setor: ultimas auditorias + nova auditoria
// ---------------------------------------------------------------------
async function telaSetor(unidade, setor, nomeChecklist) {
  const { data: ags } = await dados.de('vw_cronograma').campos('id, data_programada, auditor, tipo_auditoria, situacao, status')
    .igual('setor_id', setor.id).igual('competencia', competenciaAtual()).em('status', ['agendada', 'em_andamento']).ordenar('data_programada');
  const agendamento = (ags || [])[0] || null;
  const inicio = new Date();
  inicio.setMonth(inicio.getMonth() - CONFIG.HISTORICO_MESES, 1);
  const desde = inicio.toISOString().slice(0, 10);
  const temRascunho = await rascunho.ler(chaveRascunho(setor));

  const lista = h('div', { class: 'historico' }, carregando());
  trocar(raiz,
    h('div', { class: 'trilha' },
      h('button', { class: 'botao botao-leve', onclick: () => telaSetores(unidade) }, '← Setores'),
      h('strong', null, `${unidade.nome} / ${setor.nome}`)),
    h('h1', null, setor.nome),
    h('p', { class: 'sutil' }, `${setor.classificacao || ''} · Checklist: ${nomeChecklist || setor.checklist}`),
    agendamento ? h('p', { class: 'aviso-agenda' },
      `Programada: ${agendamento.tipo_auditoria} em ${fmtData(agendamento.data_programada)} (${agendamento.situacao}). A auditoria será vinculada a este agendamento.`) : null,
    h('button', { class: 'botao botao-primario largo', onclick: () => telaInicioFormulario(unidade, setor, agendamento) },
      temRascunho ? 'Continuar auditoria em andamento' : '+ Nova auditoria'),
    temRascunho ? h('button', {
      class: 'botao botao-leve largo',
      onclick: async () => {
        if (!confirm('Descartar a auditoria em andamento neste setor (respostas e fotos)?')) return;
        await rascunho.apagar(chaveRascunho(setor));
        telaSetor(unidade, setor, nomeChecklist);
      },
    }, 'Descartar auditoria em andamento') : null,
    h('h2', null, 'Últimas auditorias'),
    lista);

  const { data, error } = await dados.de('auditorias')
    .campos('id, numero, tipo_auditoria, criado_em, responsavel, nota_final, auditores(nome)')
    .igual('setor_id', setor.id).nulo('cancelada_em').maiorIgual('data_auditoria', desde)
    .ordenar('criado_em', { desc: true }).limite(CONFIG.HISTORICO_LIMITE);
  if (error) { trocar(lista, h('p', { class: 'erro' }, mensagemErro(error))); return; }
  trocar(lista, data.length ? data.map((a) =>
    h('button', { class: 'item-historico', onclick: () => mostrarDetalheAuditoria(a.id) },
      h('span', null, h('strong', null, `${a.tipo_auditoria}: ${fmtData(a.criado_em)}`),
        h('br'), `Auditor: ${a.auditores?.nome ?? '—'}`, h('br'), `Responsável: ${a.responsavel}`),
      h('span', { class: `nota ${classeNota(a.nota_final)}` }, fmtNota(a.nota_final))))
    : h('p', { class: 'sutil' }, `Nenhuma auditoria nos últimos ${CONFIG.HISTORICO_MESES} meses.`));
}

const chaveRascunho = (setor) => `u${perfil.id}:s${setor.id}`;

// ---------------------------------------------------------------------
// 4. Formulario
// ---------------------------------------------------------------------
let voltarPara = null;
async function telaInicioFormulario(unidade, setor, agendamento = null, voltar = null) {
  voltarPara = voltar;
  if (!perfil.auditorId) {
    trocar(raiz, h('section', { class: 'cartao centro' }, mascote(),
      h('h2', null, 'Usuário sem cadastro de auditor'),
      h('p', null, 'Para registrar auditorias, seu usuário precisa estar vinculado a um auditor ativo. Fale com o administrador do 5S.'),
      h('button', { class: 'botao', onclick: () => telaSetor(unidade, setor, cacheChecklist?.[setor.checklist]) }, 'Voltar')));
    return;
  }
  trocar(raiz, carregando('Montando o formulário...'));
  const { data: perguntas, error } = await dados.de('perguntas')
    .campos('id, secao, ordem, texto, instrucao')
    .igual('checklist', setor.checklist).igual('ativo', true).ordenar('ordem');
  if (error) { trocar(raiz, h('p', { class: 'erro' }, mensagemErro(error))); return; }
  if (!perguntas.length) { trocar(raiz, h('p', { class: 'erro' }, 'Este checklist não tem perguntas ativas.')); return; }
  const salvo = await rascunho.ler(chaveRascunho(setor));
  if (agendamento?.id) dados.executar('iniciar_agendamento', { p_cronograma: agendamento.id });
  telaFormulario(unidade, setor, perguntas, salvo, agendamento || (salvo?.agendamento ?? null));
}

function telaFormulario(unidade, setor, perguntas, salvo, agendamento) {
  const chave = chaveRascunho(setor);
  const id = salvo?.id || crypto.randomUUID();
  // estado: pergunta_id -> { resultado, observacao, fotos: [{ id, blob, nome, legenda }] }
  const estado = new Map(perguntas.map((p) => [p.id, { resultado: null, observacao: '', fotos: [] }]));
  let enviando = false;
  let timerSalvar;

  // Auditor sem agendamento: so Auto Auditoria (a Auditoria do Mes precisa estar programada para ele)
  const tiposLiberados = perfil.papel === 'auditor' && !agendamento ? tipos.filter((t) => t === 'Auto Auditoria') : tipos;
  const selTipo = h('select', { required: true, 'aria-label': 'Tipo de auditoria' },
    h('option', { value: '' }, 'Selecione...'), tiposLiberados.map((t) => h('option', { value: t }, t)));
  if (tiposLiberados.length === 1) selTipo.value = tiposLiberados[0];
  const inResp = h('input', { type: 'text', maxlength: '120', required: true, value: setor.responsavel_padrao || '' });
  const inObs = h('textarea', { maxlength: '2000', rows: '3' });
  const progresso = h('div', { class: 'progresso' });

  if (agendamento) { selTipo.value = agendamento.tipo_auditoria; selTipo.disabled = true; }
  if (salvo) {
    if (!agendamento) selTipo.value = salvo.tipo || '';
    inResp.value = salvo.responsavel ?? inResp.value;
    inObs.value = salvo.observacoes || '';
    for (const [pid, r] of Object.entries(salvo.respostas || {})) {
      const e = estado.get(Number(pid));
      if (e) { e.resultado = r.resultado || null; e.observacao = r.observacao || ''; e.fotos = (r.fotos || []).filter((f) => f.blob); }
    }
    aviso('Auditoria em andamento recuperada, com respostas e fotos.', 'info');
  }

  function salvarRascunho() {
    clearTimeout(timerSalvar);
    timerSalvar = setTimeout(() => {
      const respostas = {};
      for (const [pid, e] of estado) {
        if (e.resultado || e.observacao || e.fotos.length) respostas[pid] = { resultado: e.resultado, observacao: e.observacao, fotos: e.fotos };
      }
      rascunho.gravar(chave, { id, agendamento: agendamento ? { id: agendamento.id, tipo_auditoria: agendamento.tipo_auditoria, data_programada: agendamento.data_programada } : null, tipo: selTipo.value, responsavel: inResp.value, observacoes: inObs.value, respostas, salvoEm: Date.now() });
    }, 400);
  }

  function atualizarProgresso() {
    const { c, nc, na } = contarResultados([...estado.values()]);
    const fotos = [...estado.values()].reduce((s, e) => s + e.fotos.length, 0);
    const parcial = calcularNota(c, nc);
    trocar(progresso,
      h('span', null, `${c + nc + na} de ${perguntas.length} respondidas · ${fotos} foto(s)`),
      h('span', null, 'Nota parcial: ', h('strong', { class: classeNota(parcial) }, fmtNota(parcial))));
  }

  // Blocos por secao
  const secoes = [];
  let secaoAtual = null;
  for (const p of perguntas) {
    if (!secaoAtual || secaoAtual.nome !== p.secao) { secaoAtual = { nome: p.secao, itens: [] }; secoes.push(secaoAtual); }
    secaoAtual.itens.push(blocoPergunta(p));
  }

  function blocoPergunta(p) {
    const e = estado.get(p.id);
    const botoes = {};
    const card = h('div', { class: 'pergunta', id: `p-${p.id}` });

    const inObsItem = h('textarea', {
      maxlength: '1000', rows: '2', placeholder: 'Observação (opcional; obrigatória em Não conforme sem foto)', value: e.observacao,
      'aria-label': `Observação do item ${p.ordem}`,
      oninput: () => { e.observacao = inObsItem.value; salvarRascunho(); },
    });

    const grade = h('div', { class: 'fotos-item' });
    const contador = h('span', { class: 'sutil' });
    const inCamera = h('input', { type: 'file', accept: 'image/*', capture: 'environment', 'aria-label': `Tirar foto do item ${p.ordem}` });
    const inGaleria = h('input', { type: 'file', accept: 'image/*', multiple: true, 'aria-label': `Escolher fotos do item ${p.ordem}` });
    const inTrocar = h('input', { type: 'file', accept: 'image/*', 'aria-label': 'Substituir foto' });
    let trocarIndice = -1;

    async function adicionar(arquivos, substituir = -1) {
      const lista = [...arquivos];
      const vagas = MAX_FOTOS - e.fotos.length + (substituir >= 0 ? 1 : 0);
      if (lista.length > vagas) aviso(`Limite de ${MAX_FOTOS} fotos por pergunta. ${lista.length - vagas} foto(s) não foram incluídas.`, 'alerta');
      for (const arq of lista.slice(0, Math.max(0, vagas))) {
        try {
          const blob = await comprimirImagem(arq);
          const foto = { id: crypto.randomUUID(), blob, nome: (arq.name || 'foto.jpg').slice(0, 120), legenda: '' };
          if (substituir >= 0) { e.fotos.splice(substituir, 1, foto); substituir = -1; } else e.fotos.push(foto);
        } catch (err) { aviso('Não foi possível ler a foto: ' + mensagemErro(err), 'erro'); }
      }
      desenharFotos(); salvarRascunho(); atualizarProgresso();
    }
    inCamera.addEventListener('change', () => { adicionar(inCamera.files); inCamera.value = ''; });
    inGaleria.addEventListener('change', () => { adicionar(inGaleria.files); inGaleria.value = ''; });
    inTrocar.addEventListener('change', () => { if (inTrocar.files.length) adicionar(inTrocar.files, trocarIndice); inTrocar.value = ''; });

    const btCamera = h('label', { class: 'botao botao-foto' }, 'Tirar foto', inCamera);
    const btGaleria = h('label', { class: 'botao botao-foto' }, 'Galeria', inGaleria);

    function desenharFotos() {
      const cheio = e.fotos.length >= MAX_FOTOS;
      btCamera.classList.toggle('desativado', cheio); inCamera.disabled = cheio;
      btGaleria.classList.toggle('desativado', cheio); inGaleria.disabled = cheio;
      contador.textContent = e.fotos.length ? `${e.fotos.length}/${MAX_FOTOS} foto(s)` : '';
      trocar(grade, e.fotos.map((f, i) => {
        const url = URL.createObjectURL(f.blob);
        const leg = h('input', { type: 'text', maxlength: '300', placeholder: 'Legenda', value: f.legenda, 'aria-label': `Legenda da foto ${i + 1}`,
          oninput: () => { f.legenda = leg.value; salvarRascunho(); } });
        return h('figure', { class: 'foto-miniatura' },
          h('img', { src: url, alt: `Foto ${i + 1} do item ${p.ordem}`, onload: () => URL.revokeObjectURL(url) }),
          h('div', { class: 'foto-acoes' },
            h('button', { type: 'button', class: 'botao botao-leve', 'aria-label': `Substituir foto ${i + 1}`,
              onclick: () => { trocarIndice = i; inTrocar.click(); } }, 'Trocar'),
            h('button', { type: 'button', class: 'botao botao-leve', 'aria-label': `Remover foto ${i + 1}`,
              onclick: () => { e.fotos.splice(i, 1); desenharFotos(); salvarRascunho(); atualizarProgresso(); } }, 'Remover')),
          leg);
      }));
    }

    function marcar(valor) {
      e.resultado = valor;
      for (const [k, b] of Object.entries(botoes)) b.setAttribute('aria-pressed', String(k === valor));
      card.classList.add('respondida');
      card.classList.remove('pendente');
      card.classList.toggle('item-nc', valor === 'NC');
      salvarRascunho();
      atualizarProgresso();
    }

    for (const [valor, rotulo, cls] of [['C', 'Conforme', 'op-c'], ['NC', 'Não conforme', 'op-nc'], ['NA', 'N/A', 'op-na']]) {
      botoes[valor] = h('button', { type: 'button', class: `opcao ${cls}`, 'aria-pressed': 'false', onclick: () => marcar(valor) }, rotulo);
    }

    trocar(card,
      h('p', { class: 'texto' }, h('strong', null, `${p.ordem}. `), p.texto),
      p.instrucao ? h('p', { class: 'instrucao' }, p.instrucao) : null,
      h('div', { class: 'opcoes', role: 'group', 'aria-label': `Resposta do item ${p.ordem}` }, Object.values(botoes)),
      h('div', { class: 'item-extra' },
        inObsItem,
        h('div', { class: 'fotos-botoes' }, btCamera, btGaleria, contador, h('span', { class: 'oculto' }, inTrocar)),
        grade));
    desenharFotos();
    if (e.resultado) marcar(e.resultado);
    return card;
  }

  const btnEnviar = h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Finalizar auditoria');

  const form = h('form', {
    class: 'formulario', novalidate: true,
    onsubmit: async (ev) => {
      ev.preventDefault();
      if (enviando || !validar()) return;
      enviando = true;
      btnEnviar.disabled = true;
      try {
        const resultado = await enviar();
        await rascunho.apagar(chave);
        telaResultado(unidade, setor, resultado);
      } catch (err) {
        aviso('Não foi possível salvar: ' + mensagemErro(err) + ' As respostas e fotos continuam salvas neste aparelho.', 'erro', 10000);
      } finally {
        enviando = false;
        btnEnviar.disabled = false;
        btnEnviar.textContent = 'Finalizar auditoria';
      }
    },
  },
  h('div', { class: 'cartao campos' },
    h('label', null, 'Auditor', h('input', { type: 'text', value: perfil.auditor, disabled: true })),
    h('label', null, 'Responsável pelo setor *', inResp),
    h('label', null, 'Tipo de auditoria *', selTipo)),
  secoes.map((s) => h('fieldset', { class: 'secao' }, h('legend', null, s.nome), s.itens)),
  h('div', { class: 'cartao' }, h('label', null, 'Observações gerais da auditoria', inObs)),
  progresso,
  btnEnviar);

  selTipo.addEventListener('change', salvarRascunho);
  inResp.addEventListener('input', salvarRascunho);
  inObs.addEventListener('input', salvarRascunho);

  // Mesmas regras do banco (que valida de novo no envio)
  function validar() {
    if (inResp.value.trim().length < 2) { aviso("O campo 'Responsável' é obrigatório.", 'alerta'); inResp.focus(); return false; }
    if (!selTipo.value) { aviso("Selecione o 'Tipo de Auditoria' antes de finalizar.", 'alerta'); selTipo.focus(); return false; }
    const faltando = perguntas.filter((p) => !estado.get(p.id).resultado);
    for (const p of perguntas) document.getElementById(`p-${p.id}`)?.classList.toggle('pendente', !estado.get(p.id).resultado);
    if (faltando.length) {
      aviso(`Falta responder a(s) pergunta(s) nº: ${faltando.map((p) => p.ordem).join(', ')}.`, 'alerta', 7000);
      document.getElementById(`p-${faltando[0].id}`)?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      return false;
    }
    const semEvidencia = perguntas.filter((p) => {
      const e = estado.get(p.id);
      return validarAuditoria({ tipo: selTipo.value, responsavel: 'x', perguntas: [p],
        respostas: [{ pergunta_id: p.id, resultado: e.resultado, observacao: e.observacao, qtd_fotos: e.fotos.length }] }).length > 0;
    });
    if (semEvidencia.length) {
      aviso(`Itens 'Não conforme' sem foto nem observação: ${semEvidencia.map((p) => p.ordem).join(', ')}.`, 'alerta', 8000);
      document.getElementById(`p-${semEvidencia[0].id}`)?.scrollIntoView({ behavior: 'smooth', block: 'center' });
      return false;
    }
    if (!navigator.onLine) { aviso('Sem conexão com a internet! As respostas e fotos ficam salvas neste aparelho; finalize quando a conexão voltar.', 'erro', 8000); return false; }
    return true;
  }

  async function enviar() {
    // 1. Envia as fotos (3 por vez). Reenvio apos falha nao duplica: o caminho e o mesmo.
    const fila = [];
    for (const p of perguntas) for (const f of estado.get(p.id).fotos) fila.push({ p, f });
    let feitas = 0;
    const enviarUma = async ({ p, f }) => {
      f.caminho = await arquivos.enviarFoto(arquivos.caminhoFoto({ unidadeId: unidade.id, auditoriaId: id, perguntaId: p.id, fotoId: f.id }), f.blob);
      feitas++;
      btnEnviar.textContent = `Enviando fotos ${feitas} de ${fila.length}...`;
    };
    for (let i = 0; i < fila.length; i += 3) await Promise.all(fila.slice(i, i + 3).map(enviarUma));

    // 2. Grava a auditoria; o banco valida, calcula nota e penalizacoes
    btnEnviar.textContent = 'Calculando a nota...';
    const { data, error } = await dados.executar('registrar_auditoria', {
      dados: {
        id, unidade_id: unidade.id, setor_id: setor.id, tipo_auditoria: selTipo.value, cronograma_id: agendamento?.id ?? null,
        responsavel: inResp.value.trim(), observacoes: inObs.value.trim() || null,
        respostas: perguntas.map((p) => {
          const e = estado.get(p.id);
          return {
            pergunta_id: p.id, resultado: e.resultado, observacao: e.observacao.trim() || null,
            imagens: e.fotos.map((f) => ({ caminho: f.caminho, nome_arquivo: f.nome, legenda: f.legenda.trim() || null })),
          };
        }),
      },
    });
    if (error) throw error;
    return Array.isArray(data) ? data[0] : data;
  }

  trocar(raiz,
    h('div', { class: 'trilha' },
      h('button', { class: 'botao botao-leve', onclick: () => (voltarPara ? voltarPara() : telaSetor(unidade, setor, cacheChecklist?.[setor.checklist])) }, '← Voltar'),
      h('strong', null, `${unidade.nome} / ${setor.nome}`)),
    h('h1', null, 'Auditoria'),
    agendamento ? h('p', { class: 'aviso-agenda' }, `Agendamento de ${fmtData(agendamento.data_programada)} · ${agendamento.tipo_auditoria}`) : null,
    h('p', { class: 'sutil' }, 'Tudo o que você preencher, inclusive as fotos, fica salvo neste aparelho até a auditoria ser finalizada.'),
    form);
  atualizarProgresso();
  salvarRascunho();
}

const MAX_FOTOS = MAX_FOTOS_POR_PERGUNTA;

// ---------------------------------------------------------------------
// 5. Resultado final (mesmos numeros gravados no banco)
// ---------------------------------------------------------------------
async function telaResultado(unidade, setor, r) {
  const { data: pen } = await dados.de('vw_penalizacoes')
    .campos('causas, pontos, nota_minima_regra, classificacao_gatilho').igual('auditoria_id', r.auditoria_id);
  const penalizacoes = pen || [];
  const aberto = r.competencia_status !== 'fechada';
  trocar(raiz,
    h('section', { class: 'cartao centro resultado' },
      mascote('grande', 'Leão comemorando'),
      h('h1', null, 'AUDITORIA FINALIZADA COM SUCESSO!'),
      h('dl', { class: 'dados resumo' },
        h('dt', null, 'Unidade'), h('dd', null, r.unidade),
        h('dt', null, 'Setor'), h('dd', null, r.setor),
        h('dt', null, 'Tipo'), h('dd', null, r.tipo_auditoria),
        h('dt', null, 'Auditor'), h('dd', null, r.auditor),
        h('dt', null, 'Data'), h('dd', null, fmtData(r.data_auditoria)),
        h('dt', null, 'Mês de referência'), h('dd', null, fmtCompetencia(r.competencia)),
        h('dt', null, 'Nº da auditoria'), h('dd', null, String(r.numero)),
        h('dt', null, 'Conformidades'), h('dd', null, String(r.qtd_conforme)),
        h('dt', null, 'Não conformidades'), h('dd', null, String(r.qtd_nao_conforme)),
        h('dt', null, 'Nota da auditoria'), h('dd', null, fmtNota(r.nota)),
        h('dt', null, 'Penalizações'), h('dd', null, Number(r.penalizacao) ? fmtPontos(r.penalizacao) : 'Nenhuma'),
        h('dt', null, 'Fotos registradas'), h('dd', null, String(r.qtd_imagens))),
      penalizacoes.length ? h('div', { class: 'penalizacoes' },
        h('strong', null, 'Penalização coletiva da unidade'),
        h('ul', null, penalizacoes.map((p) => h('li', null,
          `${p.classificacao_gatilho} abaixo de ${fmtNota(p.nota_minima_regra)} neste mês: ${p.causas} → −${fmtPontos(p.pontos)}`)))) : null,
      h('p', { class: 'rotulo-nota' }, 'Nota final'),
      h('p', { class: `nota-grande ${classeNota(r.nota_final)}` }, fmtNota(r.nota_final)),
      r.nota === null ? h('p', { class: 'sutil' }, 'Sem nota: todos os itens foram marcados como N/A.') : null,
      r.tipo_auditoria === 'Auditoria do Mês' && aberto ? h('p', { class: 'sutil' },
        'O mês desta unidade ainda está aberto: se uma área comum ficar abaixo da nota mínima até o fechamento, a penalização é aplicada automaticamente.') : null,
      h('div', { class: 'acoes' },
        perfil.papel === 'auditor' ? h('button', { class: 'botao botao-primario', onclick: telaMinhas }, 'Minhas auditorias') : null,
        h('button', { class: 'botao', onclick: () => telaSetor(unidade, setor, cacheChecklist?.[setor.checklist]) }, 'Voltar ao setor'),
        h('button', { class: `botao ${perfil.papel === 'auditor' ? '' : 'botao-primario'}`.trim(), onclick: () => telaSetores(unidade) }, 'Outro setor'))));
}

// ---------------------------------------------------------------------
// Compressao de foto: maior lado 1280 px, JPEG, ~150-300 KB
// (20 fotos por pergunta pedem arquivos leves para o celular e o Storage)
// ---------------------------------------------------------------------
async function comprimirImagem(arquivo) {
  if (arquivo.type && !/^image\//.test(arquivo.type)) throw new Error('O arquivo não é uma imagem.');
  const bmp = await createImageBitmap(arquivo, { imageOrientation: 'from-image' });
  const escala = Math.min(1, 1280 / Math.max(bmp.width, bmp.height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(bmp.width * escala);
  canvas.height = Math.round(bmp.height * escala);
  canvas.getContext('2d').drawImage(bmp, 0, 0, canvas.width, canvas.height);
  bmp.close?.();
  for (const q of [0.65, 0.5, 0.38]) {
    const blob = await new Promise((ok) => canvas.toBlob(ok, 'image/jpeg', q));
    if (blob && blob.size <= 600 * 1024) return blob;
  }
  throw new Error('Foto muito grande mesmo após compressão.');
}
