import { abilityDelegatorRegistry } from '@kit.TestKit';
import { application } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { BUILTIN_SKILL_DOCUMENTS } from '../../../main/ets/model/BuiltinSkillCatalog';
import { webOptions } from '../../../main/ets/services/LinuxWeb';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { describe, it, expect } from '@ohos/hypium';
import { LinuxTools } from '../../../main/ets/services/LinuxTools';
import { LinuxJob, linuxRuntime } from '../../../main/ets/services/LinuxRuntime';
import { LinuxSerialEvents } from '../../../main/ets/services/LinuxSerial';
import { LinuxWorkspace, LinuxWorkspaceScope } from '../../../main/ets/services/LinuxWorkspace';
import { Cancellation, RunCancelledError } from '../../../main/ets/services/Cancellation';
import { NativeWorkspaceFiles } from '../../../main/ets/services/NativeWorkspaceFiles';
import { ToolResultError } from '../../../main/ets/model/ToolFailure';
import { WorkspaceStore } from '../../../main/ets/model/WorkspaceStore';

interface Result { exitCode: number; stdout: string; stderr: string; truncated: boolean; }
interface SampleArgs { count: number; }
interface Args { args?: SampleArgs; session?: string; language: string; source: string; inputPath?: string; outputPath?: string; inputPaths?: string[]; outputPaths?: string[]; }

// A separate, explicitly selected run boots a fresh VM with its NIC enabled.
// The normal device suite stays offline. Never bind a LAN port from a test.
function webAppSuite(): void {
  describe('LinuxWebApp', () => {
    it('servesTheBuiltInAppAndReleasesItsPort', 0, async () => {
      expect(linuxRuntime.available).assertTrue();
      const context = await application.createModuleContext(abilityDelegatorRegistry.getAbilityDelegator().getAppContext(), 'entry_test');
      linuxRuntime.initialize(context);
      const settings = linuxRuntime.snapshot().settings;
      const example = BUILTIN_SKILL_DOCUMENTS.find((item) => item.name === 'linux')?.files.find((file) =>
        file.path === 'references/server.py');
      if (!example) { throw new Error('Missing web app example'); }
      const files = new NativeWorkspaceFiles(context.cacheDir);
      const web = await webOptions('18080', '8000', false);
      const job: LinuxJob = { language: 'python', source: example.content };
      const launch = async (): Promise<void> => {
        const signal = new Cancellation();
        let failure: Error | undefined;
        const running = linuxRuntime.runTool(context, job, files, signal, undefined, undefined, web)
          .then(() => { failure = new Error('Web app exited early'); }, (error: Error) => { failure = error; });
        try {
          const deadline = Date.now() + 120000;
          while (!linuxRuntime.snapshot().webAddress) {
            if (failure) { throw failure; }
            if (Date.now() >= deadline) { throw new Error('Timed out waiting for the forwarded port'); }
            await new Promise<void>((resolve) => setTimeout(resolve, 50));
          }
          const address = linuxRuntime.snapshot().webAddress;
          expect(address).assertEqual('http://127.0.0.1:18080/');
          const client = http.createHttp();
          try {
            const result = await client.request(address + '?c=100', {
              usingProxy: false, usingCache: false, connectTimeout: 5000, readTimeout: 10000,
              expectDataType: http.HttpDataType.STRING
            });
            expect(result.responseCode).assertEqual(200);
            expect(String(result.result).includes('212.0 °F')).assertTrue();
          } finally { client.destroy(); }
        } finally {
          signal.cancel();
          await running;
        }
        if (!(failure instanceof RunCancelledError)) { throw failure ?? new Error('Missing cancellation acknowledgement'); }
        expect(linuxRuntime.snapshot().webAddress).assertEqual('');
      };
      await linuxRuntime.save({ enabled: true, allowNetwork: true });
      try {
        await launch();
        await launch(); // A stale forwarding rule would fail to bind the same address.
        await linuxRuntime.selfTest(context);
      } finally {
        await linuxRuntime.save({ enabled: settings.enabled, allowNetwork: settings.allowNetwork });
      }
    });
  });
}

