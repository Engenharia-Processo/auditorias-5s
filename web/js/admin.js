// Administracao: todos os cadastros e parametros do app, sem mexer em codigo.
// O banco confere tudo de novo (RLS + funcoes); esta tela so organiza.
import {
  dados, h, trocar, aviso, mensagemErro, exigirLogin, montarCabecalho, carregando,
  PAPEIS, fmtNota, fmtPontos, fmtData, abrirModal, mostrarDetalheAuditoria,
  fmtCompetencia, competenciaAtual, classeNota, fmtMoeda,
  TELAS, lerConfigIndicadores,
} from './comum.js';
import { CONFIG } from './config.js';
import { abaPadroes } from './admin_padroes.js';

const raiz = document.getElementById('conteudo');
let perfil;
let unidades = [];
let painel;
let classificacoes = [];
let tiposAuditoria = [];

// [id, nome, funcao, permissoes que liberam a aba (basta uma; null = qualquer acesso ao Admin)]
const PERM_USUARIOS = ['usuarios.visualizar'];
const ABAS = [
  ['cronograma', 'Cronograma', abaCronograma, ['cronograma.cadastrar']],
  ['fechamento', 'Fechamento do mês', abaFechamento, ['competencias.editar']],
  ['analistas', 'Analistas', abaAnalistas, PERM_USUARIOS],
  ['auditores', 'Auditores', abaAuditoresUsuarios, PERM_USUARIOS],
  ['agentes', 'Agentes 5S', abaAgentes, PERM_USUARIOS],
  ['permissoes', 'Permissões', abaPermissoes, PERM_USUARIOS],
  ['auditores-cronograma', 'Auditores do cronograma', abaAuditores, ['auditores.cadastrar']],
  ['setores', 'Setores', abaSetores, ['setores.cadastrar']],
  ['areas', 'Áreas comuns', abaAreasComuns, ['setores.cadastrar']],
  ['padrinho', 'Áreas padrinho', abaPadrinho, ['padrinho.cadastrar']],
  ['premiacoes', 'Premiações', abaPremiacoes, ['premiacoes.administrar']],
  ['parametros', 'Parâmetros', abaParametros, ['setores.cadastrar']],
  ['unidades', 'Unidades', abaUnidades, ['unidades.cadastrar']],
  ['perguntas', 'Perguntas', abaPerguntas, ['checklists.cadastrar']],
  ['auditorias', 'Auditorias', abaAuditorias, ['auditorias.excluir']],
  ['registro', 'Registro de ações', abaRegistro, ['seguranca.visualizar']],
  ['backups', 'Backups', abaBackups, ['seguranca.administrar']],
  ['versoes', 'Versões', abaVersoes, null],
  ['compartilhamento', 'Compartilhamento', abaCompartilhamento, 'mestre'],
  ['indicadores', 'Indicadores', abaIndicadores, ['indicadores.editar']],
  ['padroes', 'Padrões 5S', () => abaPadroes({ painel, unidades, nomeUnidade }), ['padroes.editar']],
];
// 'mestre' = so o Administrador Mestre ve a aba
const abaLiberada = (a) => (a[3] === 'mestre' ? perfil.mestre : !a[3] || perfil.podeAlguma(a[3]));

// Unidades autorizadas para o usuario (Mestre: todas). O banco confere a permissao de cada acao.
const unidadesAdm = () => unidades.filter((u) => perfil.mestre || perfil.unidades.includes(u.id));
const seletorUnidade = (inicial) => {
  const sel = h('select', { 'aria-label': 'Unidade' }, unidadesAdm().map((u) => h('option', { value: u.id }, u.nome + (u.ativo ? '' : ' (inativa)'))));
  if (inicial && unidadesAdm().some((u) => u.id === Number(inicial))) sel.value = String(inicial);
  return sel;
};

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

async function iniciar() {
  trocar(raiz, carregando());
  perfil = await exigirLogin(raiz, TELAS.admin);
  if (!perfil) return;
  montarCabecalho(perfil, 'admin.html');
  await recarregarUnidades();
  const [rc, rt] = await Promise.all([dados.executar('classificacoes_area'), dados.executar('tipos_auditoria')]);
  classificacoes = rc.data || [];
  tiposAuditoria = rt.data || [];

  painel = h('div');
  const botoes = ABAS.filter(abaLiberada).map(([id, nome, fn]) => h('button', {
    class: 'botao', role: 'tab', 'aria-selected': 'false', dataset: { aba: id }, onclick: () => abrir(id, fn),
  }, nome));
  trocar(raiz, h('h1', null, 'Administração'), h('div', { class: 'abas', role: 'tablist' }, botoes), painel);

  function abrir(id, fn) {
    for (const b of botoes) b.setAttribute('aria-selected', String(b.dataset.aba === id));
    trocar(painel, carregando());
    fn().catch((e) => trocar(painel, h('p', { class: 'erro' }, mensagemErro(e))));
  }
  const pelaHash = () => ABAS.find((a) => a[0] === location.hash.slice(1) && abaLiberada(a));
  const inicial = pelaHash() || ABAS.find(abaLiberada);
  abrir(inicial[0], inicial[2]);
  window.addEventListener('hashchange', () => { const a = pelaHash(); if (a) abrir(a[0], a[2]); });
  if (!perfil.mestre) aviso(`Suas unidades: ${unidadesAdm().map((u) => u.nome).join(', ') || 'nenhuma'}.`, 'info');
}

async function recarregarUnidades() {
  const { data, error } = await dados.de('unidades').campos('id, codigo, nome, ativo, criado_em').ordenar('nome');
  if (error) throw error;
  unidades = data;
}

const nomeUnidade = (id) => unidades.find((u) => u.id === id)?.nome || `#${id}`;
const campo = (rotulo, controle) => h('label', null, rotulo, controle);
const td = (rotulo, ...conteudo) => h('td', { 'data-rotulo': rotulo }, ...conteudo);
const situacao = (ativo, m = 'o') => h('span', { class: `etiqueta ${ativo ? '' : 'inativo'}` }, ativo ? `Ativ${m}` : `Inativ${m}`);

function tabela(cabecalhos, linhas) {
  if (!linhas.length) return h('p', { class: 'vazio' }, 'Nenhum registro.');
  return h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
    h('thead', null, h('tr', null, cabecalhos.map((t) => h('th', null, t)))), h('tbody', null, linhas)));
}

function checksUnidades(selecionadas = []) {
  const caixas = unidadesAdm().filter((u) => u.ativo || selecionadas.includes(u.id)).map((u) => {
    const cb = h('input', { type: 'checkbox', value: u.id, checked: selecionadas.includes(u.id) });
    return { cb, el: h('label', null, cb, u.nome) };
  });
  return { el: h('div', { class: 'checks' }, caixas.map((c) => c.el)), valor: () => caixas.filter((c) => c.cb.checked).map((c) => Number(c.cb.value)) };
}


async function erroFuncao(e) {
  return mensagemErro(e);
}

function mostrarSenha(titulo, login, senha) {
  abrirModal(titulo, h('div', null,
    h('p', null, 'Entregue estes dados à pessoa. A senha é temporária: no primeiro acesso ela escolhe a própria senha.'),
    h('dl', { class: 'dados' }, h('dt', null, 'Usuário'), h('dd', null, login)),
    h('p', { class: 'senha-gerada' }, senha),
    h('p', { class: 'sutil' }, 'Esta senha não fica guardada em lugar nenhum e não será mostrada de novo.')));
}

// ---------------------------------------------------------------------
// USUARIOS: areas de Analistas, Auditores e Agentes 5S (v1.4)
// Cada parte do formulario so fica editavel com o tipo de acesso certo em
// "Usuarios e acessos". O banco confere tudo de novo (admin_salvar_usuario / gerenciar-usuario).
// ---------------------------------------------------------------------
const AREAS = {
  analista: { titulo: 'Analistas', novo: 'Novo Analista', singular: 'Analista' },
  auditor: { titulo: 'Auditores', novo: 'Novo Auditor', singular: 'Auditor' },
  agente: { titulo: 'Agentes 5S', novo: 'Novo Agente 5S', singular: 'Agente 5S' },
};
let catalogoPermissoes = [];
let niveisAcesso = [];
let setoresTodos = [];
async function carregarCatalogo() {
  if (catalogoPermissoes.length) return catalogoPermissoes;
  const [p, n] = await Promise.all([
    dados.de('permissoes').campos('codigo, grupo, nome, descricao, niveis, rotulos_niveis, administrativa, exclusiva, nivel_maximo_agente, ordem').ordenar('ordem'),
    dados.de('niveis_acesso').campos('codigo, nome, descricao, ordem').ordenar('ordem'),
  ]);
  if (p.error) throw p.error;
  if (n.error) throw n.error;
  catalogoPermissoes = p.data;
  niveisAcesso = n.data;
  return catalogoPermissoes;
}
async function carregarSetores() {
  if (setoresTodos.length) return setoresTodos;
  const { data, error } = await dados.de('setores').campos('id, nome, unidade_id, ativo').ordenar('nome');
  if (error) throw error;
  setoresTodos = data;
  return data;
}
const nomeNivel = (c) => niveisAcesso.find((n) => n.codigo === c)?.nome || c;
const ordemNivel = (c) => niveisAcesso.find((n) => n.codigo === c)?.ordem || 0;
const nomeFunc = (c) => catalogoPermissoes.find((p) => p.codigo === c)?.nome || c;
const resumoPermissao = (g) => `${nomeFunc(g.permissao)} (${nomeNivel(g.nivel)}${g.ativa ? '' : ', suspensa'})`;

// Tipos de acesso que quem esta editando pode atribuir nesta funcionalidade
function niveisAtribuiveis(p, tipoUsuario) {
  if (p.exclusiva || !perfil.pode('usuarios.administrar')) return [];
  if (p.administrativa && !perfil.mestre) return [];
  return p.niveis.filter((n) => (perfil.mestre || perfil.pode(`${p.codigo}.${n}`))
    && !(tipoUsuario === 'agente' && p.nivel_maximo_agente && ordemNivel(n) > ordemNivel(p.nivel_maximo_agente)));
}

// Editor: para cada funcionalidade, Liberar + Tipo de acesso + Status
function editorPermissoes(concedidas = [], tipoInicial = 'analista') {
  let tipoUsuario = tipoInicial;
  const atual = new Map((concedidas || []).map((g) => [g.permissao, g]));
  const linhas = [];
  const grupos = [...new Set(catalogoPermissoes.map((p) => p.grupo))];
  const el = h('div', { class: 'grupos-permissoes' }, grupos.map((g) => h('fieldset', { class: 'grupo-permissoes' },
    h('legend', null, g),
    catalogoPermissoes.filter((p) => p.grupo === g).map((p) => {
      const ja = atual.get(p.codigo);
      const cb = h('input', { type: 'checkbox', checked: Boolean(ja), 'aria-label': `Liberar ${p.nome}` });
      const nivel = h('select', { 'aria-label': `Tipo de acesso: ${p.nome}` });
      const status = h('select', { 'aria-label': `Status: ${p.nome}` }, h('option', { value: 'ativa' }, 'Ativa'), h('option', { value: 'suspensa' }, 'Suspensa'));
      status.value = ja && !ja.ativa ? 'suspensa' : 'ativa';
      const ajuda = h('small', { class: 'ajuda-nivel' });
      const nota = h('small', { class: 'nota-permissao' });
      const linha = { p, cb, nivel, status, ja };
      linha.ajustar = () => {
        const livres = niveisAtribuiveis(p, tipoUsuario);
        const valor = nivel.value || ja?.nivel;
        trocar(nivel, p.niveis.map((n) => h('option', { value: n, disabled: !livres.includes(n) && n !== ja?.nivel }, nomeNivel(n))));
        nivel.value = p.niveis.includes(valor) ? valor : (livres[0] || p.niveis[0]);
        const travada = !livres.length || (ja && !livres.includes(ja.nivel));
        cb.disabled = travada; nivel.disabled = travada || !cb.checked; status.disabled = travada || !cb.checked;
        ajuda.textContent = cb.checked ? (p.rotulos_niveis?.[nivel.value] || '') : '';
        nota.textContent = p.exclusiva ? 'exclusiva do Administrador Mestre'
          : p.administrativa && !perfil.mestre ? 'só o Administrador Mestre concede'
            : tipoUsuario === 'agente' && p.nivel_maximo_agente ? `Agente 5S: até ${nomeNivel(p.nivel_maximo_agente)}`
              : !livres.length && perfil.pode('usuarios.administrar') ? 'você não tem esta funcionalidade' : '';
      };
      cb.addEventListener('change', linha.ajustar);
      nivel.addEventListener('change', linha.ajustar);
      linhas.push(linha);
      return h('div', { class: `permissao-linha${p.administrativa ? ' administrativa' : ''}` },
        h('label', { class: 'permissao', title: p.descricao }, cb, h('span', null, p.nome, nota)),
        h('div', { class: 'permissao-tipo' }, nivel, status), ajuda);
    }))));
  const ajustarTudo = () => linhas.forEach((l) => l.ajustar());
  ajustarTudo();
  return {
    el,
    definirTipo: (t) => { tipoUsuario = t; ajustarTudo(); },
    valor: () => linhas.filter((l) => l.cb.checked).map((l) => ({ permissao: l.p.codigo, nivel: l.nivel.value, ativa: l.status.value === 'ativa' })),
  };
}

// Unidade e setor de trabalho (Auditor e Agente 5S): so cadastro e consulta
function camposTrabalho(unidadeId = null, setorId = null, desabilitado = false) {
  const un = h('select', { disabled: desabilitado }, h('option', { value: '' }, 'Escolha a unidade'),
    unidades.filter((u) => u.ativo || u.id === unidadeId).map((u) => h('option', { value: u.id, selected: u.id === unidadeId }, u.nome)));
  const se = h('select', { disabled: desabilitado });
  const preencher = () => {
    const uid = Number(un.value);
    trocar(se, h('option', { value: '' }, uid ? 'Escolha o setor' : 'Escolha a unidade primeiro'),
      setoresTodos.filter((s) => s.unidade_id === uid && (s.ativo || s.id === setorId)).map((s) => h('option', { value: s.id, selected: s.id === setorId }, s.nome)));
  };
  un.addEventListener('change', () => { setorId = null; preencher(); });
  preencher();
  const el = h('div', { class: 'linha-form' }, campo('Unidade de trabalho', un), campo('Setor de trabalho', se));
  return { el, unidade: () => (un.value ? Number(un.value) : null), setor: () => (se.value ? Number(se.value) : null) };
}

const SITUACOES = { ativo: 'Ativo', bloqueado: 'Bloqueado', inativo: 'Inativo' };
const situacaoDe = (u) => (!u.ativo ? 'inativo' : u.bloqueado ? 'bloqueado' : 'ativo');
const etiquetaSituacao = (u) => h('span', { class: `etiqueta ${situacaoDe(u) === 'ativo' ? '' : 'inativo'}` }, SITUACOES[situacaoDe(u)]);
const fmtDia = (d) => (d ? new Date(d).toLocaleDateString('pt-BR', { timeZone: 'America/Sao_Paulo' }) : '—');

async function dadosUsuarios() {
  const [r, ra] = await Promise.all([dados.executar('admin_listar_usuarios'), dados.de('auditores').campos('id, nome, usuario_id, ativo').ordenar('nome'),
    carregarCatalogo(), carregarSetores()]);
  if (r.error) throw r.error;
  if (ra.error) throw ra.error;
  return { usuarios: r.data, auditores: ra.data };
}

function abaAnalistas() { return abaUsuariosDoTipo('analista'); }
function abaAuditoresUsuarios() { return abaUsuariosDoTipo('auditor'); }
function abaAgentes() { return abaUsuariosDoTipo('agente'); }

