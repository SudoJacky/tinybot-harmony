import { Diagnostics } from '../model/Diagnostics';
import { tryCleanupSync, withCleanup, withCleanupSync } from './ResourceCleanup';
import { useFile } from './StorageAccess';
import { BoardWidgetSize, boardWidgetHeight } from '../model/HomePanel';
import { ChoiceTarget, StoredChoice } from '../model/WidgetChoice';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { writeAllSync } from './FileWrite';
import { formBindingData, formInfo, formProvider } from '@kit.FormKit';

export interface WidgetSelection {
  token: string; boardWorkspace: string; boardId: string; mountId: string; workspaceId: string; panelId: string; preview?: boolean;
}
export interface WidgetContent {
  title: string; lines: string[]; stamp: string; imageName: string; inlineRefresh: boolean; updated: number; notice?: string; targets?: ChoiceTarget[]; openToRefresh?: boolean;
  editor?: boolean;
  choices?: StoredChoice[]; // Cached by the original single-tap widget.
}
export function widgetTargets(content?: WidgetContent): ChoiceTarget[] {
  return content?.targets || (content?.choices || []).map((choice: StoredChoice) => choice.target);
}
export function widgetStatus(content?: WidgetContent): string {
  return content?.notice || (content && content.updated > 0 ? new Date(content.updated).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : '');
}
export interface WidgetInstance { id: string; size: BoardWidgetSize; frameHeight: number; interactive?: boolean; selection?: WidgetSelection; }
interface StoredWidgetInstance { id: string; size?: BoardWidgetSize; frameHeight?: number; interactive?: boolean; wide?: boolean; selection?: WidgetSelection; }
const FILE_EXISTS = 13900015;
const DIRECTORY_NOT_EMPTY = 13900032;
export function formIdValid(id: string): boolean { return /^\d{1,20}$/.test(id); }
// Once an image has been handed to the launcher, a close error cannot undo publication.
export function releaseWidgetFile(file?: fs.File): void {
  if (file) { tryCleanupSync(() => fs.closeSync(file)); }
}

