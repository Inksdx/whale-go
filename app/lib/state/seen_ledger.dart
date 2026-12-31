// What this phone has seen of one list of conversations (a host's own, or one
// external agent's on a host), kept in the preferences under the list's key:
//
// * when each one last stopped, answered or failed. No list says that for
//   sure: DSH's `updatedAt` is the last prompt's time, an agent's may be the
//   answer's, the prompt's or missing. So the phone notes that a conversation
//   it saw running no longer runs, also across a restart. It is unread from
//   then on, until it is looked at.
// * the time its Host gave each one when the person last looked at it. Well
//   past that: it moved on elsewhere, unread. Everything in the first list
//   ever read counts as looked at.
//
// The Host's times are only compared with each other, never with the phone's
// clock, so clocks apart neither hide an unread row nor leave one for good.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dsh_client/dsh_client.dart' show SessionSummary;
import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hosts_state.dart';

/// One conversation as its Host has it: [at] its time there (ms, 0: none).
typedef SeenRow = ({String id, int at, bool running});

/// When a conversation stopped: [at], the time its row shows, and [host], the
/// time the Host had for it then.
typedef SeenStop = ({int host, int at});

/// What the time of a row is.
enum SeenTimes {
  /// DSH's list: its last prompt's.
  prompts,

  /// An agent's list: its answer's, if it moved on since the row ran.
  answers,

  /// An agent's chat: as [answers], but by the chat's log, not the list.
  chat,
}

/// "Now" for the stop times (tests move it).
final seenClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The key of [host]'s own conversations.
String seenKeyFor(HostRef host) => 'drawer.seen.${host.kind.name}.${host.id}';

/// The key of [backend]'s sessions on [host]. Any agent's: nothing here knows
/// which one it is.
String agentSeenKeyFor(HostRef host, String backend) => 'agent.seen.${host.kind.name}.${host.id}.$backend';

class SeenLedger {
  const SeenLedger({
    this.loaded = false,
    this.baseline,
    this.seen = const {},
    this.stopped = const {},
    this.unseen = const {},
    this.running = const {},
  });

  factory SeenLedger.fromJson(Map<String, Object?> json) => SeenLedger(
    loaded: true,
    baseline: json['baseline'] as int?,
    seen: _times(json['seen']),
    stopped: {
      for (final MapEntry(:key, :value) in (json['stopped'] as Map<String, Object?>? ?? const {}).entries)
        if (value case [final int host, final int at]) key: (host: host, at: at),
    },
    unseen: {...?(json['unseen'] as List?)?.cast<String>()},
    running: _times(json['running']),
  );

  static Map<String, int> _times(Object? json) => {...?(json as Map<String, Object?>?)?.cast<String, int>()};

  final bool loaded;

  /// Everything its Host dates at or before this counts as seen (set on first sight).
  final int? baseline;

  /// The Host's time of each conversation when it was last looked at.
  final Map<String, int> seen;

  /// When each was last seen to have stopped.
  final Map<String, SeenStop> stopped;

  /// Stopped, and not looked at since.
  final Set<String> unseen;

  /// Running when last heard of, with the Host's time then: kept, so that one
  /// stopping while the app is closed is noticed too.
  final Map<String, int> running;

  Map<String, Object?> toJson() => {
    'baseline': ?baseline,
    'seen': seen,
    'stopped': {
      for (final MapEntry(:key, :value) in stopped.entries) key: [value.host, value.at],
    },
    'unseen': [...unseen],
    'running': running,
  };

  /// Whether [at] is news after [before]: an agent's file is stamped a moment
  /// after its last word reached the phone.
  static bool _past(int at, int before) => at > before + 10000;

  /// The Host's own time of a row that may have been [dated].
  int _hostTime(String id, int at) => switch (stopped[id]) {
    final stop? when stop.at == at => stop.host,
    _ => at,
  };

  /// The time a row shows: when it stopped, unless its Host's time [at] has
  /// moved on since.
  int timeOf(String id, int at) => switch (stopped[id]) {
    final stop? when !_past(at, stop.host) => stop.at,
    _ => at,
  };

  /// Whether [id], at [at] in its list, moved on since it was last looked at.
  bool unread(String id, int at) =>
      unseen.contains(id) || (baseline != null && _past(_hostTime(id, at), seen[id] ?? baseline!));

  /// [session] dated by when it stopped.
  SessionSummary dated(SessionSummary session) {
    final at = session.updatedAt.millisecondsSinceEpoch;
    final time = timeOf(session.sessionId, at);
    return time == at ? session : session.copyWith(updatedAt: DateTime.fromMillisecondsSinceEpoch(time));
  }
}

class SeenLedgerController extends Notifier<SeenLedger> {
  SeenLedgerController(this.key);

  final String key;

  /// Times kept; past that the oldest go.
  static const _kept = 500;

  /// What was told before the preferences answered.
  final _early = <void Function()>[];

