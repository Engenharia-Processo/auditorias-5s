// =====================================================================
// ROBO DE BACKUP MENSAL - Auditorias 5S
//
// Roda fora do app (GitHub Actions agendado, cron/Agendador do Windows no
// servidor da empresa). Nao depende de ninguem estar usando o sistema.
//
//   node scripts/backup/executar_backup.mjs              executa se estiver na hora (ou houver pedido)
//   node scripts/backup/executar_backup.mjs --verificar  so responde se esta na hora (para o agendador)
//   node scripts/backup/executar_backup.mjs --forcar     executa agora (origem "manual")
//
// Gera, valida, testa a restauracao em ambiente separado e envia ao destino:
//   BACKUP_AUDITORIAS_<AMB>_<data>_COMP-<AAAA-MM>_v<versao>.dump   pg_dump formato customizado
//   BACKUP_AUDITORIAS_<AMB>_<data>_COMP-<AAAA-MM>_v<versao>.sql    estrutura + comandos de restauracao
//   BACKUP_IMAGENS_<AMB>_<data>_COMP-<AAAA-MM>_v<versao>.zip       fotografias (mesmos caminhos) + manifesto
//   BACKUP_IDENTIDADES_..._.csv                                     identidades do login (se houver)
//   MANIFESTO_..._.json                                             checksums, contagens, validacao
// Registra cada arquivo em public.historico_backups. Em falha: registra o
// erro, NAO marca concluido, avisa os responsaveis e sai com codigo 1
// (a proxima rodada do agendador tenta de novo, ate o limite configurado).
//
// Configuracao por variaveis de ambiente: ver .env.example e docs/BACKUP.md.
// =====================================================================
import pg from 'pg';
import { parse as lerConexao } from 'pg-connection-string';
import { execFileSync, spawnSync } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { mkdirSync, rmSync, writeFileSync, readFileSync, statSync, existsSync, copyFileSync, mkdtempSync, appendFileSync } from 'node:fs';
import { join, dirname, resolve } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';

const RAIZ = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const env = process.env;
const args = new Set(process.argv.slice(2));
const VERSAO = JSON.parse(readFileSync(join(RAIZ, 'package.json'), 'utf8')).version;

const CFG = {
  origem: env.BACKUP_DATABASE_URL,
  provedor: env.BACKUP_PROVEDOR_ORIGEM || env.DATABASE_PROVIDER || 'supabase',
  ambiente: (env.BACKUP_AMBIENTE || 'PRODUCAO').toUpperCase().replace(/[^A-Z0-9]/g, ''),
  destinoTipo: env.BACKUP_DESTINO_TIPO || 'pasta',          // pasta | rclone
  destino: env.BACKUP_DESTINO,                               // /mnt/backups  |  \\servidor\backups  |  remoto:pasta
  rcloneVerificar: env.BACKUP_RCLONE_VERIFICAR || 'download', // download | hash
  fotosOrigem: env.BACKUP_FOTOS_ORIGEM || 'supabase',        // supabase | pasta | nenhuma
  fotosPasta: env.BACKUP_FOTOS_PASTA,
  supabaseUrl: env.SUPABASE_URL,
  supabaseChave: env.SUPABASE_SERVICE_ROLE_KEY,
  bucket: env.STORAGE_BUCKET || 'fotos',
  bucketPadroes: env.BACKUP_BUCKET_PADROES || 'padroes',
  padroesPasta: env.BACKUP_PADROES_PASTA,
  restauracao: env.BACKUP_RESTAURACAO_URL,                   // servidor SEPARADO para o teste de restauracao
  testeRestauracao: env.BACKUP_TESTE_RESTAURACAO || 'obrigatorio', // obrigatorio | desligado
  incluirSenhas: env.BACKUP_INCLUIR_SENHAS === 'sim',
  webhook: env.BACKUP_WEBHOOK_URL,                           // Teams / Slack / outro (JSON {text})
  notificarSucesso: env.BACKUP_NOTIFICAR_SUCESSO === 'sim',
  trabalho: env.BACKUP_PASTA_TRABALHO || tmpdir(),
};

const log = (m) => console.log(`[${new Date().toISOString()}] ${m}`);
const sha256 = (arq) => createHash('sha256').update(readFileSync(arq)).digest('hex');
const tamanho = (arq) => statSync(arq).size;
function rodar(cmd, argumentos, opcoes = {}) {
  const r = spawnSync(cmd, argumentos, { encoding: 'utf8', maxBuffer: 1 << 28, ...opcoes });
  if (r.error) throw new Error(`${cmd}: ${r.error.message}`);
  if (r.status !== 0) throw new Error(`${cmd} falhou (${r.status}): ${(r.stderr || r.stdout || '').trim().slice(0, 1500)}`);
  return r.stdout;
}
const semSegredo = (url) => { try { const c = lerConexao(url); return `postgresql://${c.user || ''}@${c.host || 'local'}:${c.port || 5432}`; } catch { return '(conexao)'; } };

