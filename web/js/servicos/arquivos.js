// =====================================================================
// SERVICO DE ARQUIVOS (fotografias de evidencia)
// Independente do provedor: o formulario e os relatorios so conhecem
// estas funcoes. O endereco de cada foto segue um padrao fixo, guardado
// na tabela imagens, e e o mesmo em qualquer armazenamento:
//   <unidade_id>/<auditoria_id>/<pergunta_id>/<id_da_foto>.jpg
// =====================================================================
import { adaptadorArquivos, pronto } from '../infra/provedores.js';

export const TIPO_FOTO = 'image/jpeg';

export const arquivos = {
  /** Monta o endereco padrao de uma foto (organizado por auditoria e pergunta). */
  caminhoFoto: ({ unidadeId, auditoriaId, perguntaId, fotoId }) => `${unidadeId}/${auditoriaId}/${perguntaId}/${fotoId}.jpg`,

  /** Envia uma foto. Reenviar o mesmo caminho nao duplica. */
  async enviarFoto(caminho, blob) {
    await pronto;
    const { error } = await adaptadorArquivos.enviar(caminho, blob, TIPO_FOTO);
    if (error) throw error;
    return caminho;
  },

  /** Links temporarios para exibir fotos a quem tem permissao. { caminho: url } */
  async urlsTemporarias(caminhos, segundos = 300) {
    if (!caminhos.length) return {};
    await pronto;
    return adaptadorArquivos.urlsTemporarias(caminhos, segundos);
  },

  /** Exclusao autorizada (o provedor confere a permissao). */
  async excluir(caminhos) {
    await pronto;
    const { error } = await adaptadorArquivos.excluir(caminhos);
    if (error) throw error;
  },
};
