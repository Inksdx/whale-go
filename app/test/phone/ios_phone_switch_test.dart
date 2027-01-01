// 手机操控 (iOS): its one switch, which is phone control and its route (iCTRL) together, and what
// the channel's status map means.

import 'dart:async';

import 'package:dsh_app/phone/ios_phone_link.dart';
import 'package:dsh_app/state/android_features.dart';
import 'package:dsh_app/state/ios_phone_link_state.dart';
import 'package:dsh_app/ui/phone/phone_control_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'support.dart';

class _Link implements PhoneLinkApi {
  _Link(this.current);

  PhoneLinkStatus current;
  final calls = <String>[];
  final _events = StreamController<PhoneLinkStatus>.broadcast();

  /// What the next step comes back with; OK with [current] by default.
  String nextCode = 'OK';
  PhoneLinkStatus? next;

  void emit(PhoneLinkStatus status) => _events.add(current = status);

  Future<PhoneLinkResult> _step(String name) async {
    calls.add(name);
    final code = nextCode;
    nextCode = 'OK';
    if (next case final status?) current = status;
    next = null;
    return PhoneLinkResult(code == 'OK', code, current);
  }

  @override
  Stream<PhoneLinkStatus> get events => _events.stream;
  @override
  Future<PhoneLinkStatus> status() async => current;
  @override
  Future<PhoneLinkResult> importPairing() => _step('importPairing');
  @override
  Future<PhoneLinkResult> migrateLegacyPairing() => _step('migrateLegacyPairing');
  @override
  Future<PhoneLinkResult> clearPairing() => _step('clearPairing');
  @override
  Future<PhoneLinkResult> setEnabled(bool enabled) => _step('setEnabled:$enabled');
  @override
  Future<PhoneLinkResult> setXCTestEnabled(bool enabled) => _step('setXCTestEnabled:$enabled');
  @override
  Future<PhoneLinkResult> pairICTRL() => _step('pairICTRL');
  @override
  Future<PhoneLinkResult> forgetICTRL() => _step('forgetICTRL');
  @override
  Future<PhoneLinkResult> checkConnection() => _step('checkConnection');
  @override
  Future<PhoneLinkResult> downloadDDI() => _step('downloadDDI');
  @override
  Future<PhoneLinkResult> mountDDI() => _step('mountDDI');
  @override
  Future<PhoneLinkResult> cancelPreparation() => _step('cancelPreparation');
  @override
  Future<PhoneLinkResult> restoreClipboard({bool overwriteChanged = false}) =>
      _step('restoreClipboard:$overwriteChanged');
  @override
  Future<PhoneLinkResult> discardSavedClipboard() => _step('discardSavedClipboard');
}