async function abaUsuariosDoTipo(tipo) {
  const area = AREAS[tipo];
  const { usuarios: todos, auditores } = await dadosUsuarios();
  const usuarios = todos.filter((u) => u.perfil === tipo && !u.mestre);
  const mestre = todos.find((u) => u.mestre);

  let formNovo = null;
  if (perfil.pode('usuarios.cadastrar')) {
    const nome = h('input', { required: true, maxlength: '120', placeholder: 'Nome completo' });
    const tipoAcesso = h('select', null, h('option', { value: 'login' }, 'Usuário e senha (nome + crachá)'), h('option', { value: 'email' }, 'E-mail cadastrado (Microsoft ou link)'));
    const login = h('input', { maxlength: '40', placeholder: 'ex.: joao1234', autocapitalize: 'none', spellcheck: 'false' });
    const email = h('input', { type: 'email', maxlength: '200', placeholder: 'pessoa@empresa.com.br' });
    const senha = h('input', { type: 'text', maxlength: '72', autocomplete: 'off', placeholder: 'Em branco: o app gera uma senha forte' });
    const caixaLogin = campo('Login (nome + número do crachá)', login);
    const caixaEmail = campo('E-mail', email);
    const caixaSenha = campo('Senha inicial', senha);
    const trabalho = tipo === 'analista' ? null : camposTrabalho();
    const unids = checksUnidades();
    const perms = editorPermissoes([], tipo);
    const auditorSel = tipo !== 'auditor' ? null : h('select', null,
      h('option', { value: 'novo' }, 'Criar auditor do cronograma com este nome'), h('option', { value: '' }, 'Sem auditor do cronograma'),
      auditores.filter((a) => !a.usuario_id && a.ativo).map((a) => h('option', { value: a.id }, `Vincular a: ${a.nome}`)));
    const ajustar = () => {
      caixaLogin.hidden = tipoAcesso.value !== 'login';
      caixaSenha.hidden = tipoAcesso.value !== 'login';
      caixaEmail.hidden = tipoAcesso.value !== 'email';
    };
    tipoAcesso.addEventListener('change', ajustar);
    ajustar();
    nome.addEventListener('input', () => {
      if (login.dataset.editado) return;
      login.value = nome.value.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().split(/\s+/)[0].replace(/[^a-z0-9]/g, '');
    });
    login.addEventListener('input', () => { login.dataset.editado = '1'; login.value = login.value.toLowerCase().replace(/[^a-z0-9._-]/g, ''); });

    formNovo = h('form', {
      class: 'cartao',
      onsubmit: async (ev) => {
        ev.preventDefault();
        const botao = ev.submitter;
        if (trabalho && (!trabalho.unidade() || !trabalho.setor())) { aviso('Informe a unidade e o setor de trabalho.', 'erro'); return; }
        if (botao) botao.disabled = true;
        try {
          const corpo = {
            acao: 'criar', nome: nome.value.trim(), perfil: tipo,
            unidades: perfil.pode('usuarios.administrar') ? unids.valor() : [],
            login: tipoAcesso.value === 'login' ? login.value.trim() : null,
            email: tipoAcesso.value === 'email' ? email.value.trim() : null,
            senha: tipoAcesso.value === 'login' && senha.value ? senha.value : null,
            auditor: auditorSel ? (auditorSel.value === 'novo' ? 'novo' : auditorSel.value ? Number(auditorSel.value) : null) : null,
            unidade_trabalho: trabalho ? trabalho.unidade() : null, setor_trabalho: trabalho ? trabalho.setor() : null,
          };
          const { data, error } = await dados.servico('gerenciar-usuario', corpo);
          if (error) { aviso(`${area.singular} não cadastrado: ` + await erroFuncao(error), 'erro', 9000); return; }
          const marcadas = perms.valor();
          if (marcadas.length && data?.usuario_id) {
            const { error: e2 } = await dados.executar('admin_salvar_usuario', {
              p_id: data.usuario_id, p_nome: corpo.nome, p_perfil: tipo, p_ativo: true, p_bloqueado: false,
              p_unidades: corpo.unidades, p_auditor_id: data.auditor_id ?? null,
              p_unidade_trabalho: corpo.unidade_trabalho, p_setor_trabalho: corpo.setor_trabalho, p_permissoes: marcadas,
            });
            if (e2) aviso('Cadastrado, mas as permissões não foram gravadas: ' + mensagemErro(e2), 'erro', 9000);
          }
          if (data?.senha_temporaria) mostrarSenha(`${area.singular} cadastrado`, data.login, data.senha_temporaria);
          else aviso('Convite enviado por e-mail.', 'ok');
          abaUsuariosDoTipo(tipo);
        } finally { if (botao) botao.disabled = false; }
      },
    },
    h('h2', null, area.novo),
    h('p', { class: 'sutil' }, 'Começa sem nenhuma permissão: libere só o que ele poderá usar e escolha o tipo de acesso de cada funcionalidade. '
      + 'No primeiro acesso ele troca a senha inicial por uma senha pessoal. A data de inclusão é registrada automaticamente.'),
    h('div', { class: 'linha-form' }, campo('Nome completo', nome), campo('Forma de acesso', tipoAcesso), caixaLogin, caixaEmail, caixaSenha,
      auditorSel ? campo('Auditor do cronograma', auditorSel) : null),
    trabalho ? [h('h3', null, 'Trabalho'), trabalho.el] : null,
    perfil.pode('usuarios.administrar') ? [h('h3', null, 'Unidades autorizadas'), unids.el] : h('p', { class: 'sutil' }, 'Unidades autorizadas: liberadas depois pelo Administrador Mestre.'),
    h('h3', null, 'Permissões'), perms.el,
    h('button', { class: 'botao botao-primario', type: 'submit' }, `Cadastrar ${area.singular}`));
  }

  const busca = h('input', { type: 'search', placeholder: 'Buscar por nome, login ou e-mail', 'aria-label': 'Buscar' });
  const filtroSit = h('select', { 'aria-label': 'Situação' }, h('option', { value: '' }, 'Todas as situações'),
    Object.entries(SITUACOES).map(([k, v]) => h('option', { value: k }, v)));
  const filtroUni = h('select', { 'aria-label': 'Unidade autorizada' }, h('option', { value: '' }, 'Todas as unidades'),
    unidadesAdm().map((u) => h('option', { value: u.id }, u.nome)));
  const corpo = h('tbody');
  const trab = tipo !== 'analista';
  function desenhar() {
    const f = busca.value.trim().toLowerCase();
    const lista = usuarios.filter((u) => `${u.nome} ${u.login || ''} ${u.email || ''}`.toLowerCase().includes(f)
      && (!filtroSit.value || situacaoDe(u) === filtroSit.value)
      && (!filtroUni.value || (u.unidades || []).includes(Number(filtroUni.value))));
    trocar(corpo, lista.map((u) => h('tr', null,
      td('Nome', h('strong', null, u.nome), h('div', { class: 'sutil' }, u.login || u.email)),
      td('Inclusão', fmtDia(u.criado_em)),
      trab ? td('Trabalho', u.unidade_trabalho || '—', h('div', { class: 'sutil' }, u.setor_trabalho || '')) : null,
      td('Unidades autorizadas', (u.unidades || []).map(nomeUnidade).join(', ') || '—'),
      td('Permissões', (u.concedidas || []).length
        ? h('span', { title: u.concedidas.map(resumoPermissao).join('\n') }, `${u.concedidas.length}: ${u.concedidas.slice(0, 2).map(resumoPermissao).join(', ')}${u.concedidas.length > 2 ? '…' : ''}`)
        : h('span', { class: 'sutil' }, 'Nenhuma')),
      td('Situação', etiquetaSituacao(u), u.trocar_senha ? h('div', { class: 'sutil' }, 'Aguardando 1º acesso') : null),
      td('Último acesso', u.ultimo_acesso ? fmtData(u.ultimo_acesso) : 'Nunca'),
      td('', h('button', { class: 'botao botao-leve', onclick: () => editarUsuario(u, auditores, () => abaUsuariosDoTipo(tipo)) }, 'Editar')))));
  }
  for (const x of [busca, filtroSit, filtroUni]) x.addEventListener(x === busca ? 'input' : 'change', desenhar);
  desenhar();
  const cab = ['Nome', 'Inclusão', ...(trab ? ['Trabalho'] : []), 'Unidades autorizadas', 'Permissões', 'Situação', 'Último acesso', ''];
  trocar(painel,
    mestre ? h('p', { class: 'sutil faixa-mestre' }, 'Administrador Mestre: ', h('strong', null, mestre.nome), ' · acesso total, protegido.') : null,
    formNovo,
    h('section', { class: 'cartao' }, h('h2', null, `${area.titulo} (${usuarios.length})`),
      h('div', { class: 'linha-form' }, busca, filtroSit, filtroUni),
      h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
        h('thead', null, h('tr', null, cab.map((t) => h('th', null, t)))), corpo))));
}

