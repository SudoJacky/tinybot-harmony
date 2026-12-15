import { linuxActionId, linuxParameters } from './LinuxAction';
import { PanelInputs } from './PanelContract';
import { parseUiJson } from './UiJson';
import { UiDiagnosticError } from './UiRepair';
import { MailReadRequest } from './Mail';
import { imapNumber } from './ImapWire';
import { WebAnnotationTarget } from './WebAnnotation';
// Versioned Web content embedded in a completed native UI surface.
export interface WebUiSpec { version: number; html: string; css: string; js: string; library: string; height: number; autoHeight?: boolean; }
export interface WebUiSnapshot { value: Object | null; revision: string; }
// A native-owned capability. Generated pages never choose a workspace or path.
export interface WebUiStorage {
  load(): Promise<WebUiSnapshot>;
  save(value: Object | null, revision: string): Promise<WebUiSnapshot>;
}
export function webUiPage(path: string, source: string, library: string = 'none'): WebUiSpec {
  if (!/\.(js|html|svg)$/i.test(path)) { throw new Error('Web pages require a .js, .html or .svg file'); }
  const script = /\.js$/i.test(path);
  return parseWebUi(JSON.stringify({ version: 1, html: script ? '' : source, js: script ? source : '',
    css: 'html,body{margin:0;width:100%;min-height:100%;}svg{max-width:100%;}', library: library, height: 600, autoHeight: false }));
}
export function htmlPreviewLibrary(html: string): string {
  return /<meta\s+name=["']tinybot-library["']\s+content=["']charts["']\s*\/?>/i.test(html) ? 'charts' : 'none';
}
export interface WebUiPanelContext { data: Object; title: string; status: string; canRefresh: boolean; canReadMail?: boolean; locale: string; inputs?: PanelInputs; theme?: string; tokens?: Record<string, string>; }
export interface WebUiMessage { type: string; action?: string; id?: number; values?: Record<string, string | number | boolean>; message?: string; height?: number; value?: Object | null; revision?: string; inputs?: PanelInputs; scope?: string; mail?: MailReadRequest; target?: WebAnnotationTarget; }
export function webUiAutoHeight(spec: WebUiSpec): boolean {
  // Previously published SVG/HTML snapshots used this exact wrapper. Keep those compact too.
  return spec.autoHeight ?? (spec.library === 'none' && spec.js === '' &&
    spec.css === 'html,body{margin:0;width:100%;min-height:100%;}svg{display:block;max-width:100%;height:auto;margin:auto;}');
}
function invalidWebField(field: string, expected: string): never {
  throw new UiDiagnosticError('INVALID_FIELD', 'Web UI: ' + field + ' expected ' + expected, { field: 'node.data.' + field });
}
export function parseWebUi(source: string): WebUiSpec {
  const spec = parseUiJson(source, 'node.data') as WebUiSpec;
  if (!spec || typeof spec !== 'object' || Array.isArray(spec)) { throw new UiDiagnosticError('INVALID_FIELD', 'Web UI: node.data expected an object', { field: 'node.data' }); }
  if (Object.keys(spec).some((key) => !['version', 'html', 'css', 'js', 'library', 'height', 'autoHeight'].includes(key))) {
    throw new UiDiagnosticError('INVALID_FIELD', 'Web UI: only version, html, css, js, library, height and autoHeight are allowed', { field: 'node.data' });
  }
  if (spec.version !== 1) { invalidWebField('version', '1'); }
  if (typeof spec.html !== 'string') { invalidWebField('html', 'a string'); }
  if (typeof spec.css !== 'string') { invalidWebField('css', 'a string'); }
  if (typeof spec.js !== 'string') { invalidWebField('js', 'a string'); }
  if (!['none', 'three', 'charts'].includes(spec.library)) { invalidWebField('library', 'none, three or charts'); }
  if (!Number.isFinite(spec.height) || spec.height < 200 || spec.height > 800) { invalidWebField('height', 'a number in 200..800'); }
  if (spec.autoHeight !== undefined && typeof spec.autoHeight !== 'boolean') { invalidWebField('autoHeight', 'a boolean'); }
  return spec;
}
export function parseWebUiMessage(source: string): WebUiMessage {
  const message = JSON.parse(source) as WebUiMessage;
  if (message?.type === 'linuxRun') {
    if (!Number.isSafeInteger(message.id) || (message.id || 0) < 1 || !message.action || !linuxActionId(message.action) ||
      !message.inputs || Object.keys(message).some((key) => !['type', 'id', 'action', 'inputs'].includes(key))) {
      throw new Error('Web UI: invalid Linux tool request');
    }
    linuxParameters(message.inputs);
    return message;
  }
  if (!message || typeof message !== 'object' || Array.isArray(message) || !['ready', 'error', 'save', 'resize', 'snapshotReady', 'browserResult', 'storageLoad', 'storageSave', 'panelRefresh', 'panelMailRead', 'desktopResult', 'annotationTarget'].includes(message.type) ||
    Object.keys(message).some((key) => !['type', 'id', 'values', 'message', 'height', 'value', 'revision', 'inputs', 'scope', 'mail', 'target'].includes(key))) { throw new Error('Web UI: invalid bridge message'); }
  if (message.type === 'annotationTarget') {
    const target = message.target;
    if (!target || target.kind !== 'element' || typeof target.location !== 'string' || !target.location || target.location.length > 1000 ||
      typeof target.excerpt !== 'string' || target.excerpt.length > 1000 ||
      !Number.isFinite(target.x) || target.x < 0 || target.x > 1 || !Number.isFinite(target.y) || target.y < 0 || target.y > 1) {
      throw new Error('Web UI: invalid annotation target');
    }
  } else if (message.target !== undefined) { throw new Error('Web UI: unexpected annotation target'); }
  if (message.type === 'panelMailRead') {
    if (!Number.isSafeInteger(message.id) || (message.id || 0) < 1 || !message.mail || typeof message.mail !== 'object' ||
      Array.isArray(message.mail) || Object.keys(message.mail).some((key) => !['uidValidity', 'uid'].includes(key))) { throw new Error('Web UI: invalid mail read request'); }
    imapNumber(message.mail.uidValidity); imapNumber(message.mail.uid);
  } else if (message.mail !== undefined) { throw new Error('Web UI: mail is only allowed in a mail read request'); }
  if (message.scope !== undefined && (message.scope !== 'placement' || !['storageLoad', 'storageSave'].includes(message.type))) { throw new Error('Web UI: invalid storage scope'); }
  if (message.type === 'storageLoad' || message.type === 'storageSave') {
    if (!Number.isSafeInteger(message.id) || (message.id || 0) < 1 || (message.type === 'storageSave' &&
      (message.value === undefined || typeof message.revision !== 'string' || !message.revision))) { throw new Error('Web UI: invalid storage request'); }
  }
  if (message.type === 'panelRefresh' && (!Number.isSafeInteger(message.id) || (message.id || 0) < 1)) { throw new Error('Web UI: invalid card refresh request'); }
  if (message.inputs !== undefined && (message.type !== 'panelRefresh' || !message.inputs || typeof message.inputs !== 'object' || Array.isArray(message.inputs) || JSON.stringify(message.inputs).length > 8192)) { throw new Error('Invalid card inputs'); }
  if (message.type === 'resize' && (typeof message.height !== 'number' || !Number.isFinite(message.height) || message.height < 0)) {
    throw new Error('Web UI: invalid content height');
  }
  if (message.type === 'save' && (!Number.isSafeInteger(message.id) || (message.id || 0) < 1 || !message.values || typeof message.values !== 'object' || Array.isArray(message.values))) {
    throw new Error('Web UI: invalid state save');
  }
  if (message.type === 'error' && typeof message.message !== 'string') { throw new Error('Web UI: invalid error'); }
  if (message.type === 'browserResult' && (!Number.isSafeInteger(message.id) || (message.id || 0) < 1 ||
    typeof message.message !== 'string')) { throw new Error('Web UI: invalid browser result'); }
  return message;
}
export const WEB_UI_ORIGIN: string = 'https://tinybot-ui.invalid/';
// No generated markup is interpolated into this privileged host document.
export function webUiHost(runtime: string, library: string, browserScript: string = ''): string {
  const config = JSON.stringify({ library: library, browserScript: browserScript }).replace(/</g, '\\u003c');
  return '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<meta http-equiv="Content-Security-Policy" content="default-src &#39;none&#39;; script-src &#39;unsafe-inline&#39;; style-src &#39;unsafe-inline&#39;; img-src data: blob:; font-src data:; frame-src about:; connect-src &#39;none&#39;; base-uri &#39;none&#39;; form-action &#39;none&#39;">' +
    '<style>html,body{margin:0;height:100%;overflow:hidden}iframe{border:0;width:100%;height:100%;display:block}</style></head><body>' +
    '<script id="vendor" type="application/json">' + config + '</script><script>' + runtime.replace(/<\/script/gi, '<\\/script') + '</script></body></html>';
}
