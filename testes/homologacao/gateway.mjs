// =====================================================================
// REPLICA LOCAL DO SUPABASE PARA HOMOLOGACAO (nao usar em producao)
//
// Atende o app EXATAMENTE como o Supabase atenderia, sobre o PostgreSQL de
// testes com todas as migrations, para que os testes de ponta a ponta usem
// banco, permissoes (RLS), funcoes, fotos e login REAIS, sem respostas falsas:
//   /rest/v1/*       subconjunto do PostgREST usado pelo app e pela funcao
//                    (select com relacoes aninhadas, filtros, ordem, paginas,
//                    insert/update/delete/upsert, rpc), executado com o papel
//                    e as claims do usuario do token (RLS valendo)
//   /auth/v1/*       login por senha (bcrypt no banco), sessao JWT, troca de
//                    senha, link por e-mail (registrado), admin de usuarios
//   /storage/v1/*    envio de fotos (politicas do storage valendo), links
//                    temporarios assinados, download com chave de servico
//   /functions/v1/gerenciar-usuario  o CODIGO REAL da Edge Function
//                    (supabase/functions/gerenciar-usuario/index.ts) rodando
//                    no Node com um adaptador minimo de Deno.env/Deno.serve
// Uso: node testes/homologacao/gateway.mjs   (variaveis: ver iniciar.sh)
// =====================================================================
import http from 'node:http';
import { createHmac, randomBytes, randomUUID, timingSafeEqual } from 'node:crypto';
import { mkdirSync, writeFileSync, readFileSync, existsSync, appendFileSync, unlinkSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';
import { build } from 'esbuild';

const AQUI = dirname(fileURLToPath(import.meta.url));
const RAIZ = resolve(AQUI, '../..');
const PORTA = Number(process.env.PORTA_GATEWAY || 54321);
const BASE = `http://127.0.0.1:${PORTA}`;
const SEGREDO = process.env.JWT_SEGREDO || 'homologacao-local-segredo-jwt-com-32-caracteres';
const PASTA_FOTOS = process.env.PASTA_FOTOS || '/tmp/homologacao-storage';
const LOG_EMAILS = process.env.LOG_EMAILS || '/tmp/homologacao-emails.log';
const pool = new pg.Pool({ connectionString: process.env.HOMOLOGACAO_DB || 'postgresql://postgres@/testes?host=/tmp&port=5433', max: 10 });
pg.types.setTypeParser(20, (v) => Number(v));      // bigint como numero (como o PostgREST em JSON)
pg.types.setTypeParser(1700, (v) => Number(v));    // numeric como numero
pg.types.setTypeParser(1082, (v) => v);            // date como texto AAAA-MM-DD
mkdirSync(PASTA_FOTOS, { recursive: true });

// ---------------------------------------------------------------------
// JWT HS256
// ---------------------------------------------------------------------
const b64 = (o) => Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url');
export function assinar(payload) {
  const cab = b64({ alg: 'HS256', typ: 'JWT' }); const corpo = b64(payload);
  return `${cab}.${corpo}.${createHmac('sha256', SEGREDO).update(`${cab}.${corpo}`).digest('base64url')}`;
}
function verificar(token) {
  const [c, p, s] = String(token || '').split('.');
  if (!s) return null;
  const esperado = createHmac('sha256', SEGREDO).update(`${c}.${p}`).digest('base64url');
  if (esperado.length !== s.length || !timingSafeEqual(Buffer.from(esperado), Buffer.from(s))) return null;
  const dados = JSON.parse(Buffer.from(p, 'base64url').toString());
  if (dados.exp && dados.exp < Date.now() / 1000) return null;
  return dados;
}
export const CHAVE_ANON = assinar({ role: 'anon', iss: 'homologacao' });
export const CHAVE_SERVICO = assinar({ role: 'service_role', iss: 'homologacao' });

function credencial(req) {
  const tok = (req.headers.authorization || '').replace(/^Bearer /i, '') || req.headers.apikey;
  const c = verificar(tok);
  return c || null;
}

// ---------------------------------------------------------------------
// Execucao no banco com o papel do token (igual ao PostgREST)
// ---------------------------------------------------------------------
async function comoPapel(claims, fn) {
  const cli = await pool.connect();
  try {
    await cli.query('begin');
    const papel = ['anon', 'authenticated', 'service_role'].includes(claims?.role) ? claims.role : 'anon';
    await cli.query(`set local role ${papel}`);
    await cli.query("select set_config('request.jwt.claims', $1, true)", [JSON.stringify(claims || { role: 'anon' })]);
    const r = await fn(cli);
    await cli.query('commit');
    return r;
  } catch (e) { await cli.query('rollback').catch(() => {}); throw e; } finally { cli.release(); }
}

function erroPg(res, e) {
  const codigo = e.code || 'PGRST000';
  let status = 400;
  if (codigo === '42501') status = 403;
  else if (codigo === '23505') status = 409;
  else if (codigo === 'PGRST116') status = 406;
  else if (codigo === '42P01' || codigo === '42883') status = 404;
  enviar(res, status, { code: codigo, message: e.message, details: e.detail || null, hint: e.hint || null });
}
function enviar(res, status, corpo, cab = {}) {
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', ...cab });
  res.end(corpo === undefined ? '' : JSON.stringify(corpo));
}

// ---------------------------------------------------------------------
// PostgREST (subconjunto)
// ---------------------------------------------------------------------
const ident = (s) => {
  if (!/^[a-z_][a-z0-9_]*$/i.test(s)) throw Object.assign(new Error(`identificador invalido: ${s}`), { code: 'PGRST100' });
  return `"${s}"`;
};
let cacheFks = null;
async function fks() {
  if (cacheFks) return cacheFks;
  const { rows } = await pool.query(`select c.conrelid::regclass::text filho, c.confrelid::regclass::text pai,
    array(select a.attname::text from unnest(c.conkey) with ordinality k(n, i) join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.n order by k.i) cf,
    array(select a.attname::text from unnest(c.confkey) with ordinality k(n, i) join pg_attribute a on a.attrelid = c.confrelid and a.attnum = k.n order by k.i) cp
    from pg_constraint c where c.contype = 'f' and c.connamespace = 'public'::regnamespace`);
  cacheFks = rows;
  return rows;
}

// "a, b, rel(c, d, sub(e))" -> arvore
function lerSelect(s) {
  const itens = []; let prof = 0; let atual = '';
  for (const ch of s) {
    if (ch === '(') prof++;
    if (ch === ')') prof--;
    if (ch === ',' && prof === 0) { itens.push(atual.trim()); atual = ''; } else atual += ch;
  }
  if (atual.trim()) itens.push(atual.trim());
  return itens.map((it) => {
    const m = it.match(/^([a-z_][a-z0-9_]*)(?:!([a-z0-9_]+))?\s*\((.*)\)$/is);
    if (m) return { rel: m[1], filhos: lerSelect(m[3]) };
    const [alias, col] = it.includes(':') ? it.split(':') : [null, it];
    return { col: col.trim(), alias: alias && alias.trim() };
  });
}

async function projecao(tabela, apelido, arvore, prof = 0) {
  const partes = [];
  const relacoes = await fks();
  for (const it of arvore) {
    if (it.col) {
      if (it.col === '*') partes.push(`${apelido}.*`);
      else partes.push(`${apelido}.${ident(it.col)}${it.alias ? ` as ${ident(it.alias)}` : ''}`);
      continue;
    }
    const sub = `t${prof + 1}`;
    const filhoDe = relacoes.find((f) => f.filho === it.rel && f.pai === tabela);  // rel aponta para tabela: um-para-muitos
    const paiDe = relacoes.find((f) => f.filho === tabela && f.pai === it.rel);    // tabela aponta para rel: muitos-para-um
    const inner = await projecao(it.rel, sub, it.filhos, prof + 1);
    if (paiDe) {
      const cond = paiDe.cf.map((c, i) => `${sub}.${ident(paiDe.cp[i])} = ${apelido}.${ident(c)}`).join(' and ');
      partes.push(`(select row_to_json(_x) from (select ${inner} from public.${ident(it.rel)} ${sub} where ${cond}) _x) as ${ident(it.rel)}`);
    } else if (filhoDe) {
      const cond = filhoDe.cf.map((c, i) => `${sub}.${ident(c)} = ${apelido}.${ident(filhoDe.cp[i])}`).join(' and ');
      partes.push(`(select coalesce(json_agg(_x), '[]'::json) from (select ${inner} from public.${ident(it.rel)} ${sub} where ${cond}) _x) as ${ident(it.rel)}`);
    } else {
      throw Object.assign(new Error(`Could not find a relationship between '${tabela}' and '${it.rel}'`), { code: 'PGRST200' });
    }
  }
  return partes.join(', ');
}

const OPS = { eq: '=', neq: '<>', gt: '>', gte: '>=', lt: '<', lte: '<=' };
function filtros(params, apelido, valores) {
  const cond = [];
  for (const [chave, v] of params) {
    if (['select', 'order', 'limit', 'offset', 'on_conflict', 'columns'].includes(chave)) continue;
    const m = String(v).match(/^(not\.)?(eq|neq|gt|gte|lt|lte|in|is)\.(.*)$/s);
    if (!m) throw Object.assign(new Error(`filtro invalido: ${chave}=${v}`), { code: 'PGRST100' });
    const [, nao, op, val] = m;
    let expr;
    if (op === 'is') expr = `${apelido}.${ident(chave)} is ${val === 'null' ? 'null' : val === 'true' ? 'true' : 'false'}`;
    else if (op === 'in') {
      const lista = val.replace(/^\(|\)$/g, '').split(',').map((x) => x.replace(/^"|"$/g, '')).filter((x) => x !== '');
      valores.push(lista); expr = `${apelido}.${ident(chave)}::text = any($${valores.length}::text[])`;
    } else { valores.push(val); expr = `${apelido}.${ident(chave)} ${OPS[op]} $${valores.length}`; }
    cond.push(nao ? `not (${expr})` : expr);
  }
  return cond.length ? ` where ${cond.join(' and ')}` : '';
}
function ordem(params, apelido) {
  const o = params.get('order');
  if (!o) return '';
  return ' order by ' + o.split(',').map((x) => {
    const [c, dir, nulls] = x.split('.');
    return `${apelido}.${ident(c)} ${dir === 'desc' ? 'desc' : 'asc'}${nulls === 'nullsfirst' ? ' nulls first' : nulls === 'nullslast' ? ' nulls last' : ''}`;
  }).join(', ');
}

async function rest(req, res, caminho, params, corpo) {
  const claims = credencial(req);
  if (!claims) return enviar(res, 401, { code: 'PGRST301', message: 'JWT invalido ou expirado' });
  const prefer = req.headers.prefer || '';
  const umObjeto = (req.headers.accept || '').includes('vnd.pgrst.object');
  try {
    // ---- RPC
    if (caminho.startsWith('rpc/')) {
      const nome = caminho.slice(4);
      const { rows: [info] } = await pool.query(`select p.proretset, t.typtype, t.typname, coalesce(p.proargnames, '{}') nomes, p.proargmodes modos
        from pg_proc p join pg_type t on t.oid = p.prorettype where p.pronamespace = 'public'::regnamespace and p.proname = $1 limit 1`, [nome]);
      if (!info) return enviar(res, 404, { code: 'PGRST202', message: `Could not find the function public.${nome}` });
      const args = corpo && typeof corpo === 'object' ? corpo : {};
      const valores = []; const lista = [];
      // como o PostgREST: argumento json/jsonb recebe o JSON (inclusive listas); os demais, o valor
      const { rows: tiposArg } = await pool.query(`select unnest(p.proargnames) nome, unnest(p.proargtypes::regtype[]::text[]) tipo
        from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = $1`, [nome]);
      const json = new Set(tiposArg.filter((t) => ['json', 'jsonb'].includes(t.tipo)).map((t) => t.nome));
      for (const [k, v] of Object.entries(args)) {
        valores.push(v !== null && typeof v === 'object' && (!Array.isArray(v) || json.has(k)) ? JSON.stringify(v) : v);
        lista.push(`${ident(k)} => $${valores.length}`);
      }
      const chamada = `public.${ident(nome)}(${lista.join(', ')})`;
      const tabela = info.proretset || info.typtype === 'c' || (info.modos || []).includes('t');
      const r = await comoPapel(claims, (cli) => cli.query(tabela ? `select * from ${chamada}` : `select ${chamada} as v`, valores));
      if (info.typname === 'void') return enviar(res, 200, null);
      if (tabela) return enviar(res, 200, info.proretset || (info.modos || []).includes('t') ? r.rows : r.rows[0] ?? null);
      return enviar(res, 200, r.rows[0]?.v ?? null);
    }

    const tabela = caminho;
    ident(tabela);
    const valores = [];
    // ---- leitura
    if (req.method === 'GET' || req.method === 'HEAD') {
      const proj = await projecao(tabela, 't0', lerSelect(params.get('select') || '*'));
      let sql = `select ${proj} from public.${ident(tabela)} t0${filtros(params, 't0', valores)}${ordem(params, 't0')}`;
      if (params.get('limit')) sql += ` limit ${Number(params.get('limit'))}`;
      if (params.get('offset')) sql += ` offset ${Number(params.get('offset'))}`;
      const r = await comoPapel(claims, (cli) => cli.query(sql, valores));
      if (umObjeto) {
        if (r.rows.length !== 1) return enviar(res, 406, { code: 'PGRST116', message: 'JSON object requested, multiple (or no) rows returned', details: `The result contains ${r.rows.length} rows` });
        return enviar(res, 200, r.rows[0]);
      }
      return enviar(res, 200, r.rows, { 'Content-Range': `0-${Math.max(r.rows.length - 1, 0)}/*` });
    }
    const retornar = prefer.includes('return=representation');
    const proj = retornar ? await projecao(tabela, 't0', lerSelect(params.get('select') || '*')) : null;
    let sql;
    if (req.method === 'POST') {
      const linhas = Array.isArray(corpo) ? corpo : [corpo];
      const cols = [...new Set(linhas.flatMap((l) => Object.keys(l)))];
      valores.push(JSON.stringify(linhas));
      const conflito = prefer.includes('resolution=ignore-duplicates') ? ' on conflict do nothing' : prefer.includes('resolution=merge-duplicates') && params.get('on_conflict')
        ? ` on conflict (${params.get('on_conflict').split(',').map(ident).join(', ')}) do update set ${cols.map((c) => `${ident(c)} = excluded.${ident(c)}`).join(', ')}` : '';
      sql = `with t0 as (insert into public.${ident(tabela)} (${cols.map(ident).join(', ')}) select ${cols.map(ident).join(', ')} from json_populate_recordset(null::public.${ident(tabela)}, $1::json)${conflito} returning *) select ${proj || '1'} from t0`;
    } else if (req.method === 'PATCH') {
      const cols = Object.keys(corpo || {});
      valores.push(JSON.stringify(corpo));
      const onde = filtros(params, 'x', valores);
      sql = `with t0 as (update public.${ident(tabela)} x set (${cols.map(ident).join(', ')}) = (select ${cols.map(ident).join(', ')} from json_populate_record(null::public.${ident(tabela)}, $1::json))${cols.length === 1 ? '' : ''}${onde} returning x.*) select ${proj || '1'} from t0`;
      if (cols.length === 1) sql = sql.replace(`set (${ident(cols[0])}) = (select`, `set ${ident(cols[0])} = (select`);
    } else if (req.method === 'DELETE') {
      sql = `with t0 as (delete from public.${ident(tabela)} x${filtros(params, 'x', valores)} returning x.*) select ${proj || '1'} from t0`;
    } else return enviar(res, 405, { message: 'metodo nao suportado' });
    const r = await comoPapel(claims, (cli) => cli.query(sql, valores));
    if (!retornar) return enviar(res, req.method === 'POST' ? 201 : 204, undefined);
    if (umObjeto) {
      if (r.rows.length !== 1) return enviar(res, 406, { code: 'PGRST116', message: 'JSON object requested, multiple (or no) rows returned' });
      return enviar(res, 201, r.rows[0]);
    }
    return enviar(res, 201, r.rows);
  } catch (e) { return erroPg(res, e); }
}

// ---------------------------------------------------------------------
// Auth (GoTrue: subconjunto)
// ---------------------------------------------------------------------
const refreshTokens = new Map();
async function usuarioAuth(id) {
  const { rows: [u] } = await pool.query('select id, email, created_at, last_sign_in_at, raw_user_meta_data from auth.users where id = $1', [id]);
  return u && { id: u.id, aud: 'authenticated', role: 'authenticated', email: u.email, app_metadata: { provider: 'email', providers: ['email'] },
    user_metadata: u.raw_user_meta_data || {}, created_at: u.created_at, last_sign_in_at: u.last_sign_in_at };
}
async function sessao(id) {
  const user = await usuarioAuth(id);
  const exp = Math.floor(Date.now() / 1000) + 3600;
  const access = assinar({ sub: id, role: 'authenticated', aud: 'authenticated', email: user.email, exp });
  const refresh = randomBytes(24).toString('hex');
  refreshTokens.set(refresh, id);
  return { access_token: access, token_type: 'bearer', expires_in: 3600, expires_at: exp, refresh_token: refresh, user };
}
const erroAuth = (res, status, codigo, msg) => enviar(res, status, { code: status, error_code: codigo, msg, error: codigo, error_description: msg });

async function auth(req, res, caminho, params, corpo) {
  try {
    if (caminho === 'token') {
      const tipo = params.get('grant_type');
      if (tipo === 'password') {
        const { rows: [u] } = await pool.query(`select id from auth.users where lower(email) = lower($1) and encrypted_password is not null
          and encrypted_password = crypt($2, encrypted_password)`, [corpo.email || '', corpo.password || '']);
        if (!u) return erroAuth(res, 400, 'invalid_credentials', 'Invalid login credentials');
        // como o Supabase: conta banida (usuario inativo ou bloqueado) nao entra
        const { rows: [b] } = await pool.query('select banned_until > now() as banido from auth.users where id = $1', [u.id]);
        if (b?.banido) return erroAuth(res, 400, 'user_banned', 'User is banned');
        await pool.query('update auth.users set last_sign_in_at = now() where id = $1', [u.id]);
        return enviar(res, 200, await sessao(u.id));
      }
      if (tipo === 'refresh_token') {
        const id = refreshTokens.get(corpo.refresh_token);
        if (!id) return erroAuth(res, 400, 'refresh_token_not_found', 'Invalid Refresh Token');
        refreshTokens.delete(corpo.refresh_token);
        const { rows: [b] } = await pool.query('select banned_until > now() as banido from auth.users where id = $1', [id]);
        if (b?.banido) return erroAuth(res, 400, 'user_banned', 'User is banned');
        return enviar(res, 200, await sessao(id));
      }
      return erroAuth(res, 400, 'unsupported_grant_type', 'grant_type nao suportado');
    }
    if (caminho === 'user') {
      const c = credencial(req);
      if (!c?.sub) return erroAuth(res, 401, 'bad_jwt', 'invalid JWT');
      if (req.method === 'GET') return enviar(res, 200, await usuarioAuth(c.sub));
      if (req.method === 'PUT') {
        if (corpo.password) {
          const { rows: [igual] } = await pool.query('select encrypted_password = crypt($2, encrypted_password) as igual from auth.users where id = $1', [c.sub, corpo.password]);
          if (igual?.igual) return erroAuth(res, 422, 'same_password', 'New password should be different from the old password.');
          await pool.query("update auth.users set encrypted_password = crypt($2, gen_salt('bf')), updated_at = now() where id = $1", [c.sub, corpo.password]);
        }
        return enviar(res, 200, await usuarioAuth(c.sub));
      }
    }
    if (caminho === 'logout') { res.writeHead(204); return res.end(); }
    if (caminho === 'otp') {
      appendFileSync(LOG_EMAILS, `${new Date().toISOString()} link de acesso para ${corpo.email} (create_user=${corpo.create_user})\n`);
      return enviar(res, 200, {});
    }
    if (caminho === 'settings') return enviar(res, 200, { external: { email: true, azure: false }, disable_signup: true });
    if (caminho === 'authorize') return erroAuth(res, 400, 'provider_disabled', 'Provedor Microsoft nao configurado na replica local');
    // ---- admin (so chave de servico)
    if (caminho.startsWith('admin/') || caminho === 'invite') {
      if (credencial(req)?.role !== 'service_role') return erroAuth(res, 403, 'not_admin', 'User not allowed');
      if (caminho === 'admin/users' && req.method === 'POST' || caminho === 'invite') {
        const id = randomUUID();
        await pool.query(`insert into auth.users (id, email, encrypted_password, raw_user_meta_data, created_at)
          values ($1, lower($2), case when $3::text is null then null else crypt($3, gen_salt('bf')) end, $4::jsonb, now())`,
        [id, corpo.email, corpo.password || null, JSON.stringify(corpo.user_metadata || corpo.data || {})]);
        if (caminho === 'invite') appendFileSync(LOG_EMAILS, `${new Date().toISOString()} convite para ${corpo.email}\n`);
        return enviar(res, 200, await usuarioAuth(id));
      }
      const m = caminho.match(/^admin\/users\/([0-9a-f-]{36})$/);
      if (m && req.method === 'PUT') {
        if (corpo.password) await pool.query("update auth.users set encrypted_password = crypt($2, gen_salt('bf')) where id = $1", [m[1], corpo.password]);
        return enviar(res, 200, await usuarioAuth(m[1]));
      }
      if (m && req.method === 'DELETE') { await pool.query('delete from auth.users where id = $1', [m[1]]); return enviar(res, 200, {}); }
      if (m && req.method === 'GET') return enviar(res, 200, await usuarioAuth(m[1]));
    }
    return erroAuth(res, 404, 'not_found', `rota de auth nao suportada: ${caminho}`);
  } catch (e) { return erroAuth(res, 500, 'erro', e.message); }
}

// ---------------------------------------------------------------------
// Storage (subconjunto)
// ---------------------------------------------------------------------
function lerMultipart(buf, tipo) {
  const m = /boundary=(?:"([^"]+)"|([^;]+))/i.exec(tipo || '');
  if (!m) return buf;
  const lim = Buffer.from(`--${m[1] || m[2]}`);
  let pos = buf.indexOf(lim);
  while (pos !== -1) {
    const fimCab = buf.indexOf('\r\n\r\n', pos);
    if (fimCab === -1) break;
    const cab = buf.slice(pos, fimCab).toString();
    const prox = buf.indexOf(lim, fimCab);
    const conteudo = buf.slice(fimCab + 4, prox - 2);
    if (/filename=|content-type: image|application\/octet/i.test(cab) || (/name=""/.test(cab))) return conteudo;
    pos = prox;
  }
  return buf;
}
const tokenFoto = (caminho, exp) => createHmac('sha256', SEGREDO).update(`${caminho}|${exp}`).digest('base64url') + `.${exp}`;
async function storage(req, res, caminho, params, corpoBruto) {
  const claims = credencial(req);
  try {
    // download por link assinado (sem login, como no Supabase)
    let m = caminho.match(/^object\/sign\/([^/]+)\/(.+)$/);
    if (m && req.method === 'GET') {
      const nome = decodeURIComponent(m[2]); const [sig, exp] = String(params.get('token') || '').split('.');
      if (!exp || Number(exp) < Date.now() / 1000 || tokenFoto(nome, exp) !== `${sig}.${exp}`) return enviar(res, 400, { statusCode: '400', error: 'InvalidSignature', message: 'link invalido ou expirado' });
      const arq = join(PASTA_FOTOS, m[1], nome);
      if (!existsSync(arq)) return enviar(res, 404, { statusCode: '404', error: 'not_found', message: 'Object not found' });
      res.writeHead(200, { 'Content-Type': 'image/jpeg', 'Cache-Control': 'private, max-age=300' });
      return res.end(readFileSync(arq));
    }
    // envio de foto sem login (papel anon; as politicas do storage decidem, como no Supabase)
    const envioAnonimo = !claims && /^object\/[^/]+\/.+$/.test(caminho) && !caminho.startsWith('object/sign/') && (req.method === 'POST' || req.method === 'PUT');
    if (!claims && !envioAnonimo) return enviar(res, 401, { statusCode: '401', error: 'Unauthorized', message: 'token ausente ou invalido' });
    if (m && req.method === 'POST') { // um link
      return assinarLinks(res, claims, m[1], [decodeURIComponent(m[2])], JSON.parse(corpoBruto.toString() || '{}').expiresIn, true);
    }
    m = caminho.match(/^object\/sign\/([^/]+)$/);
    if (m && req.method === 'POST') {
      const c = JSON.parse(corpoBruto.toString() || '{}');
      return assinarLinks(res, claims, m[1], c.paths || [], c.expiresIn);
    }
    m = caminho.match(/^object\/([^/]+)\/(.+)$/);
    if (m) {
      const bucket = m[1]; const nome = decodeURIComponent(m[2]); const arq = join(PASTA_FOTOS, bucket, nome);
      if (req.method === 'POST' || req.method === 'PUT') {
        const conteudo = lerMultipart(corpoBruto, req.headers['content-type']);
        try {
          await comoPapel(claims, (cli) => cli.query(`insert into storage.objects (bucket_id, name, owner, metadata) values ($1, $2, $3, jsonb_build_object('size', $4::int, 'mimetype', 'image/jpeg'))`,
            [bucket, nome, claims.sub || null, conteudo.length]));
        } catch (e) {
          if (e.code === '23505' || /duplicate/i.test(e.message)) return enviar(res, 409, { statusCode: '409', error: 'Duplicate', message: 'The resource already exists' });
          return enviar(res, 403, { statusCode: '403', error: 'Unauthorized', message: e.message });
        }
        mkdirSync(dirname(arq), { recursive: true });
        writeFileSync(arq, conteudo);
        return enviar(res, 200, { Key: `${bucket}/${nome}`, Id: randomUUID() });
      }
      if (req.method === 'GET') {
        const r = await comoPapel(claims, (cli) => cli.query('select 1 from storage.objects where bucket_id = $1 and name = $2', [bucket, nome]));
        if (!r.rows.length || !existsSync(arq)) return enviar(res, 404, { statusCode: '404', error: 'not_found', message: 'Object not found' });
        res.writeHead(200, { 'Content-Type': 'image/jpeg' });
        return res.end(readFileSync(arq));
      }
    }
    m = caminho.match(/^object\/([^/]+)$/);
    if (m && req.method === 'DELETE') {
      const nomes = JSON.parse(corpoBruto.toString() || '{}').prefixes || [];
      const r = await comoPapel(claims, (cli) => cli.query('delete from storage.objects where bucket_id = $1 and name = any($2) returning name', [m[1], nomes]));
      for (const x of r.rows) { try { unlinkSync(join(PASTA_FOTOS, m[1], x.name)); } catch { /* ja removido */ } }
      return enviar(res, 200, r.rows.map((x) => ({ name: x.name })));
    }
    return enviar(res, 404, { statusCode: '404', error: 'not_found', message: `rota de storage nao suportada: ${caminho}` });
  } catch (e) { return enviar(res, 500, { statusCode: '500', error: 'erro', message: e.message }); }
}
async function assinarLinks(res, claims, bucket, caminhos, expira = 60, unico = false) {
  const r = await comoPapel(claims, (cli) => cli.query('select name from storage.objects where bucket_id = $1 and name = any($2)', [bucket, caminhos]));
  const visiveis = new Set(r.rows.map((x) => x.name));
  const exp = Math.floor(Date.now() / 1000) + Number(expira || 60);
  const lista = caminhos.map((p) => (visiveis.has(p)
    ? { path: p, signedURL: `/object/sign/${bucket}/${p.split('/').map(encodeURIComponent).join('/')}?token=${tokenFoto(p, exp)}`, error: null }
    : { path: p, signedURL: null, error: 'Either the object does not exist or you do not have access to it' }));
  if (unico) return lista[0].signedURL ? enviar(res, 200, { signedURL: lista[0].signedURL }) : enviar(res, 400, { statusCode: '400', error: 'not_found', message: lista[0].error });
  return enviar(res, 200, lista);
}