function verMestre(u) {
  const nome = h('input', { required: true, maxlength: '120', value: u.nome, disabled: u.id !== perfil.id });
  const fechar = abrirModal(`Administrador Mestre: ${u.nome}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const { error } = await dados.executar('admin_salvar_usuario', {
        p_id: u.id, p_nome: nome.value.trim(), p_perfil: 'admin', p_ativo: true, p_bloqueado: false, p_unidades: [], p_auditor_id: null,
        p_unidade_trabalho: null, p_setor_trabalho: null, p_permissoes: [],
      });
      if (error) { aviso(mensagemErro(error), 'erro', 7000); return; }
      aviso('Nome atualizado.', 'ok'); fechar();
    },
  },
  h('p', { class: 'sutil' }, u.login ? `Login: ${u.login}` : `E-mail: ${u.email}`),
  h('p', null, 'Acesso total a todas as unidades e funcionalidades. É o único que concede funcionalidades administrativas. '
    + 'Não pode ser criado, alterado, desativado, bloqueado nem removido por Analistas, Auditores ou Agentes 5S.'),
  campo('Nome', nome),
  u.id === perfil.id ? h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar nome') : null));
}

function editarUsuario(u, auditores, depois) {
  if (u.mestre) { verMestre(u); return; }
  const editar = perfil.pode('usuarios.editar');
  const administrar = perfil.pode('usuarios.administrar');
  const nome = h('input', { required: true, maxlength: '120', value: u.nome, disabled: !editar });
  const perfilSel = h('select', { disabled: !administrar, 'aria-label': 'Tipo de usuário' },
    ['analista', 'auditor', 'agente'].map((k) => h('option', { value: k, selected: k === u.perfil }, PAPEIS[k])));
  const situacaoSel = h('select', { disabled: !editar, 'aria-label': 'Situação' },
    Object.entries(SITUACOES).map(([k, v]) => h('option', { value: k, selected: k === situacaoDe(u) }, v)));
  const trabalho = camposTrabalho(u.unidade_trabalho_id, u.setor_trabalho_id, !editar);
  const unids = checksUnidades(u.unidades || []);
  if (!administrar) for (const cb of unids.el.querySelectorAll('input')) cb.disabled = true;
  const perms = editorPermissoes(u.concedidas || [], u.perfil);
  const auditorSel = h('select', { disabled: !editar }, h('option', { value: '' }, 'Sem auditor do cronograma'),
    auditores.filter((a) => !a.usuario_id || a.usuario_id === u.id).map((a) => h('option', { value: a.id, selected: a.id === u.auditor_id }, a.ativo ? a.nome : `${a.nome} (inativo)`)));
  const caixaAuditor = campo('Auditor do cronograma', auditorSel);
  const ajustarTipo = () => {
    trabalho.el.hidden = perfilSel.value === 'analista';
    caixaAuditor.hidden = perfilSel.value !== 'auditor';
    perms.definirTipo(perfilSel.value);
  };
  perfilSel.addEventListener('change', ajustarTipo);
  ajustarTipo();
  const unidadesOcultas = (u.unidades || []).filter((x) => !unidadesAdm().some((m) => m.id === x));
  const fechar = abrirModal(`${PAPEIS[u.perfil]}: ${u.nome}`, h('div', null,
    h('form', {
      onsubmit: async (ev) => {
        ev.preventDefault();
        const s = situacaoSel.value;
        const tipo = perfilSel.value;
        const { error } = await dados.executar('admin_salvar_usuario', {
          p_id: u.id, p_nome: nome.value.trim(), p_perfil: tipo, p_ativo: s !== 'inativo', p_bloqueado: s === 'bloqueado',
          p_unidades: [...unids.valor(), ...unidadesOcultas], p_auditor_id: tipo === 'auditor' && auditorSel.value ? Number(auditorSel.value) : null,
          p_unidade_trabalho: tipo === 'analista' ? null : trabalho.unidade(), p_setor_trabalho: tipo === 'analista' ? null : trabalho.setor(),
          p_permissoes: perms.valor(),
        });
        if (error) { aviso(mensagemErro(error), 'erro', 8000); return; }
        aviso(s === 'ativo' ? 'Salvo. As permissões valem a partir do próximo carregamento de tela do usuário.'
          : `Usuário ${s === 'bloqueado' ? 'bloqueado' : 'desativado'}: o login foi bloqueado e o histórico foi mantido.`, 'ok', 7000);
        fechar();
        depois();
      },
    },
    h('p', { class: 'sutil' }, `${u.login ? `Login: ${u.login}` : `E-mail: ${u.email}`} · incluído em ${fmtDia(u.criado_em)}`),
    h('div', { class: 'linha-form' }, campo('Nome completo', nome), campo('Tipo de usuário', perfilSel), campo('Situação', situacaoSel), caixaAuditor),
    trabalho.el,
    h('h3', null, 'Unidades autorizadas'), unids.el,
    h('h3', null, 'Permissões'), perms.el,
    u.id === perfil.id ? h('p', { class: 'erro' }, 'Você não pode alterar o seu próprio acesso.') : null,
    h('button', { class: 'botao botao-primario largo', type: 'submit', disabled: u.id === perfil.id }, 'Salvar')),
    u.login && editar && u.id !== perfil.id ? h('button', {
      class: 'botao largo',
      onclick: async () => {
        if (!confirm(`Gerar uma nova senha temporária para ${u.login}?`)) return;
        const { data, error } = await dados.servico('gerenciar-usuario', { acao: 'redefinir_senha', usuario_id: u.id });
        if (error) { aviso(await erroFuncao(error), 'erro'); return; }
        fechar();
        mostrarSenha('Senha redefinida', data.login, data.senha_temporaria);
      },
    }, 'Redefinir senha') : null));
}

// ---------------------------------------------------------------------
// PERMISSOES: gerenciamento por usuario + relacao das funcionalidades
// ---------------------------------------------------------------------
async function abaPermissoes() {
  const { usuarios, auditores } = await dadosUsuarios();
  const filtroPerfil = h('select', { 'aria-label': 'Perfil' }, h('option', { value: '' }, 'Todos os perfis'),
    ['analista', 'auditor', 'agente'].map((k) => h('option', { value: k }, PAPEIS[k])));
  const selUsuario = h('select', { 'aria-label': 'Usuário' });
  const area = h('div');
  const preencherUsuarios = () => {
    const lista = usuarios.filter((u) => !u.mestre && (!filtroPerfil.value || u.perfil === filtroPerfil.value));
    trocar(selUsuario, h('option', { value: '' }, 'Escolha o usuário'),
      lista.map((u) => h('option', { value: u.id }, `${u.nome} · ${PAPEIS[u.perfil]}${u.ativo && !u.bloqueado ? '' : ' (' + SITUACOES[situacaoDe(u)].toLowerCase() + ')'}`)));
    trocar(area);
  };
  filtroPerfil.addEventListener('change', preencherUsuarios);
  selUsuario.addEventListener('change', () => {
    const u = usuarios.find((x) => x.id === selUsuario.value);
    if (!u) { trocar(area); return; }
    const administrar = perfil.pode('usuarios.administrar');
    const unids = checksUnidades(u.unidades || []);
    if (!administrar) for (const cb of unids.el.querySelectorAll('input')) cb.disabled = true;
    const perms = editorPermissoes(u.concedidas || [], u.perfil);
    const unidadesOcultas = (u.unidades || []).filter((x) => !unidadesAdm().some((m) => m.id === x));
    trocar(area, h('form', {
      class: 'editor-acesso',
      onsubmit: async (ev) => {
        ev.preventDefault();
        const { error } = await dados.executar('admin_salvar_usuario', {
          p_id: u.id, p_nome: u.nome, p_perfil: u.perfil, p_ativo: u.ativo, p_bloqueado: u.bloqueado,
          p_unidades: [...unids.valor(), ...unidadesOcultas], p_auditor_id: u.auditor_id ?? null,
          p_unidade_trabalho: u.unidade_trabalho_id ?? null, p_setor_trabalho: u.setor_trabalho_id ?? null, p_permissoes: perms.valor(),
        });
        if (error) { aviso(mensagemErro(error), 'erro', 8000); return; }
        aviso(`Acessos de ${u.nome} salvos.`, 'ok');
        abaPermissoes();
      },
    },
    h('p', { class: 'sutil' }, `${PAPEIS[u.perfil]} · ${SITUACOES[situacaoDe(u)]} · incluído em ${fmtDia(u.criado_em)}`
      + (u.setor_trabalho ? ` · trabalha em ${u.setor_trabalho} (${u.unidade_trabalho})` : '')),
    h('h3', null, 'Unidades autorizadas'), unids.el,
    h('h3', null, 'Funcionalidades, tipo de acesso e status'), perms.el,
    u.id === perfil.id ? h('p', { class: 'erro' }, 'Você não pode alterar o seu próprio acesso.') : null,
    h('button', { class: 'botao botao-primario', type: 'submit', disabled: u.id === perfil.id || !administrar }, 'Salvar acessos')));
  });
  preencherUsuarios();

  const ativos = usuarios.filter((u) => u.ativo && !u.bloqueado);
  const linhas = catalogoPermissoes.map((p) => {
    const quem = ativos.filter((u) => u.mestre || (u.concedidas || []).some((g) => g.permissao === p.codigo && g.ativa));
    return h('tr', null,
      td('Grupo', p.grupo),
      td('Funcionalidade', h('strong', null, p.nome), h('div', { class: 'sutil' }, p.descricao)),
      td('Tipos de acesso', h('ul', { class: 'lista-niveis' }, p.niveis.map((n) => h('li', null, h('strong', null, nomeNivel(n)), `: ${p.rotulos_niveis?.[n] || ''}`)))),
      td('Concessão', p.exclusiva ? h('span', { class: 'etiqueta principal' }, 'Exclusiva do Mestre')
        : p.administrativa ? h('span', { class: 'etiqueta' }, 'Só o Mestre concede')
          : p.nivel_maximo_agente ? `Agente 5S: até ${nomeNivel(p.nivel_maximo_agente)}` : 'Livre'),
      td('Usuários com acesso', h('span', { title: quem.map((u) => u.nome).join(', ') }, `${quem.length}: ${quem.slice(0, 4).map((u) => u.nome.split(' ')[0]).join(', ')}${quem.length > 4 ? '…' : ''}`)));
  });
  trocar(painel,
    h('section', { class: 'cartao' },
      h('h2', null, 'Gerenciar acessos'),
      h('p', { class: 'sutil' }, 'Escolha o perfil e o usuário. Para cada funcionalidade: libere, escolha o tipo de acesso e o status (Ativa ou Suspensa). '
        + 'Cada tipo inclui os anteriores da mesma funcionalidade. Ninguém altera o próprio acesso, e ninguém concede o que não tem.'),
      h('div', { class: 'linha-form' }, campo('Perfil', filtroPerfil), campo('Usuário', selUsuario)), area),
    h('section', { class: 'cartao' },
      h('h2', null, 'Funcionalidades e tipos de acesso'),
      h('p', { class: 'sutil' }, 'O Painel Público continua aberto a todos, sem login. O Administrador Mestre tem tudo.'),
      tabela(['Grupo', 'Funcionalidade', 'Tipos de acesso', 'Concessão', 'Usuários com acesso'], linhas)));
}

// ---------------------------------------------------------------------
// AUDITORES (com unidades autorizadas)
// ---------------------------------------------------------------------
async function abaAuditores() {
  const [ra, ru] = await Promise.all([
    dados.de('auditores').campos('id, nome, ativo, criado_em, usuario_id').ordenar('nome'),
    dados.de('auditores_unidades').campos('auditor_id, unidade_id'),
  ]);
  if (ra.error) throw ra.error;
  const unidadesDe = (id) => (ru.data || []).filter((x) => x.auditor_id === id).map((x) => x.unidade_id);
  const meus = ra.data.filter((a) => perfil.mestre || unidadesDe(a.id).some((u) => perfil.unidades.includes(u)) || !unidadesDe(a.id).length);
  const nome = h('input', { required: true, maxlength: '120' });
  const unids = checksUnidades(unidadesAdm().length === 1 ? [unidadesAdm()[0].id] : []);
  trocar(painel,
    h('form', {
      class: 'cartao',
      onsubmit: async (ev) => {
        ev.preventDefault();
        const escolhidas = unids.valor();
        if (!escolhidas.length) { aviso('Escolha ao menos uma unidade.', 'alerta'); return; }
        const { data, error } = await dados.de('auditores').inserir({ nome: nome.value.trim() }).campos('id').um();
        if (error) { aviso(mensagemErro(error), 'erro'); return; }
        const { error: e2 } = await dados.de('auditores_unidades').inserir(escolhidas.map((u) => ({ auditor_id: data.id, unidade_id: u })));
        if (e2) { aviso(mensagemErro(e2), 'erro'); return; }
        aviso('Auditor cadastrado. Vincule-o a um usuário (aba Usuários) para que ele possa registrar auditorias.', 'ok', 7000);
        abaAuditores();
      },
    }, h('h2', null, 'Novo auditor'), h('div', { class: 'linha-form' }, campo('Nome completo', nome)),
    h('p', { class: 'sutil' }, 'Unidades autorizadas'), unids.el,
    h('button', { class: 'botao botao-primario', type: 'submit' }, 'Cadastrar')),
    h('section', { class: 'cartao' }, h('h2', null, `Auditores (${meus.length})`),
      h('p', { class: 'sutil' }, 'Desativar mantém o histórico. O desempenho de cada auditor está em Gestão > Auditores.'),
      tabela(['Nome', 'Unidades', 'Usuário', 'Cadastro', 'Situação', ''], meus.map((a) => h('tr', null,
        td('Nome', a.nome), td('Unidades', unidadesDe(a.id).map(nomeUnidade).join(', ') || '—'),
        td('Usuário', a.usuario_id ? 'Vinculado' : 'Sem login'), td('Cadastro', fmtData(a.criado_em)), td('Situação', situacao(a.ativo)),
        td('', h('button', { class: 'botao botao-leve', onclick: () => editarAuditor(a, unidadesDe(a.id)) }, 'Editar')))))));
}

function editarAuditor(a, atuais) {
  const nome = h('input', { required: true, maxlength: '120', value: a.nome });
  const ativo = h('input', { type: 'checkbox', checked: a.ativo });
  const unids = checksUnidades(atuais);
  const fechar = abrirModal(`Auditor: ${a.nome}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const { error } = await dados.de('auditores').atualizar({ nome: nome.value.trim(), ativo: ativo.checked }).igual('id', a.id);
      if (error) { aviso(mensagemErro(error), 'erro'); return; }
      const novas = unids.valor();
      const gerenciaveis = unidadesAdm().map((u) => u.id);
      const remover = atuais.filter((u) => gerenciaveis.includes(u) && !novas.includes(u));
      const incluir = novas.filter((u) => !atuais.includes(u));
      for (const u of remover) await dados.de('auditores_unidades').excluir().igual('auditor_id', a.id).igual('unidade_id', u);
      if (incluir.length) {
        const { error: e2 } = await dados.de('auditores_unidades').inserir(incluir.map((u) => ({ auditor_id: a.id, unidade_id: u })));
        if (e2) { aviso(mensagemErro(e2), 'erro'); return; }
      }
      aviso('Auditor salvo.', 'ok');
      fechar();
      abaAuditores();
    },
  }, h('div', { class: 'linha-form' }, campo('Nome', nome)),
  h('p', { class: 'sutil' }, 'Unidades autorizadas'), unids.el,
  h('div', { class: 'checks' }, h('label', null, ativo, 'Auditor ativo')),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}

// ---------------------------------------------------------------------
// UNIDADES
// ---------------------------------------------------------------------
async function abaUnidades() {
  await recarregarUnidades();
  const codigo = h('input', { required: true, maxlength: '20', pattern: '[A-Za-z0-9_]{2,20}', placeholder: 'EX: FILIAL_SP' });
  const nome = h('input', { required: true, maxlength: '80' });
  trocar(painel,
    h('form', {
      class: 'cartao',
      onsubmit: async (ev) => {
        ev.preventDefault();
        const { error } = await dados.de('unidades').inserir({ codigo: codigo.value.trim().toUpperCase(), nome: nome.value.trim() });
        if (error) { aviso(mensagemErro(error), 'erro'); return; }
        aviso('Unidade cadastrada com a regra padrão de penalização. Ela já aparece nos formulários, filtros, cronograma e painéis.', 'ok', 7000);
        abaUnidades();
      },
    }, h('h2', null, 'Nova unidade'), h('div', { class: 'linha-form' }, campo('Código', codigo), campo('Nome', nome)),
    h('button', { class: 'botao botao-primario', type: 'submit' }, 'Cadastrar')),
    h('section', { class: 'cartao' }, h('h2', null, 'Unidades'),
      tabela(['Código', 'Nome', 'Cadastro', 'Situação', ''], unidades.map((u) => h('tr', null,
        td('Código', u.codigo), td('Nome', u.nome), td('Cadastro', fmtData(u.criado_em)), td('Situação', situacao(u.ativo, 'a')),
        td('', h('div', { class: 'acoes' },
          h('button', { class: 'botao botao-leve', onclick: async () => {
            const novo = prompt('Nome da unidade', u.nome);
            if (!novo || novo.trim() === u.nome) return;
            const { error } = await dados.de('unidades').atualizar({ nome: novo.trim() }).igual('id', u.id);
            if (error) aviso(mensagemErro(error), 'erro'); else abaUnidades();
          } }, 'Renomear'),
          h('button', { class: 'botao botao-leve', onclick: async () => {
            const { error } = await dados.de('unidades').atualizar({ ativo: !u.ativo }).igual('id', u.id);
            if (error) aviso(mensagemErro(error), 'erro'); else abaUnidades();
          } }, u.ativo ? 'Desativar' : 'Ativar'))))))));
}

// ---------------------------------------------------------------------
// SETORES (inclui a participacao na regra de penalizacao)
// ---------------------------------------------------------------------
async function carregarChecklists() {
  const { data, error } = await dados.de('perguntas').campos('checklist, checklist_nome').igual('ativo', true);
  if (error) throw error;
  const m = {};
  for (const x of data) m[x.checklist] = x.checklist_nome;
  return m;
}

async function abaSetores(unidadeInicial) {
  const [s, checklists] = await Promise.all([
    dados.de('setores').campos('id, unidade_id, codigo, nome, checklist, classificacao, responsavel_padrao, participa_penalizacao, ativo').ordenar('nome'),
    carregarChecklists(),
  ]);
  if (s.error) throw s.error;
  const filtro = seletorUnidade(unidadeInicial);
  const lista = h('div');

  function desenhar() {
    const uid = Number(filtro.value);
    trocar(lista, tabela(['Setor', 'Classificação', 'Checklist', 'Responsável', 'Penalização', 'Situação', ''],
      s.data.filter((x) => x.unidade_id === uid).map((x) => h('tr', null,
        td('Setor', x.codigo ? `${x.codigo} - ${x.nome}` : x.nome),
        td('Classificação', x.classificacao),
        td('Checklist', checklists[x.checklist] || x.checklist),
        td('Responsável', x.responsavel_padrao || '—'),
        td('Penalização', x.participa_penalizacao ? 'Participa' : 'Não participa'),
        td('Situação', situacao(x.ativo)),
        td('', h('button', { class: 'botao botao-leve', onclick: () => formSetor(x, uid, checklists) }, 'Editar'))))));
  }
  filtro.addEventListener('change', desenhar);
  desenhar();
  trocar(painel, h('section', { class: 'cartao' },
    h('div', { class: 'filtros-topo' }, h('h2', null, 'Setores'),
      h('button', { class: 'botao botao-primario', onclick: () => formSetor(null, Number(filtro.value), checklists) }, '+ Novo setor')),
    h('p', { class: 'sutil' }, '"Participa" = o setor recebe a penalização coletiva da unidade quando uma área comum fica abaixo da nota mínima no mês. Classificar um setor como Áreas Comuns o inclui automaticamente na aba Áreas comuns.'),
    campo('Unidade', filtro), lista));
}

function formSetor(x, unidadeId, checklists) {
  const nome = h('input', { required: true, maxlength: '80', value: x?.nome || '' });
  const codigo = h('input', { maxlength: '20', value: x?.codigo || '' });
  const checklist = h('select', { required: true }, h('option', { value: '' }, 'Selecione...'),
    Object.entries(checklists).sort((a, b) => a[1].localeCompare(b[1])).map(([k, v]) => h('option', { value: k, selected: x?.checklist === k }, v)));
  const resp = h('input', { maxlength: '120', value: x?.responsavel_padrao || '' });
  const classif = h('select', { required: true }, classificacoes.map((c) => h('option', { value: c, selected: (x?.classificacao || 'Áreas Operacionais') === c }, c)));
  const participa = h('input', { type: 'checkbox', checked: x ? x.participa_penalizacao : true });
  const ativo = h('input', { type: 'checkbox', checked: x ? x.ativo : true });
  const fechar = abrirModal(x ? 'Editar setor' : `Novo setor · ${nomeUnidade(unidadeId)}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const reg = { nome: nome.value.trim(), codigo: codigo.value.trim() || null, checklist: checklist.value, classificacao: classif.value,
        responsavel_padrao: resp.value.trim() || null, participa_penalizacao: participa.checked, ativo: ativo.checked };
      const { error } = x ? await dados.de('setores').atualizar(reg).igual('id', x.id) : await dados.de('setores').inserir({ ...reg, unidade_id: unidadeId });
      if (error) { aviso(mensagemErro(error), 'erro', 7000); return; }
      aviso('Setor salvo.', 'ok');
      fechar();
      abaSetores(unidadeId);
    },
  },
  h('div', { class: 'linha-form' }, campo('Nome', nome), campo('Código (opcional)', codigo), campo('Classificação da área', classif),
    campo('Checklist', checklist), campo('Responsável padrão', resp)),
  h('div', { class: 'checks' }, h('label', null, participa, 'Participa da regra de penalização'), h('label', null, ativo, 'Setor ativo')),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}

// ---------------------------------------------------------------------
// AREAS COMUNS
// ---------------------------------------------------------------------
async function abaAreasComuns(unidadeInicial) {
  const filtro = seletorUnidade(unidadeInicial);
  const lista = h('div');
  async function desenhar() {
    const uid = Number(filtro.value);
    trocar(lista, carregando());
    const [a, s, p] = await Promise.all([
      dados.de('areas_comuns').campos('id, setor_id, nota_minima, ativo, criado_em, desativado_em').igual('unidade_id', uid),
      dados.de('setores').campos('id, nome, classificacao, ativo').igual('unidade_id', uid).ordenar('nome'),
      dados.de('parametros_penalizacao').campos('nota_minima, pontos, vigencia_inicio').igual('unidade_id', uid).igual('classificacao', 'Áreas Comuns').igual('ativo', true).ordenar('vigencia_inicio', { desc: true }).limite(1),
    ]);
    if (a.error) { trocar(lista, h('p', { class: 'erro' }, mensagemErro(a.error))); return; }
    const setor = (id) => s.data.find((x) => x.id === id);
    const regra = p.data?.[0];
    const candidatos = s.data.filter((x) => x.ativo && x.classificacao !== 'Áreas Comuns');
    const novo = h('select', null, h('option', { value: '' }, 'Escolha um setor...'), candidatos.map((x) => h('option', { value: x.id }, `${x.nome} (${x.classificacao})`)));
    trocar(lista,
      h('p', { class: 'sutil' }, regra
        ? `Regra vigente da unidade: área comum abaixo de ${fmtNota(regra.nota_minima)} na Auditoria do Mês faz todas as demais áreas perderem ${fmtPontos(regra.pontos)} (desde ${fmtCompetencia(regra.vigencia_inicio)}). Altere na aba Parâmetros.`
        : 'Esta unidade não tem regra de penalização ativa (aba Parâmetros).'),
      tabela(['Área comum', 'Nota mínima', 'Desde', 'Situação', ''], a.data
        .sort((x, y) => (setor(x.setor_id)?.nome || '').localeCompare(setor(y.setor_id)?.nome || ''))
        .map((x) => h('tr', null,
          td('Área comum', setor(x.setor_id)?.nome ?? '—'),
          td('Nota mínima', x.nota_minima === null ? `${regra ? fmtNota(regra.nota_minima) : '—'} (da unidade)` : `${fmtNota(x.nota_minima)} (própria)`),
          td('Desde', fmtData(x.criado_em) + (x.desativado_em ? ` · desativada em ${fmtData(x.desativado_em)}` : '')),
          td('Situação', situacao(x.ativo, 'a')),
          td('', h('button', { class: 'botao botao-leve', onclick: () => formArea(x, setor(x.setor_id), uid) }, 'Editar'))))),
      h('form', {
        class: 'linha-form', onsubmit: async (ev) => {
          ev.preventDefault();
          if (!novo.value) return;
          const { error } = await dados.de('setores').atualizar({ classificacao: 'Áreas Comuns' }).igual('id', Number(novo.value));
          if (error) { aviso(mensagemErro(error), 'erro'); return; }
          aviso('Setor classificado como Área Comum.', 'ok');
          desenhar();
        },
      }, campo('Incluir área comum (reclassifica o setor)', novo), h('div', null, h('button', { class: 'botao botao-primario', type: 'submit' }, 'Incluir'))));
  }
  filtro.addEventListener('change', desenhar);
  trocar(painel, h('section', { class: 'cartao' }, h('h2', null, 'Áreas comuns'), campo('Unidade', filtro), lista));
  desenhar();
}

function formArea(x, setor, uid) {
  const minima = h('input', { type: 'number', min: '0', max: '10', step: '0.001', value: x.nota_minima ?? '', placeholder: 'Vazio = regra da unidade' });
  const ativo = h('input', { type: 'checkbox', checked: x.ativo });
  const fechar = abrirModal(`Área comum: ${setor?.nome ?? ''}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const { error } = await dados.de('areas_comuns').atualizar({ nota_minima: minima.value === '' ? null : Number(minima.value), ativo: ativo.checked }).igual('id', x.id);
      if (error) { aviso(mensagemErro(error), 'erro', 7000); return; }
      aviso('Área comum salva. Meses abertos foram recalculados; meses fechados não mudam.', 'ok', 7000);
      fechar();
      abaAreasComuns(uid);
    },
  }, h('div', { class: 'linha-form' }, campo('Nota mínima própria (opcional)', minima)),
  h('div', { class: 'checks' }, h('label', null, ativo, 'Participa da regra de penalização')),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}

