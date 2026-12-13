const WIDTH = 13 + 1 / 3;
const MARGIN = 0.75;
const CONTENT = WIDTH - 2 * MARGIN;

// Estimate the size before a browser is available. The rendered review checks the actual font.
function ems(value) {
  return [...String(value)].reduce((width, char) =>
    width + (/\s/.test(char) ? .32 : /[a-z0-9]/.test(char) ? .57 : /[\x21-\x7e]/.test(char) ? .71 : 1), 0);
}

export function layoutSlide(slide) {
  if (!slide?.layout) return slide;
  const { layout, title, subtitle, source, points = [], metrics = [], charts = [] } = slide;
  if (!title || !Array.isArray(points) || !Array.isArray(metrics) || !Array.isArray(charts) || slide.elements !== undefined) {
    throw new Error('A slide layout needs a title and cannot be combined with elements.');
  }
  const elements = [];
  const text = (id, value, x, y, w, h, fontSize, color = 'text', bold = false) => {
    if (value !== undefined && value !== '') elements.push({ id, type: 'text', text: value, x, y, w, h, fontSize, color, bold });
  };
  const mark = (id, x, y, w, h, shape = 'rect') => elements.push({ type: 'shape', shape, id, x, y, w, h, fill: 'accent' });
  const metricRow = (y) => {
    if (metrics.length > 4) throw new Error('Use up to four metrics per slide.');
    if (!metrics.length) return;
    const step = CONTENT / metrics.length;
    metrics.forEach(({ label, value }, index) => {
      const x = MARGIN + index * step;
      const size = Math.max(24, Math.min(40, Math.floor((step - .24) * 70 / ems(value))));
      text('metric-' + (index + 1), value, x, y, step - .24, .72, size, 'accent', true);
      text('metric-label-' + (index + 1), label, x, y + .78, step - .24, .65, 17, 'muted');
    });
  };
  const pointList = (x, y, width, step) => {
    for (let index = 0; index < points.length; index++) {
      const top = y + index * step;
      text('point-' + (index + 1), points[index], x + .28, top, width - .28, step - .06, 19);
      mark('bullet-' + (index + 1), x, top + .115, .09, .09, 'ellipse');
    }
  };
  const cover = layout === 'cover';
  const titleSize = cover ? 46 : 33;
  const wraps = /[\r\n]/.test(title) || ems(title) * titleSize > CONTENT * 68;
  if (cover) {
    if (charts.length || points.length) throw new Error('Cover supports a subtitle and up to four metrics.');
    const top = (metrics.length ? 1.82 : 2.82) - (wraps ? .41 : 0);
    const height = wraps ? 1.63 : .84;
    text('title', title, MARGIN, top, CONTENT, height, titleSize, 'text', true);
    text('subtitle', subtitle, MARGIN, top + height + .18, CONTENT, .9, 23, 'muted');
    mark('title-rule', MARGIN, top - .47, .82, .075);
    metricRow(5.14);
  } else {
    const titleHeight = wraps ? 1.16 : .61;
    text('title', title, MARGIN, .56, CONTENT, titleHeight, titleSize, 'text', true);
    text('subtitle', subtitle, MARGIN, .66 + titleHeight, CONTENT, .52, 18, 'muted');
    const start = 1.12 + titleHeight + (subtitle ? .54 : 0);
    const end = source ? 6.75 : 6.96;
    if (layout === 'chart') {
      if (charts.length < 1 || charts.length > 2 || metrics.length || points.length > 3 ||
          (charts.length === 2 && points.length > 1)) {
        throw new Error('Chart layout takes 1 chart and up to 3 points, or 2 charts and up to 1 point.');
      }
      const twoCharts = charts.length === 2;
      const w = twoCharts ? (CONTENT - .38) / 2 : points.length ? 7.32 : CONTENT;
      const chartHeight = end - start - (twoCharts && points.length ? .84 : 0);
      charts.forEach((chart, index) => {
        elements.push({ ...chart, id: 'chart-' + (index + 1), type: 'chart', x: MARGIN + index * (w + .38), y: start, w,
          h: chartHeight });
      });
      if (twoCharts) pointList(MARGIN, end - .65, CONTENT, .72);
      else if (points.length) {
        const step = Math.min(1.34, (chartHeight - .34) / points.length);
        const top = start + Math.max(.34, (chartHeight - step * (points.length - 1)) / 2 - .36);
        pointList(MARGIN + w + .48, top, CONTENT - w - .48, step);
      }
    } else if (layout === 'summary') {
      if (charts.length || points.length > 4) throw new Error('Summary layout takes metrics and up to four brief points.');
      metricRow(points.length ? start : start + .56);
      const top = start + (metrics.length ? 1.76 : .1);
      pointList(MARGIN, top, CONTENT, Math.min(.96, (end - top) / Math.max(1, points.length)));
    } else {
      throw new Error('Expected slide layout cover, chart, or summary.');
    }
  }
  text('source', source, MARGIN, 7.01, CONTENT, 0.32, 11, 'muted');
  return { background: slide.background, elements };
}
