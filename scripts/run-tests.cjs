// Every standalone test must declare its prerequisites.
const fs = require('node:fs'), path = require('node:path');
const { spawn } = require('node:child_process');
const { availableParallelism, tmpdir } = require('node:os');
const root = path.resolve(__dirname, '..');
const suites = {
  source: [
    'test-board-widget.cjs',
    'test-builtin-board.cjs',
    'test-bundled-scripts.cjs',
    'test-builtin-widgets.cjs',
    'test-markdown-math.cjs',
    'test-sidebar-navigation.cjs',
    'test-deepseek-import.cjs',
    'test-parallel-sessions.cjs',
    'test-session-history.cjs',
    'test-device-group.cjs',
    'test-answer-speech-native.cjs',
    'test-api20-compat.cjs',
    'test-app-information.cjs',
    'test-appearance.cjs',
    'test-background-generation.cjs',
    'test-bing-search.cjs',
    'test-search-settings.cjs',
    'test-ima.cjs',
    'test-browser-annotation.cjs',
    'test-browser.cjs',
    'test-chat-disclosures.cjs',
    'test-chat-customization.cjs',
    'test-cloud-backup.cjs',
    'test-code-highlight.cjs',
    'test-code-sandbox.cjs',
    'test-office-jobs.cjs',
    'test-config-compatibility.cjs',
    'test-context-alignment.cjs',
    'test-message-speed.cjs',
    'test-service-errors.cjs',
    'test-provider-balance.cjs',
    'test-provider-channels.cjs',
    'test-conversation-export.cjs',
    'test-custom-tools.cjs',
    'test-linux-console.cjs',
    'test-linux-runtime.cjs',
    'test-linux-panel.cjs',
    'test-linux-workbench.cjs',
    'test-linux-package-browser.cjs',
    'test-feedback.cjs',
    'test-file-attachments.cjs',
    'test-gemini.cjs',
    'test-model-metadata.cjs',
    'test-harness-features.cjs',
    'test-hosted-privacy.cjs',
    'test-huawei-account.cjs',
    'test-interactive-ui.cjs',
    'test-liquid-toggle.cjs',
    'test-mcp-config.cjs',
    'test-memory.cjs',
    'test-mail.cjs',
    'test-panel-presentation.cjs',
    'test-panel-grid.cjs',
    'test-model-dependencies.cjs',
    'test-orchestration.cjs',
    'test-prefix-cache.cjs',
    'test-preview-publication.cjs',
    'test-preview-browser.cjs',
    'test-preview-screenshot.cjs',
    'test-productivity-native.cjs',
    'test-request-context.cjs',
    'test-experience-plan.cjs',
    'test-review-invitation.cjs',
    'test-resources.cjs',
    'test-skill-editor.cjs',
    'test-skill-market.cjs',
    'test-speech-native.cjs',
    'test-storage-usage.cjs',
    'test-startup-backup.cjs',
    'test-auto-cloud-backup.cjs',
    'test-system-bars-native.cjs',
    'test-team-board.cjs',
    'test-tool-catalog.cjs',
    'test-tool-responsiveness.cjs',
    'test-tool-outcomes.cjs',
    'test-tool-details.cjs',
    'test-tool-schemas.cjs',
    'test-unified-logging.cjs',
    'test-usage-performance.cjs',
    'test-web-ui-preflight.cjs',
    'test-window-viewport.cjs',
  ],
  debug: [
    'test-composer-dismissal.cjs',
    'test-focus-lifecycle.cjs',
    'test-announcements.cjs',
    'test-browser-panel.cjs',
    'test-context-usage.cjs',
    'test-conversation-share.cjs',
    'test-custom-tools-renderer.cjs',
    'test-developer-diagnostics.cjs',
    'test-drawing-board.cjs',
    'test-help-demo.cjs',
    'test-history-drawer.cjs',
    'test-life-panel-ui.cjs',
    'test-life-panel-rendering.cjs',
    'test-i18n-native.cjs',
    'test-interactive-ui-renderer.cjs',
    'test-launch-actions-renderer.cjs',
    'test-legal-documents.cjs',
    'test-conversation-navigation.cjs',
    'test-message-memory.cjs',
    'test-markdown-performance.cjs',
    'test-render-callbacks.cjs',
    'test-message-actions-renderer.cjs',
    'test-device-group-renderer.cjs',
    'test-message-images-renderer.cjs',
    'test-onboarding.cjs',
    'test-page-transitions.cjs',
    'test-plan-progress.cjs',
    'test-preview-lifecycle.cjs',
    'test-preview-surface.cjs',
    'test-preview-references.cjs',
    'test-project-tree.cjs',
    'test-send-motion.cjs',
    'test-settings-navigation.cjs',
    'test-search-settings-ui.cjs',
    'test-settings-performance.cjs',
    'test-skill-completion.cjs',
    'test-speech-orb.cjs',
    'test-tablet-workbench.cjs',
    'test-thinking-motion.cjs',
    'test-thread-list-renderer.cjs',
    'test-tool-details-renderer.cjs',
    'test-turn-workflow.cjs',
    'test-usage-filter-sheet.cjs',
    'test-voice-composer.cjs',
    'test-workspace-backup-ui.cjs',
  ],
  release: [
    'test-release-models.cjs',
  ],
  browser: [
    'test-bing-search-dom.cjs',
    'test-browser-dom.cjs',
    'test-builtin-widgets-browser.cjs',
    'test-markdown-mermaid.cjs',
    'test-linux-terminal-browser.cjs',
    'test-office-preview-browser.cjs',
    'test-web-ui-browser.cjs',
  ],
};

