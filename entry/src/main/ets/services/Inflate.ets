import { withCleanup } from './ResourceCleanup';
import { zlib } from '@kit.BasicServicesKit';
import { t } from '../model/I18n';

// ZIP entries contain raw DEFLATE streams. For gzip, zlib verifies the header and trailer as well.
export async function inflateBytes(data: ArrayBuffer, size: number, format: 'raw' | 'gzip'): Promise<ArrayBuffer> {
  const zip = zlib.createZipSync();
  const output = new ArrayBuffer(Math.max(size, 1));
  const stream: zlib.ZStream = { nextIn: data, availableIn: data.byteLength, nextOut: output, availableOut: output.byteLength };
  await zip.inflateInit2(stream, format === 'gzip' ? 31 : -15);
  return withCleanup(async () => {
    const status = await zip.inflate(stream, zlib.CompressFlushMode.FINISH);
    const result = await zip.getZStream();
    if (status !== zlib.ReturnStatus.STREAM_END || result.totalOut !== size || result.totalIn !== data.byteLength) {
      throw new Error(t('ZIP 文件损坏或使用了不支持的压缩格式。'));
    }
    return size === 0 ? new ArrayBuffer(0) : output;
  }, async () => { await zip.inflateEnd(stream); });
}
