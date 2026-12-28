// =====================================================================
// ADMIN › PADROES 5S (v1.10)
// Cadastrar, editar, consultar, ativar e desativar as fotos padrao e as
// etiquetas padrao de identificacao. Permissao "Padroes 5S: gerenciar"
// (o Administrador Mestre tem; Analista so se o Mestre conceder).
// O banco confere tudo de novo (funcoes salvar_padrao_*, definir_situacao_padrao).
// Cada gravacao = versao nova; a anterior fica no historico. Nada e apagado.
// =====================================================================
import { dados, arquivos, h, trocar, aviso, mensagemErro, fmtData, carregando, abrirModal } from './comum.js';
import { lerArquivoModelo, fotosDoPowerPoint, limiteSugerido, TIPOS_ACEITOS, MIME_ARQUIVO } from './padroes/leitor.js';
import { desenharEtiqueta, valoresDosCampos, medidaTexto } from './padroes/modelo.js';
import { situacaoLiberacao, MSG_BLOQUEIO } from './impressao.js';

let ctx;       // { painel, unidades, nomeUnidade }
let setores = [];
let sub = 'etiquetas';
const campo = (rotulo, controle, ajuda) => h('label', null, rotulo, controle, ajuda ? h('small', { class: 'sutil' }, ajuda) : null);
const SITUACAO = { ativo: 'Ativo', inativo: 'Inativo · fora de circulação', rascunho: 'Rascunho · não disponível' };
const novoId = () => (crypto.randomUUID ? crypto.randomUUID() : '10000000-1000-4000-8000-100000000000'.replace(/[018]/g, (c) => (c ^ (crypto.getRandomValues(new Uint8Array(1))[0] & (15 >> (c / 4)))).toString(16)));

export async function abaPadroes(contexto) {
  ctx = contexto;
  const { data, error } = await dados.de('setores').campos('id, nome, unidade_id, classificacao, ativo').ordenar('nome');
  if (error) throw error;
  setores = data || [];
  desenharSub();
}

function desenharSub() {
  const SUBS = [['etiquetas', 'Etiquetas'], ['fotos', 'Fotos padrão'], ['uso', 'Utilização'], ['impressao', 'Impressão e exportação']];
  const corpo = h('div', null, carregando());
  const botoes = SUBS.map(([id, nome]) => h('button', { class: 'botao', role: 'tab', 'aria-selected': String(id === sub), onclick: () => { sub = id; desenharSub(); } }, nome));
  trocar(ctx.painel, h('section', { class: 'cartao' }, h('h2', null, 'Gerenciamento de Padrões 5S'),
    h('p', { class: 'sutil' }, 'Só aparece no Painel Público o que estiver ativo. Desativar retira de circulação e mantém o histórico. O arquivo original e as fotos oficiais nunca são alterados: cada gravação cria uma versão nova.'),
    h('div', { class: 'abas', role: 'tablist' }, botoes)), corpo);
  const fn = { etiquetas: listaEtiquetas, fotos: listaFotos, uso: utilizacao, impressao: liberacaoImpressao }[sub];
  fn(corpo).catch((e) => trocar(corpo, h('p', { class: 'erro' }, mensagemErro(e))));
}

const local = (x) => [x.setor_id ? setores.find((s) => s.id === x.setor_id)?.nome : null, x.unidade_id ? ctx.nomeUnidade(x.unidade_id) : 'todas as unidades'].filter(Boolean).join(' · ');
function seletoresLocal(inicialUn, inicialSetor) {
  const un = h('select', null, h('option', { value: '' }, 'Todas as unidades'), ctx.unidades.map((u) => h('option', { value: u.id }, u.nome)));
  const se = h('select');
  const encher = () => {
    trocar(se, h('option', { value: '' }, 'Nenhum setor específico'), setores.filter((s) => (s.ativo || s.id === inicialSetor) && (!un.value || String(s.unidade_id) === un.value))
      .map((s) => h('option', { value: s.id }, un.value ? s.nome : `${s.nome} · ${ctx.nomeUnidade(s.unidade_id)}`)));
  };
  un.value = inicialUn ? String(inicialUn) : '';
  encher();
  se.value = inicialSetor ? String(inicialSetor) : '';
  un.addEventListener('change', encher);
  return { un, se };
}

async function situacao(tipo, x, nova) {
  const { error } = await dados.executar('definir_situacao_padrao', { p_tipo: tipo, p_id: x.id, p_situacao: nova });
  if (error) { aviso(mensagemErro(error), 'erro', 8000); return; }
  aviso(nova === 'ativo' ? 'Disponível no Painel Público.' : 'Retirado de circulação. O histórico foi mantido.', 'ok');
  desenharSub();
}

