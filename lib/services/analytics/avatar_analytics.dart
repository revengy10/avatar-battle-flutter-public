import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// Analytics seam for product funnel events.
///
/// Firebase Analytics was removed along with the rest of Firebase. The call
/// sites are deliberately left in place so a replacement provider can be
/// dropped in here without touching the cubits; until then events are only
/// printed in debug builds.
@lazySingleton
class AvatarAnalytics {
  const AvatarAnalytics();

  void log(String name, [Map<String, Object>? parameters]) {
    if (kDebugMode) {
      debugPrint('[analytics] $name ${parameters ?? const {}}');
    }
  }
}
