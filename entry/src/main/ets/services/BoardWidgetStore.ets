import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { formBindingData, formProvider } from '@kit.FormKit';

export interface WidgetSelection {
  token: string; boardWorkspace: string; boardId: string; mountId: string; workspaceId: string; panelId: string; preview?: boolean;
}
export interface WidgetContent {
  title: string; lines: string[]; stamp: string; imageName: string; inlineRefresh: boolean; updated: number; notice?: string;
}
export interface WidgetInstance { id: string; wide: boolean; selection?: WidgetSelection; }
export function formIdValid(id: string): boolean { return /^\d{1,20}$/.test(id); }
export class BoardWidgetStore {
  readonly root: string;
  constructor(filesDir: string) { this.root = filesDir + '/board-widgets'; }
  private dir(id: string): string {
    if (!formIdValid(id)) { throw new Error('Invalid home widget ID'); }
    return this.root + '/' + id;
  }
  private write(path: string, value: Object): void {
    const temp = path + '.' + util.generateRandomUUID();
    try {
      const file = fs.openSync(temp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY);
      try { fs.writeSync(file.fd, JSON.stringify(value)); } finally { fs.closeSync(file); }
      fs.renameSync(temp, path);
    } finally { if (fs.accessSync(temp)) { fs.unlinkSync(temp); } }
  }
  create(id: string, wide: boolean): void {
    const dir = this.dir(id);
    fs.mkdirSync(dir, true);
    if (!fs.accessSync(dir + '/binding')) { this.write(dir + '/binding', { id: id, wide: wide } as WidgetInstance); }
  }
  ids(): string[] { return fs.accessSync(this.root) ? fs.listFileSync(this.root).filter(formIdValid) : []; }
  get(id: string): WidgetInstance { return JSON.parse(fs.readTextSync(this.dir(id) + '/binding')) as WidgetInstance; }
  bind(id: string, selection: WidgetSelection): void {
    const instance = this.get(id); instance.selection = selection;
    this.write(this.dir(id) + '/binding', instance);
    this.prune(id, selection.token);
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
    return fs.accessSync(this.dir(id) + '/binding') && this.get(id).selection?.token === token;
  }
  cached(id: string, token: string): WidgetContent | undefined {
    const path = this.dir(id) + '/' + token + '.json';
    return fs.accessSync(path) ? JSON.parse(fs.readTextSync(path)) as WidgetContent : undefined;
  }
  imagePath(id: string, name: string): string { return this.dir(id) + '/' + name; }
  async show(id: string, token: string, data: WidgetContent, status: string = ''): Promise<void> {
    if (!this.current(id, token)) { return; }
    const binding = this.bindingData(id, data, status);
    try {
      await formProvider.updateForm(id, binding.data);
      if (this.current(id, token)) {
        const previous = this.cached(id, token);
        if (!status) { this.write(this.dir(id) + '/' + token + '.json', data); }
        if (!status && previous?.imageName && previous.imageName !== data.imageName) {
          const old = this.imagePath(id, previous.imageName);
          if (fs.accessSync(old)) { fs.unlinkSync(old); }
        }
      }
    } finally { if (binding.file) { fs.closeSync(binding.file); } }
  }
  bindingData(id: string, content?: WidgetContent, status: string = ''): WidgetData {
    const files: Record<string, number> = {};
    let file: fs.File | undefined;
    if (content?.imageName) {
      file = fs.openSync(this.imagePath(id, content.imageName), fs.OpenMode.READ_ONLY);
      files[content.imageName] = file.fd;
    }
    const data = formBindingData.createFormBindingData({ widgetId: id, title: content?.title || '',
      line1: content?.lines[0] || '', line2: content?.lines[1] || '', line3: content?.lines[2] || '',
      picture: content?.imageName || '', inlineRefresh: content?.inlineRefresh || false,
      status: status || content?.notice || (content && content.updated > 0 ? new Date(content.updated).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : ''), formImages: files });
    return { data: data, file: file };
  }
}
interface WidgetData { data: formBindingData.FormBindingData; file?: fs.File; }
