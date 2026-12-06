export const CENTER_GRADIENT = { l: 50, t: 50, r: 50, b: 50 };
export const DEFAULT_SHADOW = { color: '#000000', opacity: 28, blur: 4, distance: 3, direction: 90 };

export function gradientImage({ gradientKind, angle, focus = CENTER_GRADIENT, stops }) {
  const colors = stops.map(({ color, offset, opacity }) =>
    (opacity === undefined || opacity === 100 ? color : color + Math.round(opacity * 255 / 100).toString(16).padStart(2, '0')) +
    ' ' + offset + '%').join(', ');
  if (gradientKind === 'radial') {
    // For a path gradient, the insets locate the fixed point of the focus rectangle.
    const axis = (start, end) => start + end === 0 ? 50 : Number((100 * start / (start + end)).toFixed(3));
    return 'radial-gradient(ellipse farthest-corner at ' + axis(focus.l, focus.r) + '% ' +
      axis(focus.t, focus.b) + '%, ' + colors + ')';
  }
  return 'linear-gradient(' + (angle + 90) + 'deg, ' + colors + ')';
}

export function slideShadow({ color, opacity, blur, distance, direction, followsShape }, slideWidth, rotation) {
  const angle = (direction - (followsShape ? 0 : rotation)) * Math.PI / 180;
  const scaled = (points) => Number((points * 12700 * 100 / slideWidth).toFixed(6)) + 'cqw';
  const alpha = Math.round(opacity * 255 / 100).toString(16).padStart(2, '0');
  return 'drop-shadow(' + scaled(Math.cos(angle) * distance) + ' ' + scaled(Math.sin(angle) * distance) + ' ' +
    scaled(blur / 2) + ' ' + color + alpha + ')';
}
