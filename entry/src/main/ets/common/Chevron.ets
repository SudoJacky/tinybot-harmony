export type ChevronDirection = 'down' | 'up' | 'left' | 'right';

export const CHEVRON_SIZE: number = 16;

function pathCommands(pointing: ChevronDirection): string {
  switch (pointing) {
    case 'down': return 'M 2 4 L 8 12 L 14 4';
    case 'up': return 'M 2 12 L 8 4 L 14 12';
    case 'left': return 'M 12 2 L 4 8 L 12 14';
    case 'right': return 'M 4 2 L 12 8 L 4 14';
  }
}

interface ChevronOptions {
  pointing?: ChevronDirection;
  tint?: ResourceColor;
  subtle?: boolean;
  scale?: number;
  angle?: number;
  animation?: AnimateParam | null;
}

@Builder
export function chevronGlyph($$: ChevronOptions) {
  Shape() {
    Path().commands(pathCommands($$.pointing ?? 'down')).fill(Color.Transparent).stroke($$.tint ?? $r('app.color.text_tertiary'))
      .strokeWidth($$.subtle ? '1.25px' : '2px').strokeLineCap(LineCapStyle.Round).strokeLineJoin(LineJoinStyle.Round)
  }.viewPort({ x: 0, y: 0, width: '16px', height: '16px' })
    .width(CHEVRON_SIZE).height(CHEVRON_SIZE).flexShrink(0).opacity($$.subtle ? 0.76 : 1)
    .scale({ x: $$.scale ?? 1, y: $$.scale ?? 1 }).rotate({ angle: $$.angle ?? 0 })
    .animation($$.animation ?? null).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
}
