import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import lazy { photoAccessHelper } from '@kit.MediaLibraryKit';
import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { ImageGenerationConfig, imageService, ProviderProfile } from '../model/ProviderProfiles';
import { Cancellation } from './Cancellation';
import { CredentialStore } from './CredentialStore';
import { readBounded } from './FileBytes';
import { labelGeneratedImage } from './GeneratedImageLabel';
import { MAX_IMAGE_BYTES, rasterMime } from './ImageGenerationTools';
import { NativeImageGenerator } from './NativeImageGenerator';

export interface PresentationImage {
  bytes: Uint8Array;
  mime: string;
}

// Keep the native picker and generator within the Office writer's embedding limit.
const MAX_EMBED_IMAGE_BYTES: number = 12 * 1024 * 1024;

export async function presentationImage(bytes: Uint8Array, cancellation: Cancellation): Promise<PresentationImage> {
  cancellation.check();
  const mime = rasterMime(bytes);
  const source = image.createImageSource(bytes.buffer as ArrayBuffer);
  try {
    const info = await source.getImageInfo();
    if (info.size.width * info.size.height > 80000000) { throw new Error(t('图片像素过大，请先缩小。')); }
    if ((mime === 'image/png' || mime === 'image/jpeg') && bytes.length <= MAX_EMBED_IMAGE_BYTES) {
      return { bytes: bytes, mime: mime };
    }
    const format = mime === 'image/jpeg' ? 'image/jpeg' : 'image/png';
    const scale = Math.min(1, 1600 / Math.max(info.size.width, info.size.height));
    const pixel = await source.createPixelMap({ desiredSize: { width: Math.max(1, Math.round(info.size.width * scale)),
      height: Math.max(1, Math.round(info.size.height * scale)) } });
    const packer = image.createImagePacker();
    try {
      const converted = await packer.packToData(pixel, { format: format, quality: 92 });
      cancellation.check();
      if (converted.byteLength > MAX_EMBED_IMAGE_BYTES) { throw new Error(t('文件超出读取上限。')); }
      return { bytes: new Uint8Array(converted), mime: format };
    } finally { await packer.release(); await pixel.release(); }
  } finally { await source.release(); }
}

export async function pickPresentationImage(cancellation: Cancellation): Promise<PresentationImage | undefined> {
  const selection = await new photoAccessHelper.PhotoViewPicker().select({
    MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1
  });
  cancellation.check();
  if (!selection.photoUris.length) { return undefined; }
  const file = await fs.open(selection.photoUris[0], fs.OpenMode.READ_ONLY);
  try { return await presentationImage(new Uint8Array(await readBounded(file.fd, MAX_IMAGE_BYTES)), cancellation); }
  finally { await fs.close(file); }
}

export async function generatePresentationImage(profiles: ProviderProfile[], config: ImageGenerationConfig | undefined,
  prompt: string, aspect: number, cancellation: Cancellation): Promise<PresentationImage> {
  const service = imageService(profiles, config);
  if (!service || !config) { throw new Error(t('请在设置中配置图片生成模型。')); }
  if (!prompt.trim() || prompt.length > 2000 || !Number.isFinite(aspect) || aspect <= 0) {
    throw new Error(t('请输入有效的背景图片描述。'));
  }
  const provider = new NativeImageGenerator(service, config.modelId, new CredentialStore());
  const ratio = aspect > 1.22 ? '3:2' : aspect < 0.82 ? '2:3' : '1:1';
  const bytes = await provider.generate({ prompt: prompt, aspect_ratio: ratio }, [], cancellation);
  const prepared = await presentationImage(bytes, cancellation);
  const labeled = await labelGeneratedImage(prepared.bytes, prepared.mime, util.generateRandomUUID(), cancellation);
  if (labeled.length > MAX_EMBED_IMAGE_BYTES) { throw new Error(t('文件超出读取上限。')); }
  return { bytes: labeled, mime: prepared.mime };
}
