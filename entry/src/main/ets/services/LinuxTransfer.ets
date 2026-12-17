import { util } from '@kit.ArkTS';
import { ToolFailure } from '../model/ToolFailure';
import { linuxTransferPaths } from './LinuxJobConfig';
import { Cancellation } from './Cancellation';
import { copyLinuxBytes, writeLinuxBytes } from './LinuxExchange';
import { StreamingJobWorkspace } from './WorkspaceFiles';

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

// File data follows the project and mount snapshots, outside the small JSON
// control frames. The guest may return lengths, never host destinations.
export class LinuxTransfer {
  inputs: string[];
  outputs: string[];
  guestOutputs: string[];
  private singleInput: boolean;

  constructor(options: LinuxFileOptions) {
    this.inputs = linuxTransferPaths(options.inputPath, options.inputPaths);
    this.outputs = linuxTransferPaths(options.outputPath, options.outputPaths, this.inputs);
    this.singleInput = options.inputPath !== undefined;
    this.guestOutputs = this.outputs.map((path) => options.outputPath === undefined ? 'outputs/' + path : 'output');
  }

  async pack(files: StreamingJobWorkspace, disk: number, offset: number, capacity: number, signal: Cancellation): Promise<number> {
    const start = offset;
    const encoder = new util.TextEncoder();
    let remaining = LIMIT;
    for (const path of this.inputs) {
      signal.check();
      // Use the directory stream's <IBQ> file record. Only the content counts towards the 128 MiB budget.
      const name = encoder.encodeInto(this.singleInput ? 'input' : 'inputs/' + path);
      const header = new ArrayBuffer(13 + name.byteLength);
      const fields = new DataView(header);
      fields.setUint32(0, name.byteLength, true);
      fields.setUint8(4, 1);
      new Uint8Array(header, 13).set(name);
      const maximum = Math.min(remaining, capacity - offset - header.byteLength);
      if (maximum < 0) { throw new ToolFailure('LIMIT_EXCEEDED', 'Linux exchange disk is full.', 'reduce_input'); }
      const size = await files.streamJobInput(path, maximum, signal, async (source, length) => {
        if (length > maximum) { throw new ToolFailure('LIMIT_EXCEEDED', 'Linux input budget exceeded.', 'reduce_input'); }
        fields.setUint32(5, length, true);
        await writeLinuxBytes(disk, header, offset);
        offset += header.byteLength;
        if (typeof source === 'number') { await copyLinuxBytes(source, disk, 0, offset, length, signal); }
        else if (length) { await writeLinuxBytes(disk, source.buffer.slice(source.byteOffset, source.byteOffset + length) as ArrayBuffer, offset); }
      });
      remaining -= size;
      offset += size;
    }
    return offset - start;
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
