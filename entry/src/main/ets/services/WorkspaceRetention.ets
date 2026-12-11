import { fileIo as fs } from '@kit.CoreFileKit';
import { AppData } from '../model/Conversation';
import { PanelSource, validatePanelSource } from '../model/PanelSource';
import { threadWorkspacePath } from '../model/Workspace';
import { withFileMutation } from './FileMutationQueue';
import { ArkDataWorkspace } from './ArkDataWorkspace';
import { Cancellation } from './Cancellation';
export interface WorkspaceOwnership {
  id: string; miniApps: boolean; lifePanels: boolean; lifeBoards: boolean; review: boolean; sources: string[]; manifests: string[];
}
interface SourceOwner { definition?: SourceDefinition; }
interface SourceDefinition { source?: PanelSource; }
// Publications and workspace deletion share one short admission lane. A stale
// cleanup snapshot cannot remove a newly published artifact or its source files.
export function withWorkspaceLifecycle<T>(workspace: string, operation: () => Promise<T>): Promise<T> {
  return withFileMutation('workspace-lifecycle:' + workspace.slice(0, workspace.lastIndexOf('/')), operation);
}
export class WorkspaceRetention {
  static async inventory(root: string, cancellation?: Cancellation): Promise<WorkspaceOwnership[]> {
    cancellation?.check();
    const result: WorkspaceOwnership[] = [];
    if (!await fs.access(root)) { return result; }
    for (const id of await fs.listFile(root)) {
      cancellation?.check();
      const path = threadWorkspacePath(root, id), stat = await fs.lstat(path);
      if (stat.isSymbolicLink()) { throw new Error('Workspace ownership cannot follow symbolic links'); }
      if (!stat.isDirectory()) { continue; }
      const item: WorkspaceOwnership = { id: id, miniApps: false, lifePanels: false, lifeBoards: false, review: false, sources: [], manifests: [] };
      const ark = ArkDataWorkspace.forRoot(path);
      if (ark) {
        for (const record of await ark.paths()) {
          cancellation?.check();
          const kind = record.split('/')[0];
          if (!item.manifests.includes(kind)) { item.manifests.push(kind); }
          if (kind === 'life-boards') { item.lifeBoards = true; }
          else {
            item.lifePanels = true;
            const text = await ark.read(record);
            if (text === undefined) { throw new Error('Managed workspace record disappeared during inventory'); }
            WorkspaceRetention.addSource(item, text);
          }
        }
      }
      for (const kind of ['mini-apps', 'life-panels', 'life-boards', '.tinybot-review']) {
        cancellation?.check();
        if (ark && (kind === 'life-panels' || kind === 'life-boards')) { continue; }
        const directory = path + '/' + kind; if (!await fs.access(directory)) { continue; }
        const info = await fs.lstat(directory);
        if (info.isSymbolicLink() || !info.isDirectory()) { throw new Error('Invalid persistent workspace directory'); }
        const names = await fs.listFile(directory), present = names.length > 0;
        if (kind === 'mini-apps') { item.miniApps = present; }
        else if (kind === 'life-panels') { item.lifePanels = present; }
        else if (kind === 'life-boards') { item.lifeBoards = present; }
        else { item.review = present; }
        if (kind === '.tinybot-review') { continue; }
        for (const panel of names) {
          cancellation?.check();
          const folder = threadWorkspacePath(directory, panel), folderStat = await fs.lstat(folder);
          if (!folderStat.isDirectory() || folderStat.isSymbolicLink()) { throw new Error('Invalid persistent card directory'); }
          const manifest = folder + '/' + (kind === 'mini-apps' ? 'app.json' : kind === 'life-boards' ? 'board.json' : 'panel.json'); if (!await fs.access(manifest)) { continue; }
          const file = await fs.lstat(manifest); if (!file.isFile() || file.isSymbolicLink()) { throw new Error('Invalid persistent card manifest'); }
          if (!item.manifests.includes(kind)) { item.manifests.push(kind); }
          if (kind !== 'life-panels') { continue; }
          WorkspaceRetention.addSource(item, await fs.readText(manifest));
        }
      }
      result.push(item);
    }
    cancellation?.check();
    return result;
  }
  private static addSource(item: WorkspaceOwnership, text: string): void {
    const saved = JSON.parse(text) as SourceOwner, source = saved.definition?.source;
    if (source?.type === 'workspace-json' && source.workspaceId !== undefined) {
      validatePanelSource(source); item.sources.push(source.workspaceId);
    }
  }
  static retained(data: AppData | undefined, inventory: WorkspaceOwnership[], review: boolean = true): Set<string> {
    const ids = new Set<string>((data?.threads || []).filter((thread) => !thread.projectId).map((thread) => thread.id)
      .concat((data?.projects || []).map((project) => project.workspaceId)));
    for (const item of inventory) {
      if (item.miniApps || item.lifePanels || item.lifeBoards || review && item.review) { ids.add(item.id); }
      item.sources.forEach((id: string) => ids.add(id));
    }
    return ids;
  }
}
