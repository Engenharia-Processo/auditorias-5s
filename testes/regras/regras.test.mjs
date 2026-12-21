// Testes das regras de negocio puras (sem banco). Rodar: node --test testes/regras/
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  calcularNota, calcularNotaFinal, contarResultados, validarAuditoria, calcularPenalizacaoColetiva,
  regrasVigentes, situacaoAgendamento, faixaDesempenho, competenciaDe, MAX_FOTOS_POR_PERGUNTA,
} from '../../web/js/regras/index.js';

test('nota: conformes / (conformes + nao conformes) x 10, 3 casas, N/A fora', () => {
  assert.equal(calcularNota(23, 2), 9.2);
  assert.equal(calcularNota(19, 7), 7.308);
  assert.equal(calcularNota(2, 1), 6.667);   // 6,6666... arredonda para cima
  assert.equal(calcularNota(1, 2), 3.333);
  assert.equal(calcularNota(0, 5), 0);
  assert.equal(calcularNota(0, 0), null);    // tudo N/A: sem nota
  assert.deepEqual(contarResultados([{ resultado: 'C' }, { resultado: 'NC' }, { resultado: 'NA' }, { resultado: 'C' }]), { c: 2, nc: 1, na: 1 });
});

test('nota final nunca fica negativa e nao tem erro de arredondamento', () => {
  assert.equal(calcularNotaFinal(9.2, 1), 8.2);
  assert.equal(calcularNotaFinal(0.5, 1), 0);
  assert.equal(calcularNotaFinal(7.308, 0.1), 7.208);
  assert.equal(calcularNotaFinal(null, 1), null);
});

test('validacao: tipo, responsavel, respostas, evidencia de NC, limite de fotos', () => {
  const perguntas = [{ id: 1 }, { id: 2 }];
  const ok = validarAuditoria({ tipo: 'Auditoria do Mês', responsavel: 'Ana', perguntas,
    respostas: [{ pergunta_id: 1, resultado: 'C' }, { pergunta_id: 2, resultado: 'NC', observacao: 'sujo' }] });
  assert.deepEqual(ok, []);
  const ruim = validarAuditoria({ tipo: 'Outro', responsavel: '', perguntas,
    respostas: [{ pergunta_id: 1, resultado: 'NC', qtd_fotos: MAX_FOTOS_POR_PERGUNTA + 1 }] });
  assert.equal(ruim.length, 4);
  const semEvidencia = validarAuditoria({ tipo: 'Auto Auditoria', responsavel: 'Ana', perguntas: [{ id: 1 }], respostas: [{ pergunta_id: 1, resultado: 'NC' }] });
  assert.match(semEvidencia[0], /foto ou observação/);
});

// Cenario base: unidade com 2 areas comuns, 1 operacional, 1 suporte, 1 que nao participa
const COMP = '2026-12-01';
const setores = [
  { id: 1, classificacao: 'Áreas Comuns', participa_penalizacao: true },
  { id: 2, classificacao: 'Áreas Comuns', participa_penalizacao: true },
  { id: 3, classificacao: 'Áreas Operacionais', participa_penalizacao: true },
  { id: 4, classificacao: 'Áreas de Suporte', participa_penalizacao: true },
  { id: 5, classificacao: 'Áreas Operacionais', participa_penalizacao: false },
];
const areasComuns = [{ setor_id: 1, nota_minima: null, ativo: true }, { setor_id: 2, nota_minima: null, ativo: true }];
const parametros = [{ id: 10, classificacao: 'Áreas Comuns', nota_minima: 8, pontos: 1, vigencia_inicio: '2026-01-01', vigencia_fim: null, ativo: true }];
const aud = (id, setor_id, nota, extra = {}) => ({ id, setor_id, nota, tipo_auditoria: 'Auditoria do Mês', competencia: COMP, data_auditoria: '2026-12-10', criado_em: `2026-12-10T10:00:0${id}`, cancelada_em: null, ...extra });

