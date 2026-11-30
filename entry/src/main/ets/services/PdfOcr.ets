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
  let converted: image.PixelMap | undefined = undefined;
  try {
    const info = await pixelMap.getImageInfo();
    if (info.pixelFormat !== image.PixelMapFormat.RGBA_8888) {
      const pixels = new ArrayBuffer(pixelMap.getPixelBytesNumber());
      await pixelMap.readPixelsToBuffer(pixels);
      converted = await image.createPixelMap(pixels, {
        size: info.size, srcPixelFormat: info.pixelFormat, pixelFormat: image.PixelMapFormat.RGBA_8888
      });
    }
    const result = await textRecognition.recognizeText({ pixelMap: converted ?? pixelMap });
    return result.value;
  } finally {
    try { if (converted) { await converted.release(); } } finally { await pixelMap.release(); }
  }
}