async function historico(tipo, x) {
  const corpo = h('div', null, carregando());
  abrirModal(`Histórico · ${x.nome}`, corpo);
  const { data, error } = await dados.de('padroes_versoes').campos('versao, motivo, registrado_em, dados').igual('tipo', tipo).igual('padrao_id', x.id).ordenar('versao', { desc: true });
  if (error) { trocar(corpo, h('p', { class: 'erro' }, mensagemErro(error))); return; }
  trocar(corpo, h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
    h('thead', null, h('tr', null, ['Versão', 'Gravada em', 'Motivo', 'Nome', tipo === 'foto' ? 'Fotos' : 'Arquivo'].map((t) => h('th', null, t)))),
    h('tbody', null, data.map((v) => h('tr', null, h('td', { 'data-rotulo': 'Versão' }, String(v.versao)), h('td', { 'data-rotulo': 'Gravada em' }, new Date(v.registrado_em).toLocaleString('pt-BR')),
      h('td', { 'data-rotulo': 'Motivo' }, v.motivo), h('td', { 'data-rotulo': 'Nome' }, v.dados?.nome || '—'),
      h('td', { 'data-rotulo': tipo === 'foto' ? 'Fotos' : 'Arquivo' }, tipo === 'foto' ? String(v.dados?.imagens?.length || 0) : v.dados?.arquivo_nome || '—')))))),
  h('p', { class: 'sutil' }, 'As versões anteriores ficam guardadas e não podem ser alteradas nem apagadas.'));
}

// =====================================================================
// ETIQUETAS
// =====================================================================
async function listaEtiquetas(corpo) {
  const { data, error } = await dados.de('padroes_etiquetas').campos('*').ordenar('nome');
  if (error) throw error;
  const form = h('div');
  trocar(corpo, h('section', { class: 'cartao' },
    h('div', { class: 'titulo-acoes' }, h('h2', null, 'Etiquetas padrão de identificação'),
      h('div', { class: 'acoes' }, h('button', { class: 'botao botao-primario', type: 'button', onclick: () => formEtiqueta(form, null) }, '+ Nova etiqueta'))),
    data.length ? h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
      h('thead', null, h('tr', null, ['Modelo', 'Setor · Unidade', 'Medida', 'Arquivo original', 'Versão', 'Situação', 'Ações'].map((t) => h('th', null, t)))),
      h('tbody', null, data.map((x) => h('tr', null,
        h('td', { 'data-rotulo': 'Modelo' }, h('strong', null, x.nome), h('div', { class: 'sutil' }, x.categoria)),
        h('td', { 'data-rotulo': 'Setor · Unidade' }, local(x)),
        h('td', { 'data-rotulo': 'Medida' }, `${medidaTexto(x.largura_mm, x.altura_mm, x.unidade_medida)} · ${x.orientacao}`),
        h('td', { 'data-rotulo': 'Arquivo original' }, h('button', { class: 'botao botao-leve', type: 'button', onclick: () => baixarOriginal(x) }, `.${x.arquivo_tipo}`),
          x.leitura?.status !== 'interpretado' ? h('div', { class: 'erro' }, 'Não interpretado') : null),
        h('td', { 'data-rotulo': 'Versão' }, String(x.versao)),
        h('td', { 'data-rotulo': 'Situação' }, h('span', { class: `etiqueta situacao-${x.situacao === 'ativo' ? 'Concluído' : 'Cancelada'}` }, SITUACAO[x.situacao])),
        h('td', { 'data-rotulo': 'Ações' }, h('div', { class: 'doc-botoes' },
          h('button', { class: 'botao', type: 'button', onclick: () => formEtiqueta(form, x) }, 'Editar'),
          x.situacao === 'ativo' ? h('button', { class: 'botao', type: 'button', onclick: () => situacao('etiqueta', x, 'inativo') }, 'Desativar')
            : h('button', { class: 'botao', type: 'button', disabled: x.leitura?.status !== 'interpretado', title: x.leitura?.status !== 'interpretado' ? 'Arquivo não interpretado: não pode ser disponibilizado' : null, onclick: () => situacao('etiqueta', x, 'ativo') }, 'Ativar'),
          h('button', { class: 'botao', type: 'button', onclick: () => historico('etiqueta', x) }, 'Histórico'))))))))
      : h('p', { class: 'vazio' }, 'Nenhuma etiqueta cadastrada.')), form);
}

async function baixarOriginal(x) {
  const urls = await arquivos.urlsPadroes([x.arquivo_caminho], 120);
  if (!urls[x.arquivo_caminho]) { aviso('Arquivo original indisponível.', 'erro'); return; }
  const a = h('a', { href: urls[x.arquivo_caminho], download: x.arquivo_nome, rel: 'noopener' });
  document.body.appendChild(a); a.click(); a.remove();
}

