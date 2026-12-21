// Edge Function: cria usuarios e redefine senhas. Roda no servidor do Supabase;
// a chave de servico fica so aqui (variavel automatica), nunca no navegador.
//
// Acoes (administrador geral; administrador local so na(s) sua(s) unidade(s)):
//   criar           { nome, login?, email?, perfil, unidades[], auditor: "novo" | <id> | null }
//                   login -> senha temporaria devolvida ao admin; a pessoa troca no 1o acesso
//                   email -> convite por e-mail (entra com Microsoft ou link)
//   redefinir_senha { usuario_id } -> nova senha temporaria
//
// Deploy:   supabase functions deploy gerenciar-usuario
// Segredos: supabase secrets set SITE_URL=https://seu-app.vercel.app LOGIN_DOMINIO=login.hennings.com.br
import { createClient } from 'npm:@supabase/supabase-js@2';

// SITE_URL = endereco completo do app (ex.: https://usuario.github.io/auditorias-5s/).
// O CORS usa so a origem (protocolo + dominio); o convite por e-mail volta para o endereco completo.
const SITE_URL = Deno.env.get('SITE_URL') ?? '';
const SITE_ORIGEM = (() => { try { return new URL(SITE_URL).origin; } catch { return ''; } })();
const LOGIN_DOMINIO = Deno.env.get('LOGIN_DOMINIO') ?? 'login.hennings.com.br';
const PERFIS = ['admin', 'admin_local', 'gestor', 'auditor', 'leitor', 'consulta'];
const PERFIS_ADMIN_LOCAL = ['gestor', 'auditor', 'leitor'];

const cors = {
  'Access-Control-Allow-Origin': SITE_ORIGEM || 'null',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  Vary: 'Origin',
};
const resposta = (corpo: unknown, status = 200) =>
  new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

