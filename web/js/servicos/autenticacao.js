// =====================================================================
// SERVICO DE AUTENTICACAO
// Login por usuario (nome + cracha) e senha, conta Microsoft ou link por
// e-mail. O provedor ativo (AUTH_PROVIDER) faz o trabalho; as telas nao
// sabem qual e.
// =====================================================================
import { CONFIG } from '../config.js';
import { adaptadorAutenticacao as auth, pronto } from '../infra/provedores.js';

/** Usuario digitado -> identificador interno (nao e um e-mail real). */
export function identificadorDoLogin(usuario) {
  const u = String(usuario || '').trim().toLowerCase();
  return u.includes('@') ? u : `${u}@${CONFIG.LOGIN_DOMINIO}`;
}

export const autenticacao = {
  async sessao() { await pronto; return auth.sessao(); },
  async entrarComSenha(usuario, senha) { await pronto; return auth.entrarComSenha(identificadorDoLogin(usuario), senha); },
  async entrarComMicrosoft(retorno) { await pronto; return auth.entrarComProvedor('microsoft', retorno); },
  async enviarLinkAcesso(email, retorno) { await pronto; return auth.enviarLinkAcesso(String(email).trim(), retorno); },
  async trocarSenha(nova) { await pronto; return auth.trocarSenha(nova); },
  async sair() { await pronto; return auth.sair(); },
  async aoSair(callback) { await pronto; return auth.aoMudarSessao((ev) => { if (ev === 'saiu') callback(); }); },
};
