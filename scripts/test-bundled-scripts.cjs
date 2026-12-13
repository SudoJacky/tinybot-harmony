// Runs without an SDK. Pin the decoded vendor scripts that need external build tooling.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { gunzipSync } = require('node:zlib');

const raw = path.join(__dirname, '../entry/src/main/resources/rawfile');
function verify(name, expected) {
  const file = path.join(raw, name);
  assert.ok(!fs.existsSync(file), 'Remove unpacked duplicate: ' + name);
  const bytes = gunzipSync(fs.readFileSync(file + '.gz'));
  if (expected) assert.equal(createHash('sha256').update(bytes).digest('hex'), expected, name);
  return bytes;
}

verify('mermaid/mermaid.min.js', '336df803d87a38b70a01e736e666c8f7601d2ce42f5e47c8fafe5d721074b9a3');
verify('interactive-web/three.bundle.js', 'd8fba6ead343d6bbd838cb2b489c3ae1d3e583c056669b98617ea8638ff865c2');
// scripts/charts checks the exact contents against its lockfile. Also verify the host's chunk limit.
const charts = verify('interactive-web/charts.js');
assert.ok(charts.length && charts.toString('utf8').length <= 24 * 128 * 1024);
for (const legacy of ['chartjs.js', 'echarts.js']) {
  assert.ok(!fs.existsSync(path.join(raw, 'interactive-web', legacy)), 'Remove unpacked duplicate: ' + legacy);
}
console.log('PASS offline scripts are readable, within transfer limits and bundled once.');
