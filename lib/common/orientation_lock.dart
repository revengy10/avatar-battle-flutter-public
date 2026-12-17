import 'dart:io';

import 'package:flutter/services.dart';

/// Whose opinion decides which way the screen faces.
///
/// `SystemChrome.setPreferredOrientations` is normally enough, but not in an
/// app that embeds Unity. UnityFramework installs its own view controller, and
/// once it has run, iOS asks IT which orientations are allowed — so the Flutter
/// side can ask for portrait all it likes and nothing happens. That is the bug
/// where the whole app comes back sideways after one visit to the fight.
///
/// The fix is to stop arguing and put the answer somewhere neither side can
/// override: AppDelegate answers `supportedInterfaceOrientationsFor` from a
/// single variable, and this class is the only thing that sets it. Flutter's
/// own call is kept alongside it so the framework's idea of the orientation
/// stays in step, and so the app still behaves on Android.
class OrientationLock {
  const OrientationLock._();

  static const _channel = MethodChannel('avatarbattle/orientation');

  /// The rest of the app. Call once at startup and on the way out of the fight.
  static Future<void> portrait() =>
      _apply('portrait', const [DeviceOrientation.portraitUp]);

  /// The fight only.
  ///
  /// A side-on fight wants width: the two fighters need room between them to
  /// close and retreat, and in portrait the camera has to pull so far back that
  /// both end up as thumbnails.
  static Future<void> landscape() => _apply('landscape', const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  static Future<void> _apply(
    String mode,
    List<DeviceOrientation> orientations,
  ) async {
    await SystemChrome.setPreferredOrientations(orientations);
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>('set', mode);
    } on MissingPluginException {
      // The native half is not there (a build from before this was added, or a
      // platform that never had it). The Flutter call above still stands, so
      // the app degrades to the old behaviour rather than failing.
    }
  }
}
