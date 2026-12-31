// The iOS map executor (lib/companion/companion_maps_ios.dart) and its ledger
// against a real store, with a stand-in for Swift behind the method channel.
// Nothing here proves that Swift ran or that Apple Maps opened.
import 'dart:io';

import 'package:dsh_app/companion/companion_maps.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

const _channel = MethodChannel('dsh/companion_maps');
const _address = ' 文华路 18 号 & A座（入口😀）；q=1#x+y ';
const _maps = CompanionMapSpec(
  address: _address,
  targetKind: 'default',
  packageName: 'com.apple.Maps',
  componentName: 'maps.apple.com',
  packageUid: 0,
  targetLabel: 'Apple Maps',
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late CompanionMemoryStore store;
  late CompanionMapHandoff handoff;
  late bool foreground;
  late Object? Function() system; // What iOS says to `open`; throws when the call fails.
  late List<MethodCall> opened;
  void Function()? beforeForeground;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    root = Directory.systemTemp.createTempSync('companion-maps-ios');
    store = CompanionMemoryStore(sqlite3.open('${root.path}/memory.sqlite'), nowMilliseconds: () => 1795219200000);
    handoff = CompanionMapHandoff(const CompanionMaps());
    foreground = true;
    system = () => {'accepted': true};
    opened = [];
    beforeForeground = null;
    var scopes = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'capabilities':
          return {'executorId': 'installation-A'};
        case 'openScope':
          return {'scopeId': 'scope-${++scopes}'};
        case 'closeScope':
          return null;
        case 'foreground':
          beforeForeground?.call();
          return foreground;
        case 'open':
          opened.add(call);
          return system();
        default:
          throw MissingPluginException(call.method); // `handoff` is Android's.
      }
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    store.close();
    root.deleteSync(recursive: true);
  });

  MemoryRow create(String id) {
    store.submitMessage(
      id: id,
      sessionId: store.lightSessionId,
      text: '在地图打开“$_address”',
      saidAtUtc: 1795219200000,
      offsetMinutes: 480,
    );
    return store.createMapOpenFromMessage(
      messageId: id,
      expectedSourceRev: 1,
      itemNo: 0,
      roomMode: 'light',
      executorId: 'installation-A',
      map: _maps,
    );
  }

  Future<MemoryRow> run(MemoryRow task) async {
    await handoff.execute(store, task, isCurrent: () => true);
    return store.mapTask(task['task_id']! as String)!;
  }

  List<String> receipts(MemoryRow task) => [
    for (final receipt in store.taskReceipts(task['task_id']! as String))
      '${receipt['event_kind']}:${receipt['outcome']}:${(receipt['detail']! as Map)['result']}',
  ];

  test('an accepted link is one claim and one receipt, and is never handed off again', () async {
    final task = create('m1');
    final done = await run(task);
    expect((done['state'], done['wait_reason']), ('done', null));
    expect(receipts(task), ['claimed:null:null', 'returned:succeeded:handoff_dispatched']);
    expect(opened.single.arguments, {'address': _address, 'scopeId': 'scope-1'});
    final detail = store.taskReceipts(task['task_id']! as String).last['detail']! as Map;
    expect(
      detail['uri'],
      'https://maps.apple.com/?q=%20%E6%96%87%E5%8D%8E%E8%B7%AF%2018%20%E5%8F%B7%20%26%20A%E5%BA%A7'
      '%EF%BC%88%E5%85%A5%E5%8F%A3%F0%9F%98%80%EF%BC%89%EF%BC%9Bq%3D1%23x%2By%20',
    );
    expect(detail['target'], {
      'packageName': 'com.apple.Maps',
      'componentName': 'maps.apple.com',
      'uid': 0,
      'label': 'Apple Maps',
    });

    await run(done);
    expect(opened, hasLength(1));
    expect(receipts(task), hasLength(2));
    expect(store.mapHandoffClaim((taskId: task['task_id']! as String, revision: 1), 'installation-A', 'scope-2',
        foreground: true), isNull);
  });

  test('a scope closed before the claim blocks it with nothing sent; a new action may try again', () async {
    final task = create('m1');
    beforeForeground = handoff.close; // The page went away while Swift was being asked.
    final blocked = await run(task);
    expect((blocked['state'], blocked['wait_reason']), ('waiting', 'map_scope_closed'));
    expect(receipts(task), ['blocked:not_performed:not_dispatched']);
    expect(opened, isEmpty);

    beforeForeground = null;
    expect((await run(blocked))['state'], 'done');
    expect(opened, hasLength(1));
  });

  test('another room, another phone and a cancelled agreement are not claimed', () async {
    final task = create('m1');
    final key = (taskId: task['task_id']! as String, revision: 1);
    store.openMapHandoffScope(scopeId: 'other', sourceSessionId: 'light:elsewhere');
    expect(store.mapHandoffClaim(key, 'installation-A', 'other', foreground: true), isNull);
    expect(store.mapTask(key.taskId)!['wait_reason'], 'map_room_changed');

    store.openMapHandoffScope(scopeId: 'here', sourceSessionId: store.lightSessionId);
    expect(store.mapHandoffClaim(key, 'installation-B', 'here', foreground: true), isNull);
    store.submitMessage(id: 'm2', sessionId: store.lightSessionId, text: '取消打开地图', saidAtUtc: 1, offsetMinutes: 480);
    store.cancelMapOpen(taskId: key.taskId, expectedTaskRev: 1, messageId: 'm2', expectedSourceRev: 1, itemNo: 0);
    expect(store.mapHandoffClaim(key, 'installation-A', 'here', foreground: true), isNull);
    expect(store.mapHandoffClaim((taskId: key.taskId, revision: 2), 'installation-A', 'here', foreground: true), isNull);
    expect(receipts(task), ['blocked:not_performed:not_dispatched']);
  });

  test('not in the foreground is blocked, whether Dart or Swift notices', () async {
    final task = create('m1');
    foreground = false;
    final blocked = await run(task);
    expect((blocked['state'], blocked['wait_reason']), ('waiting', 'map_foreground_unavailable'));
    expect(opened, isEmpty);

    foreground = true;
    system = () => {'blocked': 'map_foreground_unavailable'}; // It left the front after the claim.
    final late = await run(blocked);
    expect((late['state'], late['wait_reason']), ('waiting', 'map_foreground_unavailable'));
    expect(receipts(task), [
      'blocked:not_performed:not_dispatched',
      'claimed:null:null',
      'blocked:not_performed:not_dispatched',
    ]);
  });

  test('a refused link failed without an effect', () async {
    final task = create('m1');
    system = () => {'accepted': false};
    final failed = await run(task);
    expect((failed['state'], failed['wait_reason']), ('failed', 'map_handler_unavailable'));
    expect(receipts(task).last, 'failed:not_performed:not_dispatched');
  });

  test('a call that failed stays unknown and is never retried', () async {
    final task = create('m1');
    system = () => throw PlatformException(code: 'map_platform');
    final unknown = await run(task);
    expect((unknown['state'], unknown['wait_reason']), ('unknown', 'map_handoff_unconfirmed'));
    expect(receipts(task), ['claimed:null:null', 'failed:unknown:handoff_unconfirmed']);

    system = () => {'accepted': true};
    await run(unknown);
    expect(opened, hasLength(1));
    expect(store.mapTask(task['task_id']! as String)!['state'], 'unknown');
  });

  test('a claim whose result was never written stays pending and is never retried', () async {
    final task = create('m1');
    final key = (taskId: task['task_id']! as String, revision: 1);
    store.openMapHandoffScope(scopeId: 'lost', sourceSessionId: store.lightSessionId);
    expect(store.mapHandoffClaim(key, 'installation-A', 'lost', foreground: true), isNotNull);
    final pending = store.mapTask(key.taskId)!;
    expect((pending['state'], pending['wait_reason']), ('unknown', 'map_handoff_pending'));

    await run(pending);
    expect(opened, isEmpty);
    expect(receipts(task), ['claimed:null:null']);
  });
}
