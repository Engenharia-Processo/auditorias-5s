// Autoauditoria mensal das areas de suporte, pelo Painel Publico (sem login).
// Qualquer colaborador do setor faz, em qualquer dia do mes, com o mesmo formulario
// da auditoria oficial. Fica registrada como "Auto Auditoria" (origem Painel Publico)
// e nunca entra no resultado oficial: a Auditoria do Mes prevalece.
// O servidor confere tudo (setor de suporte, respostas, limites de envio).
import { CONFIG } from './config.js';
import { dados, arquivos, h, trocar, aviso, mensagemErro, fmtNota, fmtData, fmtCompetencia, classeNota, mascote, carregando } from './comum.js';
import { MAX_FOTOS_POR_PERGUNTA, calcularNota } from './regras/index.js';
import { comprimirImagem } from './fotos.js';

const MAX_FOTOS = MAX_FOTOS_POR_PERGUNTA;

const raiz = document.getElementById('conteudo');
let setores = [];

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

function montarCabecalho() {
  trocar(document.getElementById('cabecalho'),
    h('div', { class: 'marca' }, h('img', { src: CONFIG.LOGO, alt: '' }), h('div', null, CONFIG.EMPRESA, h('small', null, 'Programa 5S · autoauditoria'))),
    h('nav', null, h('a', { href: 'publico.html' }, 'Painel público'),
      h('a', { href: 'autoauditoria.html', class: 'ativo destaque-auto', 'aria-current': 'page' }, 'Realizar autoauditoria'),
      h('a', { href: 'padroes.html', class: 'destaque-auto' }, 'Padrões 5S')),
    h('div', { class: 'usuario' }, h('a', { class: 'botao botao-leve', href: 'index.html' }, 'Entrar')));
}

async function iniciar() {
  montarCabecalho();
  trocar(raiz, carregando());
  const { data, error } = await dados.executar('publico_setores_autoauditoria');
  if (error) throw error;
  setores = data || [];
  telaEscolha();
}

const lbl = (t, c) => h('label', null, t, c);

