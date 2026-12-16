// Regenerate the offline PyPI suggestions with Node 18+.
// Source: Hugo van Kemenade's Top PyPI Packages (public project names only).
// https://hugovk.dev/top-pypi-packages/
const fs = require('node:fs');
const path = require('node:path');
const url = 'https://hugovk.dev/top-pypi-packages/top-pypi-packages.min.json';

async function build() {
  const input = process.argv[2];
  const data = input ? JSON.parse(fs.readFileSync(input, 'utf8')) : await fetch(url).then(response => {
    if (!response.ok) throw new Error('PyPI index HTTP ' + response.status);
    return response.json();
  });
  const names = new Set();
  for (const row of data.rows) {
    const name = row.project.toLowerCase().replace(/[-_.]+/g, '-');
    if (/^[a-z0-9](?:[a-z0-9-]{0,158}[a-z0-9])?$/.test(name)) names.add(name);
    if (names.size === 15000) break;
  }
  if (names.size < 10000) throw new Error('Incomplete PyPI name list');
  const target = path.resolve(__dirname, '../../entry/src/main/resources/rawfile/linux-pypi-names.txt');
  fs.writeFileSync(target, [...names].join('\n') + '\n');
  console.log(data.last_update, names.size, 'PyPI names');
}

build().catch(error => { console.error(error); process.exitCode = 1; });
