// The app's bar under her room: the deep end of the water her input stands in,
// in the room's own colours, so the bar reads as the foot of her room and not
// as a strip of the app laid under it.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/companion_appearance_state.dart';
import '../theme/motion.dart';
import '../theme/surfaces.dart';
import 'companion_backdrop.dart';
import 'companion_log_water.dart';

class CompanionBarGround extends ConsumerWidget {
  const CompanionBarGround({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surfaces = DshSurfaces.of(context);
    return Theme(
      // The same theme her room builds for itself (CompanionPage.build).
      data: companionRoomTheme(
        appearance: ref.watch(companionAppearanceProvider),
        appAccent: surfaces.accent,
        platformBrightness: MediaQuery.platformBrightnessOf(context),
        blur: surfaces.blurEnabled,
        fluid: AppMotion.fluid(context),
      ),
      child: Builder(
        builder: (context) => ColoredBox(color: CompanionLogWaterColors.of(context).deep, child: child),
      ),
    );
  }
}
