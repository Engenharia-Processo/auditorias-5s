// Funcoes compartilhadas: cliente Supabase, login, perfil, elementos de tela.
// Regra de seguranca do front: nenhum dado vindo do banco e inserido como HTML.
// Tudo passa por h(), que usa textContent.
import { CONFIG } from './config.js';

if (!window.supabase || typeof window.supabase.createClient !== 'function') {
  throw new Error('Biblioteca do Supabase nao carregou (vendor/supabase.js).');
}

export const sb = window.supabase.createClient(CONFIG.SUPABASE_URL, CONFIG.SUPABASE_ANON_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: 'pkce' },
});

export const PAPEIS = {
  admin: 'Administrador geral',
  admin_local: 'Administrador da unidade',
  gestor: 'Gestor da unidade',
  auditor: 'Auditor',
  leitor: 'Leitor',
  consulta: 'Consulta',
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
  if (/JWT expired|invalid JWT|Sessao expirada/i.test(m)) return 'Sua sessão expirou. Entre novamente.';
  if (/Failed to fetch|NetworkError|network/i.test(m)) return 'Sem conexão com a internet ou com o servidor.';
  if (/permission denied|row-level security/i.test(m)) return 'Você não tem permissão para esta ação.';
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
  const papel = p.ativo ? p.perfil : '';
  const unidades = (p.unidades || []).map(Number);
  return {
    id: p.id, login: p.login, email: p.email, nome: p.nome, papel, unidades,
    auditorId: p.auditor_id, auditor: p.auditor, trocarSenha: p.trocar_senha,
    podeRegistrar: (uid) => papel === 'admin' || (['admin_local', 'gestor', 'auditor'].includes(papel) && unidades.includes(Number(uid))),
    podeVerDetalhe: (uid) => papel === 'admin' || (['admin_local', 'gestor', 'auditor', 'leitor'].includes(papel) && unidades.includes(Number(uid))),
    administra: (uid) => papel === 'admin' || (papel === 'admin_local' && unidades.includes(Number(uid))),
  };
}

// Garante usuario logado, ativo e com perfil. Renderiza login/troca de senha se preciso.
export async function exigirLogin(raiz, papeisPermitidos) {
  const { data: { session } } = await sb.auth.getSession();
  if (!session) { telaLogin(raiz); return null; }
  document.body.classList.remove('pagina-login');

  const { data, error } = await sb.rpc('meu_perfil');
  if (error) {
    if (/JWT|expired|401/i.test(error.message || '')) { await sb.auth.signOut(); telaLogin(raiz); return null; }
    throw error;
  }
  const linha = Array.isArray(data) ? data[0] : data;
  if (!linha || !linha.ativo) {
    trocar(raiz, h('section', { class: 'cartao centro' },
      mascote(),
      h('h2', null, linha ? 'Acesso desativado' : 'Acesso não cadastrado'),
      h('p', null, linha ? 'Seu usuário está desativado. Fale com o administrador do 5S.'
        : 'Este login ainda não foi cadastrado no aplicativo. Fale com o administrador do 5S.'),
      h('button', { class: 'botao', onclick: sair }, 'Sair')));
    return null;
  }
  const perfil = montarPerfil(linha);

  if (perfil.trocarSenha) { telaTrocarSenha(raiz, perfil); return null; }

  if (papeisPermitidos && !papeisPermitidos.includes(perfil.papel)) {
    trocar(raiz, h('section', { class: 'cartao centro' },
      mascote(),
      h('h2', null, 'Página não disponível para o seu acesso'),
      h('p', null, `Seu acesso: ${PAPEIS[perfil.papel]}.`),
      h('a', { class: 'botao', href: 'painel.html' }, 'Ir para o painel de resultados')));
    return null;
  }

  // Registra o acesso uma vez por sessao do navegador
  try {
    if (sessionStorage.getItem('5s:acesso') !== session.user.id) {
      sessionStorage.setItem('5s:acesso', session.user.id);
      sb.rpc('registrar_acesso');
    }
  } catch { /* navegador sem sessionStorage */ }

  sb.auth.onAuthStateChange((evento) => {
    if (evento === 'SIGNED_OUT') location.replace(location.pathname);
  });
  return perfil;
}

