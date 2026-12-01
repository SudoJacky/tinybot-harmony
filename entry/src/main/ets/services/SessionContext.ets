import { MAX_AGENT_STEPS, ModelMessage, ToolDefinition } from '../model/Agent';
import { ModelConfig, ThreadData } from '../model/Conversation';
import { ExtensionSettings, SkillData, explicitSkill, skillCatalog } from '../model/Skills';
import { teamCommand } from '../model/Team';
import { Cancellation } from './Cancellation';
import { ModelSession } from './providers/Provider';
import { DEFAULT_SYSTEM_PROMPT, runtimeInstructions, userDocumentContext } from '../model/SystemPrompt';
import { CONTENT_GUARD_PROMPT } from '../model/ContentGuard';
import { PromptSection, threadEntries } from '../model/ContextProjection';
import { ContextSource, RequestContext } from './RequestContext';

export interface ChatTurnInput { text: string; skill: string; team: boolean; }

export function chatTurnInput(text: string, sideChat: boolean, teamEnabled: boolean, availableSkills?: SkillData[]): ChatTurnInput {
  text = text.trim();
  const command = sideChat ? undefined : teamCommand(text);
  const body = command ?? text;
  const name = sideChat ? '' : explicitSkill(body);
  // An incomplete Skill name in the editor does not change the request catalog.
  const skill = name && availableSkills && !availableSkills.some((item) => item.enabled && item.name === name) ? '' : name;
  return { text: body, skill: skill, team: !sideChat && (command !== undefined || teamEnabled) };
}

export function sessionPromptSections(config: ModelConfig, extensions: ExtensionSettings, selected: string = ''): PromptSection[] {
  return [{ name: 'identity', content: DEFAULT_SYSTEM_PROMPT },
    { name: 'guard', content: CONTENT_GUARD_PROMPT },
    { name: 'runtime', content: runtimeInstructions(MAX_AGENT_STEPS) },
    { name: 'user_preferences', content: userDocumentContext(config.userDocument || '') },
    { name: 'skills', content: skillCatalog(extensions.skills, selected), dynamic: true }];
}

export function sessionContextSource(thread: ThreadData, sections: () => PromptSection[], persist: () => Promise<void>,
  progress: (status: string) => void): ContextSource {
  return { state: thread, entries: () => {
    const boundary = thread.compaction?.firstKeptMessageId;
    if (boundary === undefined) { return threadEntries(thread); }
    const start = thread.messages.findIndex((message) => message.id === boundary);
    if (start < 0 || start % 2 !== 0) { throw new Error('Context checkpoint boundary is missing; original transcript preserved.'); }
    // Keep the entire boundary turn so a step checkpoint can replay its exact user anchor.
    return threadEntries(thread, start);
  }, sections: sections, persist: persist, progress: progress };
}

// The caller owns the thread and commit boundary; this module owns budgeting and compaction policy.
export async function prepareSessionContext(thread: ThreadData, model: ModelSession, cancellation: Cancellation,
  manual: boolean, config: ModelConfig, sections: PromptSection[], tools: ToolDefinition[],
  persist: () => Promise<void>, progress: (status: string) => void): Promise<ModelMessage[]> {
  const context = new RequestContext(sessionContextSource(thread, () => sections, persist, progress), config);
  return (await context.prepare(model, tools, cancellation, [], manual)).messages;
}
