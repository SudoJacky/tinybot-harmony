const SVG = 'http://www.w3.org/2000/svg';

function add(parent, tag, attributes, label) {
  const element = document.createElementNS(SVG, tag);
  for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, value);
  if (label !== undefined) element.textContent = label;
  parent.append(element);
  return element;
}

const format = new Intl.NumberFormat(undefined, { maximumSignificantDigits: 4, notation: 'compact' });
let metrics;

// Work in normalized coordinates so a large negative and positive pair cannot overflow the range.
function chartAxis(values) {
  const low = Math.min(0, ...values), high = Math.max(0, ...values);
  const scale = Math.max(-low, high) || 1;
  const range = high / scale - low / scale || 1;
  const unit = Math.pow(10, Math.floor(Math.log10(scale) + Math.log10(range / 4))) / scale || 1;
  let step = unit * ([1, 2, 2.5, 5, 10].find(n => n * unit >= range / 4 - 1e-12) ?? 10);
  if (values.every(Number.isInteger) && scale <= 10) step = Math.ceil(step * scale) / scale;
  const first = Math.floor(low / scale / step + 1e-10);
  const last = Math.max(first + 1, Math.ceil(high / scale / step - 1e-10));
  const ticks = Array.from({ length: last - first + 1 }, (_, i) => {
    const value = (first + i) * step * scale;
    const bounded = Math.max(-Number.MAX_VALUE, Math.min(Number.MAX_VALUE, value));
    const label = format.format(bounded);
    return label.length > 12 ? bounded.toExponential(2) : label;
  });
  return { first, last, ticks, offset: value => (value / scale / step - first) / (last - first) };
}

export function drawSlideChart(box, chart, theme) {
  const text = '#' + (theme?.text || '263C51');
  const muted = '#' + (theme?.muted || '63748A');
  const color = (index) => {
    const value = chart.colors[index % chart.colors.length];
    return '#' + (theme?.[value] || (/^[\da-f]{6}$/i.test(value) ? value : '207F78'));
  };
  const face = theme?.fontFace || 'system-ui, sans-serif';
  const svg = add(box, 'svg', { viewBox: '0 0 640 360', 'aria-hidden': 'true', 'font-family': face });
  metrics ??= document.createElement('canvas').getContext('2d');
  const fit = (value, size, width, weight = 400) => {
    metrics.font = weight + ' ' + size + 'px ' + face;
    if (metrics.measureText(value).width <= width) return value;
    const parts = Array.from(value);
    let low = 0, high = parts.length;
    while (low < high) {
      const middle = Math.ceil((low + high) / 2);
      if (metrics.measureText(parts.slice(0, middle).join('') + '…').width <= width) low = middle;
      else high = middle - 1;
    }
    return parts.slice(0, low).join('') + '…';
  };
  if (chart.title) add(svg, 'text', { x: 12, y: 27, fill: text, 'font-size': 24, 'font-weight': 700 }, fit(chart.title, 24, 616, 700));
  const top = chart.title ? 58 : 18;
  if (chart.chart === 'doughnut') {
    const values = chart.series[0].values;
    const max = Math.max(...values);
    const total = values.reduce((sum, value) => sum + value / max, 0);
    const radius = (360 - top - 38) / 2;
    const cy = top + radius + 2;
    const cx = chart.legend ? 220 : 320;
    let position = 0;
    values.forEach((value, index) => {
      const fraction = (value / max) / total;
      if (!fraction) return;
      add(svg, 'circle', { cx, cy, r: radius * 0.74, fill: 'none', stroke: color(index), 'stroke-width': radius * 0.46,
        pathLength: 1, 'stroke-dasharray': fraction + ' ' + (1 - fraction), 'stroke-dashoffset': -position,
        transform: 'rotate(-90 ' + cx + ' ' + cy + ')' });
      position += fraction;
    });
    if (chart.legend) {
      const visible = chart.categories.slice(0, 12);
      visible.forEach((label, index) => {
        const y = top + index * 21 + 15;
        add(svg, 'circle', { cx: 395, cy: y - 4, r: 5, fill: color(index) });
        add(svg, 'text', { x: 407, y, fill: text, 'font-size': 16 }, fit(label, 16, 220));
      });
    }
    return;
  }
  const axis = chartAxis(chart.series.flatMap((item) => item.values));
  metrics.font = '16px ' + face;
  const left = Math.max(44, Math.ceil(Math.max(...axis.ticks.map(text => metrics.measureText(text).width))) + 20);
  const bottom = chart.legend ? 280 : 318;
  const plotWidth = 626 - left;
  const y = (value) => bottom - axis.offset(value) * (bottom - top);
  axis.ticks.forEach((label, index) => {
    const lineY = bottom - (bottom - top) * index / (axis.last - axis.first);
    const baseline = index + axis.first === 0;
    add(svg, 'line', { x1: left, x2: left + plotWidth, y1: lineY, y2: lineY, stroke: muted,
      'stroke-opacity': baseline ? .5 : .19, 'stroke-width': baseline ? 1.5 : 1 });
    add(svg, 'text', { x: left - 10, y: lineY + 5, fill: muted, 'font-size': 16, 'text-anchor': 'end' }, label);
  });
  const step = plotWidth / chart.categories.length;
  const labelStep = Math.ceil(chart.categories.length / 8);
  chart.categories.forEach((label, index) => {
    if (index % labelStep) return;
    const x = left + step * (index + .5);
    const width = Math.min(step * labelStep - 8, 2 * Math.min(x, 638 - x));
    add(svg, 'text', { x, y: bottom + 25, fill: text, 'font-size': 16, 'text-anchor': 'middle' }, fit(label, 16, width));
  });
  chart.series.forEach((item, index) => {
    const stroke = color(index);
    if (chart.chart === 'bar') {
      const width = step * .64 / chart.series.length;
      item.values.forEach((value, position) => add(svg, 'rect', { x: left + step * (position + .18) + width * index,
        y: Math.min(y(value), y(0)), width: Math.max(1, width - 1), height: Math.abs(y(value) - y(0)), fill: stroke }));
    } else {
      const points = item.values.map((value, position) => [left + step * (position + 0.5), y(value)]);
      add(svg, 'polyline', { points: points.map((point) => point.join(',')).join(' '), fill: 'none', stroke,
        'stroke-width': 4, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' });
      for (const [cx, cy] of points) add(svg, 'circle', { cx, cy, r: 5, fill: stroke });
    }
    if (chart.legend) {
      const x = 12 + index * (616 / chart.series.length);
      add(svg, 'circle', { cx: x + 6, cy: 336, r: 5, fill: stroke });
      add(svg, 'text', { x: x + 18, y: 341, fill: text, 'font-size': 16 }, fit(item.name, 16, 616 / chart.series.length - 26));
    }
  });
}
