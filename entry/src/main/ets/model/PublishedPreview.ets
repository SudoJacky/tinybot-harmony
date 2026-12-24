import { AgentStep, PreviewScreenshot, ToolExecution, toolReceipts } from './Agent';
import { BrowserStartPreview } from './BrowserAddress';
import { MessageData } from './Conversation';
import { parseUiSurface, uiParts } from './InteractiveUi';
import { parseWebUi } from './WebUi';
import { PreviewReceipt, readPreviewReceipt, referencePreviewId } from './PreviewReferences';
import { answerReferenceParts, AnswerReferenceParser } from './AnswerReferences';
import { PublishedPanel, publishedPanels } from './PublishedPanel';

function previewReceipt(tool: ToolExecution): PreviewReceipt | undefined {
  const receipt = readPreviewReceipt(tool);
  if (receipt && (typeof receipt.path !== 'string' || !receipt.path || typeof receipt.title !== 'string')) {
    throw new Error('Published preview receipt is missing its path or title');
  }
  return receipt;
}
export interface PreviewMessage { id: string; steps: AgentStep[]; }
export interface PublishedPreview {
  id: string;
  path: string;
  version?: string;
  title: string;
  content: string;
  step: number;
  surfaceOffset: number;
  superseded: boolean;
  screenshot?: PreviewScreenshot;
}
export interface PublishedAnswerPart { kind: string; content: string; key: string; preview?: PublishedPreview; panel?: PublishedPanel; }

export interface PublishedPreviewSource { text: string; language: string; }

export function publishedPreviewSource(preview: PublishedPreview): PublishedPreviewSource {
  const language = preview.path.slice(preview.path.lastIndexOf('.') + 1).toLowerCase();
  // Legacy publications saved JSONL directly inside the UI fence.
  if (language === 'jsonl') {
    const part = uiParts(preview.content, false).find(item => item.kind === 'ui');
    if (!part?.closed) { throw new Error('Published JSONL source is missing'); }
    return { text: part.content.slice(0, -1), language: 'json' };
  }
  const node = parseUiSurface(preview.content, '0').nodes.find(item => item.kind === 'web');
  if (!node?.data) { throw new Error('Published web source is missing'); }
  const spec = parseWebUi(node.data);
  return { text: language === 'js' ? spec.js : spec.html, language: language };
}

export function publishedAnswerParts(messageId: string, steps: AgentStep[], index: number, status: string, latest: string[],
  parser?: AnswerReferenceParser): PublishedAnswerPart[] {
  const step = steps[index];
  const final = status === 'complete' && index === steps.length - 1 && !step.tools.length && !step.uiValidation && !step.continuation;
  const parts = parser ? parser.update(step.content, status === 'generating') : answerReferenceParts(step.content, status === 'generating');
  const panels = final && parts.some((part) => part.kind === 'panel' || part.kind === 'board') ? publishedPanels(steps) : [];
  const referencedPanels = Array.from(new Set<string>(parts.filter((part) => part.kind === 'panel' &&
    panels.some((item) => item.key === part.panelKey && !!item.target.panelId)).map((part) => part.panelKey as string)));
  const previews = new Map<string, PublishedPreview>();
  if (final && parts.some((part) => part.kind === 'preview')) {
    const current = new Set(latest);
    steps.forEach((item, position) => {
      for (const publication of stepPublications(messageId, item, position, current)) {
        if (publication.reference && !previews.has(publication.reference)) { previews.set(publication.reference, publication.card); }
      }
    });
  }
  const shown = new Set<string>();
  return parts.map((part, position): PublishedAnswerPart => {
    const key = index + ':' + position + ':' + part.kind;
    if (part.kind === 'text') { return { kind: 'text', content: part.content, key: key }; }
    if (!final) { return { kind: 'pending', content: '', key: key }; }
    if (part.kind === 'panel' || part.kind === 'board') {
      const target = panels.find((item) => item.key === part.panelKey && (part.kind === 'panel' ? !!item.target.panelId : !!item.target.boardId));
      if (!target) { return { kind: 'error', content: 'Life Panel reference is unavailable: ' + part.panelKey, key: key }; }
      const identity = part.kind + ':' + target.key;
      if (shown.has(identity)) { return { kind: 'pending', content: '', key: key }; }
      shown.add(identity);
      return { kind: 'panel', content: '', key: key, panel: { key: target.key, title: target.title, target: target.target,
        excludedPanelKeys: target.target.boardId ? referencedPanels : undefined } };
    }
    if (part.kind === 'invalid-panel' || part.kind === 'invalid') { return { kind: 'error', content: part.content, key: key }; }
    const preview = previews.get(part.previewId || '');
    if (!preview) { return { kind: 'error', content: 'Preview reference is unavailable: ' + part.previewId, key: key }; }
    return { kind: 'preview', content: '', key: key, preview: preview };
  });
}

