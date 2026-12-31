// The one small dot at the end of a conversation row.

import 'package:flutter/material.dart';

import '../../theme/theme.dart';

/// What a conversation row says about itself, the first that applies:
/// it works (grey), or there is something the person hasn't dealt with yet: a
/// question, a failure, an unread answer (yellow).
enum SessionMark {
  unread,
  running;

  static SessionMark? of({required bool pending, required bool running, required bool unread}) =>
      pending ? SessionMark.unread : (running ? SessionMark.running : (unread ? SessionMark.unread : null));

  /// The rows that ask for a look carry a heavier title.
  bool get bold => this != running;
}

class SessionMarkDot extends StatelessWidget {
  const SessionMarkDot(this.mark, {super.key});

  final SessionMark mark;

  static const size = 8.0;

  @override
  Widget build(BuildContext context) {
    final colors = DshColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: switch (mark) {
          SessionMark.running => colors.textTertiary,
          SessionMark.unread => colors.warning,
        },
        shape: BoxShape.circle,
      ),
    );
  }
}
