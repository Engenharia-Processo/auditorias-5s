// =====================================================================
// REGRAS DE NEGOCIO - implementacao de referencia, sem banco e sem tela.
//
// Funcoes puras (so recebem dados e devolvem resultados). Servem para:
//   - a tela calcular a previa da nota e validar antes de enviar;
//   - documentar as regras de forma executavel;
//   - os testes de equivalencia (testes/regras/) provarem que o banco
//     atual calcula exatamente o mesmo;
//   - um provedor futuro sem funcoes no banco aplicar as mesmas regras
//     num servico de servidor (ver docs/MIGRACAO.md).
// Roda no navegador e no Node (sem dependencias).
// =====================================================================

export const TIPOS_AUDITORIA = ['Auto Auditoria', 'Auditoria do Mês'];
export const TIPO_PENALIZAVEL = 'Auditoria do Mês';
export const CLASSIFICACOES = ['Áreas de Suporte', 'Áreas Comuns', 'Áreas Operacionais'];
export const RESULTADOS = ['C', 'NC', 'NA'];
export const MAX_FOTOS_POR_PERGUNTA = 20;

// Notas trabalham em milesimos inteiros para nao ter erro de ponto flutuante
const paraMil = (n) => Math.round(Number(n) * 1000);
const deMil = (m) => m / 1000;

/** Competencia (mes de referencia) de uma data: 'AAAA-MM-01'. */
export function competenciaDe(data) {
  const s = String(data);
  return `${s.slice(0, 7)}-01`;
}

// ---------------------------------------------------------------------
// 1. Nota da auditoria
//    Conformes / (Conformes + Nao conformes) x 10, 3 casas, arredondando
//    0,0005 para cima. N/A fica fora. Tudo N/A -> sem nota (null).
// ---------------------------------------------------------------------
export function contarResultados(respostas) {
  const t = { c: 0, nc: 0, na: 0 };
  for (const r of respostas) {
    if (r.resultado === 'C') t.c++;
    else if (r.resultado === 'NC') t.nc++;
    else if (r.resultado === 'NA') t.na++;
  }
  return t;
}

export function calcularNota(c, nc) {
  const base = c + nc;
  if (base <= 0) return null;
  // arredondamento "meio para cima" exato, em inteiros
  const mil = Math.floor((2 * c * 10000 + base) / (2 * base));
  return deMil(mil);
}

/** Nota final = nota - penalizacao, nunca abaixo de zero. */
export function calcularNotaFinal(nota, penalizacao) {
  if (nota === null || nota === undefined) return null;
  return deMil(Math.max(0, paraMil(nota) - paraMil(penalizacao || 0)));
}

// ---------------------------------------------------------------------
// 2. Validacao de uma auditoria antes de gravar
// ---------------------------------------------------------------------
/**
 * @param perguntas  [{ id }]
 * @param respostas  [{ pergunta_id, resultado, observacao, qtd_fotos }]
 * @returns lista de problemas (vazia = valida)
 */
export function validarAuditoria({ tipo, responsavel, perguntas, respostas }) {
  const erros = [];
  if (!TIPOS_AUDITORIA.includes(tipo)) erros.push('Escolha o tipo de auditoria.');
  if (!String(responsavel || '').trim()) erros.push('Informe o responsável pelo setor.');
  const porPergunta = new Map(respostas.map((r) => [r.pergunta_id, r]));
  const semResposta = perguntas.filter((p) => !RESULTADOS.includes(porPergunta.get(p.id)?.resultado));
  if (semResposta.length) erros.push(`${semResposta.length} pergunta(s) sem resposta.`);
  for (const r of respostas) {
    if (r.resultado === 'NC' && !(r.qtd_fotos > 0) && !String(r.observacao || '').trim()) {
      erros.push('Toda não conformidade precisa de foto ou observação.');
      break;
    }
  }
  if (respostas.some((r) => (r.qtd_fotos || 0) > MAX_FOTOS_POR_PERGUNTA)) erros.push(`Máximo de ${MAX_FOTOS_POR_PERGUNTA} fotos por pergunta.`);
  return erros;
}

// ---------------------------------------------------------------------
// 3. Penalizacao coletiva por unidade e mes
//    Para cada regra vigente (classificacao gatilho):
//      causa = ultima Auditoria do Mes de uma area da classificacao com
//              nota abaixo da nota minima (a da area comum, se houver, ou a da regra)
//      havendo ao menos uma causa, TODAS as outras Auditorias do Mes da
//      unidade no mes (de setores que participam) perdem os pontos da regra,
//      UMA vez por regra, nao importa quantas causas.
//    Areas que causaram nao sao descontadas. Auto Auditoria nunca.
//    Mes fechado nao e recalculado.
// ---------------------------------------------------------------------
/** Regra vigente por classificacao para um mes (a de inicio mais recente). */
export function regrasVigentes(parametros, competencia) {
  const porClass = new Map();
  const validas = parametros
    .filter((p) => p.ativo && p.vigencia_inicio <= competencia && (!p.vigencia_fim || p.vigencia_fim >= competencia))
    .sort((a, b) => (a.vigencia_inicio < b.vigencia_inicio ? 1 : a.vigencia_inicio > b.vigencia_inicio ? -1 : b.id - a.id));
  for (const p of validas) if (!porClass.has(p.classificacao)) porClass.set(p.classificacao, p);
  return [...porClass.values()];
}

