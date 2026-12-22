// Valores numericos escritos direto nos graficos (barras, linhas e rosca),
// sem precisar passar o cursor. Evita sobreposicao: um rotulo so e desenhado
// se couber e nao encostar em outro rotulo ja desenhado.
// Formato: dataset.formato = 'inteiro' | 'nota' | 'pct' | 'moeda' (ou detectado pelo rotulo e pelos valores).
// Para desligar num grafico: options.plugins.valoresNoGrafico = false.

const AZUL = '#0F234E';

function formatoDe(chart, ds) {
  if (ds.formato) return ds.formato;
  const rot = `${ds.label || ''} ${chart.options?.plugins?.title?.text || ''}`;
  if (/%/.test(rot)) return 'pct';
  if (/R\$|valor/i.test(rot)) return 'moeda';
  const nums = (ds.data || []).map((v) => (typeof v === 'object' && v !== null ? v.y ?? v.x : v)).filter((v) => typeof v === 'number');
  if (nums.every((v) => Number.isInteger(v))) return 'inteiro';
  return nums.every((v) => v <= 10) ? 'nota' : 'decimal';
}

export function formatarValor(v, formato) {
  if (v === null || v === undefined || Number.isNaN(Number(v))) return '';
  const n = Number(v);
  if (formato === 'pct') return `${n.toLocaleString('pt-BR', { maximumFractionDigits: 1 })}%`;
  if (formato === 'moeda') return n.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL', maximumFractionDigits: 0 });
  if (formato === 'nota') return n.toLocaleString('pt-BR', { minimumFractionDigits: 3, maximumFractionDigits: 3 });
  if (formato === 'decimal') return n.toLocaleString('pt-BR', { maximumFractionDigits: 1 });
  return n.toLocaleString('pt-BR', { maximumFractionDigits: 0 });
}

const sobrepoe = (a, b) => a.x1 < b.x2 && b.x1 < a.x2 && a.y1 < b.y2 && b.y1 < a.y2;

export const valoresNoGrafico = {
  id: 'valoresNoGrafico',
  beforeInit(chart) {
    if (chart.options.plugins?.valoresNoGrafico === false) return;
    const tipo = chart.config.type;
    if (tipo === 'doughnut' || tipo === 'pie') return;
    const horizontal = chart.options.indexAxis === 'y';
    const p = chart.options.layout.padding;
    const base = typeof p === 'number' ? { top: p, right: p, bottom: p, left: p } : { ...(p || {}) };
    chart.options.layout.padding = { ...base, top: Math.max(base.top || 0, 20), right: Math.max(base.right || 0, horizontal ? 46 : 8) };
  },
  afterDatasetsDraw(chart) {
    if (chart.options.plugins?.valoresNoGrafico === false) return;
    const { ctx, chartArea } = chart;
    const tipo = chart.config.type;
    const horizontal = chart.options.indexAxis === 'y';
    const usados = [];
    ctx.save();
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const escrever = (texto, x, y, cor = AZUL, tamanho = 11) => {
      ctx.font = `600 ${tamanho}px ${Chart.defaults.font.family}`;
      const w = ctx.measureText(texto).width;
      const caixa = { x1: x - w / 2 - 2, x2: x + w / 2 + 2, y1: y - tamanho / 2 - 1, y2: y + tamanho / 2 + 1 };
      if (caixa.y1 < chartArea.top - 18 || caixa.x2 > chartArea.right + 46 || caixa.x1 < chartArea.left - 4) return false;
      if (usados.some((u) => sobrepoe(u, caixa))) return false;
      usados.push(caixa);
      ctx.fillStyle = cor;
      ctx.fillText(texto, x, y);
      return true;
    };

    chart.data.datasets.forEach((ds, i) => {
      const meta = chart.getDatasetMeta(i);
      if (meta.hidden || !chart.isDatasetVisible(i)) return;
      const formato = formatoDe(chart, ds);

      if (meta.type === 'doughnut' || meta.type === 'pie') {
        const total = (ds.data || []).reduce((s, v) => s + (Number(v) || 0), 0);
        meta.data.forEach((arco, j) => {
          const v = Number(ds.data[j]);
          if (!v || !total) return;
          const ang = arco.endAngle - arco.startAngle;
          if (ang < 0.5) return;
          const pos = arco.tooltipPosition();
          escrever(`${formatarValor(v, formato)} (${Math.round((v / total) * 100)}%)`, pos.x, pos.y, '#fff', 12);
        });
        return;
      }

      const empilhado = Boolean(chart.options.scales?.[horizontal ? 'x' : 'y']?.stacked);
      meta.data.forEach((el, j) => {
        const bruto = ds.data[j];
        const v = typeof bruto === 'object' && bruto !== null ? (horizontal ? bruto.x : bruto.y) : bruto;
        if (v === null || v === undefined || Number.isNaN(Number(v))) return;
        const texto = formatarValor(v, formato);
        if (meta.type === 'line') {
          escrever(texto, el.x, el.y - 11, ds.borderColor && typeof ds.borderColor === 'string' ? ds.borderColor : AZUL, 10);
          return;
        }
        // barras
        const largura = horizontal ? Math.abs(el.y - (el.base ?? el.y)) || el.height : el.width;
        const comprimento = horizontal ? Math.abs(el.x - el.base) : Math.abs(el.base - el.y);
        const tamanho = (el.width || el.height || 20) < 26 ? 10 : 11;
        if (empilhado) {
          if (!Number(v) || comprimento < 15 || (horizontal ? el.height : el.width) < 16) return;
          const cx = horizontal ? (el.x + el.base) / 2 : el.x;
          const cy = horizontal ? el.y : (el.y + el.base) / 2;
          escrever(texto, cx, cy, '#fff', tamanho);
          return;
        }
        if ((horizontal ? el.height : el.width) < 10 || largura === 0 && comprimento === 0 && Number(v) !== 0) return;
        if (horizontal) {
          ctx.textAlign = 'left';
          const ok = escreverEsquerda(texto, el.x + 4, el.y, tamanho);
          ctx.textAlign = 'center';
          if (!ok && comprimento > 40) escrever(texto, el.x - 22, el.y, '#fff', tamanho);
        } else {
          escrever(texto, el.x, Math.min(el.y, el.base) - 9, AZUL, tamanho);
        }
      });
    });
    ctx.restore();

    function escreverEsquerda(texto, x, y, tamanho) {
      ctx.font = `600 ${tamanho}px ${Chart.defaults.font.family}`;
      const w = ctx.measureText(texto).width;
      const caixa = { x1: x - 1, x2: x + w + 1, y1: y - tamanho / 2, y2: y + tamanho / 2 };
      if (caixa.x2 > chart.width) return false;
      if (usados.some((u) => sobrepoe(u, caixa))) return false;
      usados.push(caixa);
      ctx.fillStyle = AZUL;
      ctx.fillText(texto, x, y);
      return true;
    }
  },
};

let registrado = false;
export function registrarValoresNosGraficos() {
  if (registrado || typeof Chart === 'undefined') return;
  Chart.register(valoresNoGrafico);
  registrado = true;
}