function formEtiqueta(alvo, x) {
  let leitura = null;      // resultado do leitor (arquivo novo)
  let arquivo = null;
  let urlsLocais = {};
  const nome = h('input', { type: 'text', maxlength: '120', required: true, value: x?.nome || '' });
  const categoria = h('input', { type: 'text', maxlength: '60', required: true, value: x?.categoria || '', list: 'categorias-etiqueta' });
  const { un, se } = seletoresLocal(x?.unidade_id, x?.setor_id);
  const descricao = h('textarea', { rows: '2', maxlength: '1000' }); descricao.value = x?.descricao || '';
  const orientacoes = h('textarea', { rows: '3', maxlength: '1500', placeholder: 'Onde colar, material e conservação.' }); orientacoes.value = x?.orientacoes || '';
  const unidadeMedida = h('select', null, h('option', { value: 'cm' }, 'cm'), h('option', { value: 'mm' }, 'mm')); unidadeMedida.value = x?.unidade_medida || 'cm';
  const orientacao = h('select', null, h('option', { value: 'retrato' }, 'retrato'), h('option', { value: 'paisagem' }, 'paisagem')); orientacao.value = x?.orientacao || 'retrato';
  const motivo = h('input', { type: 'text', maxlength: '200', placeholder: 'Opcional' });
  const inpArq = h('input', { type: 'file', accept: TIPOS_ACEITOS });
  const caixaLeitura = h('div');
  const previa = h('div', { class: 'previa-etiqueta' });
  const medida = h('strong');
  let campos = [];  // [{id, texto, editavel, rotulo, max, maiusculas}]

  const modeloAtual = () => (leitura ? (leitura.status === 'interpretado' ? leitura.modelo : null) : x?.modelo || null);
  const desenharPrevia = () => {
    const m = modeloAtual();
    if (!m) { trocar(previa, h('p', { class: 'sutil' }, 'Sem prévia: o arquivo não foi interpretado.')); return; }
    const urls = leitura ? urlsLocais : urlsLocais;
    const d = desenharEtiqueta(m, valoresDosCampos(m, [], {}), urls);
    trocar(previa, h('div', { class: 'previa-escala' }, d));
    requestAnimationFrame(() => { const k = Math.min(1, (previa.clientWidth - 16) / d.offsetWidth); d.parentElement.style.transform = `scale(${k})`; d.parentElement.style.height = `${d.offsetHeight * k}px`; });
  };
  const desenharCampos = () => {
    const m = modeloAtual();
    if (!m) { trocar(caixaLeitura, avisoLeitura()); return; }
    trocar(caixaLeitura, avisoLeitura(),
      h('h3', null, 'Campos encontrados · marque o que o usuário pode preencher'),
      campos.map((c) => {
        const ed = h('input', { type: 'checkbox', checked: c.editavel });
        const rot = h('input', { type: 'text', maxlength: '80', value: c.rotulo, 'aria-label': 'Nome do campo' });
        const max = h('input', { type: 'number', min: '1', max: '200', step: '1', value: String(c.max), class: 'campo-curto', 'aria-label': 'Limite de caracteres' });
        const mai = h('input', { type: 'checkbox', checked: c.maiusculas });
        ed.addEventListener('change', () => { c.editavel = ed.checked; });
        rot.addEventListener('input', () => { c.rotulo = rot.value; });
        max.addEventListener('input', () => { c.max = Number(max.value); });
        mai.addEventListener('change', () => { c.maiusculas = mai.checked; });
        return h('div', { class: 'campo-modelo' }, h('label', { class: 'linha-check' }, ed, h('span', null, `“${c.texto.length > 60 ? `${c.texto.slice(0, 60)}…` : c.texto}”`, c.variavel ? h('small', { class: 'sutil' }, ` · muda entre as etiquetas do arquivo (${c.exemplos.length} textos diferentes)`) : h('small', { class: 'sutil' }, ' · fixo no arquivo'))),
          h('div', { class: 'faixa-linha' }, campo('Nome do campo', rot), campo('Limite de caracteres', max), h('label', { class: 'linha-check' }, mai, 'Sempre em maiúsculas')));
      }),
      h('p', { class: 'sutil' }, 'Logotipo, bordas, fonte, cores, medidas e posições: sempre protegidos.'));
  };
  const avisoLeitura = () => {
    const st = leitura ? leitura.status : x?.leitura?.status;
    const resumo = leitura ? leitura.resumo : x?.leitura?.resumo;
    const msg = leitura ? leitura.mensagem : x?.leitura?.mensagem;
    const avisos = leitura ? leitura.avisos : x?.leitura?.avisos;
    return h('div', { class: st === 'interpretado' ? 'aviso-agenda' : 'aviso-bloqueio', role: 'status' },
      h('strong', null, st === 'interpretado' ? `Lido: ${resumo || ''}` : 'Não foi possível interpretar o arquivo'),
      msg ? h('div', null, msg) : null, (avisos || []).map((a) => h('div', null, a)));
  };
  const carregarCampos = (m, existentes) => {
    const tx = leitura ? leitura.textos : (m?.elementos || []).filter((e) => e.tipo === 'texto').map((e) => ({ id: e.id, texto: e.texto, exemplos: [e.texto], variavel: false,
      pt: e.fonte?.pt || 11, negrito: e.fonte?.negrito, maiusculas: e.texto === e.texto.toLocaleUpperCase('pt-BR'), largura_mm: e.w }));
    campos = tx.map((t, i) => {
      const ex = (existentes || []).find((c) => c.id === t.id);
      return { id: t.id, texto: t.texto, exemplos: t.exemplos, variavel: t.variavel, editavel: ex ? true : (existentes ? false : t.variavel),
        rotulo: ex?.rotulo || (t.variavel ? 'Texto de identificação' : `Texto ${i + 1}`), max: ex?.max || limiteSugerido(t), maiusculas: ex ? !!ex.maiusculas : t.maiusculas };
    });
    if (!existentes && campos.length && !campos.some((c) => c.editavel)) campos.at(-1).editavel = true;
  };

  inpArq.addEventListener('change', async () => {
    arquivo = inpArq.files?.[0] || null;
    if (!arquivo) return;
    trocar(caixaLeitura, carregando('Lendo o arquivo...'));
    leitura = await lerArquivoModelo(arquivo);
    for (const u of Object.values(urlsLocais)) if (u.startsWith('blob:')) URL.revokeObjectURL(u);
    urlsLocais = {};
    if (leitura.status === 'interpretado') {
      for (const im of leitura.imagens) { const chave = `local:${im.id}`; urlsLocais[chave] = URL.createObjectURL(new Blob([im.bytes], { type: im.mime })); }
      leitura.modelo.imagens = leitura.modelo.imagens.map((i) => ({ ...i, caminho: `local:${i.id}` }));
      orientacao.value = leitura.modelo.orientacao;
      medida.textContent = `${medidaTexto(leitura.modelo.largura_mm, leitura.modelo.altura_mm, unidadeMedida.value)} · folha com ${leitura.modelo.folha.copias} etiqueta(s) (lidas do arquivo)`;
      carregarCampos(leitura.modelo, null);
    } else {
      medida.textContent = 'não lidas: o arquivo não foi interpretado';
      campos = [];
    }
    desenharCampos(); desenharPrevia();
  });
  unidadeMedida.addEventListener('change', () => { const m = modeloAtual(); if (m) medida.textContent = `${medidaTexto(m.largura_mm, m.altura_mm, unidadeMedida.value)} · folha com ${m.folha?.copias || 1} etiqueta(s) (lidas do arquivo)`; });

  const salvar = h('button', { class: 'botao botao-primario', type: 'submit' }, x ? 'Gravar nova versão' : 'Cadastrar etiqueta');
  const formEl = h('form', { class: 'cartao', onsubmit: async (e) => {
    e.preventDefault();
    if (!x && !arquivo) { aviso('Escolha o arquivo original do modelo.', 'erro'); return; }
    if (nome.value.trim().length < 2 || categoria.value.trim().length < 2) { aviso('Informe o nome e a categoria.', 'erro'); return; }
    const m = modeloAtual();
    const liberados = campos.filter((c) => c.editavel);
    if (m && liberados.some((c) => !c.rotulo.trim() || !(c.max >= 1 && c.max <= 200))) { aviso('Cada campo liberado precisa de nome e limite de 1 a 200 caracteres.', 'erro'); return; }
    salvar.disabled = true; salvar.textContent = 'Gravando...';
    try {
      const id = x?.id || novoId();
      const versao = (x?.versao || 0) + 1;
      let arq = x ? { caminho: x.arquivo_caminho, nome: x.arquivo_nome, tipo: x.arquivo_tipo, tamanho: x.arquivo_tamanho } : null;
      let modelo = m ? JSON.parse(JSON.stringify(m)) : null;
      let leituraGravar = x?.leitura;
      if (arquivo) {
        const ext = leitura.tipo;
        const caminho = `etiquetas/${id}/v${versao}/original.${ext}`;
        await arquivos.enviarPadrao(caminho, arquivo, MIME_ARQUIVO[ext]);
        arq = { caminho, nome: arquivo.name.slice(0, 200), tipo: ext, tamanho: arquivo.size };
        leituraGravar = { status: leitura.status, mensagem: leitura.mensagem || null, resumo: leitura.resumo || null, avisos: leitura.avisos || [] };
        if (modelo) {
          for (const im of leitura.imagens) {
            const c = `etiquetas/${id}/v${versao}/${im.id}.${im.ext}`;
            await arquivos.enviarPadrao(c, new Blob([im.bytes], { type: im.mime }), im.mime);
            const ref = modelo.imagens.find((i) => i.id === im.id); if (ref) ref.caminho = c;
          }
        }
      }
      const { error } = await dados.executar('salvar_padrao_etiqueta', { dados: {
        id, versao, nome: nome.value.trim(), categoria: categoria.value.trim(), descricao: descricao.value, orientacoes: orientacoes.value,
        unidade_id: un.value ? Number(un.value) : null, setor_id: se.value ? Number(se.value) : null,
        largura_mm: modelo?.largura_mm || x?.largura_mm || 10, altura_mm: modelo?.altura_mm || x?.altura_mm || 10,
        unidade_medida: unidadeMedida.value, orientacao: orientacao.value, copias_folha: modelo?.folha?.copias || 1,
        arquivo_caminho: arq.caminho, arquivo_nome: arq.nome, arquivo_tipo: arq.tipo, arquivo_tamanho: arq.tamanho,
        leitura: leituraGravar, modelo, campos: liberados.map((c) => ({ id: c.id, rotulo: c.rotulo.trim(), max: Number(c.max), maiusculas: !!c.maiusculas })),
        motivo: motivo.value } });
      if (error) throw error;
      aviso(leituraGravar.status === 'interpretado' ? (x?.situacao === 'ativo' ? 'Nova versão gravada e em uso no Painel Público.' : 'Gravado como rascunho. Use “Ativar” para disponibilizar no Painel Público.')
        : 'Gravado, mas o arquivo não pôde ser interpretado: o modelo não será disponibilizado.', leituraGravar.status === 'interpretado' ? 'ok' : 'alerta', 8000);
      desenharSub();
    } catch (err) {
      aviso(mensagemErro(err), 'erro', 8000);
      salvar.disabled = false; salvar.textContent = x ? 'Gravar nova versão' : 'Cadastrar etiqueta';
    }
  } },
  h('h2', null, x ? `Editar etiqueta · versão ${x.versao}` : 'Cadastrar etiqueta padrão'),
  h('datalist', { id: 'categorias-etiqueta' }, ['Piso produtivo', 'Prateleira', 'Armário', 'Equipamento', 'Quadro'].map((c) => h('option', { value: c }))),
  h('div', { class: 'grade-form' }, campo('Nome do modelo', nome), campo('Categoria', categoria), campo('Unidade', un), campo('Setor relacionado', se),
    campo('Unidade de medida', unidadeMedida), campo('Orientação', orientacao)),
  h('p', null, 'Dimensões (largura × altura): ', medida),
  campo('Descrição', descricao), campo('Orientações de uso', orientacoes),
  campo(x ? 'Trocar arquivo original (opcional)' : 'Arquivo original', inpArq, 'Aceita .xlsx, .pptx, .docx e .pdf · o original fica guardado como está'),
  h('h3', null, 'Leitura do arquivo'), caixaLeitura, h('h3', null, 'Prévia'), previa,
  x ? campo('Motivo da alteração', motivo) : null,
  h('div', { class: 'acoes' }, h('button', { class: 'botao', type: 'button', onclick: () => trocar(alvo) }, 'Cancelar'), salvar));

  trocar(alvo, formEl);
  if (x) {
    medida.textContent = `${medidaTexto(x.largura_mm, x.altura_mm, x.unidade_medida)} · folha com ${x.copias_folha} etiqueta(s)`;
    carregarCampos(x.modelo, x.campos || []);
    desenharCampos();
    const caminhos = (x.modelo?.imagens || []).map((i) => i.caminho);
    arquivos.urlsPadroes(caminhos, 600).then((u) => { urlsLocais = u; desenharPrevia(); }).catch(() => desenharPrevia());
  } else {
    medida.textContent = 'lidas do arquivo ao escolher';
    trocar(caixaLeitura, h('p', { class: 'sutil' }, 'Escolha o arquivo: o app lê o modelo e mostra os campos encontrados.'));
    trocar(previa, h('p', { class: 'sutil' }, 'A prévia aparece depois da leitura.'));
  }
  formEl.scrollIntoView({ behavior: 'smooth', block: 'start' });
}

