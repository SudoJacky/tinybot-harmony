const assert = require('node:assert/strict');
const { pathToFileURL } = require('node:url');
const path = require('node:path');
const { chromium } = require('playwright');

async function main() {
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await browser.newPage({ viewport: { width: 450, height: 310 } });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.addInitScript(() => {
      window.inputs = [];
      window.copies = [];
      window.quotes = [];
      window.tinybotConsoleHost = {
        consoleCopy: (...args) => copies.push(args),
        consoleQuote: text => quotes.push(text),
        consoleSize: columns => { window.cols = columns; },
        consoleInput: data => inputs.push(data)
      };
    });
    await page.goto(pathToFileURL(path.resolve(__dirname, '../entry/src/main/resources/rawfile/linux-console/index.html')).href);
    await page.evaluate(() => {
      tinybotTerminal.configure('Terminal', 'zh-CN', 'Latest', true, '查找终端输出');
      tinybotTerminal.setConnected(true);
    });
    await page.waitForFunction(() => window.cols > 6);
    // Use the same binary port and receipt flow as ArkWeb, including soft wraps.
    await page.evaluate(() => new Promise(resolve => {
      const channel = new MessageChannel();
      window.postMessage('tinybot-terminal-output', '*', [channel.port2]);
      channel.port1.onmessage = () => resolve();
      const text = '中文[.*] FOO\r\n' + 'W'.repeat(cols - 2) + 'foOBaR\r\nQ中文[.*]z\r\n' +
        'K'.repeat(cols - 2) + 'a猫b';
      const data = new TextEncoder().encode(text);
      const bytes = new Uint8Array(5 + data.length);
      bytes.set(data, 5);
      channel.port1.postMessage(bytes.buffer);
    }));
    const field = page.locator('#find-text');
    const counter = page.locator('#find-count');
    await page.keyboard.press('Control+f');
    assert.equal(await field.getAttribute('aria-label'), '查找终端输出');
    const [bar, output] = await Promise.all([page.locator('#find').boundingBox(), page.locator('#terminal').boundingBox()]);
    assert.ok(bar.y + bar.height <= output.y, 'search must leave the first matching line visible');
    await field.fill('中文[.*]');
    await page.waitForFunction(() => document.querySelector('#find-count').textContent === '2/2');
    assert.equal(await page.locator('#find-prev').isEnabled(), true);
    await page.evaluate(() => tinybotTerminal.quote());
    await page.keyboard.press('Shift+Enter');
    assert.equal(await counter.textContent(), '1/2');
    await field.fill('foobar');
    await page.keyboard.press('Enter');
    assert.equal(await counter.textContent(), '1/1');
    assert.equal(await page.locator('#find-next').isEnabled(), false);
    await page.keyboard.press('Control+Insert');
    await field.fill('a猫b');
    await page.keyboard.press('Enter');
    assert.equal(await counter.textContent(), '1/1', 'a full-width character wrapping at the last column must stay searchable');
    await page.evaluate(() => tinybotTerminal.quote());
    await page.keyboard.press('Escape');
    assert.equal(await field.isVisible(), false);
    await page.keyboard.press('Control+Shift+c');
    await page.keyboard.press('Control+c');
    const data = await page.evaluate(() => ({ copies, quotes, inputs }));
    assert.deepEqual(data.quotes, ['中文[.*]', 'a猫b']);
    assert.deepEqual(data.copies[0], ['foOBaR', false]);
    assert.equal(data.copies[1][1], true);
    assert.ok(data.copies[1][0].endsWith('a猫b'));
    assert.deepEqual(data.inputs, ['\x03']);
    await page.setViewportSize({ width: 280, height: 196 });
    await page.keyboard.press('Control+f');
    await field.fill('nonexistent');
    await page.keyboard.press('Enter');
    assert.equal(await counter.textContent(), '0/0');
    const close = page.locator('#find-close');
    const rect = await close.boundingBox();
    assert.ok(rect.x + rect.width <= 280 && (await field.boundingBox()).width > 64);
    await close.click();
    assert.equal(await field.isVisible(), false);
    await page.goto(pathToFileURL(path.resolve(__dirname, '../entry/src/main/resources/rawfile/linux-console/transcript.html')).href);
    await page.evaluate(() => {
      transcript.configure('Output', 'en', 'Latest output', 'Find in output', 18);
      transcript.append('\x1b[32m42\x1b[0m\r\n');
      transcript.append('report.csv');
    });
    await page.waitForFunction(() => transcript.text() === '42\nreport.csv');
    await page.evaluate(() => transcript.replace('新的结果'));
    await page.waitForFunction(() => transcript.text() === '新的结果');
    assert.equal(await page.locator('textarea').getAttribute('inputmode'), 'none');
    await page.evaluate(() => transcript.append('\n首行猫[.*]\n' + 'verifying…\n'.repeat(100) + '末行猫[.*]\n'));
    await page.waitForFunction(() => transcript.text().endsWith('末行猫[.*]'));
    assert.equal(await page.locator('#latest').isVisible(), false);
    await page.locator('#terminal').click();
    await page.keyboard.press('Control+f');
    await field.waitFor({ state: 'visible', timeout: 2000 });
    assert.equal(await field.getAttribute('placeholder'), 'Find in output');
    await field.fill('猫[.*]');
    await page.keyboard.press('Enter');
    assert.equal(await counter.textContent(), '2/2');
    await page.keyboard.press('Shift+Enter');
    assert.equal(await counter.textContent(), '1/2');
    const latest = page.getByRole('button', { name: 'Latest output' });
    await latest.waitFor({ state: 'visible' });
    await page.evaluate(() => transcript.append('第三行猫[.*]\n'));
    await page.waitForFunction(() => document.querySelector('#find-count').textContent === '1/3');
    assert.equal(await latest.isVisible(), true, 'streaming must keep the reader on the first match');
    // The keyboard opening below ArkWeb can shrink the output by many rows.
    await page.setViewportSize({ width: 280, height: 506 });
    await page.waitForFunction(() => document.querySelector('.xterm-accessibility-tree')?.textContent.includes('首行猫'), null, { timeout: 3000 });
    await page.setViewportSize({ width: 280, height: 196 });
    await page.waitForFunction(() => {
      const visible = document.querySelector('.xterm-accessibility-tree');
      return visible?.childElementCount <= 6 && visible.textContent.includes('首行猫');
    }, null, { timeout: 3000 });
    assert.equal(await counter.textContent(), '1/3', 'resize must keep the same match selected');
    await latest.click();
    await latest.waitFor({ state: 'hidden' });
    await close.click();
    assert.equal(await field.isVisible(), false);
    await page.evaluate(() => transcript.find());
    assert.equal(await counter.textContent(), '3/3');
    await page.keyboard.press('Escape');
    assert.equal(await field.isVisible(), false);
    assert.equal(await page.evaluate(() => transcript.text().endsWith('第三行猫[.*]')), true);
    assert.deepEqual(errors, []);
    console.log('PASS xterm binary output, CJK soft wraps, quoting, copying, Ctrl+C and live transcript search');
  } finally { await browser.close(); }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
