import { LiquidToggleMotion } from '../../entry/src/main/ets/common/LiquidToggleMotion.ets';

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
  playSlideMotion(node, [from, to], { duration, easing: 'cubic-bezier(.23,1,.32,1)' });
}

function playSlideMotion(node, keyframes, options) {
  const animation = node.animate(keyframes, options);
  animation.id = animationId;
  animations.set(node, animation);
}

export function moveLiquidIndicator(node, update) {
  const from = allowsSlideMotion() && node.getBoundingClientRect();
  cancelSlideMotion(node);
  update();
  if (!from?.width) return;
  const to = node.getBoundingClientRect();
  if (!to.width) return;
  const distance = (from.left + from.width / 2 - to.left - to.width / 2) / to.width;
  const initialScale = from.width / to.width;
  const { travel } = LiquidToggleMotion;
  const keyframes = Array.from({ length: 19 }, (_, index) => {
    const progress = index / 18;
    if (progress === 1) return { transform: 'none' };
    const { position, velocity } = LiquidToggleMotion.sample(distance * travel, 0, 0, progress * .56, 50);
    const stretch = LiquidToggleMotion.stretch(velocity, 36) + (initialScale - 1) * (1 - progress) ** 8;
    return { transform: `translateX(${position / travel * 100}%) scale(${stretch}, ${1 / stretch})` };
  });
  playSlideMotion(node, keyframes, { duration: 260 });
}

export function revealSlideSurface(node, x = 0, y = 4) {
  animateSlideChange(node, { opacity: .3, translate: x + 'px ' + y + 'px' }, { opacity: 1, translate: '0px 0px' });
}
