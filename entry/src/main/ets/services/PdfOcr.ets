import { withCleanup } from './ResourceCleanup';
import { textRecognition } from '@kit.CoreVisionKit';
import { image } from '@kit.ImageKit';
import { pdfService } from '@kit.PDFKit';

export async function recognizePage(page: pdfService.PdfPage): Promise<string> {
  const area = new pdfService.PdfMatrix();
  area.x = 0;
  area.y = 0;
  area.rotate = 0;
  area.width = page.getWidth();
  area.height = page.getHeight();
  // Render small print at higher resolution while bounding the bitmap for large sheets.
  const scale = Math.min(3, 2560 / Math.max(area.width, area.height));
  const width = Math.max(1, Math.round(area.width * scale));
  const height = Math.max(1, Math.round(area.height * scale));
  const pixelMap = page.getAreaPixelMap(area, width, height, false, true);
  return withCleanup(async () => {
    const info = await pixelMap.getImageInfo();
    if (info.pixelFormat === image.PixelMapFormat.RGBA_8888) { return recognize(pixelMap); }
    const pixels = new ArrayBuffer(pixelMap.getPixelBytesNumber());
    await pixelMap.readPixelsToBuffer(pixels);
    const converted = await image.createPixelMap(pixels, {
      size: info.size, srcPixelFormat: info.pixelFormat, pixelFormat: image.PixelMapFormat.RGBA_8888
    });
    return withCleanup(() => recognize(converted), () => converted.release());
  }, () => pixelMap.release());
}

async function recognize(pixelMap: image.PixelMap): Promise<string> {
  return (await textRecognition.recognizeText({ pixelMap: pixelMap })).value;
}