async function notificar(titulo, texto) {
  log(`AVISO: ${titulo} - ${texto}`);
  if (!CFG.webhook) return;
  try {
    await fetch(CFG.webhook, { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ text: `**${titulo}**\n\n${texto}` }) });
  } catch (e) { log(`Nao foi possivel enviar o aviso: ${e.message}`); }
}

// ---------------------------------------------------------------------
// Datas e nomes
// ---------------------------------------------------------------------
function hojeSP() {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Sao_Paulo', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
}
function competenciaDe(data) { // mes anterior a data da execucao (mes de referencia fechado)
  const [a, m] = data.split('-').map(Number);
  const d = new Date(Date.UTC(a, m - 2, 1));
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}-01`;
}

// ---------------------------------------------------------------------
// Destinos (independentes do banco e do GitHub)
// ---------------------------------------------------------------------
const DESTINOS = {
  pasta: {
    descrever: (sub) => join(CFG.destino, sub),
    enviar(local, sub) {
      const dest = join(CFG.destino, sub);
      mkdirSync(dest, { recursive: true });
      for (const arq of local.arquivos) copyFileSync(join(local.pasta, arq), join(dest, arq));
    },
    verificar(local, sub) {
      for (const arq of local.arquivos) {
        const dest = join(CFG.destino, sub, arq);
        if (!existsSync(dest)) throw new Error(`arquivo nao encontrado no destino: ${dest}`);
        if (sha256(dest) !== local.hashes[arq]) throw new Error(`arquivo diferente no destino (sha256): ${dest}`);
      }
    },
  },
  rclone: {
    descrever: (sub) => `${CFG.destino.replace(/\/$/, '')}/${sub}`,
    enviar(local, sub) {
      rodar('rclone', ['copy', local.pasta, `${CFG.destino.replace(/\/$/, '')}/${sub}`, ...local.arquivos.flatMap((a) => ['--include', a]), '--retries', '3']);
    },
    verificar(local, sub) {
      const extra = CFG.rcloneVerificar === 'download' ? ['--download'] : [];
      rodar('rclone', ['check', local.pasta, `${CFG.destino.replace(/\/$/, '')}/${sub}`, '--one-way', ...extra, ...local.arquivos.flatMap((a) => ['--include', a])]);
    },
  },
};

// ---------------------------------------------------------------------
// Fotografias (fonte independente do provedor)
// ---------------------------------------------------------------------
// bucket/pasta opcionais: sem eles, as fotos de evidencia; os Padroes 5S (v1.10) usam o bucket "padroes"
async function baixarFoto(caminho, destinoArq, bucket = CFG.bucket, pasta = CFG.fotosPasta) {
  mkdirSync(dirname(destinoArq), { recursive: true });
  if (CFG.fotosOrigem === 'pasta') { copyFileSync(join(pasta, caminho), destinoArq); return; }
  const url = `${CFG.supabaseUrl}/storage/v1/object/${bucket}/${caminho.split('/').map(encodeURIComponent).join('/')}`;
  let ultimoErro;
  for (let t = 1; t <= 3; t++) {
    try {
      const r = await fetch(url, { headers: { Authorization: `Bearer ${CFG.supabaseChave}`, apikey: CFG.supabaseChave } });
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      writeFileSync(destinoArq, Buffer.from(await r.arrayBuffer()));
      return;
    } catch (e) { ultimoErro = e; await new Promise((ok) => setTimeout(ok, 800 * t)); }
  }
  throw new Error(`foto ${caminho}: ${ultimoErro.message}`);
}

// ---------------------------------------------------------------------
// Assinatura de dados: contagem + checksum por tabela (mesma formula da migracao)
// ---------------------------------------------------------------------
const SQL_TABELAS = `
  select c.relname as tabela,
         (select string_agg(quote_ident(a.attname), ', ' order by k.i) from unnest(pk.conkey) with ordinality k(n, i)
            join pg_attribute a on a.attrelid = c.oid and a.attnum = k.n) as chave,
         (select string_agg(quote_ident(col.column_name), ', ' order by col.ordinal_position) from information_schema.columns col
            where col.table_schema = 'public' and col.table_name = c.relname and col.is_generated = 'NEVER') as colunas
  from pg_class c join pg_constraint pk on pk.conrelid = c.oid and pk.contype = 'p'
  where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' order by 1`;

