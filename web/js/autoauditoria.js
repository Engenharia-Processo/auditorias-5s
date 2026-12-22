// Autoauditoria mensal das areas de suporte, pelo Painel Publico (sem login).
// Qualquer colaborador do setor faz, em qualquer dia do mes, com o mesmo formulario
// da auditoria oficial. Fica registrada como "Auto Auditoria" (origem Painel Publico)
// e nunca entra no resultado oficial: a Auditoria do Mes prevalece.
// O servidor confere tudo (setor de suporte, respostas, limites de envio).
import { CONFIG } from './config.js';
import { dados, h, trocar, aviso, mensagemErro, fmtNota, fmtData, fmtCompetencia, classeNota, mascote, carregando } from './comum.js';

const raiz = document.getElementById('conteudo');
let setores = [];

iniciar().catch((e) => trocar(raiz, h('p', { class: 'erro' }, mensagemErro(e))));

function montarCabecalho() {
  trocar(document.getElementById('cabecalho'),
    h('div', { class: 'marca' }, h('img', { src: CONFIG.LOGO, alt: '' }), h('div', null, CONFIG.EMPRESA, h('small', null, 'Programa 5S · autoauditoria'))),
    h('nav', null, h('a', { href: 'publico.html' }, 'Painel público'),
      h('a', { href: 'autoauditoria.html', class: 'ativo destaque-auto', 'aria-current': 'page' }, 'Realizar autoauditoria')),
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
  const id = crypto.randomUUID();
  const estado = new Map(data.map((p) => [p.pergunta_id, { resultado: null, observacao: '' }]));
  const progresso = h('div', { class: 'progresso-auditoria', role: 'status' });
  const atualizar = () => {
    const v = [...estado.values()];
    const resp = v.filter((x) => x.resultado).length;
    trocar(progresso, `${resp} de ${v.length} respondidas · ${v.filter((x) => x.resultado === 'C').length} C · ${v.filter((x) => x.resultado === 'NC').length} NC · ${v.filter((x) => x.resultado === 'NA').length} N/A`);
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
      const semObs = data.filter((p) => estado.get(p.pergunta_id).resultado === 'NC' && !estado.get(p.pergunta_id).observacao.trim());
      for (const [pid, c] of cards) c.classList.toggle('pendente', faltam.some((p) => p.pergunta_id === pid) || semObs.some((p) => p.pergunta_id === pid));
      if (faltam.length) { aviso(`Falta responder: ${faltam.map((p) => p.ordem).join(', ')}.`, 'erro', 7000); cards.get(faltam[0].pergunta_id).scrollIntoView({ behavior: 'smooth', block: 'center' }); return; }
      if (semObs.length) { aviso(`Descreva a não conformidade nos itens: ${semObs.map((p) => p.ordem).join(', ')}.`, 'erro', 7000); cards.get(semObs[0].pergunta_id).scrollIntoView({ behavior: 'smooth', block: 'center' }); return; }
      const botao = ev.submitter; if (botao) botao.disabled = true;
      const { data: r, error: e } = await dados.executar('registrar_autoauditoria_publica', { dados: {
        id, setor_id: setor.setor_id, colaborador: nome, observacoes: obsGeral.value,
        respostas: data.map((p) => ({ pergunta_id: p.pergunta_id, resultado: estado.get(p.pergunta_id).resultado, observacao: estado.get(p.pergunta_id).observacao || null })),
      } });
      if (botao) botao.disabled = false;
      if (e) { aviso('Autoauditoria não registrada: ' + mensagemErro(e), 'erro', 9000); return; }
      telaConcluida(Array.isArray(r) ? r[0] : r, setor, nome);
    },
  },
  secoes.map((sec) => h('fieldset', { class: 'secao' }, sec ? h('legend', null, sec) : null,
    data.filter((p) => (p.secao || '') === sec).map((p) => {
      const e = estado.get(p.pergunta_id);
      const card = h('div', { class: 'pergunta' });
      cards.set(p.pergunta_id, card);
      const obs = h('textarea', { maxlength: '1000', rows: '2', placeholder: 'Descreva a não conformidade', 'aria-label': `Observação do item ${p.ordem}`, hidden: true });
      obs.addEventListener('input', () => { e.observacao = obs.value; });
      const botoes = {};
      const marcar = (v) => {
        e.resultado = v;
        for (const [k, b] of Object.entries(botoes)) b.setAttribute('aria-pressed', String(k === v));
        card.classList.add('respondida'); card.classList.remove('pendente'); card.classList.toggle('item-nc', v === 'NC');
        obs.hidden = v !== 'NC' && !obs.value; obs.required = v === 'NC';
        atualizar();
      };
      for (const [v, rot, cls] of [['C', 'Conforme', 'op-c'], ['NC', 'Não conforme', 'op-nc'], ['NA', 'N/A', 'op-na']]) {
        botoes[v] = h('button', { type: 'button', class: `opcao ${cls}`, 'aria-pressed': 'false', onclick: () => marcar(v) }, rot);
      }
      trocar(card, h('p', { class: 'texto' }, h('strong', null, `${p.ordem}. `), p.texto),
        h('div', { class: 'opcoes', role: 'group', 'aria-label': `Resposta do item ${p.ordem}` }, Object.values(botoes)), obs);
      return card;
    }))),
  h('section', { class: 'cartao' }, lbl('Observações gerais', obsGeral)),
  h('button', { class: 'botao botao-primario largo', type: 'submit' }, 'Concluir e registrar a autoauditoria'));
  atualizar();
  trocar(raiz,
    h('div', { class: 'trilha' }, h('button', { class: 'botao botao-leve', onclick: () => telaEscolha({ unidade: setor.unidade_id, setor: setor.setor_id, nome }) }, '← Voltar')),
    h('section', { class: 'cartao' }, h('h2', null, `2. Formulário · ${setor.setor}`),
      h('p', { class: 'sutil' }, `${setor.unidade} · ${data[0].checklist_nome || ''} · respondido por ${nome}. Marque cada item. Em "Não conforme", descreva o que encontrou.`)),
    progresso, form);
  window.scrollTo(0, 0);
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