export async function sair() {
  try { sessionStorage.removeItem('5s:acesso'); } catch { /* ignore */ }
  await sb.auth.signOut();
  location.replace(location.pathname);
}

function urlRetorno() {
  return location.origin + location.pathname;
}

// Usuario sem "@" vira o e-mail interno do login (nome + cracha)
function emailDoLogin(usuario) {
  const u = usuario.trim().toLowerCase();
  return u.includes('@') ? u : `${u}@${CONFIG.LOGIN_DOMINIO}`;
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
        const { error } = await sb.auth.signInWithPassword({ email: emailDoLogin(usuario.value), password: senha.value });
        senha.value = '';
        botao.disabled = false;
        if (error) trocar(status, 'Usuário ou senha incorretos.');
        else location.reload();
      },
    }, h('label', null, 'Usuário', usuario), h('label', null, 'Senha', senha), botao));
  }

  const outros = [];
  if (CONFIG.LOGIN_MICROSOFT) {
    outros.push(h('button', {
      class: 'botao largo',
      onclick: async () => {
        const { error } = await sb.auth.signInWithOAuth({
          provider: 'azure', options: { scopes: 'email openid profile', redirectTo: urlRetorno() },
        });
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
        // shouldCreateUser: false -> so e-mails ja cadastrados recebem o link
        await sb.auth.signInWithOtp({ email: email.value.trim(), options: { shouldCreateUser: false, emailRedirectTo: urlRetorno() } });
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
        const { error } = await sb.auth.updateUser({ password: s1.value });
        s1.value = ''; s2.value = '';
        if (error) { trocar(status, /same|different/i.test(error.message) ? 'A nova senha precisa ser diferente da temporária.' : 'Não foi possível salvar a senha.'); return; }
        await sb.rpc('confirmar_troca_senha');
        location.reload();
      },
    }, h('label', null, 'Nova senha', s1), h('label', null, 'Repita a nova senha', s2),
       h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Salvar senha e entrar')),
    status,
    h('button', { class: 'botao botao-leve largo', onclick: sair }, 'Sair'))));
}

