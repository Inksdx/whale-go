part of 'companion_memory_store.dart';

typedef CompanionMapKey = ({String taskId, int revision});
typedef CompanionMapClaim = ({CompanionMapKey key, String attemptId, String executorId, String address});

/// `map.handoff` receipts for a platform whose map executor runs in this
/// isolate (iOS): the system SQLite in Swift and the bundled one here must not
/// open the same file in one process. Same rows, states and reasons as
/// Android's CompanionMapLedger.kt, which writes them itself and never calls these.
extension CompanionMapLedger on CompanionMemoryStore {
  /// The map link recorded in a receipt; Swift's CompanionMapAddress builds the same.
  static String uri(String address) => 'https://maps.apple.com/?q=${Uri.encodeComponent(address)}';

  /// A short scope for one explicit handoff. Old rows are not execution history.
  void openMapHandoffScope({required String scopeId, required String sourceSessionId}) => _transaction(() {
    _db.execute('DELETE FROM companion_map_scopes');
    _db.execute('INSERT INTO companion_map_scopes(scope_id,source_session_id,closed) VALUES(?,?,0)', [
      scopeId,
      sourceSessionId,
    ]);
  });

  /// The committed claim is the possible-effect boundary. Call the system right
  /// after it, with nothing awaited in between, and only with the claim this
  /// returns: an earlier claim without a known not-performed result is never
  /// claimed again. A blocked attempt is recorded and returns null.
  CompanionMapClaim? mapHandoffClaim(
    CompanionMapKey key,
    String executorId,
    String scopeId, {
    required bool foreground,
  }) => _transaction(() {
    final rows = _db.select(
      '''
      SELECT r.*,t.current_rev,t.source_session_id,m.address,m.target_kind,m.package_name,m.component_name,
        m.package_uid,m.target_label
      FROM companion_tasks t JOIN companion_task_revisions r ON r.task_id=t.task_id
        JOIN companion_map_revisions m ON m.task_id=r.task_id AND m.task_rev=r.task_rev
      WHERE t.kind='phone.map_open' AND r.task_id=? AND r.task_rev=?
    ''',
      [key.taskId, key.revision],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    if (row['current_rev'] != row['task_rev'] ||
        row['executor_id'] != executorId ||
        row['cancel_requested'] == 1 ||
        row['operation'] == 'cancel' ||
        !const ['queued', 'waiting'].contains(row['state']) ||
        _mapMayHaveHandedOff(key.taskId)) {
      return null;
    }
    final claim = (key: key, attemptId: _createId(), executorId: executorId, address: row['address']! as String);
    final detail = {
      'uri': uri(claim.address),
      'targetKind': row['target_kind'],
      if (row['target_kind'] != 'choice')
        'target': {
          'packageName': row['package_name'],
          'componentName': row['component_name'],
          'uid': row['package_uid'],
          'label': row['target_label'],
        },
    };
    final scope = _db.select('SELECT source_session_id,closed FROM companion_map_scopes WHERE scope_id=?', [scopeId]);
    final reason = scope.isEmpty || scope.single['closed'] != 0
        ? 'map_scope_closed'
        : scope.single['source_session_id'] != row['source_session_id']
        ? 'map_room_changed'
        : foreground
        ? null
        : 'map_foreground_unavailable';
    final now = _checkedNow();
    if (reason != null) {
      _mapReceipt(claim, now, 'blocked', 'not_performed', {...detail, 'result': 'not_dispatched', 'reason': reason});
      _mapState(key, 'waiting', reason, now);
      return null;
    }
    _mapReceipt(claim, now, 'claimed', null, detail);
    _mapState(key, 'unknown', 'map_handoff_pending', now);
    return claim;
  });

  /// What the system call came to. [blocked] is a reason it certainly did not
  /// start; [accepted] is whether the system took the link, null when the call
  /// itself failed, which stays unknown. An old revision's result never changes
  /// current_rev or a later cancellation.
  void mapHandoffResult(CompanionMapClaim claim, {bool? accepted, String? blocked}) => _transaction(() {
    final pending = _db.select(
      '''
      SELECT detail_json FROM companion_task_receipts c
      WHERE c.task_id=? AND c.task_rev=? AND c.step_key='map.handoff' AND c.attempt_id=? AND c.event_kind='claimed'
        AND NOT EXISTS(SELECT 1 FROM companion_task_receipts done
          WHERE done.task_id=c.task_id AND done.task_rev=c.task_rev AND done.step_key=c.step_key
            AND done.attempt_id=c.attempt_id AND done.event_kind IN ('returned','failed','blocked','skipped'))
    ''',
      [claim.key.taskId, claim.key.revision, claim.attemptId],
    );
    if (pending.isEmpty) return;
    final (result, state, event, outcome, reason) = blocked != null
        ? ('not_dispatched', 'waiting', 'blocked', 'not_performed', blocked)
        : switch (accepted) {
            true => ('handoff_dispatched', 'done', 'returned', 'succeeded', null),
            false => ('not_dispatched', 'failed', 'failed', 'not_performed', 'map_handler_unavailable'),
            null => ('handoff_unconfirmed', 'unknown', 'failed', 'unknown', 'map_handoff_unconfirmed'),
          };
    final now = _checkedNow();
    _mapReceipt(claim, now, event, outcome, {
      ...jsonDecode(pending.single['detail_json']! as String) as Map<String, Object?>,
      'result': result,
      'reason': ?reason,
    });
    _mapState(claim.key, state, reason, now);
  });

  void _mapState(CompanionMapKey key, String state, String? reason, int now) => _db.execute(
    'UPDATE companion_task_revisions SET state=?,wait_reason=?,updated_at_ms=? WHERE task_id=? AND task_rev=?',
    [state, reason, now, key.taskId, key.revision],
  );

  void _mapReceipt(CompanionMapClaim claim, int now, String event, String? outcome, Map<String, Object?> detail) =>
      _db.execute(
        '''
        INSERT INTO companion_task_receipts(task_id,task_rev,step_key,attempt_id,event_kind,executor_id,occurred_at_ms,
          effect_id,outcome,detail_json)
        VALUES(?,?,'map.handoff',?,?,?,?,?,?,?)
      ''',
        [
          claim.key.taskId,
          claim.key.revision,
          claim.attemptId,
          event,
          claim.executorId,
          now,
          'map:${claim.key.taskId}:${claim.key.revision}:${claim.attemptId}',
          outcome,
          jsonEncode(detail),
        ],
      );
}
