// =====================================================================
// ADAPTADOR SUPABASE (primeiro provedor; nao e dependencia definitiva)
// Unico lugar do front que conhece a biblioteca supabase-js.
// Implementa os tres contratos de infra/contrato.js: dados, arquivos e autenticacao.
// =====================================================================
import { ErroDados } from '../contrato.js';

let cliente = null;
let config = null;
let carregando = null;

// A biblioteca so e carregada quando este provedor esta ativo.
function carregarBiblioteca() {
  if (window.supabase?.createClient) return Promise.resolve();
  if (!carregando) {
    carregando = new Promise((ok, falha) => {
      const s = document.createElement('script');
      s.src = 'vendor/supabase.js';
      s.onload = () => ok();
      s.onerror = () => falha(new ErroDados('sem_conexao', 'Não foi possível carregar o módulo de dados.'));
      document.head.appendChild(s);
    });
  }
  return carregando;
}

async function iniciar(cfg) {
  if (cliente) return cliente;
  config = cfg;
  await carregarBiblioteca();
  cliente = window.supabase.createClient(cfg.DATABASE_URL, cfg.DATABASE_PUBLIC_KEY, {
    db: { schema: cfg.DATABASE_SCHEMA || 'public' },
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: 'pkce' },
  });
  return cliente;
}

// ---------------------------------------------------------------------
// Erros: traduz o erro do fornecedor para ErroDados
// ---------------------------------------------------------------------
function normalizar(e) {
  if (!e) return null;
  if (e instanceof ErroDados) return e;
  const m = e.message || e.error_description || e.msg || String(e);
  const cod = e.code || '';
  let codigo = 'desconhecido';
  if (cod === 'user_banned' || /user is banned/i.test(m)) codigo = 'acesso_bloqueado';
  else if (cod === '42501' || /permission denied|row-level security/i.test(m)) codigo = 'sem_permissao';
  else if (/JWT|expired|401/i.test(m) || cod === 'PGRST301') codigo = 'sessao_expirada';
  else if (/Failed to fetch|NetworkError|network/i.test(m)) codigo = 'sem_conexao';
  else if (cod === 'PGRST116') codigo = 'nao_encontrado';
  else if (cod === '23505') codigo = 'conflito';
  else if (cod === 'P0001' || cod.startsWith('23')) codigo = 'regra';
  return new ErroDados(codigo, m, { fornecedor: 'supabase', codigoOriginal: cod || null });
}

// ---------------------------------------------------------------------
// Dados: traduz a descricao neutra para o PostgREST
// ---------------------------------------------------------------------
const MAPA_OP = { igual: 'eq', diferente: 'neq', maior: 'gt', maiorIgual: 'gte', menor: 'lt', menorIgual: 'lte', em: 'in' };

async function executarConsulta(d) {
  try {
    await iniciar(config);
    const t = cliente.from(d.recurso);
    let q;
    if (d.operacao === 'ler') q = t.select(d.campos);
    else if (d.operacao === 'inserir') q = t.insert(d.valores);
    else if (d.operacao === 'atualizar') q = t.update(d.valores);
    else if (d.operacao === 'excluir') q = t.delete();
    else throw new ErroDados('regra', `Operação desconhecida: ${d.operacao}`);
    if (d.operacao !== 'ler' && d.retornar) q = q.select(d.retornar);

    for (const f of d.filtros) {
      if (f.op === 'nulo') q = q.is(f.campo, null);
      else if (MAPA_OP[f.op]) q = q[MAPA_OP[f.op]](f.campo, f.valor);
      else throw new ErroDados('regra', `Operador não suportado: ${f.op}`);
    }
    for (const o of d.ordem) q = q.order(o.campo, { ascending: !o.desc });
    if (d.limite) q = q.limit(d.limite);
    if (d.faixa) q = q.range(d.faixa.de, d.faixa.ate);
    if (d.cardinalidade === 'um') q = q.single();
    else if (d.cardinalidade === 'talvezUm') q = q.maybeSingle();

    const { data, error } = await q;
    return { data: data ?? null, error: normalizar(error) };
  } catch (e) {
    return { data: null, error: normalizar(e) };
  }
}