// Select this suite alone in a fresh test process. The first result includes
// boot. Every other sample still follows the normal tool and receipt path.
function performanceSuite(): void {
  describe('LinuxPerformance', () => {
    it('measuresIsolatedJobsAndProjectTransfers', 0, async () => {
      expect(linuxRuntime.available).assertTrue();
      const runner = abilityDelegatorRegistry.getAbilityDelegator();
      const context = await application.createModuleContext(runner.getAppContext(), 'entry_test');
      linuxRuntime.initialize(context);
      const settings = linuxRuntime.snapshot().settings;
      const scope: LinuxWorkspaceScope = { id: 'linux-bench-' + util.generateRandomUUID(), project: true };
      const workspaces = new WorkspaceStore(context.getApplicationContext().filesDir);
      await workspaces.ensureThread(scope.id);
      const path = workspaces.pathFor(scope.id);
      const workspace = new LinuxWorkspace(context, scope);
      const files = new NativeWorkspaceFiles(path);
      const sample = async (label: string, job: LinuxJob, expected: string, count: number = 6): Promise<void> => {
        const warm: number[] = [];
        for (let i = 0; i < count; i++) {
          if (job.outputPath) { job.outputPath = label + '-' + i + '.bin'; }
          const result = await linuxRuntime.runTool(context, job, files, new Cancellation(), scope);
          expect(result.stdout.trim()).assertEqual(expected);
          if (job.outputPath) { expect(result.bytes).assertEqual(1); }
          const status = linuxRuntime.snapshot().history[0];
          if (status.task?.metrics === undefined) { throw new Error('Missing Linux phase metrics'); }
          if (label === 'project' && i > 0 && await workspace.projectStamp() !== undefined) {
            expect(status.task.metrics.projectCacheHit).assertTrue();
            expect(status.task.metrics.projectReadBytes).assertEqual(0);
            expect(status.task.metrics.projectWriteBytes).assertEqual(0);
          }
          await runner.print('linux_bench ' + label + ' sample=' + i + ' ' + JSON.stringify(status.task.metrics) + '\n');
          if (i > 0) { warm.push(status.elapsedMs); }
        }
        if (warm.length) {
          warm.sort((a, b) => a - b);
          await runner.print('linux_bench ' + label + ' warm_median_ms=' + warm[Math.floor(warm.length / 2)] + '\n');
        }
      };
      try {
        await linuxRuntime.save({ enabled: true, allowInput: true, allowOutput: true, allowNetwork: false });
        await sample('python', { language: 'python', source: 'print(42)' }, '42');
        await sample('shell', { language: 'shell', source: 'printf 42' }, '42');
        await sample('sqlite', { language: 'python',
          source: 'import sqlite3\nprint(sqlite3.connect(":memory:").execute("select 6*7").fetchone()[0])' }, '42');
        await sample('cpu', { language: 'python', source: 'print(sum(i%10 for i in range(100000)))' }, '450000');
        await sample('export', { language: 'python', source: 'open("output","wb").write(b"x")', outputPath: 'output' }, '');
        await linuxRuntime.editWorkspace(() => workspace.setPersistent(true));
        await sample('seed', { language: 'shell',
          source: 'dd if=/dev/zero of="$TINYBOT_PROJECT_DIR/data" bs=1048576 count=5 2>/dev/null' }, '', 1);
        await sample('project', { language: 'python', source: 'import os\nprint(os.stat("project/data").st_size)' }, '5242880');
        await sample('change', { language: 'shell', source:
          'mkdir project/nested && mv project/data project/nested/data && echo value > project/item' }, '', 1);
        await sample('updated', { language: 'shell', source:
          'test -f project/nested/data && cat project/item' }, 'value', 2);
      } finally {
        try {
          await linuxRuntime.save({ enabled: settings.enabled, allowInput: settings.allowInput,
            allowOutput: settings.allowOutput, allowNetwork: settings.allowNetwork });
        } finally { await fs.rmdir(path); }
      }
    });
  });
}