async function assinaturas(cliente) {
  await cliente.query("set local timezone = 'UTC'; set local datestyle = 'ISO, YMD'; set local extra_float_digits = 3;");
  const { rows: tabelas } = await cliente.query(SQL_TABELAS);
  const out = {};
  for (const t of tabelas) {
    const { rows } = await cliente.query(`select count(*)::bigint as n, coalesce(md5(string_agg(row(${t.colunas})::text, E'\\n' order by ${t.chave})), 'vazia') as soma from public.${t.tabela}`);
    out[t.tabela] = { linhas: Number(rows[0].n), checksum: rows[0].soma };
  }
  return out;
}

async function orfaos(cliente) {
  const { rows: fks } = await cliente.query(`select c.conrelid::regclass::text f, c.confrelid::regclass::text p,
      (select string_agg(quote_ident(a.attname), ',' order by k.i) from unnest(c.conkey) with ordinality k(n, i) join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.n) cf,
      (select string_agg(quote_ident(a.attname), ',' order by k.i) from unnest(c.confkey) with ordinality k(n, i) join pg_attribute a on a.attrelid = c.confrelid and a.attnum = k.n) cp
    from pg_constraint c where c.contype = 'f' and c.connamespace = 'public'::regnamespace`);
  const problemas = [];
  for (const fk of fks) {
    const cf = fk.cf.split(','); const cp = fk.cp.split(',');
    const { rows } = await cliente.query(`select count(*)::int n from ${fk.f} x where ${cf.map((c) => `x.${c} is not null`).join(' and ')}
      and not exists (select 1 from ${fk.p} y where ${cf.map((c, i) => `y.${cp[i]} = x.${c}`).join(' and ')})`);
    if (rows[0].n) problemas.push(`${rows[0].n} orfao(s) em ${fk.f}(${fk.cf}) -> ${fk.p}`);
  }
  return { total: fks.length, problemas };
}

// ---------------------------------------------------------------------
// Teste de restauracao em ambiente SEPARADO (nunca na producao)
// ---------------------------------------------------------------------
function mesmaBase(a, b) {
  const x = lerConexao(a); const y = lerConexao(b);
  return `${x.host || 'local'}:${x.port || 5432}` === `${y.host || 'local'}:${y.port || 5432}`;
}

// Conexao para outro banco do mesmo servidor: config do driver + variaveis para psql/pg_restore
function conexaoNoBanco(url, banco) {
  const c = lerConexao(url);
  const cfg = { ...c, database: banco };
  const cliEnv = { ...process.env, PGHOST: c.host || '', PGPORT: String(c.port || 5432), PGUSER: c.user || '', PGDATABASE: banco };
  if (c.password) cliEnv.PGPASSWORD = c.password;
  if (c.ssl) cliEnv.PGSSLMODE = 'require';
  return { cfg, cliEnv };
}

