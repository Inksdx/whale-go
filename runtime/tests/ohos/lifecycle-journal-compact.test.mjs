// A log that grew for weeks is rewritten when it is opened, before it reaches the 64 MiB at which
// every tool call is refused: finished calls go, anything still open or blocked keeps its history.
// Plain host test: the flock is a stub and the engine packages are stand-ins.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import * as fs from 'node:fs/promises';
import { registerHooks } from 'node:module';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { openBoundaryJournal, settledRecords } from '../../ohos/lifecycle/journal.mjs';

registerHooks({
  resolve(specifier, context, next) {
    if (specifier === '@deepseek-ai/dsh-llm') return { shortCircuit: true, url: 'data:text/javascript,export const createToolResultMessage = () => ({});' };
    if (specifier === '@deepseek-ai/dsh-session') return { shortCircuit: true, url: 'data:text/javascript,export const SESSION_FORMAT_VERSION = 1;' };
    return next(specifier, context);
  },
});

const MiB = 1024 * 1024;
const sha = value => createHash('sha256').update(value).digest('hex');
const identity = (sessionId, callSeq) => ({ sessionId, callSeq, callId: `call-${callSeq}`, name: 'web_search', turn: 1, step: 1,
  originBootId: 'boot', callHash: 'a'.repeat(64) });
const call = (kind, sessionId, callSeq, extra = {}) => ({ kind, bootId: 'boot', identity: identity(sessionId, callSeq), ...extra });
const reconciled = (sessionId, callSeq, basis = 'durable-session-result', blocking = false, extra = {}) =>
  call('reconciled', sessionId, callSeq, { basis, blocking, ...extra });
const finished = (sessionId, callSeq, result) => [
  call('prepared', sessionId, callSeq), call('dispatch', sessionId, callSeq),
  call('returned', sessionId, callSeq, { needsPost: false, result }), call('outcome', sessionId, callSeq, { result }),
  call('committed', sessionId, callSeq, { sessionResultSeq: callSeq + 1, sessionResultHash: 'b'.repeat(64) }),
];

/** Writes a chained log of `bodies` and result files, as earlier runs of the engine left them. */
async function log(t, build) {
  const root = await fs.mkdtemp(join(tmpdir(), 'dsh-lifecycle-compact-'));
  t.after(() => fs.rm(root, { recursive: true, force: true }));
  const directory = join(await fs.realpath(root), 'private');
  await fs.mkdir(join(directory, 'results'), { recursive: true, mode: 0o700 });
  const store = async value => {
    const bytes = JSON.stringify(value), hash = sha(bytes), path = `results/${hash}.json`;
    await fs.writeFile(join(directory, path), bytes, { mode: 0o600 });
    return { path, sha256: hash, bytes: bytes.length };
  };
  const lines = [];
  let prev = '0'.repeat(64);
  for (const body of [{ kind: 'header', bootId: 'journal', journalId: 'j' }, ...await build(store)]) {
    const base = { v: 1, seq: lines.length, prev, body };
    prev = sha(JSON.stringify(base));
    lines.push(JSON.stringify({ ...base, hash: prev }) + '\n');
  }
  await fs.writeFile(join(directory, 'boundary.jsonl'), lines.join(''), { mode: 0o600 });
  const open = async faults => {
    const journal = await openBoundaryJournal({ directory, lockExclusive: () => undefined, ...(faults && { fs: faults }) });
    t.after(() => journal.close().catch(() => {}));
    return journal;
  };
  return { directory, path: join(directory, 'boundary.jsonl'), open };
}

// One finished call checked again at every opening of its conversation, up to `bytes`.
const round = reconciled('old', 2, 'durable-session-result', false, { bootId: 'b'.repeat(600) });
const rounds = bytes => Array(Math.floor(bytes / (JSON.stringify(round).length + 180))).fill(round);

