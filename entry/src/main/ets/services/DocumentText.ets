import { t } from '../model/I18n';
import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { pdfService } from '@kit.PDFKit';
import { ApiLevel } from '../common/ApiLevel';
import { Cancellation } from './Cancellation';
interface ZipEntry { name: string; method: number; packed: number; size: number; offset: number; }
function xmlText(xml: string): string {
  return xml.replace(/<\/(?:w:p|a:p|row)>/g, '\n').replace(/<[^>]*>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&#(x[0-9a-f]+|[0-9]+);/gi, (_match: string, value: string) => {
    const code = value[0].toLowerCase() === 'x' ? parseInt(value.slice(1), 16) : parseInt(value, 10);
    return code >= 0 && code <= 0x10ffff ? String.fromCodePoint(code) : '';
  }).replace(/&amp;/g, '&');
}
export function zipEntries(bytes: ArrayBuffer): ZipEntry[] {
  const view = new DataView(bytes); let end = bytes.byteLength - 22;
  while (end >= Math.max(0, bytes.byteLength - 65557) && view.getUint32(end, true) !== 0x06054b50) { end--; }
  if (end < 0 || view.getUint32(end, true) !== 0x06054b50) { throw new Error(t("Office 文件不是有效 ZIP 文档。")); }
  const count = view.getUint16(end + 10, true); let offset = view.getUint32(end + 16, true);
  if (view.getUint16(end + 4, true) !== 0 || view.getUint16(end + 6, true) !== 0) { throw new Error(t('不支持分卷 Office 文档。')); }
  const entries: ZipEntry[] = [];
  for (let i = 0; i < count; i++) {
    if (offset + 46 > bytes.byteLength || view.getUint32(offset, true) !== 0x02014b50 || (view.getUint16(offset + 8, true) & 1)) { throw new Error(t("Office 压缩目录无效或文档已加密。")); }
    const nameLength = view.getUint16(offset + 28, true); const length = 46 + nameLength + view.getUint16(offset + 30, true) + view.getUint16(offset + 32, true);
    if (offset + length > bytes.byteLength) { throw new Error(t("Office 文档不完整。")); }
    const entry: ZipEntry = { name: new util.TextDecoder('utf-8', { fatal: true }).decodeToString(new Uint8Array(bytes.slice(offset + 46, offset + 46 + nameLength))),
      method: view.getUint16(offset + 10, true), packed: view.getUint32(offset + 20, true), size: view.getUint32(offset + 24, true), offset: view.getUint32(offset + 42, true) };
    if (/^(word\/document\.xml|ppt\/slides\/slide\d+\.xml|xl\/(sharedStrings\.xml|worksheets\/sheet\d+\.xml))$/.test(entry.name)) {
      entries.push(entry);
    }
    offset += length;
  }
  return entries;
}
async function unzipEntry(bytes: ArrayBuffer, entry: ZipEntry): Promise<string> {
  const view = new DataView(bytes); const offset = entry.offset;
  if (offset + 30 > bytes.byteLength || view.getUint32(offset, true) !== 0x04034b50) { throw new Error(t("Office 压缩项无效。")); }
  const start = offset + 30 + view.getUint16(offset + 26, true) + view.getUint16(offset + 28, true);
  if (start + entry.packed > bytes.byteLength) { throw new Error(t("Office 压缩项不完整。")); }
  let result = bytes.slice(start, start + entry.packed);
  if (entry.method === 8) {
    const zip = zlib.createZipSync(); const output = new ArrayBuffer(entry.size + 1);
    const stream: zlib.ZStream = { nextIn: result, availableIn: result.byteLength, nextOut: output, availableOut: output.byteLength };
    await zip.inflateInit2(stream, -15);
    try {
      const status = await zip.inflate(stream, zlib.CompressFlushMode.FINISH); const final = await zip.getZStream();
      if (status !== zlib.ReturnStatus.STREAM_END || final.totalOut !== entry.size) { throw new Error(t("Office 解压结果大小不一致。")); }
      result = output.slice(0, entry.size);
    } finally { await zip.inflateEnd(stream); }
  } else if (entry.method !== 0 || result.byteLength !== entry.size) { throw new Error(t("不支持此 Office 压缩方式。")); }
  return new util.TextDecoder('utf-8', { fatal: true }).decodeToString(new Uint8Array(result));
}
export async function officeText(bytes: ArrayBuffer, cancellation: Cancellation = new Cancellation()): Promise<string> {
  const entries = zipEntries(bytes).sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true }));
  const shared: string[] = []; const strings = entries.find((item) => item.name === 'xl/sharedStrings.xml');
  if (strings) { const xml = await unzipEntry(bytes, strings); for (const match of xml.match(/<si[\s>][\s\S]*?<\/si>/g) || []) { shared.push(xmlText(match)); } }
  const sections: string[] = [];
  let hasText = false;
  for (const entry of entries.filter((item) => item.name !== 'xl/sharedStrings.xml')) {
    cancellation.check();
    const xml = await unzipEntry(bytes, entry); let text = '';
    if (entry.name.startsWith('xl/')) {
      const cells = /<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g;
      for (let cell = cells.exec(xml); cell; cell = cells.exec(xml)) {
        const attributes = cell[1];
        const body = cell[2];
        if (body === undefined) { continue; }
        const address = /\br="([^"]+)"/.exec(attributes)?.[1] || '?';
        const value = /<v>([\s\S]*?)<\/v>/.exec(body)?.[1] || '';
        const content = /\bt="s"/.test(attributes) ? (value.trim() ? shared[Number(value)] || '' : '') :
          /\bt="inlineStr"/.test(attributes) ? xmlText(body) : xmlText(value);
        if (content.trim()) { hasText = true; }
        text += address + ': ' + content + '\n';
      }
    } else {
      text = xmlText(xml);
      if (text.trim()) { hasText = true; }
    }
    sections.push('[' + entry.name + ']\n' + text);
  }
  if (!hasText) { throw new Error(t("文档没有可提取的文字。")); }
  return sections.join('\n\n');
}
// PDFKit is a separate system module. On HarmonyOS 6.0.0(20) it is not installed at all, so the
// pdfService namespace itself is undefined and no page API can be reached. Probing the namespace
// is the only reliable capability check: presence of the syscap does not mean the module exists.
let pdfModuleChecked = false;
let pdfModuleAvailable = false;

