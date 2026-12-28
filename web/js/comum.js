// Funcoes compartilhadas de tela: login, perfil, elementos, formatacao.
// Nao conhece o banco: usa os servicos (servicos/dados, arquivos, autenticacao).
// Regra de seguranca do front: nenhum dado vindo do banco e inserido como HTML.
// Tudo passa por h(), que usa textContent.
import { CONFIG } from './config.js';

import { dados } from './servicos/dados.js';
import { arquivos } from './servicos/arquivos.js';
import { autenticacao } from './servicos/autenticacao.js';

export { dados, arquivos, autenticacao };

export const PAPEIS = {
  admin: 'Administrador Mestre',
  analista: 'Analista',
  auditor: 'Auditor',
  agente: 'Agente 5S',
};

// Permissoes que abrem cada tela (qualquer uma delas basta). O banco confere de novo.
export const TELAS = {
  auditar: ['auditorias.cadastrar'],
  gestao: ['gestao.visualizar'],
  relatorios: ['relatorios.visualizar'],
  premiacoes: ['premiacoes.visualizar'],
  admin: ['cronograma.cadastrar', 'competencias.editar', 'premiacoes.administrar', 'padrinho.cadastrar', 'setores.cadastrar',
    'auditores.cadastrar', 'checklists.cadastrar', 'unidades.cadastrar', 'auditorias.excluir', 'usuarios.visualizar', 'seguranca.visualizar', 'padroes.editar', 'indicadores.editar'],
};

// ---------------------------------------------------------------------
// Construtor de elementos seguro
// ---------------------------------------------------------------------
export function h(tag, attrs, ...filhos) {
  const el = document.createElement(tag);
  if (attrs) {
    for (const [k, v] of Object.entries(attrs)) {
      if (v === null || v === undefined || v === false) continue;
      if (k === 'class') el.className = v;
      else if (k === 'dataset') Object.assign(el.dataset, v);
      else if (k.startsWith('on') && typeof v === 'function') el.addEventListener(k.slice(2), v);
      else if (k === 'value') el.value = v;
      else if (k === 'checked' || k === 'disabled' || k === 'selected' || k === 'required' || k === 'multiple') el[k] = !!v;
      else if (k === 'html') throw new Error('innerHTML nao e permitido');
      else el.setAttribute(k, v === true ? '' : String(v));
    }
  }
  anexar(el, filhos);
  return el;
}

function anexar(el, filhos) {
  for (const f of filhos) {
    if (f === null || f === undefined || f === false) continue;
    if (Array.isArray(f)) anexar(el, f);
    else if (f instanceof Node) el.appendChild(f);
    else el.appendChild(document.createTextNode(String(f)));
  }
}

export function limpar(el) {
  while (el.firstChild) el.removeChild(el.firstChild);
  return el;
}

export function trocar(el, ...filhos) {
  limpar(el);
  anexar(el, filhos);
  return el;
}

// ---------------------------------------------------------------------
// Identidade visual: mascote (leao) e logo
// Se a imagem do leao ainda nao estiver em img/leao.png, usa o logo.
// ---------------------------------------------------------------------
export function mascote(tamanho = '', texto = 'Mascote Hennings') {
  const img = h('img', { src: CONFIG.MASCOTE, alt: texto, class: `mascote ${tamanho}`.trim(), decoding: 'async' });
  img.addEventListener('error', () => { if (!img.dataset.reserva) { img.dataset.reserva = '1'; img.src = CONFIG.LOGO; } }, { once: false });
  return img;
}

export function logo(classe = '') {
  return h('img', { src: CONFIG.LOGO, alt: CONFIG.EMPRESA, class: classe || null, width: '46', height: '50' });
}

export function carregando(texto = 'Carregando...') {
  return h('div', { class: 'carregando', role: 'status' }, mascote('pequeno', ''), h('span', null, texto));
}

// ---------------------------------------------------------------------
// Avisos
// ---------------------------------------------------------------------
let areaAvisos;
// perfil de quem esta logado (para as telas compartilhadas, como o detalhe da auditoria)
let perfilAtual = null;
export function aviso(msg, tipo = 'info', ms = 5000) {
  if (!areaAvisos) {
    areaAvisos = h('div', { class: 'avisos', role: 'status', 'aria-live': 'polite' });
    document.body.appendChild(areaAvisos);
  }
  const el = h('div', { class: `aviso aviso-${tipo}` }, msg);
  areaAvisos.appendChild(el);
  setTimeout(() => el.remove(), ms);
}

