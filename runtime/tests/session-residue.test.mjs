// Deleting a session also removes what it left outside its log: lifecycle records (asked of the
// engine's own service), its spill directory under each spill root, and the media it generated
// together with their index records. Other sessions' files stay.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { existsSync } from 'node:fs';
import { chmod, mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { forgetSessionResidue } from '../bridge/dsh-go-bridge/lib/native/session-residue.js';

const spillDir = (id) => `session-${createHash('sha256').update(id).digest('hex').slice(0, 12)}`;

test('removes only the deleted session residue', async (t) => {
  const root = await mkdtemp(join(tmpdir(), 'dsh-residue-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const tmp = join(root, 'tmp'), dshHome = join(root, 'home'), cwd = join(root, 'workspace');
  const file = async (path, text = 'x') => { await mkdir(join(path, '..'), { recursive: true }); await writeFile(path, text); return path; };
  const mine = await file(join(tmp, 'dsh-spill-Ab12Cd', spillDir('private'), 'out.txt'));
  const older = await file(join(tmp, 'dsh-spill-Zz99Yy', spillDir('private'), 'out.txt'));
  const theirs = await file(join(tmp, 'dsh-spill-Ab12Cd', spillDir('kept'), 'out.txt'));
  const foreign = await file(join(tmp, 'dsh-spill-test-fixture', spillDir('private'), 'out.txt'));
  const picture = await file(join(cwd, 'generated', '2026-12-30', 'cat-1.png'));
  const keptPicture = await file(join(cwd, 'generated', '2026-12-30', 'dog-1.png'));
  const outside = await file(join(cwd, 'notes.txt'));
  const works = join(dshHome, 'media', 'dsh-media', 'works', '2026-12-30');
  const index = await file(join(works, 'm_1.json'), JSON.stringify({ sessionId: 'private', cwd,
    media: { items: [{ path: picture }, { path: outside }, { path: join(cwd, 'generated', '..', 'notes.txt') }] } }));
  const keptIndex = await file(join(works, 'm_2.json'), JSON.stringify({ sessionId: 'kept', cwd, media: { items: [{ path: keptPicture }] } }));
  await file(join(works, 'broken.json'), '{');
  const forgotten = [];
  const ctx = { get: (name) => name === 'ohosLifecycle' ? { forgetSession: async (id) => { forgotten.push(id); } } : undefined };

  // An ordinary deletion keeps the person's generated files and their index.
  await forgetSessionResidue(ctx, 'private', { tmp, dshHome });
  assert.deepEqual([mine, older, picture, index].map(existsSync), [false, false, true, true]);

  await forgetSessionResidue(ctx, 'private', { media: true, tmp, dshHome });

  assert.deepEqual(forgotten, ['private', 'private']);
  assert.deepEqual([mine, older, picture, index].map(existsSync), [false, false, false, false]);
  assert.deepEqual([theirs, foreign, keptPicture, outside, keptIndex].map(existsSync), [true, true, true, true, true]);
});

test('an engine without the lifecycle service or any residue is fine, a failing journal is not swallowed', async (t) => {
  const root = await mkdtemp(join(tmpdir(), 'dsh-residue-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  await forgetSessionResidue({ get: () => undefined }, 'private', { tmp: join(root, 'none'), dshHome: join(root, 'none') });
  const failing = { get: () => ({ forgetSession: async () => { throw new Error('disk full'); } }) };
  await assert.rejects(forgetSessionResidue(failing, 'private', { tmp: root, dshHome: root }), /disk full/);
});

test('a generated file that cannot be removed fails the cleanup, and its record stays for the retry', async (t) => {
  const root = await mkdtemp(join(tmpdir(), 'dsh-residue-'));
  const folder = join(root, 'workspace', 'generated');
  t.after(async () => { await chmod(folder, 0o700); await rm(root, { recursive: true, force: true }); });
  const picture = join(folder, 'cat.png'), works = join(root, 'media', 'dsh-media', 'works', '2026-12-31'), index = join(works, 'm_1.json');
  await mkdir(folder, { recursive: true });
  await mkdir(works, { recursive: true });
  await writeFile(picture, 'x');
  await writeFile(index, JSON.stringify({ sessionId: 'private', cwd: join(root, 'workspace'), media: { items: [{ path: picture }] } }));
  await chmod(folder, 0o500);
  const forget = () => forgetSessionResidue({ get: () => undefined }, 'private', { media: true, tmp: join(root, 'none'), dshHome: root });
  // The deletion logs the message: it must not carry the picture's name.
  await assert.rejects(forget(), (error) => error.code === 'EACCES' && !error.message.includes('cat.png'));
  assert.equal(existsSync(index), true);
  await chmod(folder, 0o700);
  await forget();
  assert.deepEqual([picture, index].map(existsSync), [false, false]);
});
