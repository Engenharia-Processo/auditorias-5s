// =====================================================================
// PADROES 5S (Painel Publico, sem login)
// Foto Padrao: consulta das fotos oficiais, comparacao com a foto do
// proprio ambiente (quando liberada pelo Administrador Mestre), impressao
// e exportacao. A foto do usuario so entra na folha impressa: nao e
// enviada nem gravada, e a foto oficial nunca muda.
// Etiqueta Padrao de Identificacao: modelo oficial, tamanhos cadastrados,
// so os campos liberados mudam; previa, impressao e exportacao.
// Le somente funcoes publicas que devolvem itens ATIVOS.
// =====================================================================
import { CONFIG } from './config.js';
import { dados, arquivos, h, trocar, aviso, mensagemErro, fmtData, carregando, mascote, local } from './comum.js';
import { desenharEtiqueta, folhaDeEtiquetas, valoresDosCampos, textosQueNaoCabem, medidaTexto } from './padroes/modelo.js';
import { imprimirDocumento } from './impressao.js';

const raiz = document.getElementById('conteudo');
const st = { fotos: [], etiquetas: [], urls: {}, filtros: local.ler('filtros-padroes', { unidade: '', setor: '', busca: '' }) };

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

async function iniciar() {
  montarCabecalho();
  trocar(raiz, carregando());
  const [f, e] = await Promise.all([dados.executar('publico_padroes_fotos'), dados.executar('publico_padroes_etiquetas')]);
  if (f.error) throw f.error;
  if (e.error) throw e.error;
  st.fotos = f.data || [];
  st.etiquetas = e.data || [];
  const caminhos = [...st.fotos.flatMap((x) => (x.imagens || []).map((i) => i.caminho)), ...st.etiquetas.flatMap((x) => (x.modelo?.imagens || []).map((i) => i.caminho))];
  st.urls = await arquivos.urlsPadroes(caminhos, 3600).catch(() => ({}));
  window.addEventListener('hashchange', rota);
  rota();
}

function montarCabecalho() {
  trocar(document.getElementById('cabecalho'),
    h('div', { class: 'marca' }, h('img', { src: CONFIG.LOGO, alt: '' }), h('div', null, CONFIG.EMPRESA, h('small', null, 'Programa 5S · Padrões'))),
    h('nav', null, h('a', { href: 'publico.html' }, 'Painel público'),
      h('a', { href: 'autoauditoria.html', class: 'destaque-auto' }, 'Realizar autoauditoria'),
      h('a', { href: 'padroes.html', class: 'ativo destaque-auto', 'aria-current': 'page' }, 'Padrões 5S')),
    h('div', { class: 'usuario' }, h('a', { class: 'botao botao-leve', href: 'index.html' }, 'Entrar')));
}

const registrarUso = (tipo, id, acao) => { dados.executar('registrar_uso_padrao', { p_tipo: tipo, p_id: id, p_acao: acao }).catch(() => {}); };
const lbl = (t, c) => h('label', null, t, c);
const trilha = (atual) => h('nav', { class: 'trilha', 'aria-label': 'Caminho' }, h('a', { href: '#' }, 'Padrões 5S'), ' › ', atual);

