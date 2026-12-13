import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { Cancellation } from './Cancellation';
import { ZipArchive, ZipEntry } from './ZipArchive';

function xmlText(xml: string): string {
  return xml.replace(/<\/(?:w:p|a:p|row)>/g, '\n').replace(/<[^>]*>/g, '').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&#(x[0-9a-f]+|[0-9]+);/gi, (_match: string, value: string) => {
    const code = value[0].toLowerCase() === 'x' ? parseInt(value.slice(1), 16) : parseInt(value, 10);
    return code >= 0 && code <= 0x10ffff ? String.fromCodePoint(code) : '';
  }).replace(/&amp;/g, '&');
}

// Keep media out of memory. Only XML parts contributing to the extracted text are opened.
export async function officeText(fd: number, cancellation: Cancellation): Promise<string> {
  cancellation.check();
  const zip = await ZipArchive.readDirectory(fd);
  const decoder = new util.TextDecoder('utf-8', { fatal: true });
  const read = async (entry: ZipEntry): Promise<string> => {
    cancellation.check();
    const bytes = await zip.read(entry, entry.size);
    cancellation.check();
    return decoder.decodeToString(new Uint8Array(bytes));
  };
  const shared: string[] = [];
  const strings = zip.entry('xl/sharedStrings.xml');
  if (strings) {
    const xml = await read(strings);
    for (const match of xml.match(/<si[\s>][\s\S]*?<\/si>/g) || []) { shared.push(xmlText(match)); }
  }
  const entries = zip.entries().filter((entry) =>
    /^(word\/document\.xml|ppt\/slides\/slide\d+\.xml|xl\/worksheets\/sheet\d+\.xml)$/.test(entry.name))
    .sort((a, b) => a.name.localeCompare(b.name, undefined, { numeric: true }));
  const sections: string[] = [];
  let hasText = false;
  for (const entry of entries) {
    const xml = await read(entry);
    let text = '';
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
