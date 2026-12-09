import type { CompactionData, ThreadData, MessageData } from './Conversation';
import type { AgentTurn } from './Agent';
import { copyThreadForMetadataSave } from './ConversationCapture';
import { t } from './I18n';
import type { ModelReference } from './ProviderProfiles';
import { TeamHandoff, TeamMember, TeamRun, TeamTask, teamStatus } from './Team';
import { storedContinuations } from './TurnVersions';

export interface TeamHistoryMigration {
  source: ThreadData;
  archives: ThreadData[];
}

interface RunReceipt {
  id: string;
  ownerMessageId?: string;
  sequence?: number;
  members: TeamMember[];
  concurrency: number;
  model: ModelReference;
  revision: number;
  status: string;
  error: string;
  createdAt: number;
  finalTaskId: string;
}

interface TaskReceipt { task: TeamTask; status: string; }

interface AttemptReceipt {
  id: string;
  status: string;
  startedAt: number;
  finishedAt?: number;
  error: string;
  compaction?: CompactionData;
  handoff?: TeamHandoff;
}

export function hasLegacyTeamHistory(thread: ThreadData): boolean {
  return !!thread.teams?.length || storedContinuations(thread).some((path) => !!path.teams?.length);
}

function receipt(value: Object): string {
  return '```json\n' + JSON.stringify(value, null, 2) + '\n```';
}

function addExchange(messages: MessageData[], createId: () => string, label: string, content: string,
  turn?: AgentTurn): void {
  messages.push({ id: createId(), role: 'user', content: label, status: 'complete', error: '' });
  messages.push({ id: createId(), role: 'assistant', content: content, status: 'complete', error: '', steps: turn?.steps });
}

function archiveRun(thread: ThreadData, run: TeamRun, name: string, createId: () => string): ThreadData {
  const messages: MessageData[] = [];
  const history = t('历史团队');
  const runReceipt: RunReceipt = { id: run.id, ownerMessageId: run.ownerMessageId, sequence: run.sequence, members: run.members,
    concurrency: run.concurrency, model: run.model, revision: run.revision, status: run.status,
    error: run.error, createdAt: run.createdAt, finalTaskId: run.finalTaskId };
  addExchange(messages, createId, history + ' · ' + teamStatus(run.status) + '\n\n' + run.goal, receipt(runReceipt));
  const planning = t('团队规划') + (run.planning.compaction ? '\n\n' + receipt(run.planning.compaction) : '');
  addExchange(messages, createId, planning, run.planning.content, run.planning);
  for (const record of run.tasks) {
    const taskReceipt: TaskReceipt = { task: record.task, status: record.status };
    addExchange(messages, createId, record.task.title + ' · ' + teamStatus(record.status), receipt(taskReceipt));
    for (let index = 0; index < record.attempts.length; index++) {
      const attempt = record.attempts[index];
      const attemptReceipt: AttemptReceipt = { id: attempt.id, status: attempt.status, startedAt: attempt.startedAt,
        finishedAt: attempt.finishedAt, error: attempt.error, compaction: attempt.turn.compaction, handoff: attempt.handoff };
      addExchange(messages, createId, record.task.title + ' · ' + (index + 1) + ' · ' + teamStatus(attempt.status),
        receipt(attemptReceipt));
      addExchange(messages, createId, t('执行记录'), attempt.turn.content, attempt.turn);
    }
  }
  return { id: createId(), title: history + ' · ' + run.goal.trim().slice(0, 60), titleEdited: true, archived: true,
    updatedAt: Number.isFinite(run.createdAt) ? run.createdAt : thread.updatedAt, messages: messages,
    projectId: thread.projectId, parentThreadId: thread.id, parentMessageId: run.ownerMessageId,
    modelRef: run.model, subagent: { rootId: thread.subagent?.rootId ?? thread.id, mode: 'history', name: name } };
}

// Read the original history until the repository commits both these records and the source update.
export function migrateTeamHistory(thread: ThreadData, childNames: string[], createId: () => string): TeamHistoryMigration | undefined {
  const paths = storedContinuations(thread);
  if (!paths.some((path) => !!path.teams?.length)) { return undefined; }
  const source = copyThreadForMetadataSave(thread);
  if (paths.slice(1).some((path) => !!path.teams?.length)) {
    source.messages = JSON.parse(JSON.stringify(thread.messages)) as MessageData[];
  }
  const archives: ThreadData[] = [];
  const used = new Set(childNames);
  let sequence = 0;
  for (const path of paths) {
    for (const run of path.teams || []) {
      let name: string;
      do { name = 'history-' + ++sequence; } while (used.has(name));
      archives.push(archiveRun(thread, run, name, createId));
    }
  }
  source.teams = undefined;
  if (source.messages !== thread.messages) {
    for (const path of storedContinuations(source).slice(1)) { path.teams = undefined; }
  }
  source.subagentIds = (thread.subagentIds || []).concat(archives.map((archive) => archive.id));
  return { source: source, archives: archives };
}
