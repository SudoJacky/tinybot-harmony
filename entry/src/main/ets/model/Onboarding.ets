import { AppData, threadMessageCount } from './Conversation';

export const ONBOARDING_STEP_KEY: string = 'onboardingStep';

// Existing chats, drafts and configured services belong to returning users.
export function isOnboardingCandidate(data: AppData): boolean {
  return !data.config.configured && !(data.providerProfiles || []).length && !(data.projects || []).length &&
    data.threads.length <= 1 && data.threads.every(thread => threadMessageCount(thread) === 0 && !thread.draft &&
      !thread.archived && !thread.pinned && !thread.titleEdited && !thread.parentThreadId &&
      !(thread.references || []).length && !(thread.attachments || []).length && !(thread.pendingInputs || []).length);
}

export function isStartupBackupCandidate(data: AppData): boolean {
  return isOnboardingCandidate(data) && !(data.config.userDocument || '').trim() &&
    !(data.productivity?.servers || []).length && !(data.productivity?.memories || []).length;
}