export default function testsuite() {
  if (abilityDelegatorRegistry.getArguments().parameters['-s class'] === 'LinuxPerformance') { performanceSuite(); return; }
  if (abilityDelegatorRegistry.getArguments().parameters['-s class'] === 'LinuxWebApp') { webAppSuite(); return; }
  describe('LinuxRuntime', () => {
    it('runsOfflineJobsAndCancelsTheGuest', 0, async () => {
      expect(linuxRuntime.available).assertTrue();
      const runner = abilityDelegatorRegistry.getAbilityDelegator();
      const context = await application.createModuleContext(runner.getAppContext(), 'entry_test');
      linuxRuntime.initialize(context);
      const dir = context.cacheDir + '/test-' + util.generateRandomUUID();
      await fs.mkdir(dir);
      const files = new NativeWorkspaceFiles(dir), tools = new LinuxTools(context, files);
      const run = async (args: Args, signal: Cancellation = new Cancellation()): Promise<Result> => {
        const text = await tools.execute({ id: 'test', type: 'function', function: {
          name: 'run_linux', arguments: JSON.stringify(args) } }, signal);
        return JSON.parse(text) as Result;
      };
      try {
        const start = Date.now();
        let failure: Result | undefined;
        try { await run({ language: 'python', source: 'raise AssertionError("red test")' }); }
        catch (error) {
          if (!(error instanceof ToolResultError)) { throw error as Error; }
          failure = JSON.parse((error as ToolResultError).output) as Result;
        }
        expect(failure?.exitCode).assertEqual(1);
        expect(failure?.stderr.includes('AssertionError: red test')).assertTrue();
        const coldMs = Date.now() - start;
        await runner.print('Cold Python error and stderr: ' + coldMs + ' ms\n');
        const info = await run({ language: 'shell', source: 'tinybot-info' });
        expect(info.stdout.includes('"sqlite"')).assertTrue();
        const sample = await run({ language: 'python', args: { count: 21 }, source:
          'import os,json\nprint(json.loads(os.environ["TINYBOT_ARGS"])["count"] * 2)' });
        expect(sample.stdout.trim()).assertEqual('42');
        const changed = await run({ session: 'workspace', language: 'python', source:
          'import os, sys, sqlite3, atexit\n' +
          'assert os.getuid() == os.getgid() == 65534\n' +
          'assert not any(os.path.exists("/proc/self/fd/"+str(i)) for i in range(3,64))\n' +
          'os.environ["PRIVATE_TEST"]="private"\nsqlite3.private=True\nprivate=True\n' +
          'open("private","w").close()\natexit.register(print,"done")' });
        expect(changed.stdout.trim()).assertEqual('done');
        const fresh = await run({ session: 'workspace', language: 'python', source:
          'import os, sqlite3\nassert not hasattr(sqlite3,"private")\n' +
          'assert "private" not in globals() and "PRIVATE_TEST" not in os.environ\n' +
          'assert not os.path.exists("private")\nprint("fresh")' });
        expect(fresh.stdout.trim()).assertEqual('fresh');
        const large = await run({ session: 'workspace', language: 'shell',
          source: 'dd if=/dev/zero bs=64k count=512 2>/dev/null && printf workspace-ok >&2' });
        expect(large.stdout.length).assertEqual(16 * 1024);
        expect(large.truncated).assertTrue();
        expect(large.stderr).assertEqual('workspace-ok');
        const createStart = Date.now();
        const fixture = await run({ language: 'python', source:
          'import sqlite3\nc=sqlite3.connect("output")\nc.execute("CREATE TABLE items(n INT)")\nc.executemany("INSERT INTO items VALUES (?)", [(3,), (4,)])\nc.commit()', outputPath: 'items.db' });
        expect(fixture.exitCode).assertEqual(0);
        await runner.print('Python created items.db: ' + (Date.now() - createStart) + ' ms\n');
        const cancel = new Cancellation();
        const pending = run({ language: 'shell', source: 'sleep 100 & wait' }, cancel);
        const timer = setTimeout(() => { cancel.cancel(); }, Math.min(coldMs + 3000, 60000));
        let stopped = false;
        try { await pending; } catch (error) {
          if (!(error instanceof RunCancelledError)) { throw error as Error; } stopped = true;
        } finally { clearTimeout(timer); }
        expect(stopped).assertTrue();
        const exportStart = Date.now();
        const result = await run({ language: 'shell', inputPath: 'items.db', outputPath: 'summary.csv',
          source: 'sqlite3 -header -csv input "select sum(n) as total from items" > output\nprintf done' });
        expect(result.stdout).assertEqual('done');
        expect((await files.read('summary.csv', new Cancellation())).content.trim()).assertEqual('total\n7');
        await runner.print('After cancellation, SQLite exported total=7: ' + (Date.now() - exportStart) + ' ms\n');
        const batch = await run({ language: 'shell', inputPaths: ['items.db', 'summary.csv'],
          outputPaths: ['batch/report.txt', 'batch/data.bin', 'empty.txt'], source:
            'set -e\ncat inputs/summary.csv > outputs/batch/report.txt\n' +
            'sqlite3 -readonly inputs/items.db "select count(*) from items" >> outputs/batch/report.txt\n' +
            'dd if=/dev/zero of=outputs/batch/data.bin bs=1048576 count=5 2>/dev/null\n: > outputs/empty.txt' });
        expect(batch.exitCode).assertEqual(0);
        expect((await files.read('batch/report.txt', new Cancellation())).content.trim()).assertEqual('total\n7\n2');
        expect((await fs.stat(dir + '/empty.txt')).size).assertEqual(0);
        const bytes = await run({ language: 'shell', inputPaths: ['batch/data.bin'], source: 'wc -c < inputs/batch/data.bin' });
        expect(bytes.stdout.trim()).assertEqual('5242880');
        let rejected = false;
        try {
          await run({ language: 'shell', outputPaths: ['discard.txt', 'summary.csv'],
            source: 'echo discard > outputs/discard.txt; echo changed > outputs/summary.csv' });
        } catch (error) { rejected = (error as Error).message.includes('already exists'); }
        expect(rejected).assertTrue();
        expect(await fs.access(dir + '/discard.txt')).assertFalse();
        expect((await files.read('summary.csv', new Cancellation())).content.trim()).assertEqual('total\n7');
      } finally { await fs.rmdir(dir); }
    });

    it('sharesTheGuestAndPreservesTheInteractiveShell', 0, async () => {
      const context = await application.createModuleContext(abilityDelegatorRegistry.getAbilityDelegator().getAppContext(), 'entry_test');
      linuxRuntime.initialize(context);
      const stop = new Cancellation();
      let ready = false;
      let ended = false;
      let output = '';
      let failure: Error | undefined;
      const events: LinuxSerialEvents = { ready: () => { ready = true; }, output: (bytes, history) => {
        const chunk = new util.TextDecoder('utf-8').decodeToString(bytes);
        output += chunk;
        if (!history && chunk.includes('\x1b[6n')) {
          linuxRuntime.input('\x1b[12;7R').catch((error: Error) => { failure = error; stop.cancel(); });
        }
      }, failed: (error) => { failure = error; stop.cancel(); } };
      const pending = linuxRuntime.runConsole(context, events, stop).catch((error: Error) => { failure = error; })
        .finally(() => { ended = true; });
      const waitFor = async (condition: () => boolean): Promise<void> => {
        const deadline = Date.now() + 45000;
        while (!condition()) {
          if (failure) { throw failure; }
          if (Date.now() >= deadline) { throw new Error('Timed out waiting for Linux console output: ' + output.slice(-500)); }
          await new Promise<void>((resolve) => setTimeout(resolve, 30));
        }
      };
      try {
        await waitFor(() => ready);
        await linuxRuntime.resize(113, 37);
        await linuxRuntime.input('export TB_TEST=shared; cd /tmp\rprintf "cwd-%s\\n" "$PWD"\rstty size\r');
        await waitFor(() => output.includes('cwd-/tmp') && output.includes('37 113'));
        await linuxRuntime.input('sleep 120\r');
        await waitFor(() => output.includes('sleep 120'));
        await new Promise<void>((resolve) => setTimeout(resolve, 400));
        await linuxRuntime.input('\x03');
        await linuxRuntime.input('printf "caught-%s\\n" interrupt\r');
        await waitFor(() => output.includes('caught-interrupt'));
        const isolated = await linuxRuntime.runTool(context, { language: 'shell', source: 'echo "$PWD:${TB_TEST-unset}"' },
          new NativeWorkspaceFiles(context.cacheDir), new Cancellation());
        expect(isolated.stdout.trim()).assertEqual('/work:unset');
        const job: LinuxJob = { session: 'terminal', language: 'shell', source:
          "sh -c 'kill -PIPE $$; exit 99'; test $? -eq 141 && " +
          'test "$(id -u):$(id -g):$(id -un)" = 0:0:root && test "$TB_TEST:$PWD" = shared:/tmp && ' +
          'export TB_FROM_CHAT=ok && cat /proc/sys/kernel/random/boot_id' };
        const receipt = await linuxRuntime.runTool(context, job, new NativeWorkspaceFiles(context.cacheDir), new Cancellation());
        const bootId = receipt.stdout.trim();
        expect(bootId.length).assertEqual(36);
        const flood: LinuxJob = { session: 'terminal', language: 'shell',
          source: 'printf "live-output-start\\n"; sleep 2; dd if=/dev/zero bs=64k count=512 2>/dev/null && printf done >&2' };
        let finished = false;
        const producing = linuxRuntime.runTool(context, flood, new NativeWorkspaceFiles(context.cacheDir), new Cancellation())
          .finally(() => { finished = true; });
        const observe = async (): Promise<void> => {
          await waitFor(() => finished || output.includes('live-output-start'));
          expect(finished).assertFalse();
        };
        const bounded = (await Promise.all([producing, observe()]))[0];
        expect(bounded.exitCode).assertEqual(0);
        expect(bounded.stdout.length).assertEqual(16 * 1024);
        expect(bounded.stderr).assertEqual('done');
        expect(bounded.truncated).assertTrue();
        await linuxRuntime.input('cat /proc/sys/kernel/random/boot_id\r');
        await waitFor(() => output.includes(bootId));
        stop.cancel();
        await waitFor(() => ended);
        const again = new Cancellation();
        ready = false;
        output = '';
        const reattached = linuxRuntime.runConsole(context, events, again);
        try {
          await waitFor(() => ready && output.includes(bootId));
          await linuxRuntime.input('printf "still-%s\\n" "$TB_FROM_CHAT:$PWD"\r');
          await waitFor(() => output.includes('still-ok:/tmp'));
        } finally { again.cancel(); await reattached; }
      } finally { stop.cancel(); await pending; }
    });

    it('restoresOnlySuccessfulProjectJobs', 0, async () => {
      const runner = abilityDelegatorRegistry.getAbilityDelegator();
      const context = await application.createModuleContext(runner.getAppContext(), 'entry_test');
      linuxRuntime.initialize(context);
      const scope: LinuxWorkspaceScope = { id: 'linux-test-' + util.generateRandomUUID(), project: true };
      const workspaces = new WorkspaceStore(context.getApplicationContext().filesDir);
      await workspaces.ensureThread(scope.id);
      const path = workspaces.pathFor(scope.id);
      const workspace = new LinuxWorkspace(context, scope);
      const tools = new LinuxTools(context, new NativeWorkspaceFiles(path), scope);
      const run = async (source: string): Promise<Result> => {
        const args: Args = { language: 'shell', source: source, session: 'workspace' };
        const text = await tools.execute({ id: 'project-test', type: 'function', function: {
          name: 'run_linux', arguments: JSON.stringify(args) } }, new Cancellation());
        return JSON.parse(text) as Result;
      };
      try {
        await linuxRuntime.editWorkspace(() => workspace.setPersistent(true));
        await run('set -e\ncd "$TINYBOT_PROJECT_DIR"\nmkdir nested\nprintf kept > nested/value\n' +
          'dd if=/dev/zero of=nested/large bs=1048576 count=5 2>/dev/null\n' +
          'i=0; while [ "$i" -lt 300 ]; do : > "nested/entry-$i"; i=$((i + 1)); done');
        let failed = false;
        try { await run('printf discarded > "$TINYBOT_PROJECT_DIR/nested/value"; exit 2'); }
        catch (error) { if (!(error instanceof ToolResultError)) { throw error as Error; } failed = true; }
        expect(failed).assertTrue();
        const restored = await run('cd "$TINYBOT_PROJECT_DIR/nested" && cat value && printf "\\n" && ' +
          'wc -c < large && find . -name "entry-*" | wc -l');
        expect(restored.stdout.trim().split(/\s+/).join(' ')).assertEqual('kept 5242880 300');
        await linuxRuntime.editWorkspace(() => workspace.clearProject());
        expect((await workspace.info()).storedBytes).assertEqual(0);
      } finally { await fs.rmdir(path); }
    });
  });
}
