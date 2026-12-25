import { withOpenFile } from './StorageAccess';
import { t } from '../model/I18n';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { MAX_SKILL_TEXT, MAX_SKILL_REFERENCE } from '../model/Skills';

// Read only the URI selected by the user and copy the text into the reviewed draft.
// No persistent external-folder grants or model-supplied filesystem paths are involved.
export async function readSkillImport(uri: string, reference: boolean = false): Promise<string> {
  return withOpenFile(uri, fs.OpenMode.READ_ONLY, async (fd) => {
    const maxChars = reference ? MAX_SKILL_REFERENCE : MAX_SKILL_TEXT;
    const maximum = 3 * maxChars + 3;
    const stat = await fs.stat(fd);
    if (!stat.isFile() || stat.size > maximum) { throw new Error(t('导入文件必须是最多 {0} 字符的文本。', [maxChars])); }
    const bytes = new Uint8Array(maximum + 1);
    let length = 0;
    while (length < bytes.length) {
      const buffer = new ArrayBuffer(bytes.length - length);
      const count = await fs.read(fd, buffer);
      if (count === 0) { break; }
      bytes.set(new Uint8Array(buffer, 0, count), length);
      length += count;
    }
    if (length > maximum) { throw new Error(t('导入文件必须是最多 {0} 字符的文本。', [maxChars])); }
    const text = length === 0 ? '' : new util.TextDecoder('utf-8', { fatal: true }).decodeToString(bytes.slice(0, length));
    if (text.length > maxChars || text.includes('\u0000')) { throw new Error(t('导入文件必须是最多 {0} 字符的文本。', [maxChars])); }
    return text;
  });
}
