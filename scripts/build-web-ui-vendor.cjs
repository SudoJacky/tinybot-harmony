// npm pack three@0.186.1 --ignore-scripts --pack-destination .hvigor/web-ui-vendor
// node scripts/build-web-ui-vendor.cjs [path/to/three-0.186.1.tgz] [--check]
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { execFileSync } = require('node:child_process');
const { writeGenerated } = require('./generated.cjs');

const work = path.resolve(__dirname, '../.hvigor/web-ui-vendor');
const output = path.resolve(__dirname, '../entry/src/main/resources/rawfile/interactive-web');
const args = process.argv.slice(2).filter(arg => arg !== '--check');
if (args.length > 1 || args[0]?.startsWith('-')) throw Error('Expected an optional Three.js archive and --check');
const archive = args[0] || path.join(work, 'three-0.186.1.tgz');
const expected = 'blFeqb49wRCSGUGj7gtpfnSGHy2lwDk94RhUmS1c/hTby70kvChbWpkJ4Pm1390LqzzvTmzgXKHPEafJwCb8jA==';
if (createHash('sha512').update(fs.readFileSync(archive)).digest('base64') !== expected) {
  throw Error('Three.js archive integrity mismatch');
}

// Extract only the pinned package. Never run downloaded package scripts.
fs.mkdirSync(work, { recursive: true });
execFileSync('tar', ['-xzf', archive, '-C', work]);
const input = path.join(work, 'entry.js');
const three = path.join(work, 'package/build/three.module.js');
const controls = path.join(work, 'package/examples/jsm/controls/OrbitControls.js');
fs.writeFileSync(input, `import * as THREE from ${JSON.stringify(three)};
import { OrbitControls } from ${JSON.stringify(controls)};
globalThis.THREE = THREE;
globalThis.OrbitControls = OrbitControls;`);

const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const loader = path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader');
const webpack = require(require.resolve('webpack', { paths: [loader] }));
webpack({
  mode: 'production', entry: input, resolve: { alias: { three } },
  output: { path: work, filename: 'three.bundle.js' }
}, (error, stats) => {
  if (error) throw error;
  if (stats.hasErrors()) throw Error(stats.toString({ all: false, errors: true }));
  const emit = (name, source) => writeGenerated(path.join(output, name), fs.readFileSync(path.join(work, source), 'utf8'));
  emit('three.bundle.js.gz', 'three.bundle.js');
  emit('three.bundle.js.LICENSE.txt', 'three.bundle.js.LICENSE.txt');
  emit('THREE-LICENSE.txt', 'package/LICENSE');
  console.log(stats.toString({ all: false, assets: true }));
});
