import { tryCleanup, withCleanup } from './ResourceCleanup';
import { removeIfPresent, withOpenFile } from './StorageAccess';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { packImage } from './ImageEncoding';
import { common2D, drawing } from '@kit.ArkGraphics2D';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Diagnostics } from '../model/Diagnostics';
import { LogError } from '../model/DiagnosticLog';
import { ConversationSection } from '../model/ConversationExport';
import { Attachment } from '../model/Productivity';
import { exportMetadata, stampPng } from '../model/ExportMetadata';
import { t } from '../model/I18n';
import { Attachments, writeBytes } from './Attachments';
import { createEmptyPixel } from './EmptyPixel';
import { Cancellation } from './Cancellation';

const MAX_PIXELS = 24 * 1024 * 1024;
const MAX_BYTES = 20 * 1024 * 1024;
const MAX_BUFFERED_BYTES = 16 * 1024 * 1024;
interface CapturedSection { height: number; path: string; pixel?: image.PixelMap; }
export interface ConversationImage { path: string; width: number; height: number; }
export interface ImageExportJob {
  cancellation: Cancellation;
  onProgress: (completed: number, total: number) => void;
}

function withImageSource<T>(path: string, read: (source: image.ImageSource) => Promise<T>): Promise<T> {
  return withOpenFile(path, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW, (fd) => {
    const source = image.createImageSource(fd);
    return withCleanup(() => read(source), () => source.release());
  });
}

function attachmentRatio(attachment: Attachment): Promise<number> {
  return withImageSource(Attachments.path(attachment), async (source) => {
    const size = (await source.getImageInfo()).size;
    if (size.width <= 0 || size.height <= 0) { throw new Error(t('会话图片尺寸无效，未导出。')); }
    return size.height / size.width;
  });
}

async function drawSection(canvas: drawing.Canvas, section: CapturedSection, top: number, width: number): Promise<void> {
  const rect: common2D.Rect = { left: 0, top: top, right: width, bottom: top + section.height };
  if (section.pixel) {
    const pixel = section.pixel;
    canvas.drawImageRect(pixel, rect);
    section.pixel = undefined;
    await pixel.release();
    return;
  }
  await withImageSource(section.path, async (source) => {
    const pixel = await source.createPixelMap();
    await withCleanup(async () => { canvas.drawImageRect(pixel, rect); }, () => pixel.release());
  });
}

// Keep common exports in memory and bound the extra bitmap memory needed to stitch long exports.
export async function conversationImage(context: common.UIAbilityContext, sections: ConversationSection[],
  capture: (section: ConversationSection) => Promise<image.PixelMap>, background: number = 0xffffffff,
  job?: ImageExportJob): Promise<ConversationImage> {
  const id = util.generateRandomUUID();
  const captures: CapturedSection[] = [];
  let result: image.PixelMap | undefined;
  let complete = false;
  let stage = 'capture';
  let currentSection = -1;
  const output = context.cacheDir + '/conversation-' + id + '.png';
  const totalSteps = sections.length * 2 + 1;
  let completedSteps = 0;
  try {
    job?.cancellation.check();
    job?.onProgress(completedSteps, totalSteps);
    let height = 0;
    let width = 0;
    let bufferedBytes = 0;
    for (const section of sections) {
      job?.cancellation.check();
      currentSection++;
      if (section.kind === 'attachment-image' && section.imageRatio === undefined) {
        section.imageRatio = await attachmentRatio(section.attachment!);
        job?.cancellation.check();
      }
      const pixel = await capture(section);
      let retained = false;
      try {
        job?.cancellation.check();
        const info = await pixel.getImageInfo();
        job?.cancellation.check();
        if (info.size.width <= 0 || info.size.height <= 0 || (width && info.size.width !== width)) {
          throw new Error(t('会话图片尺寸无效，未导出。'));
        }
        width = info.size.width; height += info.size.height;
        if (width * height > MAX_PIXELS) { throw new Error(t('会话过长，无法导出为一张图片；请导出 Markdown。')); }
        const bytes = pixel.getPixelBytesNumber();
        if (bufferedBytes + bytes <= MAX_BUFFERED_BYTES) {
          captures.push({ height: info.size.height, path: '', pixel: pixel });
          bufferedBytes += bytes;
          retained = true;
        } else {
          const path = context.cacheDir + '/conversation-' + id + '-' + captures.length + '.png';
          captures.push({ height: info.size.height, path: path });
          const bytes = await packImage(pixel, 'image/png', 100);
          job?.cancellation.check();
          await writeBytes(path, bytes);
        }
      } catch (error) {
        if (!retained) { await tryCleanup(() => pixel.release()); }
        throw error as Error;
      }
      if (!retained) { await pixel.release(); }
      job?.cancellation.check();
      job?.onProgress(++completedSteps, totalSteps);
    }
    job?.cancellation.check();
    if (!width || !height) { throw new Error(t('会话图片尺寸无效，未导出。')); }
    stage = 'compose';
    result = createEmptyPixel({ editable: true, pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.OPAQUE, size: { width: width, height: height } });
    const canvas = new drawing.Canvas(result);
    canvas.drawColor(255, (background >>> 16) & 255, (background >>> 8) & 255, background & 255);
    let top = 0;
    currentSection = -1;
    for (const section of captures) {
      job?.cancellation.check();
      currentSection++;
      await drawSection(canvas, section, top, width);
      job?.cancellation.check();
      top += section.height;
      job?.onProgress(++completedSteps, totalSteps);
    }
    stage = 'encode';
    job?.cancellation.check();
    const encoded = await packImage(result, 'image/png', 100);
    job?.cancellation.check();
    const bytes = stampPng(new Uint8Array(encoded),
      new util.TextEncoder().encodeInto(JSON.stringify(exportMetadata(id))));
    if (bytes.byteLength > MAX_BYTES) { throw new Error(t('会话图片超过 20 MB，请导出 Markdown。')); }
    await writeBytes(output, bytes.buffer as ArrayBuffer);
    job?.cancellation.check();
    job?.onProgress(++completedSteps, totalSteps);
    job?.cancellation.check();
    complete = true;
    return { path: output, width: width, height: height };
  } catch (error) {
    const failure = error as BusinessError;
    if ((error as LogError).code !== 'CANCELLED') {
      Diagnostics.log('error', 'export', 'image_failed',
        { phase: stage, chunk: currentSection, code: failure.code || 0 }, error as Error);
    }
    throw error as Error;
  } finally {
    const composed = result;
    if (composed) { await tryCleanup(() => composed.release()); }
    for (const section of captures) {
      const pixel = section.pixel;
      if (pixel) { await tryCleanup(() => pixel.release()); }
      if (section.path) { await tryCleanup(() => removeIfPresent(section.path)); }
    }
    if (!complete) { await tryCleanup(() => removeIfPresent(output)); }
  }
}
