import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { iosToolDescription } from '../ios/phone/descriptions.mjs';

test('every shared phone schema has explicit iOS instructions', () => {
  const catalog = JSON.parse(readFileSync(new URL('../ios/phone/catalog.json', import.meta.url)));
  for (const tool of catalog) assert.match(iosToolDescription(tool.name), /iOS/);
  assert.throws(() => iosToolDescription('future-android-tool'), /Missing iOS description/);
});

test('iOS instructions describe iCTRL, its numbering and native approvals', () => {
  assert.match(iosToolDescription('screen'), /iCTRL.*界面元素.*编号/);
  assert.match(iosToolDescription('screen'), /OCR.*不能 type/);
  assert.match(iosToolDescription('screen'), /没有 background:true/);
  assert.match(iosToolDescription('tap'), /任务授权/);
  assert.match(iosToolDescription('screen'), /不再弹窗或拉回 DSH iPhone/);
  assert.match(iosToolDescription('type'), /密码、验证码和支付交还用户/);
  assert.match(iosToolDescription('collect'), /不是纯只读/);
  assert.match(iosToolDescription('intent'), /不支持 alarm、timer/);
  assert.match(iosToolDescription('handoff'), /恢复画中画.*不等于批准/);
});

test('iOS instructions never send the user to the switches that are gone', () => {
  const catalog = JSON.parse(readFileSync(new URL('../ios/phone/catalog.json', import.meta.url)));
  for (const tool of catalog) {
    assert.doesNotMatch(iosToolDescription(tool.name), /CoreDevice|XCTest|增强|开发者连接|镜像|配对文件|LocalDevVPN/);
  }
});

test('a name that is not found stops to ask instead of trying other names', () => {
  assert.match(iosToolDescription('apps'), /查一次列表.*立刻停下.*不要换名字反复试/);
  assert.match(iosToolDescription('open'), /最多用 apps 查一次.*立刻停下.*不要换名字重试/);
  assert.match(iosToolDescription('type'), /搜不到用户要的内容.*立刻停下.*不要换关键词反复试/);
});