  /// The conversation left last, at rest but not yet in its list, and when
  /// (the phone's clock).
  ({String id, int at})? _left;

  int get _now => ref.read(seenClockProvider)().millisecondsSinceEpoch;

  @override
  SeenLedger build() {
    unawaited(_load());
    return const SeenLedger();
  }

  Future<void> _load() async {
    SeenLedger loaded;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(key);
      loaded = raw == null
          ? const SeenLedger(loaded: true)
          : SeenLedger.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } catch (_) {
      loaded = const SeenLedger(loaded: true);
    }
    if (!ref.mounted) return;
    state = loaded;
    for (final told in _early) {
      told();
    }
    _early.clear();
  }

  /// Takes in [rows] as they are now: notes what stopped, and that [viewed]
  /// (the conversation on screen) has been looked at.
  void observe(Iterable<SeenRow> rows, {String? viewed, SeenTimes times = SeenTimes.prompts}) {
    if (!state.loaded) {
      final kept = rows.toList();
      _early.add(() => observe(kept, viewed: viewed, times: times));
      return;
    }
    final now = _now;
    final running = {...state.running};
    final stopped = {...state.stopped};
    final unseen = {...state.unseen};
    final seen = {...state.seen};
    int? newest;
    for (final row in rows) {
      final id = row.id;
      final at = state._hostTime(id, row.at);
      newest = math.max(newest ?? 0, at);
      var looked = id == viewed;
      if (row.running) {
        running[id] = math.max(running[id] ?? 0, at);
      } else if (running.remove(id) case final ran?) {
        // Two seconds: a list may stamp the prompt just after the turn began.
        if (times != SeenTimes.prompts && ran > 0 && at > ran + 2000) {
          stopped[id] = (host: at, at: at);
        } else {
          // shortcut: a chat whose log lost the turn's end can't say what the list will, so the
          // phone's clock stands in for it; needs the end from the Host if clocks are far apart.
          stopped[id] = (host: times == SeenTimes.chat ? now : at, at: math.max(now, at + 1));
        }
        unseen.add(id);
        looked |= _left?.id == id && now - _left!.at < 15000;
      }
      if (looked) _look(id, at, seen: seen, stopped: stopped, unseen: unseen);
    }
    _save(
      baseline: state.baseline ?? (times == SeenTimes.chat ? null : newest),
      seen: seen,
      stopped: stopped,
      unseen: unseen,
      running: running,
    );
  }

  /// The person left [row], having seen what it had. One that had stopped by
  /// then (as the chat knew: the list may lag) is no news when the list says so.
  void leave(SeenRow row) {
    if (!state.loaded) {
      _early.add(() => leave(row));
      return;
    }
    _left = !row.running && state.running.containsKey(row.id) ? (id: row.id, at: _now) : null;
    final seen = {...state.seen};
    final unseen = {...state.unseen};
    _look(row.id, state._hostTime(row.id, row.at), seen: seen, stopped: state.stopped, unseen: unseen);
    _save(baseline: state.baseline, seen: seen, stopped: state.stopped, unseen: unseen, running: state.running);
  }

  void _look(
    String id,
    int at, {
    required Map<String, int> seen,
    required Map<String, SeenStop> stopped,
    required Set<String> unseen,
  }) {
    unseen.remove(id);
    final time = math.max(at, stopped[id]?.host ?? 0);
    if (time > (seen[id] ?? state.baseline ?? 0)) seen[id] = time;
  }

  void _save({
    required int? baseline,
    required Map<String, int> seen,
    required Map<String, SeenStop> stopped,
    required Set<String> unseen,
    required Map<String, int> running,
  }) {
    if (baseline == state.baseline &&
        mapEquals(seen, state.seen) &&
        mapEquals(stopped, state.stopped) &&
        setEquals(unseen, state.unseen) &&
        mapEquals(running, state.running)) {
      return;
    }
    // What falls off the end counts as seen: the baseline moves up to it.
    if (seen.length > _kept) {
      final oldest = seen.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      for (final entry in oldest.take(seen.length - _kept)) {
        seen.remove(entry.key);
        baseline = math.max(baseline ?? 0, entry.value);
      }
    }
    if (stopped.length > _kept) {
      final oldest = stopped.entries.toList()..sort((a, b) => a.value.at.compareTo(b.value.at));
      oldest.take(stopped.length - _kept).forEach((entry) => stopped.remove(entry.key));
    }
    final next = state = SeenLedger(
      loaded: true,
      baseline: baseline,
      seen: seen,
      stopped: stopped,
      unseen: unseen,
      running: running,
    );
    unawaited(() async {
      try {
        await (await SharedPreferences.getInstance()).setString(key, jsonEncode(next.toJson()));
      } catch (_) {
        // Kept in memory for this run.
      }
    }());
  }
}

final seenLedgerProvider = NotifierProvider.family<SeenLedgerController, SeenLedger, String>(SeenLedgerController.new);
