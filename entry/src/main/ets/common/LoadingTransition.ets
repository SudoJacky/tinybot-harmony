// Service cards and the application use the same timing, including system animation scaling.
export function loadingTransition(enter: boolean): TransitionEffect {
  const fade = TransitionEffect.opacity(0).animation({ duration: 220, curve: Curve.EaseInOut });
  return TransitionEffect.asymmetric(enter ? fade : TransitionEffect.IDENTITY, enter ? TransitionEffect.IDENTITY : fade);
}
