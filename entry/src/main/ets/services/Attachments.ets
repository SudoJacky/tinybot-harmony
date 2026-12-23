import { t } from '../model/I18n';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { drawing } from '@kit.ArkGraphics2D';
import { util } from '@kit.ArkTS';
import { Attachment, validateAttachments } from '../model/Productivity';
import { ModelMessage } from '../model/Agent';
import { copyFileBytes, readBounded, writeBytes } from './FileBytes';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { NativeWorkspaceFiles } from './NativeWorkspaceFiles';
import { attachmentContext } from '../model/AttachmentContext';
import { createEmptyPixel } from './EmptyPixel';
import { Cancellation } from './Cancellation';

const IMAGE_CACHE_BYTES = 8 * 1024 * 1024;
const MODEL_IMAGE_BYTES = 4 * 1024 * 1024;

export interface AttachmentSource { uri: string; photo: boolean; }

class EncodedImages {
  private entries: Map<string, string> = new Map();
  private bytes: number = 0;
  get(path: string): string | undefined { return this.entries.get(path); }
  store(path: string, encoded: string): void {
    const weight = encoded.length * 2;
    if (weight > IMAGE_CACHE_BYTES || this.entries.has(path)) { return; }
    for (const oldPath of this.entries.keys()) {
      if (this.bytes + weight <= IMAGE_CACHE_BYTES) { break; }
      this.bytes -= this.entries.get(oldPath)!.length * 2;
      this.entries.delete(oldPath);
    }
    this.entries.set(path, encoded);
    this.bytes += weight;
  }
}

