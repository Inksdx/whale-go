import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/services.dart';

Future<void> _tail = Future.value();

/// The iOS reminder executor. Android runs CompanionReminderRunner.kt in a
/// native process that opens memory.sqlite itself; here Swift only talks to
/// UNUserNotificationCenter and every database write stays with [store],
/// because a second SQLite library on the same file in one process drops the
/// other's POSIX locks. [taskId] resumes one task, null recovers all of them.
///
/// Runs one at a time, like Android's single executor thread: an add for an
/// older revision must not land after the cancel that replaced it.
Future<void> runCompanionRemindersOnIos(MethodChannel channel, CompanionMemoryStore store, {String? taskId}) {
  final run = _tail.then((_) async {
    try {
      final executor = (await _capabilities(channel, ask: false))['executorId']! as String;
      for (final id in taskId == null ? store.reminderRecovery(executor) : [taskId]) {
        await _resume(channel, store, executor, id);
      }
    } on StateError {
      // The room closed its store mid-run. Committed claims stay; the next start recovers.
    }
  });
  _tail = run.catchError((Object _) {});
  return run;
}

Future<Map<String, Object?>> _capabilities(MethodChannel channel, {required bool ask}) async =>
    (await channel.invokeMapMethod<String, Object?>('capabilities', {'ask': ask}))!;

Future<void> _resume(MethodChannel channel, CompanionMemoryStore store, String executor, String taskId) async {
  final initial = store.task(taskId);
  if (initial == null ||
      initial['kind'] != 'phone.reminder' ||
      initial['executor_id'] != executor || // Do not adopt a restored task.
      (initial['operation'] == 'cancel' && initial['state'] == 'cancelled') ||
      initial['notification_claim_id'] != null) {
    return;
  }
  final key = (taskId: taskId, revision: initial['task_rev']! as int);
  final tag = 'dsh-reminder:$taskId:${key.revision}';
  final epoch = initial['epoch_ms'] as int?;
  if (initial['state'] == 'done' && epoch != null && epoch <= store.reminderNow) {
    // Nothing of ours ran when the system rang it; settle what it left behind.
    final active = (await channel.invokeListMethod<String>('delivered'))!.contains(tag);
    final allowed = (await _capabilities(channel, ask: false))['appNotifications'] == true;
    store.reminderFired(key, executor, active: active, allowed: allowed);
    return;
  }
  if (!store.reminderAccepted(key, executor)) return;
  for (final old in store.reminderOldSchedules(key)) {
    final stopped = await _effect(
      store,
      key,
      executor,
      'alarm.cancel:$old',
      'dsh-reminder://alarm/$taskId/$old',
      'running',
      () => channel.invokeMethod<void>('cancel', {'id': 'dsh-reminder:$taskId:$old'}),
    );
    if (!stopped) return;
  }
  final row = store.task(taskId);
  if (row == null || row['task_rev'] != key.revision) return;
  if (row['operation'] == 'cancel' || row['cancel_requested'] == 1) {
    store.reminderFinish(key, executor, 'cancelled');
  } else if (epoch == null) {
    store.reminderFinish(key, executor, 'waiting', initial['wait_reason'] as String? ?? 'invalid_time');
  } else if (epoch <= store.reminderNow) {
    store.reminderBlocked(key, executor, 'time_passed'); // Recovery does not replay a missed notification.
  } else if ((await _capabilities(channel, ask: true))['appNotifications'] != true) {
    // Unlike an Android alarm, iOS keeps no request for an app it may not
    // notify, so this one is not set yet. Waiting is picked up again on return
    // from Settings and at the next start.
    store.reminderFinish(key, executor, 'waiting', 'notifications_disabled');
  } else {
    await _effect(
      store,
      key,
      executor,
      'alarm.register',
      'dsh-reminder://alarm/$taskId/${key.revision}',
      'done',
      () => channel.invokeMethod<void>('schedule', {'id': tag, 'epochMs': epoch, 'text': row['reminder_text']}),
    );
  }
}

Future<bool> _effect(
  CompanionMemoryStore store,
  CompanionReminderKey key,
  String executor,
  String step,
  String effectId,
  String completedState,
  Future<void> Function() effect,
) async {
  final attempt = store.reminderClaimEffect(key, step, effectId, executor);
  if (attempt == null) return false;
  Object? error;
  try {
    await effect();
  } on Exception catch (caught) {
    error = caught;
  }
  // If this write fails after the system call, the committed claim stays unknown.
  store.reminderEffectResult(key, step, attempt, effectId, executor, error: error, completedState: completedState);
  return error == null;
}
