const root = document.documentElement;
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const animations = new WeakMap();
const animationId = 'ppt-layout';

function pointerMotion(active) {
  if (root.classList.contains('presentation')) root.toggleAttribute('data-slide-pointer', active);
}

document.addEventListener('pointerdown', (event) => { if (event.isPrimary) pointerMotion(true); }, true);
document.addEventListener('click', (event) => pointerMotion(event.detail > 0), true);
document.addEventListener('keydown', () => pointerMotion(false), true);
reduced.addEventListener('change', ({ matches }) => {
  if (!matches) return;
  for (const animation of document.getAnimations()) {
    if (animation.id === animationId) animation.cancel();
  }
});

export function allowsSlideMotion() {
  return root.hasAttribute('data-slide-pointer') && !reduced.matches;
}

export function cancelSlideMotion(node) {
  animations.get(node)?.cancel();
  animations.delete(node);
}

export function animateSlideChange(node, from, to, duration = 150) {
  cancelSlideMotion(node);
  if (!allowsSlideMotion()) return;
  const animation = node.animate([from, to], { duration, easing: 'cubic-bezier(.23,1,.32,1)' });
  animation.id = animationId;
  animations.set(node, animation);
}

export function revealSlideSurface(node, x = 0, y = 4) {
  animateSlideChange(node, { opacity: .3, translate: x + 'px ' + y + 'px' }, { opacity: 1, translate: '0px 0px' });
}