async function testarRestauracao(trab, arquivos, snapshot, fotosManifesto) {
  if (!CFG.restauracao) throw new Error('BACKUP_RESTAURACAO_URL nao configurado: o backup nao e aprovado sem teste de restauracao');
  if (mesmaBase(CFG.restauracao, CFG.origem)) throw new Error('o teste de restauracao precisa de um servidor SEPARADO da producao (BACKUP_RESTAURACAO_URL aponta para o mesmo servidor)');

  const nomeBanco = `restauracao_teste_${Date.now()}`;
  const admin = new pg.Client({ connectionString: CFG.restauracao });
  await admin.connect();
  const resultado = [];
  try {
    await admin.query(`create database ${nomeBanco}`);
    const { cfg: cfgTeste, cliEnv } = conexaoNoBanco(CFG.restauracao, nomeBanco);

    // 1. estrutura + dados
    rodar('psql', ['-q', '-v', 'ON_ERROR_STOP=1', '-f', join(RAIZ, 'scripts/backup/pre_restauracao.sql')], { env: cliEnv });
    // papeis citados nas permissoes do backup precisam existir no servidor de restauracao
    const permissoes = rodar('pg_restore', ['--section=pre-data', '--section=post-data', '-f', '-', join(trab, arquivos.dump)]);
    const papeis = new Set([...permissoes.matchAll(/^(?:GRANT|REVOKE)\b.*?\b(?:TO|FROM) ([^;]+);/gm)]
      .flatMap((m) => m[1].split(',').map((x) => x.trim().replace(/^"|"$/g, ''))).filter((x) => x && x.toUpperCase() !== 'PUBLIC'));
    for (const papel of papeis) {
      await admin.query(`do $$ begin if not exists (select 1 from pg_roles where rolname = '${papel.replace(/'/g, "''")}') then create role ${'"' + papel.replace(/"/g, '""') + '"'} nologin; end if; end $$`);
    }
    // identidades do login antes dos dados (usuarios.id referencia a identidade)
    if (existsSync(join(trab, arquivos.identidades))) {
      const cab = readFileSync(join(trab, arquivos.identidades), 'utf8').split('\n')[0];
      rodar('psql', ['-q', '-v', 'ON_ERROR_STOP=1', '-c', `\\copy auth.users (${cab}) from '${join(trab, arquivos.identidades)}' with (format csv, header true)`], { env: cliEnv });
    }
    // o esquema public ja existe em qualquer banco novo: tira so o "CREATE SCHEMA public" da lista
    const toc = rodar('pg_restore', ['--list', join(trab, arquivos.dump)]).split('\n')
      .filter((l) => !/ SCHEMA - public /.test(l) && !/ COMMENT - SCHEMA public /.test(l)).join('\n');
    writeFileSync(join(trab, 'restaurar.lista'), toc);
    rodar('pg_restore', ['--no-owner', '--exit-on-error', '-L', join(trab, 'restaurar.lista'), '-d', nomeBanco, join(trab, arquivos.dump)], { env: cliEnv });
    resultado.push('estrutura e dados restaurados sem erro');

    const cli = new pg.Client(cfgTeste);
    await cli.connect();
    try {
      // 2. registros identicos ao instante do backup
      await cli.query('begin');
      const depois = await assinaturas(cli);
      await cli.query('commit');
      const diferentes = Object.keys(snapshot).filter((t) => !depois[t] || depois[t].linhas !== snapshot[t].linhas || depois[t].checksum !== snapshot[t].checksum);
      if (diferentes.length) throw new Error(`restauracao com conteudo diferente em: ${diferentes.join(', ')}`);
      const linhas = Object.values(snapshot).reduce((s, t) => s + t.linhas, 0);
      resultado.push(`${Object.keys(snapshot).length} tabelas e ${linhas} registros identicos (checksum)`);

      // 3. relacionamentos
      const o = await orfaos(cli);
      if (o.problemas.length) throw new Error(`relacionamentos quebrados: ${o.problemas.join('; ')}`);
      resultado.push(`${o.total} chaves estrangeiras integras`);

      // 4. fotografias: cada imagem registrada esta no zip com o mesmo tamanho e sha256
      const pastaZip = mkdtempSync(join(CFG.trabalho, 'restaura-fotos-'));
      try {
        rodar('unzip', ['-q', join(trab, arquivos.imagens), '-d', pastaZip]);
        const { rows: imgs } = await cli.query('select caminho, tamanho_bytes from public.imagens');
        let ok = 0;
        for (const im of imgs) {
          const arq = join(pastaZip, 'fotos', im.caminho);
          if (!existsSync(arq)) throw new Error(`foto ausente no backup: ${im.caminho}`);
          if (im.tamanho_bytes !== null && tamanho(arq) !== Number(im.tamanho_bytes)) throw new Error(`foto com tamanho diferente: ${im.caminho}`);
          if (fotosManifesto[im.caminho] && sha256(arq) !== fotosManifesto[im.caminho]) throw new Error(`foto corrompida: ${im.caminho}`);
          ok++;
        }
        resultado.push(`${ok} fotografias recuperadas e vinculadas`);
      } finally { rmSync(pastaZip, { recursive: true, force: true }); }

      // 5. historicos (notas, penalizacoes, cronograma, acoes) ja conferidos pelo checksum; confere o essencial
      const { rows: [h] } = await cli.query(`select (select count(*) from public.auditorias)::int a, (select count(*) from public.penalizacoes)::int p,
        (select count(*) from public.cronograma)::int c, (select count(*) from public.registro_acoes)::int r`);
      resultado.push(`historico: ${h.a} auditorias, ${h.p} penalizacoes, ${h.c} agendamentos, ${h.r} acoes`);
    } finally { await cli.end(); }

    // 6. funcionamento das auditorias apos restaurar
    const saida = rodar('psql', ['-At', '-v', 'ON_ERROR_STOP=1', '-f', join(RAIZ, 'scripts/backup/teste_funcional.sql')], { env: cliEnv });
    const linha = saida.split('\n').find((l) => l.startsWith('FUNCIONAL_OK'));
    if (!linha) throw new Error('teste funcional nao confirmou o registro de auditoria');
    resultado.push(`auditoria registrada no banco restaurado (${linha.split('|').slice(1).join(', ')}) e desfeita`);
  } finally {
    try { await admin.query(`drop database if exists ${nomeBanco} with (force)`); } catch (e) { log(`nao removeu ${nomeBanco}: ${e.message}`); }
    await admin.end();
  }
  return resultado;
}

