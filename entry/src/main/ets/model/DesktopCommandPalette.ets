import { ProjectData } from './Project';
import { ThreadSearchMatch } from './SessionManagement';
import { recentThreads } from './ThreadSuggestions';
import { ThreadViewModel } from '../viewmodel/SessionViewModels';

export type DesktopCommand = 'new-chat' | 'standalone' | 'history' | 'files' | 'browser' | 'linux-console' | 'linux-script' | 'detail' |
  'tools' | 'skills' | 'life-panels' | 'settings' | 'help' | 'thread' | 'side-chat' | 'find' | 'focus' | 'model';

export class DesktopCommandItem {
  id: string;
  action: DesktopCommand;
  label: string;
  detail: string;
  messageId: string;
  query: string;
  excerpt: string = '';
  shortcut: string = '';

  constructor(action: DesktopCommand, label: string, detail: string = '', threadId: string = '', messageId: string = '', query: string = '') {
    this.id = threadId || action;
    this.action = action;
    this.label = label;
    this.detail = detail;
    this.messageId = messageId;
    this.query = query;
  }
}

const RESULT_LIMIT: number = 24;

export function desktopCommandResults(commands: DesktopCommandItem[], query: string,
  threads: ThreadViewModel[], projects: ProjectData[], ordinaryLabel: string,
  resolveMatch?: (thread: ThreadViewModel, needle: string) => ThreadSearchMatch | undefined): DesktopCommandItem[] {
  const commandsOnly = query.trimStart().startsWith('>');
  const needle = (commandsOnly ? query.trimStart().slice(1) : query).trim().toLocaleLowerCase();
  const shortcutNeedle = needle.replace(/\s+/g, '');
  const matchingCommands = commands.filter((command) =>
    (command.label + ' ' + command.detail).toLocaleLowerCase().includes(needle) ||
    command.shortcut.toLocaleLowerCase().includes(shortcutNeedle));
  if (commandsOnly) { return matchingCommands; }

  // filteredThreads already matched the text. Rank the lightweight views before asking for any excerpts.
  const slots = RESULT_LIMIT - matchingCommands.length;
  if (needle && slots <= 0) { return matchingCommands.slice(0, RESULT_LIMIT); }
  const titles: ThreadViewModel[] = [];
  const bodies: ThreadViewModel[] = [];
  if (needle) {
    for (const thread of threads) {
      if (thread.displayTitle.toLocaleLowerCase().includes(needle)) {
        titles.push(thread);
        if (titles.length === slots) { break; }
      } else if (bodies.length < slots) { bodies.push(thread); }
    }
  }
  const candidates = needle ? titles.concat(bodies.slice(0, slots - titles.length)) : recentThreads(threads);
  const projectsById = new Map(projects.map((project: ProjectData) => [project.id, project.name]));
  const threadResults = candidates.map((thread, index): DesktopCommandItem => {
    const contentHit = needle.length > 0 && index >= titles.length;
    const match = contentHit ? resolveMatch?.(thread, needle) : undefined;
    const message = !contentHit || resolveMatch !== undefined ? undefined :
      thread.messages.find((item) => item.content.toLocaleLowerCase().includes(needle));
    const project = projectsById.get(thread.projectId || '') || ordinaryLabel;
    const messageId = match?.messageId || message?.id || '';
    const item = new DesktopCommandItem('thread', thread.displayTitle, project, thread.id, messageId, messageId ? needle : '');
    if (match) { item.excerpt = match.excerpt; }
    else if (message) {
      const match = message.content.toLocaleLowerCase().indexOf(needle);
      const start = Math.max(0, match - 24);
      const end = Math.min(message.content.length, match + Math.max(needle.length, 56));
      item.excerpt = (start > 0 ? '…' : '') + message.content.slice(start, end).replace(/\s+/g, ' ').trim() +
        (end < message.content.length ? '…' : '');
    }
    return item;
  });
  return needle ? matchingCommands.concat(threadResults) : threadResults.concat(matchingCommands);
}