function selectedTests(suite) {
  if (!Object.hasOwn(suites, suite)) throw Error('Unknown test suite: ' + suite);
  const registered = Object.values(suites).flat();
  if (new Set(registered).size !== registered.length) throw Error('A test is registered more than once');
  const present = fs.readdirSync(__dirname).filter(name => /^test-.*\.cjs$/.test(name));
  const missing = present.filter(name => !registered.includes(name));
  const stale = registered.filter(name => !present.includes(name));
  if (missing.length || stale.length) throw Error('Test manifest mismatch. Unregistered: ' + missing.join(', ') + '; missing files: ' + stale.join(', '));
  const names = suite === 'debug' || suite === 'release' ? suites.source.concat(suites[suite]) : suites[suite];
  return names.map(file => ({ file, args: suite === 'debug' && ['test-feedback.cjs', 'test-file-attachments.cjs', 'test-startup-backup.cjs', 'test-provider-balance.cjs', 'test-auto-cloud-backup.cjs'].includes(file) ? ['--ui'] : [] }));
}

function runTest(test, heading, env, groupedOutput) {
  if (!groupedOutput) console.log(heading);
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [path.join(__dirname, test.file), ...test.args], {
      cwd: root, env, stdio: groupedOutput ? ['ignore', 'pipe', 'pipe'] : 'inherit'
    });
    const output = [];
    if (groupedOutput) {
      child.stdout.on('data', chunk => output.push([process.stdout, chunk]));
      child.stderr.on('data', chunk => output.push([process.stderr, chunk]));
    }
    child.once('error', error => reject(new Error('Could not run ' + test.file, { cause: error })));
    child.once('close', (status, signal) => {
      if (groupedOutput) {
        console.log(heading);
        for (const [stream, chunk] of output) stream.write(chunk);
      }
      if (status === 0) resolve();
      else reject(new Error(test.file + ' failed: ' + (signal || status)));
    });
  });
}

async function runTests(tests, jobs, env) {
  let next = 0, failure;
  async function worker() {
    while (!failure && next < tests.length) {
      const index = next++;
      const test = tests[index];
      const heading = '[' + (index + 1) + '/' + tests.length + '] ' + test.file;
      try { await runTest(test, heading, env, jobs > 1); }
      catch (error) { failure ??= error; }
    }
  }
  await Promise.all(Array.from({ length: Math.min(jobs, tests.length) }, worker));
  if (failure) throw failure;
}

async function main(args) {
  let suite = 'debug', list = false, jobs;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--suite' && args[i + 1]) suite = args[++i];
    else if (args[i] === '--list') list = true;
    else if (args[i] === '--jobs') {
      jobs = Number(args[++i]);
      if (!Number.isSafeInteger(jobs) || jobs < 1) throw Error('--jobs must be a positive integer');
    }
    else throw Error('Unknown or incomplete argument: ' + args[i]);
  }
  const tests = selectedTests(suite);
  if (list) {
    console.log(tests.map(test => test.file + (test.args.length ? ' ' + test.args.join(' ') : '')).join('\n'));
    console.log('Suite ' + suite + ': ' + tests.length + ' tests');
    return;
  }
  const env = { ...process.env };
  // TEST_FILTER belongs to direct invocations of the native adapter test. Windows ignores its case.
  for (const name of Object.keys(env)) {
    if (name.toUpperCase() === 'TEST_FILTER') delete env[name];
  }
  if (suite === 'debug' || suite === 'release') {
    const compiled = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule', suite);
    if (!fs.existsSync(compiled)) throw Error('Build the ' + suite + ' app before running this suite');
  }
  const cache = fs.mkdtempSync(path.join(tmpdir(), 'tinybot-tests-'));
  try {
    env.TINYBOT_TEST_CACHE = cache;
    env.NODE_COMPILE_CACHE ??= path.join(cache, 'node');
    await runTests(tests, jobs ?? (suite === 'browser' ? 1 : Math.min(3, availableParallelism())), env);
  } finally {
    fs.rmSync(cache, { recursive: true, force: true });
  }
  console.log('PASS suite ' + suite + ': ' + tests.length + ' tests');
}

if (require.main === module) {
  main(process.argv.slice(2)).catch(error => { console.error(error); process.exitCode = 1; });
}
module.exports = { selectedTests };
