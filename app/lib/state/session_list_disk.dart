// The drawer's last confirmed conversation list of this phone's engine, kept across launches: a
// cold start shows it at once (read-only, marked as the last result) until the live list lands.
//
// Who it belongs to. The live identity (read_list_identity.dart) needs the running engine: only
// it can say who is signed in. Before that, two things are known without it: the active host is
// 本机, and where its root is. That is enough to show the rows, because the engine's login lives
// under that root and only this app's process changes it, and every such change drops the file
// first (sign-out) or on arrival (the account part below no longer matches). Other hosts are never
// saved: nothing local vouches for a remote account between launches.
//
// Display only, like the cache it mirrors: CachedSessions' whitelisted fields (id, title, time),
// its bounds, never a write target, never a confirmed list.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../runtime/runtime_bridge.dart' show RuntimePhase;
import '../runtime/runtime_state.dart';
import 'account_state.dart';
import 'hosts_state.dart';
import 'read_list_cache.dart';
import 'read_list_identity.dart';

/// [account] is null until the live identity is known. [starting]: this phone's engine is on its
/// way up, so rows shown meanwhile are being updated, not offline.
typedef SessionListOwner = ({String host, String? account, bool starting});

/// iOS gives the app's container a new name at every update or reinstall and moves the root and
/// this file along with it: the name says nothing about whose rows they are.
final _iosContainer = RegExp(r'^.*/Containers/Data/Application/[0-9A-Fa-f-]{36}/');

@visibleForTesting
String sessionListRootKey(String root) => root.replaceFirst(_iosContainer, 'container:/');

final sessionListOwnerProvider = Provider<SessionListOwner?>((ref) {
  if (ref.watch(activeHostProvider).kind != HostKind.local) return null;
  // Uninstalled or reinstalling: the root the rows came from is going. No saved list is this
  // owner's, so the file goes ([SessionListDisk._check]).
  final resetting = ref.watch(
    localRuntimeProvider.select(
      (s) => s.loaded && (s.status.phase == RuntimePhase.installing || s.status.phase == RuntimePhase.notInstalled),
    ),
  );
  if (resetting) return (host: '', account: null, starting: false);
  final root = ref.watch(localReadListRootProvider).value;
  if (root == null || root.length > 4096) return null;
  String? account;
  if (ref.watch(readListIdentityProvider) != null) {
    final state = ref.watch(accountProvider);
    account = ReadListIdentity.of(['account', state.phase.name, state.profile?.id]).digest;
  }
  final starting = ref.watch(
    localRuntimeProvider.select(
      (s) => s.status.phase == RuntimePhase.starting || s.status.phase == RuntimePhase.running,
    ),
  );
  return (
    host: ReadListIdentity.of(['disk', 'local', sessionListRootKey(root)]).digest,
    account: account,
    starting: starting,
  );
});

class SavedSessionList {
  const SavedSessionList(this.host, this.account, this.workspace, this.data);

  static const version = 1;
  static const maxBytes = 512 * 1024;

  final String host;
  final String account;

  /// The drawer projection's key: `all` or `workspace:<id>`.
  final String workspace;
  final CachedSessions data;

  String encode() =>
      jsonEncode({'v': version, 'host': host, 'account': account, 'workspace': workspace, 'list': data.toJson()});

  /// Throws FormatException for anything but a whole file of this version.
  static SavedSessionList decode(String text) {
    final raw = jsonDecode(text);
    if (raw
        case {
          'v': version,
          'host': final String host,
          'account': final String account,
          'workspace': final String workspace,
          'list': final Map<String, Object?> list,
        }
        when host.length <= 128 && account.length <= 128 && workspace.length <= 256) {
      return SavedSessionList(host, account, workspace, CachedSessions.fromJson(list));
    }
    throw const FormatException('session list file');
  }
}

/// Null (tests, no storage): nothing is saved or shown.
final sessionListFileProvider = FutureProvider<File?>((ref) async {
  try {
    return File('${(await getApplicationSupportDirectory()).path}/session_list.json');
  } on Object {
    return null;
  }
});