export function mensagemErro(e) {
  const m = (e && (e.message || e.error_description || e.msg)) || String(e || 'Erro desconhecido');
  const c = e && e.codigo;
  if (c === 'sessao_expirada' || /JWT expired|invalid JWT|Sessao expirada/i.test(m)) return 'Sua sessão expirou. Entre novamente.';
  if (c === 'sem_conexao' || /Failed to fetch|NetworkError|network/i.test(m)) return 'Sem conexão com a internet ou com o servidor.';
  if (c === 'sem_permissao' || /permission denied|row-level security/i.test(m)) return 'Você não tem permissão para esta ação.';
  return m;
}

// ---------------------------------------------------------------------
// Formatacao
// ---------------------------------------------------------------------
const fmtNum3 = new Intl.NumberFormat('pt-BR', { minimumFractionDigits: 3, maximumFractionDigits: 3 });
const fmtNum1 = new Intl.NumberFormat('pt-BR', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
export const fmtNota = (n) => (n === null || n === undefined || n === '' ? '—' : fmtNum3.format(Number(n)));
const fmtNum0a3 = new Intl.NumberFormat('pt-BR', { minimumFractionDigits: 0, maximumFractionDigits: 3 });
export const fmtPontos = (n) => {
  const v = Number(n || 0);
  return `${fmtNum0a3.format(v)} ${v === 1 ? 'ponto' : 'pontos'}`;
};
const fmtBRL = new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' });
export const fmtMoeda = (n) => (n === null || n === undefined || n === '' ? '—' : fmtBRL.format(Number(n)));
export const fmtPct = (n) => (n === null || n === undefined || !isFinite(n) ? '—' : fmtNum1.format(n * 100) + '%');
export function fmtData(d) {
  if (!d) return '';
  const s = String(d);
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) return `${s.slice(8, 10)}/${s.slice(5, 7)}/${s.slice(0, 4)}`;
  return new Date(s).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
}
const MESES = ['jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'];
export const MESES_LONGOS = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];
export function fmtCompetencia(d) {
  if (!d) return '';
  const s = String(d);
  return `${MESES[Number(s.slice(5, 7)) - 1]}/${s.slice(0, 4)}`;
}
export function competenciaAtual() {
  const h0 = new Date();
  return `${h0.getFullYear()}-${String(h0.getMonth() + 1).padStart(2, '0')}-01`;
}
// ---------------------------------------------------------------------
// Configuracao dos indicadores novos (v1.9, Admin > Indicadores).
// Os padroes abaixo sao os mesmos gravados pela migration 17: se a leitura
// falhar, a tela continua igual a de antes.
// ---------------------------------------------------------------------
const FAIXAS_NOTA = [{ de: 9, fundo: '#E3F4EC', texto: '#1E8A5A' }, { de: 7, fundo: '#FDF3E1', texto: '#B7791F' }, { de: 0, fundo: '#FBE7E6', texto: '#C2362F' }];
export const INDICADORES_PADRAO = {
  gestao_trimestres: { visivel: true, ordem: 1, opcoes: { posicao: 'depois_semestres' } },
  gestao_comparativo: { visivel: true, ordem: 1, opcoes: { faixas: FAIXAS_NOTA, destaque: 3, ordenacao: 'nota_desc', media_original: true } },
  gestao_cumprimento_auditor: { visivel: true, ordem: 1, opcoes: { faixas: [{ de: 90, fundo: '#E3F4EC', texto: '#1E8A5A' }, { de: 70, fundo: '#FDF3E1', texto: '#B7791F' }, { de: 0, fundo: '#FBE7E6', texto: '#C2362F' }] } },
  relatorio_nc_mes: { visivel: true, ordem: 1, opcoes: { cor: '#C0504D', valores: true } },
  relatorio_nc_trimestre: { visivel: true, ordem: 2, opcoes: { cor: '#C0504D', valores: true } },
  relatorio_setores_nc: { visivel: true, ordem: 3, opcoes: { cor: '#C0504D', valores: true, quantidade: 15 } },
  relatorio_setores_taxa: { visivel: true, ordem: 4, opcoes: { cor: '#E8A000', valores: true, quantidade: 15 } },
};
export async function lerConfigIndicadores() {
  const cfg = JSON.parse(JSON.stringify(INDICADORES_PADRAO));
  const { data, error } = await dados.de('configuracao_indicadores').campos('codigo, nome, aba, visivel, ordem, opcoes, padrao, atualizado_em, atualizado_por');
  if (error || !data) return cfg;
  for (const r of data) cfg[r.codigo] = { ...(cfg[r.codigo] || {}), ...r, opcoes: { ...(cfg[r.codigo]?.opcoes || {}), ...(r.opcoes || {}) } };
  return cfg;
}
// Faixa de cor de um valor (nota de 0 a 10 ou percentual de 0 a 100)
export function faixaDe(valor, faixas) {
  if (valor === null || valor === undefined || Number.isNaN(Number(valor))) return null;
  return faixas.find((f) => Number(valor) >= Number(f.de)) || faixas[faixas.length - 1];
}

