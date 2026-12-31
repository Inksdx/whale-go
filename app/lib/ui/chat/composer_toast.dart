// A confirmation for something just put into the composer, floating clear of
// it instead of covering it.

import 'package:flutter/material.dart';

import '../common/brief_notice.dart';

/// How long a toast with an action stays: the SnackBar default, long enough
/// to reach the action. It still goes on its own (`persist: false`).
const composerToastActionDuration = Duration(seconds: 4);

/// Shows a toast above the composer, with an optional action; see
/// [showComposerToast].
typedef ComposerToast = void Function(String message, {String? actionLabel, VoidCallback? onAction});

/// Shows [message] briefly ([briefNoticeDuration]) in place of whatever is up.
/// The page's NoticeFloor stands it above the composer, so the text that was
/// just inserted stays in view.
///
/// With an action ([actionLabel] / [onAction], 「返回原对话」) it stays
/// [composerToastActionDuration], then goes like any other.
void showComposerToast(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) {
  ScaffoldMessenger.maybeOf(context)
    ?..removeCurrentSnackBar()
    ..showSnackBar(
      actionLabel == null
          ? briefNoticeBar(message)
          : SnackBar(
              content: Text(message),
              duration: composerToastActionDuration,
              persist: false,
              action: SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
            ),
    );
}
