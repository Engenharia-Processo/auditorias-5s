// Edge Function: cria usuarios e redefine senhas. Roda no servidor do Supabase;
// a chave de servico fica so aqui (variavel automatica), nunca no navegador.
//
// Acoes (v1.4: quem pode e decidido no banco, pela funcao pode_gerenciar_usuario,
// com o token de quem chamou; inicialmente so o administrador principal):
//   criar           { nome, login?, email?, perfil: analista|auditor|agente, unidades[], auditor: "novo" | <id> | null, senha?,
//                     unidade_trabalho?, setor_trabalho? (obrigatorios para Auditor e Agente 5S) }
//                   precisa de Usuarios e acessos > Cadastrar (e > Administrar para liberar unidades)
//                   login -> senha inicial (digitada pelo admin ou gerada) devolvida ao admin; a pessoa troca no 1o acesso
//                   email -> convite por e-mail (entra com Microsoft ou link)
//                   o usuario nasce sem permissoes; o admin marca as permissoes em seguida (admin_salvar_usuario)
//   redefinir_senha { usuario_id } -> nova senha temporaria (Usuarios e acessos > Editar; nunca a do Administrador Mestre)
//
// Deploy:   supabase functions deploy gerenciar-usuario
// Segredos: supabase secrets set SITE_URL=https://seu-app.vercel.app LOGIN_DOMINIO=login.hennings.com.br
import { createClient } from 'npm:@supabase/supabase-js@2';

// SITE_URL = endereco completo do app (ex.: https://usuario.github.io/auditorias-5s/).
// O CORS usa so a origem (protocolo + dominio); o convite por e-mail volta para o endereco completo.
const SITE_URL = Deno.env.get('SITE_URL') ?? '';
const SITE_ORIGEM = (() => { try { return new URL(SITE_URL).origin; } catch { return ''; } })();
const LOGIN_DOMINIO = Deno.env.get('LOGIN_DOMINIO') ?? 'login.hennings.com.br';
const PERFIS = ['analista', 'auditor', 'agente'];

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

  // 1. Quem chamou esta ativo? As permissoes sao conferidas no banco com o token dele.
  const quem = createClient(url, anon, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    auth: { persistSession: false },
  });
  const { data: { user } } = await quem.auth.getUser();
  if (!user) return resposta({ erro: 'Sessao expirada.' }, 401);
  const pode = async (acao: string, alvo: string | null, unidades: number[]) => {
    const { data, error } = await quem.rpc('pode_gerenciar_usuario', { p_acao: acao, p_alvo: alvo, p_unidades: unidades });
    return !error && data === true;
  };

  let corpo: Record<string, unknown>;
  try { corpo = await req.json(); } catch { return resposta({ erro: 'Dados invalidos.' }, 400); }

  // ------------------------------------------------------------------
  if (corpo.acao === 'redefinir_senha') {
    const id = String(corpo.usuario_id ?? '');
    if (!(await pode('redefinir_senha', id, []))) {
      return resposta({ erro: 'Sem permissao para redefinir a senha deste usuario. Fale com o administrador principal.' }, 403);
    }
    const { data: alvo } = await admin.from('usuarios').select('id, login').eq('id', id).maybeSingle();
    if (!alvo?.login) return resposta({ erro: 'So usuarios com login tem senha para redefinir.' }, 400);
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
  const senhaInformada = corpo.senha === undefined || corpo.senha === null ? '' : String(corpo.senha);
  const unidadeTrabalho = corpo.unidade_trabalho === undefined || corpo.unidade_trabalho === null ? null : Number(corpo.unidade_trabalho);
  const setorTrabalho = corpo.setor_trabalho === undefined || corpo.setor_trabalho === null ? null : Number(corpo.setor_trabalho);

  if (nome.length < 2 || nome.length > 120) return resposta({ erro: 'Informe o nome.' }, 400);
  if (!login && !email) return resposta({ erro: 'Informe o usuario (login) ou o e-mail.' }, 400);
  if (login && !/^[a-z0-9][a-z0-9._-]{2,39}$/.test(login)) {
    return resposta({ erro: 'Usuario invalido: use letras minusculas, numeros, ponto, hifen ou sublinhado (3 a 40).' }, 400);
  }
  if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return resposta({ erro: 'E-mail invalido.' }, 400);
  if (!PERFIS.includes(perfil)) return resposta({ erro: 'Escolha o tipo: Analista, Auditor ou Agente 5S.' }, 400);
  if (perfil !== 'analista') {
    if (!Number.isInteger(unidadeTrabalho) || !Number.isInteger(setorTrabalho)) return resposta({ erro: 'Informe a unidade e o setor de trabalho.' }, 400);
    const { data: st } = await admin.from('setores').select('id').eq('id', setorTrabalho).eq('unidade_id', unidadeTrabalho).maybeSingle();
    if (!st) return resposta({ erro: 'O setor de trabalho precisa ser da unidade de trabalho.' }, 400);
  }
  if (perfil === 'agente' && auditor !== null) return resposta({ erro: 'Agente 5S nao e vinculado a um auditor.' }, 400);
  if (senhaInformada && (senhaInformada.length < 8 || senhaInformada.length > 72 || !/[A-Za-z]/.test(senhaInformada) || !/[0-9]/.test(senhaInformada))) {
    return resposta({ erro: 'Senha inicial: de 8 a 72 caracteres, com letras e numeros.' }, 400);
  }
  if (!(await pode('criar', null, unidades))) {
    return resposta({ erro: 'Sem permissao para criar usuarios ou liberar estas unidades. Fale com o administrador principal.' }, 403);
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
    senha = senhaInformada || senhaTemporaria();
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
    unidade_trabalho_id: perfil === 'analista' ? null : unidadeTrabalho, setor_trabalho_id: perfil === 'analista' ? null : setorTrabalho,
  });
  if (e1) return await desfazer('Nao foi possivel gravar o usuario.');
  if (unidades.length) {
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

  return resposta({ ok: true, login: login || null, senha_temporaria: senha, usuario_id: novoId, auditor_id: auditorId });
});
