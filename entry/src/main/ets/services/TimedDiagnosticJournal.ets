import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { Diagnostics, PerfEvent, PerfSnapshot } from '../model/Diagnostics';
import { AppInformation, readAppInformation } from './AppInformation';

export interface TimedDiagnosticExport {
  schema: number; application: AppInformation; platform: string; capture: PerfSnapshot; interrupted?: boolean;
}
interface JournalEntry { event?: PerfEvent; statistics?: PerfSnapshot; }

// A checkpoint seeds the JSONL file with the bounded collector snapshot. Between checkpoints
// each complete line is recoverable immediately, even if the UI thread never runs again.
export class TimedDiagnosticJournal {
  private path: string;
  private file?: fs.File;
  private appendedBytes: number = 0;
  private encoder: util.TextEncoder = new util.TextEncoder();
  private application: AppInformation;

  constructor(path: string) {
    this.path = path;
    this.application = readAppInformation();
    this.checkpoint();
  }

  private writeLine(file: fs.File, line: string): number {
    const bytes = this.encoder.encodeInto(line + '\n');
    let written = 0;
    while (written < bytes.byteLength) {
      const count = fs.writeSync(file.fd, written === 0 ? bytes.buffer : bytes.buffer.slice(written));
      if (count <= 0) { throw new Error('Diagnostic journal write did not complete.'); }
      written += count;
    }
    return written;
  }

  private checkpoint(): void {
    const header: TimedDiagnosticExport = { schema: 1, application: this.application, platform: 'HarmonyOS', capture: Diagnostics.snapshot() };
    const temporary = this.path + '.tmp';
    const next = fs.openSync(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      this.writeLine(next, JSON.stringify(header));
      this.close();
      fs.renameSync(temporary, this.path);
    } catch (error) {
      fs.closeSync(next);
      throw error as Error;
    }
    this.file = next;
    this.appendedBytes = 0;
  }

  private append(entry: JournalEntry): void {
    if (!this.file) { throw new Error('Diagnostic journal is closed.'); }
    if (this.appendedBytes >= 1024 * 1024) {
      // The current event is already in the collector. Replacing the journal also bounds disk use.
      this.checkpoint();
    } else {
      this.appendedBytes += this.writeLine(this.file, JSON.stringify(entry));
    }
  }

  record(event: PerfEvent): void { this.append({ event: event }); }
  recordStatistics(): void { this.append({ statistics: Diagnostics.snapshot(false) }); }
  close(): void {
    const file = this.file;
    this.file = undefined;
    if (file) { fs.closeSync(file); }
  }

  static async recover(path: string): Promise<TimedDiagnosticExport> {
    const text = await fs.readText(path);
    // Only a newline commits a record. Report malformed complete lines instead of skipping them.
    const lines = text.slice(0, text.lastIndexOf('\n')).split('\n');
    const data = JSON.parse(lines[0]) as TimedDiagnosticExport;
    let capture = data.capture;
    const events = capture.events;
    const logs = capture.logging.records;
    for (let index = 1; index < lines.length; index++) {
      const entry = JSON.parse(lines[index]) as JournalEntry;
      if (entry.statistics) {
        capture = entry.statistics;
      } else if (entry.event) {
        const event = entry.event;
        capture.elapsedMs = Math.max(capture.elapsedMs, event.time + event.duration);
        if (event.log) {
          logs.push(event); capture.logging.counts[event.log.level]++;
        } else { events.push(event); }
      } else { throw new Error('Invalid diagnostic journal entry.'); }
    }
    capture.events = events.slice(-capture.eventCapacity);
    capture.logging.records = logs.slice(-capture.logging.capacity);
    capture.overwritten = data.capture.overwritten + events.length - capture.events.length;
    capture.logging.overwritten = data.capture.logging.overwritten + logs.length - capture.logging.records.length;
    capture.recording = false;
    data.capture = capture;
    data.interrupted = true;
    return data;
  }
}