// ---------------------------------------------------------------------
// Edge Function real (index.ts) rodando no Node
// ---------------------------------------------------------------------
let manipuladorFuncao = null;
async function carregarFuncao() {
  const saida = join(AQUI, '.gerenciar-usuario.mjs');
  await build({
    entryPoints: [join(RAIZ, 'supabase/functions/gerenciar-usuario/index.ts')], bundle: true, platform: 'node', format: 'esm',
    outfile: saida, alias: { 'npm:@supabase/supabase-js@2': '@supabase/supabase-js' }, logLevel: 'error',
    banner: { js: "import { createRequire as __cr } from 'node:module'; const require = __cr(import.meta.url);" },
  });
  globalThis.Deno = {
    env: { get: (k) => ({ SUPABASE_URL: BASE, SUPABASE_ANON_KEY: CHAVE_ANON, SUPABASE_SERVICE_ROLE_KEY: CHAVE_SERVICO,
      SITE_URL: process.env.SITE_URL || 'http://127.0.0.1:8080', LOGIN_DOMINIO: process.env.LOGIN_DOMINIO || 'login.hennings.com.br' })[k] ?? process.env[k] },
    serve: (fn) => { manipuladorFuncao = fn; },
  };
  await import(`${saida}?v=${Date.now()}`);
}
async function funcao(req, res, nome, corpoBruto) {
  if (nome !== 'gerenciar-usuario' || !manipuladorFuncao) return enviar(res, 404, { erro: 'funcao nao encontrada' });
  const pedido = new Request(`${BASE}/functions/v1/${nome}`, { method: req.method, headers: req.headers, body: ['GET', 'HEAD'].includes(req.method) ? undefined : corpoBruto });
  const resposta = await manipuladorFuncao(pedido);
  const cab = Object.fromEntries(resposta.headers.entries());
  res.writeHead(resposta.status, cab);
  res.end(Buffer.from(await resposta.arrayBuffer()));
}

