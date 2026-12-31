// The model sheet: channel filter, model cards, the capsule effort selector.
// Behaviour, geometry (insets, equal cards, one dismissal handle) and goldens
// (light + dark). Regenerate with
// `flutter test --update-goldens test/chat/model_sheet_test.dart`.

import 'dart:ui' as ui;

import 'package:dsh_app/state/chat_state.dart';
import 'package:dsh_app/state/models_state.dart';
import 'package:dsh_app/state/settings_state.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/chat/empty_state.dart';
import 'package:dsh_app/ui/chat/model_sheet.dart';
import 'package:dsh_app/ui/chat/widgets/whale_tail.dart';
import 'package:dsh_app/ui/common/list_page_row.dart';
import 'package:dsh_app/ui/common/segmented_pill.dart';
import 'package:dsh_app/ui/common/sheet_title_bar.dart';
import 'package:dsh_app/ui/theme/app_icons.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

const _off = ReasoningEffort('off', 'Off', null);
const _high = ReasoningEffort('high', 'High', null);

/// DeepSeek (two models with efforts) + OpenRouter (one without efforts).
final multiCatalog = ModelCatalog(
  defaultSelection: testCatalog.defaultSelection,
  routableProviders: const ['deepseek-official', 'openrouter'],
  groups: [
    ...testCatalog.groups,
    const ProviderGroup('openrouter', 'OpenRouter', [
      ModelInfo(provider: 'openrouter', id: 'moonshotai/kimi-k2', name: 'Kimi-K2', description: '长上下文，擅长写代码'),
      ModelInfo(
        provider: 'openrouter',
        id: 'z-ai/glm-4.6',
        name: 'GLM-4.6',
        description: '智谱的通用模型',
        efforts: [_off, _high],
        defaultEffort: 'high',
      ),
      ModelInfo(provider: 'openrouter', id: 'qwen/qwen3-coder', name: 'Qwen3-Coder', description: '阿里的代码模型'),
    ]),
  ],
  failures: const [],
);

const _low = ReasoningEffort('low', 'Low', null);
const _medium = ReasoningEffort('medium', 'Medium', null);
const _max = ReasoningEffort('max', 'Max', null);

/// DeepSeek + a custom provider whose models think but name no default
/// effort (what the pi-ai adapter lists for a hand-declared model).
final customCatalog = ModelCatalog(
  defaultSelection: testCatalog.defaultSelection,
  routableProviders: const ['deepseek-official', 'custom-mygw'],
  groups: [
    ...testCatalog.groups,
    const ProviderGroup('custom-mygw', 'My Gateway', [
      ModelInfo(provider: 'custom-mygw', id: 'qwen3-coder', name: 'Qwen3 Coder', efforts: [_off, _low, _medium, _high]),
      ModelInfo(provider: 'custom-mygw', id: 'glm-4.6', name: 'GLM 4.6', efforts: [_off, _high, _max]),
    ]),
  ],
  failures: const [],
);

/// More channels than one capsule row holds.
final crowdedCatalog = ModelCatalog(
  defaultSelection: testCatalog.defaultSelection,
  routableProviders: const [],
  groups: [
    ...multiCatalog.groups,
    for (final (id, name) in const [('siliconflow', 'SiliconFlow'), ('volcengine', '火山引擎方舟'), ('aliyun', '阿里云百炼')])
      ProviderGroup(id, name, [ModelInfo(provider: id, id: '$id-ds', name: 'DeepSeek-V4-Pro')]),
  ],
  failures: const [],
);

/// A third-party channel whose long names the user saw cut ("GPT 5.6 ···").
/// The name lane is only ~109 dp on a 390 dp phone: 16 on one line does not fit.
const longNameCatalog = ModelCatalog(
  defaultSelection: ModelSelection(provider: 'chatgpt', model: 'gpt-6-astra-pro'),
  routableProviders: ['chatgpt'],
  groups: [
    ProviderGroup('chatgpt', 'ChatGPT', [
      ModelInfo(provider: 'chatgpt', id: 'gpt-5.6-terra', name: 'GPT-5.6 Terra', description: '长上下文，擅长复杂推理'),
      ModelInfo(provider: 'chatgpt', id: 'gpt-6-astra', name: 'GPT-6 Astra', description: '新一代旗舰'),
      ModelInfo(provider: 'chatgpt', id: 'gpt-5.6-mini', name: 'GPT-5.6 Mini', description: '轻量快速'),
      ModelInfo(provider: 'chatgpt', id: 'gpt-6-astra-pro', name: 'GPT-6 Astra Pro', description: '代理与工具调用'),
    ]),
  ],
  failures: [],
);

