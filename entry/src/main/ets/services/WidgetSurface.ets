import { image } from '@kit.ImageKit';

import { ChoiceTarget } from '../model/WidgetChoice';

export interface BoardEditorFrame { pixel: image.PixelMap; targets: ChoiceTarget[]; }

// The trusted Web host paints this extra strip after the sandbox has drawn the requested state.
export const WIDGET_PAINT_STRIP = 2;

export async function captureWidgetSurface(surfaceId: string, viewportHeight: number, active: () => boolean): Promise<image.PixelMap> {
  const deadline = Date.now() + 1500;
  const color = new Uint8Array(4);
  while (active()) {
    const pixel = await image.createPixelMapFromSurface(surfaceId);
    let ready = false;
    try {
      const size = pixel.getImageInfoSync().size;
      pixel.readPixelsSync({ pixels: color.buffer, offset: 0, stride: 4, region: {
        x: 0, y: size.height - 1, size: { width: 1, height: 1 }
      } });
      if (color[0] < 16 && color[1] > 239 && color[2] < 16) {
        const height = Math.round(size.height * (viewportHeight - WIDGET_PAINT_STRIP) / viewportHeight);
        await pixel.crop({ x: 0, y: 0, size: { width: size.width, height: height } });
        ready = true;
        return pixel;
      }
    } finally { if (!ready) { await pixel.release(); } }
    if (Date.now() >= deadline) { throw new Error('The widget frame was not presented by ArkWeb'); }
    await new Promise<void>((resolve) => { setTimeout(resolve, 16); });
  }
  throw new Error('Widget capture ended before the frame was presented');
}
