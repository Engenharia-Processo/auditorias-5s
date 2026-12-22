// Fotos das auditorias: usado pela Auditoria do Mes (auditar.js) e pela
// autoauditoria do Painel Publico (autoauditoria.js).

// ---------------------------------------------------------------------
// Compressao de foto: maior lado 1280 px, JPEG, ~150-300 KB
// (20 fotos por pergunta pedem arquivos leves para o celular e o Storage)
// ---------------------------------------------------------------------
export async function comprimirImagem(arquivo) {
  if (arquivo.type && !/^image\//.test(arquivo.type)) throw new Error('O arquivo não é uma imagem.');
  const bmp = await createImageBitmap(arquivo, { imageOrientation: 'from-image' });
  const escala = Math.min(1, 1280 / Math.max(bmp.width, bmp.height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.round(bmp.width * escala);
  canvas.height = Math.round(bmp.height * escala);
  canvas.getContext('2d').drawImage(bmp, 0, 0, canvas.width, canvas.height);
  bmp.close?.();
  for (const q of [0.65, 0.5, 0.38]) {
    const blob = await new Promise((ok) => canvas.toBlob(ok, 'image/jpeg', q));
    if (blob && blob.size <= 600 * 1024) return blob;
  }
  throw new Error('Foto muito grande mesmo após compressão.');
}