// Senha temporaria forte, sem caracteres confusos
function senhaTemporaria() {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
  const bytes = crypto.getRandomValues(new Uint8Array(12));
  return Array.from(bytes, (b) => chars[b % chars.length]).join('');
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return resposta({ erro: 'Metodo nao permitido.' }, 405);

  const url = Deno.env.get('SUPABASE_URL')!;
  const anon = Deno.env.get('SUPABASE_ANON_KEY')!;
  const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const admin = createClient(url, service, { auth: { persistSession: false, autoRefreshToken: false } });

  // 1. Quem chamou e administrador ativo? (confere no Auth e na tabela usuarios)
  const quem = createClient(url, anon, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    auth: { persistSession: false },
  });
  const { data: { user } } = await quem.auth.getUser();
  if (!user) return resposta({ erro: 'Sessao expirada.' }, 401);
  const { data: chamador } = await admin.from('usuarios').select('perfil, ativo').eq('id', user.id).maybeSingle();
  if (!chamador || !chamador.ativo || !['admin', 'admin_local'].includes(chamador.perfil)) return resposta({ erro: 'Acesso negado.' }, 403);
  const geral = chamador.perfil === 'admin';
  const { data: minhas } = await admin.from('usuarios_unidades').select('unidade_id').eq('usuario_id', user.id);
  const minhasUnidades = (minhas ?? []).map((x) => x.unidade_id);

  let corpo: Record<string, unknown>;
  try { corpo = await req.json(); } catch { return resposta({ erro: 'Dados invalidos.' }, 400); }

  // ------------------------------------------------------------------
  if (corpo.acao === 'redefinir_senha') {
    const id = String(corpo.usuario_id ?? '');
    const { data: alvo } = await admin.from('usuarios').select('id, login, perfil').eq('id', id).maybeSingle();
    if (!alvo?.login) return resposta({ erro: 'So usuarios com login tem senha para redefinir.' }, 400);
    if (!geral) {
      const { data: un } = await admin.from('usuarios_unidades').select('unidade_id').eq('usuario_id', id);
      const delas = (un ?? []).map((x) => x.unidade_id);
      if (!PERFIS_ADMIN_LOCAL.includes(alvo.perfil) || !delas.length || delas.some((u) => !minhasUnidades.includes(u))) {
        return resposta({ erro: 'Voce so redefine senhas de usuarios da sua unidade.' }, 403);
      }
    }
    const senha = senhaTemporaria();
    const { error } = await admin.auth.admin.updateUserById(id, { password: senha });
    if (error) return resposta({ erro: 'Nao foi possivel redefinir a senha.' }, 500);
    await admin.from('usuarios').update({ trocar_senha: true }).eq('id', id);
    await admin.from('registro_acoes').insert({ usuario_id: user.id, acao: 'redefiniu senha', tabela: 'usuarios', registro_id: id });
    return resposta({ ok: true, login: alvo.login, senha_temporaria: senha });
  }

  // ------------------------------------------------------------------
  if (corpo.acao !== 'criar') return resposta({ erro: 'Acao invalida.' }, 400);

  const nome = String(corpo.nome ?? '').trim();
  const login = String(corpo.login ?? '').trim().toLowerCase();
  const email = String(corpo.email ?? '').trim().toLowerCase();
  const perfil = String(corpo.perfil ?? '');
  const unidades = Array.isArray(corpo.unidades) ? [...new Set(corpo.unidades.map(Number))].filter(Number.isInteger) : [];
  const auditor = corpo.auditor ?? null;

  if (nome.length < 2 || nome.length > 120) return resposta({ erro: 'Informe o nome.' }, 400);
  if (!PERFIS.includes(perfil)) return resposta({ erro: 'Escolha o perfil de acesso.' }, 400);
  if (!login && !email) return resposta({ erro: 'Informe o usuario (login) ou o e-mail.' }, 400);
  if (login && !/^[a-z0-9][a-z0-9._-]{2,39}$/.test(login)) {
    return resposta({ erro: 'Usuario invalido: use letras minusculas, numeros, ponto, hifen ou sublinhado (3 a 40).' }, 400);
  }
  if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return resposta({ erro: 'E-mail invalido.' }, 400);
  if (['admin_local', 'gestor', 'auditor', 'leitor'].includes(perfil) && unidades.length === 0) {
    return resposta({ erro: 'Escolha ao menos uma unidade.' }, 400);
  }
  if (!geral && (!PERFIS_ADMIN_LOCAL.includes(perfil) || unidades.some((u) => !minhasUnidades.includes(u)))) {
    return resposta({ erro: 'Voce so cria gestores, auditores e leitores da sua unidade.' }, 403);
  }
  if (unidades.length) {
    const { data: ex } = await admin.from('unidades').select('id').in('id', unidades);
    if ((ex ?? []).length !== unidades.length) return resposta({ erro: 'Unidade inexistente.' }, 400);
  }
  if (login) {
    const { data: ja } = await admin.from('usuarios').select('id').eq('login', login).maybeSingle();
    if (ja) return resposta({ erro: 'Este usuario ja existe.' }, 400);
  }

  // 2. Cria o login no Auth (senha criptografada pelo Supabase)
  let novoId: string;
  let senha: string | null = null;
  if (login) {
    senha = senhaTemporaria();
    const { data, error } = await admin.auth.admin.createUser({
      email: `${login}@${LOGIN_DOMINIO}`, password: senha, email_confirm: true, user_metadata: { full_name: nome },
    });
    if (error || !data.user) return resposta({ erro: 'Nao foi possivel criar o usuario.' }, 400);
    novoId = data.user.id;
  } else {
    const { data, error } = await admin.auth.admin.inviteUserByEmail(email, { redirectTo: SITE_URL || undefined, data: { full_name: nome } });
    if (error || !data.user) {
      return resposta({ erro: /already|registered|exists/i.test(error?.message ?? '') ? 'Este e-mail ja esta cadastrado.' : 'Nao foi possivel enviar o convite.' }, 400);
    }
    novoId = data.user.id;
  }

  // 3. Cadastro do usuario, unidades e auditor
  const desfazer = async (msg: string) => {
    await admin.from('usuarios').delete().eq('id', novoId);
    await admin.auth.admin.deleteUser(novoId);
    return resposta({ erro: msg }, 500);
  };
  const { error: e1 } = await admin.from('usuarios').insert({
    id: novoId, nome, login: login || null, email: email || null, perfil, trocar_senha: Boolean(login),
  });
  if (e1) return await desfazer('Nao foi possivel gravar o usuario.');
  if (!['admin', 'consulta'].includes(perfil) && unidades.length) {
    const { error: e2 } = await admin.from('usuarios_unidades').insert(unidades.map((u) => ({ usuario_id: novoId, unidade_id: u })));
    if (e2) return await desfazer('Nao foi possivel gravar as unidades.');
  }
  let auditorId: number | null = null;
  if (auditor === 'novo') {
    const { data: au } = await admin.from('auditores').insert({ nome, usuario_id: novoId }).select('id').single();
    auditorId = au?.id ?? null;
  } else if (auditor !== null && Number.isInteger(Number(auditor))) {
    const { data: au } = await admin.from('auditores').update({ usuario_id: novoId }).eq('id', Number(auditor)).is('usuario_id', null).select('id').maybeSingle();
    auditorId = au?.id ?? null;
  }
  // auditor passa a ser autorizado nas unidades do usuario
  if (auditorId && unidades.length) {
    await admin.from('auditores_unidades').upsert(unidades.map((u) => ({ auditor_id: auditorId, unidade_id: u })), { ignoreDuplicates: true });
  }
  await admin.from('registro_acoes').insert({
    usuario_id: user.id, acao: 'criou usuario', tabela: 'usuarios', registro_id: novoId, detalhes: { nome, login, email, perfil },
  });

  return resposta({ ok: true, login: login || null, senha_temporaria: senha });
});