function rota() {
  const [tela, id] = location.hash.replace(/^#/, '').split('/');
  window.scrollTo(0, 0);
  if (tela === 'fotos') return telaFotos(id);
  if (tela === 'etiquetas') return telaEtiquetas(id);
  return telaInicio();
}

// ---------------------------------------------------------------- filtros (valem para as duas categorias)
function aplicarFiltros(lista) {
  const f = st.filtros; const b = f.busca.trim().toLocaleLowerCase('pt-BR');
  return lista.filter((x) => (!f.unidade || String(x.unidade_id ?? '') === f.unidade || x.unidade_id === null)
    && (!f.setor || (x.setor || x.categoria) === f.setor)
    && (!b || `${x.nome} ${x.descricao || ''} ${x.setor || ''} ${x.categoria}`.toLocaleLowerCase('pt-BR').includes(b)));
}
function barraFiltros(aoMudar) {
  const todos = [...st.fotos, ...st.etiquetas];
  const unidades = [...new Map(todos.filter((x) => x.unidade_id).map((x) => [String(x.unidade_id), x.unidade])).entries()].sort((a, b) => a[1].localeCompare(b[1]));
  const setores = [...new Set(todos.map((x) => x.setor || x.categoria))].sort((a, b) => a.localeCompare(b));
  const un = h('select', null, h('option', { value: '' }, 'Todas'), unidades.map(([id, n]) => h('option', { value: id }, n)));
  const se = h('select', null, h('option', { value: '' }, 'Todos'), setores.map((s) => h('option', { value: s }, s)));
  const bu = h('input', { type: 'search', placeholder: 'Nome, setor ou descrição', maxlength: '60' });
  un.value = st.filtros.unidade; se.value = st.filtros.setor; bu.value = st.filtros.busca;
  if (un.value !== st.filtros.unidade) un.value = '';
  const mudar = () => { st.filtros = { unidade: un.value, setor: se.value, busca: bu.value }; local.gravar('filtros-padroes', st.filtros); aoMudar(); };
  un.addEventListener('change', mudar); se.addEventListener('change', mudar); bu.addEventListener('input', mudar);
  return h('section', { class: 'cartao' }, h('div', { class: 'filtros' }, lbl('Unidade', un), lbl('Setor ou ambiente', se), lbl('Buscar padrão', bu)),
    h('div', { class: 'acoes' }, h('button', { class: 'botao', type: 'button', onclick: () => { un.value = ''; se.value = ''; bu.value = ''; mudar(); } }, 'Limpar filtros')),
    h('p', { class: 'sutil' }, 'Os filtros valem para as duas categorias. Só aparecem padrões ativos, liberados pelo Administrador Mestre.'));
}

// ---------------------------------------------------------------- inicio
function telaInicio() {
  const contar = () => { qf.textContent = `${aplicarFiltros(st.fotos).length} padrão(ões)`; qe.textContent = `${aplicarFiltros(st.etiquetas).length} modelo(s)`; };
  const qf = h('span', { class: 'sutil' }); const qe = h('span', { class: 'sutil' });
  trocar(raiz,
    h('section', { class: 'boas-vindas' }, mascote('', ''),
      h('div', null, h('h1', null, 'Padrões 5S'), h('p', null, 'Consulte como cada ambiente deve estar e gere as etiquetas oficiais de identificação. Sem login.'))),
    h('div', { class: 'categorias-padroes' },
      h('a', { class: 'categoria-padrao', href: '#fotos' }, h('span', { class: 'categoria-icone', 'aria-hidden': 'true' }, '▣'),
        h('strong', null, 'Foto Padrão'), h('span', null, 'Fotografias oficiais de como mesas, salas e postos de trabalho devem estar. Compare com o seu ambiente e imprima.'),
        qf, h('span', { class: 'categoria-acao' }, 'Ver fotos padrão →')),
      h('a', { class: 'categoria-padrao', href: '#etiquetas' }, h('span', { class: 'categoria-icone', 'aria-hidden': 'true' }, '▭'),
        h('strong', null, 'Etiqueta Padrão de Identificação'), h('span', null, 'Escolha o modelo oficial, digite o texto da identificação e imprima no tamanho certo. O desenho da etiqueta não muda.'),
        qe, h('span', { class: 'categoria-acao' }, 'Gerar etiqueta →'))),
    barraFiltros(contar));
  contar();
}

// ---------------------------------------------------------------- foto padrao
function telaFotos(idSel) {
  const lista = h('div', { class: 'lista-padroes' });
  const detalhe = h('div');
  const desenharLista = () => {
    const l = aplicarFiltros(st.fotos);
    trocar(lista, l.length ? l.map((x) => h('a', { class: `item-padrao ${x.id === idSel ? 'ativo' : ''}`, href: `#fotos/${x.id}`, 'aria-current': x.id === idSel ? 'true' : null },
      miniatura(x.imagens?.[0]?.caminho), h('span', null, h('strong', null, x.nome), h('small', null, [x.unidade || 'Todas as unidades', x.setor || x.categoria, `${x.imagens.length} foto(s)`].join(' · ')))))
      : h('p', { class: 'vazio' }, 'Nenhuma foto padrão ativa para este filtro.'));
  };
  trocar(raiz, trilha('Foto Padrão'), h('h1', null, 'Foto Padrão'), barraFiltros(desenharLista),
    h('div', { class: 'padroes-colunas' }, h('section', { class: 'cartao' }, h('h2', null, 'Padrões ativos'), lista), detalhe));
  desenharLista();
  const x = st.fotos.find((f) => f.id === idSel);
  if (!x) { trocar(detalhe, h('section', { class: 'cartao' }, mascote(), h('p', { class: 'vazio' }, st.fotos.length ? 'Escolha um padrão na lista.' : 'Ainda não há fotos padrão disponíveis.'))); return; }
  registrarUso('foto', x.id, 'ver');
  let fotoUsuario = null;
  const previaUsuario = h('div', { class: 'foto-usuario-previa' }, h('span', { class: 'sutil' }, 'Nenhuma foto escolhida.'));
  const escolher = (captura) => {
    const inp = h('input', { type: 'file', accept: 'image/*', ...(captura ? { capture: 'environment' } : {}) });
    inp.addEventListener('change', () => {
      const f = inp.files?.[0];
      if (!f) return;
      if (!f.type.startsWith('image/')) { aviso('Escolha uma imagem.', 'erro'); return; }
      if (fotoUsuario) URL.revokeObjectURL(fotoUsuario);
      fotoUsuario = URL.createObjectURL(f);
      trocar(previaUsuario, h('img', { src: fotoUsuario, alt: 'Sua foto do ambiente' }), h('button', { class: 'botao botao-leve', type: 'button', onclick: () => { URL.revokeObjectURL(fotoUsuario); fotoUsuario = null; trocar(previaUsuario, h('span', { class: 'sutil' }, 'Nenhuma foto escolhida.')); } }, 'Remover minha foto'));
    });
    inp.click();
  };
  const imprimir = (exportar) => {
    registrarUso('foto', x.id, exportar ? 'exportar' : 'imprimir');
    imprimirDocumento(folhaFoto(x, fotoUsuario), { pagina: fotoUsuario ? 'paisagem' : 'retrato', titulo: `Foto padrão - ${x.nome}`, exportar });
  };
  trocar(detalhe, h('section', { class: 'cartao' },
    h('div', { class: 'titulo-acoes' }, h('h2', null, `Foto padrão · ${x.nome}`),
      h('div', { class: 'acoes' }, h('button', { class: 'botao', type: 'button', onclick: () => imprimir(false) }, 'Imprimir'),
        h('button', { class: 'botao botao-primario', type: 'button', onclick: () => imprimir(true) }, 'Exportar PDF'))),
    h('dl', { class: 'dados-padrao' }, h('dt', null, 'Unidade'), h('dd', null, x.unidade || 'Todas as unidades'), h('dt', null, 'Setor'), h('dd', null, x.setor || '—'),
      h('dt', null, 'Categoria'), h('dd', null, x.categoria), h('dt', null, 'Incluída em'), h('dd', null, `${fmtData(x.incluido_em)} · versão ${x.versao}`)),
    x.descricao ? h('p', null, h('strong', null, 'Descrição do padrão: '), x.descricao) : null,
    h('p', { class: 'selo-oficial' }, 'FOTO PADRÃO OFICIAL · somente consulta, não pode ser alterada'),
    h('div', { class: 'fotos-padrao' }, x.imagens.map((i, n) => {
      const url = st.urls[i.caminho];
      return url ? h('button', { class: 'foto-padrao', type: 'button', 'aria-label': `Ver a foto ${n + 1} em tela cheia`, onclick: () => telaCheia(url, x.nome) }, h('img', { src: url, alt: `${x.nome} · foto ${n + 1}`, loading: 'lazy' }))
        : h('div', { class: 'foto-indisponivel' }, 'Foto indisponível');
    })),
    h('p', { class: 'sutil' }, 'Toque em uma foto para ver em tela cheia.')),
  x.permite_foto_usuario ? h('section', { class: 'cartao foto-usuario' },
    h('h2', null, 'Sua foto do ambiente'),
    h('p', { class: 'sutil' }, 'Área separada da foto oficial. A sua foto entra ao lado da foto padrão, na folha de comparação (Padrão × Atual). Ela não é enviada nem gravada: só aparece na folha que você imprimir ou exportar.'),
    h('div', { class: 'acoes inicio' }, h('button', { class: 'botao', type: 'button', onclick: () => escolher(true) }, 'Tirar foto'),
      h('button', { class: 'botao', type: 'button', onclick: () => escolher(false) }, 'Galeria')),
    previaUsuario) : null);
}

function miniatura(caminho) {
  const url = caminho && st.urls[caminho];
  return url ? h('img', { class: 'miniatura', src: url, alt: '', loading: 'lazy' }) : h('span', { class: 'miniatura' });
}

function telaCheia(url, nome) {
  const fechar = () => { fundo.remove(); document.removeEventListener('keydown', esc); };
  const esc = (e) => { if (e.key === 'Escape') fechar(); };
  const fundo = h('div', { class: 'modal-fundo tela-cheia', onclick: fechar, role: 'dialog', 'aria-label': nome }, h('img', { src: url, alt: nome }),
    h('button', { class: 'botao botao-leve', type: 'button', onclick: fechar, 'aria-label': 'Fechar' }, '✕'));
  document.addEventListener('keydown', esc);
  document.body.appendChild(fundo);
}

function folhaFoto(x, fotoUsuario) {
  const cab = h('header', { class: 'doc-topo' }, h('div', null, h('strong', null, `Programa 5S · ${CONFIG.EMPRESA}`),
    h('div', { class: 'sutil' }, `Foto padrão · ${x.nome} · ${x.unidade || 'Todas as unidades'}${x.setor ? ` · ${x.setor}` : ''} · versão ${x.versao}`)),
  h('span', { class: 'doc-tipo' }, fotoUsuario ? 'PADRÃO × ATUAL' : 'FOTO PADRÃO'));
  const rod = h('footer', { class: 'doc-rodape' }, `Foto padrão oficial incluída em ${fmtData(x.incluido_em)}. Gerado em ${new Date().toLocaleString('pt-BR')}.`);
  if (fotoUsuario) {
    return h('article', { class: 'doc doc-comparacao' }, cab,
      h('div', { class: 'comparacao' },
        h('figure', null, h('figcaption', null, 'FOTO PADRÃO'), h('img', { src: st.urls[x.imagens[0].caminho], alt: 'Foto padrão' })),
        h('figure', null, h('figcaption', null, 'FOTO ATUAL'), h('img', { src: fotoUsuario, alt: 'Foto atual' }))),
      x.descricao ? h('p', null, h('strong', null, 'Descrição do padrão: '), x.descricao) : null, rod);
  }
  return h('article', { class: 'doc doc-foto' }, cab,
    x.descricao ? h('p', null, h('strong', null, 'Descrição do padrão: '), x.descricao) : null,
    h('div', { class: 'doc-fotos' }, x.imagens.map((i) => h('img', { src: st.urls[i.caminho], alt: x.nome }))), rod);
}

// ---------------------------------------------------------------- etiqueta padrao
function telaEtiquetas(idSel) {
  const l = aplicarFiltros(st.etiquetas);
  const sel = h('select', { 'aria-label': 'Modelo' }, h('option', { value: '' }, l.length ? 'Escolha o modelo oficial' : 'Nenhum modelo ativo para este filtro'),
    l.map((x) => h('option', { value: x.id }, x.nome)));
  sel.value = l.some((x) => x.id === idSel) ? idSel : '';
  sel.addEventListener('change', () => { location.hash = sel.value ? `#etiquetas/${sel.value}` : '#etiquetas'; });
  const area = h('div');
  trocar(raiz, trilha('Etiqueta Padrão de Identificação'), h('h1', null, 'Etiqueta Padrão de Identificação'),
    barraFiltros(() => telaEtiquetas(idSel)), h('section', { class: 'cartao' }, h('h2', null, '1. Modelo oficial'), lbl('Modelo', sel)), area);
  const x = st.etiquetas.find((e) => e.id === sel.value);
  if (!x) { trocar(area, h('section', { class: 'cartao' }, mascote(), h('p', { class: 'vazio' }, st.etiquetas.length ? 'Escolha o modelo para gerar a etiqueta.' : 'Ainda não há etiquetas padrão disponíveis.'))); return; }
  registrarUso('etiqueta', x.id, 'ver');
  const modelo = x.modelo;
  const urls = Object.fromEntries((modelo.imagens || []).map((i) => [i.caminho, st.urls[i.caminho]]));
  const valores = {};
  // tamanhos: so os cadastrados (uma etiqueta e, quando o arquivo tem, a folha com as copias)
  const copias = Math.max(1, Number(x.copias_folha || modelo.folha?.copias || 1));
  let tamanho = 'uma';
  const opcoes = [['uma', `Uma etiqueta · ${medidaTexto(x.largura_mm, x.altura_mm, x.unidade_medida)}`, 'Medida do arquivo oficial']];
  if (copias > 1) opcoes.push(['folha', `Folha A4 · ${copias} etiquetas iguais`, 'Mesma medida e espaçamento do arquivo oficial']);
  const tamanhos = h('div', { class: 'opcoes-tamanho', role: 'radiogroup', 'aria-label': 'Tamanho' }, opcoes.map(([v, t, d]) => {
    const r = h('input', { type: 'radio', name: 'tamanho', value: v, checked: v === tamanho });
    r.addEventListener('change', () => { tamanho = v; });
    return h('label', { class: 'opcao-tamanho' }, r, h('span', null, h('strong', null, t), h('small', null, d)));
  }));
  const previa = h('div', { class: 'previa-etiqueta' });
  const alerta = h('p', { class: 'erro', role: 'alert', hidden: true });
  const campos = (x.campos || []).map((c) => {
    const el = modelo.elementos.find((e) => e.id === c.id);
    const inp = h('input', { type: 'text', maxlength: String(c.max), value: el?.texto || '', autocomplete: 'off', 'aria-describedby': `cont-${c.id}` });
    const cont = h('small', { id: `cont-${c.id}`, class: 'sutil' });
    const mudar = () => { valores[c.id] = inp.value; cont.textContent = `Restam ${c.max - inp.value.length} de ${c.max} caracteres.${c.maiusculas ? ' Fica em maiúsculas, como no padrão.' : ''}`; desenhar(); };
    inp.addEventListener('input', mudar);
    valores[c.id] = inp.value;
    return { c, inp, cont, mudar };
  });
  const fixos = modelo.elementos.filter((e) => e.tipo === 'texto' && !(x.campos || []).some((c) => c.id === e.id));
  function desenhar() {
    const textos = valoresDosCampos(modelo, x.campos, valores);
    const d = desenharEtiqueta(modelo, textos, urls);
    trocar(previa, h('div', { class: 'previa-escala' }, d));
    // escala so na tela (a impressao sai em tamanho real)
    requestAnimationFrame(() => {
      const larg = previa.clientWidth - 16; const real = d.offsetWidth;
      const k = real > larg ? larg / real : 1;
      d.parentElement.style.transform = `scale(${k})`; d.parentElement.style.height = `${d.offsetHeight * k}px`;
      const fora = textosQueNaoCabem(d);
      alerta.hidden = !fora.length;
      alerta.textContent = fora.length ? 'O texto ficou maior que o espaço da etiqueta. Diminua o texto: a fonte e o tamanho do modelo não mudam.' : '';
    });
  }
  const imprimir = (exportar) => {
    for (const k of campos) if (!k.inp.value.trim()) { aviso(`Preencha: ${k.c.rotulo}.`, 'erro'); k.inp.focus(); return; }
    if (!alerta.hidden) { aviso(alerta.textContent, 'erro'); return; }
    registrarUso('etiqueta', x.id, exportar ? 'exportar' : 'imprimir');
    const textos = valoresDosCampos(modelo, x.campos, valores);
    const conteudo = tamanho === 'folha' ? folhaDeEtiquetas(modelo, textos, urls, copias) : h('div', { class: 'folha-etiquetas' }, desenharEtiqueta(modelo, textos, urls));
    if (tamanho !== 'folha') { conteudo.style.paddingTop = '10mm'; conteudo.style.paddingLeft = '10mm'; }
    // modelo maior que a folha A4: reduz para caber (avisado)
    const larguraFolha = x.orientacao === 'paisagem' ? 297 : 210;
    const alturaFolha = x.orientacao === 'paisagem' ? 210 : 297;
    const k = Math.min(1, (larguraFolha - 12) / Number(x.largura_mm), (alturaFolha - 12) / Number(x.altura_mm));
    if (k < 1) { conteudo.style.transformOrigin = 'top left'; conteudo.style.transform = `scale(${k})`; aviso('Este modelo é maior que a folha A4 e foi reduzido para caber na impressão.', 'info', 7000); }
    const nome = Object.values(valores)[0] || x.nome;
    imprimirDocumento(conteudo, { pagina: x.orientacao === 'paisagem' ? 'etiqueta-paisagem' : 'etiqueta', titulo: `Etiqueta - ${nome}`, exportar });
  };
  trocar(area,
    h('div', { class: 'padroes-colunas' },
      h('section', { class: 'cartao' },
        h('p', { class: 'sutil' }, `Categoria: ${x.categoria} · ${x.unidade || 'Todas as unidades'}${x.setor ? ` · Setor: ${x.setor}` : ''} · Orientação de impressão: ${x.orientacao}`),
        x.descricao ? h('p', null, x.descricao) : null,
        h('h2', null, '2. Tamanho (cadastrado pelo Mestre)'), tamanhos, h('p', { class: 'sutil' }, 'Não há campo para digitar outra medida.'),
        h('h2', null, '3. Campos liberados'),
        fixos.map((e) => h('label', null, `${e.texto.length > 40 ? 'Texto fixo' : e.texto} (fixo)`, h('input', { type: 'text', value: e.texto, disabled: true }))),
        campos.map(({ c, inp, cont }) => h('label', null, c.rotulo, inp, cont)),
        campos.length ? null : h('p', { class: 'sutil' }, 'Este modelo não tem campos para preencher.')),
      h('section', { class: 'cartao' },
        h('div', { class: 'titulo-acoes' }, h('h2', null, 'Prévia'),
          h('div', { class: 'acoes' }, h('button', { class: 'botao', type: 'button', onclick: () => imprimir(false) }, 'Imprimir'),
            h('button', { class: 'botao botao-primario', type: 'button', onclick: () => imprimir(true) }, 'Exportar PDF'))),
        previa, alerta,
        h('p', { class: 'sutil' }, `Medida da etiqueta: ${medidaTexto(x.largura_mm, x.altura_mm, x.unidade_medida)}. A prévia muda enquanto você digita; a impressão sai no tamanho real.`))),
    h('div', { class: 'padroes-colunas' },
      h('section', { class: 'cartao' }, h('h2', null, 'Protegido pelo modelo oficial'),
        h('p', null, 'Formato e medidas · logotipo · cores · fonte · posição dos elementos · bordas. O arquivo original do Mestre nunca é alterado: o app usa uma cópia controlada.')),
      h('section', { class: 'cartao' }, h('h2', null, 'Orientações de uso'), h('p', null, x.orientacoes || 'Sem orientações cadastradas para este modelo.'))));
  for (const k of campos) k.mudar();
  desenhar();
}