// =====================================================================
// FOTOS PADRAO
// =====================================================================
async function listaFotos(corpo) {
  const { data, error } = await dados.de('padroes_fotos').campos('*').ordenar('nome');
  if (error) throw error;
  const urls = await arquivos.urlsPadroes(data.map((x) => x.imagens?.[0]?.caminho).filter(Boolean), 600).catch(() => ({}));
  const form = h('div');
  trocar(corpo, h('section', { class: 'cartao' },
    h('div', { class: 'titulo-acoes' }, h('h2', null, 'Fotos padrão'),
      h('div', { class: 'acoes' }, h('button', { class: 'botao botao-primario', type: 'button', onclick: () => formFoto(form, null) }, '+ Nova foto padrão'))),
    data.length ? h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
      h('thead', null, h('tr', null, ['Foto', 'Padrão', 'Setor · Unidade', 'Incluída em', 'Foto do usuário', 'Versão', 'Situação', 'Ações'].map((t) => h('th', null, t)))),
      h('tbody', null, data.map((x) => h('tr', null,
        h('td', { 'data-rotulo': 'Foto' }, urls[x.imagens?.[0]?.caminho] ? h('img', { class: 'miniatura', src: urls[x.imagens[0].caminho], alt: '' }) : '—'),
        h('td', { 'data-rotulo': 'Padrão' }, h('strong', null, x.nome), h('div', { class: 'sutil' }, `${x.categoria} · ${x.imagens.length} foto(s)`)),
        h('td', { 'data-rotulo': 'Setor · Unidade' }, local(x)),
        h('td', { 'data-rotulo': 'Incluída em' }, fmtData(x.incluido_em)),
        h('td', { 'data-rotulo': 'Foto do usuário' }, x.permite_foto_usuario ? 'Liberada' : 'Não'),
        h('td', { 'data-rotulo': 'Versão' }, String(x.versao)),
        h('td', { 'data-rotulo': 'Situação' }, h('span', { class: `etiqueta situacao-${x.situacao === 'ativo' ? 'Concluído' : 'Cancelada'}` }, SITUACAO[x.situacao])),
        h('td', { 'data-rotulo': 'Ações' }, h('div', { class: 'doc-botoes' },
          h('button', { class: 'botao', type: 'button', onclick: () => formFoto(form, x) }, 'Editar'),
          h('button', { class: 'botao', type: 'button', onclick: () => situacao('foto', x, x.situacao === 'ativo' ? 'inativo' : 'ativo') }, x.situacao === 'ativo' ? 'Desativar' : 'Ativar'),
          h('button', { class: 'botao', type: 'button', onclick: () => historico('foto', x) }, 'Histórico'))))))))
      : h('p', { class: 'vazio' }, 'Nenhuma foto padrão cadastrada.')), form);
}

