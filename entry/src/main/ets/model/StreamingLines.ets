// Keep complete lines across append-only updates. The caller can render the
// unfinished line provisionally without committing changes to its parser.
export class StreamingLines {
  private source: string = '';
  private offset: number = 0;

  update(content: string, reset: () => void, line: (value: string) => void): string {
    let scanFrom = this.source.length;
    if (!content.startsWith(this.source)) {
      this.offset = 0;
      scanFrom = 0;
      reset();
    }
    let end = content.indexOf('\n', scanFrom);
    while (end >= 0) {
      line(content.slice(this.offset, end));
      this.offset = end + 1;
      end = content.indexOf('\n', this.offset);
    }
    this.source = content;
    return content.slice(this.offset);
  }
}