export class BoardWidgetStore {
  readonly root: string;
  constructor(filesDir: string) { this.root = filesDir + '/board-widgets'; }
  private dir(id: string): string {
    if (!formIdValid(id)) { throw new Error('Invalid home widget ID'); }
    return this.root + '/' + id;
  }
  private bindingPath(id: string): string {
    const dir = this.dir(id);
    // Installed widgets keep their original flat binding file.
    return fs.accessSync(dir + '/binding') ? dir + '/binding' : dir + '/state/binding';
  }
  private ensureDirectory(path: string): void {
    try { fs.mkdirSync(path); } catch (error) {
      if ((error as BusinessError).code !== FILE_EXISTS || !fs.statSync(path).isDirectory()) { throw error as Error; }
    }
  }
  private write(path: string, value: Object): void {
    const bytes = new util.TextEncoder().encodeInto(JSON.stringify(value));
    const temp = path + '.' + util.generateRandomUUID();
    const file = fs.openSync(temp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
    try {
      withCleanupSync(() => writeAllSync(file.fd, bytes), () => fs.closeSync(file));
      fs.renameSync(temp, path);
    } catch (error) {
      tryCleanupSync(() => fs.unlinkSync(temp));
      throw error as Error;
    }
  }
  create(id: string, size: BoardWidgetSize, width: number = 0, height: number = 0, interactive: boolean = false): void {
    const dir = this.dir(id);
    if (fs.accessSync(this.bindingPath(id))) { return; }
    this.ensureDirectory(this.root);
    this.ensureDirectory(dir);
    // Renaming a complete directory cannot replace another process's nonempty state directory.
    const staged = dir + '/.init-' + util.generateRandomUUID();
    fs.mkdirSync(staged);
    let published = false;
    try {
      this.write(staged + '/binding', { id: id, size: size, interactive: interactive, frameHeight: boardWidgetHeight(size, width, height) } as WidgetInstance);
      try {
        fs.renameSync(staged, dir + '/state');
        published = true;
      } catch (error) {
        const code = (error as BusinessError).code;
        if ((code !== FILE_EXISTS && code !== DIRECTORY_NOT_EMPTY) || !fs.accessSync(dir + '/state/binding')) { throw error as Error; }
      }
    } finally {
      if (!published) { tryCleanupSync(() => fs.rmdirSync(staged)); }
    }
  }
  ids(): string[] { return fs.accessSync(this.root) ? fs.listFileSync(this.root).filter(formIdValid) : []; }
  async published(id: string): Promise<WidgetInstance> {
    if (!fs.accessSync(this.bindingPath(id))) {
      const running = await formProvider.getPublishedRunningFormInfoById(id);
      if (running.formName !== 'tiny_board_panel' && running.formName !== 'tiny_board_choices') { throw new Error('Unknown board widget'); }
      this.create(id, running.dimension === formInfo.FormDimension.Dimension_4_4 ? '4*4' :
        running.dimension === formInfo.FormDimension.Dimension_2_4 ? '2*4' : '2*2', 0, 0, running.formName === 'tiny_board_choices');
    }
    return this.get(id);
  }
  get(id: string): WidgetInstance {
    const saved = JSON.parse(fs.readTextSync(this.bindingPath(id))) as StoredWidgetInstance;
    // Earlier bindings only distinguished the wide card from the compact square.
    const size = saved.size ?? (saved.wide ? '2*4' : '2*2');
    return { id: saved.id, size: size, interactive: saved.interactive, frameHeight: saved.frameHeight ?? boardWidgetHeight(size), selection: saved.selection };
  }
  bind(id: string, selection: WidgetSelection): void {
    const instance = this.get(id); instance.selection = selection;
    this.write(this.bindingPath(id), instance);
    tryCleanupSync(() => this.prune(id, selection.token));
  }
  async bindAndShow(id: string, selection: WidgetSelection, content: WidgetContent): Promise<void> {
    const previous = this.get(id), dir = this.dir(id);
    // Stage the ready frame before changing the binding so a launcher reload can read it immediately.
    this.write(dir + '/' + selection.token + '.json', content);
    this.write(this.bindingPath(id), { id: id, size: previous.size, frameHeight: previous.frameHeight, interactive: previous.interactive, selection: selection } as WidgetInstance);
    try {
      await this.publish(id, content);
    } catch (error) {
      try {
        if (this.current(id, selection.token)) {
          this.write(this.bindingPath(id), previous);
          tryCleanupSync(() => this.prune(id, previous.selection?.token || ''));
        }
      } catch (rollback) { Diagnostics.log('error', 'widget', 'rollback_failed', undefined, rollback as Error); }
      throw error as Error;
    }
    tryCleanupSync(() => {
      if (this.current(id, selection.token)) { this.prune(id, selection.token); }
    });
  }
  private prune(id: string, keep: string): void {
    const dir = this.dir(id);
    for (const name of fs.listFileSync(dir)) {
      if ((name.endsWith('.jpg') || name.endsWith('.json')) && !name.startsWith(keep + '.')) { fs.unlinkSync(dir + '/' + name); }
    }
  }
  remove(id: string): void {
    const dir = this.dir(id);
    if (!fs.accessSync(dir)) { return; }
    fs.rmdirSync(dir);
  }
  current(id: string, token: string): boolean {
    return fs.accessSync(this.bindingPath(id)) && this.get(id).selection?.token === token;
  }
  cached(id: string, token: string): WidgetContent | undefined {
    const path = this.dir(id) + '/' + token + '.json';
    return fs.accessSync(path) ? JSON.parse(fs.readTextSync(path)) as WidgetContent : undefined;
  }
  imagePath(id: string, name: string): string { return this.dir(id) + '/' + name; }
  discardImage(id: string, name: string): void {
    const path = this.imagePath(id, name);
    if (fs.accessSync(path)) { fs.unlinkSync(path); }
  }
  async writeImage(id: string, token: string, pixel: image.PixelMap): Promise<string> {
    const name = token + '.' + util.generateRandomUUID() + '.jpg';
    const path = this.imagePath(id, name);
    const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
    try {
      await useFile(file, async (fd) => {
        const packer = image.createImagePacker();
        await withCleanup(() => packer.packToFile(pixel, fd, { format: 'image/jpeg', quality: 90 }), () => packer.release());
      });
    } catch (error) {
      tryCleanupSync(() => fs.unlinkSync(path));
      throw error as Error;
    }
    return name;
  }
  async show(id: string, token: string, data: WidgetContent, status: string = ''): Promise<void> {
    if (!this.current(id, token)) { return; }
    await this.publish(id, data, status);
    if (status || !this.current(id, token)) { return; }
    const previous = this.cached(id, token);
    this.write(this.dir(id) + '/' + token + '.json', data);
    const keep = [data.imageName, ...(data.choices || []).map((c: StoredChoice) => c.picture)];
    for (const name of [previous?.imageName || '', ...(previous?.choices || []).map((c: StoredChoice) => c.picture)]) {
      if (name && !keep.includes(name)) {
        tryCleanupSync(() => this.discardImage(id, name));
      }
    }
  }
  async restore(id: string, token: string, data: WidgetContent): Promise<void> {
    if (this.current(id, token)) { await this.publish(id, data); }
  }
  async preview(id: string, previewId: string, content: WidgetContent): Promise<void> {
    if (formIdValid(previewId) && previewId !== id) { await this.publish(id, content, '', previewId); }
  }
  private async publish(id: string, content: WidgetContent, status: string = '', target: string = id): Promise<void> {
    const binding = this.bindingData(id, content, status);
    try { await formProvider.updateForm(target, binding.data); }
    finally { releaseWidgetFile(binding.file); }
  }
  bindingData(id: string, content?: WidgetContent, status: string = ''): WidgetData {
    const files: Record<string, number> = {};
    let file: fs.File | undefined;
    if (content?.imageName) {
      file = fs.openSync(this.imagePath(id, content.imageName), fs.OpenMode.READ_ONLY);
      files[content.imageName] = file.fd;
    }
    try {
      const data = formBindingData.createFormBindingData({ widgetId: id, title: content?.title || '',
        line1: content?.lines[0] || '', line2: content?.lines[1] || '', line3: content?.lines[2] || '',
        picture: content?.imageName || '', targets: widgetTargets(content), openToRefresh: content?.openToRefresh ?? !content?.imageName,
        inlineRefresh: content?.inlineRefresh || false, editor: content?.editor ?? !!content?.imageName,
        choiceError: status, status: status || widgetStatus(content), formImages: files });
      return { data: data, file: file };
    } catch (error) {
      releaseWidgetFile(file);
      throw error as Error;
    }
  }
}
interface WidgetData { data: formBindingData.FormBindingData; file?: fs.File; }
