// =====================================================================
// CONTRATO DA CAMADA DE ACESSO AOS DADOS (neutro, sem fornecedor)
//
// As telas e os servicos descrevem O QUE querem (recurso, campos, filtros,
// ordem, pagina) com o construtor Consulta abaixo. O adaptador do provedor
// ativo (infra/<provedor>/) traduz a descricao para o banco real.
//
// Para trocar de banco, implemente um novo adaptador com as mesmas funcoes
// (ver docs/ARQUITETURA.md, secao "Como criar um adaptador").
//
// Formato de retorno de toda operacao: { data, error }
//   data  -> lista (padrao), um objeto (.um()/.talvezUm()) ou null
//   error -> null ou ErroDados { codigo, message, detalhe }
// =====================================================================

/** Erro padronizado: as telas so conhecem este formato. */
export class ErroDados extends Error {
  constructor(codigo, mensagem, detalhe = null) {
    super(mensagem);
    this.name = 'ErroDados';
    this.codigo = codigo; // 'sem_permissao' | 'sessao_expirada' | 'sem_conexao' | 'nao_encontrado' | 'conflito' | 'regra' | 'desconhecido'
    this.detalhe = detalhe;
  }
}

/** Operadores aceitos nos filtros. Todo adaptador deve implementar todos. */
export const OPERADORES = ['igual', 'diferente', 'maior', 'maiorIgual', 'menor', 'menorIgual', 'em', 'nulo'];

/**
 * Descricao neutra de uma consulta ou alteracao.
 * Campos aceitam projecao aninhada por chave estrangeira:
 *   'id, nome, setores(nome, classificacao), respostas(resultado, perguntas(texto))'
 * Cada relacao aninhada segue uma chave estrangeira documentada em docs/MODELO_DE_DADOS.md.
 */
export class Consulta {
  constructor(executor, recurso) {
    this._executor = executor;
    this.descricao = {
      recurso, operacao: 'ler', campos: '*', filtros: [], ordem: [],
      limite: null, faixa: null, cardinalidade: 'muitos', valores: null, retornar: null,
    };
  }

  // ---- projecao
  campos(lista) {
    if (this.descricao.operacao === 'ler') this.descricao.campos = lista;
    else this.descricao.retornar = lista; // inserir(...).campos('id') devolve o id criado
    return this;
  }

  // ---- filtros
  _f(op, campo, valor) { this.descricao.filtros.push({ campo, op, valor }); return this; }
  igual(c, v) { return this._f('igual', c, v); }
  diferente(c, v) { return this._f('diferente', c, v); }
  maior(c, v) { return this._f('maior', c, v); }
  maiorIgual(c, v) { return this._f('maiorIgual', c, v); }
  menor(c, v) { return this._f('menor', c, v); }
  menorIgual(c, v) { return this._f('menorIgual', c, v); }
  em(c, lista) { return this._f('em', c, lista); }
  nulo(c) { return this._f('nulo', c, null); }

  // ---- ordem e paginacao
  ordenar(campo, opcoes = {}) { this.descricao.ordem.push({ campo, desc: !!opcoes.desc }); return this; }
  limite(n) { this.descricao.limite = n; return this; }
  faixa(de, ate) { this.descricao.faixa = { de, ate }; return this; }

  // ---- cardinalidade
  um() { this.descricao.cardinalidade = 'um'; return this; }
  talvezUm() { this.descricao.cardinalidade = 'talvezUm'; return this; }

  // ---- alteracoes (exigem filtros em atualizar/excluir)
  inserir(valores) { this.descricao.operacao = 'inserir'; this.descricao.valores = valores; return this; }
  atualizar(valores) { this.descricao.operacao = 'atualizar'; this.descricao.valores = valores; return this; }
  excluir() { this.descricao.operacao = 'excluir'; return this; }

  // Executa ao usar await
  then(resolver, rejeitar) {
    const d = this.descricao;
    if ((d.operacao === 'atualizar' || d.operacao === 'excluir') && !d.filtros.length) {
      return Promise.resolve({ data: null, error: new ErroDados('regra', 'Alteração sem filtro bloqueada pela camada de dados.') }).then(resolver, rejeitar);
    }
    return this._executor(d).then(resolver, rejeitar);
  }
}

/** Funcoes obrigatorias de cada adaptador (verificadas ao iniciar). */
export const CONTRATO = {
  dados: ['iniciar', 'executarConsulta', 'executarOperacao', 'chamarServico'],
  arquivos: ['enviar', 'urlsTemporarias', 'excluir'],
  autenticacao: ['sessao', 'entrarComSenha', 'entrarComProvedor', 'enviarLinkAcesso', 'trocarSenha', 'sair', 'aoMudarSessao'],
};

export function validarAdaptador(tipo, nome, adaptador) {
  const faltando = CONTRATO[tipo].filter((f) => typeof adaptador?.[f] !== 'function');
  if (faltando.length) throw new Error(`Adaptador de ${tipo} "${nome}" incompleto: falta ${faltando.join(', ')}.`);
  return adaptador;
}
