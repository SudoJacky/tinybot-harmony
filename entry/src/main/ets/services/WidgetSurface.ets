import { image } from '@kit.ImageKit';
import { drawing } from '@kit.ArkGraphics2D';
import { BusinessError } from '@kit.BasicServicesKit';

import { ChoiceTarget } from '../model/WidgetChoice';
import { tryCleanup, withCleanup } from './ResourceCleanup';

export interface BoardEditorFrame { pixel: image.PixelMap; targets: ChoiceTarget[]; stamp?: string; }

function beforeFirstBuffer(error: Error | number): boolean {
  const code = typeof error === 'number' ? error : (error as BusinessError).code;
  return code === 62980105 || code === 62980178;
}

export async function webFramePresented(surfaceId: string): Promise<boolean> {
  if (!surfaceId || surfaceId === '0') { return false; }
  let pixel: image.PixelMap;
  try {
    pixel = await image.createPixelMapFromSurface(surfaceId, { x: 0, y: 0, size: { width: 1, height: 1 } });
  } catch (error) {
    // During attachment ImageKit can reject with a bare status before the first buffer exists.
    // The host retries on the next frame; WebUiView bounds startup with its visible-time timeout.
    if (beforeFirstBuffer(error as Error)) { return false; }
    const code = typeof error === 'number' ? error : (error as BusinessError).code;
    throw new Error('ArkWeb first frame: ' + ((error as Error).message || String(code ?? error)));
  }
  return withCleanup(async () => {
    const color = new Uint8Array(4);
    pixel.readPixelsToBufferSync(color.buffer);
    return color[0] < 16 && color[1] > 239 && color[2] < 16;
  }, () => pixel.release());
}

// A draft exists only in the live form. Copy its visible content without resizing the Web or disturbing the keyboard.
export async function captureEditorDraft(surfaceId: string, aspect: number, dark: boolean): Promise<BoardEditorFrame> {
  const live = await image.createPixelMapFromSurface(surfaceId);
  let draft: image.PixelMap | undefined;
  try {
    return await withCleanup(async (): Promise<BoardEditorFrame> => {
      const size = live.getImageInfoSync().size;
      const height = Math.max(1, Math.round(size.width / aspect));
      const pixel = image.createPixelMapSync({ size: { width: size.width, height: height }, editable: true,
        pixelFormat: image.PixelMapFormat.RGBA_8888 });
      draft = pixel;
      const canvas = new drawing.Canvas(pixel);
      canvas.clear(dark ? 0xff171717 : 0xffffffff);
      canvas.drawImage(live, 0, 0);
      // A detached click cannot replay transient DOM state. Tapping this frame resumes the editor.
      return { pixel: pixel, targets: [] };
    }, () => live.release());
  } catch (error) {
    const owned = draft;
    if (owned) { await tryCleanup(() => owned.release()); }
    throw error as Error;
  }
}

// The trusted Web host paints this extra strip after the sandbox has drawn the requested state.
export const WIDGET_PAINT_STRIP = 2;

export function captureWidgetSurface(surfaceId: string, viewportHeight: number, active: () => boolean): Promise<image.PixelMap> {
  return capturePaintedWebSurface(surfaceId, 1, (viewportHeight - WIDGET_PAINT_STRIP) / viewportHeight, active);
}

export async function capturePaintedWebSurface(surfaceId: string, widthRatio: number, heightRatio: number,
  active: () => boolean): Promise<image.PixelMap> {
  const deadline = Date.now() + 1500;
  const color = new Uint8Array(4);
  while (active()) {
    let pixel: image.PixelMap | undefined;
    try {
      pixel = await image.createPixelMapFromSurface(surfaceId);
    } catch (error) {
      if (!beforeFirstBuffer(error as Error)) { throw error as Error; }
    }
    if (pixel) {
      try {
        const size = pixel.getImageInfoSync().size;
        pixel.readPixelsSync({ pixels: color.buffer, offset: 0, stride: 4, region: {
          x: 0, y: size.height - 1, size: { width: 1, height: 1 }
        } });
        if (color[0] < 16 && color[1] > 239 && color[2] < 16) {
          const width = Math.max(1, Math.round(size.width * widthRatio));
          const height = Math.max(1, Math.round(size.height * heightRatio));
          if (width !== size.width || height !== size.height) {
            await pixel.crop({ x: 0, y: 0, size: { width: width, height: height } });
          }
          return pixel;
        }
      } catch (error) {
        const failed = pixel;
        await tryCleanup(() => failed.release());
        throw error as Error;
      }
      await pixel.release();
    }
    if (Date.now() >= deadline) { throw new Error('The requested frame was not presented by ArkWeb'); }
    await new Promise<void>((resolve) => { setTimeout(resolve, 16); });
  }
  throw new Error('Web capture ended before the frame was presented');
}
