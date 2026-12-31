part of 'companion_memory_store.dart';

typedef CompanionReminderKey = ({String taskId, int revision});

/// Executor receipts for a platform whose reminder executor runs in this
/// isolate (iOS): the system SQLite in Swift and the bundled one here must not
/// open the same file in one process. Same rows and rules as Android's
/// CompanionReminderLedger.kt, which writes them itself and never calls these.
extension CompanionReminderLedger on CompanionMemoryStore {
  int get reminderNow => _checkedNow();

  /// Current reminders still owed a system call, then those whose time passed
  /// after a successful registration and whose outcome is not yet recorded.
  List<String> reminderRecovery(String executorId) {
    final now = _checkedNow();
    return [
      for (final row in _db.select(
        '''
        SELECT t.task_id FROM companion_tasks t JOIN companion_task_revisions r
          ON r.task_id=t.task_id AND r.task_rev=t.current_rev
        WHERE t.kind='phone.reminder' AND r.executor_id=?
          AND ((r.operation='cancel' AND r.state!='cancelled') OR
               (r.operation='amend' AND r.epoch_ms IS NULL AND EXISTS(
                 SELECT 1 FROM companion_task_receipts old WHERE old.task_id=t.task_id
                   AND old.task_rev<r.task_rev AND old.step_key='alarm.register' AND old.event_kind='claimed')) OR
               (r.operation!='cancel' AND r.epoch_ms>? AND r.cancel_requested=0
                AND r.notification_claim_id IS NULL AND r.state!='failed') OR
               (r.operation!='cancel' AND r.epoch_ms<=? AND r.cancel_requested=0
                AND r.notification_claim_id IS NULL AND r.state='done' AND NOT EXISTS(
                 SELECT 1 FROM companion_task_receipts n WHERE n.task_id=t.task_id
                   AND n.task_rev=r.task_rev AND n.step_key='notification')))
        ORDER BY t.task_id
      ''',
        [executorId, now, now],
      ))
        row['task_id'] as String,
    ];
  }

  /// Earlier revisions that may still have a request with the system.
  List<int> reminderOldSchedules(CompanionReminderKey key) => [
    for (final row in _db.select(
      '''
      SELECT DISTINCT old.task_rev FROM companion_task_receipts old
      WHERE old.task_id=? AND old.task_rev<? AND old.step_key='alarm.register' AND old.event_kind='claimed'
        AND NOT EXISTS(SELECT 1 FROM companion_task_receipts stopped
          WHERE stopped.task_id=old.task_id AND stopped.task_rev>old.task_rev
            AND stopped.step_key='alarm.cancel:'||old.task_rev
            AND stopped.event_kind='returned' AND stopped.outcome='succeeded')
      ORDER BY old.task_rev
    ''',
      [key.taskId, key.revision],
    ))
      row['task_rev'] as int,
  ];

  bool reminderAccepted(CompanionReminderKey key, String executorId) => _transaction(() {
    final row = _reminderCurrent(key, executorId);
    if (row == null) return false;
    final now = _checkedNow();
    _reminderReceipt(key, 'executor', _createId(), 'accepted', executorId, now);
    if (row['state'] == 'queued' || row['state'] == 'waiting') _reminderState(key, 'running', null, now);
    return true;
  });

  /// The committed claim is the possible-effect boundary: call the system only
  /// with the attempt this returns, and write its result afterwards.
  String? reminderClaimEffect(CompanionReminderKey key, String step, String effectId, String executorId) =>
      _transaction(() {
        final row = _reminderCurrent(key, executorId);
        final now = _checkedNow();
        if (row == null ||
            (step == 'alarm.register' &&
                (row['cancel_requested'] == 1 ||
                    row['operation'] == 'cancel' ||
                    row['notification_claim_id'] != null ||
                    row['epoch_ms'] == null ||
                    (row['epoch_ms'] as int) <= now))) {
          return null;
        }
        final attempt = _createId();
        _reminderReceipt(key, step, attempt, 'claimed', executorId, now, effectId: effectId);
        _reminderState(key, 'unknown', null, now);
        return attempt;
      });

  void reminderEffectResult(
    CompanionReminderKey key,
    String step,
    String attempt,
    String effectId,
    String executorId, {
    Object? error,
    String? completedState,
  }) => _transaction(() {
    final now = _checkedNow();
    _reminderReceipt(
      key,
      step,
      attempt,
      error == null ? 'returned' : 'failed',
      executorId,
      now,
      effectId: effectId,
      outcome: error == null ? 'succeeded' : 'unknown',
      detail: error == null ? null : {'errorClass': '${error.runtimeType}'},
    );
    if (error != null) {
      _reminderState(key, 'unknown', 'system_call_failed', now);
    } else if (completedState != null) {
      _reminderState(key, completedState, null, now);
    }
  });