void main() {
  late _Link link;
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  Future<FakePhoneNative> show(WidgetTester tester, {required bool enabled}) async {
    final native = FakePhoneNative(status: phoneStatus(enabled: enabled));
    await pumpPhone(
      tester,
      const PhoneControlScreen(),
      native: native,
      overrides: [
        operatingSystemProvider.overrideWithValue('ios'),
        phoneLinkApiProvider.overrideWithValue(link),
      ],
    );
    return native;
  }

  Switch master(WidgetTester tester) => tester.widget<Switch>(find.byType(Switch).first);

  Future<void> toggle(WidgetTester tester) async {
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
  }

  testWidgets('one switch: it chooses iCTRL, then turns phone control on; off keeps the pairing', (tester) async {
    link = _Link(const PhoneLinkStatus(buildAvailable: true));
    final native = await show(tester, enabled: false);
    expect(master(tester).value, isFalse);

    link.next = const PhoneLinkStatus(buildAvailable: true, ictrlEnabled: true);
    await toggle(tester);
    expect(link.calls, ['pairICTRL']);
    expect(native.callsOf('setEnabled'), hasLength(1));
    expect(master(tester).value, isTrue);
    expect(find.text('等待配对 iCTRL'), findsOneWidget);
    expect(find.textContaining('第一次手机任务时'), findsOneWidget);

    link.emit(const PhoneLinkStatus(buildAvailable: true, ictrlEnabled: true, ictrlPaired: true));
    await tester.pumpAndSettle();
    expect(find.text('已配对，需要时自动打开。'), findsOneWidget);

    await toggle(tester);
    expect(link.calls, ['pairICTRL'], reason: 'the pairing is not forgotten');
    expect(native.callsOf('setEnabled'), hasLength(2));
    expect(master(tester).value, isFalse);

    await toggle(tester);
    expect(link.calls, ['pairICTRL'], reason: 'nor asked for again');
    expect(master(tester).value, isTrue);
  }, variant: ios);

  testWidgets('only the old master switch was on: it reads off, and turning it on adds iCTRL', (tester) async {
    link = _Link(const PhoneLinkStatus(buildAvailable: true, enabled: true, xctestEnabled: true));
    await show(tester, enabled: true);
    expect(master(tester).value, isFalse);
    link.next = const PhoneLinkStatus(buildAvailable: true, enabled: true, xctestEnabled: true, ictrlEnabled: true);
    await toggle(tester);
    expect(link.calls, ['pairICTRL']);
    expect(master(tester).value, isTrue);
  }, variant: ios);

  testWidgets('a pairing that fails says so and leaves phone control off', (tester) async {
    link = _Link(const PhoneLinkStatus(buildAvailable: true));
    final native = await show(tester, enabled: false);
    link.nextCode = 'ERR_PHONE_ICTRL_PAIRING';
    await toggle(tester);
    expect(find.textContaining('iCTRL 配对没有完成'), findsOneWidget);
    expect(native.callsOf('setEnabled'), isEmpty);
    expect(master(tester).value, isFalse);
  }, variant: ios);

  test('the iCTRL state comes from its own map', () {
    final status = PhoneLinkStatus.fromMap({
      'ictrl': {'enabled': true, 'paired': false},
    });
    expect(status.ictrlEnabled, isTrue);
    expect(status.ictrlPaired, isFalse);
    expect(PhoneLinkStatus.fromMap(const {}).ictrlEnabled, isFalse);
  });

  test('the status map reads what the native side sends', () {
    final status = PhoneLinkStatus.fromMap({
      'schema': 1,
      'enabled': true,
      'buildAvailable': true,
      'xctestEnabled': false,
      'pairing': {'present': true, 'storage': 'session', 'code': 'OK'},
      'legacyPairingNeedsMigration': false,
      'connection': {
        'phase': 'ready',
        'stage': 'services',
        'code': 'OK',
        'checks': {'vpnReachable': true, 'pairingVerified': true, 'junk': 'x'},
      },
      'lastCheck': {
        'time': 1794000000,
        'connection': {
          'phase': 'failed',
          'code': 'ERR_PHONE_TUNNEL',
          'checks': {'vpnReachable': false},
          'capabilities': {'screenshot': true, 'touch': false, 'junk': 'x'},
        },
      },
      'ddiCache': {
        'catalogId': 'x',
        'downloading': false,
        'verifiedThisProcess': ['cryptex'],
        'cachedVariants': ['cryptex'],
        'readyToMount': true,
      },
      'operationPending': false,
      'progress': {'stage': 'downloading', 'completedBytes': 10, 'totalBytes': 20},
      'clipboard': {'pendingRestore': true, 'pasteMayHaveBeenDispatched': true},
    });
    expect(status.storage, PhoneLinkStorage.session);
    expect(status.phase, PhoneLinkPhase.ready);
    expect(status.checks, {'vpnReachable': true, 'pairingVerified': true});
    expect(status.lastCheckPhase, PhoneLinkPhase.failed);
    expect(status.lastCheckCode, 'ERR_PHONE_TUNNEL');
    expect(status.lastCheckChecks, {'vpnReachable': false});
    expect(status.lastCheckCapabilities, {'screenshot': true, 'touch': false});
    expect(status.lastCheck, DateTime.fromMillisecondsSinceEpoch(1794000000 * 1000));
    expect(status.ddiVerified, isTrue);
    expect(status.ddiCached, isTrue);
    expect(status.downloading, isTrue);
    expect(status.clipboardPending, isTrue);
    expect(status.pasteMayHaveHappened, isTrue);
    expect(PhoneLinkStatus.fromMap(const {}).storage, PhoneLinkStorage.unknown);
  });
}