export function classeNota(n) {
  if (n === null || n === undefined) return 'nota-sem';
  if (n >= 9) return 'nota-boa';
  if (n >= 7) return 'nota-media';
  return 'nota-ruim';
}

// ---------------------------------------------------------------------
// Armazenamento local (so conveniencias; pode falhar sem problema)
// ---------------------------------------------------------------------
export const local = {
  ler(chave, padrao = null) {
    try { const v = localStorage.getItem('5s:' + chave); return v === null ? padrao : JSON.parse(v); }
    catch { return padrao; }
  },
  gravar(chave, valor) {
    try { localStorage.setItem('5s:' + chave, JSON.stringify(valor)); } catch { /* sem espaco/privado */ }
  },
  apagar(chave) {
    try { localStorage.removeItem('5s:' + chave); } catch { /* ignore */ }
  },
};

// ---------------------------------------------------------------------
// Sessao e perfil
// ---------------------------------------------------------------------
// Perfil vem da tabela "usuarios" (via meu_perfil). Desativar no admin
// bloqueia o acesso na hora, sem esperar o token expirar.
function montarPerfil(p) {
  const ativo = p.ativo && !p.bloqueado;
  const papel = ativo ? p.perfil : '';
  const mestre = ativo && Boolean(p.mestre);
  const unidades = (p.unidades || []).map(Number);
  const permissoes = new Set(ativo ? p.permissoes || [] : []);
  const pode = (codigo) => mestre || permissoes.has(codigo);
  const naUnidade = (uid) => mestre || unidades.includes(Number(uid));
  return {
    id: p.id, login: p.login, email: p.email, nome: p.nome, papel, mestre, unidades, permissoes: [...permissoes],
    auditorId: p.auditor_id, auditor: p.auditor, trocarSenha: p.trocar_senha,
    pode,
    podeAlguma: (codigos) => codigos.some(pode),
    podeUnidade: (codigo, uid) => pode(codigo) && naUnidade(uid),
    podeRegistrar: (uid) => pode('auditorias.cadastrar') && naUnidade(uid),
    podeVerDetalhe: (uid) => pode('auditorias.consultar') && naUnidade(uid),
    // compatibilidade: administra a unidade para a funcionalidade indicada
    administra: (uid, codigo) => (codigo ? pode(codigo) : mestre) && naUnidade(uid),
  };
}

// Garante usuario logado, ativo e com perfil. Renderiza login/troca de senha se preciso.
// permissoesAceitas: lista de permissoes (basta uma) para abrir a pagina; vazio = qualquer usuario ativo.
export async function exigirLogin(raiz, permissoesAceitas) {
  const session = await autenticacao.sessao();
  if (!session) { telaLogin(raiz); return null; }
  document.body.classList.remove('pagina-login');

  const { data, error } = await dados.executar('meu_perfil');
  if (error) {
    if (error.codigo === 'sessao_expirada') { await autenticacao.sair(); telaLogin(raiz); return null; }
    throw error;
  }
  const linha = Array.isArray(data) ? data[0] : data;
  if (!linha || !linha.ativo || linha.bloqueado) {
    trocar(raiz, h('section', { class: 'cartao centro' },
      mascote(),
      h('h2', null, !linha ? 'Acesso não cadastrado' : linha.bloqueado && linha.ativo ? 'Acesso bloqueado' : 'Acesso desativado'),
      h('p', null, linha ? `Seu usuário está ${linha.bloqueado && linha.ativo ? 'bloqueado' : 'desativado'}. Fale com o administrador do 5S.`
        : 'Este login ainda não foi cadastrado no aplicativo. Fale com o administrador do 5S.'),
      h('button', { class: 'botao', onclick: sair }, 'Sair')));
    return null;
  }
  const perfil = montarPerfil(linha);
  perfilAtual = perfil;

  if (perfil.trocarSenha) { telaTrocarSenha(raiz, perfil); return null; }

  if (permissoesAceitas && permissoesAceitas.length && !perfil.podeAlguma(permissoesAceitas)) {
    const inicio = paginaInicial(perfil);
    // pagina de entrada (Auditar): leva direto para a primeira tela liberada
    if (inicio && /(^|\/)(index\.html)?$/.test(location.pathname)) { location.replace(inicio[0]); return null; }
    trocar(raiz, h('section', { class: 'cartao centro' },
      mascote(),
      h('h2', null, 'Página não liberada para o seu acesso'),
      h('p', null, `Seu acesso: ${PAPEIS[perfil.papel] || '—'}. Para liberar, fale com o Administrador Mestre do 5S.`),
      inicio ? h('a', { class: 'botao', href: inicio[0] }, `Ir para ${inicio[1]}`)
        : h('a', { class: 'botao', href: 'publico.html' }, 'Ir para o Painel Público')));
    return null;
  }

  // Registra o acesso uma vez por sessao do navegador
  try {
    if (sessionStorage.getItem('5s:acesso') !== session.usuarioId) {
      sessionStorage.setItem('5s:acesso', session.usuarioId);
      dados.executar('registrar_acesso');
    }
  } catch { /* navegador sem sessionStorage */ }

  autenticacao.aoSair(() => location.replace(location.pathname));
  return perfil;
}