  void reminderBlocked(CompanionReminderKey key, String executorId, String reason) => _transaction(() {
    final row = _reminderCurrent(key, executorId);
    if (row == null) return;
    final now = _checkedNow();
    _reminderReceipt(
      key,
      'executor',
      _createId(),
      'blocked',
      executorId,
      now,
      outcome: 'not_performed',
      detail: {'reason': reason},
    );
    _reminderState(key, row['state'] == 'unknown' ? 'unknown' : 'failed', reason, now);
  });

  void reminderFinish(CompanionReminderKey key, String executorId, String state, [String? reason]) =>
      _transaction(() {
        if (_reminderCurrent(key, executorId) != null) _reminderState(key, state, reason, _checkedNow());
      });

  /// The system rang a registered reminder with nobody running. [active] is the
  /// notification still on the phone; [allowed] is notification permission now.
  /// With neither, nothing shows it was displayed, and no claim is written.
  void reminderFired(CompanionReminderKey key, String executorId, {required bool active, required bool allowed}) =>
      _transaction(() {
        final row = _reminderCurrent(key, executorId);
        final now = _checkedNow();
        final seen = _db.select(
          '''
          SELECT step_key FROM companion_task_receipts WHERE task_id=? AND task_rev=?
            AND (step_key='notification' OR (step_key='alarm.register' AND event_kind='claimed'))
        ''',
          [key.taskId, key.revision],
        );
        if (row == null ||
            row['cancel_requested'] == 1 ||
            row['operation'] == 'cancel' ||
            row['notification_claim_id'] != null ||
            row['epoch_ms'] == null ||
            (row['epoch_ms'] as int) > now ||
            seen.isEmpty ||
            seen.any((receipt) => receipt['step_key'] == 'notification')) {
          return;
        }
        final tag = 'dsh-reminder:${key.taskId}:${key.revision}';
        _reminderReceipt(key, 'notification', _createId(), 'received', executorId, now, effectId: tag);
        if (!active && !allowed) {
          _reminderReceipt(
            key,
            'notification',
            _createId(),
            'blocked',
            executorId,
            now,
            effectId: tag,
            outcome: 'not_performed',
            detail: {'reason': 'notifications_disabled'},
          );
          return;
        }
        final claim = _createId();
        _db.execute(
          '''
          UPDATE companion_task_revisions SET notification_claim_id=?,notification_claimed_at_ms=?,
            wait_reason=CASE WHEN state='done' THEN NULL ELSE wait_reason END,updated_at_ms=?
          WHERE task_id=? AND task_rev=?
        ''',
          [claim, now, now, key.taskId, key.revision],
        );
        _reminderReceipt(key, 'notification', claim, 'claimed', executorId, now, effectId: tag);
        _reminderReceipt(key, 'notification', claim, 'returned', executorId, now, effectId: tag, outcome: 'succeeded');
        if (active) {
          _reminderReceipt(key, 'notification', _createId(), 'active_observed', executorId, now, effectId: tag);
        }
      });

  Row? _reminderCurrent(CompanionReminderKey key, String executorId) {
    final rows = _db.select(
      '''
      SELECT r.* FROM companion_task_revisions r JOIN companion_tasks t ON t.task_id=r.task_id
      WHERE r.task_id=? AND r.task_rev=? AND t.current_rev=r.task_rev AND t.kind='phone.reminder' AND r.executor_id=?
    ''',
      [key.taskId, key.revision, executorId],
    );
    return rows.isEmpty ? null : rows.single;
  }

  void _reminderState(CompanionReminderKey key, String state, String? reason, int now) => _db.execute(
    'UPDATE companion_task_revisions SET state=?,wait_reason=?,updated_at_ms=? WHERE task_id=? AND task_rev=?',
    [state, reason, now, key.taskId, key.revision],
  );

  void _reminderReceipt(
    CompanionReminderKey key,
    String step,
    String attempt,
    String event,
    String executorId,
    int now, {
    String? effectId,
    String? outcome,
    Map<String, Object?>? detail,
  }) => _db.execute(
    '''
    INSERT INTO companion_task_receipts(task_id,task_rev,step_key,attempt_id,event_kind,executor_id,occurred_at_ms,
      effect_id,outcome,detail_json)
    VALUES(?,?,?,?,?,?,?,?,?,?)
  ''',
    [
      key.taskId,
      key.revision,
      step,
      attempt,
      event,
      executorId,
      now,
      effectId,
      outcome,
      detail == null ? null : jsonEncode(detail),
    ],
  );
}
