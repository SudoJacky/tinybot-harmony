import { StreamingLines } from './StreamingLines';

export interface AnswerReferencePart { kind: string; content: string; previewId: string; panelKey?: string; }
interface ReferenceParse { parts: AnswerReferencePart[]; text: string; fence: string; fenceLength: number; }
const PREFIXES: string[] = ['[[tinybot-preview:', '[[tinybot-panel:', '[[tinybot-board:'];

// References occupy a standalone Markdown line; examples inside code/quotes stay text.
export function answerReferenceParts(content: string, streaming: boolean = false): AnswerReferencePart[] {
  if (!content.includes('[[')) { return content.trim() ? [{ kind: 'text', content: content, previewId: '' }] : []; }
  return new AnswerReferenceParser().update(content, streaming);
}

function emptyReferences(): ReferenceParse { return { parts: [], text: '', fence: '', fenceLength: 0 }; }
function flushText(state: ReferenceParse): void {
  if (state.text.trim()) { state.parts.push({ kind: 'text', content: state.text, previewId: '' }); }
  state.text = '';
}
function readReferenceLine(state: ReferenceParse, line: string, newline: string, streaming: boolean): void {
  const delimiter = line.match(/^ {0,3}(`{3,}|~{3,})(.*)$/);
  if (delimiter) {
    if (!state.fence) { state.fence = delimiter[1][0]; state.fenceLength = delimiter[1].length; }
    else if (delimiter[1][0] === state.fence && delimiter[1].length >= state.fenceLength && !delimiter[2].trim()) { state.fence = ''; }
    state.text += line + newline; return;
  }
  const value = line.trim();
  const block = !state.fence && !/^( {4}|\t)/.test(line);
  if (block && PREFIXES.some((prefix) => value.startsWith(prefix))) {
    flushText(state);
    const preview = value.match(/^\[\[tinybot-preview:(pv_[A-Za-z0-9_-]{1,77})\]\]$/);
    const panel = value.match(/^\[\[tinybot-(panel|board):([A-Za-z0-9_-]{1,128})\/([A-Za-z0-9][A-Za-z0-9_-]{0,127})\]\]$/);
    if (preview) { state.parts.push({ kind: 'preview', content: '', previewId: preview[1] }); }
    else if (panel) { state.parts.push({ kind: panel[1], content: '', previewId: '', panelKey: panel[2] + '/' + panel[3] }); }
    else if (!streaming) {
      const isPreview = value.startsWith(PREFIXES[0]);
      state.parts.push({ kind: isPreview ? 'invalid' : 'invalid-panel', content: isPreview ? 'Invalid preview reference' : 'Invalid Life Panel reference', previewId: '' });
    }
    return;
  }
  if (block && streaming && value.length >= 2 && PREFIXES.some((prefix) => prefix.startsWith(value))) { flushText(state); return; }
  state.text += line + newline;
}

export class AnswerReferenceParser {
  private lines: StreamingLines = new StreamingLines();
  private state: ReferenceParse = emptyReferences();
  private streaming: boolean = true;

  update(content: string, streaming: boolean): AnswerReferencePart[] {
    if (this.streaming !== streaming) {
      this.lines = new StreamingLines();
      this.state = emptyReferences();
    }
    this.streaming = streaming;
    const tail = this.lines.update(content, () => { this.state = emptyReferences(); },
      (line) => readReferenceLine(this.state, line, '\n', streaming));
    const result: ReferenceParse = { parts: this.state.parts.slice(), text: this.state.text,
      fence: this.state.fence, fenceLength: this.state.fenceLength };
    readReferenceLine(result, tail, '', streaming);
    flushText(result);
    return result.parts;
  }
}
