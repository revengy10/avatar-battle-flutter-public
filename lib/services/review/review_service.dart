import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:injectable/injectable.dart';

/// Handles the in-app review prompt: remembers whether it's already been shown
/// (once per install) and drives the native App Store / Play review flow.
@lazySingleton
class ReviewService {
  ReviewService(this._storage);

  final FlutterSecureStorage _storage;
  final InAppReview _inAppReview = InAppReview.instance;

  static const String _promptedKey = 'review_prompt_completed';

  /// True only if the review prompt hasn't been handled yet. It's shown once
  /// per install — after the user responds, it never returns.
  Future<bool> shouldPrompt() async {
    final done = await _storage.read(key: _promptedKey);
    return done != 'true';
  }

  /// Marks the prompt as handled so it won't be shown again.
  Future<void> markPromptHandled() async {
    await _storage.write(key: _promptedKey, value: 'true');
  }

  /// Requests the native platform review UI once, after a battle victory.
  /// No custom dialog and no store-listing fallback are used.
  Future<void> requestAfterFirstVictory() async {
    try {
      if (!await shouldPrompt()) return;
      await markPromptHandled();
      if (await _inAppReview.isAvailable()) await _inAppReview.requestReview();
    } catch (_) {
      // Non-fatal.
    }
  }
}
