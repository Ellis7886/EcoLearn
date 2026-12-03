import 'package:flutter/material.dart';

/// Route used by the bottom navigation bar.
///
/// Normal Mode (noAnimations off): Flutter's default page route
/// (MaterialPageRoute), the same transition as every other page in
/// the app. The baseline therefore uses the framework default and no
/// animation added by the app.
///
/// noAnimations technique: no animation at all (instant page change,
/// zero duration), so no transition frames are drawn.
///
/// [fromIndex] and [toIndex] are no longer used for the animation;
/// they are kept so the callers do not have to change.
Route<T> tabRoute<T>({
  required Widget page,
  required bool noAnimation,
  required int fromIndex,
  required int toIndex,
}) {
  if (noAnimation) {
    return PageRouteBuilder<T>(
      pageBuilder: (_, __, ___) => page,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }

  return MaterialPageRoute<T>(builder: (_) => page);
}