function telaEscolha(inicial = {}) {
  const unidades = [...new Map(setores.map((s) => [s.unidade_id, s.unidade])).entries()];
  const un = h('select', { required: true }, h('option', { value: '' }, 'Escolha a unidade'), unidades.map(([id, n]) => h('option', { value: id }, n)));
  const se = h('select', { required: true });
  const nome = h('input', { required: true, minlength: '3', maxlength: '120', placeholder: 'Seu nome completo', autocomplete: 'name', value: inicial.nome || '' });
  const preencher = () => trocar(se, h('option', { value: '' }, un.value ? 'Escolha o seu setor' : 'Escolha a unidade primeiro'),
    setores.filter((s) => String(s.unidade_id) === un.value).map((s) => h('option', { value: s.setor_id }, s.setor)));
  un.addEventListener('change', preencher);
  if (inicial.unidade) un.value = String(inicial.unidade);
  preencher();
  if (inicial.setor) se.value = String(inicial.setor);
  trocar(raiz,
    h('section', { class: 'boas-vindas' }, mascote('', ''),
      h('div', null, h('h1', null, 'Realizar autoauditoria'),
        h('p', null, `Autoauditoria mensal das áreas de suporte · ${fmtCompetencia(new Date().toISOString().slice(0, 7) + '-01')}. `
          + 'Qualquer colaborador do setor pode fazer, em qualquer dia do mês. Não precisa do auditor.'))),
    h('form', {
      class: 'cartao',
      onsubmit: async (ev) => {
        ev.preventDefault();
        const setor = setores.find((s) => String(s.setor_id) === se.value);
        if (!setor) return;
        await telaFormulario(setor, nome.value.trim());
      },
    },
    h('h2', null, '1. Identificação'),
    h('div', { class: 'linha-form' }, lbl('Unidade', un), lbl('Setor', se), lbl('Seu nome', nome)),
    h('p', { class: 'sutil' }, 'A autoauditoria acompanha a obrigação mensal do setor. O resultado oficial do mês continua sendo o da Auditoria oficial do mês; '
      + 'quando ela acontecer, a nota dela prevalece e a sua autoauditoria fica guardada no histórico.'),
    h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Abrir o formulário do setor')));
}

async function telaFormulario(setor, nome) {
  trocar(raiz, carregando());
  const { data, error } = await dados.executar('publico_formulario_autoauditoria', { p_setor: setor.setor_id });
  if (error || !data?.length) { aviso(error ? mensagemErro(error) : 'Formulário não encontrado para este setor.', 'erro'); telaEscolha({ unidade: setor.unidade_id, nome }); return; }
  // O servidor abre a autoauditoria: o identificador libera o envio das fotos so para esta pasta
  const aberta = await dados.executar('iniciar_autoauditoria_publica', { p_setor: setor.setor_id });
  if (aberta.error) { aviso(mensagemErro(aberta.error), 'erro', 8000); telaEscolha({ unidade: setor.unidade_id, setor: setor.setor_id, nome }); return; }
  const id = Array.isArray(aberta.data) ? aberta.data[0] : aberta.data;
  const estado = new Map(data.map((p) => [p.pergunta_id, { resultado: null, observacao: '', fotos: [] }]));
  // Mesma barra fixa da Auditoria do Mes: respondidas, pendentes e nota parcial
  // (mesma funcao de calculo da auditoria oficial; o servidor recalcula no envio).
  const progresso = h('div', { class: 'progresso', role: 'status' });
  const atualizar = () => {
    const v = [...estado.values()];
    const resp = v.filter((x) => x.resultado).length;
    const fotos = v.reduce((n, x) => n + x.fotos.length, 0);
    const c = v.filter((x) => x.resultado === 'C').length;
    const nc = v.filter((x) => x.resultado === 'NC').length;
    const na = v.filter((x) => x.resultado === 'NA').length;
    const parcial = calcularNota(c, nc);
    trocar(progresso,
      h('span', null, `${resp} de ${v.length} respondidas · ${v.length - resp} pendentes · ${c} C · ${nc} NC · ${na} N/A · ${fotos} foto(s)`),
      h('span', null, 'Nota parcial: ', h('strong', { class: classeNota(parcial) }, fmtNota(parcial))));
  };
  const cards = new Map();
  const secoes = [...new Set(data.map((p) => p.secao || ''))];
  const obsGeral = h('textarea', { maxlength: '1000', rows: '3', placeholder: 'Observações gerais (opcional)' });
  const form = h('form', {
    class: 'formulario-auditoria',
    novalidate: true,
    onsubmit: async (ev) => {
      ev.preventDefault();
      const faltam = data.filter((p) => !estado.get(p.pergunta_id).resultado);
      // mesma regra da auditoria oficial: Nao conforme precisa de observacao ou foto
      const semObs = data.filter((p) => { const x = estado.get(p.pergunta_id); return x.resultado === 'NC' && !x.observacao.trim() && !x.fotos.length; });
      for (const [pid, c] of cards) c.classList.toggle('pendente', faltam.some((p) => p.pergunta_id === pid) || semObs.some((p) => p.pergunta_id === pid));
      if (faltam.length) { aviso(`Falta responder: ${faltam.map((p) => p.ordem).join(', ')}.`, 'erro', 7000); cards.get(faltam[0].pergunta_id).scrollIntoView({ behavior: 'smooth', block: 'center' }); return; }
      if (semObs.length) { aviso(`Itens 'Não conforme' sem foto nem observação: ${semObs.map((p) => p.ordem).join(', ')}.`, 'erro', 7000); cards.get(semObs[0].pergunta_id).scrollIntoView({ behavior: 'smooth', block: 'center' }); return; }
      const botao = ev.submitter; const rotulo = botao?.textContent;
      if (botao) botao.disabled = true;
      // 1. Fotos (3 por vez). Reenvio apos falha nao duplica: o caminho e o mesmo.
      const fila = [];
      for (const p of data) for (const f of estado.get(p.pergunta_id).fotos) fila.push({ p, f });
      try {
        let feitas = 0;
        const enviarUma = async ({ p, f }) => {
          f.caminho = await arquivos.enviarFoto(arquivos.caminhoFoto({ unidadeId: setor.unidade_id, auditoriaId: id, perguntaId: p.pergunta_id, fotoId: f.id }), f.blob);
          feitas++;
          if (botao) botao.textContent = `Enviando fotos ${feitas} de ${fila.length}...`;
        };
        for (let i = 0; i < fila.length; i += 3) await Promise.all(fila.slice(i, i + 3).map(enviarUma));
      } catch (err) {
        if (botao) { botao.disabled = false; botao.textContent = rotulo; }
        aviso('As fotos não foram enviadas: ' + mensagemErro(err) + '. Confira a conexão e tente de novo.', 'erro', 9000); return;
      }
      // 2. Grava a autoauditoria; o servidor confere respostas e fotos e calcula a nota
      if (botao) botao.textContent = 'Calculando a nota...';
      const { data: r, error: e } = await dados.executar('registrar_autoauditoria_publica', { dados: {
        id, setor_id: setor.setor_id, colaborador: nome, observacoes: obsGeral.value,
        respostas: data.map((p) => { const x = estado.get(p.pergunta_id); return { pergunta_id: p.pergunta_id, resultado: x.resultado, observacao: x.observacao || null,
          imagens: x.fotos.map((f) => ({ caminho: f.caminho, nome_arquivo: f.nome, legenda: f.legenda || null })) }; }),
      } });
      if (botao) { botao.disabled = false; botao.textContent = rotulo; }
      if (e) { aviso('Autoauditoria não registrada: ' + mensagemErro(e), 'erro', 9000); return; }
      telaConcluida(Array.isArray(r) ? r[0] : r, setor, nome);
    },
  },
  secoes.map((sec) => h('fieldset', { class: 'secao' }, sec ? h('legend', null, sec) : null,
    data.filter((p) => (p.secao || '') === sec).map((p) => {
      const e = estado.get(p.pergunta_id);
      const card = h('div', { class: 'pergunta' });
      cards.set(p.pergunta_id, card);
      const obs = h('textarea', { maxlength: '1000', rows: '2', placeholder: 'Observação (opcional; obrigatória em Não conforme sem foto)', 'aria-label': `Observação do item ${p.ordem}` });
      obs.addEventListener('input', () => { e.observacao = obs.value; });
      const botoes = {};
      const marcar = (v) => {
        e.resultado = v;
        for (const [k, b] of Object.entries(botoes)) b.setAttribute('aria-pressed', String(k === v));
        card.classList.add('respondida'); card.classList.remove('pendente'); card.classList.toggle('item-nc', v === 'NC');
        atualizar();
      };
      for (const [v, rot, cls] of [['C', 'Conforme', 'op-c'], ['NC', 'Não conforme', 'op-nc'], ['NA', 'N/A', 'op-na']]) {
        botoes[v] = h('button', { type: 'button', class: `opcao ${cls}`, 'aria-pressed': 'false', onclick: () => marcar(v) }, rot);
      }
      trocar(card, h('p', { class: 'texto' }, h('strong', null, `${p.ordem}. `), p.texto),
        p.instrucao ? h('p', { class: 'instrucao' }, p.instrucao) : null,
        h('div', { class: 'opcoes', role: 'group', 'aria-label': `Resposta do item ${p.ordem}` }, Object.values(botoes)), obs,
        blocoFotos(p, e, atualizar));
      return card;
    }))),
  h('section', { class: 'cartao' }, lbl('Observações gerais', obsGeral)),
  progresso,
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Concluir e registrar a autoauditoria'));
  atualizar();
  trocar(raiz,
    h('div', { class: 'trilha' }, h('button', { class: 'botao botao-leve', onclick: () => telaEscolha({ unidade: setor.unidade_id, setor: setor.setor_id, nome }) }, '← Voltar')),
    h('section', { class: 'cartao' }, h('h2', null, `2. Formulário · ${setor.setor}`),
      h('p', { class: 'sutil' }, `${setor.unidade} · ${data[0].checklist_nome || ''} · respondido por ${nome}. Marque cada item. Em "Não conforme", descreva o que encontrou ou anexe uma foto; a observação pode ser usada em qualquer item. `
        + `Se quiser, anexe fotos pela câmera ou pela galeria (até ${MAX_FOTOS} por item).`)),
    form);
  window.scrollTo(0, 0);
}

// Fotos de um item: camera, galeria, pre-visualizacao, legenda, trocar e remover (ate 20).
// As fotos ficam so no aparelho ate o envio.
function blocoFotos(p, e, atualizar) {
  const grade = h('div', { class: 'fotos-item' });
  const contador = h('span', { class: 'sutil' });
  const inCamera = h('input', { type: 'file', accept: 'image/*', capture: 'environment', 'aria-label': `Tirar foto do item ${p.ordem}` });
  const inGaleria = h('input', { type: 'file', accept: 'image/*', multiple: true, 'aria-label': `Escolher fotos do item ${p.ordem}` });
  const inTrocar = h('input', { type: 'file', accept: 'image/*', 'aria-label': 'Substituir foto' });
  let trocarIndice = -1;
  const btCamera = h('label', { class: 'botao botao-foto' }, 'Tirar foto', inCamera);
  const btGaleria = h('label', { class: 'botao botao-foto' }, 'Galeria', inGaleria);
  async function adicionar(lista0, substituir = -1) {
    const lista = [...lista0];
    const vagas = MAX_FOTOS - e.fotos.length + (substituir >= 0 ? 1 : 0);
    if (lista.length > vagas) aviso(`Limite de ${MAX_FOTOS} fotos por pergunta. ${lista.length - vagas} foto(s) não foram incluídas.`, 'alerta');
    for (const arq of lista.slice(0, Math.max(0, vagas))) {
      try {
        const blob = await comprimirImagem(arq);
        const foto = { id: crypto.randomUUID(), blob, nome: (arq.name || 'foto.jpg').slice(0, 120), legenda: '' };
        if (substituir >= 0) { e.fotos.splice(substituir, 1, foto); substituir = -1; } else e.fotos.push(foto);
      } catch (err) { aviso('Não foi possível ler a foto: ' + mensagemErro(err), 'erro'); }
    }
    desenhar(); atualizar();
  }
  inCamera.addEventListener('change', () => { adicionar(inCamera.files); inCamera.value = ''; });
  inGaleria.addEventListener('change', () => { adicionar(inGaleria.files); inGaleria.value = ''; });
  inTrocar.addEventListener('change', () => { if (inTrocar.files.length) adicionar(inTrocar.files, trocarIndice); inTrocar.value = ''; });
  function desenhar() {
    const cheio = e.fotos.length >= MAX_FOTOS;
    btCamera.classList.toggle('desativado', cheio); inCamera.disabled = cheio;
    btGaleria.classList.toggle('desativado', cheio); inGaleria.disabled = cheio;
    contador.textContent = e.fotos.length ? `${e.fotos.length}/${MAX_FOTOS} foto(s)` : '';
    trocar(grade, e.fotos.map((f, i) => {
      const url = URL.createObjectURL(f.blob);
      const leg = h('input', { type: 'text', maxlength: '300', placeholder: 'Legenda', value: f.legenda, 'aria-label': `Legenda da foto ${i + 1}`,
        oninput: () => { f.legenda = leg.value; } });
      return h('figure', { class: 'foto-miniatura' },
        h('img', { src: url, alt: `Foto ${i + 1} do item ${p.ordem}`, onload: () => URL.revokeObjectURL(url) }),
        h('div', { class: 'foto-acoes' },
          h('button', { type: 'button', class: 'botao botao-leve', 'aria-label': `Substituir foto ${i + 1}`, onclick: () => { trocarIndice = i; inTrocar.click(); } }, 'Trocar'),
          h('button', { type: 'button', class: 'botao botao-leve', 'aria-label': `Remover foto ${i + 1}`, onclick: () => { e.fotos.splice(i, 1); desenhar(); atualizar(); } }, 'Remover')),
        leg);
    }));
  }
  desenhar();
  return h('div', { class: 'item-extra' },
    h('div', { class: 'fotos-botoes' }, btCamera, btGaleria, contador, h('span', { class: 'oculto' }, inTrocar)),
    grade);
}

function telaConcluida(r, setor, nome) {
  trocar(raiz, h('section', { class: 'cartao centro' }, mascote(),
    h('h2', null, 'Autoauditoria registrada'),
    h('p', null, `${setor.setor} · ${setor.unidade} · ${fmtData(r.data_auditoria)} · nº ${r.numero}`),
    h('p', { class: 'nota-grande' }, h('span', { class: `nota ${classeNota(r.nota)}` }, fmtNota(r.nota))),
    h('p', { class: 'sutil' }, `${r.qtd_conforme} conformes · ${r.qtd_nao_conforme} não conformes · ${r.qtd_na} N/A. `
      + 'Esta nota é de acompanhamento: quando a Auditoria oficial do mês for feita, a nota oficial prevalece. A autoauditoria fica no histórico.'),
    h('div', { class: 'acoes' }, h('a', { class: 'botao botao-primario', href: 'publico.html' }, 'Ver no Painel Público'),
      h('button', { class: 'botao', onclick: () => telaEscolha({ unidade: setor.unidade_id, nome }) }, 'Fazer outra autoauditoria'))));
  window.scrollTo(0, 0);
}
