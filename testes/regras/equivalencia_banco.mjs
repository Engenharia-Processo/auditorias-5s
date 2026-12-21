// TESTE DE EQUIVALENCIA: o provedor atual (funcoes do banco) calcula
// exatamente o mesmo que as regras de referencia (web/js/regras).
// Roda depois de testes/rodar_testes.sh (usa o banco de testes ja populado)
// e serve igual para qualquer provedor futuro: basta exportar os mesmos
// dados em JSON (ver docs/TESTES.md).
// Uso: node testes/regras/equivalencia_banco.mjs  [PGHOST/PGPORT/PGDATABASE opcionais]
import { execFileSync } from 'node:child_process';
import { calcularNota, calcularPenalizacaoColetiva } from '../../web/js/regras/index.js';

const host = process.env.PGHOST || '/tmp';
const porta = process.env.PGPORT || '5433';
const banco = process.env.PGDATABASE || 'testes';

function sql(q) {
  const saida = execFileSync('psql', ['-h', host, '-p', porta, '-U', process.env.PGUSER || 'postgres', '-d', banco, '-At', '-c',
    `select coalesce(json_agg(t), '[]') from (${q}) t`], { encoding: 'utf8' });
  return JSON.parse(saida.trim());
}
const num = (v) => (v === null ? null : Number(v));

const setores = sql('select id, unidade_id, classificacao, participa_penalizacao from public.setores');
const areas = sql('select setor_id, nota_minima, ativo from public.areas_comuns');
const parametros = sql("select id, unidade_id, classificacao, nota_minima, pontos, vigencia_inicio::text, vigencia_fim::text, ativo from public.parametros_penalizacao");
const auditorias = sql(`select id, unidade_id, setor_id, tipo_auditoria, competencia::text, data_auditoria::text, criado_em::text, nota, penalizacao, nota_final,
  cancelada_em::text, qtd_conforme, qtd_nao_conforme from public.auditorias`);
const competencias = sql("select unidade_id, competencia::text, status from public.competencias");
const ocorrBanco = sql('select unidade_id, competencia::text, parametro_id, setor_id, auditoria_id from public.penalizacao_ocorrencias');

let comparadas = 0;
const falhas = [];

// 1) Nota de cada auditoria
for (const a of auditorias) {
  const ref = calcularNota(a.qtd_conforme, a.qtd_nao_conforme);
  if (ref !== num(a.nota)) falhas.push(`nota da auditoria ${a.id}: banco ${a.nota}, regra ${ref}`);
}

// 2) Penalizacao coletiva por unidade e mes aberto
for (const c of competencias.filter((x) => x.status === 'aberta')) {
  const doGrupo = auditorias.filter((a) => a.unidade_id === c.unidade_id);
  const sets = setores.filter((s) => s.unidade_id === c.unidade_id);
  const r = calcularPenalizacaoColetiva({
    competencia: c.competencia,
    setores: sets,
    areasComuns: areas.filter((a) => sets.some((s) => s.id === a.setor_id)),
    parametros: parametros.filter((p) => p.unidade_id === c.unidade_id),
    auditorias: doGrupo.map((a) => ({ ...a, nota: num(a.nota), criado_em: a.criado_em })),
  });
  for (const a of doGrupo.filter((x) => x.competencia === c.competencia && !x.cancelada_em)) {
    comparadas++;
    const ref = r.notas.get(a.id);
    if (ref.penalizacao !== num(a.penalizacao) || ref.nota_final !== num(a.nota_final)) {
      falhas.push(`auditoria ${a.id} (${c.competencia}): banco pen=${a.penalizacao} final=${a.nota_final}; regra pen=${ref.penalizacao} final=${ref.nota_final}`);
    }
  }
  const chave = (o) => `${o.parametro_id}/${o.setor_id}/${o.auditoria_id}`;
  const b = ocorrBanco.filter((o) => o.unidade_id === c.unidade_id && o.competencia === c.competencia).map(chave).sort().join(',');
  const j = r.ocorrencias.map(chave).sort().join(',');
  if (b !== j) falhas.push(`ocorrencias unidade ${c.unidade_id} ${c.competencia}: banco [${b}] regra [${j}]`);
}

console.log(`Equivalencia: ${auditorias.length} notas e ${comparadas} notas finais em meses abertos comparadas.`);
if (falhas.length) {
  console.error('DIFERENCAS:\n - ' + falhas.join('\n - '));
  process.exit(1);
}
if (!comparadas) { console.error('Nenhuma auditoria em mes aberto para comparar.'); process.exit(1); }
console.log('EQUIVALENCIA OK: banco e regras de referencia dao o mesmo resultado.');