// Operacoes de negocio executadas no servidor (funcoes do banco)
async function executarOperacao(nome, parametros) {
  try {
    await iniciar(config);
    const { data, error } = await cliente.rpc(nome, parametros || {});
    return { data: data ?? null, error: normalizar(error) };
  } catch (e) {
    return { data: null, error: normalizar(e) };
  }
}

// Servicos de servidor (Edge Functions): criacao de usuarios, senhas
async function chamarServico(nome, corpo) {
  try {
    await iniciar(config);
    const { data, error } = await cliente.functions.invoke(nome, { body: corpo });
    if (error) {
      let msg = error.message;
      try { const det = await error.context?.json?.(); if (det?.erro) msg = det.erro; } catch { /* sem corpo */ }
      return { data: null, error: normalizar({ message: msg }) };
    }
    return { data, error: null };
  } catch (e) {
    return { data: null, error: normalizar(e) };
  }
}

export const dados = { iniciar, executarConsulta, executarOperacao, chamarServico };

// ---------------------------------------------------------------------
// Arquivos (Supabase Storage)
// ---------------------------------------------------------------------
export const arquivos = {
  // bucket opcional: sem ele, o bucket das fotos de evidencia (config.STORAGE_BUCKET)
  async enviar(caminho, blob, tipo, bucket) {
    await iniciar(config);
    const { error } = await cliente.storage.from(bucket || config.STORAGE_BUCKET).upload(caminho, blob, { contentType: tipo, upsert: false });
    // Arquivo ja enviado (reenvio apos falha) nao e erro
    if (error && !/exists|duplicate|409/i.test(`${error.message} ${error.statusCode ?? ''}`)) return { error: normalizar(error) };
    return { error: null };
  },
  async urlsTemporarias(caminhos, segundos, bucket) {
    await iniciar(config);
    const mapa = {};
    for (let i = 0; i < caminhos.length; i += 100) {
      const lote = caminhos.slice(i, i + 100);
      const { data } = await cliente.storage.from(bucket || config.STORAGE_BUCKET).createSignedUrls(lote, segundos);
      for (const x of data || []) if (x.signedUrl) mapa[x.path] = x.signedUrl;
    }
    return mapa;
  },
  async excluir(caminhos) {
    await iniciar(config);
    const { error } = await cliente.storage.from(config.STORAGE_BUCKET).remove(caminhos);
    return { error: normalizar(error) };
  },
};

// ---------------------------------------------------------------------
// Autenticacao (Supabase Auth)
// ---------------------------------------------------------------------
export const autenticacao = {
  async sessao() {
    await iniciar(config);
    const { data } = await cliente.auth.getSession();
    return data.session ? { usuarioId: data.session.user.id } : null;
  },
  async entrarComSenha(identificador, senha) {
    await iniciar(config);
    const { error } = await cliente.auth.signInWithPassword({ email: identificador, password: senha });
    return { error: normalizar(error) };
  },
  async entrarComProvedor(provedor, retorno) {
    await iniciar(config);
    const nome = provedor === 'microsoft' ? 'azure' : provedor;
    const { error } = await cliente.auth.signInWithOAuth({ provider: nome, options: { scopes: 'email openid profile', redirectTo: retorno } });
    return { error: normalizar(error) };
  },
  async enviarLinkAcesso(email, retorno) {
    await iniciar(config);
    const { error } = await cliente.auth.signInWithOtp({ email, options: { shouldCreateUser: false, emailRedirectTo: retorno } });
    return { error: normalizar(error) };
  },
  async trocarSenha(nova) {
    await iniciar(config);
    const { error } = await cliente.auth.updateUser({ password: nova });
    return { error: normalizar(error) };
  },
  async sair() {
    await iniciar(config);
    await cliente.auth.signOut();
  },
  async aoMudarSessao(callback) {
    await iniciar(config);
    cliente.auth.onAuthStateChange((evento) => callback(evento === 'SIGNED_OUT' ? 'saiu' : 'mudou'));
  },
};