/// #1627: a gateway's display names carry the price ("GLM-5.3 · x0.79"), a
/// custom channel's may be the full model id.
const priceTagCatalog = ModelCatalog(
  defaultSelection: ModelSelection(provider: 'gw', model: 'glm-5.3'),
  routableProviders: ['gw'],
  groups: [
    ProviderGroup('gw', 'Gateway', [
      ModelInfo(provider: 'gw', id: 'glm-5.3', name: 'GLM-5.3 · x0.79'),
      ModelInfo(provider: 'gw', id: 'qwen3-coder-480b', name: 'Qwen3-Coder-480B-A35B-Instruct · x1.20'),
    ]),
  ],
  failures: [],
);

ChatHarness _harness(ModelCatalog catalog, {ModelSelection? model}) => ChatHarness(
  session: model == null ? null : 's1',
  states: {if (model != null) 's1': ChatState(loading: false, model: model)},
  catalog: catalog,
);

Future<ChatHarness> _openSheet(
  WidgetTester tester,
  ChatHarness harness, {
  Brightness brightness = Brightness.light,
}) async {
  usePhoneView(tester);
  mockClipboard(tester);
  await tester.pumpWidget(testApp(const ChatScreen(), brightness: brightness, overrides: harness.overrides));
  await pumpFrames(tester, 6);
  await tester.tap(find.byType(TextField));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(find.byKey(const ValueKey('composer-model')));
  await pumpFrames(tester, 8);
  return harness;
}

/// Opens the sheet from a bare page, so a large-text test measures the sheet
/// itself rather than the chat shell behind it.
Future<void> _openSheetAlone(WidgetTester tester, ModelCatalog catalog, {double textScale = 1}) async {
  usePhoneView(tester);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  mockClipboard(tester);
  await tester.pumpWidget(
    testApp(
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showModelSheet(context, current: catalog.defaultSelection, onSelected: (_) {}),
              child: const Text('打开模型'),
            ),
          ),
        ),
      ),
      overrides: _harness(catalog).overrides,
    ),
  );
  await pumpFrames(tester, 4);
  await tester.tap(find.text('打开模型'));
  await pumpFrames(tester, 8);
}

Finder _row(String name) => find.widgetWithText(ListPageRow, name);
final _effort = find.byKey(const ValueKey('model-effort'));

