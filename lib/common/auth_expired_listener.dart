import 'package:avatarx/auth/install_identity.dart';
import 'package:avatarx/data/services/auth_service.dart';
import 'package:avatarx/di/injection.dart';

Future<void>? _inFlight;

/// Single source of truth for "the backend just told us our session is dead".
///
/// There is no sign-in UI any more: the install id + secret are a permanent
/// credential, so an expired access token is recoverable without involving the
/// user. Re-claims the anonymous account and stores fresh tokens.
///
/// Concurrent 401s (a 12-image batch can produce a burst) share one login:
/// callers await the same in-flight future instead of racing.
///
/// Returns true when a fresh token was obtained.
Future<bool> handleAuthExpired() async {
  final pending = _inFlight ??= _relogin();
  try {
    await pending;
    return true;
  } catch (_) {
    // Offline, or the backend rejected the credential. The caller's own error
    // handling takes over.
    return false;
  } finally {
    if (identical(_inFlight, pending)) _inFlight = null;
  }
}

Future<void> _relogin() async {
  final identity = getIt<InstallIdentity>();
  await getIt<AuthService>().loginWithDevice(
    await identity.installId(),
    await identity.secret(),
  );
}