// ---------------------------------------------------------------------
// Execucao
// ---------------------------------------------------------------------
async function main() {
  if (!CFG.origem) throw new Error('Defina BACKUP_DATABASE_URL (conexao do banco de origem).');
  const db = new pg.Client({ connectionString: CFG.origem, application_name: 'backup-5s' });
  await db.connect();

  // Esta na hora?
  const { rows: [dev] } = await db.query('select * from public.backup_devido()');
  const forcar = args.has('--forcar');
  if (args.has('--verificar')) {
    console.log(`devido=${dev.devido}`);
    log(`verificacao: ${dev.devido ? 'executar' : 'nao executar'} (${dev.motivo})`);
    if (env.GITHUB_OUTPUT) appendFileSync(env.GITHUB_OUTPUT, `devido=${dev.devido}\n`);
    await db.end();
    return;
  }
  if (!dev.devido && !forcar) { log(`Nada a fazer: ${dev.motivo}.`); await db.end(); return; }

  if (!CFG.destino) throw new Error('Defina BACKUP_DESTINO (pasta, compartilhamento de rede ou remoto rclone).');
  if (!DESTINOS[CFG.destinoTipo]) throw new Error(`BACKUP_DESTINO_TIPO invalido: ${CFG.destinoTipo} (use pasta ou rclone)`);
  if (CFG.fotosOrigem === 'supabase' && (!CFG.supabaseUrl || !CFG.supabaseChave)) throw new Error('Para baixar as fotos do Supabase defina SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY.');

  const origemExec = forcar || dev.motivo.includes('solicitada') ? 'manual' : 'automatico';
  const execucao = randomUUID();
  const data = hojeSP();
  const comp = competenciaDe(data);
  const sufixo = `${CFG.ambiente}_${data}_COMP-${comp.slice(0, 7)}_v${VERSAO}`;
  const arquivos = {
    dump: `BACKUP_AUDITORIAS_${sufixo}.dump`,
    sql: `BACKUP_AUDITORIAS_${sufixo}.sql`,
    imagens: `BACKUP_IMAGENS_${sufixo}.zip`,
    identidades: `BACKUP_IDENTIDADES_${sufixo}.csv`,
    manifesto: `MANIFESTO_${sufixo}.json`,
  };
  const sub = `AUDITORIAS_5S/${CFG.ambiente}/${data.slice(0, 4)}/${data}_${execucao.slice(0, 8)}`;
  const dest = DESTINOS[CFG.destinoTipo];
  const { rows: [{ n: tent }] } = await db.query(`select count(distinct execucao_id)::int + 1 as n from public.historico_backups
    where status = 'falhou' and tipo <> 'teste_restauracao' and executado_em >= date_trunc('month', now())`);

  log(`Backup ${execucao} (${origemExec}, tentativa ${tent}) - ${dev.motivo}`);
  const tipos = ['banco_dump', 'banco_sql', 'imagens_zip'];
  const ids = {};
  for (const tipo of tipos) {
    const { rows: [r] } = await db.query(`insert into public.historico_backups (execucao_id, tipo, origem_execucao, provedor_origem, ambiente, competencia, versao_app, tentativa)
      values ($1, $2, $3, $4, $5, $6, $7, $8) returning id`, [execucao, tipo, origemExec, CFG.provedor, CFG.ambiente, comp, VERSAO, tent]);
    ids[tipo] = r.id;
  }

  const trab = mkdtempSync(join(CFG.trabalho, 'backup-5s-'));
  try {
    // ---- 1. Instantaneo consistente: contagens, checksums, fotos e dump do MESMO momento
    const snap = new pg.Client({ connectionString: CFG.origem, application_name: 'backup-5s-snapshot' });
    await snap.connect();
    let assin; let imagens; let identidades = null; let arquivosPadroes = [];
    try {
      await snap.query('begin isolation level repeatable read read only');
      const { rows: [{ s }] } = await snap.query('select pg_export_snapshot() as s');
      assin = await assinaturas(snap);
      ({ rows: imagens } = await snap.query('select caminho, tamanho_bytes, auditoria_id, pergunta_id from public.imagens order by caminho'));
      // v1.10: arquivos dos Padroes 5S (originais e imagens de todas as versoes guardadas)
      const { rows: [{ temPadroes }] } = await snap.query("select to_regclass('public.padroes_versoes') is not null as \"temPadroes\"");
      if (temPadroes) {
        ({ rows: arquivosPadroes } = await snap.query(`
          select distinct c as caminho from (
            select i ->> 'caminho' as c from public.padroes_fotos f, jsonb_array_elements(f.imagens) i
            union select e.arquivo_caminho from public.padroes_etiquetas e
            union select i ->> 'caminho' from public.padroes_etiquetas e, jsonb_array_elements(coalesce(e.modelo -> 'imagens', '[]'::jsonb)) i
            union select i ->> 'caminho' from public.padroes_versoes v, jsonb_array_elements(coalesce(v.dados -> 'imagens', '[]'::jsonb)) i
            union select v.dados ->> 'arquivo_caminho' from public.padroes_versoes v
            union select i ->> 'caminho' from public.padroes_versoes v, jsonb_array_elements(coalesce(v.dados -> 'modelo' -> 'imagens', '[]'::jsonb)) i
          ) x where c is not null order by 1`));
      }
      const { rows: [{ tem }] } = await snap.query("select to_regclass('auth.users') is not null as tem");
      if (tem) {
        const cols = CFG.incluirSenhas ? 'id, email, encrypted_password, created_at, last_sign_in_at' : 'id, email, created_at, last_sign_in_at';
        ({ rows: identidades } = await snap.query(`select ${cols} from auth.users order by id`));
      }
      log('Gerando .dump (formato customizado)...');
      rodar('pg_dump', [CFG.origem, '--format=custom', '--compress=9', `--snapshot=${s}`, '--schema=public', '--no-owner',
        `--file=${join(trab, arquivos.dump)}`]);
      log('Gerando .sql (estrutura)...');
      const estrutura = rodar('pg_dump', [CFG.origem, '--schema-only', `--snapshot=${s}`, '--schema=public', '--no-owner']);
      writeFileSync(join(trab, arquivos.sql), cabecalhoSql(arquivos, comp, data) + estrutura);
      await snap.query('commit');
    } finally { await snap.end(); }

    // ---- 2. Fotografias
    log(`Copiando ${imagens.length} fotografias...`);
    const pastaFotos = join(trab, 'fotos');
    mkdirSync(pastaFotos, { recursive: true });
    const fotosManifesto = {};
    const linhasManif = ['caminho,tamanho_bytes,sha256,auditoria_id,pergunta_id'];
    if (CFG.fotosOrigem !== 'nenhuma') {
      const fila = [...imagens];
      await Promise.all(Array.from({ length: 4 }, async () => {
        while (fila.length) {
          const im = fila.shift();
          const arq = join(pastaFotos, im.caminho);
          await baixarFoto(im.caminho, arq);
          if (im.tamanho_bytes !== null && tamanho(arq) !== Number(im.tamanho_bytes)) throw new Error(`foto ${im.caminho}: tamanho ${tamanho(arq)} diferente do registrado (${im.tamanho_bytes})`);
          fotosManifesto[im.caminho] = sha256(arq);
          linhasManif.push(`${im.caminho},${tamanho(arq)},${fotosManifesto[im.caminho]},${im.auditoria_id},${im.pergunta_id}`);
        }
      }));
    }
    writeFileSync(join(trab, 'fotos_manifesto.csv'), linhasManif.sort().join('\n') + '\n');
    // v1.10: Padroes 5S (bucket proprio) no mesmo .zip, pasta padroes/ e manifesto com sha256
    const linhasPadroes = ['caminho,tamanho_bytes,sha256'];
    if (CFG.fotosOrigem !== 'nenhuma') {
      log(`Copiando ${arquivosPadroes.length} arquivos dos Padroes 5S...`);
      const pastaPad = CFG.padroesPasta || (CFG.fotosPasta ? join(dirname(CFG.fotosPasta.replace(/\/$/, '')), CFG.bucketPadroes) : null);
      for (const { caminho } of arquivosPadroes) {
        const arq = join(trab, 'padroes', caminho);
        await baixarFoto(caminho, arq, CFG.bucketPadroes, pastaPad);
        linhasPadroes.push(`${caminho},${tamanho(arq)},${sha256(arq)}`);
      }
    }
    writeFileSync(join(trab, 'padroes_manifesto.csv'), linhasPadroes.sort().join('\n') + '\n');
    const pastasZip = ['fotos', 'fotos_manifesto.csv', 'padroes_manifesto.csv', ...(existsSync(join(trab, 'padroes')) ? ['padroes'] : [])];
    rodar('zip', ['-q', '-r', '-0', arquivos.imagens, ...pastasZip], { cwd: trab });
    if (identidades) {
      const cab = Object.keys(identidades[0] || { id: 1, email: 1 });
      const esc = (v) => (v === null || v === undefined ? '' : `"${String(v instanceof Date ? v.toISOString() : v).replace(/"/g, '""')}"`);
      writeFileSync(join(trab, arquivos.identidades), [cab.join(','), ...identidades.map((r) => cab.map((c) => esc(r[c])).join(','))].join('\n') + '\n');
    }

    // ---- 3. Validacao dos arquivos (nao basta existir)
    log('Validando arquivos...');
    const val = {};
    const lista = rodar('pg_restore', ['--list', join(trab, arquivos.dump)]);
    const tabelasSemDados = Object.keys(assin).filter((t) => !new RegExp(`TABLE DATA public ${t} `).test(lista));
    if (tabelasSemDados.length) throw new Error(`.dump sem dados de: ${tabelasSemDados.join(', ')}`);
    val.dump = `legivel pelo pg_restore; ${Object.keys(assin).length} tabelas com dados; ${(lista.match(/ INDEX /g) || []).length} indices; ${(lista.match(/FK CONSTRAINT/g) || []).length} chaves estrangeiras`;
    const sqlTexto = readFileSync(join(trab, arquivos.sql), 'utf8');
    const semCreate = Object.keys(assin).filter((t) => !sqlTexto.includes(`CREATE TABLE public.${t} (`));
    if (semCreate.length) throw new Error(`.sql sem estrutura de: ${semCreate.join(', ')}`);
    val.sql = `${Object.keys(assin).length} tabelas, ${(sqlTexto.match(/CREATE FUNCTION/g) || []).length} funcoes, ${(sqlTexto.match(/CREATE (OR REPLACE )?VIEW/g) || []).length} visoes, ${(sqlTexto.match(/CREATE POLICY/g) || []).length} politicas`;
    rodar('unzip', ['-tq', join(trab, arquivos.imagens)]);
    const noZip = rodar('unzip', ['-Z1', join(trab, arquivos.imagens)]).split('\n').filter((l) => l && !l.endsWith('/')).length;
    const esperado = (CFG.fotosOrigem === 'nenhuma' ? 0 : imagens.length + arquivosPadroes.length) + 2;
    if (noZip !== esperado) throw new Error(`.zip com ${noZip} arquivos, esperado ${esperado}`);
    val.imagens = `zip integro; ${noZip - 2 - (CFG.fotosOrigem === 'nenhuma' ? 0 : arquivosPadroes.length)} fotografias + ${CFG.fotosOrigem === 'nenhuma' ? 0 : arquivosPadroes.length} arquivos dos Padroes 5S + 2 manifestos com sha256`;
    for (const k of ['dump', 'sql', 'imagens']) if (tamanho(join(trab, arquivos[k])) < 100) throw new Error(`${arquivos[k]} pequeno demais`);

    // ---- 4. Teste de restauracao em ambiente separado
    let restauracao = ['desligado por configuracao (BACKUP_TESTE_RESTAURACAO=desligado)'];
    if (CFG.testeRestauracao !== 'desligado') {
      log('Testando a restauracao em ambiente separado...');
      const { rows: [rt] } = await db.query(`insert into public.historico_backups (execucao_id, tipo, origem_execucao, provedor_origem, ambiente, competencia, versao_app, tentativa, nome_arquivo)
        values ($1, 'teste_restauracao', $2, $3, $4, $5, $6, $7, $8) returning id`, [execucao, origemExec, CFG.provedor, CFG.ambiente, comp, VERSAO, tent, arquivos.dump]);
      ids.teste_restauracao = rt.id;
      restauracao = await testarRestauracao(trab, arquivos, assin, fotosManifesto);
      await db.query(`update public.historico_backups set status = 'concluido', concluido_em = now(), caminho = $2, resultado_validacao = $3 where id = $1`,
        [rt.id, `${semSegredo(CFG.restauracao)} (banco temporario, removido)`, restauracao.join('; ')]);
    }

    // ---- 5. Manifesto + envio ao destino independente + conferencia da copia
    const enviar = ['dump', 'sql', 'imagens', ...(identidades ? ['identidades'] : [])].map((k) => arquivos[k]);
    const hashes = Object.fromEntries(enviar.map((a) => [a, sha256(join(trab, a))]));
    writeFileSync(join(trab, arquivos.manifesto), JSON.stringify({
      sistema: 'Auditorias 5S Hennings', ambiente: CFG.ambiente, execucao_id: execucao, data_backup: data, competencia: comp,
      versao_app: VERSAO, provedor_origem: CFG.provedor, origem_execucao: origemExec, gerado_em: new Date().toISOString(),
      arquivos: Object.fromEntries(enviar.map((a) => [a, { tamanho_bytes: tamanho(join(trab, a)), sha256: hashes[a] }])),
      tabelas: assin, fotografias: Object.keys(fotosManifesto).length, validacao: val, teste_restauracao: restauracao,
      restaurar: 'docs/BACKUP.md - secao Restauracao',
    }, null, 2));
    enviar.push(arquivos.manifesto);
    hashes[arquivos.manifesto] = sha256(join(trab, arquivos.manifesto));
    log(`Enviando ao destino (${CFG.destinoTipo})...`);
    dest.enviar({ pasta: trab, arquivos: enviar }, sub);
    dest.verificar({ pasta: trab, arquivos: enviar, hashes }, sub);

    // ---- 6. Historico: concluido
    const local = dest.descrever(sub);
    const reg = async (tipo, arq, validacao) => db.query(`update public.historico_backups set status = 'concluido', concluido_em = now(),
      nome_arquivo = $2, caminho = $3, tamanho_bytes = $4, sha256 = $5, resultado_validacao = $6 where id = $1`,
      [ids[tipo], arq, `${local}/${arq}`, tamanho(join(trab, arq)), hashes[arq], `${validacao}; copia no destino conferida (sha256); restauracao testada: ${CFG.testeRestauracao !== 'desligado' ? 'sim' : 'nao'}`]);
    await reg('banco_dump', arquivos.dump, val.dump);
    await reg('banco_sql', arquivos.sql, val.sql);
    await reg('imagens_zip', arquivos.imagens, val.imagens);
    if (identidades) {
      await db.query(`insert into public.historico_backups (execucao_id, tipo, origem_execucao, provedor_origem, ambiente, competencia, versao_app, tentativa,
        nome_arquivo, caminho, tamanho_bytes, sha256, status, concluido_em, resultado_validacao)
        values ($1, 'identidades', $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, 'concluido', now(), $12)`,
        [execucao, origemExec, CFG.provedor, CFG.ambiente, comp, VERSAO, tent, arquivos.identidades, `${local}/${arquivos.identidades}`,
          tamanho(join(trab, arquivos.identidades)), hashes[arquivos.identidades], `${identidades.length} identidades${CFG.incluirSenhas ? ' com hash de senha' : ' sem senha'}`]);
    }
    log(`BACKUP CONCLUIDO: ${local}`);
    if (CFG.notificarSucesso) await notificar('Backup 5S concluido', `${data} (competencia ${comp.slice(0, 7)}): ${local}\n${restauracao.join('; ')}`);
  } catch (e) {
    const msg = String(e.message || e).slice(0, 3900);
    try {
      await db.query(`update public.historico_backups set status = 'falhou', concluido_em = null, mensagem_erro = $2
        where execucao_id = $1 and status = 'em_andamento'`, [execucao, msg]);
    } catch (e2) { log(`nao registrou a falha no banco: ${e2.message}`); }
    await notificar('FALHA no backup 5S', `Execucao ${execucao} (${data}, tentativa ${tent}): ${msg}\nO backup NAO foi marcado como concluido. Nova tentativa automatica na proxima hora (limite mensal configurado) ou pelo botao "Executar backup agora" no Admin.`);
    throw e;
  } finally {
    rmSync(trab, { recursive: true, force: true }); // os arquivos de trabalho contem dados reais
    await db.end();
  }
}

