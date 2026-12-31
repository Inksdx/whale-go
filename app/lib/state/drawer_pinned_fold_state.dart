// Whether the drawer's 置顶 group is folded away, kept across launches.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DrawerPinnedFoldController extends Notifier<bool> {
  static const prefsKey = 'drawer.pinnedFolded';

  @override
  bool build() {
    SharedPreferences.getInstance().then((prefs) {
      if (ref.mounted && prefs.getBool(prefsKey) == true) state = true;
    }, onError: (_) {});
    return false;
  }

  void toggle() {
    final next = state = !state;
    SharedPreferences.getInstance().then((prefs) => prefs.setBool(prefsKey, next), onError: (_) {});
  }
}

final drawerPinnedFoldProvider = NotifierProvider<DrawerPinnedFoldController, bool>(DrawerPinnedFoldController.new);