// ---------------------------------------------------------------------
// PARAMETROS DE PENALIZACAO
// ---------------------------------------------------------------------
async function abaParametros(unidadeInicial) {
  const filtro = seletorUnidade(unidadeInicial);
  const lista = h('div');
  async function desenhar() {
    const uid = Number(filtro.value);
    const { data, error } = await dados.de('parametros_penalizacao').campos('*').igual('unidade_id', uid).ordenar('vigencia_inicio', { desc: true });
    if (error) { trocar(lista, h('p', { class: 'erro' }, mensagemErro(error))); return; }
    trocar(lista, tabela(['Classificação gatilho', 'Nota mínima', 'Penalização', 'Vigência', 'Situação', ''], data.map((p) => h('tr', null,
      td('Classificação gatilho', p.classificacao), td('Nota mínima', `abaixo de ${fmtNota(p.nota_minima)}`),
      td('Penalização', fmtPontos(p.pontos)),
      td('Vigência', `${fmtCompetencia(p.vigencia_inicio)} → ${p.vigencia_fim ? fmtCompetencia(p.vigencia_fim) : 'atual'}`),
      td('Situação', situacao(p.ativo, 'a')),
      td('', h('button', { class: 'botao botao-leve', onclick: () => formParametro(p, uid) }, 'Editar'))))));
  }
  filtro.addEventListener('change', desenhar);
  trocar(painel, h('section', { class: 'cartao' },
    h('div', { class: 'filtros-topo' }, h('h2', null, 'Parâmetros de penalização'),
      h('button', { class: 'botao botao-primario', onclick: () => formParametro(null, Number(filtro.value)) }, '+ Nova regra')),
    h('p', { class: 'sutil' }, 'Regra coletiva: se ao menos uma área da classificação gatilho ficar abaixo da nota mínima na Auditoria do Mês, todas as demais áreas da unidade perdem os pontos uma única vez. A regra vale a partir do mês de início. Mudanças recalculam só meses abertos.'),
    campo('Unidade', filtro), lista));
  desenhar();
}

function formParametro(p, uid) {
  const classif = h('select', null, classificacoes.map((c) => h('option', { value: c, selected: (p?.classificacao || 'Áreas Comuns') === c }, c)));
  const minima = h('input', { type: 'number', min: '0', max: '10', step: '0.001', required: true, value: p?.nota_minima ?? 8 });
  const pontos = h('input', { type: 'number', min: '0', max: '10', step: '0.001', required: true, value: p?.pontos ?? 1 });
  const inicio = h('input', { type: 'month', required: true, value: (p?.vigencia_inicio || competenciaAtual()).slice(0, 7) });
  const fim = h('input', { type: 'month', value: p?.vigencia_fim ? p.vigencia_fim.slice(0, 7) : '' });
  const ativo = h('input', { type: 'checkbox', checked: p ? p.ativo : true });
  const fechar = abrirModal(p ? 'Editar regra' : `Nova regra · ${nomeUnidade(uid)}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const reg = { classificacao: classif.value, nota_minima: Number(minima.value), pontos: Number(pontos.value),
        vigencia_inicio: `${inicio.value}-01`, vigencia_fim: fim.value ? `${fim.value}-01` : null, ativo: ativo.checked };
      const { error } = p ? await dados.de('parametros_penalizacao').atualizar(reg).igual('id', p.id)
        : await dados.de('parametros_penalizacao').inserir({ ...reg, unidade_id: uid });
      if (error) { aviso(mensagemErro(error), 'erro', 7000); return; }
      aviso('Regra salva. Meses abertos foram recalculados.', 'ok');
      fechar();
      abaParametros(uid);
    },
  }, h('div', { class: 'linha-form' }, campo('Classificação gatilho', classif), campo('Nota mínima', minima), campo('Pontos de penalização', pontos),
    campo('Vale a partir de', inicio), campo('Vale até (opcional)', fim)),
  h('div', { class: 'checks' }, h('label', null, ativo, 'Regra ativa')),
  h('p', { class: 'sutil' }, 'Para mudar a regra a partir de um mês, preencha "Vale até" na regra atual e crie uma nova regra começando no mês seguinte.'),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}

// ---------------------------------------------------------------------
// CRONOGRAMA DE AUDITORIAS
// ---------------------------------------------------------------------
async function abaCronograma(unidadeInicial, mesInicial) {
  const filtro = seletorUnidade(unidadeInicial);
  const mes = h('input', { type: 'month', value: (mesInicial || competenciaAtual()).slice(0, 7), 'aria-label': 'Mês' });
  const saida = h('div');
  async function desenhar() {
    const uid = Number(filtro.value);
    const comp = `${mes.value}-01`;
    trocar(saida, carregando());
    const [rs, rc, ra, rau, rcomp] = await Promise.all([
      dados.de('setores').campos('id, nome, classificacao, ativo').igual('unidade_id', uid).ordenar('nome'),
      dados.de('vw_cronograma').campos('*').igual('unidade_id', uid).igual('competencia', comp).ordenar('data_programada'),
      dados.de('auditores').campos('id, nome, ativo').igual('ativo', true).ordenar('nome'),
      dados.de('auditores_unidades').campos('auditor_id').igual('unidade_id', uid),
      dados.de('competencias').campos('status').igual('unidade_id', uid).igual('competencia', comp).talvezUm(),
    ]);
    for (const r of [rs, rc, ra, rau]) if (r.error) { trocar(saida, h('p', { class: 'erro' }, mensagemErro(r.error))); return; }
    const fechado = rcomp.data?.status === 'fechada';
    const autorizados = new Set(rau.data.map((x) => x.auditor_id));
    const auditores = ra.data.filter((a) => autorizados.has(a.id));
    const ativos = rc.data.filter((c) => c.status !== 'cancelada');
    const cont = (s) => ativos.filter((c) => c.situacao === s).length;
    const doMes = (sid) => rc.data.filter((c) => c.setor_id === sid);
    const setores = rs.data.filter((s) => s.ativo || doMes(s.id).length);
    const sem = setores.filter((s) => s.ativo && !doMes(s.id).some((c) => c.status !== 'cancelada' && c.tipo_auditoria === 'Auditoria do Mês'));

    trocar(saida,
      h('div', { class: 'kpis' },
        kpiAdm('Programadas', ativos.length), kpiAdm('Realizadas', cont('Realizada')), kpiAdm('Pendentes', cont('Pendente') + cont('Em andamento')),
        kpiAdm('Atrasadas', cont('Atrasada')), kpiAdm('Cumprimento', ativos.length ? `${Math.round((cont('Realizada') / ativos.length) * 100)}%` : '—'),
        kpiAdm('Setores sem agenda', sem.length)),
      fechado ? h('p', { class: 'aviso-agenda' }, 'Este mês está fechado: o cronograma é só para consulta.') : h('div', { class: 'acoes inicio' },
        h('button', { class: 'botao botao-primario', disabled: !sem.length || !auditores.length, onclick: () => gerarCronograma(uid, comp, sem, auditores) },
          `Programar ${sem.length} setor(es) sem agenda`)),
      !auditores.length ? h('p', { class: 'erro' }, 'Nenhum auditor ativo autorizado nesta unidade (aba Auditores).') : null,
      tabela(['Setor', 'Classificação', 'Data', 'Auditor', 'Tipo', 'Situação', 'Nota final', ''], setores.flatMap((s) => {
        const ags = doMes(s.id);
        if (!ags.length) {
          return [h('tr', null, td('Setor', s.nome), td('Classificação', s.classificacao), td('Data', '—'), td('Auditor', '—'), td('Tipo', '—'),
            td('Situação', h('span', { class: 'etiqueta situacao-Nãoauditado' }, 'Sem agenda')), td('Nota final', '—'),
            td('', !fechado && s.ativo ? h('button', { class: 'botao botao-leve', onclick: () => formAgendamento(null, uid, comp, s, auditores) }, 'Agendar') : null))];
        }
        return ags.map((c) => h('tr', null, td('Setor', s.nome), td('Classificação', c.classificacao), td('Data', fmtData(c.data_programada) + (c.reagendamentos ? ` (reagendada ${c.reagendamentos}x)` : '')),
          td('Auditor', c.auditor), td('Tipo', c.tipo_auditoria),
          td('Situação', h('span', { class: `etiqueta situacao-${c.situacao.replace(/\s/g, '')}` }, c.situacao),
            c.data_realizacao ? h('div', { class: 'sutil' }, `em ${fmtData(c.data_realizacao)}`) : null),
          td('Nota final', c.nota_final !== null && c.nota_final !== undefined ? h('span', { class: `nota ${classeNota(c.nota_final)}` }, fmtNota(c.nota_final)) : '—'),
          td('', !fechado && !['Realizada', 'Cancelada'].includes(c.situacao)
            ? h('button', { class: 'botao botao-leve', onclick: () => formAgendamento(c, uid, comp, s, auditores) }, 'Alterar')
            : c.auditoria_id ? h('button', { class: 'botao botao-leve', onclick: () => mostrarDetalheAuditoria(c.auditoria_id) }, 'Ver') : null)));
      })));
  }
  filtro.addEventListener('change', desenhar);
  mes.addEventListener('change', desenhar);
  trocar(painel, h('section', { class: 'cartao' },
    h('h2', null, 'Cronograma de auditorias'),
    h('p', { class: 'sutil' }, 'Cada mês tem seu próprio cronograma: trocar o auditor de um mês não altera os anteriores. Auditorias feitas a partir do agendamento são vinculadas automaticamente.'),
    h('div', { class: 'linha-form' }, campo('Unidade', filtro), campo('Mês', mes)), saida));
  desenhar();
}

const kpiAdm = (r, v) => h('div', { class: 'kpi' }, h('div', { class: 'rotulo' }, r), h('div', { class: 'valor' }, String(v)));

function formAgendamento(c, uid, comp, setor, auditores) {
  const ultimo = new Date(Number(comp.slice(0, 4)), Number(comp.slice(5, 7)), 0).getDate();
  const data = h('input', { type: 'date', required: true, min: comp, max: `${comp.slice(0, 8)}${String(ultimo).padStart(2, '0')}`, value: c?.data_programada || comp });
  const auditor = h('select', { required: true }, auditores.map((a) => h('option', { value: a.id, selected: a.id === c?.auditor_id }, a.nome)));
  const tipo = h('select', { disabled: !!c }, tiposAuditoria.map((t) => h('option', { value: t, selected: t === (c?.tipo_auditoria || 'Auditoria do Mês') }, t)));
  const obs = h('textarea', { maxlength: '1000', rows: '2', value: c?.observacoes || '' });
  const fechar = abrirModal(c ? `Agendamento · ${setor.nome}` : `Agendar · ${setor.nome}`, h('div', null,
    h('form', {
      onsubmit: async (ev) => {
        ev.preventDefault();
        const reg = { data_programada: data.value, auditor_id: Number(auditor.value), observacoes: obs.value.trim() || null };
        const { error } = c ? await dados.de('cronograma').atualizar(reg).igual('id', c.id)
          : await dados.de('cronograma').inserir({ ...reg, unidade_id: uid, competencia: comp, setor_id: setor.id, tipo_auditoria: tipo.value });
        if (error) { aviso(/duplicate|unique/i.test(error.message) ? 'Este setor já tem esse tipo de auditoria agendado no mês.' : mensagemErro(error), 'erro', 7000); return; }
        aviso(c && c.data_programada !== data.value ? 'Auditoria reagendada.' : 'Agendamento salvo.', 'ok');
        fechar();
        abaCronograma(uid, comp);
      },
    }, h('div', { class: 'linha-form' }, campo('Data programada', data), campo('Auditor responsável', auditor), campo('Tipo de auditoria', tipo)),
    campo('Observações', obs),
    h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')),
    c ? h('button', {
      class: 'botao botao-perigo largo',
      onclick: async () => {
        const motivo = prompt('Motivo do cancelamento do agendamento:');
        if (!motivo) return;
        const { error } = await dados.de('cronograma').atualizar({ status: 'cancelada', observacoes: `${c.observacoes ? c.observacoes + ' | ' : ''}Cancelado: ${motivo}`.slice(0, 1000) }).igual('id', c.id);
        if (error) { aviso(mensagemErro(error), 'erro'); return; }
        aviso('Agendamento cancelado.', 'ok');
        fechar();
        abaCronograma(uid, comp);
      },
    }, 'Cancelar agendamento') : null));
}

async function gerarCronograma(uid, comp, setores, auditores) {
  // Sugere o auditor do mes anterior para cada setor (pode ser trocado depois)
  const ant = new Date(Number(comp.slice(0, 4)), Number(comp.slice(5, 7)) - 2, 1);
  const compAnt = `${ant.getFullYear()}-${String(ant.getMonth() + 1).padStart(2, '0')}-01`;
  const { data: anteriores } = await dados.de('cronograma').campos('setor_id, auditor_id').igual('unidade_id', uid).igual('competencia', compAnt).diferente('status', 'cancelada');
  const dia = h('input', { type: 'number', min: '1', max: '28', value: '10', required: true });
  const modo = h('select', null, h('option', { value: 'anterior' }, 'Repetir o auditor do mês anterior (quando houver)'), h('option', { value: 'padrao' }, 'Usar o auditor escolhido abaixo para todos'));
  const padrao = h('select', null, auditores.map((a) => h('option', { value: a.id }, a.nome)));
  const fechar = abrirModal(`Programar ${fmtCompetencia(comp)}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const data = `${comp.slice(0, 8)}${String(Math.min(28, Math.max(1, Number(dia.value)))).padStart(2, '0')}`;
      const linhas = setores.map((s) => {
        const prev = modo.value === 'anterior' ? (anteriores || []).find((x) => x.setor_id === s.id && auditores.some((a) => a.id === x.auditor_id)) : null;
        return { unidade_id: uid, competencia: comp, setor_id: s.id, data_programada: data, auditor_id: prev ? prev.auditor_id : Number(padrao.value), tipo_auditoria: 'Auditoria do Mês' };
      });
      const { error } = await dados.de('cronograma').inserir(linhas);
      if (error) { aviso(mensagemErro(error), 'erro', 8000); return; }
      aviso(`${linhas.length} auditoria(s) programada(s). Ajuste datas e auditores na lista, se precisar.`, 'ok', 7000);
      fechar();
      abaCronograma(uid, comp);
    },
  }, h('p', null, `Cria a Auditoria do Mês para ${setores.length} setor(es) sem agenda.`),
  h('div', { class: 'linha-form' }, campo('Dia programado', dia), campo('Auditor', modo), campo('Auditor padrão', padrao)),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Programar')));
}