// ---------------------------------------------------------------------
// Servidor
// ---------------------------------------------------------------------
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, prefer, accept, accept-profile, content-profile, range, x-upsert, cache-control, x-supabase-api-version',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS, HEAD',
  'Access-Control-Expose-Headers': 'content-range, x-supabase-api-version',
};
const servidor = http.createServer(async (req, res) => {
  for (const [k, v] of Object.entries(CORS)) res.setHeader(k, v);
  if (req.method === 'OPTIONS') { res.writeHead(204); return res.end(); }
  const partes = []; for await (const p of req) partes.push(p);
  const bruto = Buffer.concat(partes);
  const url = new URL(req.url, BASE);
  const caminho = url.pathname;
  const json = () => { try { return bruto.length ? JSON.parse(bruto.toString()) : {}; } catch { return {}; } };
  try {
    if (caminho.startsWith('/rest/v1/')) return await rest(req, res, decodeURIComponent(caminho.slice(9)), url.searchParams, json());
    if (caminho.startsWith('/auth/v1/')) return await auth(req, res, caminho.slice(9), url.searchParams, json());
    if (caminho.startsWith('/storage/v1/')) return await storage(req, res, caminho.slice(12), url.searchParams, bruto);
    if (caminho.startsWith('/functions/v1/')) return await funcao(req, res, caminho.slice(14), bruto);
    if (caminho === '/saude') return enviar(res, 200, { ok: true });
    enviar(res, 404, { message: 'rota desconhecida' });
  } catch (e) { enviar(res, 500, { message: e.message }); }
});

await carregarFuncao();
servidor.listen(PORTA, '127.0.0.1', () => {
  writeFileSync(join(AQUI, '.chaves.json'), JSON.stringify({ url: BASE, anon: CHAVE_ANON, servico: CHAVE_SERVICO }));
  console.log(`Replica local do Supabase em ${BASE}`);
});