function safeAttachmentName(value: string): string {
  const name = value.replace(/[\\/:*?"<>|\u0000-\u001f\u007f]/g, '_').slice(-200);
  return !name || ['.', '..'].includes(name) || name.startsWith('.tinybot-') ? 'file' : name;
}

function documentMime(name: string): string {
  return /\.pdf$/i.test(name) ? 'application/pdf' : /\.docx$/i.test(name) ?
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document' : /\.xlsx$/i.test(name) ?
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' : /\.pptx$/i.test(name) ?
    'application/vnd.openxmlformats-officedocument.presentationml.presentation' : 'application/octet-stream';
}

export class Attachments {
  private static root: string = '';
  private static filesDir: string = '';
  // The runtime shares one cancellation signal across all model steps and retries.
  private static encodedByRun: WeakMap<Cancellation, EncodedImages> = new WeakMap();
  static configure(filesDir: string): void { Attachments.filesDir = filesDir; Attachments.root = filesDir + '/attachments'; }
  static path(item: Attachment): string {
    validateAttachments([item]);
    return item.original && item.workspaceId ? new WorkspaceStore(Attachments.filesDir).pathFor(item.workspaceId) + '/' + item.path :
      Attachments.root + '/' + item.path;
  }
  static async inWorkspace(items: Attachment[], workspaceId: string): Promise<Attachment[]> {
    validateAttachments(items);
    const workspace = new WorkspaceStore(Attachments.filesDir);
    const files = new NativeWorkspaceFiles(workspace.pathFor(workspaceId));
    const result: Attachment[] = [];
    for (const item of items) {
      if (!item.original || item.workspaceId === workspaceId) { result.push(item); continue; }
      // Forks retain the same relative path. Existing copies must still match the original bytes.
      await files.importFile(Attachments.path(item), item.path, true);
      result.push({ id: item.id, name: item.name, mime: item.mime, size: item.size, path: item.path, original: true, workspaceId: workspaceId });
    }
    return result;
  }
  static async savePreview(pixel: image.PixelMap, name: string = 'Preview screenshot.jpg'): Promise<Attachment> {
    return Attachments.saveImage(pixel, name);
  }
  static async saveInspection(bytes: Uint8Array, name: string): Promise<Attachment> {
    return Attachments.saveJpeg(await Attachments.encodeInspection(bytes), name);
  }
  private static async encodeInspection(bytes: Uint8Array): Promise<ArrayBuffer> {
    const source = image.createImageSource(bytes.buffer as ArrayBuffer);
    try {
      const info = await source.getImageInfo();
      if (info.size.width * info.size.height > 80000000) { throw new Error(t("图片像素过大，请先缩小。")); }
      const scale = Math.min(1, 1600 / Math.max(info.size.width, info.size.height));
      const pixel = await source.createPixelMap({ desiredSize: {
        width: Math.max(1, Math.round(info.size.width * scale)), height: Math.max(1, Math.round(info.size.height * scale)) } });
      try { return await Attachments.encodeImage(pixel); }
      finally { await pixel.release(); }
    } finally { await source.release(); }
  }
  static async saveImportedFile(bytes: ArrayBuffer, fileName: string, photo: boolean): Promise<Attachment | undefined> {
    const name = safeAttachmentName(fileName);
    if (photo) {
      // Unsupported image data is recoverable. Storage errors must reach the transaction.
      let jpeg: ArrayBuffer;
      try { jpeg = await Attachments.encodeInspection(new Uint8Array(bytes)); }
      catch (_) { return undefined; }
      return Attachments.saveJpeg(jpeg, name);
    }
    if (!Attachments.root) { throw new Error(t('附件存储尚未就绪。')); }
    const id = util.generateRandomUUID();
    const item: Attachment = { id: id, name: name, mime: documentMime(name), path: 'attachments/' + id + '/' + name,
      size: bytes.byteLength, original: true };
    const directory = Attachments.root + '/attachments/' + id;
    await fs.mkdir(directory, true);
    try { await writeBytes(Attachments.path(item), bytes); }
    catch (error) { await fs.rmdir(directory); throw error as Error; }
    return item;
  }
  static async discardImportedFile(item: Attachment): Promise<void> {
    const path = Attachments.path(item);
    if (item.original) { await fs.rmdir(path.slice(0, path.lastIndexOf('/'))); }
    else { await fs.unlink(path); }
  }
  static saveBrowserAnnotation(pixel: image.PixelMap): Promise<Attachment> {
    return Attachments.saveImage(pixel, t('网页批注.jpg'));
  }
  static saveBrowserScreenshot(pixel: image.PixelMap): Promise<Attachment> {
    return Attachments.saveImage(pixel, t('网页截图.jpg'));
  }
  static async saveDrawing(pixel: image.PixelMap): Promise<Attachment> {
    const info = await pixel.getImageInfo();
    const scale = Math.min(1, 1600 / Math.max(info.size.width, info.size.height));
    if (scale < 1) { await pixel.scale(scale, scale); }
    const opaque = createEmptyPixel({ editable: true, pixelFormat: image.PixelMapFormat.RGBA_8888,
      alphaType: image.AlphaType.OPAQUE, size: {
        width: Math.max(1, Math.round(info.size.width * scale)), height: Math.max(1, Math.round(info.size.height * scale)) } });
    try {
      // Pen Kit exports transparent ink; JPEG needs a solid background to keep black strokes visible.
      const canvas = new drawing.Canvas(opaque);
      canvas.drawColor(255, 255, 255, 255); canvas.drawImage(pixel, 0, 0);
      return await Attachments.saveImage(opaque, t('手绘示意.jpg'));
    } finally { await opaque.release(); }
  }
  private static async saveImage(pixel: image.PixelMap, name: string): Promise<Attachment> {
    return Attachments.saveJpeg(await Attachments.encodeImage(pixel), name);
  }
  private static async encodeImage(pixel: image.PixelMap): Promise<ArrayBuffer> {
    const info = await pixel.getImageInfo();
    const scale = Math.min(1, 1600 / Math.max(info.size.width, info.size.height));
    if (scale < 1) { await pixel.scale(scale, scale); }
    const packer = image.createImagePacker();
    let bytes: ArrayBuffer;
    try { bytes = await packer.packing(pixel, { format: 'image/jpeg', quality: 85 }); }
    finally { await packer.release(); }
    if (bytes.byteLength > 4 * 1024 * 1024) { throw new Error(t('压缩后图片仍超过 4 MB。')); }
    return bytes;
  }
  private static async saveJpeg(bytes: ArrayBuffer, name: string): Promise<Attachment> {
    if (!Attachments.root) { throw new Error(t('附件存储尚未就绪。')); }
    if (!await fs.access(Attachments.root)) { await fs.mkdir(Attachments.root); }
    const id = util.generateRandomUUID();
    const item: Attachment = { id: id, name: name, mime: 'image/jpeg', path: id + '.jpg', size: bytes.byteLength };
    const path = Attachments.path(item);
    try { await writeBytes(path, bytes); }
    catch (error) { if (await fs.access(path)) { await fs.unlink(path); } throw error as Error; }
    return item;
  }
  // A batch belongs to the importer until every item is ready for the draft.
  static async importBatch(files: AttachmentSource[], isCurrent: () => boolean): Promise<Attachment[]> {
    const items: Attachment[] = [];
    try {
      for (const file of files) {
        if (!isCurrent()) { throw new Error(t('对话已切换，请在当前对话重新添加附件。')); }
        items.push(await Attachments.import(file.uri, file.photo));
      }
      if (!isCurrent()) { throw new Error(t('对话已切换，请在当前对话重新添加附件。')); }
      return items;
    } catch (error) {
      for (const item of items) { await Attachments.discardImportedFile(item); }
      throw error as Error;
    }
  }
  static async import(uri: string, photo: boolean): Promise<Attachment> {
    if (!Attachments.root) { throw new Error(t("附件存储尚未就绪。")); }
    if (!await fs.access(Attachments.root)) { await fs.mkdir(Attachments.root); }
    const id = util.generateRandomUUID();
    let name = uri.slice(uri.lastIndexOf('/') + 1).split('?')[0];
    try { name = decodeURIComponent(name); } catch (_) { /* Keep literal URI name. */ }
    name = safeAttachmentName(name);
    if (!photo) {
      const relative = 'attachments/' + id + '/' + name;
      const directory = Attachments.root + '/attachments/' + id;
      await fs.mkdir(directory, true);
      try {
        const size = await copyFileBytes(uri, Attachments.root + '/' + relative);
        return { id: id, name: name, mime: documentMime(name), path: relative, size: size, original: true };
      } catch (error) { await fs.rmdir(directory); throw error as Error; }
    }
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const stat = await fs.stat(file.fd);
      if (!stat.isFile()) { throw new Error(t('请选择普通文件。')); }
      if (stat.size > 20 * 1024 * 1024) { throw new Error(t('图片最多 20 MB。')); }
      let bytes: ArrayBuffer;
      const source = image.createImageSource(file.fd);
      try {
        const info = await source.getImageInfo();
        if (info.size.width * info.size.height > 80000000) { throw new Error(t("图片像素过大，请先缩小。")); }
        const scale = Math.min(1, 1600 / Math.max(info.size.width, info.size.height));
        const pixel = await source.createPixelMap({ desiredSize: {
          width: Math.max(1, Math.round(info.size.width * scale)), height: Math.max(1, Math.round(info.size.height * scale)) } });
        const packer = image.createImagePacker();
        try { bytes = await packer.packing(pixel, { format: 'image/jpeg', quality: 85 }); }
        finally { await packer.release(); await pixel.release(); }
      } finally { await source.release(); }
      if (bytes.byteLength > 4 * 1024 * 1024) { throw new Error(t("压缩后图片仍超过 4 MB。")); }
      const item: Attachment = { id: id, name: name,
        mime: 'image/jpeg', path: id + '.jpg', size: bytes.byteLength };
      await writeBytes(Attachments.path(item), bytes); return item;
    } finally { await fs.close(file); }
  }
  static async hydrate(messages: ModelMessage[], cancellation?: Cancellation): Promise<ModelMessage[]> {
    cancellation?.check();
    let cache: EncodedImages | undefined;
    if (cancellation) {
      cache = Attachments.encodedByRun.get(cancellation);
      if (!cache) {
        cache = new EncodedImages();
        Attachments.encodedByRun.set(cancellation, cache);
      }
    }
    const result: ModelMessage[] = [];
    for (const original of messages) {
      cancellation?.check();
      const message = JSON.parse(JSON.stringify(original)) as ModelMessage;
      message.images = [];
      for (const item of message.attachments || []) {
        cancellation?.check();
        if (item.original || item.mime === 'text/plain' || item.browserAnnotation) { message.content += attachmentContext(item); }
        if (!item.original && item.mime === 'image/jpeg') {
          const path = Attachments.path(item);
          let encoded = cache?.get(path);
          if (encoded === undefined) {
            const file = await fs.open(path, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
            try {
              const bytes = await readBounded(file.fd, MODEL_IMAGE_BYTES, cancellation);
              encoded = 'data:image/jpeg;base64,' + new util.Base64Helper().encodeToStringSync(new Uint8Array(bytes));
              cancellation?.check();
              cache?.store(path, encoded);
            } finally { await fs.close(file); }
          }
          message.images.push(encoded);
        }
      }
      result.push(message);
    }
    cancellation?.check();
    return result;
  }
}

export { readBounded, writeBytes } from './FileBytes';