/**
 * @param competencia  'AAAA-MM-01'
 * @param setores      [{ id, classificacao, participa_penalizacao }] da unidade
 * @param areasComuns  [{ setor_id, nota_minima|null, ativo }]
 * @param parametros   [{ id, classificacao, nota_minima, pontos, vigencia_inicio, vigencia_fim, ativo }]
 * @param auditorias   [{ id, setor_id, tipo_auditoria, competencia, data_auditoria, criado_em, nota, cancelada_em }]
 * @param fechada      true se o mes esta fechado
 * @returns { ocorrencias: [{parametro_id, setor_id, auditoria_id, nota, nota_minima}],
 *            penalizacoes: [{auditoria_id, parametro_id, pontos}],
 *            notas: Map(auditoria_id -> { penalizacao, nota_final }) } ou null se fechado
 */
export function calcularPenalizacaoColetiva({ competencia, setores, areasComuns, parametros, auditorias, fechada = false }) {
  if (fechada) return null;
  const setorPorId = new Map(setores.map((s) => [s.id, s]));
  const areaPorSetor = new Map(areasComuns.map((a) => [a.setor_id, a]));
  const doMes = auditorias.filter((a) => a.competencia === competencia && !a.cancelada_em);
  const mensais = doMes.filter((a) => a.tipo_auditoria === TIPO_PENALIZAVEL);

  // ultima Auditoria do Mes (com nota) de cada setor
  const ultima = new Map();
  for (const a of mensais.filter((x) => x.nota !== null && x.nota !== undefined)) {
    const atual = ultima.get(a.setor_id);
    const maisNova = !atual || a.data_auditoria > atual.data_auditoria
      || (a.data_auditoria === atual.data_auditoria && a.criado_em > atual.criado_em);
    if (maisNova) ultima.set(a.setor_id, a);
  }

  const ocorrencias = [];
  const penalizacoes = [];
  for (const regra of regrasVigentes(parametros, competencia)) {
    const causas = [];
    for (const [setorId, a] of ultima) {
      const s = setorPorId.get(setorId);
      if (!s || s.classificacao !== regra.classificacao) continue;
      const ac = areaPorSetor.get(setorId);
      if (regra.classificacao === 'Áreas Comuns' && !(ac && ac.ativo)) continue;
      const minima = ac && ac.nota_minima !== null && ac.nota_minima !== undefined ? Number(ac.nota_minima) : Number(regra.nota_minima);
      if (paraMil(a.nota) < paraMil(minima)) causas.push({ parametro_id: regra.id, setor_id: setorId, auditoria_id: a.id, nota: Number(a.nota), nota_minima: minima });
    }
    if (!causas.length) continue;
    ocorrencias.push(...causas);
    const setoresCausa = new Set(causas.map((c) => c.setor_id));
    for (const a of mensais) {
      const s = setorPorId.get(a.setor_id);
      if (!s || !s.participa_penalizacao || setoresCausa.has(a.setor_id)) continue;
      penalizacoes.push({ auditoria_id: a.id, parametro_id: regra.id, pontos: Number(regra.pontos) });
    }
  }

  const notas = new Map();
  for (const a of doMes) {
    const totalMil = penalizacoes.filter((p) => p.auditoria_id === a.id).reduce((s, p) => s + paraMil(p.pontos), 0);
    const pen = deMil(totalMil);
    notas.set(a.id, { penalizacao: pen, nota_final: calcularNotaFinal(a.nota === undefined ? null : a.nota, pen) });
  }
  return { ocorrencias, penalizacoes, notas };
}

// ---------------------------------------------------------------------
// 4. Situacao de um agendamento do cronograma
// ---------------------------------------------------------------------
export function situacaoAgendamento({ status, data_programada }, hoje) {
  if (status === 'realizada') return 'Realizada';
  if (status === 'cancelada') return 'Cancelada';
  if (status === 'em_andamento') return 'Em andamento';
  if (data_programada < hoje) return 'Atrasada';
  return 'Pendente';
}

/** Data de hoje no fuso da operacao (America/Sao_Paulo), 'AAAA-MM-DD'. */
export function hojeSaoPaulo(agora = new Date()) {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Sao_Paulo', year: 'numeric', month: '2-digit', day: '2-digit' }).format(agora);
}

// ---------------------------------------------------------------------
// 5. Indicadores
// ---------------------------------------------------------------------
export function percentualConformidade(c, nc) {
  return c + nc > 0 ? c / (c + nc) : null;
}

export function faixaDesempenho(nota) {
  if (nota === null || nota === undefined) return null;
  const n = Number(nota);
  if (n >= 9) return 'Excelente';
  if (n >= 8) return 'Bom';
  if (n >= 7) return 'Regular';
  return 'Precisa melhorar';
}