// Foto nova: aplica a rotacao da camera e grava em JPEG (lado maior ate 2400 px)
async function prepararFoto(blob) {
  const bmp = await createImageBitmap(blob, { imageOrientation: 'from-image' });
  const k = Math.min(1, 2400 / Math.max(bmp.width, bmp.height));
  const c = document.createElement('canvas');
  c.width = Math.round(bmp.width * k); c.height = Math.round(bmp.height * k);
  const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.drawImage(bmp, 0, 0, c.width, c.height);
  const saida = await new Promise((ok) => c.toBlob(ok, 'image/jpeg', 0.9));
  return { blob: saida, largura: c.width, altura: c.height, url: URL.createObjectURL(saida) };
}

function formFoto(alvo, x) {
  const nome = h('input', { type: 'text', maxlength: '120', required: true, value: x?.nome || '' });
  const categoria = h('input', { type: 'text', maxlength: '60', required: true, value: x?.categoria || 'Ambiente', list: 'categorias-foto' });
  const { un, se } = seletoresLocal(x?.unidade_id, x?.setor_id);
  const descricao = h('textarea', { rows: '3', maxlength: '1000', placeholder: 'Como o ambiente deve estar.' }); descricao.value = x?.descricao || '';
  const permite = h('input', { type: 'checkbox', checked: !!x?.permite_foto_usuario });
  const motivo = h('input', { type: 'text', maxlength: '200', placeholder: 'Opcional' });
  let fotos = (x?.imagens || []).map((i) => ({ ...i, existente: true, url: null }));
  const grade = h('div', { class: 'fotos-padrao' });
  const desenharFotos = () => trocar(grade, fotos.length ? fotos.map((f, i) => h('figure', { class: 'foto-padrao-admin' },
    f.url ? h('img', { src: f.url, alt: `Foto ${i + 1}` }) : h('div', { class: 'foto-indisponivel' }, 'Carregando...'),
    h('figcaption', null, `${f.largura} × ${f.altura} px${f.existente ? ' · já gravada' : ' · nova'}`,
      h('button', { class: 'botao botao-leve', type: 'button', onclick: () => { fotos.splice(i, 1); desenharFotos(); } }, 'Tirar desta versão'))))
    : h('p', { class: 'sutil' }, 'Nenhuma foto. Adicione de 1 a 6.'));
  const adicionar = async (blobs) => {
    for (const b of blobs) {
      if (fotos.length >= 6) { aviso('No máximo 6 fotos por padrão.', 'alerta'); break; }
      try { fotos.push({ ...(await prepararFoto(b)), existente: false }); } catch { aviso('Uma imagem não pôde ser lida.', 'erro'); }
    }
    desenharFotos();
  };
  const inpFotos = h('input', { type: 'file', accept: 'image/jpeg,image/png,image/webp', multiple: true });
  inpFotos.addEventListener('change', () => adicionar([...inpFotos.files]));
  const inpPptx = h('input', { type: 'file', accept: '.pptx' });
  inpPptx.addEventListener('change', async () => {
    const f = inpPptx.files?.[0]; if (!f) return;
    try { const l = await fotosDoPowerPoint(f); if (!l.length) aviso('Nenhuma foto encontrada no PowerPoint.', 'alerta'); await adicionar(l.map((x2) => x2.blob)); }
    catch (e) { aviso(`Não foi possível ler o PowerPoint: ${e.message}`, 'erro'); }
  });
  const salvar = h('button', { class: 'botao botao-primario', type: 'submit' }, x ? 'Gravar nova versão' : 'Cadastrar foto padrão');
  const formEl = h('form', { class: 'cartao', onsubmit: async (e) => {
    e.preventDefault();
    if (nome.value.trim().length < 2 || categoria.value.trim().length < 2) { aviso('Informe o nome e a categoria.', 'erro'); return; }
    if (!fotos.length) { aviso('Adicione ao menos uma foto.', 'erro'); return; }
    salvar.disabled = true; salvar.textContent = 'Gravando...';
    try {
      const id = x?.id || novoId();
      const versao = (x?.versao || 0) + 1;
      const imagens = [];
      let n = 0;
      for (const f of fotos) {
        if (f.existente) { imagens.push({ caminho: f.caminho, largura: f.largura, altura: f.altura }); continue; }
        n += 1;
        const caminho = `fotos/${id}/v${versao}/${n}.jpg`;
        await arquivos.enviarPadrao(caminho, f.blob, 'image/jpeg');
        imagens.push({ caminho, largura: f.largura, altura: f.altura });
      }
      const { error } = await dados.executar('salvar_padrao_foto', { dados: {
        id, versao, nome: nome.value.trim(), categoria: categoria.value.trim(), descricao: descricao.value,
        unidade_id: un.value ? Number(un.value) : null, setor_id: se.value ? Number(se.value) : null,
        permite_foto_usuario: permite.checked, imagens, motivo: motivo.value } });
      if (error) throw error;
      aviso(x ? 'Nova versão gravada.' : 'Foto padrão cadastrada e disponível no Painel Público.', 'ok');
      desenharSub();
    } catch (err) {
      aviso(mensagemErro(err), 'erro', 8000);
      salvar.disabled = false; salvar.textContent = x ? 'Gravar nova versão' : 'Cadastrar foto padrão';
    }
  } },
  h('h2', null, x ? `Editar foto padrão · versão ${x.versao}` : 'Cadastrar foto padrão'),
  h('datalist', { id: 'categorias-foto' }, ['Ambiente', 'Posto de trabalho', 'Mesa do colaborador', 'Sala', 'Armazenagem'].map((c) => h('option', { value: c }))),
  h('div', { class: 'grade-form' }, campo('Nome', nome), campo('Categoria', categoria), campo('Unidade', un), campo('Setor', se)),
  campo('Descrição do padrão', descricao),
  h('label', { class: 'linha-check' }, permite, 'Liberar a área “Sua foto do ambiente” (o usuário compara a foto dele com a oficial; a foto dele não é gravada)'),
  h('h3', null, 'Fotos oficiais'),
  h('div', { class: 'faixa-linha' }, campo('Adicionar fotos (JPG, PNG ou WEBP)', inpFotos), campo('Ou importar as fotos de um PowerPoint (.pptx)', inpPptx)),
  grade,
  x ? campo('Motivo da alteração', motivo) : null,
  h('p', { class: 'sutil' }, 'Data de inclusão: gravada automaticamente. A foto oficial gravada não é trocada nem apagada: uma alteração cria a versão seguinte.'),
  h('div', { class: 'acoes' }, h('button', { class: 'botao', type: 'button', onclick: () => trocar(alvo) }, 'Cancelar'), salvar));
  trocar(alvo, formEl);
  desenharFotos();
  if (fotos.length) arquivos.urlsPadroes(fotos.map((f) => f.caminho), 600).then((u) => { for (const f of fotos) if (f.existente) f.url = u[f.caminho] || null; desenharFotos(); }).catch(() => {});
  formEl.scrollIntoView({ behavior: 'smooth', block: 'start' });
}