async function coordinatorOf(journal) {
  const { BoundaryCoordinator } = await import('../../ohos/lifecycle/coordinator.mjs');
  return new BoundaryCoordinator({ journal, bootId: 'boot-2', flushSession: async () => {}, readEvents: async () => [],
    readHost: () => { throw new Error('no native host in this test'); } });
}

test('a log near its limit is small again after an opening, and takes calls', async t => {
  let gone, shared;
  const f = await log(t, async store => {
    gone = await store({ only: 'the old call' });
    shared = await store({ same: 'for both' });
    return [
      ...finished('old', 2, gone), ...finished('old', 4, shared),
      call('prepared', 'open', 2), call('dispatch', 'open', 2), call('returned', 'open', 2, { needsPost: false, result: shared }),
      ...rounds(63.5 * MiB),
    ];
  });
  assert.ok((await fs.stat(f.path)).size > 60 * MiB);
  const journal = await f.open();
  assert.equal(journal.corruption, null);
  assert.equal(journal.failed, false);
  assert.deepEqual(journal.records.map(row => row.body.kind), ['header', 'prepared', 'dispatch', 'returned']);
  assert.ok((await fs.stat(f.path)).size < 4096);
  await assert.rejects(fs.stat(join(f.directory, gone.path)), { code: 'ENOENT' });
  assert.deepEqual(await journal.readResult(shared), { same: 'for both' });
  const coordinator = await coordinatorOf(journal);
  assert.equal(coordinator.status('old').calls.length, 0);
  assert.equal(coordinator.status('open').state, 'result-unknown');
  await journal.append(call('prepared', 'new', 2));
  await journal.close();
  assert.equal((await f.open()).corruption, null);
});

test('a small log is opened as it is', async t => {
  const f = await log(t, async store => finished('old', 2, await store({ x: 1 })));
  const before = await fs.readFile(f.path, 'utf8');
  await f.open();
  assert.equal(await fs.readFile(f.path, 'utf8'), before);
});

test('a rewrite that fails before its rename leaves the old log in use', async t => {
  let own;
  const f = await log(t, async store => [...finished('old', 2, own = await store({ x: 1 })), ...rounds(17 * MiB)]);
  const before = (await fs.stat(f.path)).size;
  const journal = await f.open({ ...fs, rename: async () => { throw Object.assign(new Error('no space'), { code: 'ENOSPC' }); } });
  assert.equal(journal.failed, false);
  assert.equal((await fs.stat(f.path)).size, before);
  assert.deepEqual(await journal.readResult(own), { x: 1 });
  await journal.append(call('prepared', 'new', 2));
});

test('settledRecords keeps the newest, unfinished, blocked and abandoned calls, and the current pause and cancel', async () => {
  const result = { path: `results/${'c'.repeat(64)}.json`, sha256: 'c'.repeat(64), bytes: 2 };
  const records = [
    ...finished('a', 2, result), reconciled('a', 2),
    ...finished('blocked', 2, result), reconciled('blocked', 2), reconciled('blocked', 2, 'committed-session-result-changed', true),
    call('prepared', 'left', 2), call('dispatch', 'left', 2), reconciled('left', 2, 'explicit-abandon-unknown-without-replay'),
    { kind: 'pause', bootId: 'boot' }, { kind: 'resume', bootId: 'boot' },
    { kind: 'cancel', bootId: 'boot', sessionId: 'lifted' }, ...finished('lifted', 2, result),
    { kind: 'cancel', bootId: 'boot', sessionId: 'a' },
    ...finished('new', 2, result),
  ].map((body, seq) => ({ seq, body }));
  const dropped = settledRecords(records, 5);
  assert.deepEqual(records.filter(record => !dropped.has(record)).map(({ body }) => `${body.identity?.sessionId ?? body.sessionId ?? ''} ${body.kind}`), [
    'blocked prepared', 'blocked dispatch', 'blocked returned', 'blocked outcome', 'blocked committed', 'blocked reconciled',
    'left prepared', 'left dispatch', 'left reconciled', ' resume', 'a cancel',
    'new prepared', 'new dispatch', 'new returned', 'new outcome', 'new committed',
  ]);
});
