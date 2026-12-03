// Source margins are percentages of the full, scaled picture. Frame geometry is in slide inches.
export function cropModel(item, slideWidth, slideHeight) {
  const box = { x: item.x * slideWidth, y: item.y * slideHeight, w: item.w * slideWidth, h: item.h * slideHeight };
  const { crop, inset } = item.photo;
  const fullW = box.w * (100 - inset.l - inset.r) / (100 - crop.l - crop.r);
  const fullH = box.h * (100 - inset.t - inset.b) / (100 - crop.t - crop.b);
  // Fit may leave empty space inside the frame. Represent it in the same source coordinates.
  const margins = { l: crop.l - inset.l * box.w / fullW, r: crop.r - inset.r * box.w / fullW,
    t: crop.t - inset.t * box.h / fullH, b: crop.b - inset.b * box.h / fullH };
  const radians = item.rotation * Math.PI / 180;
  return { box, fullW, fullH, margins, cos: Math.cos(radians), sin: Math.sin(radians) };
}

export function trimPicture(model, crop) {
  const { box, margins, fullW, fullH, cos, sin } = model;
  // srcRect is stored in thousandths of a percent. Use the written edges to size xfrm too.
  crop = Object.fromEntries(Object.entries(crop).map(([side, n]) => [side, Math.round(n * 1000) / 1000]));
  const dl = fullW * (crop.l - margins.l) / 100, dr = fullW * (crop.r - margins.r) / 100;
  const dt = fullH * (crop.t - margins.t) / 100, db = fullH * (crop.b - margins.b) / 100;
  const w = box.w - dl - dr, h = box.h - dt - db;
  // DrawingML rotates about the NEW frame centre. Keep the opposite edge fixed in slide space.
  return { x: box.x + (box.w - w + (dl - dr) * cos - (dt - db) * sin) / 2,
    y: box.y + (box.h - h + (dl - dr) * sin + (dt - db) * cos) / 2, w, h, crop, inset: {} };
}

const limit = (n, min, max) => Math.min(max, Math.max(min, n));
export function dragCrop(model, handle, dx, dy, symmetric = false) {
  const { margins, box, fullW, fullH, cos, sin } = model;
  const u = (dx * cos + dy * sin) * 100 / fullW, v = (-dx * sin + dy * cos) * 100 / fullH;
  const crop = { ...margins };
  if (handle === 'pan') {
    // Move the picture under a stationary frame, retaining the same scale and some visible image.
    const x = limit(u, margins.l - 99, 99 - margins.r), y = limit(v, margins.t - 99, 99 - margins.b);
    return { ...box, crop: { l: margins.l - x, r: margins.r + x, t: margins.t - y, b: margins.b + y }, inset: {} };
  }
  function edge(key, opposite, delta, span) {
    const room = 100 - margins[key] - margins[opposite] - Math.max(0.1, 0.001 * 100 / span);
    const change = Math.min(delta, symmetric ? room / 2 : room, 99 - margins[key], symmetric ? 99 - margins[opposite] : Infinity);
    crop[key] += change;
    if (symmetric) crop[opposite] += change;
  }
  if (handle.includes('w')) edge('l', 'r', u, fullW);
  if (handle.includes('e')) edge('r', 'l', -u, fullW);
  if (handle.includes('n')) edge('t', 'b', v, fullH);
  if (handle.includes('s')) edge('b', 't', -v, fullH);
  return trimPicture(model, crop);
}
