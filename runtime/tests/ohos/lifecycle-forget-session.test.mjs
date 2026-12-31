// A permanently deleted session leaves the lifecycle journal: its call records, the result files
// only it used and its coordinator rows, while every other session's records keep a valid chain.
// Plain host test: the flock is a stub and the two engine packages the coordinator imports are
// stand-ins (neither is on the path under test).
import test from 'node:test';
import assert from 'node:assert/strict';
import * as fs from 'node:fs/promises';
import { registerHooks } from 'node:module';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { openBoundaryJournal } from '../../ohos/lifecycle/journal.mjs';

registerHooks({
  resolve(specifier, context, next) {
    if (specifier === '@deepseek-ai/dsh-llm') return { shortCircuit: true, url: 'data:text/javascript,export const createToolResultMessage = () => ({});' };
    if (specifier === '@deepseek-ai/dsh-session') return { shortCircuit: true, url: 'data:text/javascript,export const SESSION_FORMAT_VERSION = 1;' };
    return next(specifier, context);
  },
});

const identity = (sessionId, callSeq) => ({ sessionId, callSeq, callId: `call-${callSeq}`, name: 'web_search', turn: 1, step: 1,
  originBootId: 'boot', callHash: 'a'.repeat(64) });
const call = (kind, sessionId, callSeq, extra = {}) => ({ kind, bootId: 'boot', identity: identity(sessionId, callSeq), ...extra });

async function fixture(t, faults) {
  const root = await fs.mkdtemp(join(tmpdir(), 'dsh-lifecycle-forget-'));
  const directory = join(await fs.realpath(root), 'private');
  let journal;
  const open = async () => journal = await openBoundaryJournal({ directory, lockExclusive: () => undefined, ...(faults && { fs: faults }) });
  t.after(async () => { await journal.close().catch(() => {}); await fs.rm(root, { recursive: true, force: true }); });
  await open();
  for (const session of ['private', 'kept']) {
    await journal.append(call('prepared', session, 1));
    await journal.append(call('dispatch', session, 1));
  }
  const own = await journal.appendResult(call('returned', 'private', 1, { needsPost: false }), { secret: 'private tool output' });
  const shared = await journal.appendResult(call('returned', 'kept', 1, { needsPost: false }), { same: 'for both' });
  await journal.append(call('prepared', 'private', 2));
  await journal.append(call('dispatch', 'private', 2));
  await journal.appendResult(call('returned', 'private', 2, { needsPost: false }), { same: 'for both' });
  await journal.append({ kind: 'cancel', bootId: 'boot', sessionId: 'private' });
  return { directory, open, journal: () => journal, own: own.body.result, shared: shared.body.result };
}

test('forgetSession removes the session records and its own result files, and keeps a valid chain', async t => {
  const f = await fixture(t);
  assert.equal(await f.journal().forgetSession('private'), 7);
  assert.equal(await f.journal().forgetSession('private'), 0);
  const text = await fs.readFile(join(f.directory, 'boundary.jsonl'), 'utf8');
  assert.equal(text.includes('private'), false);
  assert.deepEqual(f.journal().records.map(row => row.seq), [0, 1, 2, 3]);
  await assert.rejects(fs.stat(join(f.directory, f.own.path)), { code: 'ENOENT' });
  // The other session returned the same bytes: its file stays readable.
  assert.deepEqual(await f.journal().readResult(f.shared), { same: 'for both' });
  assert.deepEqual((await fs.readdir(f.directory)).sort(), ['.lock', 'boundary.jsonl', 'results']);
  // The replaced file takes appends, and a fresh open accepts the whole chain.
  await f.journal().append(call('prepared', 'kept', 2));
  await f.journal().close();
  const again = await f.open();
  assert.equal(again.corruption, null);
  assert.deepEqual(again.records.map(row => row.body.identity?.sessionId ?? row.body.kind), ['header', 'kept', 'kept', 'kept', 'kept']);
});