export async function sair() {
  try { sessionStorage.removeItem('5s:acesso'); } catch { /* ignore */ }
  await autenticacao.sair();
  location.replace(location.pathname);
}

function urlRetorno() {
  return location.origin + location.pathname;
}


function telaLogin(raiz) {
  const status = h('p', { class: 'status', role: 'status' });
  const blocos = [];

  if (CONFIG.LOGIN_SENHA) {
    const usuario = h('input', { type: 'text', required: true, autocomplete: 'username', autocapitalize: 'none', spellcheck: 'false',
      placeholder: 'ex.: joao1234', 'aria-label': 'Usuário' });
    const senha = h('input', { type: 'password', required: true, autocomplete: 'current-password', 'aria-label': 'Senha' });
    const botao = h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Entrar');
    blocos.push(h('form', {
      class: 'login-form',
      onsubmit: async (ev) => {
        ev.preventDefault();
        botao.disabled = true;
        trocar(status, 'Entrando...');
        const { error } = await autenticacao.entrarComSenha(usuario.value, senha.value);
        senha.value = '';
        botao.disabled = false;
        if (error) trocar(status, error.codigo === 'acesso_bloqueado' ? 'Seu acesso está bloqueado ou desativado. Fale com o administrador do 5S.' : 'Usuário ou senha incorretos.');
        else location.reload();
      },
    }, h('label', null, 'Usuário', usuario), h('label', null, 'Senha', senha), botao));
  }

  const outros = [];
  if (CONFIG.LOGIN_MICROSOFT) {
    outros.push(h('button', {
      class: 'botao largo',
      onclick: async () => {
        const { error } = await autenticacao.entrarComMicrosoft(urlRetorno());
        if (error) trocar(status, mensagemErro(error));
      },
    }, 'Entrar com conta Microsoft'));
  }
  if (CONFIG.LOGIN_LINK_EMAIL) {
    const email = h('input', { type: 'email', required: true, autocomplete: 'email', placeholder: 'seu@email.com', 'aria-label': 'E-mail' });
    outros.push(h('form', {
      class: 'login-form',
      onsubmit: async (ev) => {
        ev.preventDefault();
        trocar(status, 'Enviando...');
        // so e-mails ja cadastrados recebem o link (o provedor nao cria usuarios)
        await autenticacao.enviarLinkAcesso(email.value, urlRetorno());
        trocar(status, 'Se o e-mail estiver cadastrado, você vai receber um link de acesso.');
      },
    }, h('label', null, 'Receber link de acesso por e-mail', email),
       h('button', { class: 'botao largo', type: 'submit' }, 'Enviar link')));
  }
  if (outros.length) {
    blocos.push(h('details', { class: 'login-senha' }, h('summary', null, 'Outras formas de entrar (e-mail cadastrado)'), outros));
  }

  document.body.classList.add('pagina-login');
  trocar(raiz, h('div', { class: 'tela-login' }, h('section', { class: 'cartao login' },
    h('div', { class: 'logo-topo' }, logo(), h('div', null, h('strong', null, CONFIG.EMPRESA), h('span', null, CONFIG.NOME_APP))),
    mascote('', 'Leão, mascote Hennings'),
    h('h1', { class: 'centro' }, 'Bem-vindo'),
    h('p', { class: 'sutil centro' }, 'Use o usuário e a senha recebidos da administração do 5S.'),
    blocos, status,
    h('p', { class: 'rodape-login' }, 'Acesso restrito · ações registradas'))));
}