// ---------------------------------------------------------------------
// Cabecalho com navegacao conforme o papel
// ---------------------------------------------------------------------
export function montarCabecalho(perfil, atual) {
  const cab = document.getElementById('cabecalho');
  if (!cab) return;
  const links = [];
  if (['admin', 'admin_local', 'gestor', 'auditor'].includes(perfil.papel)) links.push(['index.html', 'Auditar']);
  links.push(['painel.html', 'Gestão']);
  if (perfil.papel !== 'consulta') links.push(['relatorio.html', 'Relatórios']);
  if (['admin', 'admin_local'].includes(perfil.papel)) links.push(['admin.html', 'Admin']);
  links.push(['publico.html', 'Público']);
  trocar(cab,
    h('div', { class: 'marca' }, h('img', { src: CONFIG.LOGO, alt: '' }),
      h('div', null, CONFIG.EMPRESA, h('small', null, CONFIG.NOME_APP))),
    h('nav', null, links.map(([href, txt]) =>
      h('a', { href, class: href === atual ? 'ativo' : null, 'aria-current': href === atual ? 'page' : null }, txt))),
    h('div', { class: 'usuario' },
      h('span', { title: perfil.email }, `${perfil.nome} · ${PAPEIS[perfil.papel]}`),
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
  const mapa = {};
  for (let i = 0; i < caminhos.length; i += 100) {
    const lote = caminhos.slice(i, i + 100);
    const { data } = await sb.storage.from('fotos').createSignedUrls(lote, segundos);
    for (const x of data || []) if (x.signedUrl) mapa[x.path] = x.signedUrl;
  }
  return mapa;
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
export async function mostrarDetalheAuditoria(id) {
  const corpo = h('div', null, carregando());
  abrirModal('Detalhe da auditoria', corpo);
  const [ra, ri, rp] = await Promise.all([
    sb.from('auditorias')
      .select('numero, data_auditoria, tipo_auditoria, responsavel, nota, penalizacao, nota_final, qtd_conforme, qtd_nao_conforme, qtd_na, observacoes, unidades(nome), setores(nome), auditores(nome), respostas(pergunta_id, resultado, observacao, perguntas(ordem, secao, texto))')
      .eq('id', id).maybeSingle(),
    sb.from('imagens').select('pergunta_id, caminho, legenda, criado_em').eq('auditoria_id', id).order('criado_em'),
    sb.from('vw_penalizacoes').select('causas, pontos, nota_minima_regra, classificacao_gatilho, competencia_status').eq('auditoria_id', id),
  ]);
  const a = ra.data;
  if (ra.error || !a) { trocar(corpo, h('p', null, ra.error ? mensagemErro(ra.error) : 'Auditoria não encontrada.')); return; }
  const imagens = ri.data || [];
  const urls = await urlsAssinadas(imagens.map((x) => x.caminho));
  const resp = (a.respostas || []).slice().sort((x, y) => x.perguntas.ordem - y.perguntas.ordem);
  const comConteudo = resp.filter((r) => r.resultado === 'NC' || r.observacao || imagens.some((im) => im.pergunta_id === r.pergunta_id));
  trocar(corpo,
    h('dl', { class: 'dados' },
      h('dt', null, 'Nº'), h('dd', null, String(a.numero)),
      h('dt', null, 'Unidade / setor'), h('dd', null, `${a.unidades?.nome ?? '—'} / ${a.setores?.nome ?? '—'}`),
      h('dt', null, 'Data'), h('dd', null, fmtData(a.data_auditoria)),
      h('dt', null, 'Tipo'), h('dd', null, a.tipo_auditoria),
      h('dt', null, 'Auditor'), h('dd', null, a.auditores?.nome ?? '—'),
      h('dt', null, 'Responsável'), h('dd', null, a.responsavel),
      h('dt', null, 'Nota da auditoria'), h('dd', null, fmtNota(a.nota)),
      h('dt', null, 'Penalizações'), h('dd', null, Number(a.penalizacao) ? fmtPontos(a.penalizacao) : 'Nenhuma'),
      h('dt', null, 'Nota final'), h('dd', { class: classeNota(a.nota_final) }, fmtNota(a.nota_final)),
      h('dt', null, 'Respostas'), h('dd', null, `${a.qtd_conforme} conformes · ${a.qtd_nao_conforme} não conformes · ${a.qtd_na} N/A`)),
    (rp.data || []).length ? h('div', { class: 'penalizacoes' }, h('h3', null, 'Penalização coletiva da unidade'),
      h('ul', null, rp.data.map((p) => h('li', null,
        `−${fmtPontos(p.pontos)}: ${p.classificacao_gatilho.toLowerCase()} abaixo de ${fmtNota(p.nota_minima_regra)} no mês — ${p.causas}`,
        p.competencia_status === 'aberta' ? h('span', { class: 'sutil' }, ' (mês aberto: pode mudar até o fechamento)') : null)))) : null,
    a.observacoes ? h('p', { class: 'comentario' }, 'Observações gerais: ', a.observacoes) : null,
    h('h3', null, `Itens com não conformidade, observação ou foto (${comConteudo.length})`),
    comConteudo.length ? h('ol', { class: 'lista-nc' }, comConteudo.map((r) => h('li', { class: r.resultado === 'NC' ? 'nc' : null },
      h('div', null, h('span', { class: `etiqueta res-${r.resultado}` }, ROTULO_RESULTADO[r.resultado]), ' ',
        h('strong', null, `${r.perguntas.ordem}. `), r.perguntas.texto),
      r.observacao ? h('p', { class: 'comentario' }, r.observacao) : null,
      galeria(imagens.filter((im) => im.pergunta_id === r.pergunta_id), urls))))
      : h('p', { class: 'sutil' }, 'Nenhum.'));
}
