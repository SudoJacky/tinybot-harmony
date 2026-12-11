import { ToolCall, ToolDefinition, ToolProperty } from '../model/Agent';
import { Attachment } from '../model/Productivity';
import { ToolFailure, parseToolArguments } from '../model/ToolFailure';
import { AgentTools, ToolInvocationContext } from './AgentLoop';
import { Cancellation } from './Cancellation';
import { MAX_IMAGE_BYTES, rasterMime } from './ImageGenerationTools';
import { workspaceRelativePath } from './WorkspaceTools';

interface ImageInspectionArguments { path: string; slide?: number; }
interface ImageInspectionResult { path: string; mime: string; slide?: number; }

export class ImageInspectionTools implements AgentTools {
  private readImage: (path: string, maximum: number, cancellation: Cancellation) => Promise<Uint8Array>;
  private saveInspection: (bytes: Uint8Array, name: string) => Promise<Attachment>;
  private captureSlide?: (path: string, slide: number, cancellation: Cancellation) => Promise<Attachment>;

  constructor(readImage: (path: string, maximum: number, cancellation: Cancellation) => Promise<Uint8Array>,
    saveInspection: (bytes: Uint8Array, name: string) => Promise<Attachment>,
    captureSlide?: (path: string, slide: number, cancellation: Cancellation) => Promise<Attachment>) {
    this.readImage = readImage;
    this.saveInspection = saveInspection;
    this.captureSlide = captureSlide;
  }

  definitions(): ToolDefinition[] {
    const properties: Record<string, ToolProperty> = {
      'path': { type: 'string', description: 'Exact workspace-relative path or conversation photo reference.' }
    };
    if (this.captureSlide) {
      properties['slide'] = { type: 'integer', minimum: 1, description: '1-based slide number for a .pptx file.' };
    }
    return [{ type: 'function', executionMode: 'sequential', promptSnippet: 'Inspect a local image visually',
      function: { name: 'view_image',
        description: 'Show a PNG, JPEG or WebP from this workspace or a known photo attachment to a vision-capable chat model. Use it to inspect an image_gen result before a targeted revision. ' +
          (this.captureSlide ? 'For a workspace .pptx, pass a 1-based slide number to see that page as rendered by Tinybot. Inspect requested or visually important pages before delivering the deck. ' : '') +
          'The text receipt identifies the source; the image is sent separately. Does not change the source.',
        parameters: { type: 'object', properties: properties, required: ['path'], additionalProperties: false } } }];
  }

  async execute(call: ToolCall, cancellation: Cancellation, context?: ToolInvocationContext): Promise<string> {
    cancellation.check();
    const args = parseToolArguments(call.function.arguments) as ImageInspectionArguments;
    if (call.function.name !== 'view_image' || !args || typeof args.path !== 'string' ||
      Object.keys(args).some((key) => key !== 'path' && key !== 'slide')) {
      throw new ToolFailure('INVALID_ARGUMENTS', 'Expected a local image path or a PowerPoint path with a slide number.', 'fix_arguments');
    }
    if (!context) { throw new Error('Image inspection requires a durable tool invocation context'); }
    const path = workspaceRelativePath(args.path, false);
    if (args.slide !== undefined) {
      if (!Number.isSafeInteger(args.slide) || args.slide < 1 || !/\.pptx$/i.test(path)) {
        throw new ToolFailure('INVALID_ARGUMENTS', 'Expected a .pptx path and a positive integer slide number.', 'fix_arguments');
      }
      if (!this.captureSlide) { throw new ToolFailure('TOOL_UNAVAILABLE', 'PowerPoint screenshot inspection is unavailable.', 'open_chat'); }
      const screenshot = await this.captureSlide(path, args.slide, cancellation);
      cancellation.check();
      context.execution.inspectedImage = screenshot;
      const result: ImageInspectionResult = { path: path, mime: screenshot.mime, slide: args.slide };
      return JSON.stringify(result);
    }
    const bytes = await this.readImage(path, MAX_IMAGE_BYTES, cancellation);
    const mime = rasterMime(bytes);
    if (!mime) { throw new ToolFailure('UNSUPPORTED_CONTENT', 'Expected a PNG, JPEG or WebP image.', 'fix_path', { path: path }); }
    cancellation.check();
    context.execution.inspectedImage = await this.saveInspection(bytes, path.slice(path.lastIndexOf('/') + 1).slice(0, 200));
    const result: ImageInspectionResult = { path: path, mime: mime };
    return JSON.stringify(result);
  }
}