// ---------------------------------------------------------------------
// FECHAMENTO DO MES (competencias)
// ---------------------------------------------------------------------
async function abaFechamento(unidadeInicial) {
  const gerenciaMesDe = (uid) => perfil.podeUnidade('competencias.editar', uid);
  const filtro = seletorUnidade(unidadeInicial);
  const saida = h('div');
  const lista = h('div');
  let mesAberto = null;
  async function desenhar() {
    const uid = Number(filtro.value);
    trocar(saida, carregando());
    if (mesAberto) listarAuditoriasDoMes(uid, mesAberto);
    const [rc, ro, rcr, rp] = await Promise.all([
      dados.de('competencias').campos('*').igual('unidade_id', uid).ordenar('competencia', { desc: true }).limite(24),
      dados.de('vw_penalizacao_ocorrencias').campos('competencia, setor, nota, nota_minima, areas_penalizadas').igual('unidade_id', uid),
      dados.de('vw_cronograma').campos('competencia, situacao').igual('unidade_id', uid).diferente('status', 'cancelada'),
      dados.de('vw_auditorias').campos('competencia, tipo_auditoria').igual('unidade_id', uid).igual('tipo_auditoria', 'Auditoria do Mês'),
    ]);
    if (rc.error) { trocar(saida, h('p', { class: 'erro' }, mensagemErro(rc.error))); return; }
    const comps = rc.data;
    if (!comps.some((c) => c.competencia === competenciaAtual())) comps.unshift({ competencia: competenciaAtual(), status: 'aberta', resultados_publicados: false, novo: true });
    trocar(saida, tabela(['Mês', 'Auditorias do Mês', 'Programadas / realizadas', 'Áreas abaixo da nota mínima', 'Situação', 'Painel público', ''],
      comps.map((c) => {
        const oc = (ro.data || []).filter((o) => o.competencia === c.competencia);
        const cr = (rcr.data || []).filter((x) => x.competencia === c.competencia);
        const feitas = (rp.data || []).filter((x) => x.competencia === c.competencia).length;
        return h('tr', null,
          td('Mês', fmtCompetencia(c.competencia)),
          td('Auditorias do Mês', h('button', { class: 'botao botao-leve', title: 'Ver as auditorias do mês', 'aria-label': `Ver as auditorias de ${fmtCompetencia(c.competencia)}`,
            onclick: () => { mesAberto = c.competencia; listarAuditoriasDoMes(uid, c.competencia); } }, `${feitas} · ver`)),
          td('Programadas / realizadas', `${cr.length} / ${cr.filter((x) => x.situacao === 'Realizada').length}`),
          td('Áreas abaixo da nota mínima', oc.length ? oc.map((o) => `${o.setor} (${fmtNota(o.nota)})`).join(', ') + ` → ${oc[0].areas_penalizadas} área(s) penalizada(s)` : 'Nenhuma'),
          td('Situação', h('span', { class: `etiqueta ${c.status === 'fechada' ? 'situacao-Realizada' : 'situacao-Pendente'}` }, c.status === 'fechada' ? `Fechado${c.fechada_em ? ' em ' + fmtData(c.fechada_em) : ''}` : 'Aberto')),
          td('Painel público', c.resultados_publicados ? 'Notas liberadas' : 'Só andamento'),
          td('', h('div', { class: 'acoes' },
            c.status !== 'fechada' && gerenciaMesDe(uid) ? h('button', { class: 'botao botao-primario', onclick: () => fecharMes(uid, c.competencia, oc) }, 'Fechar mês') : null,
            !gerenciaMesDe(uid) ? null : h('button', { class: 'botao botao-leve', onclick: async () => {
              const { error } = await dados.executar('publicar_resultados', { p_unidade: uid, p_competencia: c.competencia, p_publicar: !c.resultados_publicados });
              if (error) aviso(mensagemErro(error), 'erro'); else desenhar();
            } }, c.resultados_publicados ? 'Ocultar notas' : 'Liberar notas'),
            c.status === 'fechada' && perfil.podeUnidade('competencias.administrar', uid) ? h('button', { class: 'botao botao-leve', onclick: async () => {
              const motivo = prompt('Motivo da reabertura (fica registrado):');
              if (!motivo) return;
              const { error } = await dados.executar('reabrir_competencia', { p_unidade: uid, p_competencia: c.competencia, p_motivo: motivo });
              if (error) aviso(mensagemErro(error), 'erro'); else { aviso('Mês reaberto e recalculado.', 'ok'); desenhar(); }
            } }, 'Reabrir') : null)));
      })));
  }
  // Auditorias do mes: clicar abre o detalhe; "Corrigir respostas" para quem tem Alterar alternativas das respostas
  async function listarAuditoriasDoMes(uid, comp) {
    trocar(lista, carregando());
    const { data, error } = await dados.de('vw_auditorias')
      .campos('id, numero, setor, classificacao, tipo_auditoria, identificacao, auditor, data_auditoria, nota, penalizacao, nota_final, nota_registrada, nota_ajustada')
      .igual('unidade_id', uid).igual('competencia', comp).ordenar('data_auditoria', { desc: true }).ordenar('numero', { desc: true });
    if (error) { trocar(lista, h('p', { class: 'erro' }, mensagemErro(error))); return; }
    const corrige = perfil.podeUnidade('respostas.editar', uid);
    const abrir = (id) => mostrarDetalheAuditoria(id, { aoCorrigir: desenhar });
    trocar(lista, h('section', { class: 'cartao' },
      h('div', { class: 'filtros-topo' }, h('h3', null, `Auditorias de ${fmtCompetencia(comp)} · ${nomeUnidade(uid)} (${data.length})`),
        h('button', { class: 'botao botao-leve', onclick: () => { mesAberto = null; trocar(lista); } }, 'Fechar lista')),
      h('p', { class: 'sutil' }, `Clique numa auditoria para ver o detalhe${corrige ? ' e, se preciso, corrigir uma resposta (justificativa obrigatória; nota e penalizações recalculadas, também em mês fechado)' : ''}.`),
      data.length ? tabela(['Nº', 'Data', 'Setor', 'Origem', 'Auditor', 'Nota', 'Penalização', 'Nota final', ''],
        data.map((a) => h('tr', { class: 'clicavel', tabindex: '0', onclick: () => abrir(a.id), onkeydown: (e) => { if (e.key === 'Enter') abrir(a.id); } },
          td('Nº', String(a.numero)), td('Data', fmtData(a.data_auditoria)), td('Setor', a.setor),
          td('Origem', a.identificacao || a.tipo_auditoria), td('Auditor', a.auditor || '—'),
          td('Nota', a.nota_registrada !== null && Number(a.nota_registrada) !== Number(a.nota) ? h('span', { title: `Nota original no envio: ${fmtNota(a.nota_registrada)}` }, `${fmtNota(a.nota)} (corrigida)`) : fmtNota(a.nota)),
          td('Penalização', Number(a.penalizacao) ? `−${fmtNota(a.penalizacao)}` : '—'), td('Nota final', fmtNota(a.nota_final)),
          td('', h('div', { class: 'acoes' },
            h('button', { class: 'botao botao-leve', onclick: (e) => { e.stopPropagation(); abrir(a.id); } }, 'Abrir'))))))
        : h('p', { class: 'sutil' }, 'Nenhuma auditoria neste mês.')));
    lista.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }
  async function fecharMes(uid, comp, oc) {
    const publicar = h('input', { type: 'checkbox', checked: true });
    const fechar = abrirModal(`Fechar ${fmtCompetencia(comp)} · ${nomeUnidade(uid)}`, h('div', null,
      h('p', null, oc.length ? `Áreas abaixo da nota mínima: ${oc.map((o) => o.setor).join(', ')}. A penalização será congelada como está.` : 'Nenhuma área abaixo da nota mínima: nenhuma penalização.'),
      h('p', { class: 'sutil' }, 'Depois de fechado, nenhuma auditoria entra ou é cancelada neste mês, e mudanças de parâmetros não alteram as notas. Só o administrador geral reabre.'),
      h('div', { class: 'checks' }, h('label', null, publicar, 'Liberar as notas no painel público')),
      h('button', { class: 'botao botao-primario largo', onclick: async () => {
        const { error } = await dados.executar('fechar_competencia', { p_unidade: uid, p_competencia: comp, p_publicar: publicar.checked });
        if (error) { aviso(mensagemErro(error), 'erro'); return; }
        aviso('Mês fechado.', 'ok');
        fechar();
        desenhar();
      } }, 'Confirmar fechamento')));
  }
  filtro.addEventListener('change', () => { mesAberto = null; trocar(lista); desenhar(); });
  trocar(painel, h('section', { class: 'cartao' }, h('h2', null, 'Fechamento do mês'),
    h('p', { class: 'sutil' }, 'Enquanto o mês está aberto, a penalização coletiva é recalculada a cada auditoria. Ao fechar, notas e penalizações ficam congeladas. As notas só aparecem no painel público quando liberadas.'),
    campo('Unidade', filtro), saida), lista);
  desenhar();
}

// ---------------------------------------------------------------------
// PERGUNTAS
// ---------------------------------------------------------------------
async function abaPerguntas(checklistInicial) {
  const { data, error } = await dados.de('perguntas')
    .campos('id, checklist, checklist_nome, secao, ordem, texto, instrucao, versao, ativo').ordenar('ordem');
  if (error) throw error;
  const checklists = {};
  for (const p of data) checklists[p.checklist] = p.checklist_nome;
  const sel = h('select', null, Object.entries(checklists).sort((a, b) => a[1].localeCompare(b[1])).map(([k, v]) => h('option', { value: k }, v)));
  if (checklistInicial && checklists[checklistInicial]) sel.value = checklistInicial;
  const verInativas = h('input', { type: 'checkbox' });
  const lista = h('div');

  async function alternar(p, ativo) {
    const { error: e } = await dados.de('perguntas').atualizar({ ativo }).igual('id', p.id);
    if (e) aviso(mensagemErro(e), 'erro', 7000); else abaPerguntas(p.checklist);
  }
  function desenhar() {
    trocar(lista, tabela(['Nº', 'Seção', 'Pergunta', 'Versão', 'Situação', ''],
      data.filter((p) => p.checklist === sel.value && (verInativas.checked || p.ativo)).map((p) => h('tr', null,
        td('Nº', String(p.ordem)), td('Seção', p.secao),
        h('td', { class: 'texto-longo', 'data-rotulo': 'Pergunta' }, p.texto, p.instrucao ? h('div', { class: 'sutil' }, p.instrucao) : null),
        td('Versão', String(p.versao)), td('Situação', situacao(p.ativo, 'a')),
        td('', p.ativo ? h('div', { class: 'acoes' },
          h('button', { class: 'botao botao-leve', onclick: () => formPergunta(p, sel.value, checklists[sel.value]) }, 'Nova versão'),
          h('button', { class: 'botao botao-leve', onclick: () => alternar(p, false) }, 'Desativar'))
          : h('button', { class: 'botao botao-leve', onclick: () => alternar(p, true) }, 'Reativar'))))));
  }
  sel.addEventListener('change', desenhar);
  verInativas.addEventListener('change', desenhar);
  desenhar();
  trocar(painel, h('section', { class: 'cartao' },
    h('div', { class: 'filtros-topo' }, h('h2', null, 'Perguntas'),
      h('div', { class: 'acoes' },
        h('button', { class: 'botao', onclick: () => formPergunta(null, null, null) }, '+ Novo checklist'),
        h('button', { class: 'botao botao-primario', onclick: () => formPergunta(null, sel.value, checklists[sel.value]) }, '+ Nova pergunta'))),
    h('p', { class: 'sutil' }, 'Perguntas já respondidas não são editadas: "Nova versão" desativa a atual e cria outra no mesmo número. O histórico guarda o texto que o auditor viu.'),
    campo('Checklist', sel), h('div', { class: 'checks' }, h('label', null, verInativas, 'Mostrar inativas')), lista));
}

