// The drawer's top line, at its end: how many days you have come by, the
// calendar's 「一共」, rolling up when today's bubble is lit (visit_calendar.dart).
// Every day the app was opened counts, whether or not the calendar was looked
// at; today counts once its bubble is lit, so on the very first day, until then,
// it is the calendar's name. Tapped, it opens 来过的日子; a dot after it says
// today's bubble is still to light.
//
// Only your own count, which never goes down: nothing here is anyone else's.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/visit_days_state.dart';
import '../common/pressable.dart';
import '../common/sliding_number.dart';
import '../theme/theme.dart';
import 'visit_calendar.dart';

class DrawerTopLine extends ConsumerWidget {
  const DrawerTopLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final visits = ref.watch(visitDaysProvider);
    final today = dayKey(ref.watch(visitClockProvider)());
    final unlit = visits.loaded && visits.lit != today;
    // The calendar's 「一共」: today counts once its bubble is lit.
    final days = visits.days.length - (unlit && visits.days.contains(today) ? 1 : 0);
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant);
    final Widget line;
    if (days == 0) {
      line = Text(l10n.visitCalendarTitle, key: const ValueKey('none'), style: small);
    } else {
      // The words around the figures, in the language's own order.
      final words = l10n.visitTopLine(days);
      final at = words.indexOf('$days');
      final before = words.substring(0, at).trim();
      final after = words.substring(at + '$days'.length).trim();
      line = Row(
        key: const ValueKey('days'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          if (before.isNotEmpty) ...[Text(before, style: small), const SizedBox(width: 4)],
          SlidingNumber(days, style: AppType.tabular(small)),
          if (after.isNotEmpty) ...[const SizedBox(width: 4), Text(after, style: small)],
        ],
      );
    }
    return Tooltip(
      message: l10n.visitCalendarTitle,
      child: Pressable(
        key: const ValueKey('drawer-visits'),
        onTap: () => showVisitCalendar(context),
        behavior: HitTestBehavior.opaque,
        semanticLabel: days == 0 ? l10n.visitCalendarTitle : '${l10n.visitTopLine(days)}\n${l10n.visitCalendarTitle}',
        child: Padding(
          // A finger's height around one small line.
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedSwitcher(
                duration: AppMotion.of(context, AppMotion.quick),
                layoutBuilder: (current, previous) =>
                    Stack(alignment: AlignmentDirectional.centerEnd, children: [...previous, ?current]),
                child: line,
              ),
              PositionedDirectional(
                end: -8,
                top: 0,
                child: AnimatedScale(
                  scale: unlit ? 1 : 0,
                  duration: AppMotion.of(context, AppMotion.standard),
                  curve: unlit ? Curves.easeOutBack : Curves.easeIn,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