// Primeiro acesso (ou senha redefinida): a pessoa escolhe a propria senha
function telaTrocarSenha(raiz, perfil) {
  const s1 = h('input', { type: 'password', required: true, minlength: '8', autocomplete: 'new-password', 'aria-label': 'Nova senha' });
  const s2 = h('input', { type: 'password', required: true, minlength: '8', autocomplete: 'new-password', 'aria-label': 'Repita a nova senha' });
  const status = h('p', { class: 'status', role: 'status' });
  document.body.classList.add('pagina-login');
  trocar(raiz, h('div', { class: 'tela-login' }, h('section', { class: 'cartao login' },
    mascote(),
    h('h1', { class: 'centro' }, `Olá, ${String(perfil.nome).split(' ')[0]}!`),
    h('p', { class: 'sutil centro' }, 'Antes de começar, crie a sua senha. Use ao menos 8 caracteres, com letras e números.'),
    h('form', {
      class: 'login-form',
      onsubmit: async (ev) => {
        ev.preventDefault();
        if (s1.value !== s2.value) { trocar(status, 'As senhas não são iguais.'); return; }
        if (s1.value.length < 8 || !/[A-Za-z]/.test(s1.value) || !/\d/.test(s1.value)) {
          trocar(status, 'Use ao menos 8 caracteres, com letras e números.'); return;
        }
        trocar(status, 'Salvando...');
        const { error } = await autenticacao.trocarSenha(s1.value);
        s1.value = ''; s2.value = '';
        if (error) { trocar(status, /same|different/i.test(error.message) ? 'A nova senha precisa ser diferente da temporária.' : 'Não foi possível salvar a senha.'); return; }
        await dados.executar('confirmar_troca_senha');
        location.reload();
      },
    }, h('label', null, 'Nova senha', s1), h('label', null, 'Repita a nova senha', s2),
       h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar senha e entrar')),
    status,
    h('button', { class: 'botao botao-leve largo', onclick: sair }, 'Sair'))));
}

// ---------------------------------------------------------------------
// Menus liberados pelas permissoes do usuario
export function menus(perfil) {
  return [
    ['index.html', 'Auditar', TELAS.auditar],
    ['painel.html', 'Gestão', TELAS.gestao],
    ['relatorio.html', 'Relatórios', TELAS.relatorios],
    ['premiacoes.html', 'Premiações', TELAS.premiacoes],
    ['admin.html', 'Admin', TELAS.admin],
  ].filter(([, , p]) => perfil.podeAlguma(p)).map(([href, txt]) => [href, txt]);
}
export function paginaInicial(perfil) {
  return menus(perfil)[0] || null;
}

// Cabecalho com navegacao conforme as permissoes
// ---------------------------------------------------------------------
export function montarCabecalho(perfil, atual) {
  const cab = document.getElementById('cabecalho');
  if (!cab) return;
  const links = menus(perfil);
  links.push(['publico.html', 'Público']);
  if (CONFIG.AMBIENTE === 'homologacao' && !document.querySelector('.faixa-homologacao')) {
    cab.before(h('div', { class: 'faixa-homologacao', role: 'note' }, `Ambiente de homologação · versão ${CONFIG.VERSAO} · dados de teste`));
  }
  trocar(cab,
    h('div', { class: 'marca' }, h('img', { src: CONFIG.LOGO, alt: '' }),
      h('div', null, CONFIG.EMPRESA, h('small', null, CONFIG.NOME_APP))),
    h('nav', null, links.map(([href, txt]) =>
      h('a', { href, class: href === atual ? 'ativo' : null, 'aria-current': href === atual ? 'page' : null }, txt))),
    h('div', { class: 'usuario' },
      h('span', { class: 'usuario-id', title: `${perfil.nome} · ${PAPEIS[perfil.papel] || ''}` }, h('span', { class: 'usuario-nome' }, perfil.nome), h('span', { class: 'usuario-papel' }, ` · ${PAPEIS[perfil.papel] || ''}`)),
      h('button', { class: 'botao botao-leve', onclick: sair }, 'Sair')));
}

// ---------------------------------------------------------------------
// Janela modal simples
// ---------------------------------------------------------------------
export function abrirModal(titulo, conteudo) {
  const fechar = () => { fundo.remove(); document.removeEventListener('keydown', esc); };
  const esc = (e) => { if (e.key === 'Escape') fechar(); };
  const fundo = h('div', { class: 'modal-fundo', onclick: (e) => { if (e.target === fundo) fechar(); } },
    h('div', { class: 'modal', role: 'dialog', 'aria-modal': 'true', 'aria-label': titulo },
      h('div', { class: 'modal-topo' },
        h('h2', null, titulo),
        h('button', { class: 'botao botao-leve', onclick: fechar, 'aria-label': 'Fechar' }, '✕')),
      conteudo));
  document.addEventListener('keydown', esc);
  document.body.appendChild(fundo);
  return fechar;
}

// ---------------------------------------------------------------------
// Fotos: links temporarios (5 min) em lote, so para quem pode ver
// ---------------------------------------------------------------------
export async function urlsAssinadas(caminhos, segundos = 300) {
  return arquivos.urlsTemporarias(caminhos, segundos);
}

export function galeria(imagens, urls) {
  if (!imagens.length) return null;
  return h('div', { class: 'galeria' }, imagens.map((im) => {
    const url = urls[im.caminho];
    return h('figure', null,
      url ? h('a', { href: url, target: '_blank', rel: 'noopener' }, h('img', { src: url, alt: im.legenda || 'Foto da auditoria', loading: 'lazy' }))
        : h('div', { class: 'foto-indisponivel' }, 'Foto indisponível'),
      im.legenda ? h('figcaption', null, im.legenda) : null);
  }));
}

const ROTULO_RESULTADO = { C: 'Conforme', NC: 'Não conforme', NA: 'N/A' };

// ---------------------------------------------------------------------
// Detalhe de uma auditoria (usado no app, no painel e no admin)
// ---------------------------------------------------------------------
// "Corrigir respostas" aparece para o Administrador Mestre e para quem recebeu
// "Alterar alternativas das respostas" na unidade; o historico de correcoes, para
// quem recebeu "Consultar historico de alteracoes". O servidor confere de novo.
// opcoes.aoCorrigir(): chamado depois de uma correcao salva (atualiza a tela de origem).
export async function mostrarDetalheAuditoria(id, opcoes = {}) {
  const corpo = h('div', null, carregando());
  const fecharModal = abrirModal('Detalhe da auditoria', corpo);
  const veHistorico = Boolean(perfilAtual?.pode('historico_alteracoes.visualizar'));
  const [ra, ri, rp, rh, rr] = await Promise.all([
    dados.de('auditorias')
      .campos('numero, unidade_id, data_auditoria, tipo_auditoria, responsavel, nota, penalizacao, nota_final, qtd_conforme, qtd_nao_conforme, qtd_na, observacoes, origem, colaborador_nome, nota_registrada, nota_ajustada, competencia, unidades(nome), setores(nome), auditores(nome), respostas(pergunta_id, resultado, observacao, perguntas(ordem, secao, texto))')
      .igual('id', id).talvezUm(),
    dados.de('imagens').campos('pergunta_id, caminho, legenda, criado_em').igual('auditoria_id', id).ordenar('criado_em'),
    dados.de('vw_penalizacoes').campos('causas, pontos, nota_minima_regra, classificacao_gatilho, competencia_status').igual('auditoria_id', id),
    veHistorico ? dados.de('vw_historico_notas').campos('id, nota_anterior, nota_nova, nota_final_anterior, nota_final_nova, motivo, mes_fechado, responsavel, criado_em').igual('auditoria_id', id).ordenar('criado_em').ordenar('id') : Promise.resolve({ data: [] }),
    veHistorico ? dados.de('vw_historico_respostas').campos('id, pergunta_ordem, pergunta, resultado_anterior, resultado_novo, observacao_anterior, observacao_nova, nota_anterior, nota_nova, penalizacao_anterior, penalizacao_nova, nota_final_anterior, nota_final_nova, setores_afetados, motivo, mes_fechado, responsavel, criado_em').igual('auditoria_id', id).ordenar('criado_em').ordenar('id') : Promise.resolve({ data: [] }),
  ]);
  const ajustesAntigos = rh.error ? [] : (rh.data || []);
  const correcoes = rr.error ? [] : (rr.data || []);
  const a = ra.data;
  if (ra.error || !a) { trocar(corpo, h('p', null, ra.error ? mensagemErro(ra.error) : 'Auditoria não encontrada.')); return; }
  const podeCorrigir = Boolean(perfilAtual?.podeUnidade('respostas.editar', a.unidade_id));
  const imagens = ri.data || [];
  const urls = await urlsAssinadas(imagens.map((x) => x.caminho));
  const resp = (a.respostas || []).slice().sort((x, y) => x.perguntas.ordem - y.perguntas.ordem);
  const comConteudo = resp.filter((r) => r.resultado === 'NC' || r.observacao || imagens.some((im) => im.pergunta_id === r.pergunta_id));
  const notaMudou = a.nota_registrada !== null && a.nota_registrada !== undefined && Number(a.nota_registrada) !== Number(a.nota);
  const pen = (v) => (Number(v) ? `−${fmtPontos(v)}` : 'nenhuma');
  trocar(corpo,
    h('dl', { class: 'dados' },
      h('dt', null, 'Nº'), h('dd', null, String(a.numero)),
      h('dt', null, 'Unidade / setor'), h('dd', null, `${a.unidades?.nome ?? '—'} / ${a.setores?.nome ?? '—'}`),
      h('dt', null, 'Data'), h('dd', null, fmtData(a.data_auditoria)),
      h('dt', null, 'Tipo'), h('dd', null, a.origem === 'painel_publico' ? `${a.tipo_auditoria} · feita pelo Painel Público` : a.tipo_auditoria),
      h('dt', null, a.origem === 'painel_publico' ? 'Feita por' : 'Auditor'), h('dd', null, a.origem === 'painel_publico' ? (a.colaborador_nome || '—') : (a.auditores?.nome ?? '—')),
      h('dt', null, 'Responsável'), h('dd', null, a.responsavel),
      notaMudou ? [h('dt', null, 'Nota original (no envio)'), h('dd', null, fmtNota(a.nota_registrada))] : null,
      h('dt', null, notaMudou ? 'Nota atual' : 'Nota da auditoria'), h('dd', null, fmtNota(a.nota),
        notaMudou ? h('span', { class: 'etiqueta' }, a.nota_ajustada && !correcoes.length ? ' ajustada' : ' corrigida') : null),
      h('dt', null, 'Penalizações'), h('dd', null, Number(a.penalizacao) ? fmtPontos(a.penalizacao) : 'Nenhuma'),
      h('dt', null, 'Nota final'), h('dd', { class: classeNota(a.nota_final) }, fmtNota(a.nota_final)),
      h('dt', null, 'Respostas'), h('dd', null, `${a.qtd_conforme} conformes · ${a.qtd_nao_conforme} não conformes · ${a.qtd_na} N/A`)),
    (rp.data || []).length ? h('div', { class: 'penalizacoes' }, h('h3', null, 'Penalização coletiva da unidade'),
      h('ul', null, rp.data.map((p) => h('li', null,
        `−${fmtPontos(p.pontos)}: ${p.classificacao_gatilho.toLowerCase()} abaixo de ${fmtNota(p.nota_minima_regra)} no mês — ${p.causas}`,
        p.competencia_status === 'aberta' ? h('span', { class: 'sutil' }, ' (mês aberto: pode mudar até o fechamento)') : null)))) : null,
    podeCorrigir ? h('div', { class: 'acoes' },
      h('button', { class: 'botao', onclick: () => { fecharModal(); corrigirRespostas(id, a, resp, imagens, opcoes); } }, 'Corrigir respostas')) : null,
    correcoes.length ? h('div', { class: 'historico-notas' }, h('h3', null, `Histórico de correções (${correcoes.length})`),
      h('ol', null, correcoes.map((x) => h('li', null,
        h('strong', null, `Item ${x.pergunta_ordem}: ${ROTULO_RESULTADO[x.resultado_anterior]} → ${ROTULO_RESULTADO[x.resultado_novo]}`),
        h('br'), `Nota ${fmtNota(x.nota_anterior)} → ${fmtNota(x.nota_nova)} · penalização ${pen(x.penalizacao_anterior)} → ${pen(x.penalizacao_nova)} · nota final ${fmtNota(x.nota_final_anterior)} → ${fmtNota(x.nota_final_nova)}`,
        (x.setores_afetados || []).length ? h('br') : null,
        (x.setores_afetados || []).length ? h('span', { class: 'sutil' }, `Penalização recalculada também em: ${x.setores_afetados.map((s) => `${s.setor} (${fmtNota(s.nota_final_anterior)} → ${fmtNota(s.nota_final_nova)})`).join(', ')}`) : null,
        x.observacao_nova !== x.observacao_anterior ? h('p', { class: 'sutil' }, `Observação do item: ${x.observacao_anterior || '—'} → ${x.observacao_nova || '—'}`) : null,
        h('br'), h('span', { class: 'sutil' }, `${new Date(x.criado_em).toLocaleString('pt-BR')} · ${x.responsavel}${x.mes_fechado ? ' · mês fechado' : ''}`),
        h('p', { class: 'comentario' }, 'Justificativa: ', x.motivo))))) : null,
    ajustesAntigos.length ? h('div', { class: 'historico-notas' }, h('h3', null, `Ajustes manuais de nota feitos antes da v1.7 (${ajustesAntigos.length})`),
      h('ol', null, ajustesAntigos.map((x) => h('li', null,
        h('strong', null, `${fmtNota(x.nota_anterior)} → ${fmtNota(x.nota_nova)}`), ` (nota final ${fmtNota(x.nota_final_anterior)} → ${fmtNota(x.nota_final_nova)})`,
        h('br'), h('span', { class: 'sutil' }, `${new Date(x.criado_em).toLocaleString('pt-BR')} · ${x.responsavel}${x.mes_fechado ? ' · mês fechado' : ''}`),
        h('p', { class: 'comentario' }, 'Justificativa: ', x.motivo))))) : null,
    a.observacoes ? h('p', { class: 'comentario' }, 'Observações gerais: ', a.observacoes) : null,
    h('h3', null, `Itens com não conformidade, observação ou foto (${comConteudo.length})`),
    comConteudo.length ? h('ol', { class: 'lista-nc' }, comConteudo.map((r) => h('li', { class: r.resultado === 'NC' ? 'nc' : null },
      h('div', null, h('span', { class: `etiqueta res-${r.resultado}` }, ROTULO_RESULTADO[r.resultado]), ' ',
        h('strong', null, `${r.perguntas.ordem}. `), r.perguntas.texto),
      r.observacao ? h('p', { class: 'comentario' }, r.observacao) : null,
      galeria(imagens.filter((im) => im.pergunta_id === r.pergunta_id), urls))))
      : h('p', { class: 'sutil' }, 'Nenhum.'));
}

// Correcao de uma resposta com justificativa obrigatoria. Permissao, alternativas,
// recalculo da nota e da penalizacao, premiacoes e historico: tudo no servidor.
function corrigirRespostas(id, a, resp, imagens, opcoes) {
  const selPerg = h('select', { required: true, 'aria-label': 'Pergunta' }, h('option', { value: '' }, 'Escolha a pergunta'),
    resp.map((r) => h('option', { value: String(r.pergunta_id) }, `${r.perguntas.ordem}. ${r.perguntas.texto.slice(0, 90)}${r.perguntas.texto.length > 90 ? '…' : ''} — ${ROTULO_RESULTADO[r.resultado]}`)));
  const atual = h('p', { class: 'sutil' });
  const botoes = {};
  let escolhida = '';
  const obs = h('textarea', { maxlength: '1000', rows: '2', 'aria-label': 'Observação do item', placeholder: 'Observação do item (obrigatória para Não conforme sem foto)' });
  const caixaObs = h('label', { hidden: true }, 'Observação do item', obs);
  const motivo = h('textarea', { minlength: '10', maxlength: '1000', rows: '3', 'aria-label': 'Motivo da alteração', placeholder: 'Explique o motivo da correção (mínimo 10 caracteres)' });
  const marcar = (v) => {
    escolhida = v;
    for (const [k, b] of Object.entries(botoes)) b.setAttribute('aria-pressed', String(k === v));
    const r = resp.find((x) => String(x.pergunta_id) === selPerg.value);
    caixaObs.hidden = !(v === 'NC' && r && !r.observacao);
  };
  for (const [v, rot, cls] of [['C', 'Conforme', 'op-c'], ['NC', 'Não conforme', 'op-nc'], ['NA', 'N/A', 'op-na']]) {
    botoes[v] = h('button', { type: 'button', class: `opcao ${cls}`, 'aria-pressed': 'false', onclick: () => marcar(v) }, rot);
  }
  selPerg.addEventListener('change', () => {
    const r = resp.find((x) => String(x.pergunta_id) === selPerg.value);
    obs.value = '';
    trocar(atual, r ? [`Resposta atual: ${ROTULO_RESULTADO[r.resultado]}`, r.observacao ? ` · observação: ${r.observacao}` : '',
      imagens.some((im) => im.pergunta_id === r.pergunta_id) ? ' · tem foto' : ''] : '');
    marcar('');
  });
  const fechar = abrirModal(`Corrigir respostas · auditoria nº ${a.numero}`, h('form', {
    class: 'form-ajuste',
    onsubmit: async (ev) => {
      ev.preventDefault();
      if (!selPerg.value) { aviso('Escolha a pergunta.', 'alerta'); return; }
      if (!escolhida) { aviso('Escolha a nova alternativa.', 'alerta'); return; }
      if (motivo.value.trim().length < 10) { aviso('O motivo da alteração é obrigatório (no mínimo 10 caracteres).', 'alerta', 6000); motivo.focus(); return; }
      const b = ev.submitter; if (b) b.disabled = true;
      const { data, error } = await dados.executar('corrigir_resposta_auditoria', {
        p_auditoria: id, p_pergunta: Number(selPerg.value), p_resultado: escolhida, p_motivo: motivo.value.trim(), p_observacao: obs.value.trim() || null });
      if (b) b.disabled = false;
      if (error) { aviso('Resposta não corrigida: ' + mensagemErro(error), 'erro', 8000); return; }
      const r = Array.isArray(data) ? data[0] : data;
      aviso(`Resposta corrigida. Nota ${fmtNota(r.nota)}, nota final ${fmtNota(r.nota_final)}. A correção ficou no histórico.`, 'ok', 7000);
      fechar();
      if (opcoes.aoCorrigir) opcoes.aoCorrigir();
      mostrarDetalheAuditoria(id, opcoes);
    },
  },
  h('p', null, `${a.setores?.nome ?? ''} · ${a.unidades?.nome ?? ''} · ${fmtData(a.data_auditoria)}. Nota atual ${fmtNota(a.nota)}, nota final ${fmtNota(a.nota_final)}.`),
  h('p', { class: 'sutil' }, 'A nota é recalculada pelas respostas, com a mesma fórmula da auditoria. A penalização coletiva da unidade e as premiações também são recalculadas, inclusive em mês fechado. Tudo fica no histórico.'),
  h('label', null, 'Pergunta', selPerg), atual,
  h('div', { class: 'opcoes', role: 'group', 'aria-label': 'Nova alternativa' }, Object.values(botoes)),
  caixaObs,
  h('label', null, 'Motivo da alteração (obrigatório)', motivo),
  h('div', { class: 'acoes' }, h('button', { class: 'botao botao-primario', type: 'submit' }, 'Salvar correção'))));
}
