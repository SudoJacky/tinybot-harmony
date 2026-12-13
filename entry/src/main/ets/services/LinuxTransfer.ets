import { ToolFailure } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';
import { copyLinuxBytes, writeLinuxBytes } from './LinuxExchange';
import { StreamingJobWorkspace } from './WorkspaceFiles';
import { workspaceRelativePath } from './WorkspaceTools';

export const LINUX_FILE_COUNT: number = 24;
const LIMIT: number = 128 * 1024 * 1024;

export interface LinuxFileOptions {
  inputPath?: string;
  outputPath?: string;
  inputPaths?: string[];
  outputPaths?: string[];
}

export interface LinuxFile {
  path: string;
  bytes: number;
}

function paths(single?: string, batch?: string[]): string[] {
  if (single === undefined && batch === undefined) { return []; }
  const list = single !== undefined ? [single] : batch;
  if ((single !== undefined && batch !== undefined) || !Array.isArray(list) || !list.length ||
    list.length > LINUX_FILE_COUNT || list.some((path: string) => typeof path !== 'string' || !path)) {
    throw new ToolFailure('INVALID_ARGUMENTS', 'Use one file path or a list of 1–24 paths per direction.', 'fix_arguments');
  }
  const result = list.map((path: string) => workspaceRelativePath(path, false));
  if (new Set(result).size !== result.length || result.some((path) => result.some((other) => other.startsWith(path + '/')))) {
    throw new ToolFailure('INVALID_ARGUMENTS', 'File paths must be distinct and cannot contain one another.', 'fix_arguments');
  }
  return result;
}

// File data follows the project and mount snapshots, outside the small JSON
// control frames. The guest may return lengths, never host destinations.
export class LinuxTransfer {
  inputs: string[];
  outputs: string[];
  guestOutputs: string[];
  private singleInput: boolean;

  constructor(options: LinuxFileOptions) {
    this.inputs = paths(options.inputPath, options.inputPaths);
    this.outputs = paths(options.outputPath, options.outputPaths);
    this.singleInput = options.inputPath !== undefined;
    this.guestOutputs = this.outputs.map((path) => options.outputPath === undefined ? 'outputs/' + path : 'output');
  }

  async pack(files: StreamingJobWorkspace, disk: number, offset: number, capacity: number, signal: Cancellation): Promise<LinuxFile[]> {
    const manifest: LinuxFile[] = [];
    let remaining = Math.min(LIMIT, capacity - offset);
    for (const path of this.inputs) {
      signal.check();
      const size = await files.streamJobInput(path, remaining, signal, async (source, length) => {
        if (length > remaining) { throw new ToolFailure('LIMIT_EXCEEDED', 'Linux input budget exceeded.', 'reduce_input'); }
        if (typeof source === 'number') { await copyLinuxBytes(source, disk, 0, offset, length, signal); }
        else if (length) { await writeLinuxBytes(disk, source.buffer.slice(source.byteOffset, source.byteOffset + length) as ArrayBuffer, offset); }
      });
      manifest.push({ path: this.singleInput ? 'input' : 'inputs/' + path, bytes: size });
      remaining -= size;
      offset += size;
    }
    return manifest;
  }

  async publish(files: StreamingJobWorkspace, disk: number, offset: number, capacity: number, sizes: number[] | undefined,
    signal: Cancellation, commit: () => Promise<void>): Promise<LinuxFile[]> {
    if (!Array.isArray(sizes) || sizes.length !== this.outputs.length ||
      sizes.some((size: number) => !Number.isSafeInteger(size) || size < 0) ||
      sizes.reduce((sum: number, size: number) => sum + size, 0) > Math.min(LIMIT, capacity - offset)) {
      throw new ToolFailure('INVALID_RESPONSE', 'Invalid Linux output manifest.', 'inspect_result_before_retry');
    }
    const lengths: number[] = sizes;
    const result: LinuxFile[] = [];
    await files.createJobOutputs(this.outputs, signal, async (index, destination) => {
      const bytes = lengths[index];
      await copyLinuxBytes(disk, destination, offset, 0, bytes, signal);
      result.push({ path: this.outputs[index], bytes: bytes });
      offset += bytes;
    }, commit);
    return result;
  }
}