// =====================================================================
// UTILIZACAO E LIBERACAO DA IMPRESSAO
// =====================================================================
async function utilizacao(corpo) {
  const desde = new Date(Date.now() - 90 * 86400000).toISOString().slice(0, 10);
  const [u, f, e] = await Promise.all([dados.de('padroes_uso').campos('tipo, padrao_id, acao, qtd').maiorIgual('dia', desde),
    dados.de('padroes_fotos').campos('id, nome'), dados.de('padroes_etiquetas').campos('id, nome')]);
  if (u.error) throw u.error;
  const nomes = new Map([...(f.data || []), ...(e.data || [])].map((x) => [x.id, x.nome]));
  const soma = new Map();
  for (const x of u.data) { const k = `${x.tipo}|${x.padrao_id}`; const s = soma.get(k) || { tipo: x.tipo, id: x.padrao_id, ver: 0, imprimir: 0, exportar: 0 }; s[x.acao] += x.qtd; soma.set(k, s); }
  const linhas = [...soma.values()].sort((a, b) => (b.imprimir + b.exportar + b.ver) - (a.imprimir + a.exportar + a.ver));
  trocar(corpo, h('section', { class: 'cartao' }, h('h2', null, 'Utilização nos últimos 90 dias'),
    h('p', { class: 'sutil' }, 'Contagem de consultas, impressões e exportações no Painel Público. Não registra quem usou.'),
    linhas.length ? h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
      h('thead', null, h('tr', null, h('th', null, 'Padrão'), h('th', null, 'Tipo'), ['Consultas', 'Impressões', 'Exportações'].map((t) => h('th', { class: 'num' }, t)))),
      h('tbody', null, linhas.map((l) => h('tr', null, h('td', { 'data-rotulo': 'Padrão' }, nomes.get(l.id) || '—'), h('td', { 'data-rotulo': 'Tipo' }, l.tipo === 'foto' ? 'Foto padrão' : 'Etiqueta'),
        h('td', { class: 'num', 'data-rotulo': 'Consultas' }, String(l.ver)), h('td', { class: 'num', 'data-rotulo': 'Impressões' }, String(l.imprimir)), h('td', { class: 'num', 'data-rotulo': 'Exportações' }, String(l.exportar)))))))
      : h('p', { class: 'vazio' }, 'Ainda não há utilização registrada.')));
}