ModelSelection? _picked(WidgetTester tester, ChatHarness harness) {
  final container = ProviderScope.containerOf(tester.element(find.byType(ChatScreen)));
  return harness.session == null ? container.read(pendingModelProvider) : harness.controllers['s1']!.models.lastOrNull;
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await WhaleSprites.load();
    chatClock = () => DateTime(2026, 10, 23, 15, 20);
  });

  testWidgets('a phone\'s model row keeps complete actionable speech', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final harness = ChatHarness(
      session: 's1',
      states: {'s1': const ChatState(loading: false, title: '修复登录页重复提交并补上连点测试')},
    );
    await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.getSemantics(find.bySemanticsLabel('模型：V4 Pro，思考深度高')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  test('starting effort: the model\'s default, else 中, else the lowest that thinks', () {
    ModelInfo model(List<ReasoningEffort> efforts, {String? defaultEffort}) =>
        ModelInfo(provider: 'p', id: 'm', name: 'M', efforts: efforts, defaultEffort: defaultEffort);
    expect(startingEffort(model(const [])), isNull);
    expect(startingEffort(model(const [_off, _low, _high, _max], defaultEffort: 'high')), 'high');
    expect(startingEffort(model(const [_off, _low, _medium, _high])), 'medium');
    expect(startingEffort(model(const [_off, _high, _max])), 'high');
    expect(startingEffort(model(const [_low, _high])), 'low');
    expect(startingEffort(model(const [_off])), 'off');
    expect(
      startingEffort(model(const [_off, _medium], defaultEffort: 'max')),
      'medium',
      reason: 'a default the model does not list is ignored',
    );
  });

  test('short names drop the DeepSeek prefix', () {
    expect(shortModelName('DeepSeek-V4-Pro'), 'V4 Pro');
    expect(shortModelName('deepseek_v41_flash'), 'V41 Flash');
    expect(shortModelName('GLM-4.6'), 'GLM 4.6');
    expect(shortModelName('DeepSeek'), 'DeepSeek');
    // A relay's vendor/model id keeps only the model's own name.
    expect(shortModelName('deepseek/deepseek-v4.1-flash-1017-free'), 'V4.1 Flash 1017 Free');
    // Another vendor's path stays: two vendors' same-named models still read apart.
    expect(shortModelName('vendor-a/shared'), isNot(shortModelName('vendor-b/shared')));
  });

  group('behaviour', () {
    testWidgets('one channel: no filter; × and 模型, a row a model, 思考深度 folded to its value', (tester) async {
      await _openSheet(tester, _harness(testCatalog));
      expect(find.byKey(const ValueKey('model-close')), findsOneWidget);
      expect(find.text('模型'), findsOneWidget);
      expect(find.text('DeepSeek'), findsNothing);
      expect(find.text('V4 Pro'), findsWidgets);
      expect(find.text('V41 Flash'), findsOneWidget);
      expect(find.text('更快、更省'), findsOneWidget);
      // The current model alone is ticked.
      expect(find.descendant(of: _row('V4 Pro'), matching: find.byIcon(AppIcons.selected)), findsOneWidget);
      expect(find.descendant(of: _row('V41 Flash'), matching: find.byIcon(AppIcons.selected)), findsNothing);
      expect(find.descendant(of: _effort, matching: find.text('高')), findsOneWidget);
      expect(find.byType(SegmentedPill<String>), findsNothing);

      await tester.tap(_effort);
      await pumpFrames(tester, 6);
      expect(find.byType(SegmentedPill<String>), findsOneWidget);
      for (final label in ['不思考', '低', '最高']) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('model-close')));
      await pumpFrames(tester, 8);
      expect(find.byKey(const ValueKey('model-close')), findsNothing);
    });

    testWidgets('the filter opens on the current channel and only filters', (tester) async {
      final harness = await _openSheet(
        tester,
        _harness(
          multiCatalog,
          model: const ModelSelection(provider: 'openrouter', model: 'z-ai/glm-4.6', reasoningEffort: 'off'),
        ),
      );
      expect(find.byType(SegmentedPill<String>), findsOneWidget);
      expect(_row('GLM 4.6'), findsOneWidget);
      expect(_row('V4 Pro'), findsNothing);

      await tester.tap(find.text('DeepSeek'));
      await pumpFrames(tester, 4);
      expect(_row('V4 Pro'), findsOneWidget);
      expect(_row('GLM 4.6'), findsNothing);
      expect(harness.controllers['s1']!.models, isEmpty, reason: 'filter');
      // The selected model's effort stays on screen while browsing.
      expect(_effort, findsOneWidget);

      await tester.tap(_row('V41 Flash'));
      await pumpFrames(tester, 4);
      final picked = _picked(tester, harness)!;
      expect(picked.provider, 'deepseek-official');
      expect(picked.model, 'deepseek-flash');
      expect(picked.reasoningEffort, 'off', reason: 'supported: kept');
      expect(find.byKey(const ValueKey('model-close')), findsOneWidget, reason: 'stays open');
    });

    testWidgets('a model without efforts has no 思考深度 row', (tester) async {
      final harness = await _openSheet(tester, _harness(multiCatalog));
      await tester.tap(find.text('OpenRouter'));
      await pumpFrames(tester, 4);
      await tester.tap(_row('Kimi K2'));
      await pumpFrames(tester, 6);
      final picked = _picked(tester, harness)!;
      expect(picked.model, 'moonshotai/kimi-k2');
      expect(picked.reasoningEffort, isNull);
      expect(_effort, findsNothing);

      // Back to a model with efforts: its default comes in.
      await tester.tap(_row('GLM 4.6'));
      await pumpFrames(tester, 6);
      expect(_effort, findsOneWidget);
      expect(_picked(tester, harness)!.reasoningEffort, 'high');
    });

    testWidgets('a custom model with no default starts at 中, else its lowest thinking level', (tester) async {
      final harness = await _openSheet(
        tester,
        _harness(
          customCatalog,
          model: const ModelSelection(provider: 'deepseek-official', model: 'deepseek-v4-pro', reasoningEffort: 'max'),
        ),
      );
      await tester.tap(find.text('My Gateway'));
      await pumpFrames(tester, 4);
      await tester.tap(_row('Qwen3 Coder'));
      await pumpFrames(tester, 6);
      expect(_picked(tester, harness)!.reasoningEffort, 'medium', reason: 'not 不思考');
      expect(find.descendant(of: _effort, matching: find.text('中')), findsOneWidget);

      await tester.tap(_row('GLM 4.6'));
      await pumpFrames(tester, 6);
      expect(_picked(tester, harness)!.reasoningEffort, 'high', reason: 'no 中: the lowest that thinks');
    });

    testWidgets('an effort applies at once, then the sheet closes', (tester) async {
      final harness = await _openSheet(tester, _harness(testCatalog));
      await tester.tap(_effort);
      await pumpFrames(tester, 6);
      await tester.tap(find.text('最高'));
      await tester.pump();
      expect(_picked(tester, harness)!.reasoningEffort, 'max');
      expect(_effort, findsOneWidget, reason: 'thumb first');
      await pumpFrames(tester, 8);
      expect(_effort, findsNothing);
    });

    testWidgets('rows read as selectable buttons to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      final harness = await _openSheet(tester, _harness(testCatalog));
      final pro = find.semantics.byPredicate((node) => node.label.contains('更强的推理与编码'));
      final flash = find.semantics.byPredicate((node) => node.label.contains('更快、更省'));
      expect(pro.evaluate().single.label, contains('V4 Pro'));
      expect(pro.evaluate().single.flagsCollection.isSelected, ui.Tristate.isTrue);
      expect(flash.evaluate().single.flagsCollection.isSelected, ui.Tristate.isFalse);
      tester.semantics.tap(flash);
      await pumpFrames(tester, 2);
      expect(_picked(tester, harness)!.model, 'deepseek-flash');
      semantics.dispose();
    });

    testWidgets('crowded channels scroll sideways instead of squeezing', (tester) async {
      await _openSheet(tester, _harness(crowdedCatalog));
      expect(find.byType(SegmentedPill<String>), findsNothing);
      await tester.tap(find.text('OpenRouter'));
      await pumpFrames(tester, 4);
      expect(_row('Kimi K2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no key: one line and one button', (tester) async {
      await _openSheet(
        tester,
        ChatHarness(
          settings: const AppSettings(loaded: true),
          catalog: ModelCatalog.fromJson(const {'groups': <Object?>[]}),
        ),
      );
      expect(find.text('需要 API Key'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '填写 API Key'), findsOneWidget);
      // The other way in: a provider with its own Base URL and key.
      expect(find.widgetWithText(TextButton, '添加其他渠道'), findsOneWidget);
    });

    testWidgets('set up but empty: one way to the channels page', (tester) async {
      await _openSheet(
        tester,
        ChatHarness(
          settings: const AppSettings(loaded: true, customProviderIds: {'custom-mygw'}),
          catalog: ModelCatalog.fromJson(const {'groups': <Object?>[]}),
        ),
      );
      expect(find.text('暂无可用模型'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '管理渠道'), findsOneWidget);
      expect(find.text('添加其他渠道'), findsNothing);
    });
  });

  group('long names', () {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('a third-party name shows whole, one row a model (text ×$scale)', (tester) async {
        await _openSheetAlone(tester, longNameCatalog, textScale: scale);
        for (final name in const ['GPT 5.6 Terra', 'GPT 6 Astra']) {
          final text = find.text(name);
          expect(text, findsOneWidget);
          expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse, reason: '$name fits whole');
        }
        final terra = tester.getRect(_row('GPT 5.6 Terra'));
        final astra = tester.getRect(_row('GPT 6 Astra'));
        expect(terra.left, astra.left, reason: 'one column');
        expect(terra.width, astra.width);
        expect(astra.top, greaterThanOrEqualTo(terra.bottom));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a name with its price after it fits whole (#1627)', (tester) async {
      await _openSheetAlone(tester, priceTagCatalog, textScale: 1.3);
      for (final name in const ['GLM 5.3 · X0.79', 'Qwen3 Coder 480B A35B Instruct · X1.20']) {
        expect(
          tester.renderObject<RenderParagraph>(find.text(name)).didExceedMaxLines,
          isFalse,
          reason: '$name fits whole',
        );
      }
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a long list scrolls under the title: × and 模型 stay where they are', (tester) async {
    final many = ModelCatalog(
      defaultSelection: testCatalog.defaultSelection,
      routableProviders: testCatalog.routableProviders,
      groups: [
        ProviderGroup('deepseek-official', 'DeepSeek', [
          ...testCatalog.groups.single.models,
          for (var i = 0; i < 30; i++) ModelInfo(provider: 'deepseek-official', id: 'm$i', name: 'Model $i'),
        ]),
      ],
      failures: const [],
    );
    await _openSheetAlone(tester, many);
    final close = find.byKey(const ValueKey('model-close'));
    final before = tester.getRect(close);
    await tester.drag(_row('V4 Pro'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(_row('V4 Pro').hitTestable(), findsNothing, reason: 'the list moved');
    expect(tester.getRect(close), before);
    expect(close.hitTestable(), findsOneWidget);
    expect(find.text('模型').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('geometry', () {
    for (final scale in [1.0, 1.3]) {
      testWidgets('20 in from both sides; × left, the title centred (text ×$scale)', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _openSheet(tester, _harness(multiCatalog));
        final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;

        final pro = tester.getRect(_row('V4 Pro'));
        final flash = tester.getRect(_row('V41 Flash'));
        final effort = tester.getRect(_effort);
        for (final row in [pro, flash, effort]) {
          expect(row.left, moreOrLessEquals(SheetTitleBar.inset, epsilon: 0.5));
          expect(width - row.right, moreOrLessEquals(SheetTitleBar.inset, epsilon: 0.5));
        }
        expect(flash.top, greaterThanOrEqualTo(pro.bottom));
        final pill = tester.getRect(find.byType(SegmentedPill<String>));
        expect(pill.left, moreOrLessEquals(pro.left, epsilon: 0.5));
        expect(pill.right, moreOrLessEquals(pro.right, epsilon: 0.5));

        final close = tester.getRect(find.byKey(const ValueKey('model-close')));
        final title = tester.getRect(find.text('模型'));
        expect(close.right, lessThanOrEqualTo(title.left));
        expect(close.center.dx, lessThan(60));
        expect(title.center.dx, moreOrLessEquals(width / 2, epsilon: 0.5));
        expect(title.center.dy, moreOrLessEquals(close.center.dy, epsilon: 1));
        expect(tester.takeException(), isNull);
      });
    }
  });

  for (final brightness in Brightness.values) {
    final suffix = brightness == Brightness.dark ? 'dark' : 'light';

    group('goldens ($suffix)', () {
      testWidgets('two channels, effort shown', (tester) async {
        await _openSheet(
          tester,
          _harness(
            multiCatalog,
            model: const ModelSelection(provider: 'openrouter', model: 'z-ai/glm-4.6', reasoningEffort: 'high'),
          ),
          brightness: brightness,
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/model_sheet_channels_$suffix.png'));
      });

      testWidgets('a model without efforts', (tester) async {
        await _openSheet(
          tester,
          _harness(
            multiCatalog,
            model: const ModelSelection(provider: 'openrouter', model: 'moonshotai/kimi-k2'),
          ),
          brightness: brightness,
        );
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/model_sheet_no_effort_$suffix.png'));
      });

      testWidgets('crowded channels', (tester) async {
        await _openSheet(tester, _harness(crowdedCatalog), brightness: brightness);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/model_sheet_crowded_$suffix.png'));
      });
    });
  }
}