// Only successful publications replace an earlier revision. Keep distinct files independent.
export function latestPreviewIds(messages: PreviewMessage[]): string[] {
  const latest = new Map<string, string>();
  for (const message of messages) { collectPreviewIds(message.id, message.steps, latest); }
  return Array.from(latest.values());
}

export function collectPreviewIds(messageId: string, steps: AgentStep[], latest: Map<string, string>): void {
  for (const step of steps) {
    for (const tool of toolReceipts(step.tools)) {
      const receipt = previewReceipt(tool);
      if (receipt) { latest.set(receipt.path, messageId + ':' + tool.call.id); }
    }
  }
}

// The browser launcher needs titles and destinations only. Leave UI parsing to the opened card.
export function recentBrowserPreviews(messages: MessageData[], latestIds: string[]): BrowserStartPreview[] {
  const previews: BrowserStartPreview[] = [];
  if (!latestIds.length) { return previews; }
  const latest = new Set(latestIds);
  for (let i = messages.length - 1; i >= Math.max(0, messages.length - 12); i--) {
    const message = messages[i];
    const steps = message.steps || [];
    for (let j = steps.length - 1; j >= 0; j--) {
      const tools = toolReceipts(steps[j].tools);
      for (let k = tools.length - 1; k >= 0; k--) {
        const tool = tools[k];
        const id = message.id + ':' + tool.call.id;
        if (!latest.has(id) || !tool.previewContent) { continue; }
        const receipt = previewReceipt(tool);
        if (!receipt) { continue; }
        previews.push({ id: id, title: receipt.title, messageId: message.id });
        if (previews.length === 3) { return previews; }
      }
    }
  }
  return previews;
}

export function stepPreviews(messageId: string, step: AgentStep, index: number, latest: string[], includeReferenced: boolean = false): PublishedPreview[] {
  return stepPublications(messageId, step, index, new Set(latest))
    .filter((publication) => includeReferenced || !publication.reference).map((publication) => publication.card);
}

interface StepPublication { reference?: string; card: PublishedPreview; }
function stepPublications(messageId: string, step: AgentStep, index: number, latest: Set<string>): StepPublication[] {
  if (!step.tools.length) { return []; }
  const result: StepPublication[] = [];
  let offset: number | undefined;
  for (const tool of toolReceipts(step.tools)) {
    const receipt = previewReceipt(tool);
    if (!receipt || !tool.previewContent) { continue; }
    if (offset === undefined) { offset = uiParts(step.content, false).filter((part) => part.kind === 'ui').length; }
    const id = messageId + ':' + tool.call.id;
    result.push({ reference: receipt.previewId, card: { id: id, path: receipt.path, version: receipt.version, title: receipt.title,
      content: tool.previewContent, step: index, surfaceOffset: offset, superseded: !latest.has(id), screenshot: tool.previewScreenshot } });
    // Preserve the original keys in stepDisplayContent, including multi-surface JSONL files.
    offset += uiParts(tool.previewContent, false).filter((part) => part.kind === 'ui').length;
  }
  return result;
}

// Presentation only. Model history uses step.content and the compact tool receipt.
export function stepDisplayContent(step: AgentStep): string {
  return [step.content].concat(toolReceipts(step.tools).filter((tool) => tool.status === 'complete' &&
    tool.call.function.name === 'publish_preview' && !!tool.previewContent && !referencePreviewId(tool)).map((tool) => tool.previewContent as string))
    .filter((content) => content.length > 0).join('\n\n');
}