// Every step before the rename, failing once: the old log is still the log. No other session's call
// is refused, nothing is left behind, and the same process can simply try again.
for (const step of ['clear', 'create', 'write', 'half write', 'sync', 'result file', 'results sync', 'rename']) {
  test(`forgetSession failing at its ${step} costs no other session anything`, async t => {
    let armed = false;
    const full = () => { armed = false; throw Object.assign(new Error('no space'), { code: 'ENOSPC' }); };
    const at = (name, path, end) => armed && step === name && String(path).endsWith(end);
    const faults = { ...fs,
      rm: async (path, options) => at('clear', path, '.tmp') || at('result file', path, '.json') ? full() : fs.rm(path, options),
      rename: async (from, to) => at('rename', from, '.tmp') ? full() : fs.rename(from, to),
      open: async (path, ...rest) => {
        if (at('create', path, '.tmp')) full();
        const handle = await fs.open(path, ...rest);
        const write = handle.write.bind(handle), sync = handle.sync.bind(handle);
        let writes = 0;
        handle.write = async (bytes, offset, length, position) => at('write', path, '.tmp') ? full()
          : at('half write', path, '.tmp') ? (writes++ ? full() : write(bytes, offset, length >> 1, position))
          : write(bytes, offset, length, position);
        handle.sync = async () => at('sync', path, '.tmp') || at('results sync', path, 'results') ? full() : sync();
        return handle;
      } };
    const f = await fixture(t, faults);
    armed = true;
    await assert.rejects(f.journal().forgetSession('private'), { code: 'ENOSPC' });
    assert.equal(armed, false, 'the fault fired');
    assert.equal(f.journal().failed, false);
    assert.deepEqual((await fs.readdir(f.directory)).sort(), ['.lock', 'boundary.jsonl', 'results']);
    await f.journal().append(call('prepared', 'kept', 2));
    assert.deepEqual(await f.journal().readResult(f.shared), { same: 'for both' });

    assert.equal(await f.journal().forgetSession('private'), 7);
    await f.journal().append(call('dispatch', 'kept', 2));
    await f.journal().close();
    const again = await f.open();
    assert.equal(again.corruption, null);
    assert.equal(JSON.stringify(again.records).includes('private'), false);
    assert.equal(again.records.length, 6);
    await assert.rejects(fs.stat(join(f.directory, f.own.path)), { code: 'ENOENT' });
  });
}

test('a new log whose rename may not survive a power loss takes no more records until a restart', async t => {
  let armed = false;
  const f = await fixture(t, { ...fs, open: async (path, ...rest) => {
    const handle = await fs.open(path, ...rest);
    const sync = handle.sync.bind(handle);
    handle.sync = async () => { if (armed && path.endsWith('/private')) throw Object.assign(new Error('io'), { code: 'EIO' }); await sync(); };
    return handle;
  } });
  armed = true;
  await assert.rejects(f.journal().forgetSession('private'), { code: 'EIO' });
  await assert.rejects(f.journal().append(call('prepared', 'kept', 2)), { code: 'ERR_OHOS_LIFECYCLE_POISONED' });
  armed = false;
  await f.journal().close();
  const again = await f.open();
  assert.equal(again.corruption, null);
  assert.equal(await again.forgetSession('private'), 0);
  await again.append(call('prepared', 'kept', 2));
});

test('what a killed rewrite left behind goes with the next one', async t => {
  const f = await fixture(t);
  await fs.writeFile(join(f.directory, 'boundary.jsonl.tmp'), 'half a log');
  assert.equal(await f.journal().forgetSession('private'), 7);
  assert.deepEqual((await fs.readdir(f.directory)).sort(), ['.lock', 'boundary.jsonl', 'results']);
});

test('the coordinator forgets the session rows and refuses nothing for the others', async t => {
  const f = await fixture(t);
  const { BoundaryCoordinator } = await import('../../ohos/lifecycle/coordinator.mjs');
  const coordinator = new BoundaryCoordinator({ journal: f.journal(), bootId: 'boot-2', flushSession: async () => {},
    readEvents: async () => [], readHost: () => { throw new Error('no native host in this test'); } });
  assert.equal(coordinator.status('private').calls.length, 2);
  assert.equal(coordinator.status('private').state, 'result-unknown');
  await coordinator.forgetSession('private');
  assert.deepEqual(coordinator.status('private').calls, []);
  assert.equal(coordinator.status('kept').calls.length, 1);
  assert.equal(JSON.stringify(f.journal().records).includes('private'), false);
  await assert.rejects(coordinator.forgetSession(''), TypeError);
});