export function pdfTextAvailable(): boolean {
  if (!pdfModuleChecked) {
    pdfModuleChecked = true;
    try { pdfModuleAvailable = pdfService.PdfDocument !== undefined; } catch (_) { pdfModuleAvailable = false; }
  }
  return pdfModuleAvailable;
}

// Called before a PDF is read or an attachment is created, so the user sees the system
// requirement instead of an empty text copy or a failed import after the file was accepted.
export function assertPdfTextAvailable(): void {
  if (!pdfTextAvailable()) {
    throw new Error(t('此系统的 PDF 组件未提供文字提取。请把 PDF 页面截图作为图片发送，或改用 Office/文本文件。'));
  }
}

// pdfService.PdfPage.getTextContent() arrives with 6.1.0(23). On a system that has PDFKit but not
// that method, the graphics-object listing (5.0.0(12)) exposes the same text runs through
// TextObject.text, so extraction keeps working instead of returning an empty page.
function pageText(page: pdfService.PdfPage): string {
  if (ApiLevel.pdfTextContent) { return page.getTextContent(); }
  const lines: string[] = [];
  for (const object of page.getGraphicsObjects()) {
    if (object.type !== pdfService.GraphicsObjectType.OBJECT_TEXT) { continue; }
    const text = (object as pdfService.TextObject).text;
    if (typeof text === 'string' && text.trim().length > 0) { lines.push(text); }
  }
  return lines.join('\n');
}

export async function pdfText(path: string, cancellation: Cancellation = new Cancellation(), forceOcr: boolean = false): Promise<string> {
  assertPdfTextAvailable();
  const ocrAvailable = canIUse('SystemCapability.AI.OCR.TextRecognition');
  if (forceOcr && !ocrAvailable) { throw new Error(t('此设备不支持强制 OCR。')); }
  const document = new pdfService.PdfDocument();
  try {
    const result = document.loadDocument(path);
    if (result !== pdfService.ParseResult.PARSE_SUCCESS) {
      throw new Error(t('PDF 打开失败（PDFKit 错误码 {0}）。', [result]));
    }
    const count = document.getPageCount();
    const sections: string[] = [];
    let hasText = false;
    let unavailable = '';
    for (let i = 0; i < count; i++) {
      cancellation.check();
      const page = document.getPage(i);
      try {
        const header = '\n[第 ' + (i + 1) + ' 页]\n';
        let content = forceOcr ? '' : pageText(page);
        if (!content.trim()) {
          if (!ocrAvailable) {
            const message = t('第 {0} 页没有文字层，此设备不支持文字识别。', [i + 1]);
            if (!unavailable) { unavailable = message; }
            sections.push(header + message);
            continue;
          }
          try {
            const ocr = await import('./PdfOcr');
            content = await ocr.recognizePage(page);
          } catch (error) {
            throw new Error(t('第 {0} 页文字识别失败：{1}', [i + 1, (error as Error).message]));
          }
          cancellation.check();
        }
        if (content.trim()) { hasText = true; }
        sections.push(header + content);
      } finally { page.release(); }
    }
    if (!hasText) { throw new Error(unavailable || t('PDF 没有可提取的文字，文字识别也未发现可读内容。')); }
    return sections.join('');
  } finally { document.releaseDocument(); }
}