function cabecalhoSql(arquivos, comp, data) {
  return `-- =====================================================================
-- ${arquivos.sql}
-- Sistema: Auditorias 5S Hennings | Ambiente: ${CFG.ambiente} | Data: ${data}
-- Competencia: ${comp.slice(0, 7)} | Versao do app: ${VERSAO} | Origem: ${CFG.provedor}
--
-- ESTRUTURA COMPLETA do esquema public (tabelas, colunas, tipos, chaves
-- primarias e estrangeiras, indices, restricoes, funcoes, visoes, gatilhos,
-- politicas). Os DADOS estao no arquivo .dump correspondente.
--
-- COMO RESTAURAR (num banco NOVO, nunca sobre a producao):
--   1. createdb auditorias_restaurado
--   2. psql -d auditorias_restaurado -f scripts/backup/pre_restauracao.sql   (fora do Supabase)
--   3. bash scripts/backup/restaurar.sh ${arquivos.dump} auditorias_restaurado
--      (equivale a pg_restore --no-owner --exit-on-error, sem o CREATE SCHEMA public)
--   4. descompacte o .zip de imagens e copie a pasta fotos/ para o armazenamento,
--      mantendo os caminhos (eles estao gravados na tabela imagens)
--   5. node scripts/migracao/validar_migracao.mjs (ver docs/BACKUP.md)
-- Para recriar SO a estrutura (sem dados): passo 2 e depois este arquivo com psql.
-- =====================================================================

`;
}

main().catch(async (e) => {
  console.error(`ERRO: ${e.message}`);
  if (!String(e.message).includes('BACKUP_DATABASE_URL') && !process.exitCode) {
    // falha antes de conseguir registrar no banco (ex.: banco fora do ar): avisa mesmo assim
    if (/connect|ECONN|ENOTFOUND|timeout|password/i.test(e.message)) await notificar('FALHA no backup 5S', `Nao foi possivel conectar ao banco de origem: ${e.message}`);
  }
  process.exit(1);
});