class SessionListDisk extends Notifier<SavedSessionList?> {
  File? _file;
  CachedSessions? _latest;
  SavedSessionList? _pending;
  Timer? _timer;
  String? _written;

  /// Bumped by [drop]: a read or write begun before it lands nowhere.
  int _epoch = 0;

  /// Dropped before the file's place was known.
  bool _dropped = false;

  @override
  SavedSessionList? build() {
    // Without storage (tests, a platform without it) nothing else here is read or watched.
    final file = _file = ref.watch(sessionListFileProvider).value;
    if (file == null) return null;
    ref.onDispose(() => _timer?.cancel());
    ref.listen(sessionListOwnerProvider, (_, owner) => _check(owner));
    // Often said while the drawer's scope is being computed: the state changes after it.
    ref.read(readListCacheProvider).onRejected = (kind) {
      if (kind == ReadListKind.sessions) {
        scheduleMicrotask(() {
          if (ref.mounted) drop();
        });
      }
    };
    if (_dropped) {
      _dropped = false;
      _delete();
    } else {
      unawaited(_load(file));
    }
    return null;
  }

  Future<void> _load(File file) async {
    final epoch = _epoch;
    // The default host stands in until the stored choice is read: another host's start must
    // not flash this phone's rows.
    await ref.read(activeHostProvider.notifier).ready;
    if (!ref.mounted || epoch != _epoch || state != null) return;
    try {
      if (!file.existsSync()) return;
      if (file.lengthSync() > SavedSessionList.maxBytes) throw const FormatException('session list file too large');
      final text = await file.readAsString();
      if (!ref.mounted || epoch != _epoch || state != null) return;
      state = SavedSessionList.decode(text);
      _written = text;
      _check(ref.read(sessionListOwnerProvider));
    } on Object {
      // Corrupt, truncated, another version: gone, never half-read.
      drop();
    }
  }

  void _check(SessionListOwner? owner) {
    final saved = state;
    if (saved != null && owner != null && !matches(saved, owner)) drop();
  }

  static bool matches(SavedSessionList saved, SessionListOwner owner) =>
      saved.host == owner.host && (owner.account == null || owner.account == saved.account);

  /// A confirmed projection the cache just admitted. Called while the drawer's scope is being
  /// computed, so [state] only changes later, with the write.
  void save(String workspace, CachedSessions data) {
    if (_file == null || identical(data, _latest)) return;
    final owner = ref.read(sessionListOwnerProvider);
    final account = owner?.account;
    if (owner == null || account == null) return;
    _latest = data;
    _pending = SavedSessionList(owner.host, account, workspace, data);
    _timer ??= Timer(const Duration(milliseconds: 300), _write);
  }

  void _write() {
    _timer = null;
    final next = _pending;
    final file = _file;
    _pending = null;
    if (next == null || file == null || !ref.mounted) return;
    final text = next.encode();
    if (text.length > SavedSessionList.maxBytes) return drop();
    state = next;
    if (text == _written) return;
    _written = text;
    final epoch = _epoch;
    unawaited(() async {
      try {
        final part = File('${file.path}.part');
        await part.writeAsString(text, flush: true);
        // A drop meanwhile wins: nothing it removed comes back.
        if (epoch == _epoch) {
          await part.rename(file.path);
        } else {
          await part.delete();
        }
      } on Object {
        // Storage full or gone: the next launch starts without rows.
      }
    }());
  }

  /// Sign-out, another account or root, an uninstall, a list the cache refused, a bad file.
  void drop() {
    _epoch++;
    _timer?.cancel();
    _timer = null;
    _pending = null;
    _latest = null;
    _written = null;
    _dropped = _file == null;
    _delete();
    if (state != null) state = null;
  }

  void _delete() {
    try {
      _file?.deleteSync();
    } on Object {
      // Not there.
    }
  }
}

final sessionListDiskProvider = NotifierProvider<SessionListDisk, SavedSessionList?>(SessionListDisk.new);
