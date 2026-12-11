import { t } from './I18n';
import { fileIo as fs } from '@kit.CoreFileKit';
import { threadWorkspacePath } from './Workspace';

export class WorkspaceStore {
  readonly rootDir: string;

  constructor(filesDir: string) {
    this.rootDir = filesDir + '/workspace';
  }

  pathFor(threadId: string): string {
    return threadWorkspacePath(this.rootDir, threadId);
  }

  async ensureThread(threadId: string): Promise<void> {
    // Validate before touching the filesystem, including for restored conversation IDs.
    const path = this.pathFor(threadId);
    await this.ensureDirectory(this.rootDir);
    await this.ensureDirectory(path);
  }

  async requireWorkspace(id: string): Promise<void> {
    const path = this.pathFor(id);
    await this.requireDirectory(this.rootDir);
    await this.requireDirectory(path);
  }

  async prepareWorkspaces(projectIds: string[], threadIds: string[]): Promise<void> {
    if (projectIds.length === 0 && threadIds.length === 0) { return; }
    const projects = projectIds.map((id) => this.pathFor(id));
    const threads = threadIds.map((id) => this.pathFor(id));
    // Project directories can hold shared work and must already exist.
    if (projects.length > 0) { await this.requireDirectory(this.rootDir); }
    else { await this.ensureDirectory(this.rootDir); }
    await this.prepareDirectories(projects, (path) => this.requireDirectory(path));
    await this.prepareDirectories(threads, (path) => this.ensureDirectory(path));
  }

  private async prepareDirectories(paths: string[], prepare: (path: string) => Promise<void>): Promise<void> {
    const batchSize = 8;
    for (let start = 0; start < paths.length; start += batchSize) {
      await Promise.all(paths.slice(start, start + batchSize).map(prepare));
    }
  }

  private async requireDirectory(path: string): Promise<void> {
    if (!await fs.access(path)) { throw new Error(t('项目工作区不存在，请从备份恢复。')); }
    const stat = await fs.lstat(path);
    if (!stat.isDirectory() || stat.isSymbolicLink()) { throw new Error(t('工作区路径必须是目录，不能是符号链接。')); }
  }

  private async ensureDirectory(path: string): Promise<void> {
    if (!await fs.access(path)) {
      await fs.mkdir(path);
    }
    const stat = await fs.lstat(path);
    if (!stat.isDirectory() || stat.isSymbolicLink()) {
      throw new Error(t("工作区路径必须是目录，不能是文件或符号链接：") + path);
    }
  }
}