async function liberacaoImpressao(corpo) {
  const ano = h('select', null, Array.from({ length: 4 }, (_, i) => new Date().getFullYear() - i + 1).map((a) => h('option', { value: a }, String(a))));
  ano.value = String(new Date().getFullYear());
  const tabela = h('div');
  const carregar = async () => {
    trocar(tabela, carregando());
    const { data, error } = await dados.executar('publico_liberacao_impressao', { p_ano: Number(ano.value), p_unidade: null, p_mes: null });
    if (error) { trocar(tabela, h('p', { class: 'erro' }, mensagemErro(error))); return; }
    trocar(tabela, data.length ? h('div', { class: 'tabela-rolagem' }, h('table', { class: 'responsiva' },
      h('thead', null, h('tr', null, h('th', null, 'Mês'), h('th', null, 'Unidade'), ['Previstas', 'Concluídas', 'Faltam oficiais', 'Faltam autoauditorias'].map((t) => h('th', { class: 'num' }, t)), h('th', null, 'Resultado liberado'), h('th', null, 'Impressão e exportação'))),
      h('tbody', null, data.map((l) => h('tr', null, h('td', { 'data-rotulo': 'Mês' }, new Date(`${l.competencia}T12:00:00`).toLocaleDateString('pt-BR', { month: 'long', year: 'numeric' })),
        h('td', { 'data-rotulo': 'Unidade' }, l.unidade), h('td', { class: 'num', 'data-rotulo': 'Previstas' }, String(l.previstas)), h('td', { class: 'num', 'data-rotulo': 'Concluídas' }, String(l.concluidas)),
        h('td', { class: 'num', 'data-rotulo': 'Faltam oficiais' }, String(l.faltam_oficiais)), h('td', { class: 'num', 'data-rotulo': 'Faltam autoauditorias' }, String(l.faltam_autoauditorias)),
        h('td', { 'data-rotulo': 'Resultado liberado' }, l.resultados_publicados ? 'Sim' : 'Não'),
        h('td', { 'data-rotulo': 'Impressão e exportação' }, h('span', { class: `etiqueta situacao-${l.liberado ? 'Concluído' : 'Pendente'}`, title: l.liberado ? null : situacaoLiberacao([l]).detalhe }, l.liberado ? 'Liberada' : 'Bloqueada')))))))
      : h('p', { class: 'vazio' }, 'Nenhum mês aberto neste ano.'));
  };
  ano.addEventListener('change', carregar);
  trocar(corpo, h('section', { class: 'cartao' }, h('h2', null, 'Impressão e exportação no Painel Público'),
    h('p', null, 'Os botões IMPRIMIR e EXPORTAR das auditorias e dos indicadores só ficam disponíveis quando todas as avaliações previstas do mês estão concluídas: as auditorias oficiais programadas no cronograma e a autoauditoria obrigatória de cada área de suporte (a auditoria oficial do mês também atende). Cancelada ou incompleta não conta. Além disso, o resultado do mês precisa estar liberado no Fechamento do mês.'),
    h('p', { class: 'sutil' }, `Mensagem exibida enquanto estiver bloqueado: “${MSG_BLOQUEIO}”. As regras de fechamento e de liberação das notas não mudam.`),
    h('label', null, 'Ano', ano), tabela));
  carregar();
}