function formPergunta(p, checklist, checklistNome) {
  const novoChecklist = !checklist;
  const cod = h('input', { required: true, pattern: '[a-z0-9_]{2,40}', placeholder: 'ex: areas_externas' });
  const nomeCk = h('input', { required: true, maxlength: '80' });
  const secao = h('input', { required: true, maxlength: '80', value: p?.secao || '' });
  const ordem = h('input', { type: 'number', min: '1', max: '500', required: true, value: p?.ordem || '' });
  const texto = h('textarea', { required: true, maxlength: '600', rows: '4', value: p?.texto || '' });
  const instr = h('input', { maxlength: '300', value: p?.instrucao || '' });
  const fechar = abrirModal(p ? `Nova versão da pergunta ${p.ordem}` : novoChecklist ? 'Novo checklist' : `Nova pergunta · ${checklistNome}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const ck = novoChecklist ? cod.value.trim() : checklist;
      const reg = { checklist: ck, checklist_nome: novoChecklist ? nomeCk.value.trim() : checklistNome,
        secao: secao.value.trim(), ordem: Number(ordem.value), texto: texto.value.trim(), instrucao: instr.value.trim() || null,
        versao: p ? p.versao + 1 : 1 };
      if (p) {
        const d = await dados.de('perguntas').atualizar({ ativo: false }).igual('id', p.id);
        if (d.error) { aviso(mensagemErro(d.error), 'erro'); return; }
      }
      const { error } = await dados.de('perguntas').inserir(reg);
      if (error) {
        if (p) await dados.de('perguntas').atualizar({ ativo: true }).igual('id', p.id);
        aviso(mensagemErro(error), 'erro', 7000);
        return;
      }
      aviso('Pergunta salva.', 'ok');
      fechar();
      abaPerguntas(ck);
    },
  },
  novoChecklist ? h('div', { class: 'linha-form' }, campo('Código do checklist', cod), campo('Nome do checklist', nomeCk)) : null,
  h('div', { class: 'linha-form' }, campo('Seção', secao), campo('Número', ordem)),
  campo('Pergunta', texto), campo('Instrução para o auditor (opcional)', instr),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}

// ---------------------------------------------------------------------
// AUDITORIAS: consulta por numero e cancelamento
// ---------------------------------------------------------------------
async function abaAuditorias() {
  const numero = h('input', { type: 'number', min: '1', required: true, placeholder: 'Nº da auditoria' });
  const res = h('div');
  const form = h('form', {
    class: 'cartao',
    onsubmit: async (ev) => {
      ev.preventDefault();
      trocar(res, carregando());
      const { data, error } = await dados.de('auditorias')
        .campos('id, numero, data_auditoria, tipo_auditoria, responsavel, nota, penalizacao, nota_final, cancelada_em, cancelada_por, motivo_cancelamento, unidades(nome), setores(nome), auditores(nome), origem, colaborador_nome, unidade_id')
        .igual('numero', Number(numero.value)).talvezUm();
      if (error || !data) { trocar(res, h('p', { class: 'erro' }, error ? mensagemErro(error) : 'Auditoria não encontrada.')); return; }
      const motivo = h('textarea', { maxlength: '500', rows: '2', required: true, placeholder: 'Motivo do cancelamento' });
      trocar(res, h('div', { class: 'cartao' },
        h('dl', { class: 'dados' },
          h('dt', null, 'Nº'), h('dd', null, String(data.numero)),
          h('dt', null, 'Unidade / setor'), h('dd', null, `${data.unidades?.nome} / ${data.setores?.nome}`),
          h('dt', null, 'Data / tipo'), h('dd', null, `${fmtData(data.data_auditoria)} · ${data.tipo_auditoria}${data.origem === 'painel_publico' ? ' · Painel Público' : ''}`),
          h('dt', null, data.origem === 'painel_publico' ? 'Feita por' : 'Auditor'), h('dd', null, data.origem === 'painel_publico' ? (data.colaborador_nome || '—') : (data.auditores?.nome ?? '—')),
          h('dt', null, 'Nota final'), h('dd', null, `${fmtNota(data.nota_final)} (nota ${fmtNota(data.nota)} − ${fmtPontos(data.penalizacao)})`)),
        h('button', { class: 'botao', onclick: () => mostrarDetalheAuditoria(data.id) }, 'Ver detalhe e fotos'),
        data.cancelada_em
          ? h('p', { class: 'erro' }, `Cancelada em ${fmtData(data.cancelada_em)} por ${data.cancelada_por}: ${data.motivo_cancelamento}`)
          : h('form', {
            onsubmit: async (e2) => {
              e2.preventDefault();
              if (!confirm(`Cancelar a auditoria nº ${data.numero}? Ela sai dos painéis, mas fica registrada. Penalizações ligadas a ela são recalculadas.`)) return;
              const { error: e } = await dados.executar('cancelar_auditoria', { p_id: data.id, p_motivo: motivo.value });
              if (e) { aviso(mensagemErro(e), 'erro'); return; }
              aviso('Auditoria cancelada.', 'ok');
              form.requestSubmit();
            },
          }, h('h3', null, 'Cancelar auditoria'), motivo, h('button', { class: 'botao botao-perigo', type: 'submit' }, 'Cancelar auditoria'))));
    },
  }, h('h2', null, 'Buscar auditoria'), h('div', { class: 'linha-form' }, campo('Número', numero)),
  h('button', { class: 'botao botao-primario', type: 'submit' }, 'Buscar'));
  trocar(painel, form, res);
}

// ---------------------------------------------------------------------
// REGISTRO DE ACOES
// ---------------------------------------------------------------------
async function abaRegistro() {
  const [r, u] = await Promise.all([
    dados.de('registro_acoes').campos('id, usuario_id, acao, tabela, registro_id, detalhes, criado_em').ordenar('criado_em', { desc: true }).limite(300),
    dados.executar('admin_listar_usuarios'),
    carregarCatalogo(), carregarSetores(),
  ]);
  if (r.error) throw r.error;
  const nomes = Object.fromEntries((u.data || []).map((x) => [x.id, x.nome]));
  const ROTULOS = { unidades: 'Unidade', setores: 'Setor', areas_comuns: 'Área comum', auditores: 'Auditor', usuarios: 'Usuário',
    usuarios_unidades: 'Unidades do usuário', usuarios_permissoes: 'Permissões do usuário', perguntas: 'Pergunta', auditorias: 'Auditoria',
    areas_padrinho: 'Área padrinho', configuracao_premiacoes: 'Participação em premiação', historico_premiacoes: 'Premiação', sorteios_premiacao: 'Sorteio do troféu' };
  const nomePerm = (c) => catalogoPermissoes.find((p) => p.codigo === c)?.nome || c;
  const lista = (v) => (Array.isArray(v) ? v : []);
  const dif = (rot, antes, depois, fmt = (x) => x) => {
    const mais = lista(depois).filter((x) => !lista(antes).includes(x)).map(fmt);
    const menos = lista(antes).filter((x) => !lista(depois).includes(x)).map(fmt);
    return mais.length || menos.length ? `${rot}: ${[...mais.map((x) => '+' + x), ...menos.map((x) => '−' + x)].join(', ')}` : null;
  };
  const situ = (o) => (!o.ativo ? 'Inativo' : o.bloqueado ? 'Bloqueado' : 'Ativo');
  // O que mudou, em palavras (alteracoes de acesso)
  function oQueMudou(x) {
    const d = x.detalhes || {};
    if (x.acao === 'alterou acesso do usuário' && d.antes && d.depois) {
      const partes = [
        d.antes.tipo !== d.depois.tipo ? `Tipo: ${PAPEIS[d.antes.tipo] || d.antes.tipo} → ${PAPEIS[d.depois.tipo] || d.depois.tipo}` : null,
        situ(d.antes) !== situ(d.depois) ? `Situação: ${situ(d.antes)} → ${situ(d.depois)}` : null,
        dif('Unidades', d.antes.unidades, d.depois.unidades, nomeUnidade),
        dif('Permissões', lista(d.antes.permissoes).map(resumoPermissao), lista(d.depois.permissoes).map(resumoPermissao)),
        d.antes.setor_trabalho !== d.depois.setor_trabalho || d.antes.unidade_trabalho !== d.depois.unidade_trabalho
          ? `Trabalho: ${setoresTodos.find((x) => x.id === d.depois.setor_trabalho)?.nome || '—'} (${d.depois.unidade_trabalho ? nomeUnidade(d.depois.unidade_trabalho) : '—'})` : null,
      ].filter(Boolean);
      return `${d.usuario ? d.usuario + ' · ' : ''}${partes.join(' · ') || 'sem mudança'}`;
    }
    if (x.tabela === 'usuarios_permissoes' && d.permissao) {
      return `${x.acao === 'excluiu' ? 'Retirou' : 'Concedeu'}: ${nomePerm(d.permissao)}${d.nivel ? ` (${nomeNivel(d.nivel)}${d.ativa === false ? ', suspensa' : ''})` : ''}`;
    }
    if (x.tabela === 'usuarios_permissoes' && (d.nivel || d.ativa !== undefined)) {
      return `Permissão alterada:${d.nivel ? ` tipo ${nomeNivel(d.nivel)}` : ''}${d.ativa !== undefined ? ` · ${d.ativa ? 'ativa' : 'suspensa'}` : ''}`;
    }
    if (x.tabela === 'usuarios_unidades' && d.unidade_id) return `${x.acao === 'excluiu' ? 'Retirou' : 'Liberou'}: ${nomeUnidade(Number(d.unidade_id))}`;
    if (x.acao === 'alterou' && d && typeof d === 'object') {
      const campos = Object.keys(d).filter((k) => !['atualizado_em'].includes(k));
      return campos.length ? `Campos: ${campos.join(', ')}` : '';
    }
    return '';
  }
  trocar(painel, h('section', { class: 'cartao' }, h('h2', null, 'Últimas 300 ações'),
    h('p', { class: 'sutil' }, 'Entradas no sistema, auditorias registradas e canceladas, toda inclusão ou alteração de cadastro e toda alteração de acesso (tipo, situação, unidades e permissões). Este registro não pode ser alterado.'),
    tabela(['Data', 'Quem', 'Ação', 'Cadastro', 'Registro', 'O que mudou'], r.data.map((x) => h('tr', null,
      td('Data', fmtData(x.criado_em)), td('Quem', nomes[x.usuario_id] || (x.usuario_id ? '—' : 'Sistema')),
      td('Ação', x.acao), td('Cadastro', ROTULOS[x.tabela] || x.tabela || '—'),
      td('Registro', (String(x.tabela || '').startsWith('usuarios') && nomes[x.registro_id]) || x.registro_id || '—'),
      td('O que mudou', oQueMudou(x) || '—'))))));
}

// ---------------------------------------------------------------------
// Backups (somente administrador geral): situacao, agenda, historico
// O backup roda fora do app (robo agendado); aqui se consulta e configura.
// ---------------------------------------------------------------------
const fmtBytes = (n) => {
  if (n === null || n === undefined) return '—';
  const u = ['B', 'KB', 'MB', 'GB', 'TB']; let i = 0; let v = Number(n);
  while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
  return `${v.toLocaleString('pt-BR', { maximumFractionDigits: i ? 1 : 0 })} ${u[i]}`;
};
const ROTULO_TIPO_BACKUP = { banco_dump: 'Banco (.dump)', banco_sql: 'Estrutura (.sql)', imagens_zip: 'Fotografias (.zip)', identidades: 'Identidades (.csv)', teste_restauracao: 'Teste de restauração' };
const ROTULO_STATUS_BACKUP = { concluido: 'Concluído', falhou: 'Falhou', em_andamento: 'Em andamento' };

async function abaBackups() {
  const [rs, rh] = await Promise.all([
    dados.de('vw_backup_situacao').campos('*').talvezUm(),
    dados.de('historico_backups').campos('id, execucao_id, executado_em, concluido_em, tipo, origem_execucao, provedor_origem, ambiente, competencia, versao_app, nome_arquivo, caminho, tamanho_bytes, sha256, status, resultado_validacao, mensagem_erro, tentativa')
      .ordenar('executado_em', { desc: true }).ordenar('id').limite(500),
  ]);
  if (rs.error) throw rs.error;
  if (rh.error) throw rh.error;
  const s = rs.data || {};
  const hist = rh.data || [];
  const ultimoTeste = hist.find((x) => x.tipo === 'teste_restauracao');

  const situacao = s.status_ultima_execucao === 'falhou' ? ['negativo', 'Último backup FALHOU']
    : s.atrasado ? ['negativo', 'Backup do mês ATRASADO']
      : !s.ativo ? ['alerta', 'Backup automático DESATIVADO']
        : s.concluido_no_mes ? ['positivo', 'Backup do mês concluído'] : ['neutro', 'Aguardando a data programada'];

  // ---- configuracao
  const ativo = h('input', { type: 'checkbox', checked: s.ativo });
  const dia = h('input', { type: 'number', min: '1', max: '28', value: s.dia_do_mes ?? 1, required: true, inputmode: 'numeric' });
  const hora = h('input', { type: 'number', min: '0', max: '23', value: s.hora ?? 3, required: true, inputmode: 'numeric' });
  const tent = h('input', { type: 'number', min: '1', max: '10', value: s.max_tentativas ?? 3, required: true, inputmode: 'numeric' });
  const resp = h('input', { type: 'text', maxlength: '500', value: s.responsaveis || '', placeholder: 'ex.: TI - ti@hennings.com.br' });
  const destino = h('input', { type: 'text', maxlength: '300', value: s.destino_descricao || '', placeholder: 'ex.: \\\\servidor\\backups\\5s' });

  // ---- historico com filtro
  const filtro = h('select', { 'aria-label': 'Filtrar histórico' },
    h('option', { value: '' }, 'Todos'), h('option', { value: 'concluido' }, 'Concluídos'), h('option', { value: 'falhou' }, 'Com falha'),
    h('option', { value: 'em_andamento' }, 'Em andamento'));
  const corpoHist = h('div');
  const desenharHist = () => {
    const linhas = hist.filter((x) => !filtro.value || x.status === filtro.value);
    trocar(corpoHist, linhas.length ? tabela(['Data', 'Tipo', 'Arquivo e local', 'Tamanho', 'Situação', 'Detalhes'], linhas.map((x) => h('tr', null,
      td('Data', fmtData(x.executado_em)),
      td('Tipo', `${ROTULO_TIPO_BACKUP[x.tipo] || x.tipo}${x.origem_execucao === 'manual' ? ' · manual' : ''}`),
      td('Arquivo e local', h('div', { class: 'arquivo-backup' }, x.nome_arquivo || '—'), x.caminho ? h('div', { class: 'caminho-backup', title: x.caminho }, x.caminho) : null),
      td('Tamanho', fmtBytes(x.tamanho_bytes)),
      td('Situação', h('span', { class: `etiqueta situacao-${x.status === 'concluido' ? 'Realizada' : x.status === 'falhou' ? 'Atrasada' : 'Emandamento'}` }, ROTULO_STATUS_BACKUP[x.status] || x.status)),
      td('Detalhes', x.mensagem_erro || x.resultado_validacao
        ? h('details', { class: 'detalhe-backup' }, h('summary', null, x.mensagem_erro ? 'Ver erro' : 'Ver validação'), h('p', null, x.mensagem_erro || x.resultado_validacao))
        : '—')))) : h('p', { class: 'vazio' }, 'Nenhum registro com este filtro.'));
  };
  filtro.addEventListener('change', desenharHist);
  desenharHist();

  trocar(painel,
    h('section', { class: 'cartao' },
      h('h2', null, 'Backup automático mensal'),
      h('p', { class: `aviso-backup ${situacao[0]}` }, situacao[1]),
      s.erro_ultima_execucao && s.status_ultima_execucao === 'falhou' ? h('p', { class: 'erro' }, `Erro: ${s.erro_ultima_execucao}`) : null,
      h('div', { class: 'kpis' },
        kpiAdm('Último backup concluído', s.ultimo_concluido ? fmtData(s.ultimo_concluido) : 'nenhum'),
        kpiAdm('Próximo backup', s.proximo_backup ? fmtData(s.proximo_backup) : '—'),
        kpiAdm('Falhas neste mês', s.falhas_no_mes ?? 0),
        kpiAdm('Último teste de restauração', ultimoTeste ? `${ROTULO_STATUS_BACKUP[ultimoTeste.status]} · ${fmtData(ultimoTeste.executado_em)}` : 'nenhum')),
      ultimoTeste?.resultado_validacao ? h('p', { class: 'sutil' }, `Restauração testada em ambiente separado: ${ultimoTeste.resultado_validacao}`) : null,
      s.solicitado_em ? h('p', { class: 'aviso-agenda' }, `Execução manual pedida em ${fmtData(s.solicitado_em)}: o robô de backup atende na próxima verificação (até 1 hora).`) : null,
      h('div', { class: 'acoes' },
        h('button', {
          class: 'botao botao-primario',
          onclick: async () => {
            if (!confirm('Pedir a execução de um backup completo agora? O robô atende na próxima verificação (até 1 hora).')) return;
            const { error } = await dados.executar('solicitar_backup');
            if (error) { aviso(mensagemErro(error), 'erro'); return; }
            aviso('Backup solicitado.', 'ok'); abaBackups();
          },
        }, s.status_ultima_execucao === 'falhou' ? 'Tentar de novo agora' : 'Executar backup agora'))),
    h('section', { class: 'cartao' },
      h('h2', null, 'Agendamento'),
      h('p', { class: 'sutil' }, 'Padrão: dia 1 de cada mês às 03h (horário de Brasília). Cada backup gera o banco completo (.dump), a estrutura (.sql) e as fotografias (.zip), confere os arquivos, testa a restauração num servidor separado e envia para o destino externo.'),
      h('form', {
        class: 'form-grade',
        onsubmit: async (ev) => {
          ev.preventDefault();
          const { error } = await dados.executar('salvar_configuracao_backup', {
            p_ativo: ativo.checked, p_dia: Number(dia.value), p_hora: Number(hora.value), p_max_tentativas: Number(tent.value),
            p_responsaveis: resp.value, p_destino: destino.value,
          });
          if (error) { aviso(mensagemErro(error), 'erro'); return; }
          aviso('Agendamento salvo.', 'ok'); abaBackups();
        },
      },
      h('label', { class: 'check' }, ativo, 'Backup automático ativo'),
      h('label', null, 'Dia do mês (1 a 28)', dia),
      h('label', null, 'Hora (0 a 23)', hora),
      h('label', null, 'Tentativas automáticas por mês', tent),
      h('label', null, 'Responsáveis técnicos (avisos)', resp),
      h('label', null, 'Onde os arquivos ficam', destino),
      h('button', { class: 'botao botao-primario', type: 'submit' }, 'Salvar agendamento'))),
    h('section', { class: 'cartao' },
      h('div', { class: 'linha-titulo' }, h('h2', null, 'Histórico de backups'), filtro),
      corpoHist));
}

// ---------------------------------------------------------------------
// AREAS PADRINHO (cadastro por unidade; auditores consultam as ativas)
// ---------------------------------------------------------------------
async function abaPadrinho(unidadeInicial) {
  const filtro = seletorUnidade(unidadeInicial);
  const busca = h('input', { type: 'search', placeholder: 'Pesquisar pelo nome...', 'aria-label': 'Pesquisar área padrinho' });
  const lista = h('div');
  let registros = [];
  let setores = [];
  async function carregar() {
    const uid = Number(filtro.value);
    const [r, s] = await Promise.all([
      dados.de('vw_areas_padrinho').campos('*').igual('unidade_id', uid).ordenar('nome'),
      dados.de('setores').campos('id, nome, classificacao, ativo').igual('unidade_id', uid).ordenar('nome'),
    ]);
    if (r.error || s.error) { trocar(lista, h('p', { class: 'erro' }, mensagemErro(r.error || s.error))); return; }
    registros = r.data; setores = s.data;
    desenhar();
  }
  const norm = (t) => String(t || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  function desenhar() {
    const l = registros.filter((x) => norm(x.nome).includes(norm(busca.value)));
    trocar(lista, tabela(['Área padrinho', 'Setor correspondente', 'Descrição', 'Responsável', 'Situação', 'Cadastro', 'Última atualização', ''], l.map((x) => h('tr', null,
      td('Área padrinho', h('strong', null, x.nome)), td('Setor correspondente', x.setor || '—'), td('Descrição', x.descricao || '—'), td('Responsável', x.responsavel || '—'),
      td('Situação', situacao(x.ativo, 'a')), td('Cadastro', fmtData(x.criado_em)), td('Última atualização', fmtData(x.atualizado_em)),
      td('', h('div', { class: 'acoes-linha' },
        h('button', { class: 'botao botao-leve', onclick: () => formPadrinho(x, Number(filtro.value), setores, carregar) }, 'Editar'),
        h('button', { class: 'botao botao-leve', onclick: () => historicoRegistro('areas_padrinho', x.id, x.nome) }, 'Histórico')))))));
  }
  filtro.addEventListener('change', carregar);
  busca.addEventListener('input', desenhar);
  trocar(painel, h('section', { class: 'cartao' },
    h('div', { class: 'filtros-topo' }, h('h2', null, 'Áreas padrinho'),
      h('button', { class: 'botao botao-primario', onclick: () => formPadrinho(null, Number(filtro.value), setores, carregar) }, '+ Nova área padrinho')),
    h('p', { class: 'sutil' }, 'Cadastro independente por unidade. Os auditores consultam as áreas ativas das suas unidades na tela Auditar. Toda alteração fica no Registro de ações.'),
    h('div', { class: 'linha-form' }, campo('Unidade', filtro), campo('Pesquisar', busca)), lista));
  carregar();
}

function formPadrinho(x, uid, setores, depois) {
  const nome = h('input', { type: 'text', required: true, minlength: '2', maxlength: '120', value: x?.nome || '' });
  const setor = h('select', null, h('option', { value: '' }, '— Sem setor correspondente —'),
    setores.filter((s) => s.ativo || s.id === x?.setor_id).map((s) => h('option', { value: s.id, selected: s.id === x?.setor_id }, `${s.nome} · ${s.classificacao}`)));
  const desc = h('textarea', { rows: '3', maxlength: '1000' }, x?.descricao || '');
  const resp = h('input', { type: 'text', maxlength: '120', value: x?.responsavel || '' });
  const ativo = h('input', { type: 'checkbox', checked: x ? x.ativo : true });
  const fechar = abrirModal(x ? `Editar · ${x.nome}` : `Nova área padrinho · ${nomeUnidade(uid)}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const reg = { nome: nome.value, setor_id: setor.value ? Number(setor.value) : null, descricao: desc.value || null, responsavel: resp.value || null, ativo: ativo.checked };
      const { error } = x ? await dados.de('areas_padrinho').atualizar(reg).igual('id', x.id) : await dados.de('areas_padrinho').inserir({ ...reg, unidade_id: uid });
      if (error) { aviso(/duplicate|unique/i.test(error.message || '') ? 'Já existe uma área padrinho com este nome nesta unidade.' : mensagemErro(error), 'erro', 7000); return; }
      aviso('Área padrinho salva.', 'ok');
      fechar();
      depois();
    },
  }, campo('Nome da área padrinho', nome), campo('Setor correspondente (opcional)', setor), campo('Descrição', desc), campo('Responsável (opcional)', resp),
  h('div', { class: 'checks' }, h('label', null, ativo, 'Ativa (aparece para os auditores)')),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}

