// The one-time offer of the live words' model, the first time dictation would
// run without it.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../l10n/l10n.dart';
import '../../../state/streaming_asr_model_state.dart';
import '../../../state/voice_model_state.dart' show voiceModelMegabytes;
import '../../common/app_dialog.dart';
import '../../common/brief_notice.dart';

const liveWordsOfferKey = 'voice_live_words_offered';

/// Asks once whether to download the model; dictation goes on without it either
/// way (the download runs behind it, and counts from the next dictation).
Future<void> offerLiveWordsModel(WidgetRef ref) async {
  final model = ref.read(streamingAsrModelProvider);
  if (model.status != StreamingAsrModelStatus.absent) return;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(liveWordsOfferKey) == true || !ref.context.mounted) return;
  await prefs.setBool(liveWordsOfferKey, true);
  final context = ref.context;
  if (!context.mounted) return;
  final l10n = context.l10n;
  final download = await showAppDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      key: const ValueKey('live-words-offer'),
      title: Text(l10n.voiceLiveOfferTitle),
      content: Text(l10n.voiceLiveOfferBody(voiceModelMegabytes(model.totalBytes))),
      actions: [
        TextButton(
          key: const ValueKey('live-words-offer-skip'),
          onPressed: () => Navigator.pop(dialog, false),
          child: Text(l10n.voiceLiveOfferSkip),
        ),
        FilledButton(
          key: const ValueKey('live-words-offer-download'),
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(l10n.voiceModelDownload),
        ),
      ],
    ),
  );
  if (download != true || !context.mounted) return;
  unawaited(ref.read(streamingAsrModelProvider.notifier).download());
  ScaffoldMessenger.maybeOf(context)?.showBriefNotice(l10n.voiceLiveOfferStarted);
}
