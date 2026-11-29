import { image } from '@kit.ImageKit';
import { drawing } from '@kit.ArkGraphics2D';
import { BusinessError } from '@kit.BasicServicesKit';

import { ChoiceTarget } from '../model/WidgetChoice';

export interface BoardEditorFrame { pixel: image.PixelMap; targets: ChoiceTarget[]; stamp?: string; }

export async function webFramePresented(surfaceId: string): Promise<boolean> {
  if (!surfaceId || surfaceId === '0') { return false; }
  let pixel: image.PixelMap;
  try {
    pixel = await image.createPixelMapFromSurface(surfaceId, { x: 0, y: 0, size: { width: 1, height: 1 } });
  } catch (error) {
    // During attachment ImageKit can reject with a bare status before the first buffer exists.
    // The host retries on the next frame; WebUiView bounds startup with its visible-time timeout.
    const code = typeof error === 'number' ? error : (error as BusinessError).code;
    if (code === 62980105 || code === 62980178) { return false; }
    throw new Error('ArkWeb first frame: ' + ((error as Error).message || String(code ?? error)));
  }
  try {
    const color = new Uint8Array(4);
    pixel.readPixelsToBufferSync(color.buffer);
    return color[0] < 16 && color[1] > 239 && color[2] < 16;
  } finally { await pixel.release(); }
}

// A draft exists only in the live form. Copy its visible content without resizing the Web or disturbing the keyboard.
export async function captureEditorDraft(surfaceId: string, aspect: number, dark: boolean): Promise<BoardEditorFrame> {
  const live = await image.createPixelMapFromSurface(surfaceId);
  try {
    const size = live.getImageInfoSync().size;
    const height = Math.max(1, Math.round(size.width / aspect));
    const pixel = image.createPixelMapSync({ size: { width: size.width, height: height }, editable: true,
      pixelFormat: image.PixelMapFormat.RGBA_8888 });
    try {
      const canvas = new drawing.Canvas(pixel);
      canvas.clear(dark ? 0xff171717 : 0xffffffff);
      canvas.drawImage(live, 0, 0);
      // A detached click cannot replay transient DOM state. Tapping this frame resumes the editor.
      return { pixel: pixel, targets: [] };
    } catch (error) { await pixel.release(); throw error as Error; }
  } finally { await live.release(); }
}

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
