// =====================================================================
// SERVICO DE DADOS - porta unica das telas para o banco.
// As telas usam:
//   dados.de('setores').campos('id, nome').igual('unidade_id', 1).ordenar('nome')
//   dados.executar('registrar_auditoria', { p_dados: ... })   // operacao de negocio
//   dados.servico('gerenciar-usuario', { acao: ... })          // servico de servidor
// e nunca a biblioteca de um fornecedor.
// =====================================================================
import { Consulta, ErroDados } from '../infra/contrato.js';
import { adaptadorDados, pronto } from '../infra/provedores.js';

const executor = async (descricao) => { await pronto; return adaptadorDados.executarConsulta(descricao); };

export const dados = {
  /** Inicia uma consulta ou alteracao sobre um recurso (tabela ou visao). */
  de: (recurso) => new Consulta(executor, recurso),

  /** Executa uma operacao de negocio do servidor. */
  async executar(operacao, parametros) { await pronto; return adaptadorDados.executarOperacao(operacao, parametros); },

  /** Chama um servico de servidor (ex.: criacao de usuarios). */
  async servico(nome, corpo) { await pronto; return adaptadorDados.chamarServico(nome, corpo); },

  /** Le todas as paginas de uma consulta (montar() deve criar a consulta a cada chamada). */
  async todos(montar, tamanho = 1000, maximo = 100000) {
    const linhas = [];
    for (let de = 0; de < maximo; de += tamanho) {
      const { data, error } = await montar().faixa(de, de + tamanho - 1);
      if (error) throw error;
      linhas.push(...data);
      if (data.length < tamanho) break;
    }
    return linhas;
  },

  /** Consulta por lista de ids em lotes (evita URLs/consultas grandes demais). */
  async emLotes(ids, montar, tamanho = 150) {
    const out = [];
    for (let i = 0; i < ids.length; i += tamanho) {
      const { data, error } = await montar(ids.slice(i, i + tamanho));
      if (error) throw error;
      out.push(...data);
    }
    return out;
  },
};

export { ErroDados };
