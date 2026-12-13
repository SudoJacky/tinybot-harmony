// Pure ArkTS query regression and workload benchmark; no phone or user data involved.
const assert = require('node:assert/strict');
const { performance } = require('node:perf_hooks');
const { createEtsLoader } = require('./arkts-test.cjs');
const load = createEtsLoader({ globals: { setTimeout, clearTimeout, Map, Set, Date, JSON, console } });
const { UsageQuery, USAGE_PAGE_SIZE } = load('model/UsageQuery');
const { usageContributions } = load('model/UsageContributions');
const now = Date.now();
const filter = { range: 3, provider: '', model: '', threadId: '', now };
function record(i) {
  return { id: 'request-' + String(i).padStart(6, '0'), provider: 'provider-' + i % 3, model: 'model-' + i % 5,
    startedAt: now - Math.floor(i / 11), durationMs: 50, status: 'complete', tokens: { input: 100, output: 20 },
    origin: { threadId: 'thread-' + i % 5000, threadTitle: 'Thread ' + i % 5000, turnId: 'turn-' + i % 10000, purpose: 'conversation' } };
}
(async () => {
  let toolReads = 0;
  const scopedQuery = new UsageQuery([{ ...record(0), get tools() { toolReads++; return []; } }]);
  assert.equal((await scopedQuery.turns(filter, 'thread-0'))[0].total, 120);
  assert.equal(toolReads, 0, 'Opening one thread must not recompute tool activity');
  await assert.rejects(scopedQuery.turns(filter, 'thread-0', () => false), /superseded/);
  assert.equal((await scopedQuery.turns(filter, '')).length, 0);
  scopedQuery.cancel();
  await assert.rejects(scopedQuery.turns(filter, ''), /superseded/);
  const calendarNow = new Date(2026, 0, 3, 12).getTime();
  const calendarRecord = (id, year, month, date, tokens = { input: 100, output: 20 }) => ({
    id, provider: 'one', model: 'test', startedAt: new Date(year, month, date, 12).getTime(),
    durationMs: 1, status: 'complete', tokens
  });
  const history = [calendarRecord('old', 2024, 0, 1), calendarRecord('dec30', 2025, 11, 30),
    calendarRecord('dec31', 2025, 11, 31), calendarRecord('jan1', 2026, 0, 1, null),
    calendarRecord('zero', 2026, 0, 3, { input: 0, output: 0 }), calendarRecord('future', 2026, 0, 4)];
  const acrossYear = new UsageQuery(history);
  const calendarFilter = { ...filter, now: calendarNow };
  const calendarStats = await acrossYear.summary(calendarFilter);
  assert.equal(calendarStats.totals.calls, 5, 'all-time totals include old history but exclude future records');
  assert.equal(calendarStats.days.length, 365);
  const calendar = usageContributions(calendarStats.days);
  assert.equal(calendar.activeDays, 4, 'zero and unreported requests still represent activity');
  assert.equal(calendar.longestStreak, 3, 'streak crosses year boundary and ends on an inactive day');
  const cells = calendar.weeks.flatMap(week => week.cells);
  assert.equal(cells.filter(cell => cell.day).length, 365, 'every day appears exactly once');
  assert.equal(new Set(cells.map(cell => cell.date)).size, cells.length);
  assert.equal(cells.find(cell => cell.date === '2026-01-01').day.missing, 1);
  assert.equal(cells.find(cell => cell.date === '2026-01-03').day.missing, 0);
  assert.equal(cells.find(cell => cell.date === '2026-01-04').day, undefined, 'future padding cannot be selected');
  assert.equal(cells.find(cell => cell.date === '2025-12-31').level, 4);
  const todayCalendar = usageContributions((await acrossYear.summary({ ...calendarFilter, range: 0 })).days);
  assert.equal(todayCalendar.weeks.length, 13);
  assert.equal(todayCalendar.weeks.flatMap(week => week.cells).filter(cell => cell.day).length, 1);
  assert.equal(todayCalendar.activeDays, 1); assert.equal(todayCalendar.longestStreak, 1);
  const emptyCalendar = usageContributions((await acrossYear.summary({ ...calendarFilter, range: 2, provider: 'absent' })).days);
  assert.equal(emptyCalendar.activeDays, 0); assert.equal(emptyCalendar.longestStreak, 0);
  // Local calendar days stay contiguous even when an offset changes at DST boundaries.
  const springFilter = { ...filter, range: 2, now: new Date(2026, 2, 20, 12).getTime() };
  const spring = usageContributions((await new UsageQuery([]).summary(springFilter)).days);
  const springDates = spring.weeks.flatMap(week => week.cells).filter(cell => cell.day).map(cell => cell.date);
  assert.equal(springDates.length, 30); assert.equal(new Set(springDates).size, 30);
  console.log('PASS contribution calendar: year boundary, gaps, missing vs zero, future padding, filters and local dates');
  const small = Array.from({ length: 97 }, (_, i) => record(i)).reverse();
  const query = new UsageQuery(small); let cursor; const ids = [];
  do {
    const page = await query.page(filter, cursor); assert.ok(page.records.length <= USAGE_PAGE_SIZE);
    ids.push(...page.records.map(item => item.id)); cursor = page.next;
  } while (cursor);
  const expected = Array.from({ length: small.length }, (_, i) => record(i).id);
  assert.deepEqual(ids, expected, 'tied timestamps must not skip or duplicate requests');
  const scoped = { ...filter, provider: 'provider-1', model: 'model-1' };
  const matches = small.filter(item => item.provider === scoped.provider && item.model === scoped.model);
  assert.equal((await query.page(scoped)).records.length, matches.length);
  const first = await query.page(filter);
  const inserted = new UsageQuery([record(1000000), ...small]);
  assert.equal((await inserted.page(filter, first.next)).records[0].id, ids[USAGE_PAGE_SIZE], 'cursor is stable after inserting unrelated older records');
  const cancelled = new UsageQuery(small); const pending = cancelled.summary(filter); cancelled.cancel();
  await assert.rejects(pending, /superseded/);
  let timestampReads = 0;
  const records = Array.from({ length: 100000 }, (_, i) => {
    const item = record(i), time = item.startedAt;
    return { ...item, get startedAt() { timestampReads++; return time; } };
  });
  const large = new UsageQuery(records); let ticks = 0; let maxGap = 0; let last = performance.now();
  const heartbeat = setInterval(() => { const next = performance.now(); maxGap = Math.max(maxGap, next - last); last = next; ticks++; }, 5);
  try {
    const indexBegin = performance.now();
    const options = await large.options('');
    const indexMs = performance.now() - indexBegin;
    assert.equal(options.sessions.length, 5000);
    timestampReads = 0;
    assert.equal((await large.options('provider-1')).models.length, 5);
    assert.equal(timestampReads, 0, 'Changing provider reuses the option index');
    const begin = performance.now();
    const summary = await large.summary(filter); const summaryMs = performance.now() - begin;
    assert.equal(summary.totals.calls, 100000); assert.equal(summary.totals.total, 12000000);
    assert.equal('records' in summary, false);
    assert.ok(summary.sessions.every(item => !('records' in item) && !('turns' in item)), 'summary does not retain request lists or eagerly build turns');
    const pageBegin = performance.now(); const page = await large.page(filter);
    assert.equal(page.records.length, USAGE_PAGE_SIZE); assert.ok(page.next);
    const turns = await large.turns(filter, 'thread-10');
    assert.equal(turns.reduce((sum, item) => sum + item.calls, 0), 20);
    assert.ok(turns.every(item => !('records' in item)));
    const pageAndTurnsMs = performance.now() - pageBegin;
    timestampReads = 0;
    const next = await large.page(filter, page.next);
    assert.equal(next.records.length, USAGE_PAGE_SIZE);
    assert.ok(timestampReads < 200, 'The next page seeks to its cursor and reads only nearby requests');
    timestampReads = 0;
    const scopedTurns = await large.turns(filter, 'thread-10');
    assert.equal(scopedTurns.length, turns.length);
    assert.ok(timestampReads < 200, 'Turn aggregation reads only its own session');
    assert.deepEqual(Array.from((await acrossYear.page(calendarFilter)).records, item => item.id),
      ['zero', 'jan1', 'dec31', 'dec30', 'old']);
    console.log(JSON.stringify({ records: records.length, sessions: summary.sessions.length, indexMs: Math.round(indexMs),
      summaryMs: Math.round(summaryMs), pageAndTurnsMs: Math.round(pageAndTurnsMs), eventLoopTicks: ticks,
      maxEventLoopGapMs: Math.round(maxGap), retainedPageRecords: page.records.length }));
    console.log('PASS bounded pages, exact totals, tied timestamps, filters, lazy turns and cancellation; timing is informational');
  } finally {
    clearInterval(heartbeat);
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
