import { withCleanup } from './ResourceCleanup';
import { withOpenFile } from './StorageAccess';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import lazy { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { packImage } from './ImageEncoding';
import { util } from '@kit.ArkTS';
import { readBounded, readBoundedFile, writeBytes } from './FileBytes';
import { FeedbackAttachment, FeedbackUpload, redactFeedbackLog } from '../model/Feedback';
import { t } from '../model/I18n';
import { contextualError } from '../model/DetailedError';
import { Diagnostics } from '../model/Diagnostics';
import { formatFeedbackLog } from '../model/RecentDiagnosticLog';
import { recentDiagnosticLogs } from './NativeDiagnosticLog';
import { readAppInformation } from './AppInformation';

// Private copies stay outside workspaces, conversations and their backups. No original log is uploaded.
export class FeedbackFiles {
  private static root: string = '';
  static configure(context: common.Context): void { FeedbackFiles.root = context.filesDir + '/feedback-files'; }
  private static async save(bytes: ArrayBuffer, kind: 'image' | 'log', suffix: string): Promise<FeedbackUpload> {
    if (!FeedbackFiles.root) { throw new Error(t('反馈尚未就绪，请重新打开页面。')); }
    if (!await fs.access(FeedbackFiles.root)) { await fs.mkdir(FeedbackFiles.root); }
    const id = util.generateRandomUUID(); const filename = (kind === 'image' ? 'screenshot-' : 'log-') + id + suffix;
    const path = FeedbackFiles.root + '/' + filename;
    await writeBytes(path, bytes);
    return { localId: id, kind: kind, filename: filename, mimeType: kind === 'image' ? 'image/jpeg' : 'text/plain; charset=utf-8',
      size: bytes.byteLength, path: path, state: 'pending', remoteId: '', beforeIds: [], error: '' };
  }
  static async pickImages(maximum: number): Promise<FeedbackUpload[]> {
    const uris = (await new photoAccessHelper.PhotoViewPicker().select({ MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
      maxSelectNumber: maximum })).photoUris;
    const result: FeedbackUpload[] = [];
    try {
      for (const uri of uris) {
        const input = await withOpenFile(uri, fs.OpenMode.READ_ONLY, (fd) => readBounded(fd, 5 * 1024 * 1024));
        const source = image.createImageSource(input);
        const bytes = await withCleanup(async () => {
          const info = await source.getImageInfo();
          if (info.size.width * info.size.height > 24000000) { throw new Error(t('图片最多 2,400 万像素，请先缩小。')); }
          const pixel = await source.createPixelMap();
          return withCleanup(() => packImage(pixel, 'image/jpeg', 90), () => pixel.release());
        }, () => source.release());
        if (!bytes.byteLength || bytes.byteLength > 5 * 1024 * 1024) { throw new Error(t('每张图片最多 5 MiB，请先缩小。')); }
        result.push(await FeedbackFiles.save(bytes, 'image', '.jpg'));
      }
      return result;
    } catch (error) {
      const failure = contextualError(t('准备反馈图片失败'), 'attachment', error as Error);
      for (const file of result) {
        try { await FeedbackFiles.remove(file.path); }
        catch (cleanupError) {
          const cleanup = contextualError(t('清理本机反馈附件失败'), 'unlink', cleanupError as Error);
          Diagnostics.log('error', 'feedback', 'cleanup_failed', {}, cleanup);
          failure.message += '\n' + cleanup.message;
          failure.reason += '\n' + cleanup.message;
        }
      }
      throw failure;
    }
  }
  static collectLog(): string {
    const info = readAppInformation();
    return formatFeedbackLog(recentDiagnosticLogs(), { versionName: info.versionName, versionCode: info.versionCode });
  }
  static async saveLog(text: string): Promise<FeedbackUpload> {
    if (text.length > 2 * 1024 * 1024) { throw new Error(t('日志最多 2 MiB。')); }
    const bytes = new util.TextEncoder().encodeInto(redactFeedbackLog(text));
    if (bytes.byteLength > 2 * 1024 * 1024) { throw new Error(t('日志最多 2 MiB。')); }
    return FeedbackFiles.save(bytes.buffer as ArrayBuffer, 'log', '.log');
  }
  static async read(file: FeedbackUpload): Promise<ArrayBuffer> {
    FeedbackFiles.requirePath(file.path);
    return readBoundedFile(file.path, (file.kind === 'image' ? 5 : 2) * 1024 * 1024);
  }
  static logText(bytes: ArrayBuffer): string { return new util.TextDecoder('utf-8', { fatal: true }).decodeToString(new Uint8Array(bytes)); }
  static async cache(file: FeedbackAttachment, bytes: ArrayBuffer): Promise<string> {
    if (!await fs.access(FeedbackFiles.root)) { await fs.mkdir(FeedbackFiles.root); }
    const path = FeedbackFiles.root + '/preview-' + file.id + (file.kind === 'image' ? '.webp' : '.log');
    await writeBytes(path, bytes); return path;
  }
  private static requirePath(path: string): void {
    if (!FeedbackFiles.root || !path.startsWith(FeedbackFiles.root + '/') || /[\\/]/.test(path.slice(FeedbackFiles.root.length + 1))) {
      throw new Error(t('反馈附件路径无效，请重新选择。'));
    }
  }
  static async remove(path: string): Promise<void> {
    FeedbackFiles.requirePath(path);
    if (await fs.access(path)) { await fs.unlink(path); }
  }
}
