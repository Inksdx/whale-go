import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/services.dart';

/// The iOS map executor. Android's CompanionMapPlugin.kt opens memory.sqlite
/// itself; here Swift only says whether the app is in front and passes the
/// address to Apple Maps, and every database write stays with [store], because
/// a second SQLite library on the same file in one process drops the other's
/// POSIX locks. [scopeId] is the scope Swift just granted this page.
///
/// Nothing is awaited between the committed claim and the platform message, so
/// a cancellation or a closed page either blocks the claim or comes after the
/// handoff has left; Android holds its final gate and the launch in one write
/// transaction instead. An unanswered or failed call stays unknown: it is never
/// sent again.
Future<void> handoffCompanionMapOnIos(
  MethodChannel channel,
  CompanionMemoryStore store,
  CompanionMapKey key,
  String scopeId,
  String sourceSessionId,
) async {
  try {
    store.openMapHandoffScope(scopeId: scopeId, sourceSessionId: sourceSessionId);
    final executor = (await channel.invokeMapMethod<String, Object?>('capabilities'))!['executorId']! as String;
    final foreground = await channel.invokeMethod<bool>('foreground') == true;
    final claim = store.mapHandoffClaim(key, executor, scopeId, foreground: foreground);
    if (claim == null) return;
    Map<String, Object?>? answer;
    try {
      answer = await channel.invokeMapMethod<String, Object?>('open', {'address': claim.address, 'scopeId': scopeId});
    } on Exception {
      // Whether iOS took the link is not known.
    }
    // If this write fails after the system call, the committed claim stays unknown.
    store.mapHandoffResult(claim, accepted: answer?['accepted'] as bool?, blocked: answer?['blocked'] as String?);
  } on StateError {
    // The room closed its store mid-run. A committed claim stays as it is.
  }
}
