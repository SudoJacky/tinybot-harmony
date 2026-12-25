import { unifiedDataChannel, uniformDataStruct, uniformTypeDescriptor } from '@kit.ArkData';
import { Attachment, MAX_MESSAGE_ATTACHMENTS } from '../model/Productivity';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { Attachments, AttachmentSource } from './Attachments';

export const ATTACHMENT_DROP_TYPES: string[] = ['general.file-uri', 'general.file', 'general.image',
  'general.audio', 'general.video', 'general.archive', 'general.source-code', 'general.database'];

export const TEXT_DROP_TYPES: string[] = ['general.plain-text', 'general.text', 'general.hyperlink', 'general.html'];

function belongsTo(type: string, parent: string): boolean {
  return !!type && (type === parent || uniformTypeDescriptor.getTypeDescriptor(type)?.belongsTo(parent) === true);
}

function droppedFile(record: unifiedDataChannel.UnifiedRecord): AttachmentSource | undefined {
  let type: string;
  let uri: string;
  if (record.getTypes().includes('general.file-uri')) {
    const file = record.getEntry('general.file-uri') as uniformDataStruct.FileUri;
    uri = file.oriUri;
    type = file.fileType;
  } else {
    type = record.getType();
    uri = (record as unifiedDataChannel.File).uri;
    if (!uri && belongsTo(type, 'general.image')) { uri = (record as unifiedDataChannel.Image).imageUri; }
    if (!uri && belongsTo(type, 'general.audio')) { uri = (record as unifiedDataChannel.Audio).audioUri; }
    if (!uri && belongsTo(type, 'general.video')) { uri = (record as unifiedDataChannel.Video).videoUri; }
    // Some apps include a separate title or link alongside the local file.
    if (!uri && TEXT_DROP_TYPES.includes(type)) { return undefined; }
  }
  if (typeof uri !== 'string' || !uri.startsWith('file://') || belongsTo(type, 'general.folder')) {
    throw new Error(t('请拖入本地图片或文件，暂不支持链接、文件夹或纯位图。'));
  }
  // Generic file records often omit the image UTD. Keep vector sources editable.
  const path = uri.split(/[?#]/)[0];
  const photo = !/\.svgz?$/i.test(path) && (belongsTo(type, 'general.image') ||
    /\.(jpe?g|png|webp|heic|heif|gif|bmp|avif|tiff?)$/i.test(path));
  return { uri: uri, photo: photo };
}

// Prefer the file representation of a record; alternate representations are not additional attachments.
export function droppedFiles(data: unifiedDataChannel.UnifiedData, maximum: number): AttachmentSource[] {
  const files: AttachmentSource[] = [];
  const seen = new Set<string>();
  for (const record of data.getRecords()) {
    const file = droppedFile(record);
    if (!file || seen.has(file.uri)) { continue; }
    seen.add(file.uri);
    files.push(file);
    if (files.length > maximum) { throw new Error(t('每条消息最多添加 {0} 个附件。', [MAX_MESSAGE_ATTACHMENTS])); }
  }
  if (!files.length) { throw new Error(t('没有收到可添加的附件。')); }
  return files;
}

export async function importDroppedAttachments(data: unifiedDataChannel.UnifiedData, maximum: number,
  isCurrent: () => boolean, commit: (items: Attachment[]) => Promise<void>): Promise<void> {
  const items = await Attachments.importBatch(droppedFiles(data, maximum), isCurrent);
  // A failed save can leave the draft holding these files for Retry Save.
  await commit(items);
}

// Own the native loading lifetime, including late/repeated callbacks and navigation cancellation.
export class AttachmentDrop {
  private key: string = '';
  private rejectLoad?: (error: Error) => void;
  load(event: DragEvent): Promise<unifiedDataChannel.UnifiedData> {
    return new Promise((resolve, reject) => {
      let finished = false;
      const fail = (error: Error): void => {
        if (finished) { return; }
        finished = true; this.key = ''; this.rejectLoad = undefined; reject(error);
      };
      this.rejectLoad = fail;
      try {
        const key = event.startDataLoading({
          progressIndicator: unifiedDataChannel.ProgressIndicator.NONE,
          dataProgressListener: (progress: unifiedDataChannel.ProgressInfo, data: unifiedDataChannel.UnifiedData | null): void => {
            if (finished) { return; }
            if (progress.status === unifiedDataChannel.ListenerStatus.FINISHED && data) {
              finished = true; this.key = ''; this.rejectLoad = undefined; resolve(data);
            } else if (progress.status !== unifiedDataChannel.ListenerStatus.PROCESSING) {
              fail(new Error(t('拖入数据读取失败（{0}）。', [progress.status])));
            }
          }
        });
        if (!finished) { this.key = key; }
      } catch (error) { fail(error as Error); }
    });
  }
  cancel(ui: UIContext): void {
    const key = this.key;
    if (this.rejectLoad) { this.rejectLoad(new Error(t('对话已切换或当前无法添加附件，请重新拖入。'))); }
    if (!key) { return; }
    try { ui.getDragController().cancelDataLoading(key); }
    catch (error) { Diagnostics.log('warn', 'composer', 'attachment_cleanup_failed', undefined, error as Error); }
  }
}
