// =====================================================================
// HOMOLOGACAO - cenarios de pontuacao e de seguranca pela API
// Usa a mesma biblioteca e o mesmo caminho do app (supabase-js -> API ->
// banco com RLS). Cada usuario entra com a propria senha.
// Uso: node testes/homologacao/cenarios_api.mjs <credenciais.json> <saida.json>
// =====================================================================
import { createClient } from '@supabase/supabase-js';
import { readFileSync, writeFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import pg from 'pg';

const ch = JSON.parse(readFileSync(new URL('./.chaves.json', import.meta.url)));
const cred = JSON.parse(readFileSync(process.argv[2], 'utf8'));
const SAIDA = process.argv[3];
const DOMINIO = 'login.hennings.com.br';
const db = new pg.Client({ connectionString: process.env.HOMOLOGACAO_DB || 'postgresql://postgres@/homolog?host=/tmp&port=5435' });
await db.connect();
const resultados = [];
const hoje = new Date().toISOString().slice(0, 10);

function registrar(modulo, funcionalidade, esperado, obtido, ok, erro = '') {
  resultados.push({ modulo, funcionalidade, ambiente: 'API do app (supabase-js) + banco real', esperado, obtido, status: ok ? 'APROVADO' : 'REPROVADO', erros: ok ? '' : (erro || obtido), correcoes: '', data: hoje });
  console.log(`${ok ? 'APROVADO ' : 'REPROVADO'} ${modulo} | ${funcionalidade} | ${obtido}`);
}
async function entrar(login, senha) {
  const c = createClient(ch.url, ch.anon, { auth: { persistSession: false } });
  const { error } = await c.auth.signInWithPassword({ email: `${login}@${DOMINIO}`, password: senha });
  if (error) throw new Error(`login ${login}: ${error.message}`);
  return c;
}
const admin = await entrar('edison.admin', cred['edison.admin']);
const anon = createClient(ch.url, ch.anon, { auth: { persistSession: false } });

// ---------------------------------------------------------------------
// Auditoria pela funcao oficial com nota-alvo
// ---------------------------------------------------------------------
const perguntasDe = new Map();
async function perguntas(checklist) {
  if (!perguntasDe.has(checklist)) {
    const { data } = await admin.from('perguntas').select('id, ordem').eq('checklist', checklist).eq('ativo', true).order('ordem');
    perguntasDe.set(checklist, data);
  }
  return perguntasDe.get(checklist);
}
async function auditar(cliente, setor, ncs, tipo = 'Auditoria do Mês') {
  const ps = await perguntas(setor.checklist);
  const { data, error } = await cliente.rpc('registrar_auditoria', { dados: {
    id: randomUUID(), unidade_id: setor.unidade_id, setor_id: setor.id, tipo_auditoria: tipo, cronograma_id: null,
    responsavel: 'Responsável do setor (homologação)', observacoes: 'Cenário de homologação',
    respostas: ps.map((p, i) => ({ pergunta_id: p.id, resultado: i < ncs ? 'NC' : 'C', observacao: i < ncs ? 'Não conformidade de teste' : null, imagens: [] })),
  } });
  if (error) throw new Error(`registrar ${setor.nome}: ${error.message}`);
  return { ...data[0], setor };
}
async function setores(unidade, classificacao, n) {
  const { data } = await admin.from('setores').select('id, nome, unidade_id, checklist, classificacao').eq('unidade_id', unidade).eq('classificacao', classificacao).eq('ativo', true).eq('participa_penalizacao', true).order('id').limit(n);
  return data;
}
const ncsPara = async (setor, alvo) => { const n = (await perguntas(setor.checklist)).length; return Math.max(0, Math.round(n * (1 - alvo / 10))); };
const atual = async (id) => (await db.query('select nota::float, penalizacao::float, nota_final::float from public.auditorias where id = $1', [id])).rows[0];

// ---------------------------------------------------------------------
// 3.4 Penalizacao coletiva por unidade (Matriz=1, Fabril=2, CMS=3)
// ---------------------------------------------------------------------
const [mAc1, mAc2, mAc3] = await setores(1, 'Áreas Comuns', 3);
const [mOp] = await setores(1, 'Áreas Operacionais', 1);
const [mSup] = await setores(1, 'Áreas de Suporte', 1);
const [fAc] = await setores(2, 'Áreas Comuns', 1);
const [fOp, fOp2] = await setores(2, 'Áreas Operacionais', 2);
const [cAc] = await setores(3, 'Áreas Comuns', 1);
const [cOp] = await setores(3, 'Áreas Operacionais', 1);

// Cenario 1: nenhuma area comum abaixo de 8 (Centro de Montagem Sul)
const c1 = await auditar(admin, cAc, await ncsPara(cAc, 9));
const c2 = await auditar(admin, cOp, await ncsPara(cOp, 9.5));
let a = await atual(c1.auditoria_id); let b = await atual(c2.auditoria_id);
registrar('Regras de pontuação', 'Nenhuma área comum abaixo de 8 (CMS)', 'nenhuma penalização; nota final = nota',
  `área comum ${a.nota} → ${a.nota_final}; operacional ${b.nota} → ${b.nota_final}`, a.penalizacao === 0 && b.penalizacao === 0 && a.nota >= 8);

// Cenario 2: ocorrencia SOMENTE na Fabrica
const m1 = await auditar(admin, mAc3, await ncsPara(mAc3, 9));
const m2 = await auditar(admin, mOp, await ncsPara(mOp, 9));
const f1 = await auditar(admin, fAc, await ncsPara(fAc, 5));
const f2 = await auditar(admin, fOp, 0);
a = await atual(f1.auditoria_id); b = await atual(f2.auditoria_id);
const mx = await atual(m2.auditoria_id);
registrar('Regras de pontuação', 'Uma área comum abaixo de 8 - ocorrência somente na Fábrica',
  'Fábrica: demais áreas −1, área causadora sem desconto; Matriz sem penalização',
  `Fábrica causadora ${a.nota} (pen ${a.penalizacao}); operacional ${b.nota} → ${b.nota_final}; Matriz operacional pen ${mx.penalizacao}`,
  a.penalizacao === 0 && b.penalizacao === 1 && b.nota_final === b.nota - 1 && mx.penalizacao === 0);

// Cenario 3: ocorrencias SIMULTANEAS em unidades diferentes + DUAS areas comuns abaixo na Matriz
const m3 = await auditar(admin, mAc1, await ncsPara(mAc1, 6));
const m4 = await auditar(admin, mAc2, await ncsPara(mAc2, 7));
const m5 = await auditar(admin, mSup, 0);
const f3 = await auditar(admin, fOp2, 0);
const r = {};
for (const [k, x] of Object.entries({ m1, m2, m3, m4, m5, f1, f2, f3 })) r[k] = await atual(x.auditoria_id);
registrar('Regras de pontuação', 'Duas ou mais áreas comuns abaixo de 8 (Matriz)',
  'demais áreas perdem 1 ponto UMA única vez; as duas causadoras sem desconto',
  `causadoras ${r.m3.nota}/${r.m4.nota} pen ${r.m3.penalizacao}/${r.m4.penalizacao}; demais pen ${r.m1.penalizacao}, ${r.m2.penalizacao}, ${r.m5.penalizacao}`,
  r.m3.penalizacao === 0 && r.m4.penalizacao === 0 && [r.m1, r.m2, r.m5].every((x) => x.penalizacao === 1));
registrar('Regras de pontuação', 'Ocorrências simultâneas em unidades diferentes',
  'cada unidade penalizada uma vez, de forma independente',
  `Matriz demais −${r.m2.penalizacao}; Fábrica demais −${r.f2.penalizacao} e −${r.f3.penalizacao}`,
  r.m2.penalizacao === 1 && r.f2.penalizacao === 1 && r.f3.penalizacao === 1);
registrar('Regras de pontuação', 'Notas originais preservadas',
  'nota original intacta; nota final = nota − penalização',
  `Matriz operacional nota ${r.m2.nota}, final ${r.m2.nota_final}; suporte nota ${r.m5.nota}, final ${r.m5.nota_final}`,
  r.m2.nota_final === Math.round((r.m2.nota - 1) * 1000) / 1000 && r.m5.nota === 10 && r.m5.nota_final === 9);

// Cenario 4: ocorrencia SOMENTE na Matriz (cancela a causadora da Fabrica)
const canc = await admin.rpc('cancelar_auditoria', { p_id: f1.auditoria_id, p_motivo: 'Homologação: cenário somente Matriz' });
const fAp = await atual(f2.auditoria_id); const mAp = await atual(m2.auditoria_id);
registrar('Regras de pontuação', 'Ocorrências somente na Matriz (após cancelar a causadora da Fábrica)',
  'Fábrica volta a 0 automaticamente; Matriz continua −1',
  `cancelamento ${canc.error ? 'ERRO ' + canc.error.message : 'ok'}; Fábrica pen ${fAp.penalizacao}; Matriz pen ${mAp.penalizacao}`,
  !canc.error && fAp.penalizacao === 0 && mAp.penalizacao === 1);
const cAp = await atual(c2.auditoria_id);
registrar('Regras de pontuação', 'Unidade sem ocorrência não é afetada pelas outras (CMS)', 'CMS sem penalização em todo o processo', `pen ${cAp.penalizacao}`, cAp.penalizacao === 0);

// Consistencia: valor exibido pelo app (retorno da funcao e visoes) = valor gravado
const { data: vw } = await admin.from('vw_auditorias').select('id, nota, penalizacao, nota_final').in('id', [m2.auditoria_id, m5.auditoria_id]);
registrar('Integração e consistência', 'Visão do painel = valor gravado', 'mesmas notas na visão e na tabela',
  vw.map((x) => `${x.nota}/${x.penalizacao}/${x.nota_final}`).join('; '),
  vw.every((x) => { const g = [r.m2, r.m5][x.id === m2.auditoria_id ? 0 : 1]; return x.nota === g.nota && x.nota_final === g.nota_final; }));

// ---------------------------------------------------------------------
// 4. Seguranca e permissoes (acesso indevido entre unidades, APIs, dados)
// ---------------------------------------------------------------------
const ana = await entrar(cred.ana_login, cred.ana_senha);          // auditora: HML + Matriz
const carlos = await entrar(cred.carlos_login, cred.carlos_senha); // admin da unidade HML
const lia = await entrar(cred.lia_login, cred.lia_senha);          // leitora HML
const consulta = await entrar(cred.consulta_login, cred.consulta_senha);

let x = await ana.from('vw_auditorias').select('unidade_id');
const unidAna = [...new Set((x.data || []).map((y) => y.unidade_id))].sort();
registrar('Segurança', 'Auditor só vê as próprias unidades', 'somente Matriz e Homologação', `unidades visíveis: ${unidAna.join(', ')}`, !unidAna.includes(2) && !unidAna.includes(3));
x = await ana.rpc('registrar_auditoria', { dados: { id: randomUUID(), unidade_id: 2, setor_id: fOp.id, tipo_auditoria: 'Auto Auditoria', responsavel: 'x',
  respostas: (await perguntas(fOp.checklist)).map((p) => ({ pergunta_id: p.id, resultado: 'C', imagens: [] })) } });
registrar('Segurança', 'Auditor não registra auditoria em unidade não autorizada', 'recusado', x.error ? `recusado: ${x.error.message}` : 'ACEITO', !!x.error);
x = await ana.from('auditorias').update({ nota_final: 10 }).eq('unidade_id', 1).select('id');
registrar('Segurança', 'Nota não pode ser alterada pelo navegador', 'recusado ou 0 linhas', x.error ? `recusado: ${x.error.code}` : `${x.data.length} linha(s)`, !!x.error || x.data.length === 0);
x = await ana.rpc('fechar_competencia', { p_unidade: 1, p_competencia: `${hoje.slice(0, 7)}-01`, p_publicar: true });
registrar('Segurança', 'Auditor não fecha o mês', 'recusado', x.error ? 'recusado' : 'ACEITO', !!x.error);
x = await carlos.from('vw_cronograma').select('unidade_id');
const unidCarlos = [...new Set((x.data || []).map((y) => y.unidade_id))];
registrar('Segurança', 'Administrador da unidade só vê a sua unidade', 'somente a unidade administrada', `unidades: ${unidCarlos.join(', ') || 'nenhuma ainda'}`, unidCarlos.every((u) => u === cred.hml_id));
x = await carlos.from('cronograma').insert({ unidade_id: 1, competencia: `${hoje.slice(0, 7)}-01`, setor_id: mOp.id, data_programada: hoje, auditor_id: 1, tipo_auditoria: 'Auto Auditoria' });
registrar('Segurança', 'Administrador da unidade não agenda em outra unidade', 'recusado', x.error ? 'recusado' : 'ACEITO', !!x.error);
x = await carlos.functions.invoke('gerenciar-usuario', { body: { acao: 'criar', nome: 'Tentativa Admin', login: 'tentativa1', perfil: 'admin', unidades: [cred.hml_id], auditor: null } });
registrar('Segurança', 'Administrador da unidade não cria administrador geral', 'recusado pela função de servidor', x.error ? 'recusado' : 'ACEITO', !!x.error);
x = await carlos.rpc('salvar_configuracao_backup', { p_ativo: false, p_dia: 2, p_hora: 1, p_max_tentativas: 3, p_responsaveis: null, p_destino: null });
registrar('Segurança', 'Somente o administrador geral altera o backup', 'recusado', x.error ? 'recusado' : 'ACEITO', !!x.error);
x = await lia.from('setores').update({ nome: 'invadido' }).eq('unidade_id', cred.hml_id).select('id');
registrar('Segurança', 'Leitor (responsável da área) não altera cadastros', 'recusado ou 0 linhas', x.error ? 'recusado' : `${x.data.length} linha(s)`, !!x.error || x.data.length === 0);
x = await lia.from('vw_auditorias').select('unidade_id');
registrar('Segurança', 'Leitor só vê a própria unidade', 'somente Homologação', [...new Set((x.data || []).map((y) => y.unidade_id))].join(', ') || 'nenhuma', (x.data || []).every((y) => y.unidade_id === cred.hml_id));
const { data: umaFoto } = await admin.from('imagens').select('caminho').limit(1);
if (umaFoto?.length) {
  x = await consulta.storage.from('fotos').createSignedUrls([umaFoto[0].caminho], 60);
  registrar('Segurança', 'Usuário de consulta não acessa fotografias', 'sem link de foto', x.data?.[0]?.signedUrl ? 'LINK GERADO' : 'sem acesso', !x.data?.[0]?.signedUrl);
  const fora = umaFoto[0].caminho;
  const outro = await entrar(cred.pedro_login, cred.pedro_senha);  // auditor da Fabrica
  x = await outro.storage.from('fotos').createSignedUrls([fora], 60);
  registrar('Segurança', 'Foto de outra unidade não é acessível', 'sem link', x.data?.[0]?.signedUrl ? 'LINK GERADO' : 'sem acesso', !x.data?.[0]?.signedUrl);
  const r2 = await fetch(`${ch.url}/storage/v1/object/sign/fotos/${fora}?token=falso.9999999999`);
  registrar('Segurança', 'Link de foto adulterado é recusado', 'recusado', `HTTP ${r2.status}`, r2.status >= 400);
}
x = await consulta.from('vw_auditorias').select('unidade_id').limit(5);
registrar('Segurança', 'Consulta vê notas de todas as unidades (somente leitura)', 'leitura permitida', x.error ? x.error.message : `${x.data.length} registro(s)`, !x.error);
x = await consulta.from('unidades').update({ nome: 'x' }).eq('id', 1).select('id');
registrar('Segurança', 'Consulta não altera dados', 'recusado ou 0 linhas', x.error ? 'recusado' : `${x.data.length} linha(s)`, !!x.error || x.data.length === 0);
for (const t of ['usuarios', 'auditorias', 'imagens', 'registro_acoes', 'historico_backups', 'auditores']) {
  x = await anon.from(t).select('*').limit(1);
  registrar('Segurança', `Público (sem login) não lê a tabela ${t}`, 'recusado', x.error ? `recusado (${x.error.code})` : `${x.data.length} linha(s)`, !!x.error || x.data.length === 0);
}
x = await anon.from('vw_publico_setores').select('*').limit(50);
const campos = Object.keys(x.data?.[0] || {});
registrar('Segurança', 'Painel público sem dados pessoais', 'nenhum campo de auditor, responsável, observação ou foto',
  `campos: ${campos.join(', ')}`, !x.error && !campos.some((c) => /auditor|responsavel|observ|foto|imagem|usuario|email|login/.test(c)));
x = await anon.from('cronograma').insert({ unidade_id: 1, competencia: `${hoje.slice(0, 7)}-01`, setor_id: mOp.id, data_programada: hoje, auditor_id: 1, tipo_auditoria: 'Auto Auditoria' });
registrar('Segurança', 'Painel público é somente leitura', 'gravação recusada', x.error ? 'recusado' : 'ACEITO', !!x.error);
const r3 = await fetch(`${ch.url}/rest/v1/auditorias?select=id`, { headers: { apikey: ch.anon, Authorization: `Bearer ${ch.anon.slice(0, -4)}AAAA` } });
registrar('Segurança', 'Token adulterado é recusado pela API', 'HTTP 401', `HTTP ${r3.status}`, r3.status === 401);

writeFileSync(SAIDA, JSON.stringify(resultados, null, 2));
await db.end();
console.log(`${resultados.filter((r) => r.status === 'APROVADO').length}/${resultados.length} aprovados`);
