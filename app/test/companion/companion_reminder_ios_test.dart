// The iOS executor (lib/companion/companion_reminder_ios.dart) against a real
// store and a stand-in for UNUserNotificationCenter behind the method channel.
// Nothing here proves that Swift or a physical notification ran.
import 'dart:io';

import 'package:dsh_app/companion/companion_reminder.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

const _channel = MethodChannel('dsh/companion_reminders');
const _start = 1772877000000;
const _due = 1772964600000; // 2026-03-08 03:10 PDT

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late CompanionMemoryStore store;
  late int now;
  late int due;
  late String permission;
  late Map<String, int> pending;
  late List<String> delivered;
  late List<String> methods;
  var scheduleFails = false;
  const reminders = CompanionReminders();

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    root = Directory.systemTemp.createTempSync('companion-reminder-ios');
    now = _start;
    due = _due;
    store = CompanionMemoryStore(sqlite3.open('${root.path}/memory.sqlite'), nowMilliseconds: () => now);
    permission = 'granted';
    pending = {};
    delivered = [];
    methods = [];
    scheduleFails = false;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      methods.add(call.method);
      final args = call.arguments as Map?;
      switch (call.method) {
        case 'clock':
          return {'utcMs': now, 'zoneId': 'America/Los_Angeles', 'offsetSeconds': -28800};
        case 'resolve':
          return {
            'kind': 'unique',
            'moments': [
              {'epochMs': due, 'offsetSeconds': -25200},
            ],
          };
        case 'capabilities':
          if (permission == 'notDetermined' && args?['ask'] == true) permission = 'granted';
          return {'executorId': 'installation-A', 'appNotifications': permission == 'granted'};
        case 'schedule':
          if (scheduleFails) throw PlatformException(code: 'reminder_platform');
          pending[args!['id'] as String] = args['epochMs'] as int;
          return null;
        case 'cancel':
          pending.remove(args!['id']);
          return null;
        case 'delivered':
          return delivered;
        default:
          throw MissingPluginException(call.method);
      }
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    store.close();
    root.deleteSync(recursive: true);
  });

  Future<MemoryRow> say(String id, String text, {MemoryRow? previous}) async {
    final source = store.submitMessage(
      id: id,
      sessionId: store.lightSessionId,
      text: text,
      saidAtUtc: now,
      offsetMinutes: -480,
      zoneId: 'America/Los_Angeles',
      offsetSeconds: -28800,
    );
    final result = await reminders.submit(
      store: store,
      source: source,
      part: parseCompanionReminders(text).single,
      roomMode: 'light',
      previous: previous,
      isCurrent: () => true,
    );
    return result.task;
  }

  Future<MemoryRow> create() => say('m1', '2026-03-08 03:10 America/Los_Angeles提醒我带钥匙');

  List<String> receipts(MemoryRow task, String step) => [
    for (final receipt in store.taskReceipts(task['task_id']! as String))
      if (receipt['step_key'] == step) '${receipt['task_rev']}:${receipt['event_kind']}:${receipt['outcome']}',
  ];

  test('create is set only once the system took the request; amend replaces it and cancel removes it', () async {
    final created = await create();
    final id = created['task_id']! as String;
    expect((created['state'], created['wait_reason']), ('done', null));
    expect(pending, {'dsh-reminder:$id:1': _due});
    expect(receipts(created, 'alarm.register'), ['1:claimed:null', '1:returned:succeeded']);
    expect(methods, isNot(contains('wake')));

    due = _due + 600000;
    final amended = await say('m2', '改到2026-03-08 03:20 America/Los_Angeles', previous: created);
    expect((amended['task_rev'], amended['state']), (2, 'done'));
    expect(pending, {'dsh-reminder:$id:2': due});

    final cancelled = await say('m3', '取消提醒', previous: amended);
    expect((cancelled['task_rev'], cancelled['state']), (3, 'cancelled'));
    expect(pending, isEmpty);
    expect(receipts(cancelled, 'alarm.cancel:2'), ['3:claimed:null', '3:returned:succeeded']);
  });

  test('an undecided permission is asked for; a refusal leaves the reminder unset until it is allowed', () async {
    permission = 'notDetermined';
    expect((await create())['state'], 'done');
    expect(pending, hasLength(1));

    permission = 'denied';
    due = _due + 600000;
    final refused = await say('m2', '2026-03-08 03:20 America/Los_Angeles提醒我带伞');
    expect((refused['state'], refused['wait_reason']), ('waiting', 'notifications_disabled'));
    expect(pending, hasLength(1));
    expect(receipts(refused, 'alarm.register'), isEmpty);

    permission = 'granted';
    await reminders.wake(refused['task_id']! as String, store);
    final allowed = store.task(refused['task_id']! as String)!;
    expect((allowed['state'], allowed['wait_reason']), ('done', null));
    expect(pending, hasLength(2));
  });

  test('a request the system refused is unknown, never set', () async {
    scheduleFails = true;
    final task = await create();
    expect((task['state'], task['wait_reason']), ('unknown', 'system_call_failed'));
    expect(receipts(task, 'alarm.register'), ['1:claimed:null', '1:failed:unknown']);
  });

  test('recover puts back a pending request the system lost and never rings a passed one again', () async {
    final task = await create();
    final tag = 'dsh-reminder:${task['task_id']}:1';
    pending.clear();
    await reminders.recover(store);
    expect(pending, {tag: _due});
    expect(methods, isNot(contains('recover')));

    // The system rang it while the app was closed and it is still on the phone.
    now = _due + 1000;
    pending.clear();
    delivered = [tag];
    await reminders.recover(store);
    await reminders.recover(store);
    final rung = store.task(task['task_id']! as String)!;
    expect(rung['state'], 'done');
    expect(rung['notification_claim_id'], isNotNull);
    expect(receipts(rung, 'notification'), [
      '1:received:null',
      '1:claimed:null',
      '1:returned:succeeded',
      '1:active_observed:null',
    ]);
    expect(pending, isEmpty);
  });

  test('a passed reminder with notifications off and nothing on the phone gets no delivery claim', () async {
    final task = await create();
    now = _due + 1000;
    pending.clear();
    permission = 'denied';
    await reminders.recover(store);
    await reminders.recover(store);
    final after = store.task(task['task_id']! as String)!;
    expect(after['notification_claim_id'], isNull);
    expect(receipts(after, 'notification'), ['1:received:null', '1:blocked:not_performed']);
  });

  test('an overdue reminder that was never set fails as passed instead of ringing late', () async {
    permission = 'denied';
    final task = await create();
    permission = 'granted';
    now = _due + 1000;
    await reminders.recover(store);
    expect(store.task(task['task_id']! as String)!['state'], 'waiting');
    await reminders.wake(task['task_id']! as String, store);
    final after = store.task(task['task_id']! as String)!;
    expect((after['state'], after['wait_reason']), ('failed', 'time_passed'));
    expect(pending, isEmpty);
  });

  test('another installation\'s reminder is left alone', () async {
    final task = await create();
    pending.clear();
    store.close();
    final db = sqlite3.open('${root.path}/memory.sqlite');
    db.execute("UPDATE companion_task_revisions SET executor_id='installation-B'");
    store = CompanionMemoryStore(db, nowMilliseconds: () => now);
    await reminders.recover(store);
    await reminders.wake(task['task_id']! as String, store);
    expect(pending, isEmpty);
  });
}