// Historico de alteracoes de um cadastro (Registro de acoes)
async function historicoRegistro(tabelaNome, id, titulo) {
  const corpo = h('div', null, carregando());
  abrirModal(`Histórico · ${titulo}`, corpo);
  const [r, u] = await Promise.all([
    dados.de('registro_acoes').campos('acao, usuario_id, detalhes, criado_em').igual('tabela', tabelaNome).igual('registro_id', String(id)).ordenar('criado_em', { desc: true }).limite(100),
    dados.executar('admin_listar_usuarios'),
  ]);
  if (r.error) { trocar(corpo, h('p', { class: 'erro' }, mensagemErro(r.error))); return; }
  const nomes = Object.fromEntries((u.data || []).map((x) => [x.id, x.nome]));
  const OCULTOS = ['id', 'criado_em', 'atualizado_em', 'criado_por'];
  trocar(corpo, r.data.length ? h('ul', { class: 'lista-historico' }, r.data.map((x) => h('li', null,
    h('strong', null, `${fmtData(x.criado_em)} · ${x.acao}`), ` por ${nomes[x.usuario_id] || 'Sistema'}`,
    x.detalhes ? h('div', { class: 'sutil' }, Object.entries(x.detalhes).filter(([k]) => !OCULTOS.includes(k)).map(([k, v]) => `${k}: ${v === null ? '—' : v}`).join(' · ')) : null)))
    : h('p', { class: 'vazio' }, 'Nenhuma alteração registrada.'));
}

// ---------------------------------------------------------------------
// PREMIACOES: setores participantes de cada modalidade, por unidade
// ---------------------------------------------------------------------
async function abaPremiacoes(unidadeInicial) {
  const filtro = seletorUnidade(unidadeInicial);
  const lista = h('div');
  let modalidades = []; let setores = [];
  async function carregar() {
    const uid = Number(filtro.value);
    const [m, s, c] = await Promise.all([
      dados.de('modalidades_premiacao').campos('*').ordenar('ordem'),
      dados.de('setores').campos('id, nome, classificacao, checklist, ativo').igual('unidade_id', uid).ordenar('nome'),
      dados.de('vw_configuracao_premiacoes').campos('*').igual('unidade_id', uid).ordenar('setor'),
    ]);
    for (const r of [m, s, c]) if (r.error) { trocar(lista, h('p', { class: 'erro' }, mensagemErro(r.error))); return; }
    modalidades = m.data; setores = s.data;
    const vigencia = (x) => `${fmtCompetencia(x.vigencia_inicio)} → ${x.vigencia_fim ? fmtCompetencia(x.vigencia_fim) : 'atual'}`;
    trocar(lista, modalidades.map((mo) => {
      const l = c.data.filter((x) => x.modalidade === mo.codigo);
      return h('section', { class: 'cartao' },
        h('div', { class: 'filtros-topo' }, h('div', null, h('h3', null, mo.nome),
          h('p', { class: 'sutil' }, `${mo.periodicidade === 'mensal' ? 'Mensal' : 'Trimestral'} · ${mo.tipo_premio === 'trofeu' ? 'premiação não financeira' : mo.valor_padrao === null ? 'valor parametrizável' : fmtMoeda(mo.valor_padrao)} · ${l.filter((x) => x.vigente).length} participante(s) vigente(s)`)),
        h('div', { class: 'acoes' },
          h('button', { class: 'botao', onclick: () => incluirVarios(mo, uid, setores, l, carregar) }, 'Incluir setores'),
          h('button', { class: 'botao botao-leve', onclick: () => formParticipacao(null, mo, uid, setores, carregar) }, '+ Um setor'))),
        h('p', { class: 'sutil' }, mo.descricao),
        tabela(['Setor', 'Classificação', mo.tipo_premio === 'trofeu' ? null : 'Valor', mo.rotulo_nota_minima, mo.rotulo_nota_exigida,
          mo.codigo === 'administrativa_trimestral' ? 'Autoauditorias mensais' : null, 'Vigência', 'Situação', ''].filter(Boolean),
        l.map((x) => h('tr', null, td('Setor', h('strong', null, x.setor)), td('Classificação', x.classificacao_atual),
          mo.tipo_premio === 'trofeu' ? null : td('Valor', x.valor === null ? 'A definir' : fmtMoeda(x.valor)),
          mo.rotulo_nota_minima ? td(mo.rotulo_nota_minima, fmtNota(x.nota_minima)) : null,
          mo.rotulo_nota_exigida ? td(mo.rotulo_nota_exigida, x.nota_exigida === null ? 'A definir' : fmtNota(x.nota_exigida)) : null,
          mo.codigo === 'administrativa_trimestral' ? td('Autoauditorias mensais', x.exige_autoauditorias ? 'Exigidas' : 'Não exigidas') : null,
          td('Vigência', vigencia(x)), td('Situação', x.ativo ? (x.vigente ? situacao(true, 'a') : h('span', { class: 'etiqueta inativo' }, 'Fora da vigência')) : situacao(false, 'a')),
          td('', h('div', { class: 'acoes-linha' },
            h('button', { class: 'botao botao-leve', onclick: () => formParticipacao(x, mo, uid, setores, carregar) }, 'Editar'),
            h('button', { class: 'botao botao-leve', onclick: () => historicoRegistro('configuracao_premiacoes', x.id, `${x.setor} · ${mo.nome}`) }, 'Histórico')))))));
    }));
  }
  filtro.addEventListener('change', carregar);
  trocar(painel, h('section', { class: 'cartao' },
    h('div', { class: 'filtros-topo' }, h('h2', null, 'Premiações · setores participantes'), h('a', { class: 'botao botao-leve', href: 'premiacoes.html' }, 'Abrir painel de premiações')),
    h('p', { class: 'sutil' }, 'Escolha livremente quais setores participam de cada modalidade, por unidade. Mudanças valem para os períodos abertos; meses e trimestres já fechados e premiações validadas não mudam. Para retirar um setor a partir de um mês, preencha "Participa até".'),
    campo('Unidade', filtro)), lista);
  carregar();
}