test('penalizacao coletiva: uma area comum abaixo -> todas as outras perdem 1 ponto', () => {
  const r = calcularPenalizacaoColetiva({ competencia: COMP, setores, areasComuns, parametros,
    auditorias: [aud(1, 1, 7.308), aud(2, 2, 9), aud(3, 3, 9.2), aud(4, 4, 10), aud(5, 5, 9)] });
  assert.equal(r.ocorrencias.length, 1);
  assert.equal(r.notas.get(1).penalizacao, 0);       // causadora nao e descontada
  assert.equal(r.notas.get(2).nota_final, 8);        // outra area comum e descontada
  assert.equal(r.notas.get(3).nota_final, 8.2);
  assert.equal(r.notas.get(4).nota_final, 9);
  assert.equal(r.notas.get(5).penalizacao, 0);       // nao participa
});

test('penalizacao nao multiplica com varias areas comuns abaixo', () => {
  const r = calcularPenalizacaoColetiva({ competencia: COMP, setores, areasComuns, parametros,
    auditorias: [aud(1, 1, 7), aud(2, 2, 6), aud(3, 3, 9.2)] });
  assert.equal(r.ocorrencias.length, 2);
  assert.equal(r.notas.get(3).penalizacao, 1);
  assert.equal(r.notas.get(1).penalizacao, 0);
  assert.equal(r.notas.get(2).penalizacao, 0);
});

test('Auto Auditoria nunca penaliza nem e penalizada; cancelada nao conta; mes fechado nao recalcula', () => {
  const r = calcularPenalizacaoColetiva({ competencia: COMP, setores, areasComuns, parametros,
    auditorias: [aud(1, 1, 5, { tipo_auditoria: 'Auto Auditoria' }), aud(3, 3, 9.2), aud(6, 2, 5, { cancelada_em: '2026-12-11' })] });
  assert.equal(r.ocorrencias.length, 0);
  assert.equal(r.notas.get(3).penalizacao, 0);
  const r2 = calcularPenalizacaoColetiva({ competencia: COMP, setores, areasComuns, parametros, auditorias: [aud(1, 1, 5), aud(3, 3, 9)] });
  assert.equal(r2.notas.get(3).penalizacao, 1);
  assert.equal(calcularPenalizacaoColetiva({ competencia: COMP, setores, areasComuns, parametros, auditorias: [], fechada: true }), null);
});

test('vale a ultima Auditoria do Mes da area e a nota minima propria da area comum', () => {
  const r = calcularPenalizacaoColetiva({ competencia: COMP, setores, areasComuns, parametros,
    auditorias: [aud(1, 1, 7, { data_auditoria: '2026-12-05' }), aud(7, 1, 9, { data_auditoria: '2026-12-20' }), aud(3, 3, 9)] });
  assert.equal(r.ocorrencias.length, 0);
  const proprias = [{ setor_id: 1, nota_minima: 9.5, ativo: true }, { setor_id: 2, nota_minima: null, ativo: true }];
  const r2 = calcularPenalizacaoColetiva({ competencia: COMP, setores, areasComuns: proprias, parametros, auditorias: [aud(1, 1, 9), aud(3, 3, 9)] });
  assert.equal(r2.ocorrencias[0].nota_minima, 9.5);
  assert.equal(r2.notas.get(3).nota_final, 8);
});

test('regra vigente: a de inicio mais recente ate o mes', () => {
  const ps = [...parametros, { id: 11, classificacao: 'Áreas Comuns', nota_minima: 8, pontos: 2, vigencia_inicio: '2027-01-01', vigencia_fim: null, ativo: true }];
  assert.equal(regrasVigentes(ps, '2026-12-01')[0].pontos, 1);
  assert.equal(regrasVigentes(ps, '2027-02-01')[0].pontos, 2);
});

test('situacao do agendamento e faixas de desempenho', () => {
  const hoje = '2026-12-18';
  assert.equal(situacaoAgendamento({ status: 'agendada', data_programada: '2026-12-10' }, hoje), 'Atrasada');
  assert.equal(situacaoAgendamento({ status: 'em_andamento', data_programada: '2026-12-10' }, hoje), 'Em andamento');
  assert.equal(situacaoAgendamento({ status: 'agendada', data_programada: '2026-12-20' }, hoje), 'Pendente');
  assert.equal(situacaoAgendamento({ status: 'realizada', data_programada: '2026-12-01' }, hoje), 'Realizada');
  assert.equal(faixaDesempenho(9), 'Excelente');
  assert.equal(faixaDesempenho(7.999), 'Regular');
  assert.equal(competenciaDe('2026-12-18'), '2026-12-01');
});
