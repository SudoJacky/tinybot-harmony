import { image } from '@kit.ImageKit';
import { withCleanup } from './ResourceCleanup';

// The caller owns the pixel map. A failed encoder still needs to be released.
export function packImage(pixel: image.PixelMap, format: string, quality: number): Promise<ArrayBuffer> {
  const packer = image.createImagePacker();
  return withCleanup(() => packer.packToData(pixel, { format: format, quality: quality }), () => packer.release());
}