function incluirVarios(mo, uid, setores, atuais, depois) {
  const ja = new Set(atuais.filter((x) => x.ativo && !x.vigencia_fim).map((x) => x.setor_id));
  const classif = h('select', null, h('option', { value: '' }, 'Todas'), [...new Set(setores.map((s) => s.classificacao))].map((c) => h('option', { value: c }, c)));
  const caixas = h('div', { class: 'checks coluna' });
  const inicio = h('input', { type: 'month', required: true, value: competenciaAtual().slice(0, 7) });
  const desenhar = () => trocar(caixas, setores.filter((s) => s.ativo && !ja.has(s.id) && (!classif.value || s.classificacao === classif.value))
    .map((s) => h('label', null, h('input', { type: 'checkbox', value: s.id }), `${s.nome} · ${s.classificacao}`)));
  classif.addEventListener('change', desenhar);
  desenhar();
  const fechar = abrirModal(`Incluir setores · ${mo.nome}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const ids = [...caixas.querySelectorAll('input:checked')].map((c) => Number(c.value));
      if (!ids.length) { aviso('Marque ao menos um setor.', 'alerta'); return; }
      const { error } = await dados.de('configuracao_premiacoes').inserir(ids.map((id) => ({ unidade_id: uid, setor_id: id, modalidade: mo.codigo, vigencia_inicio: `${inicio.value}-01` })));
      if (error) { aviso(mensagemErro(error), 'erro', 7000); return; }
      aviso(`${ids.length} setor(es) incluído(s).`, 'ok');
      fechar(); depois();
    },
  }, h('div', { class: 'linha-form' }, campo('Classificação', classif), campo('Participa a partir de', inicio)),
  h('div', { class: 'acoes' }, h('button', { class: 'botao botao-leve', type: 'button', onclick: () => { for (const c of caixas.querySelectorAll('input')) c.checked = true; } }, 'Marcar todos'),
    h('button', { class: 'botao botao-leve', type: 'button', onclick: () => { for (const c of caixas.querySelectorAll('input')) c.checked = false; } }, 'Desmarcar')),
  caixas,
  h('p', { class: 'sutil' }, mo.periodicidade === 'trimestral' ? 'Modalidade trimestral: a participação começa no primeiro mês do trimestre escolhido.' : 'Valores e notas usam o padrão da modalidade; ajuste depois em Editar, se precisar.'),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Incluir')));
}

function formParticipacao(x, mo, uid, setores, depois) {
  const setor = h('select', { required: true, disabled: !!x }, setores.filter((s) => s.ativo || s.id === x?.setor_id).map((s) => h('option', { value: s.id, selected: s.id === x?.setor_id }, `${s.nome} · ${s.classificacao}`)));
  const valor = h('input', { type: 'number', min: '0', step: '0.01', value: x ? x.valor ?? '' : mo.valor_padrao ?? '', placeholder: 'A definir' });
  const minima = h('input', { type: 'number', min: '0', max: '10', step: '0.001', value: x ? x.nota_minima ?? '' : mo.nota_minima_padrao ?? '' });
  const exigida = h('input', { type: 'number', min: '0', max: '10', step: '0.001', value: x ? x.nota_exigida ?? '' : mo.nota_exigida_padrao ?? '', placeholder: 'A definir' });
  const auto = h('input', { type: 'checkbox', checked: x ? x.exige_autoauditorias : mo.exige_autoauditorias_padrao });
  const inicio = h('input', { type: 'month', required: true, value: (x?.vigencia_inicio || competenciaAtual()).slice(0, 7) });
  const fim = h('input', { type: 'month', value: x?.vigencia_fim ? x.vigencia_fim.slice(0, 7) : '' });
  const ativo = h('input', { type: 'checkbox', checked: x ? x.ativo : true });
  const mod = h('select', { disabled: !x }, h('option', { value: mo.codigo }, mo.nome));
  const num = (i) => (i.value === '' ? null : Number(i.value));
  const fechar = abrirModal(x ? `Editar participação · ${x.setor}` : `Novo participante · ${mo.nome}`, h('form', {
    onsubmit: async (ev) => {
      ev.preventDefault();
      const reg = { valor: mo.tipo_premio === 'trofeu' ? null : num(valor), nota_minima: mo.rotulo_nota_minima ? num(minima) : null, nota_exigida: mo.rotulo_nota_exigida ? num(exigida) : null,
        exige_autoauditorias: mo.codigo === 'administrativa_trimestral' ? auto.checked : false, vigencia_inicio: `${inicio.value}-01`, vigencia_fim: fim.value ? `${fim.value}-01` : null, ativo: ativo.checked };
      const { error } = x ? await dados.de('configuracao_premiacoes').atualizar(reg).igual('id', x.id)
        : await dados.de('configuracao_premiacoes').inserir({ ...reg, unidade_id: uid, setor_id: Number(setor.value), modalidade: mo.codigo });
      if (error) { aviso(/duplicate|unique/i.test(error.message || '') ? 'Este setor já participa desta modalidade.' : mensagemErro(error), 'erro', 7000); return; }
      aviso('Participação salva. Os períodos abertos serão recalculados na próxima apuração.', 'ok');
      fechar(); depois();
    },
  }, campo('Setor', setor), x ? campo('Modalidade', mod) : null,
  h('div', { class: 'linha-form' },
    mo.tipo_premio === 'trofeu' ? null : campo('Valor (R$)', valor),
    mo.rotulo_nota_minima ? campo(mo.rotulo_nota_minima, minima) : null,
    mo.rotulo_nota_exigida ? campo(mo.rotulo_nota_exigida, exigida) : null,
    campo('Participa a partir de', inicio), campo('Participa até (opcional)', fim)),
  h('div', { class: 'checks' },
    mo.codigo === 'administrativa_trimestral' ? h('label', null, auto, 'Exigir as autoauditorias mensais (Auto Auditoria em cada mês do trimestre)') : null,
    h('label', null, ativo, 'Participação ativa')),
  mo.codigo === 'suporte_trimestral' ? h('p', { class: 'sutil' }, 'Regra das áreas de suporte a confirmar: enquanto a nota exigida estiver em branco, a apuração fica "Aguardando avaliação".') : null,
  h('p', { class: 'sutil' }, 'Para trocar a modalidade de um setor, preencha "Participa até" aqui e inclua o setor na outra modalidade. O histórico é preservado.'),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar')));
}

// ---------------------------------------------------------------------
// VERSOES: versao do app publicado x versao do banco + historico
// ---------------------------------------------------------------------
async function abaVersoes() {
  const [v, b] = await Promise.all([
    dados.de('versoes_sistema').campos('*').ordenar('lancada_em', { desc: true }).ordenar('versao', { desc: true }),
    dados.executar('versao_banco'),
  ]);
  if (v.error) throw v.error;
  const banco = b.data;
  const ok = banco === CONFIG.VERSAO;
  const ambiente = { producao: 'Produção', homologacao: 'Homologação', local: 'Local (desenvolvimento)' }[CONFIG.AMBIENTE] || CONFIG.AMBIENTE;
  trocar(painel,
    h('section', { class: 'cartao' }, h('h2', null, 'Controle de versões'),
      h('div', { class: 'kpis' },
        h('div', { class: 'kpi' }, h('div', { class: 'rotulo' }, 'Versão do aplicativo'), h('div', { class: 'valor' }, CONFIG.VERSAO)),
        h('div', { class: 'kpi' }, h('div', { class: 'rotulo' }, 'Versão do banco de dados'), h('div', { class: 'valor' }, banco || '—')),
        h('div', { class: 'kpi' }, h('div', { class: 'rotulo' }, 'Ambiente'), h('div', { class: 'valor texto' }, ambiente)),
        h('div', { class: 'kpi' }, h('div', { class: 'rotulo' }, 'Código publicado'), h('div', { class: 'valor' }, CONFIG.COMMIT || '—'))),
      h('p', { class: ok ? 'aviso-backup positivo' : 'aviso-backup negativo' }, ok
        ? 'Aplicativo e banco de dados estão na mesma versão.'
        : `Atenção: o aplicativo está na versão ${CONFIG.VERSAO} e o banco na ${banco || 'desconhecida'}. Aplique as migrations pendentes antes de usar as funções novas.`),
      h('p', { class: 'sutil' }, CONFIG.BUILD ? `Publicado em ${new Date(CONFIG.BUILD).toLocaleString('pt-BR')}.` : 'Rodando sem build (desenvolvimento).',
        ' O código fica no GitHub (cada versão estável tem uma tag) e o histórico completo das mudanças está no arquivo CHANGELOG.md do projeto.')),
    h('section', { class: 'cartao' }, h('h2', null, 'Histórico de versões'),
      tabela(['Versão', 'Data', 'O que mudou', 'Migration do banco', 'Aplicada neste ambiente'], v.data.map((x) => h('tr', { class: x.versao === banco ? 'destaque' : null },
        td('Versão', h('strong', null, x.versao)), td('Data', fmtData(x.lancada_em)), h('td', { class: 'texto-longo', 'data-rotulo': 'O que mudou' }, x.descricao),
        td('Migration do banco', x.migration || '—'), td('Aplicada neste ambiente', fmtData(x.registrada_em)))))));
}

// ---------------------------------------------------------------------
// COMPARTILHAMENTO DO APLICATIVO (so o Administrador Mestre)
// O link e so o endereco: quem o abre continua passando pelo login e pelas permissoes.
// ---------------------------------------------------------------------
async function copiarTexto(texto) {
  try {
    if (navigator.clipboard && window.isSecureContext) { await navigator.clipboard.writeText(texto); return true; }
  } catch { /* tenta o modo antigo abaixo */ }
  const area = h('textarea', { readonly: true, style: 'position:fixed;top:-1000px;opacity:0' });
  area.value = texto; document.body.append(area); area.focus(); area.setSelectionRange(0, texto.length);
  let ok = false;
  try { ok = document.execCommand('copy'); } catch { ok = false; }
  area.remove();
  return ok;
}

async function abaCompartilhamento() {
  const { data, error } = await dados.executar('link_aplicativo');
  if (error) throw error;
  let atual = (Array.isArray(data) ? data[0] : data) || null;
  const mostrarAtual = h('div');
  const campo = h('input', { type: 'url', inputmode: 'url', maxlength: '500', autocomplete: 'off', 'aria-label': 'Endereço (URL) do aplicativo',
    placeholder: 'https://endereço-do-aplicativo' });
  const desenharAtual = () => {
    trocar(mostrarAtual, atual?.url_app
      ? h('div', null,
        h('p', { class: 'link-atual' }, h('a', { href: atual.url_app, target: '_blank', rel: 'noopener' }, atual.url_app)),
        h('p', { class: 'sutil' }, `Salvo em ${new Date(atual.atualizado_em).toLocaleString('pt-BR')}${atual.atualizado_por ? ` por ${atual.atualizado_por}` : ''}.`))
      : h('p', { class: 'aviso-backup negativo' }, 'Nenhum link cadastrado. Informe o endereço oficial do aplicativo e clique em Salvar link.'));
  };
  const semLink = () => { aviso('Nenhum link cadastrado. Salve o endereço antes de copiar ou compartilhar.', 'alerta', 6000); return !atual?.url_app; };
  const salvar = async (ev) => {
    ev.preventDefault();
    const url = campo.value.trim();
    if (!url) { aviso('Informe o endereço do aplicativo.', 'alerta'); campo.focus(); return; }
    let valido = false;
    try { const u = new URL(url); valido = (u.protocol === 'https:' || u.protocol === 'http:') && Boolean(u.hostname) && !/\s/.test(url); } catch { valido = false; }
    if (!valido) { aviso('Endereço inválido. Use o endereço completo, começando com https://', 'alerta', 6000); campo.focus(); return; }
    const b = ev.submitter; if (b) b.disabled = true;
    const r = await dados.executar('salvar_link_aplicativo', { p_url: url });
    if (b) b.disabled = false;
    if (r.error) { aviso('Link não salvo: ' + mensagemErro(r.error), 'erro', 7000); return; }
    const salvo = Array.isArray(r.data) ? r.data[0] : r.data;
    atual = { url_app: salvo.url_app, atualizado_em: salvo.atualizado_em, atualizado_por: perfil.nome };
    campo.value = salvo.url_app;
    desenharAtual();
    aviso('Link do aplicativo salvo.', 'ok', 5000);
  };
  const copiar = async () => {
    if (!atual?.url_app) { semLink(); return; }
    aviso(await copiarTexto(atual.url_app) ? 'Link copiado. Cole onde quiser enviar.' : 'Não foi possível copiar automaticamente. Selecione o link e copie.', 'ok', 5000);
  };
  const compartilhar = async () => {
    if (!atual?.url_app) { semLink(); return; }
    const dadosShare = { title: `${CONFIG.NOME_APP} · ${CONFIG.EMPRESA}`, text: `Acesse o aplicativo ${CONFIG.NOME_APP} da ${CONFIG.EMPRESA}:`, url: atual.url_app };
    if (navigator.share && (!navigator.canShare || navigator.canShare(dadosShare))) {
      try { await navigator.share(dadosShare); return; } catch (e) { if (e && e.name === 'AbortError') return; }
    }
    const copiou = await copiarTexto(atual.url_app);
    aviso(copiou ? 'Este dispositivo não tem compartilhamento direto. O link foi copiado: cole no e-mail, Teams ou WhatsApp.'
      : 'Este dispositivo não tem compartilhamento direto. Copie o link e envie pelo e-mail, Teams ou WhatsApp.', 'alerta', 7000);
  };
  campo.value = atual?.url_app || '';
  desenharAtual();
  trocar(painel,
    h('section', { class: 'cartao' }, h('h2', null, 'Compartilhamento do aplicativo'),
      h('p', { class: 'sutil' }, 'Cadastre o endereço oficial do aplicativo para copiar e enviar aos colaboradores. Compartilhar o link não libera acesso: quem abrir continua precisando de login e só vê o que as permissões dele permitem.'),
      h('h3', null, 'Link cadastrado'), mostrarAtual,
      h('div', { class: 'acoes' },
        h('button', { class: 'botao', type: 'button', onclick: copiar }, 'Copiar link'),
        h('button', { class: 'botao', type: 'button', onclick: compartilhar }, 'Compartilhar aplicativo')),
      h('form', { class: 'form-ajuste', onsubmit: salvar, novalidate: true },
        h('label', null, 'Endereço (URL) do aplicativo', campo),
        h('div', { class: 'acoes' }, h('button', { class: 'botao botao-primario', type: 'submit' }, 'Salvar link')))));
}


// ---------------------------------------------------------------------
// INDICADORES (v1.9): exibicao dos indicadores novos da Gestao e dos
// Relatorios. Nao muda formulas: so mostrar, ordem, faixas, cores e
// quantidades. O servidor confere a permissao e os valores de novo.
// ---------------------------------------------------------------------
async function abaIndicadores() {
  const cfg = await lerConfigIndicadores();
  const lista = Object.entries(cfg).filter(([, c]) => c.nome).sort((a, b) => a[1].aba.localeCompare(b[1].aba) || a[1].ordem - b[1].ordem);
  trocar(painel, h('section', { class: 'cartao' },
    h('h2', null, 'Indicadores'),
    h('p', { class: 'sutil' }, 'Exibição dos indicadores novos da Gestão e dos Relatórios. Vale para todos os usuários e todas as unidades. Fórmulas e regras não mudam aqui. Cada alteração vai para o Registro de ações.'),
    lista.length ? h('div', { class: 'lista-indicadores' }, lista.map(([cod, c]) => formIndicador(cod, c)))
      : h('p', { class: 'erro' }, 'As configurações dos indicadores não foram encontradas no banco (aplique a atualização 17).')));
}

function formIndicador(cod, c) {
  const op = c.opcoes || {};
  const visivel = h('input', { type: 'checkbox', checked: c.visivel !== false });
  const ordem = h('input', { type: 'number', min: '1', max: '99', step: '1', required: true, value: String(c.ordem ?? 1), class: 'campo-curto' });
  const campos = [];
  const valoresOp = {};
  if ('cor' in op) { const x = h('input', { type: 'color', value: op.cor }); valoresOp.cor = () => x.value.toUpperCase(); campos.push(campo('Cor das barras', x)); }
  if ('quantidade' in op) { const x = h('input', { type: 'number', min: '1', max: '50', step: '1', value: String(op.quantidade) }); valoresOp.quantidade = () => Number(x.value); campos.push(campo('Quantidade de setores no ranking', x)); }
  if ('destaque' in op) { const x = h('input', { type: 'number', min: '0', max: '10', step: '1', value: String(op.destaque) }); valoresOp.destaque = () => Number(x.value); campos.push(campo('Destacar os N melhores e os N piores (0 = sem destaque)', x)); }
  if ('ordenacao' in op) {
    const x = h('select', null, [['nota_desc', 'Pela nota do período, da maior para a menor'], ['nota_asc', 'Pela nota do período, da menor para a maior'], ['nome', 'Pelo nome do setor']]
      .map(([v, t]) => h('option', { value: v, selected: op.ordenacao === v }, t)));
    valoresOp.ordenacao = () => x.value; campos.push(campo('Ordenação', x));
  }
  const checks = [];
  if ('valores' in op) { const x = h('input', { type: 'checkbox', checked: op.valores !== false }); valoresOp.valores = () => x.checked; checks.push(h('label', null, x, 'Mostrar os valores nas barras')); }
  if ('media_original' in op) { const x = h('input', { type: 'checkbox', checked: op.media_original !== false }); valoresOp.media_original = () => x.checked; checks.push(h('label', null, x, 'Mostrar a coluna Média original')); }
  let faixasEl = null;
  if (Array.isArray(op.faixas)) {
    const pct = cod === 'gestao_cumprimento_auditor';
    const linhas = h('div', { class: 'faixas-editor' });
    const novaLinha = (f) => {
      const de = h('input', { type: 'number', min: '0', max: pct ? '100' : '10', step: pct ? '1' : '0.01', value: String(f.de), 'aria-label': 'A partir de', class: 'campo-curto' });
      const fundo = h('input', { type: 'color', value: f.fundo, 'aria-label': 'Cor de fundo' });
      const texto = h('input', { type: 'color', value: f.texto, 'aria-label': 'Cor do texto' });
      const amostra = h('span', { class: 'nota' }, pct ? '90%' : '9,000');
      const pintar = () => { amostra.style.background = fundo.value; amostra.style.color = texto.value; amostra.textContent = pct ? `${de.value || 0}%` : Number(de.value || 0).toLocaleString('pt-BR', { minimumFractionDigits: 3, maximumFractionDigits: 3 }); };
      for (const i of [de, fundo, texto]) i.addEventListener('input', pintar);
      pintar();
      const linha = h('div', { class: 'faixa-linha' }, h('label', null, `A partir de${pct ? ' (%)' : ''}`, de), h('label', null, 'Fundo', fundo), h('label', null, 'Texto', texto), amostra,
        h('button', { type: 'button', class: 'botao botao-leve', onclick: () => { if (linhas.children.length > 1) linha.remove(); else aviso('Deixe ao menos uma faixa.', 'alerta'); } }, 'Remover'));
      linha.ler = () => ({ de: Number(de.value), fundo: fundo.value.toUpperCase(), texto: texto.value.toUpperCase() });
      return linha;
    };
    for (const f of op.faixas) linhas.append(novaLinha(f));
    valoresOp.faixas = () => [...linhas.children].map((l) => l.ler()).sort((a, b) => b.de - a.de);
    faixasEl = h('div', null, h('h4', null, pct ? 'Faixas de percentual e cores' : 'Faixas de nota e cores'),
      h('p', { class: 'sutil' }, `Cada ${pct ? 'percentual' : 'nota'} recebe a cor da primeira faixa em que é maior ou igual ao início. A última faixa deve começar em 0. Até 6 faixas.`),
      linhas, h('button', { type: 'button', class: 'botao botao-leve', onclick: () => { if (linhas.children.length >= 6) { aviso('No máximo 6 faixas.', 'alerta'); return; } linhas.append(novaLinha({ de: 0, fundo: '#FFFFFF', texto: '#14203D' })); } }, '+ Faixa'));
  }
  const info = h('p', { class: 'sutil' }, c.atualizado_por && c.atualizado_em ? `Alterado em ${new Date(c.atualizado_em).toLocaleString('pt-BR')}.` : '');
  const salvar = async (ev) => {
    ev.preventDefault();
    const opcoes = Object.fromEntries(Object.entries(valoresOp).map(([k, f]) => [k, f()]));
    const { error } = await dados.executar('salvar_configuracao_indicador', { p_codigo: cod, p_visivel: visivel.checked, p_ordem: Number(ordem.value), p_opcoes: opcoes });
    if (error) { aviso(mensagemErro(error), 'erro', 8000); return; }
    aviso(`Configuração salva: ${c.nome}.`, 'ok');
    abaIndicadores();
  };
  const restaurar = async () => {
    if (!confirm(`Voltar "${c.nome}" para a configuração inicial?`)) return;
    const { error } = await dados.executar('restaurar_configuracao_indicador', { p_codigo: cod });
    if (error) { aviso(mensagemErro(error), 'erro', 8000); return; }
    aviso(`Padrão restaurado: ${c.nome}.`, 'ok');
    abaIndicadores();
  };
  return h('form', { class: 'cartao indicador-config', dataset: { codigo: cod }, onsubmit: salvar },
    h('div', { class: 'filtros-topo' }, h('h3', null, c.nome), h('span', { class: 'etiqueta' }, c.aba)),
    h('div', { class: 'checks' }, h('label', null, visivel, 'Mostrar este indicador'), ...checks),
    h('div', { class: 'linha-form' }, campo(cod === 'gestao_trimestres' ? 'Posição (1 = logo depois de Semestres)' : 'Ordem', ordem), ...campos),
    faixasEl, info,
    h('div', { class: 'acoes inicio' }, h('button', { class: 'botao botao-primario', type: 'submit' }, 'Salvar'),
      h('button', { class: 'botao', type: 'button', onclick: restaurar }, 'Restaurar padrão')));
}
