const fs = require('node:fs');
const path = require('node:path');
const { gzipSync, gunzipSync } = require('node:zlib');

function writeGenerated(file, content) {
  const text = typeof content === 'string';
  const expected = text ? Buffer.from(content.replace(/\r\n/g, '\n')) : content;
  const packed = file.endsWith('.gz');
  const check = process.argv.includes('--check');
  if (fs.existsSync(file)) {
    let actual = fs.readFileSync(file);
    if (packed) {
      // Compare payloads, since different zlib versions can produce different byte streams.
      try { actual = gunzipSync(actual); }
      catch (error) {
        if (check) throw new Error('Invalid gzip asset: ' + file, { cause: error });
        console.warn('Replacing invalid gzip asset: ' + file);
        actual = undefined;
      }
    } else if (text) {
      actual = Buffer.from(actual.toString('utf8').replace(/\r\n/g, '\n'));
    }
    if (actual?.equals(expected)) return;
  }
  if (check) throw new Error('Generated file is missing or stale: ' + path.relative(process.cwd(), file));
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, packed ? gzipSync(expected, { level: 9 }) : expected);
}

module.exports = { writeGenerated };
